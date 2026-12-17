local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Button = require("widgets/button")
local Text = require("widgets/text")
local Image = require("widgets/image")

local BookmarkWidget = require("widgets/bookmarkwidget")
local DeleteBookmarkDialog = require("screens/deletebookmarkdialog")
local BookmarkNameDialog = require("screens/bookmarknamedialog")

local BookmarkManager = Class(
	Screen,
	function(self, bookmarks, on_create_new_bookmark, on_delete_bookmark, on_rename_bookmark)
		Screen._ctor(self, "BookmarkManager")

		assert(
			type(on_create_new_bookmark) == "function",
			"BookmarkManager requires an on_create_new_bookmark callback"
		)
		assert(type(on_delete_bookmark) == "function", "BookmarkManager requires an on_delete_bookmark callback")
		assert(type(on_rename_bookmark) == "function", "BookmarkManager requires an on_rename_bookmark callback")

		self.on_create_new_bookmark = on_create_new_bookmark
		self.on_delete_bookmark = on_delete_bookmark
		self.on_rename_bookmark = on_rename_bookmark

		-- Screen widgets are positioned relative to the screen's lower-left origin.
		-- Center a content root so the two-column layout is centered at any resolution.
		local screen_width, screen_height = TheSim:GetScreenSize()
		self.content_root = self:AddChild(Widget("BookmarkManagerContent"))
		self.content_root:SetPosition(screen_width * 0.5, screen_height * 0.5, 0)

		-- One shared panel provides contrast for the title, bookmark list and actions.
		-- Add it before the content and explicitly send it behind the other widgets.
		self.background = self.content_root:AddChild(Image("images/global.xml", "square.tex"))
		self.background:SetSize(820, 570)
		self.background:SetTint(0.12, 0.095, 0.065, 0.94)
		self.background:SetPosition(0, 0, 0)
		self.background:MoveToBack()

		self.bookmarks = {} -- Internal array; contains references to caller-owned objects.
		self.bookmark_widgets = {} -- Parallel array to self.bookmarks.
		self.selected_bookmark = nil
		self.selected_bookmark_index = nil
		self.selected_bookmark_widget = nil

		self.last_focused_action = nil
		self.delete_dialog = nil
		self.name_dialog = nil
		self.on_closed = nil
		self._pause_owned = true

		self.title = self.content_root:AddChild(Text(BUTTONFONT, 44))
		self.title:SetString("Bookmark Manager")
		self.title:SetPosition(0, 245, 0)

		self.bookmark_list = self.content_root:AddChild(Widget("BookmarkList"))
		self.bookmark_list:SetPosition(-220, 20, 0)

		self.actions = self.content_root:AddChild(Widget("BookmarkActions"))
		self.actions:SetPosition(250, 20, 0)

		self.bookmark_heading = self.bookmark_list:AddChild(Text(BUTTONFONT, 30))
		self.bookmark_heading:SetString("Bookmarks")
		self.bookmark_heading:SetPosition(0, 185, 0)

		self.action_heading = self.actions:AddChild(Text(BUTTONFONT, 30))
		self.action_heading:SetString("Actions")
		self.action_heading:SetPosition(0, 185, 0)

		self.new_button = self.actions:AddChild(Button())
		self.new_button:SetText("New")
		self.new_button:SetTextSize(32)
		self.new_button:SetPosition(0, 90, 0)
		self.new_button:SetOnClick(function()
			self:OpenNewBookmarkDialog()
		end)

		self.rename_button = self.actions:AddChild(Button())
		self.rename_button:SetText("Rename")
		self.rename_button:SetTextSize(32)
		self.rename_button:SetPosition(0, 35, 0)
		self.rename_button:SetOnClick(function()
			self:OpenRenameBookmarkDialog()
		end)

		self.delete_button = self.actions:AddChild(Button())
		self.delete_button:SetText("Delete")
		self.delete_button:SetTextSize(32)
		self.delete_button:SetPosition(0, -20, 0)
		self.delete_button:SetOnClick(function()
			self:OpenDeleteConfirmation()
		end)

		self.close_button = self.actions:AddChild(Button())
		self.close_button:SetText("Close")
		self.close_button:SetTextSize(32)
		self.close_button:SetPosition(0, -75, 0)
		self.close_button:SetOnClick(function()
			TheFrontEnd:PopScreen()
		end)

		self.last_focused_action = self.new_button

		local function TrackActionFocus(button)
			local old_on_gain_focus = button.OnGainFocus
			button.OnGainFocus = function(widget, ...)
				if old_on_gain_focus then
					old_on_gain_focus(widget, ...)
				end
				self.last_focused_action = button
			end
		end

		TrackActionFocus(self.new_button)
		TrackActionFocus(self.rename_button)
		TrackActionFocus(self.delete_button)
		TrackActionFocus(self.close_button)

		self:RebuildActionFocusFlow()

		-- The supplied array and bookmark objects are treated as read-only.
		if bookmarks ~= nil then
			for _, bookmark in ipairs(bookmarks) do
				self:AddBookmarkWidget(bookmark)
			end
		end

		-- Initial focus is always New. The first bookmark remains selected
		-- in the list, but does not receive keyboard focus until the user moves
		-- left into the bookmark column.
		self.new_button:SetFocus()

		-- This is the original single-player game's pause API, as confirmed by
		-- the mod author. OnDestroy releases only this screen's pause reason.
		SetPause(true, "bookmark_manager")
	end
)

