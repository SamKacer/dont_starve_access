Assets = {
	Asset("SOUNDPACKAGE", "sound/dont_starve_access.fev"),
	Asset("SOUND", "sound/dont_starve_access.fsb"),
}

-- Don't Starve Access -- original single-player Don't Starve.
-- Announce focused standard-menu items through the local speech bridge.

local require = GLOBAL.require

local BookmarkManager = require("screens/bookmarkmanagerscreen")
local SoundTweakingScreen = require("screens/soundtweakingscreen")
local ControllerCrafting = require("widgets/controllercrafting")
local ControlsScreen = require("screens/controlsscreen")
local FollowText = require("widgets/followtext")
local PlayerController = require("components/playercontroller")
local Placer = require("components/placer")
local Spinner = require("widgets/spinner")
local Text = require("widgets/text")
local Widget = require("widgets/widget")

local pending_errors = false -- so that error sound gets played if error occurred before front end init
local function play_error_sound()
	local player = GLOBAL.GetPlayer()
	local sound = player and player.SoundEmitter
	if not sound then
		local TheFrontEnd = GLOBAL.rawget(GLOBAL, "TheFrontEnd")
		sound = TheFrontEnd and TheFrontEnd:GetSound()
		if not sound then
			pending_errors = true
			return
		end
	end
	sound:PlaySound("dont_starve_access/interface/error")
end

AddGamePostInit(function()
	if pending_errors then
		play_error_sound()
	end
end)

-- executes provided function inside xpcall, printing stacktrace in case of error
-- all of the patched functions need to wrap the code we are patching in to avoid game crashing to due a bug
-- in this mod's code
local function quarantined(fn)
	local success, result = GLOBAL.xpcall(fn, GLOBAL.debug.traceback)
	if not success then
		print("Error occurred:\n" .. tostring(result))
		play_error_sound()
	end
end

-- for printing when an unexpected state is reached but an error is proactively prevented
-- so there is still info on how it was reached
local function print_traceback(message)
	print(tostring(GLOBAL.debug.traceback(message)))
	play_error_sound()
end

local function to_set(list)
	local set = {}
	for _, x in ipairs(list) do
		set[x] = true
	end
	return set
end

local function AddHotkeyHandler(key, handler)
	GLOBAL.TheInput:AddKeyDownHandler(key, function()
		quarantined(function()
			-- ignore hotkeys while name edit dialog in bookmark manager is open
			local screen = GLOBAL.TheFrontEnd:GetActiveScreen()
			if screen and screen.name == "BookmarkManager" and screen.name_dialog ~= nil then
				return
			end
			handler()
		end)
	end)
end

local SPEECH_URL = "http://127.0.0.1:8080/speak?interrupt="

-- controller target speech should interrupt when the last speech was also controller target announcement
local last_speech_was_controller_target = false

local function Speak(text, interrupt)
	-- default interrupt to true
	interrupt = interrupt == nil or interrupt
	if text == nil or text == "" then
		return
	end

	if last_speech_was_controller_target then
		last_speech_was_controller_target = false
	end

	print(string.format("speaking (interrupt = %s): %s", tostring(interrupt), text))

	GLOBAL.TheSim:QueryServer(SPEECH_URL .. tostring(interrupt), function(_response, is_successful, result_code)
		print(
			"[Don't Starve Access] Speech request completed. success="
				.. tostring(is_successful)
				.. ", code="
				.. tostring(result_code)
		)
	end, "POST", text)
end

-- refresh prism backend to do auto selection of backend
-- in case the user's preferred screen reader wasn't running when the speech service started up
GLOBAL.TheSim:QueryServer("http://127.0.0.1:8080/refresh", function(response, is_successful, response_code)
	if not is_successful or response_code ~= 200 then
		print("Failed to refresh prism backend: " .. tostring(response_code) .. " " .. tostring(response))
		return
	end
	local ok, data = GLOBAL.pcall(GLOBAL.json.decode, response)
	if not ok then
		print("Failed to parse json from refresh response: " .. tostring(response))
		return
	end
	if not data.backend then
		print("Speech service refresh response didn't have 'backend': " .. tostring(response))
		return
	end
	Speak("Don't Starve Access speaking through " .. data.backend, false)
end, "POST", "{}")

-- it seems sometimes the game may return nil for GetDisplayName (not reproduced)
-- use this wrapper  instead of direct calls
local function GetDisplayName(inst)
	return inst:GetDisplayName() or inst.prefab and ("prefab " .. inst.prefab) or "unknown"
end

-- for getting access to local variables in the DS/DST source
local function GetupvalueByName(func, upvalue_name)
	for i = 1, math.huge do
		local name, value = GLOBAL.debug.getupvalue(func, i)
		if name == upvalue_name then
			return value
		end
		if name == nil then
			return
		end
	end
end

-- to enable "controller mod", which enables the game's built in mouseless UI
-- luacheck: ignore
GLOBAL.TheInput.ControllerAttached = function()
	return true
end

-- add controller controls into kbcontrols
local kbcontrols = GetupvalueByName(ControlsScreen.RefreshControls, "kbcontrols")
if kbcontrols then
	for _, args in ipairs({
		{ 20, GLOBAL.CONTROL_OPEN_INVENTORY },
		{ 21, GLOBAL.CONTROL_INVENTORY_USEONSELF },
		{ 22, GLOBAL.CONTROL_INVENTORY_USEONSCENE },
		{ 23, GLOBAL.CONTROL_INVENTORY_DROP },
		{ 24, GLOBAL.CONTROL_PUTSTACK },
		{ 25, GLOBAL.CONTROL_USE_ITEM_ON_ITEM },
		{ 26, GLOBAL.CONTROL_INVENTORY_EXAMINE },
		{ 27, GLOBAL.CONTROL_INVENTORY_LEFT },
		{ 28, GLOBAL.CONTROL_INVENTORY_RIGHT },
		{ 29, GLOBAL.CONTROL_INVENTORY_UP },
		{ 30, GLOBAL.CONTROL_INVENTORY_DOWN },
		--[31] = GLOBAL.CONTROL_CONTROLLER_ATTACK,
		{ 31, GLOBAL.CONTROL_CONTROLLER_ACTION },
		{ 32, GLOBAL.CONTROL_CONTROLLER_ALTACTION },
		--[34] = GLOBAL.CONTROL_OPEN_DEBUG_MENU,
	}) do
		local index, control = GLOBAL.unpack(args)
		if not table.contains(kbcontrols, control) then
			table.insert(kbcontrols, index, control)
		else
			Speak("already contained")
		end
	end
end

--[[AddGamePostInit(function()
	-- debug print all controls and their bindings
	local lines = { "All input bindings:" }
	for _, kbc in ipairs(kbcontrols) do
		local control_name = GLOBAL.STRINGS.UI.CONTROLSSCREEN.CONTROLS[kbc + 1]
		local binding = GLOBAL.TheInput:GetLocalizedControl(0, kbc)
		table.insert(lines, string.format("%s = %s (control code = %d)", control_name, binding, kbc))
	end
	print(table.concat(lines, "\n"))
	end)--]]

local function get_flow_directions(widget)
	-- when a move focus key is pressed, a corresponding focus flow is searched starting from the deepest children
	-- if it isn't found, the search checks its parent and this repeats until it is found or the root is reached
	-- this mirrors that process, except we don't care about overrides, just the set of flow directions available to this widget
	local dirs = {}
	local cursor = widget
	repeat
		if cursor.focus_flow then
			for dir, dest in pairs(cursor.focus_flow) do
				if type(dest) == "function" and cursor.dsa_skip_focus_dest_validation then
					-- Function-valued destinations can perform navigation side effects.
					-- Treat the configured direction as available without invoking the callback.
					dirs[dir] = true
				else
					-- mirror focus guard in widget.lua
					dest = type(dest) == "function" and dest() or dest
					if dest and dest:IsVisible() and dest.enabled then
						dirs[dir] = true
					end
				end
			end
		end
		cursor = cursor.parent
	until not cursor
	-- ^ technically could also check whether all 4 directions have been found, but that is so rare it is computationally more expensive to check for it than to just not

	do
		local keys = {}
		for k, _ in pairs(dirs) do
			table.insert(keys, k)
		end
		dirs = keys
	end
	table.sort(dirs)
	for i, dir in ipairs(dirs) do
		local name = dir == GLOBAL.MOVE_UP and "up"
			or dir == GLOBAL.MOVE_DOWN and "down"
			or dir == GLOBAL.MOVE_LEFT and "left"
			or dir == GLOBAL.MOVE_RIGHT and "right"
			or "unknown"
		dirs[i] = name
	end
	return table.concat(dirs, ", ")
end

-- gain focus and few other events happen in reverse order than should be spoken
local ui_speech_stack = {}
local function PushUISpeech(widget, text)
	if not text then
		print_traceback("text was nil")
		return
	end
	if not widget then
		print_traceback("widget was nil")
		return
	end
	local new = { widget = widget, text = text }
	for i, entry in ipairs(ui_speech_stack) do
		-- if already on stack, then update the text
		-- note: this is proactive since I haven't encountered this scenario yet
		if widget == entry.widget then
			entry.text = text
			return
		end
		-- insert before ancestor if one is on the stack
		-- covers cases when two siblings gain focus within same frame
		-- e.g. cancel exit on main screen: exit then play!
		local parent = widget.parent
		while parent do
			if parent == entry.widget then
				table.insert(ui_speech_stack, i, new)
				return
			end
			parent = parent.parent
		end
	end
	-- otherwise append to current stack
	table.insert(ui_speech_stack, new)
end
local function RemoveFromUISpeechStack(widget)
	local index = nil
	for i, entry in ipairs(ui_speech_stack) do
		if entry.widget == widget then
			index = i
			break
		end
	end
	if index then
		table.remove(ui_speech_stack, index)
	end
end
-- when a widget loses focus in the same frame that it gained focus, remove it from the speech stack
local Widget_OnLoseFocus = Widget.OnLoseFocus
Widget.OnLoseFocus = function(self)
	Widget_OnLoseFocus(self)
	RemoveFromUISpeechStack(self)
end
-- when widget is killed in the same frame, remove its speech from stack
local Widget_Kill = Widget.Kill
Widget.Kill = function(self)
	Widget_Kill(self)
	RemoveFromUISpeechStack(self)
end
-- UI speech handler
AddGamePostInit(function()
	-- hook the front end to guarantee runs after all widgets have been updated
	local Update = GLOBAL.TheFrontEnd.Update
	GLOBAL.TheFrontEnd.Update = function(self, dt)
		local result = Update(self, dt)
		quarantined(function()
			if #ui_speech_stack > 0 then
				-- speak UI messages in reverse order
				local stack = ui_speech_stack
				-- clear the stack before processing to avoid endless loops if an error occurs
				ui_speech_stack = {}
				for i = #stack, 1, -1 do
					-- first message should always interrupt since from player action
					local interrupt = i == #stack
					local text = stack[i].text
					-- for last message, speak the focus flow directions
					if i == 1 then
						local flow_directions = get_flow_directions(stack[1].widget)
						if flow_directions then
							text = text .. ", " .. flow_directions
						end
					end
					Speak(text, interrupt)
				end
			end
		end)
		return result
	end
end)

local function AddSpeakOnGainFocusForInstance(inst, get_text)
	if not inst.dont_starve_access_patched then
		inst.dont_starve_access_patched = true

		local original_button_OnGainFocus = inst.OnGainFocus
		inst.OnGainFocus = function(self, ...)
			original_button_OnGainFocus(self, ...)
			quarantined(function()
				if self.parent and self.parent.dont_starve_access_skip_next_focus_announcement then
					self.parent.dont_starve_access_skip_next_focus_announcement = nil
					return
				end

				local text = get_text(self)
				if text then
					PushUISpeech(self, text)
				end
			end)
		end
	end
end

local function AddSpeakOnGainFocus(class_name, get_text)
	local widget_class = require(class_name)
	AddSpeakOnGainFocusForInstance(widget_class, get_text)
end

-- patch buttons to speak their text on gain focus
AddSpeakOnGainFocus("widgets/button", function(self)
	local text = self:GetText()
	if self.IsEnabled and not self:IsEnabled() then
		text = text .. ", unavailable"
	end

	-- in controls screen, sibling text widget contains control mapping
	if self.parent.name == "control" and self.parent.text then
		text = text .. ", " .. self.parent.text:GetString()
	end
	return text
end)

AddSpeakOnGainFocus("widgets/text", function(self)
	local text = self:GetString()
	if text ~= nil and text ~= "" and self.dsa_label then
		return self.dsa_label .. ", " .. text
	end
	return text
end)

do -- mods screen accessibility: announce custom mod-list rows
	local function set_up_details_panel_focus_flow(self)
		-- down from details panel goes to main menu

		-- mainmenu and optionspanel might not be created yet
		if not self.mainmenu or not self.optionspanel then
			return
		end
		self.detailpanel:SetFocusChangeDir(GLOBAL.MOVE_DOWN, function()
			return self.modconfigbutton.shown and self.modconfigbutton or self.applybutton
		end)
		-- up from main menu goes to bottom of detail panel
		self.mainmenu:SetFocusChangeDir(GLOBAL.MOVE_UP, self.detailwarning)
		-- right from mods list goes to start of details panel])
		self.optionspanel:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, self.detailtitle)
		-- left from details panel goes back to mods list
		self.detailpanel:SetFocusChangeDir(GLOBAL.MOVE_LEFT, self.optionspanel)
	end

	local ModsScreen = require("screens/modsscreen")
	AddClassPostConstruct("screens/modsscreen", function(self)
		-- make the mod list respect the darn focus_forward
		-- note: consider hooking at the Menu class level so it covers all menus
		local ModList_SetFocus = self.optionspanel.SetFocus
		self.optionspanel.SetFocus = function(self, index)
			if index == nil and self.focus_forward then
				self.focus_forward:SetFocus()
				return
			end
			ModList_SetFocus(self, index)
		end

		set_up_details_panel_focus_flow(self)

		-- have to do detail panel from its create function since workshop update might recreate it
		for group, label in pairs({
			[self.mainmenu] = "actions",
			[self.optionspanel] = "mods list",
		}) do
			AddSpeakOnGainFocusForInstance(group, function()
				return label
			end)
		end
	end)
	local RefreshOptions = ModsScreen.RefreshOptions

	ModsScreen.RefreshOptions = function(self, ...)
		local result = RefreshOptions(self, ...)

		quarantined(function()
			for i, option in ipairs(self.optionwidgets or {}) do
				-- its focus dest functions are side effectful so skip validating
				option.dsa_skip_focus_dest_validation = true
				AddSpeakOnGainFocusForInstance(option, function(widget)
					-- when navigating back to mods list, focus this widget
					self.optionspanel.focus_forward = widget

					local modname = self.modnames[widget.idx]
					local name = widget.name and widget.name:GetString() or ""
					local status = widget.status and widget.status:GetString() or ""
					local enabled = GLOBAL.KnownModIndex:IsModEnabled(modname)
					local state = enabled and "enabled" or "disabled"
					local position = string.format("mod %d of %d", widget.idx, #self.modnames)

					local parts = { name, position, state }
					if status ~= nil and status ~= "" then
						table.insert(parts, status)
					end
					return table.concat(parts, ", ")
				end)
				-- the mod entry's OnControl does SetFocus right after pushing the restart popup, effectively making it unreachable
				option.OnControl = function(_, control, down)
					if Widget.OnControl(option, control, down) then
						return true
					end
					if control == GLOBAL.CONTROL_ACCEPT and not down then
						self:EnableCurrent()
						-- refocus recreated mod list entry if not popup diaog
						if GLOBAL.TheFrontEnd:GetActiveScreen() == self then
							self.optionwidgets[i]:SetFocus()
						end
						return true
					end
				end
			end
		end)

		return result
	end

	-- details panel
	local CreateDetailPanel = ModsScreen.CreateDetailPanel
	ModsScreen.CreateDetailPanel = function(self, ...)
		local result = CreateDetailPanel(self, ...)
		quarantined(function()
			-- Add context to the existing text-widget announcements.
			if self.detailtitle then
				self.detailtitle.dsa_label = "mod name"
			end
			if self.detailauthor then
				self.detailauthor.dsa_label = "author"
			end
			if self.detailcompatibility then
				self.detailcompatibility.dsa_label = "compatibility"
			end
			if self.detaildesc then
				self.detaildesc.dsa_label = "description"
			end
			if self.detailwarning then
				self.detailwarning.dsa_label = "mod status"
			end
			if self.modlinkbutton then
				-- this might be unnecessary
				AddSpeakOnGainFocusForInstance(self.modlinkbutton, function(widget)
					return widget:GetText()
				end)
			end

			-- can safely assume all of these always exist, since #mods is always more than 0 with this mod
			local details = {
				self.detailtitle,
				self.detailauthor,
				self.detailcompatibility,
				self.detaildesc,
				self.modlinkbutton,
				self.detailwarning,
			}
			-- set focus change directions between detail widgets
			for i, widget in ipairs(details) do
				if i > 1 then
					widget:SetFocusChangeDir(GLOBAL.MOVE_UP, details[i - 1])
				end
				if i < #details then
					widget:SetFocusChangeDir(GLOBAL.MOVE_DOWN, details[i + 1])
				end
			end
			self.detailpanel.focus_forward = details[1]
			set_up_details_panel_focus_flow(self)
			AddSpeakOnGainFocusForInstance(self.detailpanel, function()
				return "mod details"
			end)
		end)
		return result
	end

	-- mods configuration screen
	AddClassPostConstruct("screens/modconfigurationscreen", function(self)
		-- based on the code, the intention for the menu buttons (apply, cancel, reset) was to be a horizontal menu
		-- however, it has vertical navigation that leaves downward focus flow for apply and cancel that are confusing
		self.applybutton:SetFocusChangeDir(GLOBAL.MOVE_DOWN, nil)
		self.cancelbutton:SetFocusChangeDir(GLOBAL.MOVE_DOWN, nil)
	end)
	local ModConfigurationScreen = require("screens/modconfigurationscreen")
	local ModConf_RefreshOptions = ModConfigurationScreen.RefreshOptions
	ModConfigurationScreen.RefreshOptions = function(self)
		ModConf_RefreshOptions(self)
		ModConf_RefreshOptions(self)
		quarantined(function()
			local valid_options = {}
			for _, option in ipairs(self.config or {}) do
				if option.name and option.options and (option.saved ~= nil or option.default ~= nil) then
					table.insert(valid_options, option)
				end
			end

			local function label_spinners(spinners, offset)
				for _, spinner in ipairs(spinners or {}) do
					local option = valid_options[offset + spinner.idx]
					if option then
						spinner.dsa_label = option.label
							or option.name
							or GLOBAL.STRINGS.UI.MODSSCREEN.UNKNOWN_MOD_CONFIG_SETTING
					end
				end
			end

			label_spinners(self.left_spinners, self.option_offset)
			label_spinners(self.right_spinners, self.option_offset + 7)

			-- if spinner is focused, rerun its OnGainFocus so it is read with the label
			-- note: it would be better to make the UI speech system more robust than to do tricks like this
			local focus = self:GetDeepestFocus()
			if focus and focus:is_a(Spinner) then
				ui_speech_stack = {}
				focus:OnGainFocus()
			end
		end)
	end

	local Scroll = ModConfigurationScreen.Scroll
	ModConfigurationScreen.Scroll = function(self, dir, ...)
		local options = GetupvalueByName(Scroll, "options")
		if dir > 0 and options and self.option_offset + 14 < #options then
			local focus = self:GetDeepestFocus()
			local next_offset = self.option_offset + dir
			local next_right_count = math.min(7, math.max(0, #options - next_offset - 7))

			if focus and focus.column == "right" and next_right_count == 0 then
				local replacement = self.left_spinners[focus.idx]
				if replacement then
					replacement.parent.dont_starve_access_skip_next_focus_announcement = true
					replacement:SetFocus()
				end
			end
		end

		return Scroll(self, dir, ...)
	end
end

-- fallback OnGainFocus widget reporter
local original_Widget_OnGainFocus = Widget.OnGainFocus
Widget.OnGainFocus = function(self)
	original_Widget_OnGainFocus(self)
	quarantined(function()
		--PushUISpeech(self, self.name)
	end)
end

-- speak title and body of pop up dialog
local function get_text_for_popup(self)
	if not self.title.focus and not self.text.focus then
		local title = self.title:GetString()
		local text = self.text:GetString()
		return (title .. ", " .. text)
	end
end
AddSpeakOnGainFocus("screens/popupdialog", get_text_for_popup)
AddSpeakOnGainFocus("screens/bigpopupdialog", get_text_for_popup)
AddSpeakOnGainFocus("screens/bigerpopupdialog", get_text_for_popup)
AddSpeakOnGainFocus("screens/endgamedialog", get_text_for_popup)

-- add additional focus flow for pop up dialog
local function add_popup_focus_flow(self)
	self.menu:SetFocusChangeDir(GLOBAL.MOVE_UP, self.text)
	self.text:SetFocusChangeDir(GLOBAL.MOVE_UP, self.title)
	self.text:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.menu)
	self.title:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.text)
end
AddClassPostConstruct("screens/popupdialog", add_popup_focus_flow)
AddClassPostConstruct("screens/bigpopupdialog", add_popup_focus_flow)
AddClassPostConstruct("screens/bigerpopupdialog", add_popup_focus_flow)
AddClassPostConstruct("screens/endgamedialog", function(self)
	add_popup_focus_flow(self)
	-- end game dialog doesn't have a proper menu, so it doesn't forward focus automatically
	self.text:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.default_focus)
end)

