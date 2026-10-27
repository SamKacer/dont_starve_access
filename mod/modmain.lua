-- Don't Starve Access -- original single-player Don't Starve.
-- Announce the focused main-menu item through the local speech bridge.

local SPEECH_URL = "http://127.0.0.1:8080/speak"

local function Speak(text)
    if text == nil or text == "" then
        return
    end

    print("[Don't Starve Access] Speaking main-menu item: " .. text)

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
        Speak(self:GetText())
    end
end

local function HookMainMenu(screen)
    for _, button in ipairs(screen.menu.items) do
        HookMenuButton(button)
    end
end

AddClassPostConstruct("screens/mainscreen", function(screen)
    -- The initial main menu is already built by MainScreen's constructor.
    HookMainMenu(screen)

    local original_show_menu = screen.ShowMenu
    screen.ShowMenu = function(self, ...)
        original_show_menu(self, ...)
        HookMainMenu(self)
    end

    -- Its first item gained focus before the hook was installed, so announce it
    -- once explicitly. Later keyboard focus changes use the wrapped handler.
    local focused = screen.menu:GetDeepestFocus()
    if focused then
        Speak(focused:GetText())
    end

    print("[Don't Starve Access] Main-menu speech hooks installed.")
end)
