-- Don't Starve Access -- original single-player Don't Starve.
-- Announce focused standard-menu items through the local speech bridge.

local require = GLOBAL.require

local SPEECH_URL = "http://127.0.0.1:8080/speak"

local function Speak(text)
    if text == nil or text == "" then
        return
    end

    print("[Don't Starve Access] Speaking menu item: " .. text)

    GLOBAL.TheSim:QueryServer(
        SPEECH_URL,
        function(response, is_successful, result_code)
            print("[Don't Starve Access] Speech request completed. success="
                .. tostring(is_successful)
                .. ", code=" .. tostring(result_code))
        end,
        "POST",
        text
    )
end

-- patch buttons to speak their text on gain focus
local Button = require "widgets/button" 
if not Button.dont_starve_access_patched then
    Button.dont_starve_access_patched = true

    local original_button_OnGainFocus = Button.OnGainFocus
    Button.OnGainFocus = function(self, ...)
        original_button_OnGainFocus(self, ...)
        Speak(self:GetText())
    end
end

local function HookMenuButton(button)
    if button.dont_starve_access_speech_hooked or button.GetText == nil then
        return
    end

    button.dont_starve_access_speech_hooked = true

    local original_on_gain_focus = button.OnGainFocus
    button.OnGainFocus = function(self, ...)
        original_on_gain_focus(self, ...)

        -- MainScreen first focuses the first internally-added item while it is
        -- constructing its reversed list. That is Exit, not the item players
        -- receive focus on after the frontend becomes active.
        if self.parent.dont_starve_access_skip_next_focus_announcement then
            self.parent.dont_starve_access_skip_next_focus_announcement = nil
            return
        end

        local text = self:GetText()
        if self.IsEnabled and not self:IsEnabled() then
            text = text .. ", unavailable"
        end
        Speak(text)
    end
end

local function HookNamedWidget(widget, label)
    if widget.dont_starve_access_speech_hooked then
        return
    end

    widget.dont_starve_access_speech_hooked = true

    local original_on_gain_focus = widget.OnGainFocus
    widget.OnGainFocus = function(self, ...)
        original_on_gain_focus(self, ...)
        Speak(label)
    end
end

-- MainScreen creates its menu buttons through Menu:AddItem. Decorating the
-- button immediately after creation means the game's first SetFocus call is
-- announced normally; no unreliable manual lookup of the focused item is
-- needed. This also handles every later item, including the final one.
AddClassPostConstruct("widgets/menu", function(menu)
    local original_add_item = menu.AddItem

    menu.AddItem = function(self, ...)
        local button = original_add_item(self, ...)
        --HookMenuButton(button)
        return button
    end

    print("[Don't Starve Access] Menu speech hook installed.")
end)

-- MainScreen builds its initial list in reverse order, then enables reverse
-- focus afterward. Mark only that construction-time SetFocus call so the
-- temporary Exit focus is not announced. MainScreen's later activation focuses
-- Play! and is announced normally.
local MainScreen = GLOBAL.require("screens/mainscreen")
local original_show_menu = MainScreen.ShowMenu

MainScreen.ShowMenu = function(self, ...)
    if not self.dont_starve_access_initial_menu_created then
        self.dont_starve_access_initial_menu_created = true
        self.menu.dont_starve_access_skip_next_focus_announcement = true
    end

    return original_show_menu(self, ...)
end

-- The Play screen displays custom save-slot widgets rather than ordinary Menu
-- buttons. Hook them at creation so each keyboard focus move announces both
-- the slot number and the visible save description.
local LoadGameScreen = GLOBAL.require("screens/loadgamescreen")
local original_make_save_tile = LoadGameScreen.MakeSaveTile

