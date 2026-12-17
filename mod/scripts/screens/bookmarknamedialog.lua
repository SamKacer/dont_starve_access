local Widget = require("widgets/widget")
local Text = require("widgets/text")
local TextEdit = require("widgets/textedit")
local Image = require("widgets/image")

local BookmarkNameDialog = Class(Widget, function(self, title, initial_name, on_confirm, on_cancel)
	Widget._ctor(self, "BookmarkNameDialog")

	self.on_confirm = on_confirm
	self.on_cancel = on_cancel
	self.closing = false

	self.background = self:AddChild(Image("images/global.xml", "square.tex"))
	self.background:SetSize(600, 300)
	self.background:SetTint(0.075, 0.06, 0.045, 0.98)
	self.background:SetPosition(0, 0, 0)
	self.background:MoveToBack()

	self.title = self:AddChild(Text(BUTTONFONT, 38))
	self.title:SetString(title)
	self.title:SetPosition(0, 95, 0)

	self.input_background = self:AddChild(Image("images/global.xml", "square.tex"))
	self.input_background:SetSize(470, 58)
	self.input_background:SetTint(0.22, 0.18, 0.13, 1)
	self.input_background:SetPosition(0, 15, 0)

	self.name_edit = self:AddChild(TextEdit(BUTTONFONT, 32, initial_name or ""))
	self.name_edit:SetPosition(0, 15, 0)
	self.name_edit:SetTextLengthLimit(64)
	self.name_edit:SetAllowClipboardPaste(true)
	self.name_edit.OnTextEntered = function(_, text)
		self:Confirm(text)
	end

	self.instructions = self:AddChild(Text(BUTTONFONT, 22))
	self.instructions:SetString("Press Accept to confirm  |  Esc to cancel")
	self.instructions:SetPosition(0, -65, 0)
end)

function BookmarkNameDialog:BeginEditing()
	if self.name_edit then
		self.name_edit:SetEditing(true)
	end
end

function BookmarkNameDialog:Confirm(text)
	if self.closing then
		return
	end

	self.closing = true
	if self.on_confirm then
		self.on_confirm(text or "")
	end
end

function BookmarkNameDialog:Cancel()
	if self.closing then
		return
	end

	self.closing = true
	if self.on_cancel then
		self.on_cancel()
	end
end

function BookmarkNameDialog:OnControl(control, down)
	-- Handle these before TextEdit:OnControl. TextEdit starts editing on the
	-- CONTROL_ACCEPT key-up event, whereas this dialog treats Accept as submit.
	if control == CONTROL_ACCEPT then
		if down then
			self:Confirm(self.name_edit:GetLineEditString())
		end
		return true
	end

	if control == CONTROL_CANCEL then
		if not down then
			self:Cancel()
		end
		return true
	end

	return BookmarkNameDialog._base.OnControl(self, control, down)
end

return BookmarkNameDialog
