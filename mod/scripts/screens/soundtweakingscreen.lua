local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Button = require("widgets/button")
local Text = require("widgets/text")
local Image = require("widgets/image")

local function DbToVolumePercentage(db)
	db = math.max(-60, math.min(0, db))
	return 10 ^ (db / 20)
end

local SoundTweakingScreen = Class(Screen, function(self, sounds)
	Screen._ctor(self, "SoundTweakingScreen")

	self.sounds = {}
	self.sound_buttons = {}
	self._reported = false

	local screen_width, screen_height = TheSim:GetScreenSize()
	self.content_root = self:AddChild(Widget("SoundTweakingStudioContent"))
	self.content_root:SetPosition(screen_width * 0.5, screen_height * 0.5, 0)

	self.background = self.content_root:AddChild(Image("images/global.xml", "square.tex"))
	self.background:SetSize(760, 620)
	self.background:SetTint(0.12, 0.095, 0.065, 0.94)
	self.background:SetPosition(0, 0, 0)
	self.background:MoveToBack()

	self.title = self.content_root:AddChild(Text(BUTTONFONT, 40))
	self.title:SetString("Sound Tweaking Studio")
	self.title:SetPosition(0, 270, 0)

	self.sound_list = self.content_root:AddChild(Widget("SoundTweakingStudioList"))
	self.sound_list:SetPosition(0, 230, 0)

	for _, sound in ipairs(sounds or {}) do
		local entry = {
			sound = sound.sound,
			label = sound.label,
			volume_db = 0,
			pitch = 0.0,
		}
		table.insert(self.sounds, entry)
	end

	local count = #self.sounds
	local row_spacing = 43
	local max_visible_height = 500
	if count > 0 then
		row_spacing = math.min(43, max_visible_height / count)
	end
	local first_y = -((count - 1) * row_spacing) * 0.5

	for index, entry in ipairs(self.sounds) do
		local button = self.sound_list:AddChild(Button())
		button:SetTextSize(23)
		button:SetPosition(0, first_y - ((index - 1) * row_spacing), 0)
		button:SetText("")
		self.sound_buttons[index] = button
		entry.button = button

		button:SetOnClick(function()
			self:PlayEntry(entry)
		end)

		local old_on_gain_focus = button.OnGainFocus
		button.OnGainFocus = function(widget, ...)
			if old_on_gain_focus then
				old_on_gain_focus(widget, ...)
			end
			self:PlayEntry(entry)
		end

		self:UpdateEntryText(entry)
	end

	for index, button in ipairs(self.sound_buttons) do
		button:ClearFocusDirs()
		if self.sound_buttons[index - 1] then
			button:SetFocusChangeDir(MOVE_UP, self.sound_buttons[index - 1])
		end
		if self.sound_buttons[index + 1] then
			button:SetFocusChangeDir(MOVE_DOWN, self.sound_buttons[index + 1])
		end
	end

	if self.sound_buttons[1] then
		self.sound_buttons[1]:SetFocus()
	end
end)

function SoundTweakingScreen:UpdateEntryText(entry)
	entry.button:SetText(
		string.format("%s    Volume: %d dB    Pitch: %.1f", tostring(entry.label), entry.volume_db, entry.pitch)
	)
end

function SoundTweakingScreen:PlayEntry(entry)
	TheFrontEnd:GetSound():PlaySoundWithParams(entry.sound, {
		pitch = entry.pitch,
		volume_db = DbToVolumePercentage(entry.volume_db),
		pan = 0,
	})
end

function SoundTweakingScreen:ChangeVolume(delta)
	local focused = TheFrontEnd:GetFocusWidget()
	for _, entry in ipairs(self.sounds) do
		if entry.button == focused then
			local next_volume = math.max(-60, math.min(0, entry.volume_db + delta))
			if next_volume ~= entry.volume_db then
				entry.volume_db = next_volume
				self:UpdateEntryText(entry)
				self:PlayEntry(entry)
			end
			return true
		end
	end
	return false
end

function SoundTweakingScreen:ChangePitch(delta)
	local focused = TheFrontEnd:GetFocusWidget()
	for _, entry in ipairs(self.sounds) do
		if entry.button == focused then
			local next_pitch = math.max(-12.0, math.min(12.0, entry.pitch + delta))
			next_pitch = math.floor(next_pitch * 10 + 0.5) / 10
			if next_pitch ~= entry.pitch then
				entry.pitch = next_pitch
				self:UpdateEntryText(entry)
				self:PlayEntry(entry)
			end
			return true
		end
	end
	return false
end

function SoundTweakingScreen:OnFocusMove(dir, down)
	if down then
		if dir == MOVE_LEFT then
			return self:ChangeVolume(-2)
		elseif dir == MOVE_RIGHT then
			return self:ChangeVolume(2)
		end
	end

	return SoundTweakingScreen._base.OnFocusMove(self, dir, down)
end

function SoundTweakingScreen:OnControl(control, down)
	if SoundTweakingScreen._base.OnControl(self, control, down) then
		return true
	end

	if not down then
		if control == CONTROL_CANCEL then
			TheFrontEnd:PopScreen()
			return true
		elseif control == CONTROL_PREVVALUE then
			return self:ChangePitch(-0.2)
		elseif control == CONTROL_NEXTVALUE then
			return self:ChangePitch(0.2)
		end
	end

	return false
end

function SoundTweakingScreen:OnDestroy()
	if not self._reported then
		self._reported = true
		local lines = {}
		for _, entry in ipairs(self.sounds) do
			table.insert(
				lines,
				string.format(
					"%s: volume=%s, pitch=%.1f",
					tostring(entry.label),
					tostring(entry.volume_db),
					entry.pitch
				)
			)
		end
		print(table.concat(lines, "\n"))
	end

	if Screen.OnDestroy then
		Screen.OnDestroy(self)
	end
end

return SoundTweakingScreen
