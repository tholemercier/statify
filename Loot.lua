-- Statify - what still has to drop: for every dungeon and raid boss the items of the found
-- combination, which version of them the character has, and what a bonus roll can still give.

local _, ns = ...
local Plan, Game, Characters = ns.Plan, ns.Game, ns.Characters

local Loot = {}
ns.Loot = Loot

-------------------------------------------------------------------------------
-- Levels: what a bonus roll gives, always one track above the normal drop
-------------------------------------------------------------------------------

-- context is the game's own number for this kind of bonus roll.
Loot.LEVELS = {
	mplus = {
		{ key = "high", name = "Key 10 and higher", context = 190, track = "Myth", rank = 1 },
		{ key = "low", name = "Key 2 to 9", context = 189, track = "Hero" },      -- the rank depends on the key
	},
	raid = {
		{ key = "mythic", name = "Mythic", context = 96, difficulty = 16, track = "Myth", rank = 6, late = true },
		{ key = "heroic", name = "Heroic", context = 95, difficulty = 15, track = "Myth", rank = 1 },
		{ key = "normal", name = "Normal", context = 93, difficulty = 14, track = "Hero", rank = 1 },
		{ key = "finder", name = "Raid Finder", context = 94, difficulty = 17, track = "Champion", rank = 1 },
	},
}

local function FindLevel(kind, field, value)
	for _, level in ipairs(Loot.LEVELS[kind]) do
		if level[field] == value then return level end
	end
	return nil
end

function Loot.KeyLevel(level)
	return FindLevel("mplus", "key", level >= 10 and "high" or "low")
end

-- The level looked at last time.
function Loot.UsualLevel(kind)
	return FindLevel(kind, "key", ns.db.lootLevel[kind]) or Loot.LEVELS[kind][kind == "raid" and 2 or 1]
end

-------------------------------------------------------------------------------
-- Places: dungeons and raid bosses
-------------------------------------------------------------------------------

function Loot.PlaceName(place)
	if place.all then return place.kind == "raid" and "All raid bosses" or "All dungeons" end
	if place.boss then return Game.BossName(place.boss, Plan.Season(place.season).encounters[place.boss]) end
	return Loot.InstanceName(place)
end

function Loot.InstanceName(place)
	return Game.PlaceName(place.inst, Plan.Season(place.season).instances[place.inst])
end

local places, together = {}, {}

