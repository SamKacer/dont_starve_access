local Button = require("widgets/button")

local BookmarkWidget = Class(Button, function(self, bookmark, manager)
	Button._ctor(self)

	self.bookmark = bookmark -- Read-only reference supplied by the caller.
	self.manager = manager
	self.is_selected = false

	self:SetText(bookmark.name or "")
	self:SetTextSize(30)

	local old_on_gain_focus = self.OnGainFocus
	self.OnGainFocus = function(widget, ...)
		if old_on_gain_focus then
			old_on_gain_focus(widget, ...)
		end

		if widget.manager then
			widget.manager:SetSelectedBookmark(widget)
		end
	end

	self:SetOnClick(function()
		if self.manager then
			self.manager:SetSelectedBookmark(self)
			self:SetFocus()
		end
	end)

	self:UpdateSelectionAppearance()
end)

function BookmarkWidget:SetSelected(selected)
	self.is_selected = selected
	self:UpdateSelectionAppearance()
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
