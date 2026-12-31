-- Statify - the window about loot and bonus rolls. It shows all dungeons, a single one or a raid boss,
-- and opens by itself after a run or a killed boss.

local _, ns = ...
local Plan, Game, Characters, Loot, W = ns.Plan, ns.Game, ns.Characters, ns.Loot, ns.Widgets

local LootWindow = {}
ns.LootWindow = LootWindow

local LIST_HEIGHT = 400
local WIDTH, HEIGHT = 560, LIST_HEIGHT + 200
local EDGE = 16
local INNER = WIDTH - 2 * EDGE
local HEADING_HEIGHT, ROW_HEIGHT, LINE_HEIGHT = 28, 47, 13      -- a place, an item, and one more line of an item
local EPIC, GOOD, BAD, WARN, DIM, LIGHT = "ffa335ee", "ff66dd66", "ffff7766", "ffffb340", "ff999999", "ffd0d0d0"
local WARNING_ICON = "|A:services-icon-warning:14:14|a "

local window, list
local ui = {}
local place, spec, level             -- what the window shows, place can be all dungeons together
local view, price                    -- the answers of Loot.View and Loot.Price for it
local drawn                          -- the place the list was filled for

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------

local function ItemName(id)
	return Game.Name(id, Plan.Season(place.season).items[id])
end

local function CurrencyIcon(icon)
	return icon and ("|T%s:14:14:0:0:64:64:5:59:5:59|t "):format(icon) or ""
end

local WHERE = { worn = "worn", bags = "in your bags" }

local function OwnedText(row)
	local owned = row.owned
	if not owned then return W.Color(BAD, "You do not have it yet") end
	if not owned.version then return W.Color(GOOD, "In your bank.") .. W.Color(DIM, " Its level can only be read from your bags.") end
	local start = owned.twin and ("You have %s with the same stats: "):format(ItemName(owned.twin)) or "You have it: "
	return W.Color(GOOD, start .. Loot.VersionName(owned.version)) .. W.Color(LIGHT, ", " .. WHERE[owned.where] .. (owned.set and ", as a set piece" or ""))
end

local function RollText(row)
	local roll = row.roll
	local gives = Loot.VersionName(roll)
	if roll.rank and roll.best > roll.ilvl then gives = gives .. (", up to %d with upgrades"):format(roll.best) end
	if not row.better then return W.Color(DIM, "Bonus roll: nothing better, it gives " .. gives) end
	if row.offer == "got" then return W.Color(DIM, "Bonus roll: already received at this level, not possible again") end
	if row.offer == "none" then return W.Color(DIM, "Bonus roll: the game does not offer this item for your loot specialization") end
	local text = (row.owned and "Bonus roll can give a better version: " or "Bonus roll can give it: ") .. gives
	if price.have < price.cost then return W.Color(DIM, text .. (" (no %s left)"):format(price.name)) end
	return WARNING_ICON .. W.Color(WARN, text)
end

local function StoneText(row)
	local stone = row.stone
	if not stone then return "" end
	local text = ("%s: %d raise it to %d, you have %d"):format(stone.name, stone.need, stone.ilvl, stone.have)
	return stone.have >= stone.need and WARNING_ICON .. W.Color(WARN, text) or W.Color(DIM, text)
end

-------------------------------------------------------------------------------
-- The menus at the top
-------------------------------------------------------------------------------

-- A place in the menu, with what is still to get there.
local function PlaceLine(there)
	local name, note = Loot.PlaceName(there.place), ""
	if there.count == 0 then
		name = W.Color(DIM, name)
	elseif there.missing > 0 then
		note = W.Color(BAD, (" - %d of %d missing"):format(there.missing, there.count))
	elseif there.useful > 0 then
		note = W.Color(WARN, " - better version possible")
	else
		note = W.Color(GOOD, " - done")
	end
	return { value = there.place, text = name .. note }
end

