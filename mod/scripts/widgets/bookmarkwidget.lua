local Button = require("widgets/button")

local BookmarkWidget = Class(Button, function(self, bookmark, manager)
	Button._ctor(self)

	self.bookmark = bookmark -- Read-only reference supplied by the caller.
	self.display_name = bookmark.name or ""
	self.manager = manager
	self.is_selected = false

	self:SetText(self.display_name)
	self:SetTextSize(30)

	self:SetOnClick(function()
		if self.manager then
			self.manager:SetSelectedBookmark(self)
			self:SetFocus()
		end
	end)

	self:UpdateSelectionAppearance()
end)

function BookmarkWidget:OnGainFocus()
	-- Preserve Button's inherited focus behavior.
	BookmarkWidget._base.OnGainFocus(self)

	if self.manager then
		self.manager:SetSelectedBookmark(self)
	end
end

function BookmarkWidget:OnLoseFocus()
	-- Preserve Button's inherited focus-loss behavior.
	BookmarkWidget._base.OnLoseFocus(self)
end

function BookmarkWidget:SetSelected(selected)
	self.is_selected = selected
	self:UpdateSelectionAppearance()
end

function BookmarkWidget:SetDisplayName(name)
	self.display_name = name or ""
	self:SetText(self.display_name)
end

function BookmarkWidget:UpdateSelectionAppearance()
	-- Selection remains visible even after focus moves to the action column.
	if self.is_selected then
		self:SetTextColour(1, 0.82, 0.35, 1)
		self:SetTextFocusColour(1, 0.95, 0.65, 1)
	else
		self:SetTextColour(0.9, 0.9, 0.9, 1)
		self:SetTextFocusColour(1, 1, 1, 1)
	end
end

return BookmarkWidget
