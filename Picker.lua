-- Statify - choosing an item for a slot.

local _, ns = ...
local D, Plan, Game, W = ns.Data, ns.Plan, ns.Game, ns.Widgets

local Picker = {}
ns.Picker = Picker

local VISIBLE_ROWS, ROW_HEIGHT = 20, 24
local COLUMN = { 532, 568, 604, 640 }
local EPIC = "ffa335ee"

local panel, list, search
local ui = {}
local slotKey, filter = nil, "all"
local chosen                    -- the marked list entry
local options = {}              -- crafting and level options for it

local function Filters()
	return {
		{ value = "all", text = "All sources" },
		{ value = "mplus", text = "Mythic+" },
		{ value = "raid", text = "Raid" },
		{ value = "crafted", text = "Crafted" },
		{ value = "other", text = D.fabled and "Fabled items, set tokens" or "World bosses, set tokens" },
	}
end

-- Item levels the marked drop can have.
local function Levels()
	local def = chosen and D.items[chosen.id or 0]
	if def and def.special == "fabled" then return { { value = "plan", text = ("Fabled (%d)"):format(D.fabled.ilvl) } } end
	local out = { { value = "plan", text = "Same as gear level" }, { divider = true } }
	local function Add(value, level) out[#out + 1] = { value = value, text = Plan.LevelName(level) } end
	if def and D.lateBoss and Plan.IsLate(def) then Add("Myth:late", { track = "Myth", special = "late" }) end
	for _, track in ipairs({ "Myth", "Hero" }) do
		if def and D.ascended[track] and Plan.TakesVenomstone(def) then Add(track .. ":ascended", { track = track, special = "ascended" }) end
		Add(track .. ":6", { track = track, rank = 6 })
	end
	return out
end

local function Crests()
	local function Name(track)
		local crest = D.craft.crests[track]
		local _, name = Game.Currency(crest.id)
		return name or crest.en
	end
	return {
		{ value = "plan", text = "Crest: as gear level" },
		{ divider = true },
		{ value = "Myth", text = Name("Myth") },
		{ value = "Hero", text = Name("Hero") },
		{ value = "Champion", text = "No crest" },
	}
end

local STATS = { { value = 0, text = "Best stat" } }
for s = 1, 4 do STATS[s + 1] = { value = s, text = ns.STAT_NAME[s] } end

-------------------------------------------------------------------------------
-- Options of the marked item
-------------------------------------------------------------------------------

local function LevelFromOption(value)
	local track, rest = value:match("^(%a+):(%w+)$")
	if not track then return nil end
	if tonumber(rest) then return { track = track, rank = tonumber(rest) } end
	return { track = track, special = rest }
end

local function OptionFromLevel(level)
	if not level then return "plan" end
	return level.track .. ":" .. (level.special or level.rank)
end

local function DefaultOptions()
	return { level = "plan", rank = 5, crest = "plan", stat1 = 0, stat2 = 0, venom = false }
end

-- The choice that would be saved for the marked item.
local function BuildLock()
	if not chosen then return nil end
	if chosen.kind == "empty" then return { type = "empty" } end
	if chosen.kind == "worn" then
		local item = chosen.item
		return { type = "worn", id = item.id, link = item.link, ilvl = item.ilvl, stats = ns.Copy(item.stats), slotKind = item.slotKind,
			sockets = item.sockets, shared = item.shared }
	end
	if chosen.kind == "crafted" then
		return { type = "crafted", id = chosen.id, rank = options.rank, venom = options.venom or nil,
			crest = options.crest ~= "plan" and options.crest or nil,
			stat1 = options.stat1 > 0 and options.stat1 or nil, stat2 = options.stat2 > 0 and options.stat2 or nil }
	end
	return { type = "loot", id = chosen.id, level = LevelFromOption(options.level) }
end

local function StatList(stats)
	local parts = {}
	for s = 1, 4 do
		if stats[s] > 0 then parts[#parts + 1] = W.Color(ns.STAT_COLOR[s], ("%d %s"):format(stats[s], ns.STAT_NAME[s])) end
	end
	return #parts > 0 and table.concat(parts, ", ") or "|cff999999none of the four stats|r"
end

local function PreviewText(lock)
	if chosen.kind == "empty" then return "This slot adds nothing to your stats." end
	if chosen.kind == "worn" and not chosen.item.stats then return "The game is still loading this item, try again in a moment." end
	local entries = Plan.LockEntries(lock, ns.settings, ns.spec)
	if not entries then return "" end
	local text = ("Item level |cffffd100%s|r: "):format(tostring(entries[1].ilvl or "?"))
	if #entries == 1 then
		local sockets = D.moreSockets[chosen.id]
		return text .. StatList(entries[1].stats) .. (sockets and (", %d sockets"):format(sockets) or "")
	end
	-- Free stats: the search tries every combination.
	local def = D.crafted[chosen.id]
	local own = Plan.CalcStats(def, entries[1].ilvl)
	local high = 0
	for s = 1, 4 do high = math.max(high, entries[1].stats[s] - own[s]) end
	local fixed = lock.stat1 or lock.stat2
	if def.free > 1 and fixed then
		return text .. W.Color(ns.STAT_COLOR[fixed], ("%d %s"):format(high, ns.STAT_NAME[fixed])) .. (" and %d of the best second stat"):format(high)
	end
	return text .. (def.free > 1 and ("%d each of the two best stats"):format(high) or ("%d of the best stat"):format(high))
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------

local function ItemRows()
	local out = {}
	local settings, spec = ns.settings, ns.spec
	local kinds = Plan.KindsForSlot(slotKey, settings, spec)
	local text = search:GetText()

	if filter == "all" then
		local worn, seen = Game.Worn(ns.char), {}
		for _, key in ipairs({ slotKey, ns.SLOT[slotKey].pair }) do
			local item = worn[key]
			if item and not seen[item.id] then
				seen[item.id] = true
				local name = Game.Name(item.id)
				local plain, fits = Plan.Simplify(name), true
				for word in Plan.Simplify(text):gmatch("%S+") do
					if not plain:find(word, 1, true) then fits = false end
				end
				if fits then
					out[#out + 1] = { kind = "worn", id = item.id, item = item, name = name, source = Plan.SourceShort({ kind = "worn" }),
						stats = item.stats, ilvl = item.ilvl }
				end
			end
		end
	end

	local found = {}
	for _, hit in ipairs(Plan.FindItems(text, kinds, filter, spec)) do
		local row = { id = hit.id, name = Game.Name(hit.id), usable = hit.usable }
		if hit.def.crafted then
			row.kind = "crafted"
			row.ilvl = Plan.CraftLevel(settings, {})
			row.stats = Plan.CalcStats(hit.def, row.ilvl)
			row.source = hit.def.free and (hit.def.free > 1 and "Crafted, 2 stats to choose" or "Crafted, 1 stat to choose") or "Crafted"
		else
			local entry = Plan.LootEntry(hit.id, settings, spec)
			row.kind, row.stats, row.ilvl = "loot", entry.stats, entry.ilvl
			row.source, row.short = Plan.SourceText(hit.id), Plan.SourceShort(entry)
		end
		local mark = hit.usable and "" or "|cffff7766Not for this spec|r - "
		if settings.excluded[hit.id] then mark = "|cffff7766Refused|r - " .. mark end
		row.source, row.short = mark .. row.source, row.short and mark .. row.short
		row.sort = Plan.Simplify(row.name)
		found[#found + 1] = row
	end
	table.sort(found, function(a, b)
		if a.sort ~= b.sort then return a.sort < b.sort end
		return a.id < b.id
	end)
	for _, row in ipairs(found) do out[#out + 1] = row end
	if text == "" and filter == "all" then
		out[#out + 1] = { kind = "empty", name = "Nothing", source = "Do not count this slot" }
	end
	return out
end

local function IsMarked(item)
	return chosen ~= nil and item.kind == chosen.kind and item.id == chosen.id
end

local function MakeRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row.mark = W.Fill(row, "BACKGROUND", 1, 0.78, 0.2, 0.22)
	row.mark:SetAllPoints()
	W.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.08):SetAllPoints()
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(20, 20)
	row.icon:SetPoint("LEFT", 2, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.name = W.Text(row, "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", 27, 0)
	row.name:SetWidth(246)
	row.source = W.Text(row, "GameFontDisableSmall")
	row.source:SetPoint("LEFT", 280, 0)
	row.source:SetWidth(224)
	ns.Window.MakeStatColumns(row, COLUMN)
	row:SetScript("OnClick", function(self) Picker.Mark(self.item) end)
	row:SetScript("OnDoubleClick", function(self)
		Picker.Mark(self.item)
		Picker.Use()
	end)
	row:SetScript("OnEnter", function(self)
		local item = self.item
		if not item or not item.id then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local entry = item.item
		if item.kind == "loot" then
			entry = Plan.LootEntry(item.id, ns.settings, ns.spec)
		elseif item.kind == "crafted" then
			entry = Plan.CraftedEntries({ id = item.id }, ns.settings)[1]
		end
		Game.ShowItem(GameTooltip, entry, ns.spec)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(item.source, 0.6, 0.8, 1, true)
		if item.kind == "crafted" and D.crafted[item.id].free then
			GameTooltip:AddLine("The stats above are only an example, you choose them below the list.", 1, 0.6, 0.3, true)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return row
end

local function ShowRow(row, item)
	row.mark:SetShown(IsMarked(item))
	if item.id then
		row.icon:SetTexture(Game.Icon(item.id))
		row.name:SetText(("|cffffd100%s|r %s"):format(tostring(item.ilvl or "?"), W.Color(item.usable == false and "ff999999" or EPIC, item.name)))
	else
		row.icon:SetTexture(ns.SLOT[slotKey].empty)
		row.name:SetText(item.name)
	end
	row.source:SetText(item.source)
	-- Too long for the column: only the dungeon, or the boss of a raid. The tooltip has all of it.
	if item.short and row.source:IsTruncated() then row.source:SetText(item.short) end
	ns.Window.ShowStats(row, item.stats)
end

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------

local function ShowDetails()
	local kind = chosen and chosen.kind
	local def = kind == "crafted" and D.crafted[chosen.id]
	ui.level:SetShown(kind == "loot")
	ui.rank:SetShown(kind == "crafted")
	ui.crest:SetShown(kind == "crafted")
	local crest = options.crest ~= "plan" and options.crest or ns.settings.level.track
	local stone = D.craft.venomstone
	ui.venom:SetShown(def and stone and Plan.TakesVenomstone(def) and D.craft.crestBonus[crest] ~= nil or false)
	if stone then ui.venom:SetLabel(("%s (+%d item levels)"):format(Game.Name(D.drops.stone.id, D.drops.stone), stone.add)) end
	ui.stat1:SetShown(def and def.free ~= nil or false)
	ui.stat2:SetShown(def and def.free ~= nil and def.free > 1 or false)
	ui.venom:SetChecked(options.venom)
	for _, choice in ipairs({ ui.level, ui.rank, ui.crest, ui.stat1, ui.stat2, ui.filter }) do choice:ShowValue() end
	if chosen then
		ui.name:SetText(chosen.id and W.Color(EPIC, chosen.name) or chosen.name)
		ui.preview:SetText(PreviewText(BuildLock()))
	else
		ui.name:SetText("|cff999999Click an item in the list. Double-click takes it right away.|r")
		ui.preview:SetText("")
	end
	ui.use:SetEnabled(chosen ~= nil and not (kind == "worn" and not chosen.item.stats))
	ui.clear:SetShown(ns.settings.locks[slotKey] ~= nil)
end

function Picker.Refresh(keepPosition)
	list:SetItems(ItemRows(), keepPosition ~= false)
	ui.none:SetShown(#list.items == 0)
	ShowDetails()
end

function Picker.Mark(item)
	if not IsMarked(item) then
		chosen, options = item, DefaultOptions()
	end
	list:Draw()
	ShowDetails()
end

function Picker.Use()
	local lock = BuildLock()
	if not lock or (lock.type == "worn" and not lock.stats) then return end
	local key = slotKey
	Picker.Close()
	ns.SetLock(key, lock)
end

-- Shows what is already chosen for the slot.
local function LoadLock()
	chosen, options = nil, DefaultOptions()
	local lock = ns.settings.locks[slotKey]
	if not lock then return end
	chosen = { kind = lock.type, id = lock.id, name = lock.id and Game.Name(lock.id) or "Nothing" }
	if lock.type == "worn" then
		chosen.item = { id = lock.id, link = lock.link, ilvl = lock.ilvl, stats = lock.stats, slotKind = lock.slotKind,
			sockets = lock.sockets, shared = lock.shared }
	end
	options.level = OptionFromLevel(lock.level)
	options.rank = lock.rank or 5
	options.crest = lock.crest or "plan"
	options.stat1, options.stat2 = lock.stat1 or 0, lock.stat2 or 0
	options.venom = lock.venom or false
end

function Picker.Open(key)
	slotKey, filter = key, "all"
	LoadLock()
	ui.title:SetText("Choose an item: |cffffffff" .. ns.SLOT[key].name .. "|r")
	search:SetText("")
	panel:Show()
	Picker.Refresh(false)
end

function Picker.Close()
	if panel then panel:Hide() end
end

function Picker.IsOpen()
	return panel ~= nil and panel:IsShown()
end

-------------------------------------------------------------------------------
-- Building
-------------------------------------------------------------------------------

local function OptionChoice(field, width, entries)
	return W.Choice(panel, width, function()
		return type(entries) == "function" and entries() or entries
	end, function() return options[field] end, function(value)
		options[field] = value
		-- The same stat twice is not possible.
		if value ~= 0 and field == "stat1" and options.stat2 == value then options.stat2 = 0 end
		if value ~= 0 and field == "stat2" and options.stat1 == value then options.stat1 = 0 end
		ShowDetails()
	end)
end

function Picker.Create(parent, x, width)
	panel = CreateFrame("Frame", nil, parent)
	panel:SetPoint("TOPLEFT", x, -31)
	panel:SetPoint("BOTTOM", 0, 6)
	panel:SetWidth(width)
	panel:SetFrameLevel(parent:GetFrameLevel() + 40)
	panel:EnableMouse(true)
	panel:Hide()
	W.Fill(panel, "BACKGROUND", 0.07, 0.07, 0.08, 1):SetAllPoints()
	local edge = W.Fill(panel, "BORDER", 1, 0.82, 0, 0.35)
	edge:SetPoint("TOPLEFT")
	edge:SetPoint("BOTTOMLEFT")
	edge:SetWidth(1)

	ui.title = W.Text(panel, "GameFontNormal")
	ui.title:SetPoint("TOPLEFT", 14, -14)
	ui.back = W.Button(panel, "Back", 80, Picker.Close)
	ui.back:SetPoint("TOPRIGHT", -12, -9)

	search = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
	search:SetSize(330, 20)
	search:SetPoint("TOPLEFT", 20, -42)
	search:SetAutoFocus(false)
	search.Instructions:SetText("Item, boss or dungeon")
	search:HookScript("OnTextChanged", function(_, typed)
		if typed and Picker.IsOpen() then Picker.Refresh(false) end
	end)
	search:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		if list.items[1] then Picker.Mark(list.items[1]) end
	end)
	search.clearButton:HookScript("OnClick", function() Picker.Refresh(false) end)
	ui.filter = W.Choice(panel, 200, Filters, function() return filter end, function(value)
		filter = value
		Picker.Refresh(false)
	end)
	ui.filter:SetPoint("TOPLEFT", 366, -39)

	local names = { "Haste", "Crit", "Vers", "Mast" }
	for s = 1, 4 do
		local text = W.Text(panel, "GameFontHighlightSmall", "RIGHT")
		text:SetPoint("TOPRIGHT", panel, "TOPLEFT", 12 + COLUMN[s], -72)
		text:SetText(W.Color(ns.STAT_COLOR[s], names[s]))
	end
	list = W.List(panel, width - 24, VISIBLE_ROWS * ROW_HEIGHT, function() return ROW_HEIGHT end, MakeRow, ShowRow)
	list:SetPoint("TOPLEFT", 12, -87)
	ui.none = W.Text(panel, "GameFontDisable", "CENTER")
	ui.none:SetPoint("TOP", list, "TOP", 0, -40)
	ui.none:SetText("No item found. Try fewer letters or another source.")

	local top = -87 - VISIBLE_ROWS * ROW_HEIGHT - 12
	local line = W.Fill(panel, "ARTWORK", 1, 1, 1, 0.12)
	line:SetPoint("TOPLEFT", 12, top + 5)
	line:SetSize(width - 24, 1)
	ui.name = W.Text(panel, "GameFontHighlight")
	ui.name:SetPoint("TOPLEFT", 14, top - 4)
	ui.name:SetWidth(width - 28)
	ui.preview = W.Text(panel, "GameFontHighlightSmall")
	ui.preview:SetPoint("TOPLEFT", 14, top - 22)
	ui.preview:SetWidth(width - 28)

	ui.level = OptionChoice("level", 270, Levels)
	ui.level:SetPoint("TOPLEFT", 12, top - 42)
	ui.rank = OptionChoice("rank", 96, function()
		local out = {}
		for rank = 5, 1, -1 do
			local ilvl = Plan.CraftLevel(ns.settings, { rank = rank, crest = options.crest ~= "plan" and options.crest or nil, venom = options.venom })
			out[#out + 1] = { value = rank, text = ("R%d (%d)"):format(rank, ilvl) }
		end
		return out
	end)
	ui.rank:SetPoint("TOPLEFT", 12, top - 42)
	ui.stat1 = OptionChoice("stat1", 118, STATS)
	ui.stat1:SetPoint("LEFT", ui.rank, "RIGHT", 8, 0)
	ui.stat2 = OptionChoice("stat2", 118, STATS)
	ui.stat2:SetPoint("LEFT", ui.stat1, "RIGHT", 8, 0)
	ui.crest = OptionChoice("crest", 180, Crests)
	ui.crest:SetPoint("LEFT", ui.stat2, "RIGHT", 8, 0)
	ui.venom = W.Check(panel, "", function(on)
		options.venom = on
		ShowDetails()
	end)
	ui.venom:SetPoint("TOPLEFT", 10, top - 70)

	ui.use = W.Button(panel, "Use this item", 150, Picker.Use)
	ui.use:SetPoint("BOTTOMRIGHT", -14, 14)
	ui.use:SetHeight(28)
	ui.clear = W.Button(panel, "Let the search choose", 170, function()
		local key = slotKey
		Picker.Close()
		ns.SetLock(key, nil)
	end)
	ui.clear:SetPoint("RIGHT", ui.use, "LEFT", -8, 0)
	ui.clear:SetHeight(28)
end