function BookmarkManager:IsActionAvailable(button)
	if button == self.rename_button or button == self.delete_button then
		return self.selected_bookmark ~= nil
	end
	return true
end

function BookmarkManager:RebuildActionFocusFlow()
	local ordered = { self.new_button, self.rename_button, self.delete_button, self.close_button }
	local available = {}

	for _, button in ipairs(ordered) do
		button:ClearFocusDirs()
		local enabled = self:IsActionAvailable(button)
		button:SetEnabled(enabled)
		if enabled then
			table.insert(available, button)
		end
	end

	for index, button in ipairs(available) do
		if available[index - 1] then
			button:SetFocusChangeDir(MOVE_UP, available[index - 1])
		end
		if available[index + 1] then
			button:SetFocusChangeDir(MOVE_DOWN, available[index + 1])
		end
		button:SetFocusChangeDir(MOVE_LEFT, function()
			return self.selected_bookmark_widget or self.bookmark_list
		end)
	end

	if not self:IsActionAvailable(self.last_focused_action) then
		self.last_focused_action = self.new_button
	end

	self.bookmark_list:ClearFocusDirs()
	self.bookmark_list:SetFocusChangeDir(MOVE_RIGHT, function()
		return self.last_focused_action or self.new_button
	end)
end

function BookmarkManager:OpenNewBookmarkDialog()
	if self.name_dialog ~= nil then
		return
	end

	self.name_dialog = self.content_root:AddChild(BookmarkNameDialog("New bookmark", "", function(name)
		self:CloseNameDialog()
		self:on_create_new_bookmark(name)
	end, function()
		self:CloseNameDialog()
	end))
	self.name_dialog:BeginEditing()
end

function BookmarkManager:OpenRenameBookmarkDialog()
	if self.name_dialog ~= nil or self.selected_bookmark == nil then
		return
	end

	local bookmark = self.selected_bookmark
	local bookmark_id = bookmark.id
	local bookmark_widget = self.selected_bookmark_widget

	self.name_dialog = self.content_root:AddChild(BookmarkNameDialog("Rename bookmark", "", function(new_name)
		self:CloseNameDialog()
		self:on_rename_bookmark(bookmark_id, new_name)
		-- Update only the widget's display value. The supplied bookmark
		-- object remains read-only and is never modified by this screen.
		if bookmark_widget then
			bookmark_widget:SetDisplayName(new_name)
		end
	end, function()
		self:CloseNameDialog()
	end))
	self.name_dialog:BeginEditing()
end

function BookmarkManager:CloseNameDialog()
	if self.name_dialog == nil then
		return
	end

	local dialog = self.name_dialog
	self.name_dialog = nil
	dialog:Kill()

	if self.last_focused_action and self.last_focused_action:IsVisible() then
		self.last_focused_action:SetFocus()
	else
		self.new_button:SetFocus()
	end
end

