-- Don't Starve Access -- original single-player Don't Starve.
-- Announce focused standard-menu items through the local speech bridge.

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

local function HookMenuButton(button)
    if button.dont_starve_access_speech_hooked then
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

        Speak(self:GetText())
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
        HookMenuButton(button)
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