-- Dungeons by name, then raid bosses in the order of the raid.
function Loot.Places(seasonId)
	if places[seasonId] then return places[seasonId] end
	local season, out = Plan.Season(seasonId), {}
	for id, instance in pairs(season.instances) do
		if instance.kind == "mplus" then
			local place = { key = "i" .. id, kind = "mplus", season = seasonId, inst = id }
			place.order = "1" .. Plan.Simplify(Loot.PlaceName(place))
			out[#out + 1] = place
		end
	end
	for id, encounter in pairs(season.encounters) do
		if season.instances[encounter.inst].kind == "raid" then
			out[#out + 1] = { key = "e" .. id, kind = "raid", season = seasonId, inst = encounter.inst, boss = id,
				order = ("2%06d%03d"):format(encounter.inst, encounter.order or 0) }
		end
	end
	table.sort(out, function(a, b) return a.order < b.order end)
	places[seasonId] = out
	return out
end

-- All dungeons or all raid bosses of a season, as one place.
function Loot.Everywhere(seasonId, kind)
	local key = kind .. seasonId
	together[key] = together[key] or { all = true, kind = kind, season = seasonId }
	return together[key]
end

function Loot.FindPlace(seasonId, key)
	for _, place in ipairs(Loot.Places(seasonId)) do
		if place.key == key then return place end
	end
	return nil
end

-- The newest season this game version has.
function Loot.LiveSeason()
	local build, live = select(4, GetBuildInfo()), 2
	for id, season in pairs(ns.Seasons) do
		if id > live and build >= season.interface then live = id end
	end
	return live
end

local function Search(find)
	local live = Loot.LiveSeason()
	local place = find(live, ns.Seasons[live])
	if place then return place end
	for id, season in pairs(ns.Seasons) do
		place = id ~= live and find(id, season)
		if place then return place end
	end
	return nil
end

function Loot.PlaceOfMap(challengeMap)
	return Search(function(id, season)
		local instance = season.drops.maps[challengeMap or 0]
		return instance and Loot.FindPlace(id, "i" .. instance)
	end)
end

function Loot.PlaceOfFight(encounter)
	return Search(function(id, season)
		local boss = season.drops.fights[encounter or 0]
		return boss and Loot.FindPlace(id, "e" .. boss)
	end)
end

-- chest: the item the game shows with a bonus roll
function Loot.PlaceOfChest(chest)
	if not chest or chest == 0 then return nil end
	return Search(function(id, season)
		for instance, known in pairs(season.drops.chests.dungeon) do
			if known == chest then return Loot.FindPlace(id, "i" .. instance) end
		end
		for boss, known in pairs(season.drops.chests.boss) do
			if known == chest then return Loot.FindPlace(id, "e" .. boss) end
		end
		for key, known in pairs(ns.db.chests) do
			if known == chest then return Loot.FindPlace(id, key) end
		end
	end)
end

-- instance and boss as the Adventure Guide counts them
function Loot.PlaceOfJournal(instance, boss)
	return Search(function(id)
		return Loot.FindPlace(id, "e" .. (boss or 0)) or Loot.FindPlace(id, "i" .. (instance or 0))
	end)
end

local function DropsAt(place, def)
	local season = Plan.Season(place.season)
	if def.special == "tier" then
		local token = place.boss and season.drops.tokens[place.boss]
		return token ~= nil and token.slot == def.slot
	end
	for _, e in ipairs(def.src or {}) do
		if e == place.boss or not place.boss and season.encounters[e].inst == place.inst then return true end
	end
	return false
end

-- The class set token of a raid boss for this character's armor.
local function TokenOf(place)
	local token = place.boss and Plan.Season(place.season).drops.tokens[place.boss]
	return token and token[Characters.ArmorType()]
end

-- The dungeon or raid the character is in, as the Adventure Guide counts it.
function Loot.InstanceHere()
	local _, kind, _, _, _, _, _, map = GetInstanceInfo()
	return (kind == "party" or kind == "raid") and map and C_EncounterJournal.GetInstanceForGameMap(map) or nil
end

-------------------------------------------------------------------------------
-- The list: the items of the combination that was shown last
-------------------------------------------------------------------------------

-- For the character of the main window.
function Loot.SetList(plan)
	local slots = {}
	for key, entry in pairs(plan.slots) do
		if entry.id and (entry.kind == "loot" or entry.kind == "worn") then
			local twins
			-- Trinkets with the same stats still do different things.
			if entry.twins and ns.SLOT[key].kind ~= "TRINKET" then
				twins = {}
				for id in pairs(entry.twins) do twins[#twins + 1] = id end
				table.sort(twins)
			end
			slots[key] = { id = entry.id, twins = twins }
		end
	end
	local setup = ns.Setups.Current()
	ns.char.lists[Characters.Key(ns.season, ns.spec)] = { slots = slots,
		name = setup and not ns.stale and not ns.Setups.IsChanged(setup) and setup.name or nil }
end

-- The combination in the window was just saved under this name.
function Loot.NameList(name)
	local list = ns.char.lists[Characters.Key(ns.season, ns.spec)]
	if list and ns.results and not ns.stale then list.name = name end
end

-- The list of the character being played, like everything below.
function Loot.List(season, spec)
	return ns.me.lists[Characters.Key(season, spec or 0)]
end

-- The specialization whose list counts: the one that gets the loot, otherwise the one being played.
function Loot.SpecFor(season)
	local loot, current = Game.LootSpec(), Game.CurrentSpec()
	return Loot.List(season, loot) and loot or Loot.List(season, current) and current or loot
end

-------------------------------------------------------------------------------
-- Versions of an item
-------------------------------------------------------------------------------

-- A version is { ilvl, best, track, rank, special }: best is the item level it can be upgraded to.
local versions = {}
local function VersionOfBonus(seasonId, bonus)
	local known = versions[seasonId]
	if not known then
		known = {}
		versions[seasonId] = known
		local season = Plan.Season(seasonId)
		for _, track in ipairs(season.tracks) do
			local top = track.levels[#track.levels].ilvl
			for rank, level in ipairs(track.levels) do
				known[level.bonus] = { ilvl = level.ilvl, best = top, track = track.name, rank = rank }
			end
		end
		for track, level in pairs(season.ascended) do
			known[level.bonus] = { ilvl = level.ilvl, best = level.ilvl, track = track, special = "ascended", stone = season.drops.stone }
		end
		local late = season.lateBoss
		if late then known[late.bonus] = { ilvl = late.ilvl, best = late.ilvl, track = "Myth", special = "late" } end
	end
	return known[bonus]
end

local function VersionOf(seasonId, item)
	local found
	for _, bonus in ipairs(item.bonuses) do
		local version = VersionOfBonus(seasonId, bonus)
		if version and (not found or version.ilvl > found.ilvl) then found = version end
	end
	if found then return found end
	local ilvl = Game.ItemLevel(item.link)
	return { ilvl = ilvl, best = ilvl }
end

-- What a bonus roll gives for an item.
local function RollVersion(place, def, level)
	local season = Plan.Season(place.season)
	if level.late and season.lateBoss and Plan.IsLate(def, season) then return VersionOfBonus(place.season, season.lateBoss.bonus) end
	for _, track in ipairs(season.tracks) do
		if track.name == level.track then
			return { ilvl = track.levels[level.rank or 1].ilvl, best = track.levels[#track.levels].ilvl, track = track.name, rank = level.rank }
		end
	end
	return nil
end

function Loot.VersionName(version)
	if version.special == "ascended" then return ("%s + %s (%d)"):format(version.track, Game.Name(version.stone.id, version.stone), version.ilvl) end
	if version.special == "late" then return ("the highest level (%d)"):format(version.ilvl) end
	if version.rank then return ("%s %d/6 (%d)"):format(version.track, version.rank, version.ilvl) end
	if version.track then return ("%s (%d to %d)"):format(version.track, version.ilvl, version.best) end
	return ("item level %d"):format(version.ilvl)
end

local function IsBetter(a, b)
	return a.best > b.best or a.best == b.best and a.ilvl > b.ilvl
end

-- The best version the character has of an item, or of one with the same stats:
-- { version, where, link, set (made into a set piece), twin (the other item) }. In the bank the version is unknown.
local function Owned(place, id, twins, carried)
	local best
	local function Look(wanted, twin)
		for _, item in ipairs(carried) do
			if item.id == wanted or item.base == wanted then
				local version = VersionOf(place.season, item)
				if not best or IsBetter(version, best.version) then
					best = { version = version, where = item.where, link = item.link, set = item.id ~= wanted, twin = twin }
				end
			end
		end
	end
	Look(id)
	for _, twin in ipairs(twins or {}) do Look(twin, twin) end
	if not best and Game.Count(id, true) > 0 then best = { where = "bank" } end
	return best
end

-------------------------------------------------------------------------------
-- Bonus rolls: what the chest of a place can still give
-------------------------------------------------------------------------------

local function PoolKey(place, spec, level)
	return ("%d:%d:%s:%s"):format(place.season, spec, place.key, level.key)
end

function Loot.ChestOf(place)
	local chests = Plan.Season(place.season).drops.chests
	return place.boss and chests.boss[place.boss] or not place.boss and chests.dungeon[place.inst] or ns.db.chests[place.key]
end

-- Everything that can drop at a place for a specialization.
function Loot.Pool(place, spec)
	local season, out = Plan.Season(place.season), {}
	for _, id in ipairs(season.itemList) do
		local def = season.items[id]
		if not def.special and DropsAt(place, def) and Plan.UsableBy(def, spec) then out[#out + 1] = id end
	end
	out[#out + 1] = TokenOf(place)
	return out
end

-- { left = ids, got = ids, other = names we do not know, done = number received, total, time },
-- or nil while the game never showed the chest.
function Loot.Rolls(place, spec, level)
	local pools = ns.me.pools
	local here = pools[PoolKey(place, spec, level)]
	if not here then return nil end
	local season = Plan.Season(place.season)
	local out = { left = {}, got = {}, other = here.other, time = here.time, state = {} }
	for _, id in ipairs(here.left) do
		out.state[id] = "left"
		out.left[#out.left + 1] = id
	end

	local elsewhere = {}
	for _, other in ipairs(Loot.LEVELS[place.kind]) do
		local pool = other ~= level and pools[PoolKey(place, spec, other)]
		for _, id in ipairs(pool and pool.left or {}) do elsewhere[id] = true end
	end
	local log = ns.me.rolled[PoolKey(place, spec, level)] or {}
	local unsure = 0
	for _, id in ipairs(Loot.Pool(place, spec)) do
		-- Some trinkets are never offered to some specializations. One that no chest lists was not received.
		local def = season.items[id]
		local trinket = def and def.slot == "TRINKET"
		if out.state[id] then
			-- still offered
		elseif log[id] or elsewhere[id] or not trinket and #here.other == 0 then
			out.state[id] = "got"
			out.got[#out.got + 1] = id
		elseif not trinket then
			-- One of the names we do not know can be this item.
			unsure = unsure + 1
		end
	end
	out.done = #out.got + math.max(0, unsure - #here.other)
	out.total = #out.left + #out.other + out.done
	return out
end

-- Currency and price of a bonus roll: { id, cost, have, name, icon }
function Loot.Price(seasonId)
	local roll = ns.db.roll[seasonId] or Plan.Season(seasonId).drops.roll
	local have, name, icon = Game.Currency(roll.currency)
	return { id = roll.currency, cost = math.max(1, roll.cost), have = have, name = name or "Nebulous Voidcore", icon = icon }
end

-------------------------------------------------------------------------------
-- Everything about one place
-------------------------------------------------------------------------------

-- Stones that raise a finished piece one more step.
local function StoneFor(season, def, owned)
	local stone, version = season.drops.stone, owned and owned.version
	if not stone or not version or version.special or version.rank ~= 6 or not Plan.TakesVenomstone(def) then return nil end
	local target = season.ascended[version.track]
	return target and { ilvl = target.ilvl, need = stone.count, have = Game.Count(stone.id), name = Game.Name(stone.id, stone) } or nil
end

-- One line per item of the list that drops here:
--   owned   what the character has of it
--   roll    the version a bonus roll gives, better = an improvement
--   offer   "left", "got" or "none" (the chest does not list it), nil = not known
--   useful  a bonus roll here can improve it
function Loot.Rows(place, spec, level, carried, rolls)
	local out, list = {}, Loot.List(place.season, spec)
	if not list then return out end
	local season = Plan.Season(place.season)
	for _, slot in ipairs(ns.SLOTS) do
		local entry = list.slots[slot.key]
		local def = entry and season.items[entry.id]
		if def and DropsAt(place, def) then
			local row = { id = entry.id, def = def, slot = slot }
			row.token = def.special == "tier" and TokenOf(place) or nil
			row.owned = Owned(place, entry.id, entry.twins, carried)
			row.roll = RollVersion(place, def, level)
			row.better = not (row.owned and row.owned.version) or IsBetter(row.roll, row.owned.version)
			row.offer = rolls and (rolls.state[row.token or row.id] or #rolls.other == 0 and "none") or nil
			row.useful = row.better and (row.offer == nil or row.offer == "left")
			row.stone = StoneFor(season, def, row.owned)
			out[#out + 1] = row
		end
	end
	return out
end

-- What the window shows for a place: { place, rows, rolls, count, missing, useful }.
-- count: items of the list   missing: not on the character   useful: a bonus roll can still improve them
function Loot.View(place, spec, level, carried)
	local view = { place = place, rolls = Loot.Rolls(place, spec, level), missing = 0, useful = 0 }
	view.rows = Loot.Rows(place, spec, level, carried, view.rolls)
	view.count = #view.rows
	for _, row in ipairs(view.rows) do
		if not row.owned then view.missing = view.missing + 1 end
		if row.useful then view.useful = view.useful + 1 end
	end
	return view
end

-- The same for all places of a kind together. Every place starts with a row { heading = its own view }.
function Loot.ViewAll(everywhere, spec, level, carried)
	local all = { place = everywhere, rows = {}, count = 0, missing = 0, useful = 0 }
	local seen = {}
	for _, place in ipairs(Loot.Places(everywhere.season)) do
		if place.kind == everywhere.kind then
			local view = Loot.View(place, spec, level, carried)
			all.rows[#all.rows + 1] = { heading = view }
			all.useful = all.useful + view.useful
			for _, row in ipairs(view.rows) do
				all.rows[#all.rows + 1] = row
				-- Two bosses can drop the same item, it still counts once.
				if not seen[row.slot] then
					seen[row.slot] = true
					all.count = all.count + 1
					if not row.owned then all.missing = all.missing + 1 end
				end
			end
		end
	end
	return all
end

-------------------------------------------------------------------------------
-- Asking the game what a chest still offers
-------------------------------------------------------------------------------

local TRIES, PAUSE = 12, 0.5
local queue, reading = {}, false
local failed = {}                    -- chests that showed nothing in this session, by pool key

-- A line of the chest is a dash and the name of an item.
local function ItemOfLine(text)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
		:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h", ""):gsub("|h", "")
	local name = text:match("^%s*%-%s*(.+)$") or text:match("^%s*\226\128[\147\148\162]%s*(.+)$") or text:match("^%s*\194\183%s*(.+)$")
	return name and name:gsub("^%[", ""):gsub("%]?%s*$", "") or nil
end

-- The raw lines of a chest, for reading and for /statify check. nil = nothing readable.
function Loot.ChestLines(chest, level)
	local data = C_TooltipInfo.GetItemByID(chest, nil, level.context)
	if not data or issecretvalue(data) or not data.lines or issecretvalue(data.lines) then return nil end
	local out = {}
	for _, line in ipairs(data.lines) do
		local text = line.leftText
		if text ~= nil then
			if issecretvalue(text) then return nil end
			out[#out + 1] = text
		end
	end
	return out
end

-- { left = ids, other = names }, or nil when the answer is not complete or not for this specialization.
local function ReadChest(job)
	local lines = Loot.ChestLines(job.chest, job.level)
	if not lines then return nil end
	local season = Plan.Season(job.place.season)
	local byName, usable, waiting = {}, {}, false
	for _, id in ipairs(Loot.Pool(job.place, job.spec)) do
		if not Game.LoadedName(id) then waiting = true end
		byName[Plan.Simplify(Game.Name(id, season.items[id]))] = id
		usable[id] = true
	end
	-- Names can still be missing in the first seconds.
	if waiting and job.tries < TRIES - 2 then return nil end
	for _, id in ipairs(season.itemList) do
		local def = season.items[id]
		if not usable[id] and DropsAt(job.place, def) then
			local name = Plan.Simplify(Game.Name(id, def))
			byName[name] = byName[name] or id
		end
	end
	local out, odd = { left = {}, other = {} }, false
	for _, text in ipairs(lines) do
		local name = ItemOfLine(text)
		if name then
			local id = byName[Plan.Simplify(name)]
			if id then out.left[#out.left + 1] = id else out.other[#out.other + 1] = name end
			odd = odd or not usable[id or 0]
		end
	end
	-- An unknown name or an item this specialization cannot use: names are still loading, or the game still
	-- shows the list of another specialization. Only when that stays the same, the game is right.
	if odd and job.tries < TRIES - 2 or #out.left + #out.other == 0 then return nil end
	table.sort(out.left)
	table.sort(out.other)
	return out
end

local function Signature(result)
	return table.concat(result.left, ",") .. "|" .. table.concat(result.other, ",")
end

local function Save(job, result)
	local key = PoolKey(job.place, job.spec, job.level)
	ns.me.pools[key] = { left = result.left, other = result.other, time = time() }
	failed[key] = nil
	-- A finished chest starts over: what is offered again no longer counts as received.
	local log = ns.me.rolled[key]
	if log then
		for _, id in ipairs(result.left) do log[id] = nil end
	end
	ns.LootWindow.Refresh()
end

local function Next()
	local job = queue[1]
	-- Nothing is asked in a fight, and inside a dungeon only what is on screen: the rest is read outside.
	if not job or Game.InFight() or IsInInstance() and not job.urgent then
		reading = false
		if job and Game.InFight() then Game.AfterFight(Loot.Continue) end
		return
	end
	if job.spec ~= Game.LootSpec() then
		table.remove(queue, 1)
		return Next()
	end
	job.tries = job.tries + 1
	local result = ReadChest(job)
	local now = result and Signature(result)
	-- The first answers can be incomplete: only two equal ones in a row count.
	if now and now == job.last then
		table.remove(queue, 1)
		Save(job, result)
	elseif job.tries >= TRIES then
		table.remove(queue, 1)
		job.inside = IsInInstance()
		failed[PoolKey(job.place, job.spec, job.level)] = job
		ns.LootWindow.Refresh()
	end
	job.last = now
	C_Timer.After(PAUSE, Next)
end

function Loot.Continue()
	if not reading and #queue > 0 then
		reading = true
		C_Timer.After(0, Next)
	end
end

-- Reads the chests of a place for the wanted level, and later for the others: they show which items exist at all.
-- first: before everything else, because it is on screen.
function Loot.Read(place, level, first)
	if place.season ~= Loot.LiveSeason() then return end
	local chest, spec = Loot.ChestOf(place), Game.LootSpec()
	if not chest or not spec then return end
	local jobs = {}
	local function Add(wanted)
		for i, job in ipairs(queue) do
			if job.place == place and job.level == wanted and job.spec == spec then
				if not first then return end
				table.remove(queue, i)
				break
			end
		end
		jobs[#jobs + 1] = { place = place, level = wanted, spec = spec, chest = chest, tries = 0, urgent = first, later = wanted ~= level }
	end
	Add(level)
	for _, other in ipairs(Loot.LEVELS[place.kind]) do
		if other ~= level then Add(other) end
	end
	for i, job in ipairs(jobs) do
		local at = first and i or #queue + 1
		-- With many places the wanted level of every one of them comes before all the others.
		while not first and not job.later and at > 1 and queue[at - 1].later and not queue[at - 1].urgent do at = at - 1 end
		table.insert(queue, at, job)
	end
	Loot.Continue()
end

-- What the game did not show inside a dungeon is asked again outside.
local function RetryFailed()
	if IsInInstance() then return end
	for key, job in pairs(failed) do
		if job.inside then
			failed[key] = nil
			job.tries, job.last = 0, nil
			queue[#queue + 1] = job
		end
	end
	Loot.Continue()
	ns.LootWindow.Refresh()
end

-- Is the chest being read, or why not? A key for the texts of the window, or nil.
function Loot.ReadState(place, spec, level)
	if spec ~= Game.LootSpec() then return "spec" end
	for _, job in ipairs(queue) do
		if job.place == place and job.level == level and job.spec == spec then
			return Game.InFight() and "fight" or IsInInstance() and not job.urgent and "inside" or "reading"
		end
	end
	if place.season ~= Loot.LiveSeason() then return "season" end
	if not Loot.ChestOf(place) then return "chest" end
	local job = failed[PoolKey(place, spec, level)]
	return job and (job.inside and "inside" or "failed") or nil
end

-- Does anything on a list drop in this kind of place?
function Loot.HasKind(season, spec, kind)
	local list = Loot.List(season, spec)
	for _, place in ipairs(list and Loot.Places(season) or {}) do
		for _, entry in pairs(place.kind == kind and list.slots or {}) do
			local def = Plan.Season(season).items[entry.id]
			if def and DropsAt(place, def) then return true end
		end
	end
	return false
end

-- Own bonus rolls are noticed when they happen, so asking the game once a day is enough.
local DAY = 20 * 3600
function Loot.IsFresh(place, spec, level)
	local pool = ns.me.pools[PoolKey(place, spec, level)]
	return pool ~= nil and time() - pool.time < DAY
end

-- Reads the chests that matter for the list and are not known yet, of one kind of place or of all.
-- Returns false when there is no list.
function Loot.ReadMissing(kind, level)
	local season, spec = Loot.LiveSeason(), Game.LootSpec()
	local list = spec and Loot.List(season, spec)
	if not list then return false end
	for _, place in ipairs(Loot.Places(season)) do
		if not kind or place.kind == kind then
			local wanted = level or Loot.UsualLevel(place.kind)
			for _, entry in pairs(Loot.IsFresh(place, spec, wanted) and {} or list.slots) do
				local def = Plan.Season(season).items[entry.id]
				if def and DropsAt(place, def) then
					Loot.Read(place, wanted)
					break
				end
			end
		end
	end
	return true
end

-- Now and then outside, because inside a dungeon or raid the game may not show them.
local readAt
local function ReadAll()
	if not IsInInstance() and Loot.ReadMissing() then readAt = time() end
end

-------------------------------------------------------------------------------
-- The end of a run, a killed boss, a bonus roll
-------------------------------------------------------------------------------

local offer                          -- the bonus roll the game offers right now, or offered last
local run                            -- place, level and map of the last run or fight, closed = its window was closed by hand
local hinted = false

-- The window was closed by hand.
function Loot.Closed()
	if run then run.closed = true end
end

local function CurrentMap()
	return (select(8, GetInstanceInfo()))
end

-- Opens the window for a place, or says in the chat why there is nothing to see.
local function Announce(run, level, isOffer)
	local place = run.place
	local spec = Loot.SpecFor(place.season)
	if not spec or not Loot.List(place.season, spec) then
		if not hinted then ns.Print("no list for this specialization yet. Open /statify and press Find the best gear once, then I can tell you what is missing.") end
		hinted = true
		return
	end
	if #Loot.Rows(place, spec, level, Game.Carried()) == 0 then
		-- One line in the chat is enough, and none for raids when the list is about Mythic+ only.
		if not run.told and Loot.HasKind(place.season, spec, place.kind) then ns.Print(("%s: nothing on your list drops here."):format(Loot.PlaceName(place))) end
		run.told = true
	elseif not (isOffer and run.closed) then
		ns.LootWindow.Open(place, spec, level)
	end
end

-- Something just ended here. A window never opens in the middle of a fight.
local function Arrive(place, level, isOffer)
	if not run or run.place ~= place or not isOffer then run = { place = place, level = level, map = CurrentMap() } end
	ns.db.lootLevel[place.kind] = level.key
	local this = run
	if ns.db.alerts[place.kind] then Game.AfterFight(function() Announce(this, level, isOffer) end) end
end

local function RunFinished()
	local info = C_ChallengeMode.GetChallengeCompletionInfo()
	if not info or info.practiceRun then return end
	local place = Loot.PlaceOfMap(info.mapChallengeModeID)
	if place then Arrive(place, Loot.KeyLevel(info.level or 0)) end
end

local function BossKilled(encounter, difficulty)
	local place, level = Loot.PlaceOfFight(encounter), FindLevel("raid", "difficulty", difficulty)
	if place and level then Arrive(place, level) end
end

local function RollOffered(spell, currency, cost, difficulty, chest, context, keyLevel)
	offer = nil
	local instance, boss = GetJournalInfoForSpellConfirmation(spell)
	local place = Loot.PlaceOfChest(chest) or Loot.PlaceOfJournal(instance, boss)
	-- Without any hint it belongs to what just ended here.
	local here = run and run.map == CurrentMap() and run or nil
	if not place and here and (instance or 0) == 0 then place = here.place end
	if not place then return end
	local level = FindLevel(place.kind, "context", context) or FindLevel(place.kind, "difficulty", difficulty)
		or here and here.place == place and here.level
		or place.kind == "mplus" and Loot.KeyLevel(keyLevel or 0) or Loot.UsualLevel(place.kind)
	offer = { place = place, level = level, spec = Game.LootSpec() }
	-- The game knows best: price, currency and chest of the coming season are learned here.
	if currency and currency > 0 then ns.db.roll[place.season] = { currency = currency, cost = cost or 1 } end
	if chest and chest > 0 and not Loot.ChestOf(place) then ns.db.chests[place.key] = chest end
	Arrive(place, level, true)
end

local function RollResult(kind, link, spec)
	if kind ~= "item" or not offer then return end
	local id = link and tonumber(link:match("item:(%d+)"))
	if not id then return end
	local place, level = offer.place, offer.level
	spec = spec and spec > 0 and spec or offer.spec
	local key = PoolKey(place, spec, level)
	ns.me.rolled[key] = ns.me.rolled[key] or {}
	ns.me.rolled[key][id] = time()
	-- Right away from what is known, then again from the game.
	local pool = ns.me.pools[key]
	for i, other in ipairs(pool and pool.left or {}) do
		if other == id then
			table.remove(pool.left, i)
			break
		end
	end
	Game.AfterFight(ns.LootWindow.Refresh)
	C_Timer.After(2, function() Loot.Read(place, level, true) end)
end

local function SpecChanged()
	ns.LootWindow.Refresh()
	-- The game needs a moment before the chests show the other specialization.
	C_Timer.After(1.5, function()
		ns.LootWindow.ReadAgain()
		ReadAll()
	end)
end

-- Only what happens rarely. The windows listen to more while they are open.
local handlers = {
	CHALLENGE_MODE_COMPLETED = function() C_Timer.After(2, RunFinished) end,
	ENCOUNTER_END = function(encounter, _, difficulty, _, success)
		if success == 1 then C_Timer.After(1, function() BossKilled(encounter, difficulty) end) end
	end,
	SPELL_CONFIRMATION_PROMPT = function(spell, effect, _, _, currency, cost, difficulty, chest, context, keyLevel)
		if effect == 1 then RollOffered(spell, currency, cost, difficulty, chest, context, keyLevel) end
	end,
	BONUS_ROLL_RESULT = function(kind, link, _, spec) RollResult(kind, link, spec) end,
	PLAYER_LOOT_SPEC_UPDATED = SpecChanged,
	PLAYER_SPECIALIZATION_CHANGED = function(unit)
		if unit == "player" then SpecChanged() end
	end,
	PLAYER_ENTERING_WORLD = function()
		C_Timer.After(5, function() Game.AfterFight(RetryFailed) end)
		-- After login, and now and then when coming back from somewhere.
		C_Timer.After(20, function()
			if not readAt or time() - readAt > 1800 then Game.AfterFight(ReadAll) end
		end)
	end,
}
local events = CreateFrame("Frame")
for event in pairs(handlers) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, ...)
	if ns.me then handlers[event](...) end
end)

-------------------------------------------------------------------------------
-- /statify check
-------------------------------------------------------------------------------

function Loot.Report()
	local out = {}
	local function Line(...) out[#out + 1] = (...):format(select(2, ...)) end
	local season = Loot.LiveSeason()
	local spec = Loot.SpecFor(season)
	local list, price = Loot.List(season, spec), Loot.Price(season)
	Line("LOOT AND BONUS ROLLS")
	Line("Season %d, loot specialization %s, list of %s: %s", season, tostring(Game.LootSpec()), tostring(spec),
		list and (list.name or "last result") or "none yet")
	Line("%s (%d): %d, one roll costs %d", price.name, price.id, price.have, price.cost)
	local stone = Plan.Season(season).drops.stone
	if stone then Line("%s: %d, with bank %d", Game.Name(stone.id, stone), Game.Count(stone.id), Game.Count(stone.id, true)) end
	local keys = {}
	for key in pairs(ns.me.pools) do keys[#keys + 1] = key end
	table.sort(keys)
	Line("Chests read so far: %d", #keys)
	for _, key in ipairs(keys) do
		local pool = ns.me.pools[key]
		Line("  %s: %d left%s, %s", key, #pool.left, #pool.other > 0 and " and unknown: " .. table.concat(pool.other, "; ") or "",
			date("%Y-%m-%d %H:%M", pool.time))
		-- What counts as received, to compare with the bonus rolls really made.
		local id, who, where, level = key:match("^(%d+):(%d+):(%w+):(%w+)$")
		local place = id and ns.Seasons[tonumber(id)] and Loot.FindPlace(tonumber(id), where)
		local rolls = place and Loot.Rolls(place, tonumber(who), FindLevel(place.kind, "key", level) or Loot.LEVELS[place.kind][1])
		if rolls and #rolls.got > 0 then
			local names = {}
			for i, got in ipairs(rolls.got) do names[i] = Game.Name(got, Plan.Season(place.season).items[got]) end
			Line("    received in %s: %s", Loot.PlaceName(place), table.concat(names, "; "))
		end
	end
	-- One chest exactly as the game shows it.
	local place = spec and Loot.Places(season)[1]
	local level = place and Loot.UsualLevel(place.kind)
	local chest = place and Loot.ChestOf(place)
	if chest then
		Line("Chest %d of %s, %s, as the game shows it:", chest, Loot.PlaceName(place), level.name)
		local lines = Loot.ChestLines(chest, level)
		for _, text in ipairs(lines or { "nothing" }) do Line("  %s", (text:gsub("|", "||"):gsub("\n", " / "))) end
		if not lines then Line("  (not readable right now)") end
	end
	return table.concat(out, "\n")
end