-- test end game dialog
--[[AddSimPostInit(function()
	local EndGameDialog = require("screens/endgamedialog")
	GLOBAL.TheFrontEnd:PushScreen(EndGameDialog({
		{
			text = GLOBAL.STRINGS.UI.ENDGAME.YES,
			cb = function()
				GLOBAL.TheFrontEnd:PopScreen(self)
			end,
		},
	}))
	end)--]]

AddSpeakOnGainFocus("screens/dlccompatibilityprompt", function(self)
	if not self.title.focus and not self.text_1.focus and not self.text_2.focus then
		return string.format("%s, %s, %s", self.title:GetString(), self.text_1:GetString(), self.text_2:GetString())
	end
end)
AddClassPostConstruct("screens/dlccompatibilityprompt", function(self)
	self.dlc_buttons[1]:SetFocusChangeDir(GLOBAL.MOVE_UP, self.text_2)
	self.dlc_buttons[2]:SetFocusChangeDir(GLOBAL.MOVE_UP, self.text_2)
	self.text_2:SetFocusChangeDir(GLOBAL.MOVE_UP, self.text_1)
	self.text_2:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.dlc_buttons[1])
	self.text_1:SetFocusChangeDir(GLOBAL.MOVE_UP, self.title)
	self.text_1:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.text_2)
	self.title:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.text_1)
end)

for _, spinner_class in ipairs({ "spinner", "numericspinner" }) do
	AddSpeakOnGainFocus("widgets/" .. spinner_class, function(self)
		local text = self:GetSelectedText() .. ", spinner"
		if self.dsa_label then
			text = self.dsa_label .. " " .. text
		end
		return text
	end)
end

do -- spinner
	for _, method in ipairs({ "Next", "Prev" }) do
		local Spinner_method = Spinner[method]
		Spinner[method] = function(self)
			local old = self:GetSelectedText()
			Spinner_method(self)
			local new = self:GetSelectedText()
			if new ~= old then
				PushUISpeech(self, new)
			end
		end
	end
end

do -- options screen
	-- label settings screen spinners
	local OptionsScreen = require("screens/optionsscreen")
	local CreateSpinnerGroup = OptionsScreen.CreateSpinnerGroup
	OptionsScreen.CreateSpinnerGroup = function(self, text, spinner)
		local group = CreateSpinnerGroup(self, text, spinner)
		spinner.dsa_label = text
		return group
	end

	-- speak title when it changes
	local ShowPage = OptionsScreen.ShowPage
	OptionsScreen.ShowPage = function(self)
		local old_title = self.dlcOptionsTitle:GetString()
		ShowPage(self)
		local new_title = self.dlcOptionsTitle:GetString()
		if old_title ~= new_title then
			PushUISpeech(self.dlcOptionsTitle, new_title)
		end
	end

	AddSpeakOnGainFocus("screens/optionsscreen", function(self)
		return self.dlcOptionsTitle:GetString()
	end)
end

local function get_character_name_from_portrait(portrait_widget)
	local char_texture = portrait_widget.texture
	-- remove .tex extension
	local char_id = string.sub(char_texture, 1, #char_texture - 4)
	return GLOBAL.STRINGS.CHARACTER_NAMES[char_id] or "missing character name"
end

do -- death screen
	local DeathScreen = require("screens/deathscreen")
	local reported_days_survived = false
	local level_text = nil
	local SetStatus = DeathScreen.SetStatus
	DeathScreen.SetStatus = function(self, xp, ignore_image)
		SetStatus(self, xp, ignore_image)
		quarantined(function()
			local message_parts = {}
			local is_initial_call = ignore_image == nil
			local levelled_up = ignore_image == true

			local days_survived_text = self.survivedtext:GetString()
			if not reported_days_survived and days_survived_text and days_survived_text ~= "" then
				table.insert(
					message_parts,
					self.t1:GetString() .. " " .. days_survived_text .. " " .. self.t2:GetString()
				)
				reported_days_survived = true
			end
			local new_level_text = self.leveltext and self.leveltext:GetString()
			if level_text ~= new_level_text then
				if not is_initial_call then
					table.insert(message_parts, new_level_text)
				end
				level_text = new_level_text
			end
			if levelled_up and self.portrait then
				local char_name = get_character_name_from_portrait(self.portrait)
				table.insert(message_parts, "unlocked " .. char_name)
			end
			if #message_parts > 0 then
				Speak(table.concat(message_parts, ", "), false)
			end
		end)
	end
	AddSpeakOnGainFocus("screens/deathscreen", function(self)
		local DeathScreen = require("screens/deathscreen")
		return self.title:GetString()
	end)

	AddClassPostConstruct("screens/deathscreen", function(self)
		self.title:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.t1)
		-- t1, survivedtext and t2 are in horizontal row
		for _, component in ipairs({ self.t1, self.survivedtext, self.t2 }) do
			component:SetFocusChangeDir(GLOBAL.MOVE_UP, self.title)
			component:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.rewardtext or self.xptext or self.menu)
		end
		self.t1:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, self.survivedtext)
		self.survivedtext:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, self.t2)
		self.survivedtext:SetFocusChangeDir(GLOBAL.MOVE_LEFT, self.t1)
		self.t2:SetFocusChangeDir(GLOBAL.MOVE_LEFT, self.survivedtext)

		if self.rewardtext and self.progbar then
			self.rewardtext:SetFocusChangeDir(GLOBAL.MOVE_UP, self.t1)
			self.rewardtext:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.xptext or self.menu)
			self.rewardtext:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, self.progbar)
			self.progbar:SetFocusChangeDir(GLOBAL.MOVE_UP, self.t1)
			self.progbar:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.xptext or self.menu)
			self.progbar:SetFocusChangeDir(GLOBAL.MOVE_LEFT, self.rewardtext)
			AddSpeakOnGainFocusForInstance(self.progbar, function(self)
				local percent = self:GetAnimState():GetPercent() * 100
				return string.format("progress bar %.1f%%", percent)
			end)
		end

		if self.xptext then
			self.xptext:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.menu)
			self.xptext:SetFocusChangeDir(GLOBAL.MOVE_UP, self.rewardtext or self.t1)
		end

		self.menu:SetFocusChangeDir(GLOBAL.MOVE_UP, self.xptext or self.t1)
	end)
end

-- test death screen
--[[AddSimPostInit(function()
	local DeathScreen = require("screens/deathscreen")
	local days_survived = 3
	local start_xp = 0
	local escaped = nil
	local capped = false
	GLOBAL.SetPause(true)
	GLOBAL.TheFrontEnd:PushScreen(DeathScreen(days_survived, start_xp, escaped, capped))
	end)--]]

AddClassPostConstruct("screens/morguescreen", function(self)
	self.default_focus = self.DAYS_LIVED
	-- column titles
	local header = { self.DAYS_LIVED, self.DECEASED, self.CAUSE, self.MODE }

	local RefreshControls = self.RefreshControls
	local column_offsets = GetupvalueByName(RefreshControls, "column_offsets")
	self.RefreshControls = function(self)
		RefreshControls(self)
		quarantined(function()
			local offset_to_column_index = {
				[column_offsets.DAYS_LIVED] = 1,
				[column_offsets.DECEASED] = 2,
				[column_offsets.CAUSE] = 3,
				[column_offsets.MODE] = 4,
			}
			local rows = { header }
			for i, list_widget in ipairs(self.list_widgets) do
				-- the row cells are not assigned as properties on the row, so have to deduce based on column offset
				local group = list_widget.root
				local row = {}
				for child, _ in pairs(group.children) do
					local offset = child:GetPosition().x
					if offset == column_offsets.DECEASED then
						row[2] = child.portrait
						AddSpeakOnGainFocusForInstance(child.portrait, get_character_name_from_portrait)
					elseif offset_to_column_index[offset] then
						row[offset_to_column_index[offset]] = child
					end
				end
				table.insert(rows, row)
			end
			for r, row in ipairs(rows) do
				for c, cell in pairs(row) do
					if r > 1 then
						cell:SetFocusChangeDir(GLOBAL.MOVE_UP, rows[r - 1][c])
					end
					if r < #rows then
						cell:SetFocusChangeDir(GLOBAL.MOVE_DOWN, rows[r + 1][c])
					end
					if c > 1 then
						cell:SetFocusChangeDir(GLOBAL.MOVE_LEFT, row[c - 1])
					end
					if c < #row then
						cell:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, row[c + 1])
					end
				end
			end
		end)
	end
	self:RefreshControls()
end)

do -- credits screen
	local CreditsScreen = require("screens/creditsscreen")
	local ShowNextPage = CreditsScreen.ShowNextPage
	local last_texts = {}
	CreditsScreen.ShowNextPage = function(self)
		ShowNextPage(self)
		quarantined(function() end)
		local parts = {}
		for _, widget in ipairs({ self.titletext, self.thankyoutext, self.flavourtext, self.flavourtext2 }) do
			local text = widget:GetString()
			if text and text ~= "" and text ~= last_texts[widget] then
				table.insert(parts, text)
				last_texts[widget] = text
			end
		end
		if #parts > 0 then
			Speak(table.concat(parts, ", "), false)
		end
	end
end

do -- world customization screen: label option spinners
	do -- overwrite controller attached for constructor
		local NewGameScreen = require("screens/newgamescreen")
		local Customize = NewGameScreen.Customize
		NewGameScreen.Customize = function(self)
			local ControllerAttached = GLOBAL.TheInput.ControllerAttached
			GLOBAL.TheInput.ControllerAttached = function()
				return false
			end
			Customize(self)
			GLOBAL.TheInput.ControllerAttached = ControllerAttached
		end
	end
	AddClassPostConstruct("screens/customizationscreen", function(self)
		self.presetspinner.dsa_label = self.presettitle:GetString()
		self.presetspinner:OnGainFocus()

		local left_column_widgets = { self.presetspinner, self.presetdesc }
		local right_focus = self.presetspinner.focus_flow[GLOBAL.MOVE_RIGHT]

		-- add buttons to focus flow
		-- these are normally not created when controller is attached
		if self.applybutton and self.cancelbutton and self.savepresetbutton then
			-- save preset is above preset spinner
			table.insert(left_column_widgets, 1, self.savepresetbutton)
			-- apply and cancel are below preset description
			table.insert(left_column_widgets, self.applybutton)
			table.insert(left_column_widgets, self.cancelbutton)
		end

		-- add up/down navigation between left column widgets and set their right nav to be the same as the existing for preset spinner
		for i, widget in ipairs(left_column_widgets) do
			widget:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, right_focus)
			if i > 1 then
				widget:SetFocusChangeDir(GLOBAL.MOVE_UP, left_column_widgets[i - 1])
			end
			if i < #left_column_widgets then
				widget:SetFocusChangeDir(GLOBAL.MOVE_DOWN, left_column_widgets[i + 1])
			end
		end
	end)
	local CustomizationScreen = require("screens/customizationscreen")
	local original_refresh_options = CustomizationScreen.RefreshOptions

	CustomizationScreen.RefreshOptions = function(self, ...)
		local result = original_refresh_options(self, ...)

		quarantined(function()
			-- Retrieve these each time: the screen constructor reassigns options.
			local options = GetupvalueByName(original_refresh_options, "options")
			local per_side = GetupvalueByName(original_refresh_options, "per_side")

			print("[DSA customization] options=" .. tostring(options) .. "; per_side=" .. tostring(per_side))

			if type(options) ~= "table" or type(per_side) ~= "number" then
				print("[DSA customization] ERROR: Could not retrieve options or per_side")
				return
			end

			local function label_spinners(column, spinners, column_offset)
				for i, spinner in ipairs(spinners) do
					local option_index = self.option_offset + column_offset + i
					local option = options[option_index]
					if option then
						spinner.dsa_label = option.name
					end
				end
			end

			label_spinners("left", self.left_spinners, 0)
			label_spinners("right", self.right_spinners, per_side)
		end)

		return result
	end
end

-- The Play screen displays custom save-slot widgets rather than ordinary Menu
-- buttons. Hook them at creation so each keyboard focus move announces both
-- the slot number and the visible save description.
local LoadGameScreen = GLOBAL.require("screens/loadgamescreen")
local original_make_save_tile = LoadGameScreen.MakeSaveTile

LoadGameScreen.MakeSaveTile = function(self, slotnum)
	local tile = original_make_save_tile(self, slotnum)
	quarantined(function()
		local label_parts = { tile.text:GetString() }
		if tile.portrait and tile.portrait.shown and tile.portrait.texture then
			local character_name = get_character_name_from_portrait(tile.portrait)
			table.insert(label_parts, character_name)
		end
		if tile.dlcindicator then
			local img_to_dlc_name = {
				["HAMicon.tex"] = "Hamlet",
				["DLCicon.tex"] = "Reign of Giants",
				["SWicon.tex"] = "Shipwrecked",
				["DSicon.tex"] = "Base Game",
			}
			local dlc_name = img_to_dlc_name[tile.dlcindicator.texture]
			if dlc_name then
				table.insert(label_parts, dlc_name)
			end
		end
		local label = "Save slot " .. tostring(slotnum) .. ": " .. table.concat(label_parts, ", ")

		AddSpeakOnGainFocusForInstance(tile, function(widget)
			return label
		end)
	end)

	return tile
end

-- hook DLC buttons
for _, screen in ipairs({ "newgamescreen", "dlccompatibilityprompt" }) do
	local NewGameScreen = GLOBAL.require("screens/" .. screen)
	local original_make_dlc_button = NewGameScreen.MakeDLCButton
	NewGameScreen.MakeDLCButton = function(self, dlc_index, dlc_icon)
		local DLC_NAMES = {
			"Base game",
			"Reign of Giants",
			"Shipwrecked",
			"Hamlet",
		}
		local button = original_make_dlc_button(self, dlc_index, dlc_icon)
		AddSpeakOnGainFocusForInstance(button, function(self)
			return (DLC_NAMES[dlc_index + 1] or "missing DLC name")
				.. (self.is_enabled and " checked" or " not checked")
		end)
		return button
	end
end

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
		PushUISpeech(screen, name .. ". Locked. This character cannot be selected yet.")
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

	PushUISpeech(screen, table.concat(message, ". "))
end

local original_select_portrait = CharacterSelectScreen.SelectPortrait
CharacterSelectScreen.SelectPortrait = function(self, portrait)
	original_select_portrait(self, portrait)
	quarantined(function()
		AnnounceCharacter(self, self:GetCharacterForPortrait(portrait))
	end)
end

-- how far in game distance units (metres) a sighted player could see
-- matches hounds off screen spawn
-- from experimenting, it seems that max visible distance is about 29
-- although due to the camera's tilt the range in different directions is large (19 vs 29 for bottom vs top)
local VISIBLE_RANGE = 30

-- speak talker lines
-- these always are rendered using a FollowText widget
-- By patching Text widget to check for whether its parent is a FollowText when its SetString method is called,
-- we can intercept when the talker text appears on screen and so can speak it at the right time
do
	-- Text.SetString is called by components/talker in Talker.Say
	local original_text_SetString = Text.SetString
	Text.SetString = function(self, text, ...)
		original_text_SetString(self, text, ...)

		quarantined(function()
			-- if parent is FollowText, and the follow text is the target's talker widget, then speak the visible text
			if
				self.parent
				and self.parent:is_a(FollowText)
				and self.parent.target.components.talker
				and self.parent.target.components.talker.widget == self.parent
			then
				-- make sure talker isn't somewhere far away
				local player_point = GLOBAL.GetPlayer():GetPosition()
				local talker_point = self.parent.target:GetPosition()
				if GLOBAL.distsq(player_point, talker_point) < VISIBLE_RANGE * VISIBLE_RANGE then
					local talker_name = self.parent.target and self.parent.target.name or "Unknown"
					print("Follow text became visible for " .. talker_name .. ": " .. text)
					Speak(talker_name .. " says " .. text)
				end
			end
		end)
	end
	print("Patched Text to speak FollowText when visible")
end

local BROKEN_WALL_PREFIX = "broken"

local static_name_prepends = {
	koalefant_winter = "winter",
	pond = "frog",
	pond_mos = "mosquito",
	pond_cave = "cave",
	brokenwall_stone = BROKEN_WALL_PREFIX,
	brokenwall_wood = BROKEN_WALL_PREFIX,
	brokenwall_hay = BROKEN_WALL_PREFIX,
	brokenwall_ruins = BROKEN_WALL_PREFIX,
}

