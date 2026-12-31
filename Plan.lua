-- Statify - planning rules.
-- Turns the choices made in the window into a problem for the search engine and reads
-- the answer back. Game functions are only reached through ns.Game, when it exists.

local _, ns = ...

-- The data of the chosen season. Always the same table, Plan.UseSeason fills it.
local D = {}
ns.Data = D

local Plan = {}
ns.Plan = Plan

local floor, max, min, huge = math.floor, math.max, math.min, math.huge

ns.HASTE, ns.CRIT, ns.VERS, ns.MASTERY = 1, 2, 3, 4
ns.STAT_NAME = { "Haste", "Crit", "Versatility", "Mastery" }
ns.STAT_SHORT = { "Haste", "Crit", "Vers", "Mastery" }
ns.STAT_COLOR = { "ffe6cc5a", "ffe8695f", "ff66c2a5", "ffa58be0" }

-- The rows of the window, in display order.
ns.SLOTS = {
	{ key = "HEAD", name = "Head", kind = "HEAD", inv = 1, tier = true },
	{ key = "NECK", name = "Neck", kind = "NECK", inv = 2 },
	{ key = "SHOULDER", name = "Shoulders", kind = "SHOULDER", inv = 3, tier = true },
	{ key = "BACK", name = "Back", kind = "BACK", inv = 15 },
	{ key = "CHEST", name = "Chest", kind = "CHEST", inv = 5, tier = true },
	{ key = "WRIST", name = "Wrists", kind = "WRIST", inv = 9 },
	{ key = "HANDS", name = "Hands", kind = "HANDS", inv = 10, tier = true },
	{ key = "WAIST", name = "Waist", kind = "WAIST", inv = 6 },
	{ key = "LEGS", name = "Legs", kind = "LEGS", inv = 7, tier = true },
	{ key = "FEET", name = "Feet", kind = "FEET", inv = 8 },
	{ key = "FINGER1", name = "Ring 1", kind = "FINGER", inv = 11, pair = "FINGER2" },
	{ key = "FINGER2", name = "Ring 2", kind = "FINGER", inv = 12, pair = "FINGER1" },
	{ key = "TRINKET1", name = "Trinket 1", kind = "TRINKET", inv = 13, pair = "TRINKET2" },
	{ key = "TRINKET2", name = "Trinket 2", kind = "TRINKET", inv = 14, pair = "TRINKET1" },
	{ key = "MAINHAND", name = "Main hand", kind = "MAINHAND", inv = 16 },
	{ key = "OFFHAND", name = "Off hand", kind = "OFFHAND", inv = 17 },
}
ns.SLOT = {}
for _, slot in ipairs(ns.SLOTS) do ns.SLOT[slot.key] = slot end

-- Specializations that fight with two one-handed weapons.
local DUAL = { [72] = true, [251] = true, [255] = true, [259] = true, [260] = true, [261] = true, [263] = true,
	[268] = true, [269] = true, [577] = true, [581] = true, [1480] = true }
local TITANS_GRIP = 72

ns.SETUPS = {
	SHIELD = { name = "One-hand + shield", main = { ONEHAND = true, MAINHAND = true }, off = { SHIELD = true } },
	HOLD = { name = "One-hand + off-hand", main = { ONEHAND = true, MAINHAND = true }, off = { HOLDABLE = true } },
	DUAL = { name = "Dual wield", main = { ONEHAND = true, MAINHAND = true }, off = { ONEHAND = true, OFFWEAPON = true } },
	TWOHAND = { name = "Two-hand", main = { TWOHAND = true, RANGED = true } },
	DUAL2H = { name = "Two two-handers", main = { TWOHAND = true }, off = { TWOHAND = true } },
}
ns.SETUP_ORDER = { "TWOHAND", "DUAL2H", "SHIELD", "HOLD", "DUAL" }

-------------------------------------------------------------------------------
-- Item data
-------------------------------------------------------------------------------

function Plan.Def(id)
	return D.items[id] or D.crafted[id]
end

