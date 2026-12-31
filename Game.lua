-- Statify - everything that asks the game something.

local ADDON, ns = ...
local D, Plan = ns.Data, ns.Plan

local Game = {}
ns.Game = Game

local STAT_KEY = { "ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_VERSATILITY", "ITEM_MOD_MASTERY_RATING_SHORT" }
local RATING = { CR_HASTE_SPELL or 20, CR_CRIT_SPELL or 11, CR_VERSATILITY_DAMAGE_DONE or 29, CR_MASTERY or 26 }

local KIND_OF_EQUIPLOC = {
	INVTYPE_HEAD = "HEAD", INVTYPE_NECK = "NECK", INVTYPE_SHOULDER = "SHOULDER", INVTYPE_CLOAK = "BACK",
	INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST", INVTYPE_WRIST = "WRIST", INVTYPE_HAND = "HANDS",
	INVTYPE_WAIST = "WAIST", INVTYPE_LEGS = "LEGS", INVTYPE_FEET = "FEET", INVTYPE_FINGER = "FINGER",
	INVTYPE_TRINKET = "TRINKET", INVTYPE_WEAPON = "ONEHAND", INVTYPE_WEAPONMAINHAND = "MAINHAND",
	INVTYPE_WEAPONOFFHAND = "OFFWEAPON", INVTYPE_SHIELD = "SHIELD", INVTYPE_HOLDABLE = "HOLDABLE",
	INVTYPE_2HWEAPON = "TWOHAND", INVTYPE_RANGED = "RANGED", INVTYPE_RANGEDRIGHT = "RANGED",
}
local WAND = 19

-------------------------------------------------------------------------------
-- Fights come first: whatever the addon does on its own waits until they are over
-------------------------------------------------------------------------------

-- The second part counts while the own character is dead and the others still fight the boss.
function Game.InFight()
	return InCombatLockdown() or C_InstanceEncounter.IsEncounterInProgress()
end

local waiting = {}

-- Looks once a second, and only while something waits.
local function CheckFight()
	if Game.InFight() then
		C_Timer.After(1, CheckFight)
		return
	end
	local jobs = waiting
	waiting = {}
	for _, job in ipairs(jobs) do C_Timer.After(0, job) end
end