local static_name_appends = {
	flower_cave = "single",
	flower_cave_double = "double",
	flower_cave_triple = "triple",
	ruins_plate = "plate",
	ruins_bowl = "bowl",
	ruins_chair = "chair",
	ruins_chipbowl = "chip bowl",
	ruins_vase = "vase",
	ruins_table = "table",
	ruins_rubble_table = "table",
	ruins_rubble_chair = "chair",
	ruins_rubble_vase = "vase",
	ruins_statue_head = "small",
	ruins_statue_head_nogem = "small",
	ruins_statue_mage = "large",
	ruins_statue_mage_nogem = "large",
}

-- some prefabs are bugged and have  the wrong display name
local display_name_overrides = {
	brokenwall_stone = GLOBAL.STRINGS.NAMES.WALL_STONE,
	brokenwall_wood = GLOBAL.STRINGS.NAMES.WALL_WOOD,
	brokenwall_hay = GLOBAL.STRINGS.NAMES.WALL_HAY,
	brokenwall_ruins = GLOBAL.STRINGS.NAMES.WALL_RUINS,
}

local function get_total_work(inst)
	local prefab = inst.prefab

	-- Spider Hole is handled separately because its intact appearance
	-- does not change as its initial work is depleted.
	if prefab == "spiderhole" then
		return nil
	end

	if
		prefab == "rock1"
		or prefab == "rock2"
		or prefab == "rock_flintless"
		or prefab == "rock_flintless_med"
		or prefab == "rock_flintless_low"
		or prefab == "rubble"
		or prefab == "rubble_med"
		or prefab == "rubble_low"
		or prefab == "stalagmite"
		or prefab == "stalagmite_full"
		or prefab == "stalagmite_med"
		or prefab == "stalagmite_low"
		or prefab == "stalagmite_tall"
		or prefab == "stalagmite_tall_full"
		or prefab == "stalagmite_tall_med"
		or prefab == "stalagmite_tall_low"
		or prefab == "cave_entrance"
	then
		return GLOBAL.TUNING.ROCKS_MINE
	elseif
		prefab == "marblepillar"
		or prefab == "statueharp"
		or prefab == "statuemaxwell"
		or prefab == "ruins_statue_head"
		or prefab == "ruins_statue_head_nogem"
		or prefab == "ruins_statue_mage"
		or prefab == "ruins_statue_mage_nogem"
	then
		return GLOBAL.TUNING.MARBLEPILLAR_MINE
	elseif prefab == "marbletree" then
		return GLOBAL.TUNING.MARBLETREE_MINE
	end

	return nil
end

-- not verified for whether directions are actually correct
local function get_animal_track_direction(inst)
	local angle = (inst.Transform:GetRotation() + 90) % 360

	local directions = {
		"south",
		"southwest",
		"west",
		"northwest",
		"north",
		"northeast",
		"east",
		"southeast",
	}

	local index = (math.floor((angle + 22.5) / 45) % 8) + 1

	return directions[index]
end

local fire_names = {
	[0] = "out",
	[1] = "embers",
	[2] = "low fire",
	[3] = "medium fire",
	[4] = "high fire",
}

local function describe_heatrock_temp(inst, display_name)
	if inst.prefab == "heatrock" and inst.currentTempRange then
		local temperature_names = {
			[1] = "cold",
			[2] = "cool",
			[3] = "warm",
			[4] = "hot",
			[5] = "very hot",
		}

		local temperature_name = temperature_names[inst.currentTempRange]
		if temperature_name then
			display_name = temperature_name .. " " .. display_name
		end
	end
	return display_name
end

local function describe_boulder(inst, display_name)
	if inst.prefab == "rock1" then
		display_name = display_name .. ", flint vein"
	elseif inst.prefab == "rock2" then
		display_name = display_name .. ", gold vein"
	end
	return display_name
end

local function get_descriptive_name(inst)
	local display_name = display_name_overrides[inst.prefab] or GetDisplayName(inst)
	local trap = inst.components.trap
	if trap then
		if trap:IsSprung() then
			display_name = "sprung " .. display_name
		elseif trap:IsBaited() then
			display_name = "baited " .. display_name
		end
		-- bird traps display what bird they caught
		local bird_name = inst.prefab == "birdtrap"
			and inst.trappedbuild
			and trap.lootprefabs
			and trap.lootprefabs[1]
			and GLOBAL.STRINGS.NAMES[string.upper(trap.lootprefabs[1])]
		if bird_name then
			display_name = display_name .. ", caught " .. bird_name
		end
	end
	-- tooth traps and beemines
	local mine = inst.components.mine
	if mine then
		if mine.issprung then
			display_name = "sprung " .. display_name
		elseif mine.testtask then
			display_name = "Armed " .. display_name
		else
			display_name = "Deactivated " .. display_name
		end
	end
	if inst:HasTag("tree") then
		if inst:HasTag("stump") then
			display_name = display_name .. " stump"
		end
	end
	local pickable = inst.components.pickable
	if pickable then
		if not pickable:CanBePicked() then
			display_name = display_name .. ", picked"
		elseif
			(inst.prefab == "red_mushroom" or inst.prefab == "green_mushroom" or inst.prefab == "blue_mushroom")
			and not pickable.caninteractwith
		then
			display_name = display_name .. ", underground"
		end
	end
	if pickable and pickable:IsBarren() then
		display_name = "barren " .. display_name
	end
	display_name = describe_boulder(inst, display_name)
	local growth_stage_name = inst.components.growable and inst.components.growable:GetCurrentStageData().name
	-- skip growth stage for burnt
	if inst:HasTag("burnt") then
		display_name = "burnt " .. display_name
	elseif growth_stage_name and growth_stage_name ~= "normal" and not inst:HasTag("stump") then
		-- stage name always seems to be an adjective
		display_name = string.format("%s %s", growth_stage_name, display_name)
	end
	local burnable = inst.components.burnable
	if burnable and burnable:IsBurning() then
		display_name = "burning " .. display_name
	end
	-- crockpot
	local stewer = inst.components.stewer
	if stewer then
		if stewer.cooking then
			display_name = display_name .. ", cooking"
		elseif stewer.done and stewer.product then
			display_name = string.format(
				"%s, %s done",
				display_name,
				GLOBAL.STRINGS.NAMES[string.upper(stewer.product)] or "missing food name"
			)
		end
	end
	-- drying rack
	local dryer = inst.components.dryer
	if dryer then
		if dryer:IsDrying() and dryer.ingredient then
			display_name = string.format(
				"%s, drying %s",
				display_name,
				GLOBAL.STRINGS.NAMES[string.upper(dryer.ingredient)] or "missing food name"
			)
		elseif dryer:IsDone() then
			display_name = string.format(
				"%s, %s done",
				display_name,
				GLOBAL.STRINGS.NAMES[string.upper(dryer.product)] or "missing product name"
			)
		end
	end
	local harvestable = inst.components.harvestable
	if inst.prefab == "beebox" and harvestable then
		local produce = harvestable.produce

		if produce >= 6 then
			display_name = display_name .. ", full of honey"
		elseif produce >= 3 then
			display_name = display_name .. ", lots of honey"
		elseif produce >= 1 then
			display_name = display_name .. ", some honey"
		end
	end
	local crop = inst.components.crop
	if crop then
		if crop:IsReadyForHarvest() then
			local product_name = crop.product_prefab and GLOBAL.STRINGS.NAMES[string.upper(crop.product_prefab)]

			if product_name then
				display_name = display_name .. ", " .. product_name .. " ready"
			else
				display_name = display_name .. ", ready to harvest"
			end
		else
			local percent = math.floor(crop.growthpercent * 100 + 0.5)
			display_name = display_name .. ", " .. percent .. "% grown"
		end
	end
	local occupiable = inst.components.occupiable
	if occupiable and occupiable:IsOccupied() then
		local bird = occupiable.occupant
		if bird then
			local bird_name = GetDisplayName(bird)
			display_name = display_name .. ", occupied by " .. bird_name
		else
			display_name = display_name .. ", occupied"
		end
	end
	display_name = describe_heatrock_temp(inst, display_name)
	local lock = inst.components.lock
	if inst.prefab == "maxwelllock" and lock then
		-- nightmare lock
		if lock:IsLocked() then
			display_name = display_name .. ", locked"
		else
			display_name = display_name .. ", unlocked"
		end
	elseif inst.prefab == "diviningrodbase" and lock then
		-- divine rod holder
		if not lock:IsStuck() then
			display_name = display_name .. ", ready"
		elseif not lock:IsLocked() then
			display_name = display_name .. ", unlocked"
		end
	end
	if inst.prefab == "saltlick" then
		local finiteuses = inst.components.finiteuses
		if finiteuses then
			local percent = math.floor(finiteuses:GetPercent() * 100 + 0.5)
			display_name = string.format("%s, %d%% remaining", display_name, percent)
		end
	end
	-- character NPCS like pigmen, bunnymen, and merms have given names, obscuring what they are

	local name_prepend = nil
	local named = inst.components.named
	if named and #named.possiblenames > 0 then
		name_prepend = GLOBAL.STRINGS.NAMES[string.upper(inst.prefab)]
	end
	-- override name prepend for morphable and define for ones without named component
	if inst.beardlord then
		name_prepend = "beardlord"
	elseif inst:HasTag("werepig") then
		name_prepend = "werepig"
	elseif inst.prefab == "rabbit" and not inst.israbbit and not inst.iswinterrabbit then
		name_prepend = "beardling"
	elseif static_name_prepends[inst.prefab] then
		name_prepend = static_name_prepends[inst.prefab]
	end
	if name_prepend then
		display_name = name_prepend .. " " .. display_name
	end
	if static_name_appends[inst.prefab] then
		display_name = display_name .. ", " .. static_name_appends[inst.prefab]
	end
	-- gems visible in ancient statues
	if (inst.prefab == "ruins_statue_mage" or inst.prefab == "ruins_statue_head") and inst.gemmed then
		local gem_name = GLOBAL.STRINGS.NAMES[string.upper(inst.gemmed)]
		if gem_name then
			display_name = display_name .. ", contains " .. gem_name
		end
	end
	-- tallbird eggs
	local hatchable = inst.components.hatchable
	if hatchable then
		display_name = display_name
			.. (hatchable.toocold and ", too cold" or hatchable.toohot and ", too hot" or ", comfortable")
	end
	if inst.prefab == "beefalo" then
		-- can a beefalo prefab have this tag?
		if inst:HasTag("baby") then
			display_name = display_name .. ", baby"
		end
		local beard = inst.components.beard
		if beard and beard.bits == 0 and not inst:HasTag("baby") then
			display_name = display_name .. ", shaved"
		end
		local domesticatable = inst.components.domesticatable
		if domesticatable and domesticatable:IsDomesticated() then
			display_name = display_name .. ", domesticated"
		end
		local tendency_names = { ORNERY = "ornery", RIDER = "docile", PUDGY = "pudgy" }
		local tendency_name = inst.tendency and tendency_names[inst.tendency]
		if tendency_name then
			display_name = display_name .. ", " .. tendency_name
		end
		local mood = inst.components.mood
		local herdmember = inst.components.herdmember
		local herd = herdmember and herdmember:GetHerd()
		if (mood and mood:IsInMood()) or (herd and herd.components.mood and herd.components.mood:IsInMood()) then
			display_name = display_name .. ", in heat"
		end
	end
	local grower = inst.components.grower
	if grower then
		local fertility = grower:GetFertilePercent()
		if fertility <= 0 then
			display_name = display_name .. ", no fertility"
		elseif fertility <= 0.33 then
			display_name = display_name .. ", low fertility"
		elseif fertility <= 0.66 then
			display_name = display_name .. ", medium fertility"
		else
			display_name = display_name .. ", high fertility"
		end
	end
	if inst.prefab == "firepit" or inst.prefab == "campfire" then
		local fueled = inst.components.fueled

		if fueled then
			local fire_name = fire_names[fueled:GetCurrentSection()]

			if fire_name then
				display_name = display_name .. ", " .. fire_name
			end
		end
	elseif inst.prefab == "chester" then
		if inst.ChesterState == "SNOW" then
			display_name = "snow " .. display_name
		elseif inst.ChesterState == "SHADOW" then
			display_name = "shadow " .. display_name
		end
	elseif inst.prefab == "chester_eyebone" then
		local form_names = {
			SNOW = "snow",
			SHADOW = "shadow",
		}

		local form_name = form_names[inst.EyeboneState]

		if form_name then
			display_name = form_name .. " " .. display_name
		end

		local inventoryitem = inst.components.inventoryitem

		if inventoryitem then
			if inventoryitem.imagename == inst.closedEye then
				display_name = display_name .. ", closed"
			elseif inventoryitem.imagename == inst.openEye then
				display_name = display_name .. ", open"
			end
		end
	elseif inst.prefab == "cave_entrance" then
		if inst.open then
			display_name = display_name .. ", open"
		else
			local workable = inst.components.workable
			local total = GLOBAL.TUNING.ROCKS_MINE
			if workable and workable.workleft ~= nil then
				if workable.workleft < total / 3 then
					display_name = display_name .. ", heavily damaged"
				elseif workable.workleft < total * 2 / 3 then
					display_name = display_name .. ", damaged"
				end
			end
		end
	elseif inst.prefab == "pighouse" then
		display_name = display_name .. (inst.lightson and ", lit" or ", unlit")
	elseif inst.prefab == "lightningrod" and inst.charged then
		display_name = display_name .. ", charged"
	elseif inst.prefab == "fence_gate" then
		display_name = display_name .. (inst.isopen and ", open" or ", shut")
	elseif inst.prefab == "mound" and not inst.components.workable then
		display_name = display_name .. ", dug"
	elseif inst.prefab == "walrus_camp" then
		local occupied = inst.data and inst.data.occupied
		display_name = display_name .. (occupied and ", occupied" or ", unoccupied")
	elseif inst.prefab == "lureplant" then
		local shelf = inst.components.shelf
		if shelf and shelf.itemonshelf then
			local bait_name = GLOBAL.STRINGS.NAMES[string.upper(shelf.itemonshelf)] or "bait"
			display_name = display_name .. ", dangling " .. bait_name
		elseif inst.sg and inst.sg:HasStateTag("hiding") then
			display_name = display_name .. ", withdrawn"
		elseif inst.wakeinfo then
			display_name = display_name .. ", hibernating"
		end
	elseif inst.prefab == "pigking" and inst.components.trader and not inst.components.trader.enabled then
		-- trading with pig king is only disabled when he is sleeping at night
		display_name = display_name .. ", asleep"
	elseif inst.prefab == "animal_track" then
		display_name = display_name .. ", leading " .. get_animal_track_direction(inst)
	elseif inst.prefab == "cavelight" then
		-- show light from surface, can be used to farm crops and beekeeping
		local phase = GLOBAL.GetClock():GetPhase()
		-- to do: when light is hidden at night it should not appear in scanner
		if phase ~= "night" then
			display_name = display_name .. (phase == "day" and ", bright" or ", faint")
		end
	elseif inst.prefab == "insanityrock" or inst.prefab == "sanityrock" then
		if inst.AnimState:IsCurrentAnimation("idle_active") then
			display_name = display_name .. ", raised"
		elseif inst.AnimState:IsCurrentAnimation("idle_inactive") then
			display_name = display_name .. ", lowered"
		end
	elseif inst.prefab == "winterometer" then
		local temperature = GLOBAL.GetSeasonManager():GetCurrentTemperature()
		-- visually the meter only shows 0 to 35, but we'll show the real temperature because why not
		return string.format("%s, %d degrees celsius", display_name, temperature)
	elseif inst.prefab == "rainometer" then
		local probability = GLOBAL.GetSeasonManager():GetPOP()
		display_name = string.format("%s, %D%% chance of rain", display_name, math.floor(probability * 100))
	end

	-- touch stones and a few other things
	local activatable = inst.components.activatable
	if activatable and not activatable.inactive then
		display_name = display_name .. ", activated"
	end

	local workable = inst.components.workable

	if inst.prefab == "spiderhole" then
		if inst.broken then
			display_name = "broken " .. display_name

			if workable and workable.workleft <= GLOBAL.TUNING.SPILAGMITE_ROCK * 0.5 then
				display_name = display_name .. ", heavily damaged"
			end
		end
	else
		local total_work = get_total_work(inst)

		if workable and total_work and total_work > 0 then
			local workleft_percent = workable.workleft / total_work

			if workleft_percent < 1 / 3 then
				display_name = display_name .. ", heavily damaged"
			elseif workleft_percent < 2 / 3 then
				display_name = display_name .. ", damaged"
			end
		end
	end

	-- rock lobster growth
	local scaler = inst.components.scaler
	if scaler then
		display_name = string.format("%s, %.1f size", display_name, scaler.scale)
	end

	local inventory = inst.components.inventory
	if inventory then
		-- various neutrals can wear hats gifted by the player
		local hat = inst.components.inventory:GetEquippedItem(GLOBAL.EQUIPSLOTS.HEAD)
		if hat then
			display_name = string.format("%s, wearing %s", display_name, GetDisplayName(hat))
		end
	end

	if inst:HasTag("wall") then
		local health = inst.components.health

		if health then
			local percent = health:GetPercent()

			if percent <= 0.4 then
				display_name = display_name .. ", high damage"
			elseif percent <= 0.5 then
				display_name = display_name .. ", medium damage"
			elseif percent <= 0.99 then
				display_name = display_name .. ", low damage"
			end
		end
	end

	-- keep frozen at end since it sounds most natural when it's first adjective
	local freezable = inst.components.freezable
	if freezable and freezable:IsFrozen() then
		display_name = "frozen " .. display_name
	end

	return display_name
end

-- if these prefabs wouldn't have names, then they wouldn't appear on the scanner
GLOBAL.STRINGS.NAMES.SHADOWHAND = "shadow hand"
GLOBAL.STRINGS.NAMES.CAVELIGHT = "cave light"
GLOBAL.STRINGS.NAMES.PENGUIN_ICE = "Pengull Breeding Ground"

local minimap_name_prefixes = {
	pond = "frog",
	pond_mos = "mosquito",
	pond_cave = "cave",
}

-- minimap icons transmit less information than when the entities are on screen
local function get_minimap_icon_name(inst)
	local display_name = GetDisplayName(inst)
	local prefix = minimap_name_prefixes[inst.prefab]
	if prefix then
		display_name = prefix .. " " .. display_name
	end
	if inst:HasTag("tree") then
		if inst:HasTag("stump") then
			display_name = display_name .. " stump"
		elseif inst:HasTag("burnt") then
			display_name = "burnt " .. display_name
		end
	end
	display_name = describe_boulder(inst, display_name)
	return display_name
end

local function compute_pitch(x, z)
	local player = GLOBAL.GetPlayer()
	local px, _, pz = player.Transform:GetWorldPosition()

	-- Direction from player to object, with north positive.
	local dx = px - x
	local dz = pz - z

	local SEMITONES_SCALING = 1.8

	-- North = +scaling, South = -scaling, East/West = 0.
	local angle = math.atan2(dx, math.abs(dz))
	return (angle / (math.pi / 2)) * SEMITONES_SCALING
end