LoadGameScreen.MakeSaveTile = function(self, slotnum)
    local tile = original_make_save_tile(self, slotnum)
    local label = "Save slot " .. tostring(slotnum) .. ": " .. tile.text:GetString()

    local original_on_gain_focus = tile.OnGainFocus
    tile.OnGainFocus = function(widget, ...)
        original_on_gain_focus(widget, ...)
        if self.dont_starve_access_active then
            Speak(label)
        end
    end

    return tile
end

local original_load_game_on_become_active = LoadGameScreen.OnBecomeActive
LoadGameScreen.OnBecomeActive = function(self, ...)
    self.dont_starve_access_active = true
    return original_load_game_on_become_active(self, ...)
end

AddClassPostConstruct("screens/loadgamescreen", function(screen)
    -- Cancel and Morgue are constructed with the menu, so they need a
    -- post-construction hook. Save tiles were already hooked above.
    for _, button in ipairs(screen.bmenu.items) do
        --HookMenuButton(button)
    end
end)

-- Selecting an empty save slot opens NewGameScreen. Its standard text buttons
-- are created in its constructor, and its DLC selectors are custom widgets.
local NewGameScreen = GLOBAL.require("screens/newgamescreen")
local original_make_dlc_button = NewGameScreen.MakeDLCButton

local DLC_NAMES = {}
local function AddDLCName(dlc_index, name)
    if dlc_index ~= nil then
        DLC_NAMES[dlc_index] = name
    end
end

AddDLCName(GLOBAL.MAIN_GAME, "Base game")
AddDLCName(GLOBAL.REIGN_OF_GIANTS, "Reign of Giants")
AddDLCName(GLOBAL.CAPY_DLC, "Shipwrecked")
AddDLCName(GLOBAL.PORKLAND_DLC, "Hamlet")

NewGameScreen.MakeDLCButton = function(self, dlc_index, dlc_icon)
    local button = original_make_dlc_button(self, dlc_index, dlc_icon)
    HookNamedWidget(button, DLC_NAMES[dlc_index] or "World type")
    return button
end

AddClassPostConstruct("screens/newgamescreen", function(screen)
    for _, button in ipairs(screen.menu.items) do
        --HookMenuButton(button)
    end
end)

-- CharacterSelectScreen handles portrait movement itself, rather than through
-- Menu buttons. Reuse its selected character and profile unlock check so the
-- spoken state exactly matches what the game will allow the player to choose.
local CharacterSelectScreen = GLOBAL.require("screens/characterselectscreen")

local function CleanCharacterText(text)
    text = text or ""
    text = string.gsub(text, "\n", "; ")
    text = string.gsub(text, "%*", "")
    return text
end

local function AnnounceCharacter(screen, character)
    local strings = GLOBAL.STRINGS
    local name = strings.CHARACTER_NAMES[character] or character

    if not screen.profile:IsCharacterUnlocked(character) then
        Speak(name .. ". Locked. This character cannot be selected yet.")
        return
    end

    local parts = {
        name,
        CleanCharacterText(strings.CHARACTER_TITLES[character]),
        CleanCharacterText(strings.CHARACTER_QUOTES[character]),
        CleanCharacterText(strings.CHARACTER_DESCRIPTIONS[character]),
    }

    local message = {}
    for _, part in ipairs(parts) do
        if part ~= "" then
            table.insert(message, part)
        end
    end

    Speak(table.concat(message, ". "))
end

local original_select_portrait = CharacterSelectScreen.SelectPortrait
CharacterSelectScreen.SelectPortrait = function(self, portrait)
    original_select_portrait(self, portrait)

    if self.dont_starve_access_active then
        AnnounceCharacter(self, self:GetCharacterForPortrait(portrait))
    end
end

local original_character_select_on_become_active = CharacterSelectScreen.OnBecomeActive
CharacterSelectScreen.OnBecomeActive = function(self, ...)
    original_character_select_on_become_active(self, ...)
    self.dont_starve_access_active = true
    AnnounceCharacter(self, self:GetCharacterForPortrait(self.portrait_idx))
end
