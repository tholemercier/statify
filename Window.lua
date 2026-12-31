-- Statify - the main window.

local _, ns = ...
local D, Plan, Solver, Game, Characters, W = ns.Data, ns.Plan, ns.Solver, ns.Game, ns.Characters, ns.Widgets

local Window = {}
ns.Window = Window

local WIDTH, HEIGHT = 1140, 800
local TOOLBAR = 28                   -- height of the profile line
local LEFT, FIELD = 20, 116          -- left column: labels and fields
local RIGHT, RIGHT_WIDTH = 452, 672  -- right column: result
local FIRST_ROW, ROWS_HEIGHT = -190, 534   -- where the item rows start, and the room for all of them
local ROW_HEIGHT, LINE_HEIGHT = 24, 16     -- an item, and a gem or enchant below it
local EPIC = "ffa335ee"

local frame                         -- the window
local body                          -- everything below the toolbar
local controls = {}                  -- everything that shows a setting
local statRows, tiles, slotRows = {}, {}, {}

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------

local function StatText(stat, text)
	return W.Color(ns.STAT_COLOR[stat], text or ns.STAT_NAME[stat])
end

local function Number(value)
	return (("%.1f"):format(value):gsub("%.0$", ""))
end

local function Amount(value, unit)
	if not value then return "?" end
	return unit == "pct" and Number(value) .. "%" or ("%d"):format(value)
end

local function RuleText(rule)
	local kind, a, b = rule.kind, Amount(rule.min, rule.unit), Amount(rule.max, rule.unit)
	if kind == "atleast" then return "at least " .. a end
	if kind == "hold" then return "at least " .. a .. ", then stop" end
	if kind == "between" then return a .. " to " .. b end
	if kind == "around" then return "around " .. a end
	if kind == "atmost" then return "no more than " .. a end
	if kind == "avoid" then return "as little as possible" end
	return "as much as possible"
end
Window.RuleText = RuleText

local function PercentText(stat, rating)
	-- Mastery means nothing without the factor of the specialization.
	if stat == 4 and not ns.sheet.live then return "" end
	return Number(Plan.ToPercent(stat, rating)) .. "%"
end

local function Icon(name)
	return ("|A:%s:14:14|a"):format(name)
end

-------------------------------------------------------------------------------
-- Left column
-------------------------------------------------------------------------------

local function Heading(text, y)
	local heading = W.Text(body, "GameFontNormal")
	heading:SetPoint("TOPLEFT", LEFT, y)
	heading:SetText(text)
	local line = W.Fill(body, "ARTWORK", 1, 0.82, 0, 0.25)
	line:SetPoint("TOPLEFT", LEFT, y - 16)
	line:SetSize(RIGHT - LEFT - 24, 1)
	return heading
end

local function FieldLabel(text, y)
	local label = W.Text(body, "GameFontHighlightSmall")
	label:SetPoint("TOPLEFT", LEFT, y - 7)
	label:SetText(text)
	return label
end