-- returns table with pitch modulated function that accepts sound and x, y,  and z
-- should only be called after game is loaded
local function create_3d_sound_player()
	local sound_player = {
		Play3DSound = function() end,
	}
	-- entity for playing scanner pings
	AddSimPostInit(function()
		local sound_entity = GLOBAL.CreateEntity()
		sound_entity:AddTag("FX")
		sound_entity.entity:AddTransform()
		sound_entity.entity:AddSoundEmitter()
		sound_entity.persists = false
		sound_entity.entity:SetCanSleep(false)

		sound_player.Play3DSound = function(sound, x, y, z)
			sound_entity.Transform:SetPosition(x, y, z)
			local semitone = compute_pitch(x, z)
			sound_entity.SoundEmitter:PlaySoundWithParams(sound, { pitch = semitone })
		end
	end)
	return sound_player
end

do -- report controller target
	local sound_player = create_3d_sound_player()
	local function PingControllerTarget(inst)
		if not inst then
			return
		end

		local x, y, z = inst.Transform:GetWorldPosition()
		sound_player.Play3DSound("dont_starve_access/scanner/ping_target", x, y, z)
	end

	local last_controller_target_line = nil
	local last_controller_target_inst = nil
	local original_UpdateControllerInteractionTarget = PlayerController.UpdateControllerInteractionTarget
	PlayerController.UpdateControllerInteractionTarget = function(self, ...)
		original_UpdateControllerInteractionTarget(self, ...)
		quarantined(function()
			if not self.controller_target then
				last_controller_target_inst = nil
				last_controller_target_line = nil
				return
			end

			if
				GetModConfigData("prefer_active_sonar_action_target")
				and not (self.controller_target.components.sonar and self.controller_target.components.sonar.on_radar)
				and not (self.controllertargetage and self.controllertargetage < 0.2)
			then
				local player_pos = GLOBAL.GetPlayer():GetPosition()
				local nearby_ents = GLOBAL.TheSim:FindEntities(
					player_pos.x,
					player_pos.y,
					player_pos.z,
					6,
					nil,
					{ "FX", "INLIMBO", "NOCLICK", "DECOR" }
				)
				local nearest_active = nil
				for _, inst in ipairs(nearby_ents) do
					if inst.components.sonar and inst.components.sonar.on_radar then
						local distsq = GLOBAL.distsq(player_pos, inst:GetPosition())
						if not nearest_active or nearest_active.distsq > distsq then
							nearest_active = { inst = inst, distsq = distsq }
						end
					end
				end
				if nearest_active then
					self.controller_target = nearest_active.inst
					self.controllertargetage = 0
				end
			end

			local main, alt = self:GetSceneItemControllerAction(self.controller_target)
			local inv_obj = self:GetCursorInventoryObject()
			local inv_action = inv_obj and self:GetItemUseAction(inv_obj, self.controller_target)

			-- replace inspect actions with action button action if possible
			-- if controller target doesn't have a scene action or item use on scene action, then it is inspect
			if not main and not alt and not inv_action then
				main = self:GetActionButtonAction()
				if main then
					self.controller_target = main.target
				else
					last_controller_target_inst = nil
					last_controller_target_line = nil
					return
				end
			end

			local new_controller_target_line = get_descriptive_name(self.controller_target)
			if main then
				new_controller_target_line = new_controller_target_line .. ", " .. main:GetActionString()
			end
			if alt then
				new_controller_target_line = new_controller_target_line .. ", alt " .. alt:GetActionString()
			end
			if inv_action then
				new_controller_target_line = string.format(
					"%s, %s %s",
					new_controller_target_line,
					GetDisplayName(inv_obj),
					inv_action:GetActionString()
				)
			end
			local target_changed = last_controller_target_inst ~= self.controller_target
			local line_changed = new_controller_target_line ~= last_controller_target_line
			if target_changed or line_changed then
				if line_changed then
					last_controller_target_line = new_controller_target_line
				end
				if target_changed then
					last_controller_target_inst = self.controller_target
				end
				Speak(new_controller_target_line, last_speech_was_controller_target)
				last_speech_was_controller_target = true
			end
			if target_changed and GetModConfigData("ping_controller_target") then
				PingControllerTarget(self.controller_target)
			end
		end)
	end
end

-- Read-only coordinate interfaces shared by placement mode and the scanner.
local GetAccessibilityPlacementCursorPosition = nil
local GetScannerCursorPosition = nil

local map_screen_open = false
local function is_world_map_open()
	return map_screen_open
end

do -- placement mode
	-- The cursor position belongs to the placement session, not to an individual
	-- placer entity. Keep it in world coordinates so it is independent of the player.
	local placement_mode_active = false
	local accessibility_placer_position = nil
	local placement_controller = nil
	local placement_direction_held = {}

	-- Remember the last validity state spoken during this placement session.
	-- nil means that the initial state has not yet been announced.
	local last_reported_placement_validity = nil

	local placement_direction_controls = {
		GLOBAL.CONTROL_INVENTORY_LEFT,
		GLOBAL.CONTROL_INVENTORY_RIGHT,
		GLOBAL.CONTROL_INVENTORY_UP,
		GLOBAL.CONTROL_INVENTORY_DOWN,
	}

	local original_controller_OnUpdate = PlayerController.OnUpdate
	local original_placer_OnUpdate = Placer.OnUpdate

	local function IsCurrentPlacementPlacer(controller, placer_inst)
		return controller ~= nil
			and placer_inst ~= nil
			and (controller.placer == placer_inst or controller.deployplacer == placer_inst)
	end

	local adapting_native_placer_update = false
	local MAX_PLACEMENT_DISTANCE = VISIBLE_RANGE - 5
	local MAX_PLACEMENT_DISTANCE_SQ = MAX_PLACEMENT_DISTANCE * MAX_PLACEMENT_DISTANCE

	local function GetHorizontalDistanceSq(x1, z1, x2, z2)
		local dx = x2 - x1
		local dz = z2 - z1
		return dx * dx + dz * dz
	end

	local function GetActivePlacementPlacer()
		if placement_controller == nil then
			return nil
		end
		-- PlayerController uses the recipe placer in preference to a deploy
		-- placer. The same precedence determines the active grid policy.
		return placement_controller.placer or placement_controller.deployplacer
	end

	local function ResolveAccessibilityGridPosition(placer_component, position)
		local point = GLOBAL.Vector3(position.x, position.y, position.z)
		if placer_component.snap_to_tile and GLOBAL.GetWorld().Map then
			return GLOBAL.Vector3(GLOBAL.GetWorld().Map:GetTileCenterPoint(point:Get()))
		elseif not placer_component.snap_to_tile or placer_component.snap_to_meters then
			return GLOBAL.Vector3(math.floor(point.x) + 0.5, 0, math.floor(point.z) + 0.5)
		end
		return point
	end

	-- Run the game's own update with a temporary world-position input. All
	-- shared input methods and temporary component flags are restored before
	-- control returns to the game, including when native code raises an error.
	local function UpdateAccessibilityPlacer(placer_inst, dt)
		if
			not placement_mode_active
			or not accessibility_placer_position
			or not IsCurrentPlacementPlacer(placement_controller, placer_inst)
			or placer_inst == nil
			or not placer_inst:IsValid()
		then
			return
		end

		local placer_component = placer_inst.components.placer
		if not placer_component then
			return
		end

		local position = accessibility_placer_position
		local resolved_position = ResolveAccessibilityGridPosition(placer_component, position)
		local original_input = GLOBAL.Input
		local original_theinput = GLOBAL.TheInput
		local original_snap_to_meters = placer_component.snap_to_meters
		local original_selected_pos = placer_component.selected_pos

		-- Do not let a nested update run while the shared input globals are
		-- temporarily adapted for another placer.
		if adapting_native_placer_update then
			return
		end

		adapting_native_placer_update = true
		local success, result = GLOBAL.pcall(function()
			if placer_inst.parent ~= nil then
				placer_inst.parent:RemoveChild(placer_inst)
			end

			-- Use short-lived proxies rather than assigning methods directly:
			-- the engine may expose these input objects as userdata.
			GLOBAL.Input = GLOBAL.setmetatable({
				GetWorldPosition = function()
					return resolved_position
				end,
			}, {
				__index = function(_, key)
					local value = original_input[key]
					if type(value) == "function" then
						return function(_, ...)
							return value(original_input, ...)
						end
					end
					return value
				end,
			})
			GLOBAL.TheInput = GLOBAL.setmetatable({
				ControllerAttached = function()
					return false
				end,
			}, {
				__index = function(_, key)
					local value = original_theinput[key]
					if type(value) == "function" then
						return function(_, ...)
							return value(original_theinput, ...)
						end
					end
					return value
				end,
			})
			-- A selected_pos, when present, takes precedence over Input in native
			-- placeTestFn handling. Temporarily align it with the same resolved cell.
			placer_component.selected_pos = resolved_position
			if not placer_component.snap_to_tile then
				placer_component.snap_to_meters = true
			end

			return original_placer_OnUpdate(placer_component, dt)
		end)

		GLOBAL.Input = original_input
		GLOBAL.TheInput = original_theinput
		placer_component.snap_to_meters = original_snap_to_meters
		placer_component.selected_pos = original_selected_pos
		adapting_native_placer_update = false

		if not success then
			error(result)
		end

		local actual_position = placer_inst:GetPosition()
		accessibility_placer_position = {
			x = actual_position.x,
			y = actual_position.y,
			z = actual_position.z,
		}

		if
			last_reported_placement_validity == nil
			or last_reported_placement_validity ~= placer_component.can_build
		then
			last_reported_placement_validity = placer_component.can_build
			Speak(placer_component.can_build and "placement position valid" or "placement position invalid")
		end
	end

	-- Read-only interface for the scanner. A nil first return value means
	-- there is no active placement cursor.
	GetAccessibilityPlacementCursorPosition = function()
		if not placement_mode_active or not accessibility_placer_position then
			return nil
		end

		local position = accessibility_placer_position
		return position.x, position.y, position.z
	end

	-- Cursor mutation stays inside this placement-mode block.
	local function SetAccessibilityPlacementPosition(x, y, z)
		if not placement_mode_active or not placement_controller then
			return false
		end

		accessibility_placer_position = { x = x, y = y, z = z }
		local placer_inst = placement_controller.placer
		if placer_inst and placer_inst:IsValid() and placer_inst.components.placer then
			placer_inst.components.placer:OnUpdate(0)
		end

		local deployplacer_inst = placement_controller.deployplacer
		if
			deployplacer_inst
			and deployplacer_inst ~= placer_inst
			and deployplacer_inst:IsValid()
			and deployplacer_inst.components.placer
		then
			deployplacer_inst.components.placer:OnUpdate(0)
		end
		return true
	end

	-- Home: return the placement cursor to the player's current world position.
	AddHotkeyHandler(GLOBAL.KEY_HOME, function()
		if is_world_map_open() then
			return
		end
		if not placement_mode_active then
			Speak("placement mode is not active")
			return
		end

		local player = GLOBAL.GetPlayer()
		if not player then
			return
		end

		local x, y, z = player.Transform:GetWorldPosition()
		if SetAccessibilityPlacementPosition(x, y, z) then
			Speak("placement cursor reset to player position")
		end
	end)

	-- End: move the placement cursor to the scanner's current target.
	AddHotkeyHandler(GLOBAL.KEY_END, function()
		if is_world_map_open() then
			return
		end
		if not placement_mode_active then
			Speak("placement mode is not active")
			return
		end

		local x, y, z = GetScannerCursorPosition()
		if x == nil then
			Speak("scanner has no valid target")
			return
		end

		local player = GLOBAL.GetPlayer()
		local active_placer = GetActivePlacementPlacer()
		local active_component = active_placer and active_placer.components.placer
		if not player or not active_component then
			return
		end

		-- Validate the final grid-resolved destination, not the raw scanner
		-- coordinates, because snapping can move the target.
		local destination = ResolveAccessibilityGridPosition(active_component, {
			x = x,
			y = y,
			z = z,
		})
		local player_x, _, player_z = player.Transform:GetWorldPosition()
		if GetHorizontalDistanceSq(player_x, player_z, destination.x, destination.z) > MAX_PLACEMENT_DISTANCE_SQ then
			Speak("scanner cursor is too far away")
			return
		end

		if SetAccessibilityPlacementPosition(destination.x, destination.y, destination.z) then
			Speak("placement cursor moved to scanner target")
		end
	end)

	local function IsPlacementDirectionControl(control)
		return control == GLOBAL.CONTROL_INVENTORY_LEFT
			or control == GLOBAL.CONTROL_INVENTORY_RIGHT
			or control == GLOBAL.CONTROL_INVENTORY_UP
			or control == GLOBAL.CONTROL_INVENTORY_DOWN
	end

	-- FrontEnd receives controls before the general input handlers. Consume
	-- placement directions here so they never reach focused inventory widgets
	-- or PlayerController's general control handler.
	local function HandlePlacementDirectionInput(controller, control, down)
		if not IsPlacementDirectionControl(control) then
			return false
		end

		local is_held = placement_direction_held[control] == true
		local should_consume = placement_mode_active or is_held
		if not should_consume then
			return false
		end

		quarantined(function()
			if not down then
				placement_direction_held[control] = nil
				return
			end

			if placement_direction_held[control] then
				return
			end

			placement_direction_held[control] = true
			-- IsEnabled() is deliberately not used here: it returns false while
			-- the controller inventory is open, which is when these directions
			-- must be diverted away from inventory focus.
			if
				controller == nil
				or not controller.enabled
				or GLOBAL.IsPaused()
				or not accessibility_placer_position
			then
				return
			end

			local position = accessibility_placer_position
			local active_placer = GetActivePlacementPlacer()
			local active_component = active_placer and active_placer.components.placer
			local step = active_component and active_component.snap_to_tile and GLOBAL.TILE_SCALE or 1
			local next_x = position.x
			local next_z = position.z
			-- In this world coordinate system, +x is south and -x is north;
			-- +z is east and -z is west. Map screen-relative controls accordingly.
			if control == GLOBAL.CONTROL_INVENTORY_LEFT then
				next_z = next_z - step
			elseif control == GLOBAL.CONTROL_INVENTORY_RIGHT then
				next_z = next_z + step
			elseif control == GLOBAL.CONTROL_INVENTORY_UP then
				next_x = next_x - step
			elseif control == GLOBAL.CONTROL_INVENTORY_DOWN then
				next_x = next_x + step
			end

			-- Reject an out-of-range step before changing the cursor or running
			-- the native placer update. The session remains active in place.
			local player = GLOBAL.GetPlayer()
			if player then
				local player_x, _, player_z = player.Transform:GetWorldPosition()
				local candidate = ResolveAccessibilityGridPosition(active_component or {}, {
					x = next_x,
					y = position.y,
					z = next_z,
				})
				if
					GetHorizontalDistanceSq(player_x, player_z, candidate.x, candidate.z)
					> MAX_PLACEMENT_DISTANCE_SQ
				then
					Speak("too far")
					return
				end
			end

			accessibility_placer_position = { x = next_x, y = position.y, z = next_z }

			-- Let the native update resolve the new cursor cell and refresh validity.
			if controller.placer then
				UpdateAccessibilityPlacer(controller.placer, 0)
			end
			if controller.deployplacer and controller.deployplacer ~= controller.placer then
				UpdateAccessibilityPlacer(controller.deployplacer, 0)
			end
		end)

		-- Returning true makes FrontEnd stop dispatching this control event.
		return true
	end

	local function IsAnyPlacementDirectionHeld()
		for _, control in ipairs(placement_direction_controls) do
			if placement_direction_held[control] then
				return true
			end
		end
		return false
	end

	-- InventoryBar polls physical key state independently of FrontEnd event
	-- dispatch. Its CursorNav method cancels deploy placement before changing
	-- the selected slot, so prevent that navigation while placement owns the
	-- directional controls (and until a held direction key is released).
	local InventoryBar = require("widgets/inventorybar")
	local original_InventoryBar_CursorNav = InventoryBar.CursorNav
	if original_InventoryBar_CursorNav and not InventoryBar.dsa_placement_cursor_nav_hooked then
		InventoryBar.dsa_placement_cursor_nav_hooked = true
		InventoryBar.CursorNav = function(self, dir, same_container_only, ...)
			if placement_mode_active or IsAnyPlacementDirectionHeld() then
				return false
			end
			return original_InventoryBar_CursorNav(self, dir, same_container_only, ...)
		end
	end

	-- Intercept on the active FrontEnd instance. Input:OnControl calls
	-- GLOBAL.TheFrontEnd:OnControl before dispatching to general handlers.
	-- Returning true here prevents both focused inventory widgets and
	-- PlayerController's general control handler from receiving the event.
	-- TheFrontEnd is not constructed when modmain.lua is first evaluated.
	-- Install this hook during GamePostInit, when GLOBAL.TheFrontEnd exists.
	AddGamePostInit(function()
		local the_front_end = GLOBAL.TheFrontEnd
		if the_front_end == nil or the_front_end.OnControl == nil then
			return
		end

		if the_front_end.dsa_placement_control_hooked then
			return
		end

		the_front_end.dsa_placement_control_hooked = true
		local original_frontend_OnControl = the_front_end.OnControl
		the_front_end.OnControl = function(self, control, down, ...)
			if HandlePlacementDirectionInput(placement_controller, control, down) then
				return true
			end
			return original_frontend_OnControl(self, control, down, ...)
		end
	end)

	-- Adapt only placers owned by the active accessibility session. All other
	-- placers continue through the original game update without modification.
	Placer.OnUpdate = function(self, dt)
		if placement_mode_active and IsCurrentPlacementPlacer(placement_controller, self.inst) then
			return UpdateAccessibilityPlacer(self.inst, dt)
		end
		return original_placer_OnUpdate(self, dt)
	end

	PlayerController.OnUpdate = function(self, ...)
		local result = original_controller_OnUpdate(self, ...)

		quarantined(function()
			local current_placer_exists = self.placer ~= nil or self.deployplacer ~= nil
			if current_placer_exists ~= placement_mode_active then
				placement_mode_active = current_placer_exists
				if placement_mode_active then
					placement_controller = self
					last_reported_placement_validity = nil
					local x, y, z = self.inst.Transform:GetWorldPosition()
					accessibility_placer_position = { x = x, y = y, z = z }

					-- If a direction key was already held when placement began,
					-- require its release before accepting another movement step.
					for _, direction_control in ipairs(placement_direction_controls) do
						if GLOBAL.TheInput:IsControlPressed(direction_control) then
							placement_direction_held[direction_control] = true
						else
							placement_direction_held[direction_control] = nil
						end
					end

					Speak("entered placement mode")

					-- The controller may have created and initially updated the placer
					-- before this session was detected. Run one placer update now that
					-- the accessibility position is available, so validation uses it.
					if self.placer and self.placer.components.placer then
						UpdateAccessibilityPlacer(self.placer, 0)
					end
					if self.deployplacer and self.deployplacer.components.placer then
						UpdateAccessibilityPlacer(self.deployplacer, 0)
					end
				else
					accessibility_placer_position = nil
					placement_controller = nil
					last_reported_placement_validity = nil
					Speak("exited placement mode")
				end
			end

			if placement_mode_active then
				placement_controller = self
				local player_x, _, player_z = self.inst.Transform:GetWorldPosition()
				local cursor = accessibility_placer_position
				if
					cursor
					and GetHorizontalDistanceSq(player_x, player_z, cursor.x, cursor.z) > MAX_PLACEMENT_DISTANCE_SQ
				then
					-- Use the game's cancellation paths so controller state and
					-- placer entities are cleared natively. The normal session
					-- transition announces the exit on the following update.
					if self.placer then
						self:CancelPlacement()
					end
					if self.deployplacer then
						self:CancelDeployPlacement()
					end
				end
			end
		end)

		return result
	end