-- Runs something now, or once after the fight.
function Game.AfterFight(job)
	if not Game.InFight() then return job() end
	for _, other in ipairs(waiting) do
		if other == job then return end
	end
	waiting[#waiting + 1] = job
	if #waiting == 1 then C_Timer.After(1, CheckFight) end
end

-------------------------------------------------------------------------------
-- Item links and stats
-------------------------------------------------------------------------------

-- A link the game can show as a tooltip: item id, specialization and bonus ids are enough.
function Game.LootLink(id, bonus, spec)
	return ("item:%d::::::::%d:%d::5:1:%d"):format(id, D.maxLevel, spec, bonus)
end

function Game.CraftedLink(entry, spec)
	local c = D.craft
	local bonus = { c.common[1], c.common[2], c.rankBonus[entry.rank] }
	if c.crestBonus[entry.crest] then bonus[#bonus + 1] = c.crestBonus[entry.crest] end
	if entry.venom and c.venomstone then bonus[#bonus + 1] = c.venomstone.bonus end
	local a, b = entry.stat1, entry.stat2
	local extra = ""
	if a and b then
		if a > b then a, b = b, a end
		bonus[#bonus + 1] = c.pairBonus[a * 10 + b]
		extra = (":2:29:%d:30:%d"):format(c.statId[a], c.statId[b])
	elseif a then
		extra = (":1:29:%d"):format(c.statId[a])
	end
	return ("item:%d::::::::%d:%d::13:%d:%s%s"):format(entry.id, D.maxLevel, spec, #bonus, table.concat(bonus, ":"), extra)
end

function Game.LinkOf(entry, spec)
	if not entry then return nil end
	if entry.link then return entry.link end
	if entry.kind == "crafted" then return Game.CraftedLink(entry, spec) end
	if entry.kind == "loot" then return Game.LootLink(entry.id, entry.bonus, spec) end
	return nil
end

-- Fills a tooltip with an item: the game's own text when this game version has the item,
-- otherwise what we know about it.
function Game.ShowItem(tooltip, entry, spec)
	if not entry or not entry.id then return false end
	if entry.link or Game.SeasonIsLive() then
		tooltip:SetHyperlink(Game.LinkOf(entry, spec))
	else
		tooltip:SetText(Game.Name(entry.id), 0.64, 0.21, 0.93)
		tooltip:AddLine(("Item level %d"):format(entry.ilvl), 1, 0.82, 0)
		for s = 1, 4 do
			if entry.stats[s] > 0 then tooltip:AddLine(("+%d %s"):format(entry.stats[s], ns.STAT_NAME[s]), 0, 1, 0) end
		end
		tooltip:AddLine("Not in your game version yet.", 0.6, 0.6, 0.6)
	end
	local def = Plan.Def(entry.id)
	if def and def.special == "fabled" then tooltip:AddLine("Its special Fabled stat is not counted.", 1, 0.6, 0.3, true) end
	return true
end

-- The same item without its enchant and gems, so only its own stats are read.
local function BareLink(link)
	local text = link:match("item:[%-%d:]+")
	local id, rest = (text or ""):match("^item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(.*)$")
	return id and ("item:%s::::::%s"):format(id, rest) or text or link
end

-- Haste, crit, versatility and mastery of a link, or nil while the game has not loaded it.
local function ReadStats(link)
	local stats = C_Item.GetItemStats(link)
	if type(stats) ~= "table" or next(stats) == nil then return nil end
	local out = {}
	for s = 1, 4 do out[s] = math.floor((stats[STAT_KEY[s]] or 0) + 0.5) end
	return out
end

-- The game's own numbers for a season item. They are used when they are close to our
-- calculation (a small tuning change); anything else is ignored and listed by /statify check.
local live = {}
Game.differences = {}

-- Does this game version have the items of the chosen season?
function Game.SeasonIsLive()
	return select(4, GetBuildInfo()) >= D.interface
end

-- The other season has other items and levels.
function Game.ForgetSeason()
	live, Game.differences, Game.preloading = {}, {}, false
end

function Game.LiveStats(id, level, spec)
	if not Game.SeasonIsLive() then return nil end
	local key = id .. ":" .. level.bonus
	local known = live[key]
	if known ~= nil then return known or nil end
	if not C_Item.IsItemDataCachedByID(id) then return nil end
	local link = Game.LootLink(id, level.bonus, spec)
	local stats = ReadStats(link)
	if not stats then return nil end
	local ilvl = C_Item.GetDetailedItemLevelInfo(link)
	local own = Plan.CalcStats(Plan.Def(id), level.ilvl)
	local same, close = true, ilvl == level.ilvl
	for s = 1, 4 do
		local gap = math.abs(stats[s] - own[s])
		if gap > 1 then same = false end
		if gap > 1 and gap > own[s] * 0.15 then close = false end
	end
	if not same or ilvl ~= level.ilvl then
		Game.differences[key] = { id = id, wanted = level.ilvl, ilvl = ilvl, game = stats, own = own, used = close }
	end
	live[key] = close and stats or false
	return close and stats or nil
end

-------------------------------------------------------------------------------
-- Names and icons: items, dungeons, raids and bosses are named in the language of the game,
-- everything else is English
-------------------------------------------------------------------------------

local isFrench = GetLocale() == "frFR"

function Game.LoadedName(id)
	return C_Item.GetItemNameByID(id)
end

local asked = {}                     -- items the game loads because of this addon

function Game.HasAskedFor(id)
	return asked[id] == true
end

-- The name of any item: gear, gems, enchants, flasks, oils, stones.
-- def has the names we know, for gear of the chosen season it is found by itself. They are only used
-- until the game has loaded the item, and for new items of a coming season.
function Game.Name(id, def)
	local name = C_Item.GetItemNameByID(id)
	if name and name ~= "" then return name end
	if not asked[id] then
		asked[id] = true
		if C_Item.DoesItemExistByID(id) then C_Item.RequestLoadItemDataByID(id) end
	end
	def = def or Plan.Def(id)
	return def and (isFrench and def.fr or def.en) or ("Item " .. id)
end

-- Dungeons, raids and bosses, by their numbers in the Adventure Guide. The game has these names at once.
-- def has the names we know, for places of a coming season that the game does not have yet.
local places, bosses = {}, {}

local function JournalName(names, ask, id, def)
	local name = names[id]
	if not name then
		name = ask(id)
		if not name or name == "" then name = isFrench and def.fr or def.en end
		names[id] = name
	end
	return name
end

function Game.PlaceName(id, def)
	return JournalName(places, EJ_GetInstanceInfo, id, def)
end

function Game.BossName(id, def)
	return JournalName(bosses, EJ_GetEncounterInfo, id, def)
end

function Game.Icon(id, def)
	def = def or Plan.Def(id)
	return C_Item.GetItemIconByID(id) or def and def.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Asks the game to load everything that is shown by name, in small portions.
function Game.Preload()
	if Game.preloading then return end
	Game.preloading = true
	local queue = {}
	local function Add(ids)
		for _, id in ipairs(ids) do queue[#queue + 1] = id end
	end
	for _, list in ipairs({ D.flasks, D.ringEnchants, D.uniqueGems, { D.oil } }) do
		for _, def in ipairs(list) do Add(def.items) end
	end
	for _, rank in ipairs(D.gems) do
		for _, gem in ipairs(rank) do Add({ gem.id }) end
	end
	Add({ D.socketItem.id, D.drops.stone and D.drops.stone.id })
	for _, token in pairs(D.drops.tokens) do Add(token) end
	Add(D.itemList)
	Add(D.craftedList)
	local position = 0
	local function Next()
		if Game.InFight() then return Game.AfterFight(Next) end
		for _ = 1, 40 do
			position = position + 1
			local id = queue[position]
			if not id then return end
			if not C_Item.IsItemDataCachedByID(id) and not asked[id] and C_Item.DoesItemExistByID(id) then
				asked[id] = true
				C_Item.RequestLoadItemDataByID(id)
			end
		end
		C_Timer.After(0.1, Next)
	end
	Next()
end

-------------------------------------------------------------------------------
-- The character
-------------------------------------------------------------------------------

-- Name, realm and class number of the character being played.
function Game.Me()
	local _, _, class = UnitClass("player")
	return UnitName("player"), GetRealmName(), class
end

-- What a character wears, by slot. Another character than the one being played: what it wore last.
function Game.Worn(char)
	if char ~= ns.me then
		for _, item in pairs(char.worn or {}) do item.stats = item.stats or ReadStats(BareLink(item.link)) end
		return char.worn or {}
	end
	local out = {}
	for _, slot in ipairs(ns.SLOTS) do
		local link = GetInventoryItemLink("player", slot.inv)
		local id = link and tonumber(link:match("item:(%d+)"))
		if id then
			local _, _, _, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(id)
			local kind = KIND_OF_EQUIPLOC[equipLoc or ""]
			if classID == 2 and subClassID == WAND then kind = "MAINHAND" end
			local sockets = C_Item.GetItemNumSockets(link) or 0
			local gems = {}
			for i = 1, sockets do
				local gem = C_Item.GetItemGemID(link, i)
				if gem then gems[#gems + 1] = gem end
			end
			out[slot.key] = {
				id = id, link = link, slotKind = kind or slot.kind,
				ilvl = C_Item.GetDetailedItemLevelInfo(link),
				stats = ReadStats(BareLink(link)),
				sockets = sockets, gems = gems,
				enchant = tonumber(link:match("item:%d+:(%d+)")),
				isCrafted = D.crafted[id] ~= nil,
			}
		end
	end
	return out
end

-- The parts of an item link: its bonus ids, and the item it was made from at the Catalyst.
local BASE_ITEM = 64
function Game.ReadLink(link)
	local parts = {}
	for part in ((link:match("item:([%-%d:]+)") or "") .. ":"):gmatch("(.-):") do parts[#parts + 1] = tonumber(part) or 0 end
	local out = { id = parts[1] or 0, bonuses = {} }
	local count = parts[13] or 0
	for i = 1, count do out.bonuses[i] = parts[13 + i] end
	local first = 14 + count
	for i = first + 1, first + 2 * (parts[first] or 0), 2 do
		if parts[i] == BASE_ITEM then out.base = parts[i + 1] end
	end
	return out
end

-- Every piece of gear on the character and in the bags: { id, base, link, where = "worn" | "bags" }
function Game.Carried()
	local out = {}
	local function Add(link, where)
		if not link then return end
		local item = Game.ReadLink(link)
		local _, _, _, equipLoc = C_Item.GetItemInfoInstant(item.id)
		if equipLoc and KIND_OF_EQUIPLOC[equipLoc] then
			item.link, item.where = link, where
			out[#out + 1] = item
		end
	end
	for _, slot in ipairs(ns.SLOTS) do Add(GetInventoryItemLink("player", slot.inv), "worn") end
	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do Add(C_Container.GetContainerItemLink(bag, slot), "bags") end
	end
	return out
end

-- How many of an item the character carries, or with everything in the banks.
function Game.Count(id, bank)
	if bank then return C_Item.GetItemCount(id, true, false, true, true) or 0 end
	return C_Item.GetItemCount(id) or 0
end

function Game.ItemLevel(link)
	return C_Item.GetDetailedItemLevelInfo(link) or 0
end

-- Amount and name of a currency.
function Game.Currency(id)
	local info = C_CurrencyInfo.GetCurrencyInfo(id)
	return info and info.quantity or 0, info and info.name, info and info.iconFileID
end

local gemStats = {}
for _, season in pairs(ns.Seasons) do
	for _, rank in ipairs(season.gems) do
		for _, gem in ipairs(rank) do gemStats[gem.id] = gem.stats end
	end
	for _, gem in ipairs(season.uniqueGems) do
		for _, id in ipairs(gem.items) do gemStats[id] = { 0, 0, 0, 0 } end
	end
end

-- Sockets of an item with everything that was added, or nil while the game does not know the item.
function Game.Sockets(link)
	local id = tonumber(link:match("item:(%d+)"))
	return id and C_Item.IsItemDataCachedByID(id) and C_Item.GetItemNumSockets(link) or nil
end

-- What the character of the window wears: how many sockets were added, and which unique gem.
-- Returns nothing when no item has a socket.
function Game.WornGems()
	local worn, any, added, unique = Game.Worn(ns.char), false, 0, nil
	for _, item in pairs(worn) do
		if item.sockets > 0 then any = true end
		for _, id in ipairs(item.gems) do
			for i, gem in ipairs(D.uniqueGems) do
				if id == gem.items[1] or id == gem.items[2] then unique = i end
			end
		end
	end
	for _, key in ipairs(D.addSockets) do
		if worn[key] and worn[key].sockets > 0 then added = added + 1 end
	end
	if any then return added, unique end
end

-------------------------------------------------------------------------------
-- Percentages of this character
-------------------------------------------------------------------------------

function Game.StatsAreHidden()
	return InCombatLockdown() or C_Secrets.ShouldUnitStatsBeSecret()
end

-- Reads how rating turns into percent, and what the character of the window gets without rating.
function Game.Calibrate(spec)
	local sheets, sheet = ns.char.sheets, ns.sheet
	if ns.char == ns.me and spec == Game.CurrentSpec() then sheets[spec] = Game.ReadSheet() or sheets[spec] end
	local saved = sheets[spec]
	sheet.live = saved ~= nil
	sheet.bonus = saved and { saved[1], saved[2], saved[3], saved[4] } or { 0, 5, 0, 8 }
	sheet.masteryFactor = saved and saved.factor or 1
	if UnitLevel("player") ~= D.maxLevel then return end
	for s = 1, 4 do
		-- 1000 rating is below the first step of the diminishing returns.
		local pct = GetCombatRatingBonusForCombatRatingValue(RATING[s], 1000)
		if pct and pct > 5 and pct < 30 then sheet.perPct[s] = 1000 / pct end
	end
end

-- What the character sheet shows without any rating, or nil while it cannot be read.
function Game.ReadSheet()
	if UnitLevel("player") ~= D.maxLevel or Game.StatsAreHidden() then return nil end
	local hastePart = GetCombatRatingBonus(RATING[1])
	local haste = ((1 + GetHaste() / 100) / (1 + hastePart / 100) - 1) * 100
	-- Same as the character sheet: the lowest spell school, or melee/ranged if higher.
	local crit = GetSpellCritChance(2)
	for school = 3, 7 do crit = math.min(crit, GetSpellCritChance(school)) end
	crit = math.max(crit, GetRangedCritChance(), GetCritChance()) - GetCombatRatingBonus(RATING[2])
	local vers = GetVersatilityBonus(RATING[3])
	local effect, factor = GetMasteryEffect()
	if not factor or factor <= 0 then return nil end
	local mastery = effect / factor - GetCombatRatingBonus(RATING[4])
	return { math.max(0, haste), math.max(0, crit), math.max(0, vers), math.max(0, mastery), factor = factor }
end

-------------------------------------------------------------------------------
-- Specializations
-------------------------------------------------------------------------------

-- The one being played, or nil for a new character: until it chooses one the game gives it a placeholder.
function Game.CurrentSpec()
	local index = C_SpecializationInfo.GetSpecialization()
	local id = index and C_SpecializationInfo.GetSpecializationInfo(index)
	return ns.Characters.ClassOf(id or 0) and id or nil
end

-- Loot and bonus rolls follow this one.
function Game.LootSpec()
	local id = GetLootSpecialization()
	return id and id > 0 and id or Game.CurrentSpec()
end

function Game.SetLootSpec(spec)
	SetLootSpecialization(spec)
end

-------------------------------------------------------------------------------
-- /statify check: compares our numbers with the game's
-------------------------------------------------------------------------------

local function Stats(t)
	return t and ("%d/%d/%d/%d"):format(t[1], t[2], t[3], t[4]) or "not loaded"
end

-- What the game itself has measured, also shown in its own addon list.
local function Performance(Line)
	if not C_AddOnProfiler.IsEnabled() then return end
	local M = Enum.AddOnProfilerMetric
	local function Own(metric) return C_AddOnProfiler.GetAddOnMetric(ADDON, metric) end
	UpdateAddOnMemoryUsage()
	Line("")
	Line("PERFORMANCE, measured by the game")
	Line("Average per frame: %.4f ms since the start, %.4f ms in the last boss fight, %.4f ms right now",
		Own(M.SessionAverageTime), Own(M.EncounterAverageTime), Own(M.RecentAverageTime))
	Line("Longest frame: %.1f ms. Frames above 1/5/10/50 ms: %d/%d/%d/%d", Own(M.PeakTime), Own(M.CountTimeOver1Ms),
		Own(M.CountTimeOver5Ms), Own(M.CountTimeOver10Ms), Own(M.CountTimeOver50Ms))
	Line("To compare: a frame of the whole game takes %.1f ms on average, all addons together need %.2f ms of it",
		C_AddOnProfiler.GetApplicationMetric(M.SessionAverageTime), C_AddOnProfiler.GetOverallMetric(M.SessionAverageTime))
	Line("Memory: %.0f KB", GetAddOnMemoryUsage(ADDON))
	Line("")
end

function Game.Report()
	local out = {}
	local function Line(...) out[#out + 1] = (...):format(select(2, ...)) end
	local version, build = GetBuildInfo()
	Line("Statify %s | game %s.%s | %s, data %s | %s", ns.version or "?", tostring(version), tostring(build), D.season, D.build, GetLocale())
	local spec = Game.CurrentSpec()
	Line("Specialization %s, planning for %s%s, level %d", tostring(spec), tostring(ns.spec),
		ns.char == ns.me and "" or " on another character", UnitLevel("player"))
	Performance(Line)
	Line("All stats below: haste/crit/versatility/mastery")

	local per = {}
	for s = 1, 4 do per[s] = ("%.2f"):format(ns.sheet.perPct[s]) end
	Line("Rating for 1%%: %s (expected 44/46/54/46)", table.concat(per, "/"))
	Line("Without rating: haste %.2f, crit %.2f, vers %.2f, mastery %.2f x %.3f, live: %s", ns.sheet.bonus[1], ns.sheet.bonus[2],
		ns.sheet.bonus[3], ns.sheet.bonus[4], ns.sheet.masteryFactor, tostring(ns.sheet.live))

	Line("")
	Line("WORN GEAR")
	local worn, sum, unknown = Game.Worn(ns.me), { 0, 0, 0, 0 }, {}
	local function Add(stats) for s = 1, 4 do sum[s] = sum[s] + stats[s] end end
	for _, slot in ipairs(ns.SLOTS) do
		local item = worn[slot.key]
		if item then
			local def = D.items[item.id]
			local own = def and D.budget[item.ilvl or 0] and Plan.CalcStats(def, item.ilvl)
			Line("%s: %d, level %s, game %s%s, sockets %d, gems %s, enchant %s", slot.name, item.id, tostring(item.ilvl), Stats(item.stats),
				own and ", calculated " .. Stats(own) or "", item.sockets, #item.gems > 0 and table.concat(item.gems, "+") or "-", tostring(item.enchant or "-"))
			if item.stats then Add(item.stats) end
			for _, gem in ipairs(item.gems) do
				if gemStats[gem] then Add(gemStats[gem]) else unknown[#unknown + 1] = "gem " .. gem end
			end
			for s, e in ipairs(D.ringEnchants) do
				for rank = 1, 2 do
					if item.enchant == e.enchants[rank] then sum[s] = sum[s] + e.value[rank] end
				end
			end
		end
	end
	Line("Sum of gear, known gems and ring enchants: %s%s", Stats(sum), #unknown > 0 and " (not counted: " .. table.concat(unknown, ", ") .. ")" or "")
	if Game.StatsAreHidden() then
		Line("Character sheet: hidden by the game right now, try again out of combat")
	else
		local sheet = {}
		for s = 1, 4 do sheet[s] = GetCombatRating(RATING[s]) or 0 end
		Line("Character sheet rating: %s (flask and food included if active)", Stats(sheet))
	end

	Line("")
	Line("SEASON ITEMS")
	local level = ns.settings and ns.settings.level or { track = "Myth", rank = 6 }
	local same, missing = 0, 0
	for _, id in ipairs(D.itemList) do
		local step = Plan.LevelFor(D.items[id], { level = level })
		local stats = Game.LiveStats(id, step, spec or ns.spec)
		if stats and not Game.differences[id .. ":" .. step.bonus] then
			same = same + 1
		elseif not Game.differences[id .. ":" .. step.bonus] then
			missing = missing + 1
		end
	end
	local different = {}
	for _, d in pairs(Game.differences) do different[#different + 1] = d end
	table.sort(different, function(a, b) return a.id < b.id end)
	if Game.SeasonIsLive() then
		Line("%d of %d items match the game, %d differ, %d not loaded yet (or without these stats)", same, #D.itemList, #different, missing)
	else
		Line("%s is not in this game version yet, so its items cannot be compared", D.season)
	end
	for i = 1, math.min(#different, 40) do
		local d = different[i]
		Line("  %d %s: level %s (wanted %d), game %s, calculated %s, %s", d.id, Game.Name(d.id), tostring(d.ilvl), d.wanted,
			Stats(d.game), Stats(d.own), d.used and "game value used" or "ignored")
	end
	return table.concat(out, "\n")
end