-- A menu in the left column that reads and writes one setting.
local function Field(x, y, width, list, get, set, shown)
	local choice = W.Choice(body, width, list, get, function(value)
		set(value)
		ns.Changed()
	end, shown)
	choice:SetPoint("TOPLEFT", x, y)
	controls[#controls + 1] = choice
	return choice
end

local RANKS = { { value = 1, text = "R1" }, { value = 2, text = "R2" } }
local function Ranks() return RANKS end

local function MakeStatRow(rank)
	local row = CreateFrame("Frame", nil, body)
	row:SetPoint("TOPLEFT", LEFT, -64 - (rank - 1) * 44)
	row:SetSize(RIGHT - LEFT - 20, 40)

	local function Stat() return ns.settings.order[rank] end
	local function Rule() return ns.settings.rules[Stat()] end
	local function Move(step)
		local order = ns.settings.order
		order[rank], order[rank + step] = order[rank + step], order[rank]
		ns.Changed()
	end

	row.up = W.ArrowButton(row, "Up", function() Move(-1) end)
	row.up:SetPoint("TOPLEFT", 0, 3)
	row.up:SetEnabled(rank > 1)
	row.down = W.ArrowButton(row, "Down", function() Move(1) end)
	row.down:SetPoint("TOPLEFT", 0, -13)
	row.down:SetEnabled(rank < 4)
	W.Tooltip(row.up, "Move up", "The stat at the top is the most important one.")
	W.Tooltip(row.down, "Move down", "The stat at the top is the most important one.")

	row.name = W.Text(row, "GameFontNormal")
	row.name:SetPoint("TOPLEFT", 22, -6)

	local kinds = {}
	for i, rule in ipairs(ns.RULES) do kinds[i] = { value = rule.kind, text = rule.name } end
	row.rule = W.Choice(row, 178, function() return kinds end, function() return Rule().kind end, function(kind)
		Plan.SetRule(Rule(), kind)
		ns.Changed()
	end)
	row.rule:SetPoint("TOPLEFT", 112, 0)
	controls[#controls + 1] = row.rule

	local function MakeBox(field, x)
		local box = W.NumberBox(row, 50, function(text)
			local rule = Rule()
			local value, unit = Plan.ParseValue(text, rule.unit)
			if value and (value ~= rule[field] or unit ~= rule.unit) then
				Plan.SetUnit(rule, Stat(), unit)
				rule[field] = value
				ns.Changed()
			else
				Window.Refresh()
			end
		end)
		box:SetPoint("TOPLEFT", x, -3)
		W.Tooltip(box, "Target", "Type a rating like 1200 or a percentage like 30%.")
		return box
	end
	row.min = MakeBox("min", 300)
	row.max = MakeBox("max", 358)
	row.hint = W.Text(row, "GameFontDisableSmall")
	row.hint:SetPoint("TOPLEFT", 296, -27)

	function row:Show_()
		local stat, rule = Stat(), Rule()
		local fields = ns.RULE[rule.kind].fields or 0
		self.name:SetText(StatText(stat))
		self.min:SetShown(fields >= 1)
		self.max:SetShown(fields >= 2)
		if not self.min:HasFocus() then self.min:SetText(fields >= 1 and Amount(rule.min, rule.unit) or "") end
		if not self.max:HasFocus() then self.max:SetText(fields >= 2 and Amount(rule.max, rule.unit) or "") end

		-- The same target in the other unit.
		local function Other(value)
			if not value then return "" end
			if rule.unit == "pct" then return ("%d"):format(math.ceil(Plan.ToRating(stat, value) - 0.001)) end
			return PercentText(stat, value)
		end
		local hint = ""
		if fields >= 1 then
			if stat == 4 and not ns.sheet.live then
				hint = rule.unit == "pct" and "needs this spec active once" or ""
			else
				hint = "= " .. Other(rule.min) .. (fields >= 2 and " to " .. Other(rule.max) or "")
			end
		end
		self.hint:SetText(hint)
	end
	statRows[rank] = row
end

local function LevelList()
	local out = {}
	local function Add(track, rank)
		local level = { track = track, rank = rank }
		out[#out + 1] = { value = track .. ":" .. rank, text = Plan.LevelName(level) }
	end
	Add("Myth", 6)
	Add("Hero", 6)
	out[#out + 1] = { divider = true }
	out[#out + 1] = { title = "Not fully upgraded" }
	for _, track in ipairs({ "Myth", "Hero", "Champion" }) do
		for rank = track == "Champion" and 6 or 5, 1, -1 do Add(track, rank) end
	end
	return out
end

local function FoodList()
	local food = D.food
	local out = { { value = "none", text = "No food" }, { divider = true } }
	if food.seasonFeast then out[#out + 1] = { value = "feast", text = ("Season 2 feast: highest stat +%d"):format(food.seasonFeast) } end
	out[#out + 1] = { value = "highest", text = ("Highest stat +%d"):format(food.highest) }
	out[#out + 1] = { divider = true }
	for s = 1, 4 do out[#out + 1] = { value = s, text = ("%s +%d"):format(ns.STAT_NAME[s], food.single) } end
	out[#out + 1] = { divider = true }
	for a = 1, 3 do
		for b = a + 1, 4 do
			out[#out + 1] = { value = a * 10 + b, text = ("%s and %s +%d"):format(ns.STAT_NAME[a], ns.STAT_SHORT[b], food.double) }
		end
	end
	return out
end

local function OilName(rank)
	return rank == 0 and "No weapon oil" or ("%s R%d"):format(Game.Name(D.oil.items[rank], D.oil), rank)
end

local function OilList()
	local out = { { value = 0, text = OilName(0) } }
	for rank = 1, 2 do
		out[rank + 1] = { value = rank, text = ("%s: haste, crit +%d"):format(OilName(rank), D.oil.stats[rank][1]),
			tip = function(tooltip) tooltip:SetItemByID(D.oil.items[rank]) end }
	end
	return out
end

local function SeasonList()
	local out = {}
	for id, season in pairs(ns.Seasons) do out[#out + 1] = { value = id, text = season.season } end
	table.sort(out, function(a, b) return a.value < b.value end)
	return out
end

local function UniqueGemList()
	local rank = ns.settings.gems.uniqueRank
	local out = { { value = 0, text = "No unique gem" }, { divider = true } }
	for i, gem in ipairs(D.uniqueGems) do
		out[#out + 1] = { value = i, text = ("%s +%d%s"):format(Game.Name(gem.items[rank], gem), gem.value[rank], gem.more and ", " .. gem.more or ""),
			tip = function(tooltip) tooltip:SetItemByID(gem.items[rank]) end }
	end
	return out
end

-- The whole name does not fit into the closed menu, so it only shows the words the other gems do not have:
-- "Powerful" for the "Powerful Eversong Diamond", in every language.
local function UniqueGemShown()
	local index, rank = ns.settings.gems.unique, ns.settings.gems.uniqueRank
	if index == 0 then return "No unique gem" end
	local names = {}
	for i, gem in ipairs(D.uniqueGems) do
		names[i] = {}
		for word in Game.Name(gem.items[rank], gem):gmatch("%S+") do table.insert(names[i], word) end
	end
	local own = names[index]
	-- Do all names have this word, counted from the start or from the end?
	local function InAll(position, fromEnd)
		for _, words in ipairs(names) do
			if words[fromEnd and #words + 1 - position or position] ~= own[fromEnd and #own + 1 - position or position] then return false end
		end
		return true
	end
	local first, last = 1, #own
	while first < last and InAll(first) do first = first + 1 end
	while last > first and InAll(#own + 1 - last, true) do last = last - 1 end
	return ("%s +%d"):format(table.concat(own, " ", first, last):gsub("^%l", string.upper), D.uniqueGems[index].value[rank])
end

-- The item that adds a socket, and the one that raises a finished piece once more.
local function SocketItemName()
	return Game.Name(D.socketItem.id, D.socketItem)
end
local function StoneName()
	return Game.Name(D.drops.stone.id, D.drops.stone)
end

local function BuildLeft()
	Heading("1. Your targets, most important first", -40)
	for rank = 1, 4 do MakeStatRow(rank) end

	local y = -254
	Heading("2. Where the gear comes from", y)
	FieldLabel("Gear level", y - 26)
	Field(LEFT + FIELD - 4, y - 26, 178, LevelList, function()
		return ns.settings.level.track .. ":" .. ns.settings.level.rank
	end, function(value)
		local track, rank = value:match("^(%a+):(%d)$")
		ns.settings.level = { track = track, rank = tonumber(rank) }
	end)

	FieldLabel("Sources", y - 56)
	controls.mplus = W.Check(body, "Mythic+", function(on) ns.settings.sources.mplus = on ns.Changed() end)
	controls.mplus:SetPoint("TOPLEFT", LEFT + FIELD - 8, y - 55)
	controls.raid = W.Check(body, "Raid", function(on) ns.settings.sources.raid = on ns.Changed() end)
	controls.raid:SetPoint("TOPLEFT", LEFT + FIELD + 78, y - 55)
	controls.late = W.Check(body, "", function(on) ns.settings.lateBoss = on ns.Changed() end)
	controls.late:SetPoint("TOPLEFT", LEFT + FIELD - 8, y - 79)
	W.Tooltip(controls.late, "Last raid bosses", function()
		local late = D.lateBoss
		return late and ("On Mythic, loot of %s goes up to item level %d instead of %d. Untick this to count it as %d."):format(
			Plan.LateBosses() .. (late.more or ""), late.ilvl, late.normal, late.normal)
	end)
	controls.venom = W.Check(body, "", function(on) ns.settings.venomstones = on ns.Changed() end)
	controls.venom:SetPoint("TOPLEFT", LEFT + FIELD - 8, y - 103)
	W.Tooltip(controls.venom, StoneName, function()
		return ("Counts your weapons, off hand, trinkets and necklace at the higher item level they get from this item. Each of them takes %d."):format(D.drops.stone.count)
	end)

	FieldLabel("Weapons", y - 132)
	controls.weapon = Field(LEFT + FIELD - 4, y - 132, 178, function()
		local out = {}
		for i, key in ipairs(Plan.WeaponSetups(ns.spec)) do out[i] = { value = key, text = ns.SETUPS[key].name } end
		return out
	end, function() return Plan.Setup(ns.settings, ns.spec) end, function(value)
		ns.settings.weapon = value
		Plan.ClearMisfits(ns.settings, value)
	end)

	y = -432
	Heading("3. What else counts toward your targets", y)
	local first, second = LEFT + FIELD - 4, LEFT + FIELD + 182
	FieldLabel("Flask", y - 26)
	Field(first, y - 26, 178, function()
		local rank = ns.settings.flask.rank
		local out = { { value = 0, text = "No flask" }, { value = "auto", text = "Best flask for my targets" }, { divider = true } }
		for s = 1, 4 do out[#out + 1] = { value = s, text = ("%s +%d"):format(ns.STAT_NAME[s], D.flasks[s].value[rank]) } end
		return out
	end, function() return ns.settings.flask.stat end, function(value) ns.settings.flask.stat = value end)
	Field(second, y - 26, 62, Ranks, function() return ns.settings.flask.rank end, function(value) ns.settings.flask.rank = value end)

	FieldLabel("Food", y - 56)
	Field(first, y - 56, 248, FoodList, function() return ns.settings.food end, function(value) ns.settings.food = value end)

	FieldLabel("Ring enchants", y - 86)
	Field(first, y - 86, 178, function()
		local rank = ns.settings.enchant.rank
		local out = { { value = "none", text = "No stat enchants" }, { value = "auto", text = "Best for my targets" }, { divider = true } }
		for s = 1, 4 do out[#out + 1] = { value = s, text = ("%s +%d, both rings"):format(ns.STAT_SHORT[s], D.ringEnchants[s].value[rank]) } end
		return out
	end, function() return ns.settings.enchant.mode end, function(value) ns.settings.enchant.mode = value end)
	Field(second, y - 86, 62, Ranks, function() return ns.settings.enchant.rank end, function(value) ns.settings.enchant.rank = value end)

	FieldLabel("Unique gem", y - 116)
	local unique = Field(first, y - 116, 178, UniqueGemList, function() return ns.settings.gems.unique end,
		function(value) ns.settings.gems.unique = value end, UniqueGemShown)
	Field(second, y - 116, 62, Ranks, function() return ns.settings.gems.uniqueRank end, function(value) ns.settings.gems.uniqueRank = value end)
	W.Tooltip(unique, "Unique gem", "The gem with your primary stat. You can only wear one of them, so it takes one socket and all other sockets get stat gems.")

	FieldLabel("Added sockets", y - 146)
	local added = W.NumberPicker(body, 0, #D.addSockets, function() return ns.settings.gems.added end, function(value)
		ns.settings.gems.added = value
		ns.Changed()
	end)
	added:SetPoint("TOPLEFT", first + 34, y - 149)
	controls[#controls + 1] = added
	local function AddedText()
		return ("Your necklace and both rings already have a socket and always count. This is how many you add with %s, bought with the currency from your Great Vault: head, wrists and waist can each get one."):format(
			SocketItemName())
	end
	for _, part in ipairs({ added, added.MouseWheelCatcher }) do W.Tooltip(part, "Added sockets", AddedText) end
	controls.gemCount = W.Text(body, "GameFontDisableSmall")
	controls.gemCount:SetPoint("LEFT", added, "RIGHT", 30, 0)
	local rank = Field(second, y - 146, 62, Ranks, function() return ns.settings.gems.rank end, function(value) ns.settings.gems.rank = value end)
	W.Tooltip(rank, "Stat gems", "The rank of all gems with haste, crit, versatility or mastery.")

	FieldLabel("Weapon oil", y - 176)
	Field(first, y - 176, 248, OilList, function() return ns.settings.oil end, function(value) ns.settings.oil = value end,
		function() return OilName(ns.settings.oil) end)

	local find = W.Button(body, "Find the best gear", 244, function() ns.Search() end)
	find:SetPoint("BOTTOMLEFT", LEFT, 22)
	find:SetHeight(32)
	controls.find = find
	-- Asks once more, because the chosen items are lost.
	local reset
	reset = W.Button(body, "Start over", 110, function()
		if reset.sure then
			reset.sure = false
			reset:SetText("Start over")
			ns.ResetSettings()
			return
		end
		reset.sure = true
		reset:SetText("Sure?")
		C_Timer.After(4, function()
			reset.sure = false
			reset:SetText("Start over")
		end)
	end)
	reset:SetPoint("LEFT", find, "RIGHT", 10, 0)
	reset:SetHeight(32)
	W.Tooltip(reset, "Start over", "Puts every setting of this specialization back to the start, including the items you chose.")
end

-------------------------------------------------------------------------------
-- Right column
-------------------------------------------------------------------------------

local function StatAmounts(stats)
	local parts = {}
	for s = 1, 4 do
		if stats[s] > 0 then parts[#parts + 1] = StatText(s, ("%d %s"):format(stats[s], ns.STAT_SHORT[s]:lower())) end
	end
	return table.concat(parts, ", ")
end

-- The best flask when the search chooses it. Gems and enchants are listed below their items.
local function FlaskText(plan)
	local settings = ns.settings
	if not plan or not plan.flask or settings.flask.stat ~= "auto" then return "" end
	local flask, rank = D.flasks[plan.flask], settings.flask.rank
	return ("|cffffd100Best flask:|r %s |cff999999R%d|r (%s)"):format(Game.Name(flask.items[rank], flask), rank,
		StatText(plan.flask, ("%d %s"):format(flask.value[rank], ns.STAT_SHORT[plan.flask]:lower())))
end

-- Gems and enchants of a combination in short, to compare it with another one.
local function ExtrasText(plan)
	local parts, gems = {}, {}
	for _, g in ipairs(plan.gems) do gems[#gems + 1] = ("%dx %s (%s)"):format(g.count, Game.Name(g.gem.id, g.gem), StatAmounts(g.gem.stats)) end
	if #gems > 0 then parts[#parts + 1] = "|cffffd100Gems:|r " .. table.concat(gems, ", ") end
	local enchants = {}
	for i, stat in ipairs(plan.enchants or {}) do enchants[i] = StatText(stat, ns.STAT_SHORT[stat]) end
	if #enchants > 0 then parts[#parts + 1] = "|cffffd100Ring enchants:|r " .. table.concat(enchants, ", ") end
	if plan.flask and ns.settings.flask.stat == "auto" then parts[#parts + 1] = "|cffffd100Flask:|r " .. StatText(plan.flask) end
	return table.concat(parts, "   ")
end

-- One found combination in a single line: (1) 27.4% / 31.5% / 33.3% / 32.3%
local function ResultText(index)
	local parts = {}
	for i, stat in ipairs(ns.settings.order) do
		local total = ns.results[index].totals[stat]
		local known = stat ~= 4 or ns.sheet.live
		parts[i] = StatText(stat, known and ("%.1f%%"):format(Plan.ToPercent(stat, total)) or ("%d"):format(total))
	end
	return ("(%d) %s"):format(index, table.concat(parts, " / "))
end

-- The items of b that a does not have, with what a has instead.
local function OtherItems(a, b)
	local out = {}
	for _, slot in ipairs(ns.SLOTS) do
		local new, old = b.slots[slot.key], a.slots[slot.key]
		local newId, oldId = new and new.id, old and old.id
		if slot.pair then
			-- Two rings can change places without being other rings.
			local pairOld, pairNew = a.slots[slot.pair], b.slots[slot.pair]
			if newId and pairOld and pairOld.id == newId then newId = nil end
			if oldId and pairNew and pairNew.id == oldId then oldId = pairOld and pairOld.id end
		end
		if newId and newId ~= oldId then out[#out + 1] = { slot = slot, id = newId, instead = oldId } end
	end
	return out
end

local function ResultTip(index)
	return function(tooltip)
		local result, best = ns.results and ns.results[index], ns.results and ns.results[1]
		if not result then return end
		tooltip:SetText(index == 1 and "(1) Best combination" or ("(%d) Alternative"):format(index), 1, 1, 1)
		for _, stat in ipairs(ns.settings.order) do
			local percent = PercentText(stat, result.totals[stat])
			tooltip:AddDoubleLine(StatText(stat), ("%d%s"):format(result.totals[stat], percent ~= "" and "  (" .. percent .. ")" or ""), 1, 1, 1, 1, 1, 1)
		end
		if index == 1 then return end
		local others = OtherItems(best, result)
		tooltip:AddLine(" ")
		tooltip:AddLine(#others > 0 and "Other items than in (1):" or "Same items as in (1), only gems or enchants differ.", 1, 0.82, 0)
		for _, other in ipairs(others) do
			tooltip:AddDoubleLine(other.slot.name, W.Color(EPIC, Game.Name(other.id)), 0.7, 0.7, 0.7)
		end
		if ExtrasText(result) ~= ExtrasText(best) then tooltip:AddLine(ExtrasText(result), 0.8, 0.8, 0.8, true) end
	end
end

local function ResultList()
	local out = {}
	if not ns.results then return out end
	local names = {}
	for i, stat in ipairs(ns.settings.order) do
		names[i] = StatText(stat, ns.STAT_SHORT[stat] .. ((stat == 4 and not ns.sheet.live) and " rating" or ""))
	end
	out[1] = { title = table.concat(names, " / ") }
	for index = 1, #ns.results do out[index + 1] = { value = index, text = ResultText(index), tip = ResultTip(index) } end
	return out
end

local TILE_WIDTH, TILE_GAP = 162, 8

local function MakeTile(position)
	local tile = CreateFrame("Frame", nil, body)
	tile:SetSize(TILE_WIDTH, 54)
	tile:SetPoint("TOPLEFT", RIGHT + (position - 1) * (TILE_WIDTH + TILE_GAP), -60)
	W.Fill(tile, "BACKGROUND", 0, 0, 0, 0.35):SetAllPoints()
	tile.edge = W.Fill(tile, "BORDER", 1, 1, 1, 0.5)
	tile.edge:SetPoint("TOPLEFT")
	tile.edge:SetPoint("TOPRIGHT")
	tile.edge:SetHeight(2)
	tile.name = W.Text(tile, "GameFontNormalSmall")
	tile.name:SetPoint("TOPLEFT", 7, -7)
	tile.percent = W.Text(tile, "GameFontHighlightSmall", "RIGHT")
	tile.percent:SetPoint("TOPRIGHT", -7, -7)
	tile.value = W.Text(tile, "GameFontHighlightLarge")
	tile.value:SetPoint("TOPLEFT", 7, -20)
	tile.mark = W.Text(tile, "GameFontHighlightSmall", "RIGHT")
	tile.mark:SetPoint("TOPRIGHT", -7, -22)
	tile.rule = W.Text(tile, "GameFontDisableSmall")
	tile.rule:SetPoint("BOTTOMLEFT", 7, 5)
	tile:EnableMouse(true)
	tile:SetScript("OnEnter", function(self)
		local stat, plan = ns.settings.order[position], ns.CurrentPlan()
		if not plan then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(ns.STAT_NAME[stat], 1, 1, 1)
		local parts = plan.parts
		GameTooltip:AddDoubleLine("Gear", ("%d"):format(parts.gear[stat]), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddDoubleLine("Gems", ("%d"):format(parts.gems[stat]), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddDoubleLine("Ring enchants", ("%d"):format(parts.enchants[stat]), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddDoubleLine("Flask, food, oil", ("%d"):format(parts.consumables[stat]), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddDoubleLine("Total rating", ("%d"):format(plan.totals[stat]), nil, nil, nil, 1, 1, 1)
		if ns.sheet.live then
			GameTooltip:AddLine(("The percentage includes %s%% this character has without rating."):format(
				Number(stat == 4 and ns.sheet.bonus[4] * ns.sheet.masteryFactor or ns.sheet.bonus[stat])), nil, nil, nil, true)
		end
		GameTooltip:Show()
	end)
	tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
	tiles[position] = tile
end

-- Fills the four stat columns of a row.
local function ShowStats(row, stats)
	for s = 1, 4 do
		local value = stats and stats[s] or 0
		row.stat[s]:SetText(value > 0 and StatText(s, ("%d"):format(value)) or "")
	end
end

local COLUMN = { 514, 550, 586, 622 }   -- right edges of the stat columns

function Window.MakeStatColumns(row, columns)
	row.stat = {}
	for s = 1, 4 do
		local text = W.Text(row, "GameFontHighlightSmall", "RIGHT")
		text:SetPoint("RIGHT", row, "LEFT", columns[s], 0)
		text:SetWidth(34)
		row.stat[s] = text
	end
end
Window.ShowStats = ShowStats

local function SlotTooltip(row)
	local key = row.slot.key
	local entry, lock = row.entry, ns.settings.locks[key]
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if not Game.ShowItem(GameTooltip, entry, ns.spec) then GameTooltip:SetText(row.slot.name, 1, 1, 1) end
	if entry and entry.id then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(Plan.SourceText(entry.id), 0.6, 0.8, 1, true)
		if entry.twins then
			local names = {}
			for id in pairs(entry.twins) do names[#names + 1] = Game.Name(id) end
			table.sort(names)
			GameTooltip:AddLine("Same stats: " .. table.concat(names, ", "), 0.7, 0.7, 0.7, true)
		end
	end
	if row.slot.kind == "TRINKET" and not lock then
		GameTooltip:AddLine("Trinkets are compared by their stats only, not by their effects.", 1, 0.6, 0.3, true)
	end
	GameTooltip:AddLine("Click: choose an item yourself", 0.5, 1, 0.5)
	if lock then
		GameTooltip:AddLine("Right-click: let the search choose again", 0.5, 1, 0.5)
	elseif entry and entry.id then
		GameTooltip:AddLine("Right-click: keep it, or never suggest it", 0.5, 1, 0.5)
	end
	GameTooltip:Show()
end

local function SlotMenu(row)
	local key, entry = row.slot.key, row.entry
	local settings = ns.settings
	if settings.locks[key] then
		settings.locks[key] = nil
		ns.Changed()
		return
	end
	local excluded = 0
	for _ in pairs(settings.excluded) do excluded = excluded + 1 end
	if not (entry and entry.id) and excluded == 0 then return end
	GameTooltip:Hide()
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(row.slot.name)
		if entry and entry.id then
			root:CreateButton("Keep this item", function() ns.LockEntry(key, entry) end)
			root:CreateButton("Never suggest this item", function()
				settings.excluded[entry.id] = true
				ns.Changed()
			end)
		end
		if excluded > 0 then
			root:CreateButton(excluded == 1 and "Allow the refused item again" or ("Allow the %d refused items again"):format(excluded), function()
				settings.excluded = {}
				ns.Changed()
			end)
		end
	end)
end

-- A gem or an enchant below its item.
local function MakeLine(row)
	local line = CreateFrame("Frame", nil, row)
	line:SetWidth(RIGHT_WIDTH)
	line.icon = line:CreateTexture(nil, "ARTWORK")
	line.icon:SetSize(14, 14)
	line.icon:SetPoint("LEFT", 86, 0)
	line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	line.name = W.Text(line, "GameFontHighlightSmall")
	line.name:SetPoint("LEFT", 105, 0)
	Window.MakeStatColumns(line, COLUMN)
	line:EnableMouse(true)
	line:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.item.id)
		if self.item.new then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(("This item needs a socket first: %s."):format(SocketItemName()), 1, 0.82, 0, true)
		end
		GameTooltip:Show()
	end)
	line:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return line
end

local function ShowLine(line, item)
	line.item = item
	line.icon:SetTexture(Game.Icon(item.id, item.def))
	local note = item.primary and ("+%d primary stat%s"):format(item.primary, item.def.more and ", " .. item.def.more or "")
		or item.new and "|cff999999added socket|r"
	line.name:SetText(("%s |cff999999R%d|r%s"):format(Game.Name(item.id, item.def), item.rank, note and "   " .. note or ""))
	-- The unique gem has no numbers of its own on the right.
	line.name:SetWidth((item.primary and COLUMN[4] or COLUMN[1] - 34) - 105)
	ShowStats(line, item.stats)
	line:Show()
end

local function MakeSlotRow(index, slot)
	local row = CreateFrame("Button", nil, body)
	row.slot = slot
	row.extras, row.lines = {}, {}      -- what goes on the item, and the lines that show it
	row:SetSize(RIGHT_WIDTH, ROW_HEIGHT - 1)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	-- Both reach down to the last line that belongs to the item.
	row.back = W.Fill(row, "BACKGROUND", 1, 1, 1, index % 2 == 0 and 0.03 or 0.07)
	row.chosen = W.Fill(row, "BORDER", 1, 0.78, 0.2, 0.12)
	for _, fill in ipairs({ row.back, row.chosen }) do
		fill:SetPoint("TOPLEFT")
		fill:SetPoint("TOPRIGHT")
	end
	local glow = W.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.08)
	glow:SetAllPoints()

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(20, 20)
	row.icon:SetPoint("LEFT", 2, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.label = W.Text(row, "GameFontDisableSmall")
	row.label:SetPoint("LEFT", 27, 0)
	row.label:SetWidth(56)
	row.label:SetText(slot.name)
	row.name = W.Text(row, "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", 85, 0)
	row.name:SetWidth(236)
	row.source = W.Text(row, "GameFontDisableSmall")
	row.source:SetPoint("LEFT", 326, 0)
	row.source:SetWidth(152)
	Window.MakeStatColumns(row, COLUMN)

	row.lock = CreateFrame("Button", nil, row)
	row.lock:SetSize(18, 18)
	row.lock:SetPoint("RIGHT", -6, 0)
	row.lock.icon = row.lock:CreateTexture(nil, "ARTWORK")
	row.lock.icon:SetAllPoints()
	row.lock.icon:SetTexture("Interface\\PetBattles\\PetBattle-LockIcon")
	row.lock:SetScript("OnClick", function()
		if ns.settings.locks[slot.key] then
			ns.settings.locks[slot.key] = nil
			ns.Changed()
		elseif row.entry then
			ns.LockEntry(slot.key, row.entry)
		end
	end)
	W.Tooltip(row.lock, "Keep this item", function()
		return ns.settings.locks[slot.key] and "This item is fixed. Click to let the search choose again."
			or row.entry and "Click to fix this item for the next search." or nil
	end)

	row:SetScript("OnEnter", SlotTooltip)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			SlotMenu(self)
		else
			GameTooltip:Hide()
			ns.Picker.Open(slot.key)
		end
	end)
	slotRows[index] = row
end

local function BuildRight()
	controls.title = W.Text(body, "GameFontNormal")
	controls.title:SetPoint("TOPLEFT", RIGHT, -38)
	controls.results = W.Choice(body, 300, ResultList, function() return ns.resultIndex end, function(index) ns.ShowResult(index) end)
	controls.results:SetPoint("TOPRIGHT", -14, -31)
	controls[#controls + 1] = controls.results

	for position = 1, 4 do MakeTile(position) end

	controls.message = W.Text(body, "GameFontHighlightSmall")
	controls.message:SetWordWrap(true)
	controls.message:SetJustifyV("TOP")
	controls.message:SetPoint("TOPLEFT", RIGHT, -122)
	controls.message:SetSize(RIGHT_WIDTH, 48)
	controls.message:SetSpacing(2)

	local names = { "Haste", "Crit", "Vers", "Mast" }
	for s = 1, 4 do
		local text = W.Text(body, "GameFontHighlightSmall", "RIGHT")
		text:SetPoint("TOPRIGHT", body, "TOPLEFT", RIGHT + COLUMN[s], -174)
		text:SetText(StatText(s, names[s]))
	end
	for index, slot in ipairs(ns.SLOTS) do MakeSlotRow(index, slot) end

	controls.flask = W.Text(body, "GameFontHighlightSmall")
	controls.flask:SetPoint("BOTTOMLEFT", RIGHT, 27)
	controls.flask:SetWidth(RIGHT_WIDTH)
end

-------------------------------------------------------------------------------
-- Showing the current state
-------------------------------------------------------------------------------

local MESSAGE_COLOR = { good = "ff66dd66", bad = "ffff7766", info = "ffc0c0c0" }

local function ShowTiles(plan)
	local rules = Plan.RatingRules(ns.settings)
	for position, tile in ipairs(tiles) do
		local stat = ns.settings.order[position]
		tile.name:SetText(StatText(stat))
		tile.rule:SetText(RuleText(ns.settings.rules[stat]))
		if plan then
			local state = Solver.Check(rules[stat], plan.totals[stat])
			tile.value:SetText(("%d"):format(plan.totals[stat]))
			tile.percent:SetText(PercentText(stat, plan.totals[stat]))
			tile.mark:SetText(state == "ok" and Icon("common-icon-checkmark") or state and Icon("common-icon-redx") or "")
			if state == "ok" then
				tile.edge:SetColorTexture(0.4, 0.87, 0.4, 0.8)
			elseif state then
				tile.edge:SetColorTexture(1, 0.4, 0.35, 0.8)
			else
				tile.edge:SetColorTexture(1, 1, 1, 0.25)
			end
		else
			tile.value:SetText("-")
			tile.percent:SetText("")
			tile.mark:SetText("")
			tile.edge:SetColorTexture(1, 1, 1, 0.25)
		end
	end
end

-- What a chosen slot shows before the search has run.
local function ChosenEntry(key)
	local lock = ns.settings.locks[key]
	if not lock then return nil end
	local entries = Plan.LockEntries(lock, ns.settings, ns.spec)
	if not entries then return nil end
	if #entries == 1 then return entries[1] end
	-- Stats are left to the search.
	local entry = {}
	for k, v in pairs(entries[1]) do entry[k] = v end
	entry.stats, entry.stat1, entry.stat2, entry.open = { 0, 0, 0, 0 }, lock.stat1, lock.stat2, true
	return entry
end

local NOTHING = {}

local function ShowSlot(row, plan)
	local key = row.slot.key
	local lock = ns.settings.locks[key]
	local found = plan and plan.slots[key]
	local entry = found
	if lock and (not entry or ns.stale) then entry = ChosenEntry(key) end
	-- A two-hander was chosen after the search: the old off hand no longer applies.
	local setup = key == "OFFHAND" and ns.SETUPS[Plan.Setup(ns.settings, ns.spec) or ""]
	if setup and not setup.off then entry = nil end
	row.entry = entry
	-- Gems and enchants belong to the item that was found, not to one chosen since then.
	row.extras = found and entry and entry.id == found.id and plan.onItem[key] or NOTHING
	row.chosen:SetShown(lock ~= nil)
	row.lock:SetShown(lock ~= nil or (entry ~= nil and entry.id ~= nil))
	row.lock:SetAlpha(lock and 1 or 0.25)
	row.icon:SetDesaturated(false)
	if entry and entry.id then
		row.icon:SetTexture(Game.Icon(entry.id))
		local extra = entry.rank and (" R" .. entry.rank) or ""
		if entry.open then extra = extra .. " |cff999999(stats: best)|r" end
		row.name:SetText(("|cffffd100%s|r %s%s"):format(tostring(entry.ilvl or "?"), W.Color(EPIC, Game.Name(entry.id)), extra))
		row.source:SetText(Plan.SourceShort(entry))
		ShowStats(row, entry.stats)
	else
		row.icon:SetTexture(row.slot.empty)
		row.icon:SetDesaturated(true)
		row.source:SetText("")
		if entry then
			row.name:SetText("|cff999999Nothing|r")
		elseif setup and not setup.off then
			row.name:SetText("|cff666666Not used with a two-hander|r")
		else
			row.name:SetText("|cff777777Search decides. Click to choose yourself.|r")
		end
		ShowStats(row, nil)
	end
end

-- Puts the rows below each other, every item with its gems and enchants.
local function PlaceRows(alpha)
	local count = 0
	for _, row in ipairs(slotRows) do count = count + #row.extras end
	local height = math.min(LINE_HEIGHT, math.floor((ROWS_HEIGHT - #slotRows * ROW_HEIGHT) / math.max(1, count)))
	local y = FIRST_ROW
	for _, row in ipairs(slotRows) do
		row:SetPoint("TOPLEFT", RIGHT, y)
		for i = 1, math.max(#row.extras, #row.lines) do
			row.lines[i] = row.lines[i] or MakeLine(row)
			local line, item = row.lines[i], row.extras[i]
			line:SetHeight(height)
			line:SetPoint("TOPLEFT", 0, 2 - ROW_HEIGHT - (i - 1) * height)
			line:SetAlpha(alpha)
			if item then ShowLine(line, item) else line:Hide() end
		end
		local whole = ROW_HEIGHT - 1 + #row.extras * height
		row.back:SetHeight(whole)
		row.chosen:SetHeight(whole)
		y = y - whole - 1
	end
end

-- Stat gems of the shown combination, or how many the settings make room for.
local function GemCountText(plan)
	local count = 0
	if plan and not ns.stale then
		for _, g in ipairs(plan.gems) do count = count + g.count end
	else
		count = Plan.StatGems(ns.settings, ns.spec)
	end
	return count == 1 and "= 1 stat gem" or ("= %d stat gems"):format(count)
end

function Window.Refresh()
	if not frame or not frame:IsShown() then return end
	local settings, plan = ns.settings, ns.CurrentPlan()
	controls.results:SetShown(plan ~= nil)
	for _, control in ipairs(controls) do control:ShowValue() end
	for _, row in ipairs(statRows) do row:Show_() end
	controls.mplus:SetChecked(settings.sources.mplus)
	controls.raid:SetChecked(settings.sources.raid)
	controls.late:SetChecked(settings.lateBoss)
	controls.late:SetShown(D.lateBoss and settings.level.track == "Myth" and settings.level.rank == 6 and settings.sources.raid or false)
	if D.lateBoss then controls.late:SetLabel(("Last bosses at %d"):format(D.lateBoss.ilvl)) end
	local ascended = settings.level.rank == 6 and D.ascended[settings.level.track]
	controls.venom:SetChecked(settings.venomstones)
	controls.venom:SetShown(ascended and true or false)
	if ascended then controls.venom:SetLabel(("%s (%d)"):format(StoneName(), ascended.ilvl)) end

	local alpha = (plan and (ns.stale or ns.searching)) and 0.45 or 1
	ShowTiles(plan)
	for _, row in ipairs(slotRows) do ShowSlot(row, plan) end
	PlaceRows(alpha)
	controls.gemCount:SetText(GemCountText(plan))
	controls.flask:SetText(FlaskText(plan))

	local count = ns.results and #ns.results or 0
	controls.title:SetText(not plan and "Result" or count > 1 and ("%d combinations, the best one first"):format(count) or "Best combination")

	local text
	if not (settings.sources.mplus or settings.sources.raid) then
		text = W.Color(MESSAGE_COLOR.bad, "Tick Mythic+ or Raid, or both, so there is gear to choose from.")
	elseif ns.searching then
		text = W.Color("ffffd100", ns.paused and "The search goes on after the fight." or "Searching...")
	elseif not plan then
		text = "Set your targets on the left, click a slot below to choose an item yourself (crafted gear, trinkets, anything you already own), then press Find the best gear."
	elseif ns.stale then
		text = W.Color("ffffd100", "You changed something. Press Find the best gear to search again.")
	else
		local lines = {}
		for _, message in ipairs(Plan.Messages(plan, settings)) do
			lines[#lines + 1] = W.Color(MESSAGE_COLOR[message[2]], message[1])
		end
		text = table.concat(lines, " ")
	end
	controls.message:SetText(text)
	for _, tile in ipairs(tiles) do tile:SetAlpha(alpha) end
	controls.flask:SetAlpha(alpha)
	controls.find:SetEnabled(not ns.searching and (settings.sources.mplus or settings.sources.raid))
	if ns.Picker.IsOpen() then ns.Picker.Refresh() end
end

-------------------------------------------------------------------------------
-- Opening
-------------------------------------------------------------------------------

local EMPTY_ICON = { HEAD = "Head", NECK = "Neck", SHOULDER = "Shoulder", BACK = "Chest", CHEST = "Chest", WRIST = "Wrists",
	HANDS = "Hands", WAIST = "Waist", LEGS = "Legs", FEET = "Feet", FINGER = "Finger", TRINKET = "Trinket",
	MAINHAND = "MainHand", OFFHAND = "SecondaryHand" }

-- The line under the title: the profile (character, specialization, season), sharing and the loot window.
local function BuildToolbar()
	local label = W.Text(frame, "GameFontHighlightSmall")
	label:SetPoint("TOPLEFT", LEFT, -37)
	label:SetText("Profile")
	local who = W.Choice(frame, 310, ns.Setups.Menu, ns.Setups.Chosen, ns.Setups.Choose, ns.Setups.Shown)
	who:SetPoint("TOPLEFT", LEFT + 48, -29)
	W.Tooltip(who, ns.Setups.Shown, "Opens one of your saved setups, or plans for another of your characters. A character joins the list the first time you log in with it.")
	local specs = W.Choice(frame, 150, function()
		local out = {}
		for i, spec in ipairs(Characters.Specs(ns.char.class)) do out[i] = { value = spec.id, text = spec.name } end
		return out
	end, function() return ns.spec end, function(spec) ns.SelectSpec(spec) end)
	specs:SetPoint("LEFT", who, "RIGHT", 8, 0)
	local season = W.Choice(frame, 110, SeasonList, function() return ns.season end, function(id) ns.SelectSeason(id) end)
	season:SetPoint("LEFT", specs, "RIGHT", 8, 0)
	W.Tooltip(season, "Season", function() return D.about or "Every season keeps its own settings and chosen items." end)
	for _, choice in ipairs({ who, specs, season }) do controls[#controls + 1] = choice end
	controls.save = W.Button(frame, "Save", 52, function() ns.Setups.OpenSave() end)
	controls.save:SetPoint("LEFT", season, "RIGHT", 8, 0)
	W.Tooltip(controls.save, "Save", "Saves everything you set here under a name of your choice.")
	controls.share = W.Button(frame, "Share", 56, function() ns.Setups.OpenShare() end)
	controls.share:SetPoint("LEFT", controls.save, "RIGHT", 2, 0)
	W.Tooltip(controls.share, "Share", "Turns this setup into a text you can copy, or loads a setup from such a text.")

	controls.loot = W.Button(frame, "Loot and bonus rolls", 158, function() ns.OpenLoot() end)
	controls.loot:SetPoint("TOPRIGHT", -14, -30)
	W.Tooltip(controls.loot, "Loot and bonus rolls", "Shows what the character you are playing still needs from every dungeon and raid boss, and what a bonus roll can still give.")
	local line = W.Fill(frame, "ARTWORK", 1, 1, 1, 0.1)
	line:SetPoint("TOPLEFT", LEFT, -58)
	line:SetPoint("TOPRIGHT", -14, -58)
	line:SetHeight(1)
end

local function Create()
	for _, slot in ipairs(ns.SLOTS) do slot.empty = "Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. EMPTY_ICON[slot.kind] end

	frame = W.Window("StatifyFrame", WIDTH, HEIGHT, "Statify", "HIGH", function(position) ns.db.position = position end)
	local position = ns.db.position
	if position then
		frame:SetPoint(position[1], UIParent, position[2], position[3], position[4])
	else
		frame:SetPoint("CENTER")
	end
	body = CreateFrame("Frame", nil, frame)
	body:SetPoint("TOPLEFT", 0, -TOOLBAR)
	body:SetPoint("BOTTOMRIGHT")
	-- Smaller on low resolutions, so nothing is cut off.
	local space = math.min((UIParent:GetHeight() - 20) / HEIGHT, (UIParent:GetWidth() - 20) / WIDTH)
	if space < 1 then frame:SetScale(space) end

	local divider = W.Fill(body, "ARTWORK", 1, 1, 1, 0.1)
	divider:SetPoint("TOPLEFT", RIGHT - 14, -34)
	divider:SetPoint("BOTTOMLEFT", RIGHT - 14, 14)
	divider:SetWidth(1)

	BuildToolbar()
	BuildLeft()
	BuildRight()
	ns.Picker.Create(body, RIGHT - 12, WIDTH - RIGHT + 4)
	-- Item names arrive one by one.
	W.Watch(frame, 0.5, { "ITEM_DATA_LOAD_RESULT" }, function()
		if not ns.searching then Window.Refresh() end
	end)
	frame:HookScript("OnShow", function()
		Game.Calibrate(ns.spec)
		Window.Refresh()
	end)
	frame:HookScript("OnHide", function() ns.Picker.Close() end)
end

function Window.Toggle()
	if not frame then Create() end
	frame:SetShown(not frame:IsShown())
end

function Window.IsShown()
	return frame ~= nil and frame:IsShown()
end