end

local persisted_per_map_states = {}
-- must be called before world loaded
-- state_name is key saved on world inst
-- initial_value is what it is initialized to when nothing in save file
local function AddPersistedPerMapState(state_name, initial_value)
	table.insert(persisted_per_map_states, { initial_value = initial_value, state_name = state_name })
end
AddPrefabPostInit("world", function(world)
	for _, state_info in ipairs(persisted_per_map_states) do
		world[state_info.state_name] = state_info.initial_value
	end
	local original_OnSave = world.OnSave
	world.OnSave = function(inst, data)
		for _, state_info in ipairs(persisted_per_map_states) do
			data[state_info.state_name] = inst[state_info.state_name]
		end
		if original_OnSave then
			return original_OnSave(inst, data)
		end
	end
	local original_OnLoad = world.OnLoad
	world.OnLoad = function(inst, data)
		for _, state_info in ipairs(persisted_per_map_states) do
			if data[state_info.state_name] then
				inst[state_info.state_name] = data[state_info.state_name]
			end
		end
		if original_OnLoad then
			return original_OnLoad(inst, data)
		end
	end
end)

-- speak when player completes relevant stuff
-- and announce when area changed
local last_area = nil
AddPlayerPostInit(function(inst)
	if not inst.components.updatecallback then
		inst:AddComponent("updatecallback")
	end
	-- track all items given to player's inventory this frame
	local given = {}
	local inventory = inst.components.inventory
	if inventory then
		local GiveItem = inventory.GiveItem
		inventory.GiveItem = function(self, item, ...)
			quarantined(function()
				local name = GetDisplayName(item)
				given[name] = (given[name] or 0)
					+ (item.components.stackable and item.components.stackable.stacksize or 1)
			end)
			return GiveItem(self, item, ...)
		end
	end
	-- report all given items once per frame
	inst.components.updatecallback:AddOnUpdateFn(function()
		if GLOBAL.next(given) then
			local given_copy = given
			given = {}
			local message_parts = {}
			local i = 1
			for name, quantity in pairs(given_copy) do
				message_parts[i] = quantity > 1 and (name .. " x " .. quantity) or name
				i = i + 1
			end
			Speak("got " .. table.concat(message_parts, ", "), false)
		end
	end)

	inst:ListenForEvent("oneat", function(inst, data)
		local food = data.food
		Speak("Ate " .. GetDisplayName(food), false)
	end)
	inst:ListenForEvent("saddle", function(inst, data)
		Speak("Riding " .. GetDisplayName(data.target), false)
	end)
	inst:ListenForEvent("dropitem", function(inst, data)
		local item = data.item
		local amount = item.components.stackable and item.components.stackable:StackSize() or 1
		Speak("dropped " .. GetDisplayName(item) .. (amount > 1 and " x " .. tostring(amount) or ""), false)
	end)
	inst:ListenForEvent("unequip", function(inst, data)
		Speak("unequipped " .. GetDisplayName(data.item), false)
	end)
	inst:ListenForEvent("equip", function(inst, data)
		Speak("equipped " .. GetDisplayName(data.item), false)
	end)

	inst:ListenForEvent("changearea", function(_, area)
		-- for now just announce the in game id for the node type
		-- treat "background" areas as nil and announce what has been left instead
		if area.type ~= last_area then
			if area.type == "background" then
				if last_area then
					Speak("left " .. last_area)
				end
				last_area = nil
			else
				Speak("entered " .. tostring(area.type))
				last_area = area.type
			end
		end
	end)
end)

-- track visited areas
AddPersistedPerMapState("dsa_visited_areas", { visited_node_ids = {} })
-- for faster adjacent node lookups
local node_edge_map = {}
AddSimPostInit(function()
	-- generate node edge map
	for _, edge in ipairs(GLOBAL.GetWorld().topology.edges) do
		node_edge_map[edge.n1] = node_edge_map[edge.n1] or {}
		node_edge_map[edge.n2] = node_edge_map[edge.n2] or {}
		node_edge_map[edge.n1][edge.n2] = true
		node_edge_map[edge.n2][edge.n1] = true
	end
end)
AddPlayerPostInit(function(player)
	player:ListenForEvent("changearea", function(inst, area)
		local world = GLOBAL.GetWorld()
		if not world then
			print("mod error: world not available inside player:ListenForEvent('changearea')")
			return
		end
		if not world.dsa_visited_areas.visited_node_ids[area.id] then
			world.dsa_visited_areas.visited_node_ids[area.idx] = true
		end
	end)
end)

local function IsCtrlDown()
	return GLOBAL.TheInput:IsKeyDown(GLOBAL.KEY_CTRL)
end

local function IsShiftDown()
	return GLOBAL.TheInput:IsKeyDown(GLOBAL.KEY_SHIFT)
end

-- hotkey for announcing time
AddHotkeyHandler(GLOBAL.KEY_T, function()
	local player = GLOBAL.GetPlayer()
	if not player then
		return
	end
	local controls = player.HUD and player.HUD.controls
	if not controls then
		return
	end

	if not controls.clock:IsVisible() then
		-- clock UI is unavailable, most likely inside a cave
		-- don't tell player the time since a sighted player is unable to see it
		Speak("can't tell what time it is. Are you in a cave?")
		return
	end

	local clock = GLOBAL.GetClock()
	if not clock then
		return
	end
	local day_number = clock.numcycles + 1
	local phase = clock.phase -- night, dusk, day, etc.
	local normalizedTime = clock:GetNormTime()

	-- 2 segs = 1 minute, 16 segs per day
	local total_seconds = math.floor(normalizedTime * 8 * 60)

	local minutes = math.floor(total_seconds / 60)
	local seconds = total_seconds % 60

	local message = tostring(minutes) .. ":" .. tostring(seconds) .. ", " .. phase .. " " .. tostring(day_number)

	local moon_anim_state = controls.clock.moonanim:GetAnimState()
	-- if moon on clock is visible, report it
	if moon_anim_state:IsCurrentAnimation("trans_out") or moon_anim_state:IsCurrentAnimation("idle") then
		local mp = clock:GetMoonPhase()
		local moon_phase_texts = {
			full = "full moon",
			quarter = "quarter moon",
			new = "new moon",
			threequarter = "three quarter moon",
			half = "half moon",
		}
		local moon_text = moon_phase_texts[mp]
		if moon_text then
			message = message .. ", " .. moon_text
		end
	end

	-- report number of empty inventory slots
	local inv = controls.inv
	local num_empty = 0
	local function count(slots)
		for _, slot in ipairs(slots) do
			if not (slot.tile and slot.tile.item) then
				num_empty = num_empty + 1
			end
		end
	end
	count(inv.inv)
	count(inv.backpackinv)
	message = message .. ", " .. num_empty .. " empty inventory slots"

	Speak(message)
end)

local function AddStatReporter(key, stat, currval, maxval)
	local current_value = currval or "current"
	local max_value = maxval or "max"
	AddHotkeyHandler(key, function()
		local player = GLOBAL.GetPlayer()
		if not player then
			return
		end

		local stat_component = player.components[stat]
		if not stat_component then
			return
		end

		Speak(math.floor(stat_component[current_value]) .. " of " .. stat_component[max_value] .. " " .. stat)
	end)
end

AddStatReporter(GLOBAL.KEY_H, "health", "currenthealth", "maxhealth")
AddStatReporter(GLOBAL.KEY_J, "sanity")
AddStatReporter(GLOBAL.KEY_K, "hunger")

local entities_on_radar = {}

local inventory_item_sonar_sound = "dont_starve_access/sonar/loot"
local harvestable_sonar_sound = "dont_starve_access/sonar/harvestable"
local sonar_sounds = (function()
	local sonar_prefix = "dont_starve_access/sonar/"
	local sapling_sound = sonar_prefix .. "sapling"
	local tree_sound = sonar_prefix .. "evergreen"
	local boulder_sound = sonar_prefix .. "boulder"
	local marble_sound = sonar_prefix .. "marble"
	local tracking_sound = sonar_prefix .. "animaltrack"
	local teleportado_part_sound = sonar_prefix .. "teleportado_part"
	local pond_sound = sonar_prefix .. "pond"
	return {
		grass = sonar_prefix .. "grass",
		sapling = sapling_sound,
		marsh_bush = sapling_sound,
		berrybush = sonar_prefix .. "berrybush",
		evergreen = tree_sound,
		marsh_tree = tree_sound,
		carrot_planted = sonar_prefix .. "carrot_planted",
		red_mushroom = "dont_starve_access/sonar/mushroom",
		green_mushroom = "dont_starve_access/sonar/mushroom",
		blue_mushroom = "dont_starve_access/sonar/mushroom",
		seeds = sonar_prefix .. "seeds",
		rabbithole = sonar_prefix .. "rabbit_hole",
		flint = sonar_prefix .. "flint",
		rocks = sonar_prefix .. "rocks",
		goldnugget = sonar_prefix .. "goldnugget",
		rock1 = boulder_sound,
		rock2 = boulder_sound,
		rock_flintless = boulder_sound,
		stalagmite = boulder_sound,
		statueharp = marble_sound,
		statuemaxwellstatueharp = marble_sound,
		marbletree = marble_sound,
		marblepillar = marble_sound,
		animal_track = tracking_sound,
		dirtpile = tracking_sound,
		teleportato_box = teleportado_part_sound,
		teleportato_crank = teleportado_part_sound,
		teleportato_potato = teleportado_part_sound,
		teleportato_base = teleportado_part_sound,
		livingtree = sonar_prefix .. "livingtree",
		mound = sonar_prefix .. "tomb",
		chester_eyebone = sonar_prefix .. "eyebone",
		reeds = sonar_prefix .. "reeds",
		resurrectionstone = sonar_prefix .. "resurrectionstone",
		flower = sonar_prefix .. "flower",
		flower_evil = sonar_prefix .. "evilflower",
		pond = pond_sound,
		pondmos = pond_sound,
		pondcave = pond_sound,
	}
end)()

-- prefabs that are similar to each other enough that they should be treated the same for sonar toggling
local sonar_prefab_synonyms = {
	BERRYBUSH2 = "berrybush",
	stalagmite_full = "stalagmite",
	stalagmite_med = "stalagmite",
	stalagmite_low = "stalagmite",
	rock_flintless_low = "rock_flintless",
	rock_flintless_med = "rock_flintless",
	teleportato_checkmate = "teleportato_base",
}

-- inventory items and harvestables are active by default
-- other prefabs have to be explicitly marked active
local activated_sonar_prefabs = to_set({
	"berrybush",
	"carrot_planted",
	"grass",
	"sapling",
	"resurrectionstone",
	"red_mushroom",
	"green_mushroom",
	"blue_mushroom",
})

-- takes precedence over activated set
-- meant for inventory items and harvestables which are active by default
local disabled_sonar_prefabs = to_set({ "spoiled_food" })

local function is_harvestable(inst)
	local player = GLOBAL.GetPlayer()
	if not player then
		return false
	end
	for name, comp in pairs(inst.components) do
		-- disregard bird cage since it's not a real harvest action
		if comp.CollectSceneActions and name ~= "occupiable" then
			local actions = {}
			-- assume harvest is always left click action
			comp:CollectSceneActions(player, actions)
			for _, action in ipairs(actions) do
				if action == GLOBAL.ACTIONS.HARVEST then
					return true
				end
			end
		end
	end
	return false
end

local function normalize_sonar_prefab(inst)
	return sonar_prefab_synonyms[inst.prefab] or inst.prefab
end

local function get_sonar_sound(inst)
	return sonar_sounds[normalize_sonar_prefab(inst)]
		or inst.components.inventoryitem and not inst.components.locomotor and inventory_item_sonar_sound
		or is_harvestable(inst) and harvestable_sonar_sound
end