function BookmarkManager:AddBookmarkWidget(bookmark)
	assert(bookmark ~= nil and bookmark.id ~= nil, "AddBookmarkWidget expects a bookmark with an id")

	-- Keep a private array of references; do not mutate the input array/object.
	table.insert(self.bookmarks, bookmark)

	local widget = self.bookmark_list:AddChild(BookmarkWidget(bookmark, self))
	self.bookmark_widgets[#self.bookmark_widgets + 1] = widget

	self:LayoutBookmarkWidgets()
	self:RebuildBookmarkFocusFlow()

	if self.selected_bookmark_widget == nil then
		self:SetSelectedBookmark(widget)
	end

	return widget
end

function BookmarkManager:LayoutBookmarkWidgets()
	local count = #self.bookmark_widgets
	local first_y = math.min(145, ((count - 1) * 36) / 2)

	for index, widget in ipairs(self.bookmark_widgets) do
		widget:SetPosition(0, first_y - ((index - 1) * 52), 0)
	end
end

function BookmarkManager:RebuildBookmarkFocusFlow()
	for index, widget in ipairs(self.bookmark_widgets) do
		widget:ClearFocusDirs()

		if self.bookmark_widgets[index - 1] then
			widget:SetFocusChangeDir(MOVE_UP, self.bookmark_widgets[index - 1])
		end

		if self.bookmark_widgets[index + 1] then
			widget:SetFocusChangeDir(MOVE_DOWN, self.bookmark_widgets[index + 1])
		end
	end

	self:RebuildActionFocusFlow()
end

function BookmarkManager:SetSelectedBookmark(widget)
	if widget == nil then
		self.selected_bookmark = nil
		self.selected_bookmark_index = nil
		self.selected_bookmark_widget = nil
	else
		self.selected_bookmark_widget = widget
		self.selected_bookmark = widget.bookmark

		for index, candidate in ipairs(self.bookmark_widgets) do
			if candidate == widget then
				self.selected_bookmark_index = index
				break
			end
		end
	end

	for _, candidate in ipairs(self.bookmark_widgets) do
		candidate:SetSelected(candidate == self.selected_bookmark_widget)
	end

	self:RebuildActionFocusFlow()
end

function BookmarkManager:OpenDeleteConfirmation()
	if self.delete_dialog ~= nil or self.name_dialog ~= nil or self.selected_bookmark == nil then
		return
	end

	local bookmark = self.selected_bookmark
	local bookmark_id = bookmark.id

	self.delete_dialog = self.content_root:AddChild(DeleteBookmarkDialog(bookmark.name, function()
		self:ConfirmDeleteBookmark(bookmark_id)
	end, function()
		self:CloseDeleteConfirmation()
	end))

	-- Focus only after the dialog is attached, so focus propagates to this
	-- screen and the underlying action column loses focus.
	self.delete_dialog.no_button:SetFocus()
end

function BookmarkManager:CloseDeleteConfirmation()
	if self.delete_dialog == nil then
		return
	end

	local dialog = self.delete_dialog
	self.delete_dialog = nil
	dialog:Kill()

	-- Restore the action that opened the dialog.
	if self.delete_button and self.delete_button:IsVisible() then
		self.delete_button:SetFocus()
	end
end

function BookmarkManager:ConfirmDeleteBookmark(id)
	if self.delete_dialog == nil then
		return
	end

	-- Capture the UI index before invoking the business-logic hook.
	local delete_index = self.selected_bookmark_index
	local delete_widget = self.selected_bookmark_widget

	-- Delegate bookmark data changes to the caller. UI cleanup remains here.
	self:on_delete_bookmark(id)

	-- Close the modal before changing the focus graph.
	local dialog = self.delete_dialog
	self.delete_dialog = nil
	dialog:Kill()

	if delete_index ~= nil and delete_widget ~= nil then
		-- Remove the widget from its parent and destroy it.
		delete_widget:Kill()

		table.remove(self.bookmarks, delete_index)
		table.remove(self.bookmark_widgets, delete_index)
	end

	self:SetSelectedBookmark(nil)
	self:LayoutBookmarkWidgets()
	self:RebuildBookmarkFocusFlow()

	-- Keep the same visual row selected where possible; otherwise select
	-- the new last row. If the list is empty, focus New.
	if #self.bookmark_widgets > 0 then
		local next_index = math.min(delete_index or 1, #self.bookmark_widgets)
		local next_widget = self.bookmark_widgets[next_index]
		self:SetSelectedBookmark(next_widget)
		next_widget:SetFocus()
	else
		self.new_button:SetFocus()
	end
end

function BookmarkManager:OnControl(control, down)
	if BookmarkManager._base.OnControl(self, control, down) then
		return true
	end

	if not down and control == CONTROL_CANCEL then
		if self.name_dialog ~= nil then
			self:CloseNameDialog()
		elseif self.delete_dialog ~= nil then
			self:CloseDeleteConfirmation()
		else
			TheFrontEnd:PopScreen()
		end
		return true
	end

	return false
end

function BookmarkManager:OnDestroy()
	if self._pause_owned then
		self._pause_owned = false
		SetPause(false, "bookmark_manager")
	end

	if self.on_closed then
		self.on_closed()
		self.on_closed = nil
	end

	if Screen.OnDestroy then
		Screen.OnDestroy(self)
	end
end

return BookmarkManager
