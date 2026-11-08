local Widget = require("widgets/widget")
local Button = require("widgets/button")
local Text = require("widgets/text")
local Image = require("widgets/image")

local DeleteBookmarkDialog = Class(Widget, function(self, bookmark_name, on_yes, on_no)
	Widget._ctor(self, "DeleteBookmarkDialog")

	-- A separate panel keeps the confirmation readable above the manager.
	self.background = self:AddChild(Image("images/global.xml", "square.tex"))
	self.background:SetSize(540, 300)
	self.background:SetTint(0.075, 0.06, 0.045, 0.98)
	self.background:SetPosition(0, 0, 0)
	self.background:MoveToBack()

	self.on_yes = on_yes
	self.on_no = on_no

	self.title = self:AddChild(Text(BUTTONFONT, 38))
	self.title:SetString("Delete bookmark?")
	self.title:SetPosition(0, 105, 0)

	self.message = self:AddChild(Text(BUTTONFONT, 27))
	self.message:SetString('Are you sure you want to delete\n"' .. tostring(bookmark_name) .. '"?')
	self.message:SetPosition(0, 45, 0)

	self.yes_button = self:AddChild(Button())
	self.yes_button:SetText("Yes, delete it")
	self.yes_button:SetTextSize(28)
	self.yes_button:SetPosition(-135, -55, 0)
	self.yes_button:SetOnClick(function()
		if self.on_yes then
			self.on_yes()
		end
	end)

	self.no_button = self:AddChild(Button())
	self.no_button:SetText("No, nevermind")
	self.no_button:SetTextSize(28)
	self.no_button:SetPosition(135, -55, 0)
	self.no_button:SetOnClick(function()
		if self.on_no then
			self.on_no()
		end
	end)

	-- Native Widget focus flow. Left/right moves between the horizontal
	-- confirmation choices; no custom directional input handling.
	self.yes_button:SetFocusChangeDir(MOVE_RIGHT, self.no_button)
	self.no_button:SetFocusChangeDir(MOVE_LEFT, self.yes_button)

	-- The owning screen sets focus after attaching this dialog to its tree.
end)

return DeleteBookmarkDialog