-- Sound Tweaking Studio: build a deterministic, de-duplicated catalogue from
-- the sound event values already used by the sonar feature.
local function BuildSonarSoundCatalogue()
	local prefix = "dont_starve_access/sonar/"
	local seen = {}
	local sounds = {}

	for _, sound_event in pairs(sonar_sounds) do
		if type(sound_event) == "string" and not seen[sound_event] then
			seen[sound_event] = true
			local label = sound_event
			if string.sub(label, 1, #prefix) == prefix then
				label = string.sub(label, #prefix + 1)
			end
			label = string.gsub(label, "%s+$", "")
			table.insert(sounds, {
				sound = sound_event,
				label = label,
			})
		end
	end

	table.sort(sounds, function(a, b)
		return a.label < b.label
	end)

	return sounds
end

AddHotkeyHandler(GLOBAL.KEY_F10, function()
	if IsCtrlDown() and IsShiftDown() then
		local active_screen = GLOBAL.TheFrontEnd:GetActiveScreen()
		if active_screen == nil or active_screen.name ~= "SoundTweakingScreen" then
			GLOBAL.TheFrontEnd:PushScreen(SoundTweakingScreen(BuildSonarSoundCatalogue()))
		end
	end
end)

local function CanPlayerSeeTarget(inst)
	local player = GLOBAL.GetPlayer()
	return inst:IsValid()
		and player ~= nil
		and GLOBAL.CanEntitySeeTarget(player, inst)
		and (inst.prefab ~= "fireflies" or inst.lighton)
		and (not inst.sg or not inst.sg:HasStateTag("invisible"))
end

-- cache of minimap visible entities
-- DS doesn't seem to provide any way to check if a given entity is revealed on the map
-- so I am approximating by using my visited nodes feature
local all_map_entities = nil
-- compute all visible map entities when map screen is opened
local function compute_visible_world_map_entities()
	local world = GLOBAL.GetWorld()
	local player = GLOBAL.GetPlayer()
	local x, y, z = player.Transform:GetWorldPosition()
	local ents = GLOBAL.TheSim:FindEntities(x, y, z, 1000, nil, { "INLIMBO", "FX" })
	local on_minimap = {}
	local n = 1
	for i = 1, #ents do
		local ent = ents[i]
		if ent.MiniMapEntity then
			-- check if on visited node
			local x, _, z = ent.Transform:GetWorldPosition()
			local belongs_to_node = false
			for idx, node in ipairs(world.topology.nodes) do
				if GLOBAL.TheSim:WorldPointInPoly(x, z, node.poly) then
					belongs_to_node = true
					if world.dsa_visited_areas.visited_node_ids[idx] then
						on_minimap[n] = ent
						n = n + 1
					end
					break
				end
			end
			if not belongs_to_node then
				-- ther is a small chance the entity doesn't fall on any node
				-- check closest node instead
				local node_distsq = {}
				local x1, _, y1 = ent.Transform:GetWorldPosition()
				for idx, node in ipairs(world.topology.nodes) do
					local x2, y2 = GLOBAL.unpack(node.cent)
					node_distsq[idx] = { idx = idx, distsq = GLOBAL.distsq(x1, y1, x2, y2) }
				end
				table.sort(node_distsq, function(a, b)
					return a.distsq < b.distsq
				end)
				-- consider adding a range check
				local closest_node = node_distsq[1].idx
				if world.dsa_visited_areas.visited_node_ids[closest_node] then
					on_minimap[n] = ent
					n = n + 1
				end
			end
		end
	end
	all_map_entities = on_minimap
end

-- scanner
do
	local mineral_prefabs = {
		rocks = true,
		flint = true,
		goldnugget = true,
		nitre = true,
		rock1 = true,
		rock2 = true,
		rock_flintless_low = true,
		rock_flintless_med = true,
		rock_flintless = true,
		marble = true,
		marbletree = true,
		marbletree1 = true,
		marbletree2 = true,
		marbletree3 = true,
		marbletree4 = true,
		marblepillar = true,
		redgem = true,
		bluegem = true,
		greengem = true,
		yellowgem = true,
		orangegem = true,
		purplegem = true,
		stalagmite_full = true,
		stalagmite_med = true,
		stalagmite_low = true,
		stalagmite = true,
	}

	local everything_category = { name = "everything" }
	local minerals_category = {
		name = "minerals",
		filter = function(inst)
			return mineral_prefabs[inst.prefab] ~= nil
		end,
	}
	local structures_category = {
		name = "structures",
		must_have_one_of_tags = { "structure" },
	}
	local trapping_category = {
		name = "trapping",
		filter = function(inst)
			return inst.prefab == "rabbithole" or inst:HasTag("trap")
		end,
	}
	local local_scanner_categories = {
		everything_category,
		{
			name = "pickable",
			filter = function(inst)
				return inst.components.pickable and inst.components.pickable:CanBePicked()
					or inst.components.inventoryitem and inst.components.inventoryitem.canbepickedup
			end,
		},
		{
			name = "creatures",
			must_have_one_of_tags = {
				"animal",
				"monster",
				"bird",
				"insect",
				"smallcreature",
				"largecreature",
				"character",
				"king",
				"shadowhand",
			},
		},
		structures_category,
		trapping_category,
		minerals_category,
		{
			name = "lights",
			filter = function(inst)
				return inst.Light and inst.Light:IsEnabled()
					or inst.components.burnable and inst.components.burnable.burning
			end,
		},
		{
			name = "radar",
			filter = function(inst)
				local sonar = inst.components.sonar
				return sonar and sonar.on_radar
			end,
		},
	}

	local world_scanner_categories = {
		everything_category,
		{
			name = "trees",
			must_have_one_of_tags = { "tree" },
		},
		structures_category,
		trapping_category,
		minerals_category,
		{
			name = "backpacks",
			filter = function(inst)
				local container = inst.components.container
				return container and container.type == "pack"
			end,
		},
		{
			name = "fishing",
			filter = function(inst)
				return inst.components.fishable
			end,
		},
		{
			name = "doors",
			filter = function(inst)
				return inst.prefab == "cave_entrance" or inst.components.teleporter or inst.prefab == "adventure_portal"
			end,
		},
	}
	local scanner_state = {
		categories = local_scanner_categories,
		selected_category_index = 1,
		-- this is the category selected by the main scanner key
		navigated_category_index = 1,
	}
	local saved_local_scanner_state = nil

	-- preload entities and swap states when open map
	AddClassPostConstruct("screens/mapscreen", function(self)
		-- after construction, world map is visible
		map_screen_open = true
		saved_local_scanner_state = scanner_state
		scanner_state = {
			categories = world_scanner_categories,
			selected_category_index = 1,
			-- this is the category selected by the main scanner key
			navigated_category_index = 1,
		}
		Speak("opening world map")
		compute_visible_world_map_entities()

		-- swap back scanner state when map screen is popped
		local OnDestroy = self.OnDestroy
		self.OnDestroy = function(self)
			if OnDestroy then
				OnDestroy(self)
			end
			quarantined(function()
				map_screen_open = false
				scanner_state = saved_local_scanner_state
			end)
		end
	end)

	-- bookmarks and unexplored are the last categories and don't contain game entities
	local NUM_SPECIAL_CATEGORIES = 2
	local function is_bookmarks_category_selected()
		return scanner_state.selected_category_index == #scanner_state.categories + 1
	end
	local function is_unexplored_category_selected()
		return scanner_state.selected_category_index == #scanner_state.categories + 2
	end
	-- quickmarks are their own special category that isn't navigated to when switching scanner categories
	local function is_quickmark_selected()
		return scanner_state.selected_category_index == -1
	end

	local function get_cursor_coords(ent)
		local ent = ent or scanner_state.selected_ent
		if is_bookmarks_category_selected() or is_quickmark_selected() then
			return ent.x, ent.y, ent.z
		elseif is_unexplored_category_selected() then
			local cent = ent.node.cent
			return cent[1], 0, cent[2]
		else
			return ent.Transform:GetWorldPosition()
		end
	end

	local function is_scanner_cursor_valid()
		local selected_ent = scanner_state.selected_ent
		return selected_ent
			and (
				is_bookmarks_category_selected()
				or is_quickmark_selected()
				or is_unexplored_category_selected()
				or (is_world_map_open() or CanPlayerSeeTarget(selected_ent)) and not selected_ent:HasTag("INLIMBO")
			)
	end

	-- Read-only interface for placement mode. Return nil when there is no
	-- selected scanner target or when its target has no world coordinates.
	GetScannerCursorPosition = function()
		if not is_scanner_cursor_valid() or is_world_map_open() then
			return nil
		end
		return get_cursor_coords()
	end

	-- Scanner distances use the placement cursor when active, otherwise player.
	-- while world map is open, the user can change the reference point arbitrarily and it is stored in scanner_state
	local function GetScannerReferencePosition()
		if is_world_map_open() and scanner_state.reference_point then
			return GLOBAL.unpack(scanner_state.reference_point)
		end

		local x, y, z = GetAccessibilityPlacementCursorPosition()
		if x ~= nil then
			return x, y, z
		end

		local player = GLOBAL.GetPlayer()
		if not player then
			return nil
		end
		return player.Transform:GetWorldPosition()
	end

	-- have trailing space for later concatenation
	local directions = {
		"north ",
		"north east ",
		"east ",
		"south east ",
		"south ",
		"south west ",
		"west ",
		"north west ",
	}

	-- +x is south, -x is north
	-- +z is east, -z is west
	local function get_direction_from_reference_to_selected_ent()
		local x1, _, z1 = GetScannerReferencePosition()
		local x2, _, z2 = get_cursor_coords()
		if x1 == nil then
			return ""
		end

		-- Direction from the current scanner reference (player or placer) to target.
		local dx = x2 - x1
		local dz = z2 - z1

		if dx == 0 and dz == 0 then
			return ""
		end

		-- Angle clockwise from North
		local angle = math.atan2(dz, -dx)

		-- Normalize to 0–2*pi
		angle = (angle + 2 * math.pi) % (2 * math.pi)

		-- Round to nearest 45-degree direction
		local index = math.floor((angle + math.pi / 8) / (math.pi / 4)) % 8

		return directions[index + 1]
	end

	local function format_selected_ent_string(distsq)
		local selected_ent = scanner_state.selected_ent
		local distance = math.floor(math.sqrt(distsq))
		local distance_str = distance == 0 and "here"
			or get_direction_from_reference_to_selected_ent()
				.. tostring(distance)
				.. (distance == 1 and " metre" or " metres")
		local display_name
		if is_bookmarks_category_selected() or is_quickmark_selected() then
			display_name = selected_ent.name
		elseif is_unexplored_category_selected() then
			display_name = selected_ent.node.type
		else
			display_name = is_world_map_open() and get_minimap_icon_name(selected_ent)
				or get_descriptive_name(selected_ent)
		end
		return display_name .. ", " .. distance_str
	end

	local sound_player = create_3d_sound_player()
	local function PlayScannerPing()
		if is_world_map_open() then
			return
		end
		local selected_ent = scanner_state.selected_ent
		local player = GLOBAL.GetPlayer()
		if not selected_ent or not player then
			return
		end
		local sound = not is_bookmarks_category_selected()
				and not is_quickmark_selected()
				and not is_unexplored_category_selected()
				and get_sonar_sound(selected_ent)
			or "dont_starve_access/scanner/ping"
		local x, y, z = get_cursor_coords()
		sound_player.Play3DSound(sound, x, y, z)
	end

	local function speak_scanner_category()
		if is_bookmarks_category_selected() then
			Speak("bookmarks")
		elseif is_unexplored_category_selected() then
			Speak("unexplored")
		else
			Speak(tostring(scanner_state.categories[scanner_state.selected_category_index].name))
		end
	end
	local function cycle_scanner_cursor(interrupt_speech)
		local x, y, z = GetScannerReferencePosition()
		if x == nil then
			return
		end
		local player = GLOBAL.GetPlayer()
		if not player then
			return
		end
		local search_x, search_y, search_z = player.Transform:GetWorldPosition()
		local nearby_ents = nil
		if is_bookmarks_category_selected() then
			local bookmarks = GLOBAL.GetWorld().dsa_bookmarks.bookmarks
			nearby_ents = {}
			for i, b in ipairs(bookmarks) do
				nearby_ents[i] = b
			end
		elseif is_unexplored_category_selected() then
			nearby_ents = {}
			-- find unexplored areas at the border of explored areas
			local nodes = GLOBAL.GetWorld().topology.nodes
			local visited = GLOBAL.GetWorld().dsa_visited_areas.visited_node_ids
			-- temporary lookup
			local frontier_lookup = {}
			for i, node in ipairs(nodes) do
				if not visited[i] and not frontier_lookup[i] then
					-- check if one of its adjacent is visited
					local is_frontier = false
					for adjacent, _ in pairs(node_edge_map[i] or {}) do
						if visited[adjacent] then
							is_frontier = true
							break
						end
					end
					if is_frontier then
						table.insert(nearby_ents, { idx = i, node = node })
						frontier_lookup[i] = true
					end
				end
			end
		else
			local scanner_categories = scanner_state.categories
			local selected_category_index = scanner_state.selected_category_index
			local category = scanner_categories[selected_category_index]
			local function common_checks_pass(ent)
				return (not category.filter or category.filter(ent)) and GetDisplayName(ent) ~= "MISSING NAME"
			end
			if is_world_map_open() then
				-- world map scanner
				nearby_ents = all_map_entities
				local filtered_ents = {}
				for _, ent in ipairs(nearby_ents) do
					if common_checks_pass(ent) then
						local tag_check_passed = true
						if category.must_have_one_of_tags then
							tag_check_passed = false
							for _, tag in ipairs(category.must_have_one_of_tags) do
								if ent:HasTag(tag) then
									tag_check_passed = true
									break
								end
							end
						end
						if tag_check_passed then
							table.insert(filtered_ents, ent)
						end
					end
				end
				nearby_ents = filtered_ents
			else
				-- local scanner
				nearby_ents = GLOBAL.TheSim:FindEntities(
					search_x,
					search_y,
					search_z,
					VISIBLE_RANGE,
					nil,
					{ "INLIMBO", "player", "FX" },
					category.must_have_one_of_tags
				)
				local filtered_ents = {}
				for _, ent in ipairs(nearby_ents) do
					if
						(not category.filter or category.filter(ent))
						and GetDisplayName(ent) ~= "MISSING NAME"
						and CanPlayerSeeTarget(ent)
					then
						table.insert(filtered_ents, ent)
					end
				end
				if #filtered_ents == 0 then
					Speak("empty", interrupt_speech)
					return
				end
				nearby_ents = filtered_ents
			end
		end
		-- enrich with squared distance to the current scanner reference
		for i, ent in ipairs(nearby_ents) do
			local xx, yy, zz = get_cursor_coords(ent)
			nearby_ents[i] = { ent = ent, distsq = GLOBAL.distsq({ x, y, z }, { xx, yy, zz }) }
		end
		-- sort by distance from the current scanner reference, ascending
		table.sort(nearby_ents, function(a, b)
			return a.distsq < b.distsq
		end)

		-- compute next selected ent
		-- for now, no wrapping around
		local idx
		if not scanner_state.selected_ent then
			idx = 1
		else
			for i, ent_table in ipairs(nearby_ents) do
				local ent = ent_table.ent
				if
					is_bookmarks_category_selected() and ent.id == scanner_state.selected_ent.id
					or is_unexplored_category_selected() and ent.idx == scanner_state.selected_ent.idx
					or not is_bookmarks_category_selected()
						and not is_unexplored_category_selected()
						and ent.GUID == scanner_state.selected_ent.GUID
				then
					if IsShiftDown() then
						idx = math.max(i - 1, 1)
					else
						idx = math.min(i + 1, #nearby_ents)
					end
					break
				end
			end
			if not idx then
				idx = 1
			end
		end
		if idx and nearby_ents[idx] then
			scanner_state.selected_ent = nearby_ents[idx].ent
			Speak(
				format_selected_ent_string(nearby_ents[idx].distsq)
					.. ", "
					.. tostring(idx)
					.. " of "
					.. tostring(#nearby_ents),
				interrupt_speech
			)
			PlayScannerPing()
		else
			Speak("empty", interrupt_speech)
		end
	end
	-- handler to scan through nearby stuff
	AddHotkeyHandler(GLOBAL.KEY_U, function()
		if not GLOBAL.InGamePlay() then
			return
		end
		local speaking_category_name = false
		if IsCtrlDown() then
			if IsShiftDown() then
				-- previous category index
				scanner_state.selected_category_index = (
					(scanner_state.selected_category_index - 2) % (#scanner_state.categories + NUM_SPECIAL_CATEGORIES)
				) + 1
			else
				-- next category index
				scanner_state.selected_category_index = (
					scanner_state.selected_category_index % (#scanner_state.categories + NUM_SPECIAL_CATEGORIES)
				) + 1
			end
			scanner_state.navigated_category_index = scanner_state.selected_category_index
			scanner_state.selected_ent = nil
			speak_scanner_category()
			speaking_category_name = true
		else
			-- restore navigated category
			if scanner_state.selected_category_index ~= scanner_state.navigated_category_index then
				scanner_state.selected_category_index = scanner_state.navigated_category_index
				scanner_state.selected_ent = nil
				speak_scanner_category()
				speaking_category_name = true
			end
		end
		cycle_scanner_cursor(not speaking_category_name)
	end)
	-- not defined in constants.lua
	-- seems that most normal keys just correspond to ascii codes
	local KEY_SEMICOLON = 59
	-- shortcuts for some categories
	for _, spec in ipairs({
		{
			key = GLOBAL.KEY_B,
			category_index = #local_scanner_categories + 1,
			world_scanner_index = #world_scanner_categories + 1,
		}, -- bookmarks
		{
			key = GLOBAL.KEY_L,
			category_index = #local_scanner_categories + 2,
			world_scanner_index = #world_scanner_categories + 2,
		}, -- unexplored
		{ key = GLOBAL.KEY_P, category_index = 2 }, -- pickable
		{ key = GLOBAL.KEY_N, category_index = 3 }, -- creatures
		{ key = KEY_SEMICOLON, category_index = 4, world_scanner_index = 3 }, -- structures
		{ key = GLOBAL.KEY_R, category_index = 8 }, -- radar
	}) do
		AddHotkeyHandler(spec.key, function()
			if not GLOBAL.InGamePlay() then
				return
			end

			-- no action for ctrl
			if IsCtrlDown() then
				return
			end

			local category_index = is_world_map_open() and spec.world_scanner_index
				or not is_world_map_open() and spec.category_index
			if not category_index then
				return
			end

			if scanner_state.selected_category_index ~= category_index then
				scanner_state.selected_category_index = category_index
				scanner_state.selected_ent = nil
			end
			cycle_scanner_cursor(true)
		end)
	end

	local function speak_scanner_cursor()
		local x, y, z = GetScannerReferencePosition()
		if x == nil then
			return
		end
		local xx, yy, zz = get_cursor_coords()
		local distsq = GLOBAL.distsq({ x, y, z }, { xx, yy, zz })
		Speak(format_selected_ent_string(distsq))
		PlayScannerPing()
	end
	-- I reports distance from the active scanner reference.
	AddHotkeyHandler(GLOBAL.KEY_I, function()
		if not is_scanner_cursor_valid() then
			return
		end

		local selected_ent = scanner_state.selected_ent

		if IsShiftDown() then
			--  no action bound yet
			return
		end

		-- use item on scanner cursor
		if IsCtrlDown() then
			if
				is_bookmarks_category_selected()
				or is_quickmark_selected()
				or is_unexplored_category_selected()
				or is_world_map_open()
			then
				return
			end
			local pc = GLOBAL.GetPlayer().components.playercontroller
			if not pc then
				return
			end
			local inv_obj = pc:GetCursorInventoryObject()
			local inv_action = inv_obj and pc:GetItemUseAction(inv_obj, selected_ent)
			if inv_action then
				pc:DoAction(inv_action)
				Speak("using " .. inv_obj:GetDisplayName() .. " on " .. get_descriptive_name(selected_ent))
			end
			return
		end

		speak_scanner_cursor()
	end)

	-- hotkey to interact with scanner cursor (left mouse click)
	AddHotkeyHandler(GLOBAL.KEY_O, function()
		if not is_scanner_cursor_valid() or is_world_map_open() then
			return
		end

		local selected_ent = scanner_state.selected_ent
		local player = GLOBAL.GetPlayer()
		if not player then
			return
		end
		local pc = player.components.playercontroller
		if not pc then
			return
		end

		if IsShiftDown() and not IsCtrlDown() then
			local walk_to_action
			if is_bookmarks_category_selected() or is_quickmark_selected() or is_unexplored_category_selected() then
				local pos = GLOBAL.Vector3(get_cursor_coords())
				walk_to_action = GLOBAL.BufferedAction(player, nil, GLOBAL.ACTIONS.WALKTO, nil, pos)
			else
				walk_to_action = GLOBAL.BufferedAction(player, selected_ent, GLOBAL.ACTIONS.WALKTO)
			end
			pc:DoAction(walk_to_action)
			Speak(
				"Walking to "
					.. (
						(is_bookmarks_category_selected() or is_quickmark_selected()) and selected_ent.name
						or is_unexplored_category_selected() and selected_ent.node.type
						or GetDisplayName(selected_ent)
					)
			)
			return
		end

		if is_bookmarks_category_selected() or is_quickmark_selected() or is_unexplored_category_selected() then
			-- other interactions don't make sense for non game entities
			return
		end

		if IsCtrlDown() and not IsShiftDown() then
			if not selected_ent.components.inspectable then
				Speak("not inspectable")
				return
			end
			local inspect_action = GLOBAL.BufferedAction(player, selected_ent, GLOBAL.ACTIONS.LOOKAT)
			pc:DoAction(inspect_action)
			return
		end

		local lmb, rmb = pc:GetSceneItemControllerAction(selected_ent)
		if IsCtrlDown() and IsShiftDown() then
			if rmb then
				pc:DoAction(rmb)
			end
		elseif lmb then
			pc:DoAction(lmb)
		end
	end)
	-- move world scanner reference point back to player
	AddHotkeyHandler(GLOBAL.KEY_HOME, function()
		if not is_world_map_open() then
			return
		end
		scanner_state.reference_point = nil
		Speak("map reference point reset")
	end)
	-- move world scanner reference point to scanner cursor
	AddHotkeyHandler(GLOBAL.KEY_END, function()
		if not is_world_map_open() then
			return
		end
		local pos = { get_cursor_coords() }
		if not pos[1] then
			Speak("nothing selected by scanner")
			return
		end
		scanner_state.reference_point = pos
		Speak(
			"set map reference point to "
				.. (
					(is_bookmarks_category_selected() or is_quickmark_selected())
						and scanner_state.selected_ent.name
					or is_unexplored_category_selected() and scanner_state.selected_ent.node.type
					or get_minimap_icon_name(scanner_state.selected_ent)
				)
		)
	end)

	-- temporary bookmarks
	-- press ctrl + F9-F12 to save current scanner cursor
	-- press F9-F12 to select the saved cursor again

	AddPersistedPerMapState("dsa_quickmarks", {})
	for i, key in ipairs({ GLOBAL.KEY_F9, GLOBAL.KEY_F10, GLOBAL.KEY_F11, GLOBAL.KEY_F12 }) do
		AddHotkeyHandler(key, function()
			local world = GLOBAL.GetWorld()
			if not world then
				return
			end
			local quickmarks = world.dsa_quickmarks
			if IsCtrlDown() then
				-- save current scanner cursor as quickmark
				if not scanner_state.selected_ent or is_quickmark_selected() then
					return
				end
				local x, y, z = get_cursor_coords()
				quickmarks[i] = {
					name = (
						is_bookmarks_category_selected() and scanner_state.selected_ent.name
						or is_unexplored_category_selected() and scanner_state.selected_ent.node.type
						or is_world_map_open() and get_minimap_icon_name(scanner_state.selected_ent)
						or get_descriptive_name(scanner_state.selected_ent)
					) .. " quickmark",
					x = x,
					y = y,
					z = z,
				}
				Speak("set quickmark " .. tostring(i))
				return
			end

			-- select quickmark
			local quickmark = quickmarks[i]
			if not quickmark then
				Speak("quickmark " .. tostring(i) .. " not set")
				return
			end

			scanner_state.selected_ent = quickmark
			scanner_state.selected_category_index = -1
			speak_scanner_cursor()
		end)
	end

	-- toggle radar on current scanner cursor
	AddHotkeyHandler(GLOBAL.KEY_R, function()
		if not IsCtrlDown() then
			return
		end
		if
			is_world_map_open()
			or not scanner_state.selected_ent
			or is_bookmarks_category_selected()
			or is_unexplored_category_selected()
			or is_quickmark_selected()
			or not scanner_state.selected_ent.components.sonar
		then
			return
		end
		local inst = scanner_state.selected_ent
		local prefab = normalize_sonar_prefab(inst)
		local active_by_default = inst.components.inventoryitem and not inst.components.locomotor
			or is_harvestable(inst)
		local was_activated = nil
		if active_by_default then
			if disabled_sonar_prefabs[prefab] then
				disabled_sonar_prefabs[prefab] = nil
				was_activated = true
			else
				disabled_sonar_prefabs[prefab] = true
				was_activated = false
			end
		else
			if activated_sonar_prefabs[prefab] then
				activated_sonar_prefabs[prefab] = nil
				was_activated = false
			else
				activated_sonar_prefabs[prefab] = true
				was_activated = true
			end
		end
		if not was_activated then
			local sound = get_sonar_sound(inst)
			for s, i in pairs(entities_on_radar) do
				if s == sound then
					entities_on_radar[sound] = nil
					i.components.sonar:SetOnRadar(false)
					break
				end
			end
		end
		Speak(get_minimap_icon_name(inst) .. " sonar " .. (was_activated and "active" or "passive"))
		-- to do: play toggle sound
	end)
end

-- inventory handling
do
	local function GetInventory()
		local player = GLOBAL.GetPlayer()
		if player and player.HUD and player.HUD.controls then
			return player.HUD.controls.inv
		end
		return nil
	end

	local function GetItemSelfAction(item)
		local pc = GLOBAL.GetPlayer().components.playercontroller
		return pc:GetItemSelfAction(item)
	end

	local function GetInventoryListName(inv, list)
		if list == inv.inv then
			return "Inventory"
		elseif list == inv.equip then
			return "Equipment"
		elseif list == inv.backpackinv then
			return "Backpack"
		end

		local containers = inv.owner.HUD.controls.containers

		for _, widget in pairs(containers) do
			if widget.inv == list and widget.container then
				return GetDisplayName(widget.container)
			end
		end

		return nil
	end

	-- patch SelectSlot to report current slot
	local Inv = require("widgets/inventorybar")
	local last_containre = nil
	local original_SelectSlot = Inv.SelectSlot
	Inv.SelectSlot = function(self, slot)
		local result = original_SelectSlot(self, slot)
		quarantined(function()
			local inv = GetInventory()
			if inv and inv.dont_starve_access_skip_next_focus_announcement then
				inv.dont_starve_access_skip_next_focus_announcement = nil
				return
			end
			local item = slot.tile and slot.tile.item
			local display_name = "empty"
			if item then
				display_name = GetDisplayName(item)
				local adjective = item:GetAdjective()
				if adjective then
					display_name = adjective .. " " .. display_name
				end
				-- thermal stone changes appearance based on temperature in inventory as well
				display_name = describe_heatrock_temp(item, display_name)
				if item.components.stackable and item.components.stackable.stacksize > 1 then
					display_name = display_name .. " x " .. tostring(item.components.stackable.stacksize)
				end
				-- as per widgets/itemtile, the percent text widget handles all cases when a percent would be displayed
				-- that handles fueled items like torches and ear muffs, as well as armor, tools, and weapons
				-- perishable percent is handled differently, as the game doesn't show an actual percent, but rather animates a bar that depletes
				if item.components.perishable then
					display_name = display_name
						.. ", perishable "
						.. string.format("%.0f%%", item.components.perishable:GetPercent() * 100)
				elseif slot.tile.percent then
					display_name = string.format("%s, %s", display_name, slot.tile.percent:GetString())
				end
				if
					item.components.deployable
					and item.components.inventoryitem:GetGrandOwner() == GLOBAL.GetPlayer()
				then
					display_name = display_name .. ", placeable"
				else
					local pc = GLOBAL.GetPlayer().components.playercontroller
					local use_self_action = pc:GetItemSelfAction(item)
					if use_self_action then
						display_name = display_name .. ", " .. use_self_action:GetActionString()
					end
				end
			end
			local slot_name = nil
			if slot.num then
				slot_name = "slot " .. tostring(slot.num)
			elseif slot.equipslot then
				slot_name = slot.equipslot .. " slot"
			end
			local container_name = GetInventoryListName(self, self.current_list)
			if container_name ~= last_containre then
				last_containre = container_name
				if container_name then
					display_name = container_name .. ", " .. display_name
				end
			end
			PushUISpeech(slot, display_name .. ", " .. tostring(slot_name))
		end)
		return result
	end
	-- when inventory bar is created, it selects slot during construction, for which the focus gain
	-- report needs to be suppressed
	AddClassPostConstruct("widgets/inventorybar", function(self)
		self.dont_starve_access_skip_next_focus_announcement = true
	end)

	-- inventory smart hotkeys
	local last_item = nil
	local function find_next_item_slot(filter)
		local invbar = GetInventory()
		local slots = {}
		local function look_through(list)
			for _, slot in ipairs(list) do
				if slot.tile and slot.tile.item and filter(slot.tile.item) then
					table.insert(slots, { slot, list })
				end
			end
		end
		look_through(invbar.inv)
		look_through(invbar.backpackinv)

		local chosen_slot = slots[1]
		for i = 1, #slots - 1 do
			if slots[i][1].tile.item == last_item then
				chosen_slot = slots[i + 1]
				break
			end
		end
		last_item = chosen_slot and chosen_slot[1] and chosen_slot[1].tile.item
		if chosen_slot then
			return GLOBAL.unpack(chosen_slot)
		end
	end
	local SELECT_MODE = 0
	local USE_MODE = 1
	local function is_light(item)
		return item.prefab == "torch" or item.prefab == "lantern" or item.prefab == "willowfire"
	end
	local function is_tool(item)
		return item.components.tool
			or item.components.brush
			or item.components.fishingrod
			or item.components.terraformer
			or item.components.saddler
			or item.components.unsaddler
			or item.components.shaver
			or item:HasTag("umbrella")
	end
	local inv_categories = {
		{ -- edible
			mode = SELECT_MODE,
			filter = function(item)
				local item_action = GetItemSelfAction(item)
				return item_action and item_action.action == GLOBAL.ACTIONS.EAT
			end,
		},
		{ -- murderables
			mode = SELECT_MODE,
			filter = function(item)
				local item_action = GetItemSelfAction(item)
				return item_action and item_action.action == GLOBAL.ACTIONS.MURDER
			end,
		},
		{ -- fuel
			mode = SELECT_MODE,
			filter = function(item)
				local fuel = item.components.fuel
				return fuel and fuel.fueltype == "BURNABLE"
			end,
		},
		{ -- light sources
			mode = USE_MODE,
			filter = is_light,
		},
		{ -- sleeping items
			mode = SELECT_MODE,
			filter = function(item)
				return item.components.sleepingbag
			end,
		},
		{ -- misc equipable
			mode = SELECT_MODE,
			filter = function(item)
				return false
			end,
		},
		{ -- melee weapons
			mode = SELECT_MODE,
			filter = function(item)
				return item.components.weapon
					and not item.components.weapon.attackrange
					and not (is_tool(item) or is_light(item) or item.prefab == "cane" or item:HasTag("telebrella"))
			end,
		},
		{ -- armor
			mode = SELECT_MODE,
			filter = function(item)
				return item.components.armor
			end,
		},
		{ -- tools
			mode = SELECT_MODE,
			filter = is_tool,
		},
		{ -- ranged weapons
			mode = SELECT_MODE,
			filter = function(item)
				local weapon = item.components.weapon
				return weapon and weapon.attackrange
			end,
		},
	}
	-- set misc equipable to be negative of tools, weapons, armor, light sources, and ranged weapons
	inv_categories[6].filter = function(item)
		return item.components.equipable
			and not (
				is_tool(item)
				or is_light(item)
				or inv_categories[7].filter(item)
				or inv_categories[8].filter(item)
				or inv_categories[10].filter(item)
			)
	end
	local function DoInvSmartKey(i)
		local inv_category = inv_categories[i]
		local player = GLOBAL.GetPlayer()
		if inv_category.mode == USE_MODE and player.sg:HasStateTag("busy") then
			return
		end
		local slot, list = find_next_item_slot(inv_category.filter)
		if slot and list then
			if inv_category.mode == SELECT_MODE then
				local inv = GetInventory()
				inv.current_list = list
				inv:SelectSlot(slot)
				GLOBAL.TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_move")
			elseif inv_category.mode == USE_MODE then
				player.components.locomotor:PushAction(
					player.components.playercontroller:GetItemSelfAction(slot.tile.item),
					true
				)
			end
		end
	end
	AddClassPostConstruct("screens/playerhud", function(self)
		local OnControl = self.OnControl
		self.OnControl = function(self, control, down)
			if control >= GLOBAL.CONTROL_INV_1 and control <= GLOBAL.CONTROL_INV_10 then
				quarantined(function()
					if not down then
						local num = (control - GLOBAL.CONTROL_INV_1) + 1
						DoInvSmartKey(num)
					end
				end)
				return true
			else
				return OnControl(self, control, down)
			end
		end
	end)
end

-- crafting
do
	local original_ControllerCrafting_SelectRecipe = ControllerCrafting.SelectRecipe
	ControllerCrafting.SelectRecipe = function(self, recipe)
		local result = original_ControllerCrafting_SelectRecipe(self, recipe)
		quarantined(function()
			if recipe then
				local popup = self.recipepopup
				local message_parts = { popup.name:GetString() }
				for _, ingredient_ui in ipairs(popup.ing) do
					table.insert(
						message_parts,
						string.format("%s %s", ingredient_ui.tooltip, ingredient_ui.quant:GetString())
					)
				end
				if recipe.numtogive > 1 then
					table.insert(message_parts, "produces " .. tostring(recipe.numtogive))
				end
				table.insert(message_parts, popup.desc:GetString())
				table.insert(message_parts, popup.teaser:GetString())
				local message = table.concat(message_parts, ", ")
				PushUISpeech(recipe, message)
			end
		end)
		return result
	end
	local original_ControllerCrafting_OpenRecipeTab = ControllerCrafting.OpenRecipeTab
	ControllerCrafting.OpenRecipeTab = function(self, idx)
		local tab = original_ControllerCrafting_OpenRecipeTab(self, idx)
		quarantined(function()
			if tab then
				-- can't use GetTooltip() because tab doesn't  get focus
				PushUISpeech(tab, tab.tooltip)
			end
		end)
		return tab
	end
end

local function debug_userdata_members(ud, name)
	print("debugging userdata members for " .. name)
	local world = GLOBAL.GetWorld()
	if not ud then
		print(name .. " is nil")
		return
	end

	local meta = GLOBAL.getmetatable(ud)
	if not meta or not meta.__index then
		print(name .. " doesn't have a meta table")
		return
	end
	local index = meta.__index
	local debug_lines = { string.format("members of %s:", name) }
	for k, v in pairs(index) do
		table.insert(debug_lines, string.format("%s = %s", k, type(v)))
	end
	print(table.concat(debug_lines, "\n"))
	Speak(string.format("printed %s debug", name))
end

local function debug_class_inst(obj, name)
	debug_userdata_members(obj, name)
	-- now check instance properties
	if type(obj) ~= "table" then
		print(name .. " is not a table")
		return
	end
	local lines = { "instance properties of " .. name }
	for k, v in pairs(obj) do
		table.insert(lines, string.format("%s = %s", tostring(k), type(v)))
	end
	print(table.concat(lines, "\n"))
end

-- world topology debug
--[[AddSimPostInit(function()
	quarantined(function()
		local world = GLOBAL.GetWorld()
		-- investigate api of topology, nodes, and edges
		debug_class_inst(world.topology, "topology")
		debug_class_inst(world.topology.nodes[1], "node")
		debug_class_inst(world.topology.edges[1], "edge")
		-- print 10 largest areas and 10 smallest areas
		local nodes_copy = {}
		for i, n in ipairs(world.topology.nodes) do
			nodes_copy[i] = n
		end
		table.sort(nodes_copy, function(a, b)
			return a.area < b.area
		end)
		local area_lines = { "smallest and largest areas:" }
		for i = 1, 10 do
			local node = nodes_copy[i]
			table.insert(area_lines, string.format("%s = %d", node.type, node.area))
		end
		for i = #nodes_copy - 9, #nodes_copy do
			local node = nodes_copy[i]
			table.insert(area_lines, string.format("%s = %d", node.type, node.area))
		end
		print(table.concat(area_lines, "\n"))
		-- investigate if every entity is inside a node's poly
		local x, y, z = GLOBAL.GetPlayer().Transform:GetWorldPosition()
		local all_ents = GLOBAL.TheSim:FindEntities(x, y, z, 1000, nil, { "FX", "INLIMBO" })
		local nodeless_ents = {}
		for _, ent in ipairs(all_ents) do
			local x, _, z = ent.Transform:GetWorldPosition()
			local is_nodeless = true
			for _, node in ipairs(world.topology.nodes) do
				if GLOBAL.TheSim:WorldPointInPoly(x, z, node.poly) then
					is_nodeless = false
					break
				end
			end
			if is_nodeless then
				table.insert(nodeless_ents, ent)
			end
		end
		print(string.format("there are %d nodeless ents ", #nodeless_ents))
		if #nodeless_ents > 0 then
			nodeless_names = {}
			for _, ent in ipairs(nodeless_ents) do
				table.insert(nodeless_names, ent.name or ent.prefab)
			end
			print(table.concat(nodeless_names, ", "))
		end
		-- check if edges are bidirectional
		local node_to_adjacent = {}
		local numn_reciprocal_edges = 0
		-- if no reciprocal edges, then assume edges are bidirectional
		for _, edge in ipairs(world.topology.edges) do
			-- get or init adjacents set
			node_to_adjacent[edge.n1] = node_to_adjacent[edge.n1] or {}
			local adjacents = node_to_adjacent[edge.n1]
			adjacents[edge.n2] = true
			if node_to_adjacent[edge.n2] and node_to_adjacent[edge.n2][edge.n1] then
				numn_reciprocal_edges = numn_reciprocal_edges + 2
			end
		end
		print(
			string.format(
				"There are %d reciprocal edges out of %d total eges",
				numn_reciprocal_edges,
				#world.topology.edges
			)
		)
		local nodes = world.topology.nodes
		-- node type to count of node
		local node_type_count = {}
		-- story to count of nodes
		stories = {}
		for i, node in ipairs(nodes) do
			node_type_count[node.type] = (node_type_count[node.type] or 0) + 1
			local story = world.topology.ids[i]
			if story ~= "START" then
				story = string.sub(story, 1, string.find(story, ":") - 1)
			end
			stories[story] = (stories[story] or 0) + 1
		end
		local result_lines = {}
		table.insert(result_lines, string.format("total number of nodes is %d. The counts per types are:\n", #nodes))
		for type, count in pairs(node_type_count) do
			table.insert(result_lines, string.format("%s = %d", type, count))
		end
		print(table.concat(result_lines, "\n"))
		--print("topology ids are " .. table.concat(world.topology.ids), ", ")
		local story_lines = { "Story node counts:" }
		for story, count in pairs(stories) do
			table.insert(story_lines, string.format("%s = %d", story, count))
		end
		print(table.concat(story_lines, "\n"))
		Speak("node stats printed")
	end)
	end)--]]

-- Map and MiniMap debug
--[[AddSimPostInit(function()
	print("debug Map and MiniMap")
	local world = GLOBAL.GetWorld()
	if not world then
		print("world is not available")
		return
	end

	debug_userdata_members(world.Map, "Map")
	debug_userdata_members(world.minimap.MiniMap, "MiniMap")
	local pos = GLOBAL.GetPlayer():GetPosition()
	local tx, ty = world.Map:GetTileAtPoint(pos.x, pos.y, pos.z)
	local mapSize = world.Map:GetSize()
	local numVisited = world.Map:GetNumVisitedTiles()
	print("type of tile is ", type(tile))
	print("map size is ", mapSize, ", num visited tiles is ", numVisited)
	local player = GLOBAL.GetPlayer()
	print(
		"known locations are ",
		player and player.components.knownlocations and player.components.knownlocations:GetDebugString()
	)
	debug_userdata_members(GLOBAL.GetPlayer().entity, "player entity")
	local bush = GLOBAL.GetClosestInstWithTag("bush", GLOBAL.GetPlayer(), 100)
	debug_userdata_members(bush.MiniMapEntity, "bush.MiniMapEntity")
	end)--]]

-- pause/unpause announcements
local Widget = require("widgets/widget")

local PauseWatcher = GLOBAL.Class(Widget, function(self)
	Widget._ctor(self, "PauseWatcher")

	self.last_pause_state = GLOBAL.IsPaused()
end)

function PauseWatcher:OnUpdate(dt)
	if not GLOBAL.InGamePlay() then
		return
	end

	local is_paused = GLOBAL.IsPaused()

	if self.last_pause_state ~= is_paused then
		self.last_pause_state = is_paused

		Speak(is_paused and "paused" or "unpaused")

		-- for some reason, only the game's prepackaged sounds can be played via the frontend while in game
		-- the mod's custom sounds can only be played from game entity sound emitters
		local player = GLOBAL.GetPlayer()
		if player then
			player.SoundEmitter:PlaySound(
				is_paused and "dont_starve_access/interface/pause" or "dont_starve_access/interface/unpause"
			)
		end
	end
end

AddGamePostInit(function()
	local pw = PauseWatcher()
	GLOBAL.TheFrontEnd:StartUpdatingWidget(pw)
end)

do -- bookmarks
	-- bookmark persisted for current player
	AddPersistedPerMapState("dsa_bookmarks", {
		next_id = 1,
		bookmarks = {},
	})

	local manager_open = false

	local function OpenBookmarkManager()
		local world = GLOBAL.GetWorld()
		if manager_open or not world then
			return
		end

		local active_screen = GLOBAL.TheFrontEnd:GetActiveScreen()
		if active_screen == nil or active_screen.name ~= "HUD" then
			return
		end

		local bookmark_data = world.dsa_bookmarks
		if not bookmark_data then
			Speak("Problem getting bookmark data: world.dsa_bookmarks was nil")
			return
		end

		manager_open = true

		local onRename = function(_manager, id, new_name)
			for _, bookmark in ipairs(bookmark_data.bookmarks) do
				if bookmark.id == id then
					bookmark.name = new_name
				end
			end
		end
		local screen = BookmarkManager(bookmark_data.bookmarks, function(self, name)
			local pos = GLOBAL.GetPlayer():GetPosition()
			local new = {
				id = bookmark_data.next_id,
				name = name,
				x = pos.x,
				y = pos.y,
				z = pos.z,
			}
			bookmark_data.next_id = bookmark_data.next_id + 1
			table.insert(bookmark_data.bookmarks, new)
			self:AddBookmarkWidget(new)
			Speak("Created " .. new.name)
		end, function(self, id)
			local index = 1
			for i, b in ipairs(bookmark_data.bookmarks) do
				if b.id == id then
					index = i
					break
				end
			end
			table.remove(bookmark_data.bookmarks, index)
		end, onRename)
		screen.on_closed = function()
			manager_open = false
		end

		GLOBAL.TheFrontEnd:PushScreen(screen)
	end

	AddHotkeyHandler(GLOBAL.KEY_B, function()
		if IsCtrlDown() then
			OpenBookmarkManager()
		end
	end)
end

do -- Controller crafting pause management
	-- Pause when the controller crafting menu opens.
	AddClassPostConstruct("widgets/controllercrafting", function(self)
		local _Open = self.Open
		self.Open = function(self, ...)
			local result = _Open(self, ...)

			GLOBAL.SetPause(true, "craft")

			return result
		end

		-- Unpause when the controller crafting menu closes.
		local _Close = self.Close
		self.Close = function(self, ...)
			local result = _Close(self, ...)

			GLOBAL.SetPause(false, "craft")

			return result
		end
	end)

	-- Temporarily unpause when a normal recipe is successfully queued.
	AddComponentPostInit("builder", function(self)
		local _MakeRecipe = self.MakeRecipe

		self.MakeRecipe = function(self, recipe, pt, rot, onsuccess)
			local result = _MakeRecipe(self, recipe, pt, rot, onsuccess)

			-- Only unpause if the build was successfully queued
			-- and the controller crafting menu is still open.
			if result and self.inst and self.inst.HUD and self.inst.HUD:IsControllerCraftingOpen() then
				GLOBAL.SetPause(false, "craft")
			end

			return result
		end
	end)

	-- Repause after an inventory-item recipe is built.
	AddPlayerPostInit(function(inst)
		inst:ListenForEvent("builditem", function()
			-- Do not repause if the player closed the crafting menu
			-- or entered another mode that closed it.
			if inst.HUD and inst.HUD:IsControllerCraftingOpen() then
				GLOBAL.SetPause(true, "craft")
			end
		end)
	end)
end

local sound_alerts_queue = {}

local function PushSoundAlert(type, inst)
	--print(string.format("pushing %s %s to alert queue", inst:GetDisplayName(), type))
	table.insert(sound_alerts_queue, { type = type, inst = inst })
end

local function popSoundAlert()
	return table.remove(sound_alerts_queue, 1)
end

-- alert sound loop
AddGamePostInit(function()
	-- minimum time between alert sounds
	local ALERT_INTERVAL = 0.4
	local alert_sound_play_loop = Widget("AlertSoundPlayLoop")
	alert_sound_play_loop.countdown = 0
	function alert_sound_play_loop:OnUpdate(dt)
		if self.countdown <= 0 then
			-- play next alert sound if any
			local next = popSoundAlert()
			if next and next.inst:IsValid() then
				-- to do: check if still within debounce range, just in case
				if next.type == "hostile" then
					Speak(string.format("hostile %s spotted", GetDisplayName(next.inst)))
					GLOBAL.GetPlayer().SoundEmitter:PlaySound("dont_starve_access/alerts/hostile")
					self.countdown = ALERT_INTERVAL
				else
					print(string.format("Error: unknown sound alert type '%s'", next.type))
				end
			end
		else
			self.countdown = self.countdown - dt
		end
	end
	GLOBAL.TheFrontEnd:StartUpdatingWidget(alert_sound_play_loop)
end)

do -- scan for sonar entities
	local SONAR_CHECK_FREQUENCY = 0.4
	local HOSTILE_RANGE = VISIBLE_RANGE
	local DEBOUNCE_RANGE = HOSTILE_RANGE + 8
	local DEBOUNCE_RANGE_SQ = DEBOUNCE_RANGE * DEBOUNCE_RANGE
	-- set of current hostiles within range (GUID -> hostile)
	local hostiles_in_range = {}
	-- note: tallbirds are always hostile. Small and teen birds are not, but they don't have the tallbird tag
	-- guards seem to always be hostile. Supposedly guards around a king are not, but haven't been able to verify in code or in game yet
	-- merms are hostile in single player when you get too close to their houses
	-- in shipwrecked, there are neutral fisher merms
	-- in DST merms are neutral/friendly to Wurt or another character wearing a clever disguise
	-- DST also has the  king of the merms surrounded by neutral merms that can be befriended
	local HOSTILE_TAGS = {
		"beefalo",
		"dsa_hostile",
		"frog",
		"guard",
		"hive",
		"hostile",
		"houndmound",
		"killer",
		"merm",
		"mosquito",
		"nightmare",
		"spat", -- ewecus
		"spiderden", -- to also cover Spilagmite
		"tallbird",
		"walrus",
		"werepig",
	}

	local function check_generic(
		player,
		entities_in_range,
		range,
		must_have_one_of_tags,
		ignore_tags,
		extra_filter,
		on_appear
	)
		local x, y, z = player.Transform:GetWorldPosition()
		local fresh_entity_list = GLOBAL.TheSim:FindEntities(x, y, z, range, nil, ignore_tags, must_have_one_of_tags)
		-- create a set for faster traversal when checking which hostiles became out of debounce range
		local fresh_hostiles = {}
		for _, hostile in ipairs(fresh_entity_list) do
			-- filter out hostiles that are not visible
			-- and that do not pass extra filter
			if (not extra_filter or extra_filter(hostile)) and CanPlayerSeeTarget(player, hostile) then
				fresh_hostiles[hostile.GUID] = hostile
			end
		end
		-- check if any currently tracked entity is out of debounce range
		for guid, hostile in pairs(entities_in_range) do
			if not hostile:IsValid() or not CanPlayerSeeTarget(player, hostile) then
				-- maybe entity was removed
				-- or has become not visible due to darkness or tentacle retracting
				entities_in_range[guid] = nil
				hostile:RemoveComponent("sonar")
			elseif not fresh_hostiles[guid] then
				local should_remove = hostile:HasTag("INLIMBO") -- entered container
				if not should_remove then
					-- check if outside of debounce range
					local xx, yy, zz = hostile.Transform:GetWorldPosition()
					local distsq = GLOBAL.distsq({ x, y, z }, { xx, yy, zz })
					should_remove = distsq > DEBOUNCE_RANGE_SQ
				end
				if should_remove then
					entities_in_range[guid] = nil
					hostile:RemoveComponent("sonar")
				end
			end
		end
		for guid, hostile in pairs(fresh_hostiles) do
			if not entities_in_range[guid] then
				entities_in_range[guid] = hostile
				if on_appear then
					on_appear(hostile)
				end
			end
		end
	end
	local function check_hostiles(player)
		check_generic(player, hostiles_in_range, HOSTILE_RANGE, HOSTILE_TAGS, nil, function(hostile)
			local beefalo_check_passed = true
			if hostile:HasTag("beefalo") then
				local mood = hostile.components.mood
				local herdmember = hostile.components.herdmember
				local herd = herdmember and herdmember:GetHerd()
				local herd_mood = herd and herd.components.mood
				beefalo_check_passed = mood and mood:IsInMood() or herd_mood and herd_mood:IsInMood()
			end

			-- hive tag also includes non-hostile entities like normal bee hives
			local hive_check_passed = not hostile:HasTag("hive")
				or hostile:HasTag("spiderden")
				or hostile.prefab == "wasphive"

			-- shadow creatures first appear as harmless hallucinations
			local shadow_creature_check_passed = not hostile.components.transparentonsanity
				or (hostile.components.combat and hostile.components.combat:CanBeAttacked(player))
			return beefalo_check_passed and hive_check_passed and shadow_creature_check_passed
		end, function(hostile)
			hostile:AddComponent("sonar")
			hostile.components.sonar:SetPitchFn(compute_pitch)
			hostile.components.sonar.decay_frequency = false

			PushSoundAlert("hostile", hostile)
		end)
	end
	AddPrefabPostInit("slurper", function(self)
		self:AddTag("dsa_hostile")
	end)

	local SONAR_RANGE = VISIBLE_RANGE - 8
	local IGNORE_TAGS_OTHER = { "FX", "INLIMBO" }
	for _, tag in ipairs(HOSTILE_TAGS) do
		table.insert(IGNORE_TAGS_OTHER, tag)
	end
	local other_in_range = {}
	local function check_other(player)
		check_generic(player, other_in_range, SONAR_RANGE, nil, IGNORE_TAGS_OTHER, function(inst)
			local sound = get_sonar_sound(inst)
			if not sound then
				return false
			end
			local pickable = inst.components.pickable
			return not pickable or pickable:CanBePicked() and pickable.caninteractwith
		end, function(inst)
			local sound = get_sonar_sound(inst)
			if sound then
				inst:AddComponent("sonar")
				inst.components.sonar:SetPitchFn(compute_pitch)
				inst.components.sonar:SetSound(sound)
			end
		end)
	end
	local RADAR_NEAREST_BUFFER = 4
	local function toggle_radear_for_nearest(player)
		-- toggle radar on for nearest for each sound and off for the others
		local nearest_for = {} -- sound -> distsq
		local player_pos = GLOBAL.GetPlayer():GetPosition()
		-- current radar entities are considered to be nearest unless a closer one exists that overcomes the distance buffer
		for sound, inst in pairs(entities_on_radar) do
			if not inst.components.sonar or not inst.components.sonar.on_radar then
				entities_on_radar[sound] = nil
			else
				local distsq = GLOBAL.distsq(player_pos, inst:GetPosition())
				nearest_for[sound] = { distsq = distsq, inst = inst }
			end
		end

		for _, inst in pairs(other_in_range) do
			local sound = inst.components.sonar and inst.components.sonar.sound
			local prefab = normalize_sonar_prefab(inst)
			if
				sound
				and not disabled_sonar_prefabs[prefab]
				and (
					inst.components.inventoryitem and not inst.components.locomotor
					or is_harvestable(inst)
					or activated_sonar_prefabs[prefab]
				)
			then
				local distsq = GLOBAL.distsq(player_pos, inst:GetPosition())
				local current_nearest = nearest_for[sound]
				-- include small distance buffer to prevent radar entity from flickering
				if not current_nearest or current_nearest.distsq > (distsq + RADAR_NEAREST_BUFFER) then
					nearest_for[sound] = { distsq = distsq, inst = inst }
					if current_nearest then
						current_nearest.inst.components.sonar:SetOnRadar(false)
					end
				end
			end
		end
		for sound, nearest in pairs(nearest_for) do
			nearest.inst.components.sonar:SetOnRadar(true)
			entities_on_radar[sound] = nearest.inst
		end
	end
	AddPlayerPostInit(function(player)
		player:DoPeriodicTask(SONAR_CHECK_FREQUENCY, function()
			quarantined(function()
				check_hostiles(player)
				check_other(player)
				toggle_radear_for_nearest(player)
			end)
		end)
	end)
	-- add custom on harvest event
	local original_harvest_fn = GLOBAL.ACTIONS.HARVEST.fn
	GLOBAL.ACTIONS.HARVEST.fn = function(act)
		local harvested = original_harvest_fn(act)
		quarantined(function()
			-- bird cage is not real harvest action
			if act.target.components.occupiable then
				return
			end
			if harvested then
				act.target:PushEvent("dsa_harvested", { harvester = act.doer })
			end
		end)
		return harvested
	end
end

-- lock camera to face north
AddSimPostInit(function()
	GLOBAL.TheCamera:SetHeadingTarget(0)
	GLOBAL.TheCamera:SetControllable(false)
end)

-- get data for controls mapping for our custom defaults
--[[AddGamePostInit(function()
	local devices = GLOBAL.TheInput:GetInputDevices()
	Speak("Loaded input devices")
	GLOBAL.TheInputProxy:StartMappingControls()
	Speak("started mapping")
	GLOBAL.TheInputProxy:LoadCurrentControlMapping()
	Speak("loaded current control mapping")
	local guid, data, enabled = GLOBAL.TheInputProxy:SaveControls(devices[1].data)
	print("Result of SaveControls; GUID: '", guid, "', enabled: ", enabled, ", data: '", data, "'")
	Speak(guid and "save controls successful" or "save controls failed")
	GLOBAL.TheInputProxy:StopMappingControls()
	Speak("stopped mapping")
	end)--]]

do -- reset to DSA defaults
	local controls_guid = 3980785667
	local controls_data =
		"BQAAAAUAAAAAAAAAAAAAAAEAAAANAAAAAAAAAAEAAAAbAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAmAAAAAAAAAAEAAAAoAAAAAAAAAAEAAAAlAAAAAAAAAAEAAAAnAAAAAAAAAAEAAAAJAAAAAAAAAAEAAAAbAAAAAAAAAAEAAAAxAAAAAAAAAAEAAAAyAAAAAAAAAAEAAAAzAAAAAAAAAAEAAAA0AAAAAAAAAAEAAAA1AAAAAAAAAAEAAAA2AAAAAAAAAAEAAAA3AAAAAAAAAAEAAAA4AAAAAAAAAAEAAAA5AAAAAAAAAAEAAAAwAAAAAAAAAAEAAAAtAAAAAAAAAAEAAAA9AAAAAAAAAAEAAADoAwAAAAAAAAEAAADpAwAAAAAAAAAAAAAAAAAAAQAAAKQAAAAAAAAAAQAAAKIAAAAAAAAAAQAAAKAAAAAAAAAAAQAAAKIAAAAAAAAAAQAAAEYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAADsAwAAAAAAAAEAAADrAwAAAAAAAAEAAABWAAAAAAAAAAEAAABDAAAAAAAAAAEAAABFAAAAAAAAAAEAAAAuAAAAAAAAAAAAAAAAAAAAAQAAACAAAAAAAAAAAQAAAFEAAAAAAAAAAQAAACYAAAAEAAAAAQAAAAgAAAAAAAAAAAAAAAEAAADrAwAAAAAAAAEAAADsAwAAAAAAAAEAAADbAAAAAAAAAAEAAADdAAAAAAAAAAEAAAAhAAAAAAAAAAEAAAAiAAAAAAAAAAAAAAABAAAAQgAAAAAAAAAAAAAAAAAAAAEAAADrAwAAAAAAAAEAAADsAwAAAAAAAAEAAABBAAAAAAAAAAEAAABEAAAAAAAAAAEAAABTAAAAAAAAAAEAAABXAAAAAAAAAAEAAAAlAAAAAAAAAAEAAAAnAAAAAAAAAAEAAAAoAAAAAAAAAAEAAAAmAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

	local function SetControlsTo(guid, data, enabled)
		GLOBAL.Profile:SetControls(guid, data, enabled)
		GLOBAL.Profile:Save()
		GLOBAL.TheInputProxy:LoadControls(guid, data, enabled)
	end

	local function ResetControlsToModDefaults()
		SetControlsTo(controls_guid, controls_data, true)
	end

	AddClassPostConstruct("screens/controlsscreen", function(self)
		-- for restoring previous input controls to mimic the soft reset behavior of the game's own reset button
		local old_guid, old_data, old_enabled
		local function save_current_controls()
			old_guid, old_data, old_enabled = GLOBAL.TheInputProxy:SaveControls(self.devices[1].data)
		end
		save_current_controls()
		local reset_in_progress = false
		-- add button for resetting to mod defaults
		local ImageButton = require("widgets/imagebutton")
		local left_col = -GLOBAL.RESOLUTION_X * 0.25 - 70
		self.dsa_reset_button = self.root:AddChild(ImageButton())
		self.dsa_reset_button:SetPosition(left_col, -320, 0)
		self.dsa_reset_button:SetText("Reset to Access Mod Defaults")
		self.dsa_reset_button.text:SetColour(0, 0, 0, 1)
		self.dsa_reset_button:SetFont(GLOBAL.BUTTONFONT)
		self.dsa_reset_button:SetTextSize(32)
		self.dsa_reset_button:SetOnClick(function()
			ResetControlsToModDefaults()
			GLOBAL.TheInputProxy:LoadCurrentControlMapping()
			self:MakeDirty()
			self:RefreshControls()
			reset_in_progress = true
		end)

		self.cancelbutton:SetFocusChangeDir(GLOBAL.MOVE_DOWN, self.dsa_reset_button)
		self.dsa_reset_button:SetFocusChangeDir(GLOBAL.MOVE_UP, self.cancelbutton)
		self.dsa_reset_button:SetFocusChangeDir(GLOBAL.MOVE_RIGHT, self.cancelbutton.focus_flow[GLOBAL.MOVE_RIGHT])

		-- update saved controls when applied
		local Apply = self.Apply
		self.Apply = function(self)
			save_current_controls()
			reset_in_progress = false
			return Apply(self)
		end

		-- restore previous saved controls if reset still in progress when closing
		local OnDestroy = self.OnDestroy
		self.OnDestroy = function(self)
			if reset_in_progress then
				SetControlsTo(old_guid, old_data, old_enabled)
			end
			OnDestroy(self)
		end
	end)

	-- reset game controls to mod defaults when mod runs for first time
	AddGamePostInit(function()
		local mod_file = "dont_starve_access.json"
		-- CheckPersistentStringExists does not seem to work, so checking existence using GetPersistentString instead
		GLOBAL.TheSim:GetPersistentString(mod_file, function(success, data)
			if success then
				print(mod_file .. " loaded successfully")
			else
				ResetControlsToModDefaults()
				print("Configured game controls")
				local initial_config = "{}" -- empty json
				local encode = false -- don't obfuscate the data
				local local_file = false -- save using cloud
				GLOBAL.TheSim:SetPersistentString(mod_file, initial_config, encode, function(success)
					if success then
						print("Initialized " .. mod_file)
					else
						print("Failed to initialize " .. mod_file)
					end
				end, local_file)
			end
		end)
	end)
end

do -- stuck moving alert
	AddPlayerPostInit(function(player)
		local last_position = player:GetPosition()
		local was_moving = false
		local THRESHOLD_DIST_SQ = 1
		player:DoPeriodicTask(1, function()
			local current_position = player:GetPosition()
			local currently_moving = player.sg:HasStateTag("moving")
			local dist_sq = current_position:DistSq(last_position)
			if was_moving and currently_moving and dist_sq <= THRESHOLD_DIST_SQ then
				player.SoundEmitter:PlaySound("dont_starve_access/player/bonk")
			end
			was_moving = currently_moving
			last_position = current_position
		end)
	end)
end

do -- panning status sounds
	AddClassPostConstruct("widgets/statusdisplays", function(self)
		local do_nothing = function() end
		local dummy_sound_emitter = {
			PlaySound = do_nothing,
		}
		for _, stat in ipairs({
			{ delta_method = "HealthDelta", name = "health", down_pitch = -0.4 },
			{ delta_method = "SanityDelta", name = "sanity", down_pitch = -0.4 },
			{ delta_method = "HungerDelta", name = "hunger", up_pitch = -0.9, down_pitch = -1.2 },
		}) do
			local up_pitch = stat.up_pitch or 0
			local down_pitch = stat.down_pitch or 0
			local Delta = self[stat.delta_method]
			self[stat.delta_method] = function(self, data)
				local original_GetSound = GLOBAL.TheFrontEnd.GetSound
				GLOBAL.TheFrontEnd.GetSound = function()
					return dummy_sound_emitter
				end
				Delta(self, data)
				GLOBAL.TheFrontEnd.GetSound = original_GetSound

				quarantined(function()
					local should_report = not data.overtime
					-- check if periodic change should be reported
					if not should_report and GetModConfigData("report_" .. stat.name .. "_periodic") then
						local interval = GetModConfigData("report_" .. stat.name .. "_periodic_interval")
						local new_p = math.floor(data.newpercent * 100)
						local old_p = math.floor(data.oldpercent * 100)
						should_report = new_p ~= old_p and new_p % interval == 0
					end
					if should_report then
						local message =
							stat.name .. " " .. (data.newpercent == 1 and "full" or math.floor(data.newpercent * 100)),
							false
						local pan = data.newpercent * 2 - 1
						if data.newpercent > data.oldpercent then
							Speak(message, false)
							GLOBAL.TheFrontEnd:GetSound():PlaySoundWithParams(
								"dont_starve_access/player/" .. stat.name .. "_up",
								{ pitch = up_pitch, pan = pan }
							)
						elseif data.newpercent < data.oldpercent then
							Speak(message, false)
							GLOBAL.TheFrontEnd:GetSound():PlaySoundWithParams(
								"dont_starve_access/player/" .. stat.name .. "_down",
								{ pitch = down_pitch, pan = pan }
							)
						end
					end
				end)
			end
		end
	end)
end

-- debug combat
--[[AddPlayerPostInit(function(player)
	player.components.health:SetInvincible(true)
end)
AddHotkeyHandler(GLOBAL.KEY_R, function()
	local world = GLOBAL.GetWorld()
	if not world then
		return
	end
	world.components.hounded:ReleaseHound()
end)--]]
