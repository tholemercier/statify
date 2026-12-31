-- Statify - small building blocks for the window.

local _, ns = ...
local Game = ns.Game

local W = {}
ns.Widgets = W

function W.Text(parent, font, justify)
	local text = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
	text:SetJustifyH(justify or "LEFT")
	text:SetWordWrap(false)
	return text
end

function W.Fill(parent, layer, r, g, b, a)
	local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
	texture:SetColorTexture(r, g, b, a)
	return texture
end

function W.Color(hex, text)
	return "|c" .. hex .. text .. "|r"
end

-- A tooltip with a title and an explanation. Both can be a function.
function W.Tooltip(frame, title, text, anchor)
	frame:HookScript("OnEnter", function(self)
		local body = type(text) == "function" and text() or text
		if not body then return end
		GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
		GameTooltip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
		GameTooltip:AddLine(body, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

function W.Button(parent, text, width, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

function W.Check(parent, text, onClick)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check.Text:SetFontObject("GameFontHighlightSmall")
	-- The label belongs to the clickable area.
	function check:SetLabel(label)
		self.Text:SetText(label)
		self:SetHitRectInsets(0, -self.Text:GetStringWidth() - 4, 0, 0)
	end
	check:SetLabel(text)
	check:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
	return check
end

local LONGEST_MENU = 480             -- a longer list inside a menu gets a scroll bar

-- A menu with one choice. list() returns { value =, text = }, { title = } or { divider = true },
-- and for menus that also do something { button = text, action = function } or { menu = text, options = list }.
-- get() returns the chosen value, or two when the menu has two kinds of them.
-- shown() is the text of the closed menu, when it is not simply the chosen line.
function W.Choice(parent, width, list, get, set, shown)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dropdown:SetWidth(width)
	if shown then dropdown:SetSelectionText(shown) end
	local function IsChosen(value)
		local one, two = get()
		return value == one or value == two
	end
	-- The menu closes after the click, and its text can be another one by then.
	local function UpdateLater()
		C_Timer.After(0, function() dropdown:ShowValue() end)
	end
	local function Choose(value)
		set(value)
		UpdateLater()
	end
	local function Add(root, options)
		for _, option in ipairs(options) do
			if option.title then
				root:CreateTitle(option.title)
			elseif option.divider then
				root:CreateDivider()
			elseif option.button then
				root:CreateButton(option.button, function()
					option.action()
					UpdateLater()
				end)
			elseif option.menu then
				local inside = root:CreateButton(option.menu)
				inside:SetScrollMode(LONGEST_MENU)
				Add(inside, option.options)
			else
				local line = root:CreateRadio(option.text, IsChosen, Choose, option.value)
				if option.tip then line:SetTooltip(option.tip) end
			end
		end
	end
	dropdown:SetupMenu(function(_, root) Add(root, list()) end)
	-- Shows a value that was changed somewhere else.
	function dropdown:ShowValue()
		if self:IsVisible() and not self:IsMenuOpen() then self:GenerateMenu() end
	end
	return dropdown
end

-- A small box for a number. onDone(text) is called when the box is left.
function W.NumberBox(parent, width, onDone)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	box:SetMaxLetters(8)
	box:SetJustifyH("CENTER")
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	box:HookScript("OnEditFocusLost", function(self) onDone(self:GetText()) end)
	return box
end

-- A box for a small whole number, with an arrow on both sides.
function W.NumberPicker(parent, low, high, get, set)
	local box = CreateFrame("EditBox", nil, parent, "NumericInputSpinnerTemplate")
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(#tostring(high))
	box.clampIfInputExceedsRange = true
	box:SetMinMaxValues(low, high)
	box:SetOnValueChangedCallback(function(self)
		if self:GetValue() ~= get() then set(self:GetValue()) end
	end)
	-- An arrow that is held down while the window closes would go on counting later.
	box:HookScript("OnHide", function(self) self:EndIncrement() end)
	-- Shows a value that was changed somewhere else.
	function box:ShowValue() self:SetValue(get()) end
	return box
end

-- A window of its own that can be moved and closed. onMoved(position) is called after dragging.
function W.Window(name, width, height, title, strata, onMoved)
	local window = CreateFrame("Frame", name, UIParent, "DefaultPanelTemplate")
	window:Hide()
	window:SetSize(width, height)
	window:SetFrameStrata(strata)
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", function(self) self:StartMoving() end)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relative, x, y = self:GetPoint()
		if onMoved then onMoved({ point, relative, x, y }) end
	end)
	window:SetTitle(title)
	local close = CreateFrame("Button", nil, window, "UIPanelCloseButtonDefaultAnchors")
	close:SetScript("OnClick", function() window:Hide() end)
	tinsert(UISpecialFrames, name)
	return window
end

-- Redraws a window soon after one of these events. A closed window listens to nothing, and in a fight
-- an open one stays as it is until the end.
function W.Watch(window, pause, events, redraw)
	local planned = false
	local function Now()
		planned = false
		redraw()
	end
	local watcher = CreateFrame("Frame")
	watcher:SetScript("OnEvent", function(_, event, id)
		-- Item data also arrives for the game and for other addons.
		if planned or event == "ITEM_DATA_LOAD_RESULT" and not Game.HasAskedFor(id) then return end
		planned = true
		C_Timer.After(pause, function() Game.AfterFight(Now) end)
	end)
	window:HookScript("OnShow", function()
		for _, event in ipairs(events) do watcher:RegisterEvent(event) end
	end)
	window:HookScript("OnHide", function() watcher:UnregisterAllEvents() end)
end

-- A box for long texts. The box itself is area.box.
function W.TextArea(parent, width, height)
	local area = CreateFrame("Frame", nil, parent)
	area:SetSize(width, height)
	W.Fill(area, "BACKGROUND", 0, 0, 0, 0.45):SetAllPoints()
	local scroll = CreateFrame("ScrollFrame", nil, area, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -6)
	scroll:SetPoint("BOTTOMRIGHT", -26, 6)
	local box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject("ChatFontNormal")
	box:SetWidth(width - 34)
	box:SetHeight(height - 12)
	scroll:SetScrollChild(box)
	-- The whole area takes the click, not only the lines that have text.
	area:EnableMouse(true)
	area:SetScript("OnMouseDown", function() box:SetFocus() end)
	area.box = box
	return area
end

function W.ArrowButton(parent, direction, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(16, 16)
	button:SetNormalTexture("Interface\\Buttons\\Arrow-" .. direction .. "-Up")
	button:SetPushedTexture("Interface\\Buttons\\Arrow-" .. direction .. "-Down")
	button:SetDisabledTexture("Interface\\Buttons\\Arrow-" .. direction .. "-Disabled")
	button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	button:SetScript("OnClick", onClick)
	return button
end

-- A list with the mouse wheel and a scroll bar. heightOf(item) is the height of its row,
-- makeRow(parent) creates a row, showRow(row, item) fills it.
function W.List(parent, width, height, heightOf, makeRow, showRow)
	local list = CreateFrame("Frame", nil, parent)
	list:SetSize(width, height)
	list:SetClipsChildren(true)
	list:EnableMouseWheel(true)
	list.items, list.offset, list.rows = {}, 0, {}

	local bar = CreateFrame("Slider", nil, list)
	bar:SetOrientation("VERTICAL")
	bar:SetPoint("TOPRIGHT", 0, 0)
	bar:SetPoint("BOTTOMRIGHT", 0, 0)
	bar:SetWidth(12)
	W.Fill(bar, "BACKGROUND", 1, 1, 1, 0.06):SetAllPoints()
	local thumb = bar:CreateTexture(nil, "ARTWORK")
	thumb:SetColorTexture(0.75, 0.62, 0.3, 0.8)
	thumb:SetSize(8, 40)
	bar:SetThumbTexture(thumb)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	bar:SetObeyStepOnDrag(true)
	bar:SetValue(0)
	list.bar = bar

	function list:Draw()
		local used, y = 0, 0
		for i = self.offset + 1, #self.items do
			if y >= height then break end
			used = used + 1
			local row, item = self.rows[used], self.items[i]
			if not row then
				row = makeRow(self)
				row:SetWidth(width - 18)
				self.rows[used] = row
			end
			row.item = item
			row:SetHeight(heightOf(item))
			row:SetPoint("TOPLEFT", 0, -y)
			row:Show()
			showRow(row, item)
			y = y + heightOf(item)
		end
		for i = used + 1, #self.rows do
			self.rows[i].item = nil
			self.rows[i]:Hide()
		end
		-- After scrolling the mouse points at another item, so its tooltip has to change too.
		for i = 1, GameTooltip:IsShown() and used or 0 do
			local row = self.rows[i]
			if GameTooltip:IsOwned(row) then row:GetScript("OnEnter")(row) end
		end
	end
	function list:SetItems(items, keepPosition)
		self.items = items
		-- How far it scrolls: until the last rows fill the list.
		local most, room = #items, height
		while most > 0 and heightOf(items[most]) <= room do
			room = room - heightOf(items[most])
			most = most - 1
		end
		bar:SetMinMaxValues(0, most)
		bar:SetShown(most > 0)
		self.offset = keepPosition and math.min(self.offset, most) or 0
		bar:SetValue(self.offset)
		self:Draw()
	end
	bar:SetScript("OnValueChanged", function(_, value)
		value = math.floor(value + 0.5)
		if value ~= list.offset then
			list.offset = value
			list:Draw()
		end
	end)
	list:SetScript("OnMouseWheel", function(_, delta)
		local _, most = bar:GetMinMaxValues()
		bar:SetValue(math.max(0, math.min(most, list.offset - delta * 3)))
	end)
	return list
end