local function PlaceList()
	local out, carried, raid = {}, Game.Carried(), nil
	for _, kind in ipairs({ "mplus", "raid" }) do
		local all = Loot.ViewAll(Loot.Everywhere(place.season, kind), spec, kind == place.kind and level or Loot.UsualLevel(kind), carried)
		if #out > 0 then out[#out + 1] = { divider = true } end
		out[#out + 1] = PlaceLine(all)
		for _, row in ipairs(all.rows) do
			if row.heading then
				local name = Loot.InstanceName(row.heading.place)
				if kind == "raid" and name ~= raid then
					raid = name
					out[#out + 1] = { title = name }
				end
				out[#out + 1] = PlaceLine(row.heading)
			end
		end
	end
	return out
end

local function LevelList()
	local out = {}
	for i, other in ipairs(Loot.LEVELS[place.kind]) do
		out[i] = { value = other, text = ("%s: %s"):format(other.name, other.rank and ("%s %d/6"):format(other.track, other.rank) or other.track) }
	end
	return out
end

local function ShowPlace(value)
	if value.kind ~= place.kind then level = Loot.UsualLevel(value.kind) end
	place = value
	LootWindow.ReadAgain()
end

-------------------------------------------------------------------------------
-- What a bonus roll can still give at a place
-------------------------------------------------------------------------------

local WHY = {
	spec = "The game shows this only for your loot specialization.",
	season = "The game shows this once the season has started.",
	chest = "The game shows this after the first bonus roll here.",
	reading = "Asking the game...",
	fight = "The game is asked after the fight.",
	inside = "The game does not show the list in here. It is asked again outside.",
	failed = "The game does not show the list right now.",
}

local function WhyUnknown(there)
	return WHY[Loot.ReadState(there.place, spec, level) or "reading"]
end

local function RollsTooltip(owner, there)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText("Bonus rolls: " .. Loot.PlaceName(there.place), 1, 1, 1)
	local rolls = there.rolls
	if rolls then
		local mine = {}
		for _, row in ipairs(there.rows) do mine[row.token or row.id] = true end
		local function Block(title, ids, names, color)
			if #ids + #names == 0 then return end
			GameTooltip:AddLine(("%s (%d)"):format(title, #ids + #names), 1, 0.82, 0)
			for _, id in ipairs(ids) do
				GameTooltip:AddLine(W.Color(mine[id] and GOOD or color, ItemName(id)) .. (mine[id] and W.Color(GOOD, "  (on your list)") or ""))
			end
			for _, name in ipairs(names) do GameTooltip:AddLine(W.Color(color, name)) end
		end
		Block("Still possible", rolls.left, rolls.other, LIGHT)
		Block("Already received", rolls.got, {}, DIM)
		GameTooltip:AddLine("Every item comes only once per difficulty. When you have received all of them, the list starts over.", 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine("Read from the game: " .. date("%d.%m. %H:%M", rolls.time), 0.5, 0.5, 0.5)
	elseif there.count > 0 or not place.all then
		GameTooltip:AddLine(WhyUnknown(there), nil, nil, nil, true)
	end
	if place.all then GameTooltip:AddLine("Click: show only this one", 0.5, 1, 0.5) end
	GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Rows: an item, or the name of a place above its items
-------------------------------------------------------------------------------

local function HeightOf(item)
	return item.heading and HEADING_HEIGHT or ROW_HEIGHT + (item.stone and LINE_HEIGHT or 0)
end

local function PieceTooltip(row, item)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local owned = item.owned
	if owned and owned.link then
		GameTooltip:SetHyperlink(owned.link)
	elseif place.season == ns.season then
		Game.ShowItem(GameTooltip, Plan.LootEntry(item.id, ns.char == ns.me and ns.settings or Plan.Defaults(spec), spec), spec)
	else
		GameTooltip:SetText(ItemName(item.id), 0.64, 0.21, 0.93)
	end
	GameTooltip:AddLine(" ")
	for _, text in ipairs({ OwnedText(item), RollText(item), StoneText(item) }) do
		if text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
	end
	GameTooltip:Show()
end

local function MakeRow(parent)
	local row = CreateFrame("Button", nil, parent)
	local glow = W.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.05)
	glow:SetPoint("TOPLEFT")
	glow:SetPoint("BOTTOMRIGHT", 0, 3)

	local heading = CreateFrame("Frame", nil, row)
	heading:SetAllPoints()
	heading.rolls = W.Text(heading, "GameFontHighlightSmall", "RIGHT")
	heading.rolls:SetPoint("BOTTOMRIGHT", -8, 7)
	heading.name = W.Text(heading, "GameFontNormal")
	heading.name:SetPoint("BOTTOMLEFT", 6, 6)
	heading.name:SetPoint("RIGHT", heading.rolls, "LEFT", -10, 0)
	row.heading = heading

	local piece = CreateFrame("Frame", nil, row)
	piece:SetPoint("TOPLEFT")
	piece:SetPoint("BOTTOMRIGHT", 0, 3)
	W.Fill(piece, "BACKGROUND", 1, 1, 1, 0.05):SetAllPoints()
	piece.mark = piece:CreateTexture(nil, "ARTWORK")
	piece.mark:SetSize(24, 24)
	piece.mark:SetPoint("LEFT", 6, 0)
	piece.icon = piece:CreateTexture(nil, "ARTWORK")
	piece.icon:SetSize(36, 36)
	piece.icon:SetPoint("LEFT", 37, 0)
	piece.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	piece.slot = W.Text(piece, "GameFontDisableSmall", "RIGHT")
	piece.slot:SetPoint("TOPRIGHT", -8, -5)
	piece.name = W.Text(piece, "GameFontHighlight")
	piece.name:SetPoint("TOPLEFT", 82, -4)
	piece.name:SetPoint("RIGHT", piece.slot, "LEFT", -8, 0)
	piece.lines = {}
	for i = 1, 3 do
		local text = W.Text(piece, "GameFontHighlightSmall")
		text:SetPoint("TOPLEFT", 82, -6 - i * LINE_HEIGHT)
		text:SetPoint("RIGHT", -6, 0)
		piece.lines[i] = text
	end
	row.piece = piece

	row:SetScript("OnEnter", function(self)
		local item = self.item
		if item and item.heading then
			RollsTooltip(self, item.heading)
		elseif item then
			PieceTooltip(self, item)
		end
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnClick", function(self)
		local there = self.item and self.item.heading
		if not there then return end
		GameTooltip:Hide()
		ShowPlace(there.place)
	end)
	return row
end

local function ShowRow(row, item)
	local there, heading, piece = item.heading, row.heading, row.piece
	heading:SetShown(there ~= nil)
	piece:SetShown(there == nil)
	if there then
		local name = Loot.PlaceName(there.place)
		heading.name:SetText(there.count > 0 and name or W.Color(DIM, name))
		if there.count == 0 then
			heading.rolls:SetText(W.Color(DIM, "Nothing on your list"))
		elseif there.rolls then
			heading.rolls:SetText(("Bonus rolls: %d of %d"):format(there.rolls.done, there.rolls.total))
		else
			heading.rolls:SetText(W.Color(DIM, "Bonus rolls: not known yet"))
		end
		return
	end
	piece.mark:SetAtlas(item.owned and "common-icon-checkmark" or "common-icon-redx")
	piece.icon:SetTexture(Game.Icon(item.id, item.def))
	piece.icon:SetDesaturated(not item.owned)
	piece.name:SetText(W.Color(EPIC, ItemName(item.id)))
	piece.slot:SetText(item.slot.name)
	piece.lines[1]:SetText(OwnedText(item))
	piece.lines[2]:SetText(RollText(item))
	piece.lines[3]:SetText(StoneText(item))
end

-------------------------------------------------------------------------------
-- Below the list
-------------------------------------------------------------------------------

local function ShowBelow()
	local rolls, done, total = view.rolls, 0, 0
	if place.all then
		done, total = view.count - view.missing, view.count
		ui.rolls:SetText(("Items you have: |cffffffff%d of %d|r"):format(done, total))
		ui.why:SetText(place.kind == "raid" and "Point at a boss to see its bonus rolls" or "Point at a dungeon to see its bonus rolls")
	elseif rolls then
		done, total = rolls.done, rolls.total
		ui.rolls:SetText(("Bonus rolls done here: |cffffffff%d of %d|r items"):format(done, total))
		ui.why:SetText(Loot.ReadState(place, spec, level) == "reading" and WHY.reading or "Point here to see the items")
	else
		ui.rolls:SetText("Bonus rolls done here: |cffffffffnot known yet|r")
		ui.why:SetText(WhyUnknown(view))
	end
	ui.bar:SetMinMaxValues(0, math.max(1, total))
	ui.bar:SetValue(done)

	local text = CurrencyIcon(price.icon) .. ("%d %s"):format(price.have, price.name)
	local stone = Plan.Season(place.season).drops.stone
	if stone then
		text = text .. "      " .. CurrencyIcon(C_Item.GetItemIconByID(stone.id)) .. ("%d %s"):format(Game.Count(stone.id), Game.Name(stone.id, stone))
	end
	ui.purse:SetText(text)
end

-------------------------------------------------------------------------------
-- Showing
-------------------------------------------------------------------------------

function LootWindow.IsShown()
	return window ~= nil and window:IsShown()
end

function LootWindow.Refresh()
	if not LootWindow.IsShown() then return end
	price = Loot.Price(place.season)
	view = (place.all and Loot.ViewAll or Loot.View)(place, spec, level, Game.Carried())
	ui.place:ShowValue()
	ui.level:ShowValue()

	local mine = Loot.List(place.season, spec)
	local about = ("%s, %s"):format(Characters.SpecName(spec), ns.Seasons[place.season].season)
	local loot = Game.LootSpec()
	local other = mine ~= nil and loot ~= nil and loot ~= spec
	ui.other:SetShown(other)
	if other then
		ui.other:SetText("Get loot as " .. Characters.SpecName(spec))
		ui.about:SetText(WARNING_ICON .. W.Color(WARN, ("You get loot for %s, this list is for %s."):format(Characters.SpecName(loot), about)))
	elseif mine then
		ui.about:SetText(("Your list: |cffffffff%s|r (%s)"):format(mine.name or "last combination shown in Statify", about))
	else
		ui.about:SetText("No list yet for " .. about)
	end

	list:SetItems(mine and view.rows or {}, place == drawn)
	drawn = place
	ui.none:SetShown(#list.items == 0)
	ui.none:SetText(mine and "Nothing on your list drops here." or "Open Statify and press Find the best gear.\nThe items it finds become your list.")
	ui.find:SetShown(not mine)
	ShowBelow()
	ui.mplus:SetChecked(ns.db.alerts.mplus)
	ui.raid:SetChecked(ns.db.alerts.raid)
end

-- Asks the game what can still come out of the chests. With all places at once only what is not known yet.
function LootWindow.ReadAgain()
	if not LootWindow.IsShown() then return end
	if not place.all then
		Loot.Read(place, level, true)
	elseif place.season == Loot.LiveSeason() and spec == Game.LootSpec() then
		Loot.ReadMissing(place.kind, level)
	end
	LootWindow.Refresh()
end

local function Create()
	window = W.Window("StatifyLootFrame", WIDTH, HEIGHT, "Statify: loot and bonus rolls", "HIGH", function(position) ns.db.lootPosition = position end)
	local position = ns.db.lootPosition
	if position then
		window:SetPoint(position[1], UIParent, position[2], position[3], position[4])
	else
		window:SetPoint("RIGHT", -60, 40)
	end
	local space = (UIParent:GetHeight() - 20) / HEIGHT
	if space < 1 then window:SetScale(space) end

	ui.place = W.Choice(window, 316, PlaceList, function() return place end, ShowPlace)
	ui.place:SetPoint("TOPLEFT", EDGE, -30)
	ui.level = W.Choice(window, INNER - 324, LevelList, function() return level end, function(value)
		level = value
		ns.db.lootLevel[place.kind] = value.key
		LootWindow.ReadAgain()
	end)
	ui.level:SetPoint("LEFT", ui.place, "RIGHT", 8, 0)

	ui.about = W.Text(window, "GameFontDisableSmall")
	ui.about:SetPoint("TOPLEFT", EDGE + 2, -65)
	ui.about:SetWidth(INNER - 4)
	ui.other = W.Button(window, "", 170, function() Game.SetLootSpec(spec) end)
	ui.other:SetPoint("TOPRIGHT", -EDGE, -60)

	list = W.List(window, INNER, LIST_HEIGHT, HeightOf, MakeRow, ShowRow)
	list:SetPoint("TOPLEFT", EDGE, -88)
	ui.none = W.Text(window, "GameFontDisable", "CENTER")
	ui.none:SetPoint("TOP", list, "TOP", 0, -80)
	ui.none:SetWordWrap(true)
	ui.none:SetSpacing(4)
	ui.find = W.Button(window, "Open Statify", 150, function() ns.Open() end)
	ui.find:SetPoint("TOP", ui.none, "BOTTOM", 0, -14)

	local y = -88 - LIST_HEIGHT - 4
	local line = W.Fill(window, "ARTWORK", 1, 0.82, 0, 0.25)
	line:SetPoint("TOPLEFT", EDGE, y)
	line:SetSize(INNER, 1)
	ui.rolls = W.Text(window, "GameFontNormal")
	ui.rolls:SetPoint("TOPLEFT", EDGE + 2, y - 9)
	ui.why = W.Text(window, "GameFontDisableSmall", "RIGHT")
	ui.why:SetPoint("TOPRIGHT", -EDGE - 2, y - 11)
	ui.why:SetPoint("LEFT", ui.rolls, "RIGHT", 10, 0)
	ui.bar = CreateFrame("StatusBar", nil, window)
	ui.bar:SetPoint("TOPLEFT", EDGE, y - 28)
	ui.bar:SetSize(INNER, 8)
	ui.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	ui.bar:SetStatusBarColor(0.62, 0.36, 0.86)
	W.Fill(ui.bar, "BACKGROUND", 1, 1, 1, 0.1):SetAllPoints()
	local area = CreateFrame("Frame", nil, window)
	area:SetPoint("TOPLEFT", EDGE, y - 2)
	area:SetSize(INNER, 38)
	area:EnableMouse(true)
	area:SetScript("OnEnter", function(self)
		if view and not place.all then RollsTooltip(self, view) end
	end)
	area:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ui.purse = W.Text(window, "GameFontHighlightSmall")
	ui.purse:SetPoint("TOPLEFT", EDGE + 2, y - 45)

	local label = W.Text(window, "GameFontDisableSmall")
	label:SetPoint("BOTTOMLEFT", EDGE + 2, 17)
	label:SetText("Open this window by itself after")
	ui.mplus = W.Check(window, "Mythic+ runs", function(on) ns.db.alerts.mplus = on end)
	ui.mplus:SetPoint("LEFT", label, "RIGHT", 8, 0)
	ui.raid = W.Check(window, "raid bosses", function(on) ns.db.alerts.raid = on end)
	ui.raid:SetPoint("LEFT", ui.mplus, "RIGHT", 84, 0)

	W.Watch(window, 0.3, { "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "CURRENCY_DISPLAY_UPDATE", "ITEM_DATA_LOAD_RESULT" }, LootWindow.Refresh)
	window:HookScript("OnShow", LootWindow.Refresh)
	-- Still shown means that only the whole interface was hidden, for example for a cinematic.
	window:HookScript("OnHide", function(self)
		if not self:IsShown() then Loot.Closed() end
	end)
end

-- Without a place it starts with all dungeons. Inside a raid, or when the list only needs the raid, with all bosses.
function LootWindow.Open(newPlace, newSpec, newLevel)
	spec = newSpec
	if newPlace then
		place = newPlace
	else
		local here = Plan.Season(ns.season).instances[Loot.InstanceHere() or 0]
		local raid = here and here.kind == "raid" or Loot.HasKind(ns.season, spec, "raid") and not Loot.HasKind(ns.season, spec, "mplus")
		place = Loot.Everywhere(ns.season, raid and "raid" or "mplus")
	end
	level = newLevel or Loot.UsualLevel(place.kind)
	if not window then Create() end
	drawn = nil
	window:Show()
	window:Raise()
	LootWindow.ReadAgain()
end

function LootWindow.Close()
	if window then window:Hide() end
end