-- A sorted list of ids, so the same choices always give the same answer.
local function Ids(items)
	local out = {}
	for id in pairs(items) do out[#out + 1] = id end
	table.sort(out)
	return out
end

-- A coming season is only known in English at first.
local function CompleteNames(list)
	for _, def in pairs(list) do def.fr = def.fr or def.en end
end

local haystack = {}

-- The data of any season, without choosing it.
function Plan.Season(id)
	local season = ns.Seasons[id]
	if not season.itemList then
		season.itemList, season.craftedList = Ids(season.items), Ids(season.crafted)
		CompleteNames(season.items)
		CompleteNames(season.encounters)
		CompleteNames(season.instances)
	end
	return season
end

function Plan.UseSeason(id)
	local season = Plan.Season(id)
	for key in pairs(D) do D[key] = nil end
	for key, value in pairs(season) do D[key] = value end
	ns.season = id
	haystack = {}
end
Plan.UseSeason(2)

local specLookup = {}
function Plan.UsableBy(def, spec)
	local set = specLookup[def.specs]
	if not set then
		set = {}
		for _, id in ipairs(def.specs) do set[id] = true end
		specLookup[def.specs] = set
	end
	return set[spec] or false
end

-- "mplus", "raid", "world", "tier", "fabled" or "crafted" (an item can have more than one source)
function Plan.Sources(def)
	local out = {}
	if def.crafted then
		out.crafted = true
	elseif def.special == "tier" or def.special == "fabled" then
		out[def.special] = true
	else
		for _, e in ipairs(def.src) do
			out[D.instances[D.encounters[e].inst].kind] = true
		end
	end
	return out
end

-- Drops at the highest level on Mythic: loot of the last bosses and very rare items.
-- season is only needed when it is not the chosen one.
function Plan.IsLate(def, season)
	if def.late then return true end
	for _, e in ipairs(def.src or {}) do
		if (season or D).encounters[e].late then return true end
	end
	return false
end

-------------------------------------------------------------------------------
-- Ratings
-------------------------------------------------------------------------------

local function Rating(def, share, ilvl)
	local b = D.budget[ilvl]
	if not b or share <= 0 then return 0 end
	local mult = D.jewelry[def.slot] and b[6] or b[5]
	return floor(share * b[D.slotColumn[def.slot]] * 0.0001 * mult + 0.5)
end

-- Stats of a dropped item at an item level, calculated the way the game does it.
function Plan.CalcStats(def, ilvl)
	local s = def.stats
	return { Rating(def, s[1], ilvl), Rating(def, s[2], ilvl), Rating(def, s[3], ilvl), Rating(def, s[4], ilvl) }
end

-- Stats of a crafted item once its free stats are chosen.
function Plan.CraftedStats(def, ilvl, stat1, stat2)
	local out = Plan.CalcStats(def, ilvl)
	if def.free then
		local value = Rating(def, def.freeAlloc, ilvl)
		if stat1 then out[stat1] = out[stat1] + value end
		if def.free > 1 and stat2 then out[stat2] = out[stat2] + value end
	end
	return out
end

-------------------------------------------------------------------------------
-- Percentages
-------------------------------------------------------------------------------

-- What the character has without any rating. Replaced by live values in the game.
--   haste: other haste effects in percent, multiplied with the rating part
--   crit, vers: added on top
--   mastery: base points, then everything is multiplied by the specialization's factor
ns.sheet = { perPct = { D.ratingPerPct[1], D.ratingPerPct[2], D.ratingPerPct[3], D.ratingPerPct[4] },
	bonus = { 0, 5, 0, 8 }, masteryFactor = 1, live = false }

-- Rating -> percent from rating alone, with diminishing returns.
function Plan.RatingPart(stat, rating)
	local left, out = rating / ns.sheet.perPct[stat], 0
	for i, band in ipairs(D.dr) do
		local part = i == #D.dr and left or min(left, band[1])
		out = out + part * band[2]
		left = left - part
		if left <= 0 then break end
	end
	return out
end

local function UndoRatingPart(stat, pct)
	local left, raw = pct, 0
	for i, band in ipairs(D.dr) do
		local worth = band[1] * band[2]
		if left <= worth or i == #D.dr then
			raw = raw + left / band[2]
			break
		end
		raw, left = raw + band[1], left - worth
	end
	return raw * ns.sheet.perPct[stat]
end

-- Rating -> what the character sheet shows.
function Plan.ToPercent(stat, rating)
	local part, bonus = Plan.RatingPart(stat, rating), ns.sheet.bonus[stat]
	if stat == 1 then
		return ((1 + part / 100) * (1 + bonus / 100) - 1) * 100
	elseif stat == 4 then
		return (part + bonus) * ns.sheet.masteryFactor
	end
	return part + bonus
end

-- What the character sheet should show -> rating needed.
function Plan.ToRating(stat, pct)
	local bonus = ns.sheet.bonus[stat]
	local part
	if stat == 1 then
		part = ((1 + pct / 100) / (1 + bonus / 100) - 1) * 100
	elseif stat == 4 then
		part = pct / ns.sheet.masteryFactor - bonus
	else
		part = pct - bonus
	end
	if part <= 0 then return 0 end
	return UndoRatingPart(stat, part)
end

local function Round(x, step)
	return floor(x / step + 0.5) * step
end

-- What someone typed -> number and unit. "30%", "30", "27,5", "1200" and "1 200" all work:
-- small numbers are taken as percent, big ones as rating.
function Plan.ParseValue(text, unit)
	text = (text or ""):gsub("\194\160", ""):gsub("\226\128\175", ""):gsub("%s", ""):gsub(",", ".")
	local isPercent = text:find("%%") ~= nil
	local value = tonumber((text:gsub("%%", "")))
	if not value or value < 0 or value > 99999 then return nil end
	if isPercent then
		if value > 150 then return nil end
		return Round(value, 0.1), "pct"
	end
	if value > 100 then return floor(value + 0.5), "rating" end
	if value > 0 and value <= 60 then return Round(value, 0.1), "pct" end
	return Round(value, unit == "pct" and 0.1 or 1), unit or "rating"
end

-- Switches a rule between rating and percent and converts its values.
function Plan.SetUnit(rule, stat, unit)
	if rule.unit == unit then return end
	rule.unit = unit
	if unit == "pct" then
		rule.min = rule.min and Round(Plan.ToPercent(stat, rule.min), 0.1)
		rule.max = rule.max and Round(Plan.ToPercent(stat, rule.max), 0.1)
	else
		rule.min = rule.min and math.ceil(Plan.ToRating(stat, rule.min) - 0.001)
		rule.max = rule.max and floor(Plan.ToRating(stat, rule.max) + 0.001)
	end
end

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------

function Plan.Defaults(spec)
	local s = {
		order = { 1, 2, 3, 4 },
		rules = { { kind = "max", unit = "rating" }, { kind = "max", unit = "rating" },
			{ kind = "max", unit = "rating" }, { kind = "max", unit = "rating" } },
		sources = { mplus = true, raid = true },
		level = { track = "Myth", rank = 6 },
		lateBoss = true,
		venomstones = false,
		flask = { stat = 0, rank = 2 },
		food = "none",
		oil = 0,
		enchant = { mode = "auto", rank = 2 },
		gems = { unique = 1, uniqueRank = 2, added = 3, rank = 2 },
		locks = {},
		excluded = {},
	}
	if spec == 65 then
		-- Holy Paladin: at least 1200 haste and not more than needed, around 1000 versatility,
		-- then as much crit as possible and as little mastery as possible.
		s.order = { 1, 3, 2, 4 }
		s.rules[1] = { kind = "hold", min = 1200, unit = "rating" }
		s.rules[3] = { kind = "around", min = 1000, unit = "rating" }
		s.rules[2] = { kind = "max", unit = "rating" }
		s.rules[4] = { kind = "avoid", unit = "rating" }
		s.flask = { stat = 3, rank = 2 }
	end
	return s
end

-- Saved settings can be older than the item data: whatever no longer exists goes back to
-- the default instead of breaking the window.
function Plan.Repair(settings, spec)
	local defaults = Plan.Defaults(spec)
	local gems = settings.gems
	if gems.unique ~= 0 and not D.uniqueGems[gems.unique] then gems.unique = defaults.gems.unique end
	gems.added = max(0, min(#D.addSockets, gems.added))
	local seen = {}
	for i = 1, 4 do
		local stat = settings.order[i]
		if type(stat) ~= "number" or stat < 1 or stat > 4 or seen[stat] then
			settings.order = defaults.order
			break
		end
		seen[stat] = true
	end
	for stat = 1, 4 do
		if not ns.RULE[settings.rules[stat].kind] then settings.rules[stat] = defaults.rules[stat] end
	end
	local track = Plan.Track(settings.level.track)
	if not track or not track.levels[settings.level.rank] then settings.level = defaults.level end
	if settings.food == "feast" and not D.food.seasonFeast then settings.food = "highest" end
	for key, lock in pairs(settings.locks) do
		local level = lock.type == "loot" and lock.level
		local levelGone = level and not level.special and not (Plan.Track(level.track) and Plan.Track(level.track).levels[level.rank])
			or level and level.special == "ascended" and not D.ascended[level.track]
			or level and level.special == "late" and not D.lateBoss
		local itemGone = (lock.type == "loot" and not D.items[lock.id]) or (lock.type == "crafted" and not D.crafted[lock.id])
		local def = not itemGone and (lock.type == "loot" or lock.type == "crafted") and Plan.Def(lock.id)
		local wrongSlot = def and ns.SLOT[key] and not Plan.KindsForSlot(key, settings, spec)[def.slot]
		if not ns.SLOT[key] or itemGone or levelGone or wrongSlot then settings.locks[key] = nil end
	end
	for id in pairs(settings.excluded) do
		if not D.items[id] then settings.excluded[id] = nil end
	end
end

ns.RULES = {
	{ kind = "max", name = "As much as possible" },
	{ kind = "atleast", name = "At least, more is better", fields = 1 },
	{ kind = "hold", name = "At least, then stop", fields = 1 },
	{ kind = "between", name = "Between", fields = 2 },
	{ kind = "around", name = "Around (more or less)", fields = 1 },
	{ kind = "atmost", name = "No more than", fields = 1 },
	{ kind = "avoid", name = "As little as possible" },
}

-- Chooses a rule and gives it sensible starting values.
function Plan.SetRule(rule, kind)
	rule.kind = kind
	local fields = ns.RULE[kind].fields or 0
	local pct = rule.unit == "pct"
	if fields >= 1 and not rule.min then rule.min = pct and 25 or 1000 end
	if fields >= 2 and not (rule.max and rule.max >= rule.min) then rule.max = rule.min + (pct and 5 or 200) end
end
ns.RULE = {}
for _, r in ipairs(ns.RULES) do ns.RULE[r.kind] = r end

-- The rules with every value as rating, ready for the search engine.
function Plan.RatingRules(settings)
	local out = {}
	for stat = 1, 4 do
		local rule = settings.rules[stat] or { kind = "max" }
		local lo, hi = rule.min, rule.max
		if rule.unit == "pct" then
			lo = lo and math.ceil(Plan.ToRating(stat, lo) - 0.001)
			hi = hi and floor(Plan.ToRating(stat, hi) + 0.001)
		end
		if rule.kind == "atmost" then hi = lo or hi end
		if rule.kind == "between" and lo and hi and hi < lo then lo, hi = hi, lo end
		out[stat] = { kind = rule.kind, min = lo or 0, max = hi }
		if rule.kind == "between" and not hi then out[stat].kind = "atleast" end
	end
	return out
end

-------------------------------------------------------------------------------
-- Levels
-------------------------------------------------------------------------------

function Plan.Track(name)
	for _, t in ipairs(D.tracks) do
		if t.name == name then return t end
	end
end

-- Slots that take an Ascendant Venomstone: weapons, off hands, trinkets and necklaces.
local VENOM_SLOTS = { NECK = true, TRINKET = true, ONEHAND = true, MAINHAND = true, OFFWEAPON = true,
	TWOHAND = true, RANGED = true, SHIELD = true, HOLDABLE = true }

function Plan.TakesVenomstone(def)
	return VENOM_SLOTS[def.slot] or false
end

-- { ilvl, bonus } of a dropped item for the chosen gear level
function Plan.LevelFor(def, settings, override)
	if def.special == "fabled" then return { ilvl = D.fabled.ilvl, bonus = D.fabled.bonus } end
	local level = override or settings.level
	if level.special == "ascended" then
		local a = D.ascended[level.track]
		return { ilvl = a.ilvl, bonus = a.bonus }
	elseif level.special == "late" and D.lateBoss then
		return { ilvl = D.lateBoss.ilvl, bonus = D.lateBoss.bonus }
	end
	if not override and level.rank == 6 then
		if D.lateBoss and settings.lateBoss and level.track == "Myth" and Plan.IsLate(def) then
			return { ilvl = D.lateBoss.ilvl, bonus = D.lateBoss.bonus }
		end
		local ascended = settings.venomstones and D.ascended[level.track]
		if ascended and Plan.TakesVenomstone(def) then return { ilvl = ascended.ilvl, bonus = ascended.bonus } end
	end
	local step = Plan.Track(level.track).levels[level.rank]
	return { ilvl = step.ilvl, bonus = step.bonus }
end

-- Names in the language of the game: of an item that is not gear, of a dungeon or raid, of a boss.
local function ItemName(def)
	return ns.Game and ns.Game.Name(def.id, def) or def.en
end

local function PlaceName(id)
	local def = D.instances[id]
	return ns.Game and ns.Game.PlaceName(id, def) or def.en
end

local function BossName(id)
	local def = D.encounters[id]
	return ns.Game and ns.Game.BossName(id, def) or def.en
end

function Plan.LevelName(level)
	if level.special == "ascended" then return ("%s + %s (%d)"):format(level.track, ItemName(D.drops.stone), D.ascended[level.track].ilvl) end
	if level.special == "late" then return ("Highest Mythic drop (%d)"):format(D.lateBoss.ilvl) end
	return ("%s %d/6 (%d)"):format(level.track, level.rank, Plan.Track(level.track).levels[level.rank].ilvl)
end

-- Item level of a crafted item: the crest follows the chosen gear level.
function Plan.CraftLevel(settings, lock)
	local crest = lock.crest or settings.level.track
	local ilvl = D.craft.base[crest] + D.craft.ranks[lock.rank or 5]
	if lock.venom and D.craft.venomstone and D.craft.crestBonus[crest] then ilvl = ilvl + D.craft.venomstone.add end
	return ilvl, crest
end

-------------------------------------------------------------------------------
-- Candidates
-------------------------------------------------------------------------------

-- Live stats from the game when they are loaded, otherwise our own calculation.
local function StatsOf(id, def, level, spec)
	local live = ns.Game and ns.Game.LiveStats and ns.Game.LiveStats(id, level, spec)
	return live or Plan.CalcStats(def, level.ilvl)
end

function Plan.LootEntry(id, settings, spec, override)
	local def = Plan.Def(id)
	local level = Plan.LevelFor(def, settings, override)
	return { kind = "loot", id = id, ilvl = level.ilvl, bonus = level.bonus, level = override, stats = StatsOf(id, def, level, spec) }
end

local PAIRS = { { 1, 2 }, { 1, 3 }, { 1, 4 }, { 2, 3 }, { 2, 4 }, { 3, 4 } }

-- One entry, or several when the stats are left to the search.
function Plan.CraftedEntries(lock, settings)
	local def = D.crafted[lock.id]
	local ilvl, crest = Plan.CraftLevel(settings, lock)
	local function Make(a, b)
		return { kind = "crafted", id = lock.id, ilvl = ilvl, crest = crest, rank = lock.rank or 5, venom = lock.venom,
			stat1 = a, stat2 = b, stats = Plan.CraftedStats(def, ilvl, a, b) }
	end
	if not def.free then return { Make() } end
	local out = {}
	if def.free == 1 then
		if lock.stat1 then return { Make(lock.stat1) } end
		for a = 1, 4 do out[a] = Make(a) end
		return out
	end
	for _, p in ipairs(PAIRS) do
		local a, b = p[1], p[2]
		local fits = true
		if lock.stat1 and lock.stat1 ~= a and lock.stat1 ~= b then fits = false end
		if lock.stat2 and lock.stat2 ~= a and lock.stat2 ~= b then fits = false end
		if fits then out[#out + 1] = Make(a, b) end
	end
	return out
end

-- Everything a locked slot can be: normally one entry.
function Plan.LockEntries(lock, settings, spec)
	if lock.type == "empty" then
		return { { kind = "empty", stats = { 0, 0, 0, 0 } } }
	elseif lock.type == "worn" then
		return { { kind = "worn", id = lock.id, link = lock.link, ilvl = lock.ilvl, stats = lock.stats or { 0, 0, 0, 0 }, slotKind = lock.slotKind,
			sockets = lock.sockets, shared = lock.shared } }
	elseif lock.type == "crafted" and D.crafted[lock.id] then
		return Plan.CraftedEntries(lock, settings)
	elseif D.items[lock.id] then
		return { Plan.LootEntry(lock.id, settings, spec, lock.level) }
	end
	return nil
end

function Plan.IsAllowed(def, id, settings)
	if def.special or settings.excluded[id] then return false end
	local src = Plan.Sources(def)
	return (settings.sources.mplus and src.mplus) or (settings.sources.raid and src.raid) or false
end

-- All items the search may use for a kind of slot.
function Plan.Candidates(kinds, settings, spec)
	local out = {}
	for _, id in ipairs(D.itemList) do
		local def = D.items[id]
		if kinds[def.slot] and Plan.UsableBy(def, spec) and Plan.IsAllowed(def, id, settings) then
			out[#out + 1] = Plan.LootEntry(id, settings, spec)
		end
	end
	return out
end

-------------------------------------------------------------------------------
-- Sockets
-------------------------------------------------------------------------------

-- Sockets an item has by itself. For worn items the game knows it, with everything that was added.
local function Sockets(entry)
	if not entry.id then return 0 end
	if not entry.sockets then
		local def = Plan.Def(entry.id)
		entry.sockets = entry.link and ns.Game and ns.Game.Sockets(entry.link)
			or D.moreSockets[entry.id] or D.sockets[entry.slotKind or def and def.slot] or 0
	end
	return entry.sockets
end

local function LockedEntry(key, settings, spec)
	local lock = settings.locks[key]
	local entries = lock and Plan.LockEntries(lock, settings, spec)
	return entries and entries[1]
end

-- The slots that get a new socket, as many as wanted. A chosen item that already has one there is one of them.
-- without: slots that stay empty because nothing was found for them.
function Plan.NewSockets(settings, spec, without)
	local out, open, left = {}, {}, settings.gems.added
	for _, key in ipairs(D.addSockets) do
		local entry = LockedEntry(key, settings, spec)
		if entry and Sockets(entry) > 0 then
			left = left - 1
		elseif (not entry or entry.id) and not (without and without[key]) then
			open[#open + 1] = key
		end
	end
	for i = 1, min(left, #open) do out[i] = open[i] end
	return out
end

-- How many stat gems there is room for. A necklace with two sockets brings one more.
function Plan.StatGems(settings, spec)
	local total = #Plan.NewSockets(settings, spec)
	for _, slot in ipairs(ns.SLOTS) do
		local entry = LockedEntry(slot.key, settings, spec)
		total = total + (entry and Sockets(entry) or not entry and D.sockets[slot.kind] or 0)
	end
	return max(0, total - (settings.gems.unique > 0 and 1 or 0))
end

-------------------------------------------------------------------------------
-- Weapons
-------------------------------------------------------------------------------

function Plan.WeaponSetups(spec)
	local has = {}
	for _, id in ipairs(D.itemList) do
		local def = D.items[id]
		if not def.special and Plan.UsableBy(def, spec) then has[def.slot] = true end
	end
	for _, id in ipairs(D.craftedList) do
		local def = D.crafted[id]
		if Plan.UsableBy(def, spec) then has[def.slot] = true end
	end
	local one = has.ONEHAND or has.MAINHAND
	local out = {}
	for _, key in ipairs(ns.SETUP_ORDER) do
		if (key == "TWOHAND" and (has.TWOHAND or has.RANGED) and spec ~= TITANS_GRIP)
			or (key == "DUAL2H" and has.TWOHAND and spec == TITANS_GRIP)
			or (key == "SHIELD" and one and has.SHIELD)
			or (key == "HOLD" and one and has.HOLDABLE)
			or (key == "DUAL" and one and DUAL[spec]) then
			out[#out + 1] = key
		end
	end
	return out
end

local function KindOfLock(lock)
	if not lock then return nil end
	if lock.type == "worn" then return lock.slotKind end
	local def = lock.id and Plan.Def(lock.id)
	return def and def.slot
end

local function FitsSetup(settings, key)
	local setup, locks = ns.SETUPS[key], settings.locks
	local main, off = KindOfLock(locks.MAINHAND), KindOfLock(locks.OFFHAND)
	if main and not setup.main[main] then return false end
	if off and not (setup.off and setup.off[off]) then return false end
	return true
end

-- The setup used for the search. A chosen weapon wins over the menu.
function Plan.Setup(settings, spec)
	local available = Plan.WeaponSetups(spec)
	local ok = {}
	for _, key in ipairs(available) do ok[key] = true end
	local wanted = settings.weapon
	if not (wanted and ok[wanted]) then wanted = ok.SHIELD and "SHIELD" or ok.HOLD and "HOLD" or available[1] end

	if wanted and not FitsSetup(settings, wanted) then
		for _, key in ipairs(available) do
			if FitsSetup(settings, key) then return key end
		end
	end
	return wanted
end

-- Can the chosen main hand and off hand be worn together?
function Plan.WeaponsFit(settings, spec)
	for _, key in ipairs(Plan.WeaponSetups(spec)) do
		if FitsSetup(settings, key) then return true end
	end
	return false
end

-- Drops chosen weapons that do not belong to a weapon setup.
function Plan.ClearMisfits(settings, setupKey)
	local setup, locks = ns.SETUPS[setupKey], settings.locks
	local main, off = KindOfLock(locks.MAINHAND), KindOfLock(locks.OFFHAND)
	if main and not setup.main[main] then locks.MAINHAND = nil end
	if locks.OFFHAND and (not setup.off or off and not setup.off[off]) then locks.OFFHAND = nil end
end

-- What can go into a slot row, for the item list.
function Plan.KindsForSlot(key, settings, spec)
	if key == "MAINHAND" or key == "OFFHAND" then
		local kinds = {}
		for _, setup in ipairs(Plan.WeaponSetups(spec)) do
			for kind in pairs(ns.SETUPS[setup][key == "MAINHAND" and "main" or "off"] or {}) do kinds[kind] = true end
		end
		return kinds
	end
	return { [ns.SLOT[key].kind] = true }
end

-------------------------------------------------------------------------------
-- Building the problem
-------------------------------------------------------------------------------

local function Option(picks, ...)
	local o = { 0, 0, 0, 0, picks = picks }
	for i = 1, select("#", ...) do
		local e = select(i, ...)
		if e then
			for s = 1, 4 do o[s] = o[s] + e.stats[s] end
		end
	end
	return o
end

-- An option with one more socket than the others becomes one option for every gem in it.
local function WithGems(options, least, gems)
	local out = {}
	for _, o in ipairs(options) do
		if o.sockets > least then
			for _, g in ipairs(gems) do
				out[#out + 1] = { o[1] + g.stats[1], o[2] + g.stats[2], o[3] + g.stats[3], o[4] + g.stats[4], picks = o.picks, gem = g }
			end
		else
			out[#out + 1] = o
		end
	end
	return out
end

function Plan.Build(settings, spec)
	local problem = { base = { 0, 0, 0, 0 }, groups = {}, rules = Plan.RatingRules(settings), order = settings.order }
	local info = { missing = {}, newSockets = {}, rings = {} }
	local base, groups, locks = problem.base, problem.groups, settings.locks

	local function EntriesFor(key, kinds)
		local lock = locks[key]
		local list = lock and Plan.LockEntries(lock, settings, spec)
		if list and #list > 0 then return list, true end
		list = Plan.Candidates(kinds, settings, spec)
		if #list == 0 then
			info.missing[#info.missing + 1] = key
			return { { kind = "empty", stats = { 0, 0, 0, 0 } } }, false
		end
		return list, false
	end

	-- Single slots
	for _, slot in ipairs(ns.SLOTS) do
		if not slot.pair and slot.key ~= "MAINHAND" and slot.key ~= "OFFHAND" then
			local options = {}
			for _, e in ipairs((EntriesFor(slot.key, { [slot.kind] = true }))) do
				options[#options + 1] = Option({ [slot.key] = e }, e)
			end
			groups[#groups + 1] = { key = slot.key, options = options }
		end
	end

	-- Rings and trinkets: every pair of two different items
	for _, pair in ipairs({ { "FINGER1", "FINGER2", "FINGER" }, { "TRINKET1", "TRINKET2", "TRINKET" } }) do
		local kinds = { [pair[3]] = true }
		local list1, lock1 = EntriesFor(pair[1], kinds)
		local list2, lock2 = EntriesFor(pair[2], kinds)
		local options, both = {}, not lock1 and not lock2
		for i, a in ipairs(list1) do
			for j, b in ipairs(list2) do
				if (not both or j > i) and (a.id == nil or a.id ~= b.id) then
					options[#options + 1] = Option({ [pair[1]] = a, [pair[2]] = b }, a, b)
				end
			end
		end
		if #options == 0 then
			-- Only one usable item, or the same item chosen twice: keep the first.
			local none = { kind = "empty", stats = { 0, 0, 0, 0 } }
			for _, a in ipairs(list1) do options[#options + 1] = Option({ [pair[1]] = a, [pair[2]] = none }, a) end
			info.missing[#info.missing + 1] = pair[2]
		end
		groups[#groups + 1] = { key = pair[1], options = options }
	end

	-- Weapons
	local setupKey = Plan.Setup(settings, spec)
	info.setup = setupKey
	local setup = ns.SETUPS[setupKey]
	if setup then
		local list1, lock1 = EntriesFor("MAINHAND", setup.main)
		local options = {}
		if setup.off then
			local list2, lock2 = EntriesFor("OFFHAND", setup.off)
			local same = (setupKey == "DUAL" or setupKey == "DUAL2H") and not lock1 and not lock2
			for i, a in ipairs(list1) do
				for j, b in ipairs(list2) do
					local swapped = same and b.id and a.id and j < i and Plan.Def(a.id).slot == Plan.Def(b.id).slot
					if not swapped then options[#options + 1] = Option({ MAINHAND = a, OFFHAND = b }, a, b) end
				end
			end
		else
			for _, a in ipairs(list1) do options[#options + 1] = Option({ MAINHAND = a }, a) end
		end
		groups[#groups + 1] = { key = "WEAPONS", options = options }
	end

	local gone = {}
	for _, key in ipairs(info.missing) do gone[key] = true end

	-- Sockets that every choice has are filled one by one, the first of them with the unique gem.
	local gems, sockets = D.gems[settings.gems.rank], 0
	for _, group in ipairs(groups) do
		local least = huge
		for _, o in ipairs(group.options) do
			o.sockets = 0
			for _, entry in pairs(o.picks) do o.sockets = o.sockets + Sockets(entry) end
			least = min(least, o.sockets)
		end
		sockets = sockets + least
		group.options = WithGems(group.options, least, gems)
	end
	for _, key in ipairs(Plan.NewSockets(settings, spec, gone)) do
		info.newSockets[key] = true
		sockets = sockets + 1
	end
	for n = 1, sockets - (settings.gems.unique > 0 and 1 or 0) do
		local options = {}
		for i, g in ipairs(gems) do
			options[i] = { g.stats[1], g.stats[2], g.stats[3], g.stats[4], gem = g }
		end
		groups[#groups + 1] = { key = "GEM" .. n, options = options, small = true }
	end

	-- Ring enchants
	for _, key in ipairs({ "FINGER1", "FINGER2" }) do
		if not gone[key] and not (locks[key] and locks[key].type == "empty") then info.rings[#info.rings + 1] = key end
	end
	local en, rings = settings.enchant, #info.rings
	if en.mode == "auto" and rings > 0 then
		local options = {}
		local function Add(...)
			local o = { 0, 0, 0, 0, enchants = { ... } }
			for _, s in ipairs(o.enchants) do o[s] = o[s] + D.ringEnchants[s].value[en.rank] end
			options[#options + 1] = o
		end
		for a = 1, 4 do
			if rings == 1 then Add(a) end
			for b = a, rings == 2 and 4 or 0 do Add(a, b) end
		end
		groups[#groups + 1] = { key = "ENCHANTS", options = options, small = true }
	elseif type(en.mode) == "number" then
		info.enchants = {}
		for i = 1, rings do info.enchants[i] = en.mode end
		base[en.mode] = base[en.mode] + rings * D.ringEnchants[en.mode].value[en.rank]
	end

	-- Flask
	local flask = settings.flask
	if flask.stat == "auto" then
		local options = {}
		for s = 1, 4 do
			local o = { 0, 0, 0, 0, flask = s }
			o[s] = D.flasks[s].value[flask.rank]
			options[s] = o
		end
		groups[#groups + 1] = { key = "FLASK", options = options, small = true }
	elseif type(flask.stat) == "number" and flask.stat > 0 then
		base[flask.stat] = base[flask.stat] + D.flasks[flask.stat].value[flask.rank]
		info.flask = flask.stat
	end

	-- Weapon oil
	if settings.oil and settings.oil > 0 then
		local o = D.oil.stats[settings.oil]
		for s = 1, 4 do base[s] = base[s] + o[s] end
	end

	-- Food
	local food = settings.food
	if food == "highest" then
		problem.highest = D.food.highest
	elseif food == "feast" then
		problem.highest = D.food.seasonFeast
	elseif type(food) == "number" then
		if food < 10 then
			base[food] = base[food] + D.food.single
		else
			local a, b = floor(food / 10), food % 10
			base[a] = base[a] + D.food.double
			base[b] = base[b] + D.food.double
		end
	end

	return problem, info
end

-------------------------------------------------------------------------------
-- Reading the answer
-------------------------------------------------------------------------------

-- The enchant and the gems a worn item has right now.
local function Fitted(entry)
	local enchant, a, b, c, d = (entry and entry.link or ""):match("item:%d+:(%d*):(%d*):(%d*):(%d*):(%d*)")
	return tonumber(enchant), { tonumber(a), tonumber(b), tonumber(c), tonumber(d) }
end

local function Single(stat, value)
	local stats = { 0, 0, 0, 0 }
	stats[stat] = value
	return stats
end

-- Lists what goes on every item: gems in their sockets, an enchant on each ring, oil on the weapon.
-- out.onItem[slot key] = { { id, def, rank, stats, primary = amount, new = true for a socket to add }, ... }
local function FitItems(out, info, settings)
	out.onItem = {}
	local function Put(key, id, def, rank, stats, primary, new)
		out.onItem[key] = out.onItem[key] or {}
		table.insert(out.onItem[key], { id = id, def = def, rank = rank, stats = stats, primary = primary, new = new })
	end

	local left, byId, rest = {}, {}, {}
	for _, g in ipairs(out.gems) do left[g.gem], byId[g.gem.id] = g.count, g.gem end
	local unique = D.uniqueGems[settings.gems.unique]
	local sockets, special = {}, nil
	for _, slot in ipairs(ns.SLOTS) do
		local entry = out.slots[slot.key]
		local own = entry and Sockets(entry) or 0
		local _, has = Fitted(entry)
		for i = 1, own + (info.newSockets[slot.key] and 1 or 0) do
			local socket = { slot = slot, new = i > own or nil }
			sockets[#sockets + 1] = socket
			-- What is already in the right place stays there.
			local gem = byId[has[i] or 0]
			if unique and not special and (has[i] == unique.items[1] or has[i] == unique.items[2]) then
				special = socket
			elseif gem and left[gem] > 0 then
				socket.gem, left[gem] = gem, left[gem] - 1
			end
		end
	end
	if unique and not special then
		-- Necklace or ring first: their sockets are there in every plan.
		for _, socket in ipairs(sockets) do
			if not socket.gem and (not special or D.sockets[socket.slot.kind] and not D.sockets[special.slot.kind]) then special = socket end
		end
	end
	for _, g in ipairs(out.gems) do
		for _ = 1, left[g.gem] do rest[#rest + 1] = g.gem end
	end
	for _, socket in ipairs(sockets) do
		local key, rank = socket.slot.key, settings.gems.rank
		local gem = socket ~= special and (socket.gem or table.remove(rest, 1))
		if gem then
			Put(key, gem.id, gem, rank, gem.stats, nil, socket.new)
		elseif socket == special then
			rank = settings.gems.uniqueRank
			Put(key, unique.items[rank], unique, rank, { 0, 0, 0, 0 }, unique.value[rank], socket.new)
		end
	end

	if out.enchants then
		local a, b, rank = out.enchants[1], out.enchants[2], settings.enchant.rank
		local one, two = info.rings[1], info.rings[2]
		local function Has(key, stat) return Fitted(out.slots[key]) == D.ringEnchants[stat].enchants[rank] end
		if b and a ~= b and (Has(one, b) or Has(two, a)) then a, b = b, a end
		for i, stat in ipairs({ a, b }) do
			local enchant = D.ringEnchants[stat]
			Put(info.rings[i], enchant.items[rank], enchant, rank, Single(stat, enchant.value[rank]))
		end
	end
	if settings.oil > 0 then Put("MAINHAND", D.oil.items[settings.oil], D.oil, settings.oil, D.oil.stats[settings.oil]) end
end

function Plan.Read(result, info, settings)
	local out = { totals = result.totals, score = result.score, fed = result.fed, slots = {}, gems = {},
		enchants = info.enchants, flask = info.flask, setup = info.setup, missing = info.missing }
	local counts = {}
	local parts = { gear = { 0, 0, 0, 0 }, gems = { 0, 0, 0, 0 }, enchants = { 0, 0, 0, 0 } }
	out.parts = parts
	local function Add(part, stats)
		for s = 1, 4 do part[s] = part[s] + stats[s] end
	end
	for key, option in pairs(result.picks) do
		if option.picks then
			for slot, entry in pairs(option.picks) do
				out.slots[slot] = entry
				Add(parts.gear, entry.stats)
			end
			-- Other items with exactly the same stats. In a pair (rings, trinkets, weapons)
			-- this only holds when the other half of the pair stays the same.
			for _, twin in ipairs(option.twins or {}) do
				local slot, changes = nil, 0
				for key, entry in pairs(option.picks) do
					if twin.picks[key].id ~= entry.id then slot, changes = key, changes + 1 end
				end
				if changes == 1 and twin.picks[slot].id and twin.gem == option.gem then
					local entry = option.picks[slot]
					entry.twins = entry.twins or {}
					entry.twins[twin.picks[slot].id] = true
				end
			end
		elseif option.enchants then
			out.enchants = option.enchants
		elseif option.flask then
			out.flask = option.flask
		end
		if option.gem then
			counts[option.gem] = (counts[option.gem] or 0) + 1
			Add(parts.gems, option.gem.stats)
		end
	end
	for _, g in ipairs(D.gems[settings.gems.rank]) do
		if counts[g] then out.gems[#out.gems + 1] = { gem = g, count = counts[g] } end
	end

	for _, s in ipairs(out.enchants or {}) do parts.enchants[s] = parts.enchants[s] + D.ringEnchants[s].value[settings.enchant.rank] end
	FitItems(out, info, settings)
	-- Flask, food and oil: what is left.
	parts.consumables = {}
	for s = 1, 4 do
		parts.consumables[s] = out.totals[s] - parts.gear[s] - parts.gems[s] - parts.enchants[s]
	end

	-- Set bonus: every dropped piece in these five slots can become a set piece, Fabled ones cannot.
	local free = 0
	for _, slot in ipairs(ns.SLOTS) do
		local e = out.slots[slot.key]
		local def = slot.tier and e and e.id and Plan.Def(e.id)
		if slot.tier and e and e.id and not (def and (def.crafted or def.special == "fabled")) then free = free + 1 end
	end
	out.tierSlots = free
	return out
end

-- The last raid bosses, whose Mythic loot is the best: "A and B"
function Plan.LateBosses()
	local out = {}
	for id, boss in pairs(D.encounters) do
		if boss.late then out[#out + 1] = { place = boss.inst, order = boss.order, name = BossName(id) } end
	end
	table.sort(out, function(a, b)
		if a.place ~= b.place then return a.place < b.place end
		return a.order < b.order
	end)
	for i, boss in ipairs(out) do out[i] = boss.name end
	return table.concat(out, " and ")
end

-- Where an item comes from: "Dungeon - Boss, ..."
function Plan.SourceText(id)
	local def = Plan.Def(id)
	if not def then return "" end
	if def.crafted then return "Crafted" end
	if def.special == "tier" then return "Class set (raid token)" end
	if def.special == "fabled" then return ("Fabled, costs %d x %s"):format(D.fabled.price, ItemName(D.fabled.ember)) end
	local seen, parts = {}, {}
	for _, e in ipairs(def.src) do
		local enc = D.encounters[e]
		if not seen[enc.inst] then
			seen[enc.inst] = true
			parts[#parts + 1] = PlaceName(enc.inst) .. " - " .. BossName(e)
		end
	end
	return table.concat(parts, ", ")
end

-- The short version for the result list: the dungeon, or the boss in a raid.
function Plan.SourceShort(entry)
	if entry.kind == "worn" then return entry.shared and "From the shared setup" or ns.char == ns.me and "You wear this" or "Worn by this character" end
	local def = Plan.Def(entry.id)
	if not def then return "" end
	if def.crafted then return "Crafted" end
	if def.special == "tier" then return "Class set token" end
	if def.special == "fabled" then return "Fabled" end
	local boss = def.src[1]
	local inst = D.encounters[boss].inst
	local text = D.instances[inst].kind == "mplus" and PlaceName(inst) or BossName(boss)
	return #def.src > 1 and text .. " +" or text
end

-- Short sentences about a finished plan: { text, "good" | "bad" | "info" }
function Plan.Messages(plan, settings)
	local out, rules = {}, Plan.RatingRules(settings)
	local allGood, anyTarget = true, false
	for _, stat in ipairs(settings.order) do
		local state = ns.Solver.Check(rules[stat], plan.totals[stat])
		local name, have, rule = ns.STAT_NAME[stat], plan.totals[stat], rules[stat]
		if state then anyTarget = true end
		if state == "low" then
			allGood = false
			out[#out + 1] = { ("%s stays at %d, %d below your target of %d."):format(name, have, rule.min - have, rule.min), "bad" }
		elseif state == "high" then
			allGood = false
			local top = rule.kind == "around" and rule.min or rule.max
			out[#out + 1] = { ("%s ends up at %d, %d above your target of %d."):format(name, have, have - top, top), "bad" }
		end
	end
	if anyTarget and allGood then
		out[#out + 1] = { "All your targets are reached.", "good" }
	elseif anyTarget then
		out[#out + 1] = { "This is the closest combination for these choices. A lower target, another source or a chosen item can help.", "info" }
	end
	if #plan.missing > 0 then
		local names = {}
		for _, key in ipairs(plan.missing) do names[#names + 1] = ns.SLOT[key].name end
		out[#out + 1] = { "Nothing found for: " .. table.concat(names, ", ") .. ".", "bad" }
	end
	local limited = 0
	for _, e in pairs(plan.slots) do
		local def = e.kind == "crafted" and D.crafted[e.id]
		if def and def.limit == "embellished" then limited = limited + 1 end
	end
	if limited > 2 then
		out[#out + 1] = { "You chose more than two embellished crafted items, the game allows two.", "bad" }
	end
	if plan.tierSlots < 4 then
		out[#out + 1] = { ("Set bonus: only %d of these pieces can become set pieces, the full bonus needs 4."):format(plan.tierSlots), "info" }
	end
	if D.notice then out[#out + 1] = { D.notice, "info" } end
	if not (settings.locks.TRINKET1 and settings.locks.TRINKET2) then
		out[#out + 1] = { "Trinkets are compared by their stats only: click one to choose it yourself.", "info" }
	end
	return out
end

-------------------------------------------------------------------------------
-- Finding items by name
-------------------------------------------------------------------------------

local PLAIN = {}
for plain, list in pairs({
	a = "\195\160 \195\161 \195\162 \195\163 \195\164 \195\165 \195\128 \195\129 \195\130 \195\131 \195\132",
	c = "\195\167 \195\135",
	e = "\195\168 \195\169 \195\170 \195\171 \195\136 \195\137 \195\138 \195\139",
	i = "\195\172 \195\173 \195\174 \195\175 \195\140 \195\141 \195\142 \195\143",
	n = "\195\177 \195\145",
	o = "\195\178 \195\179 \195\180 \195\181 \195\182 \195\146 \195\147 \195\148 \195\149 \195\150",
	u = "\195\185 \195\186 \195\187 \195\188 \195\153 \195\154 \195\155 \195\156",
	oe = "\197\147 \197\146", ae = "\195\166 \195\134", ss = "\195\159",
}) do
	for char in list:gmatch("%S+") do PLAIN[char] = plain end
end

-- Lower case, no accents, plain apostrophes: "Épaulières" and "epaulieres" are the same.
function Plan.Simplify(text)
	text = text:gsub("[\195\197][\128-\191]", PLAIN):gsub("\226\128\153", "'"):gsub("\194\160", " ")
	return text:lower()
end

local function SearchText(id, def)
	local text = haystack[id]
	if not text then
		local words = { def.en, def.fr }
		for _, e in ipairs(def.src or {}) do
			local enc = D.encounters[e]
			local inst = D.instances[enc.inst]
			words[#words + 1] = table.concat({ enc.en, enc.fr, BossName(e), inst.en, inst.fr, PlaceName(enc.inst) }, " ")
		end
		if def.crafted then words[#words + 1] = "crafted craft artisanat" end
		if def.special == "fabled" then words[#words + 1] = "fabled" end
		text = Plan.Simplify(table.concat(words, " "))
		haystack[id] = text
	end
	local live = ns.Game and ns.Game.LoadedName and ns.Game.LoadedName(id)
	if live and live ~= def.en and live ~= def.fr then text = text .. " " .. Plan.Simplify(live) end
	return text
end

-- Items for a slot row. filter: "all", "mplus", "raid", "crafted" or "other".
-- Every word that was typed has to appear in the name, the boss or the place.
function Plan.FindItems(text, kinds, filter, spec)
	local words = {}
	for word in Plan.Simplify(text or ""):gmatch("%S+") do words[#words + 1] = word end
	local function Collect(anySpec)
		local out = {}
		local function Try(id, def)
			if not kinds[def.slot] then return end
			local usable = Plan.UsableBy(def, spec)
			if not usable and not anySpec then return end
			local src = Plan.Sources(def)
			if filter == "other" then
				if not (src.world or src.tier or src.fabled) then return end
			elseif filter and filter ~= "all" and not src[filter] then
				return
			end
			local hay = SearchText(id, def)
			for _, word in ipairs(words) do
				if not hay:find(word, 1, true) then return end
			end
			out[#out + 1] = { id = id, def = def, usable = usable }
		end
		for _, id in ipairs(D.itemList) do Try(id, D.items[id]) end
		for _, id in ipairs(D.craftedList) do Try(id, D.crafted[id]) end
		return out
	end
	local list = Collect(false)
	if #list == 0 and #words > 0 then list = Collect(true) end
	return list
end
