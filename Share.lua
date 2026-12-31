-- Statify - a setup as one line of text, to keep it somewhere or to give it to someone.
-- Imported text can come from anywhere: every value is read one by one and checked.

local _, ns = ...
local Plan = ns.Plan

local Share = {}
ns.Share = Share

local floor = math.floor
local VERSION = 1

-------------------------------------------------------------------------------
-- Plain text <-> letters that survive every chat
-------------------------------------------------------------------------------

local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local VALUE = {}
for i = 1, 64 do VALUE[DIGITS:byte(i)] = i - 1 end

local function Pack(text)
	local out = {}
	for i = 1, #text, 3 do
		local a, b, c = text:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		for k = 1, c and 4 or b and 3 or 2 do
			local digit = floor(n / 64 ^ (4 - k)) % 64 + 1
			out[#out + 1] = DIGITS:sub(digit, digit)
		end
	end
	return table.concat(out)
end

local function Unpack(text)
	local out = {}
	for i = 1, #text, 4 do
		local n, count = 0, 0
		for k = 0, 3 do
			local value = VALUE[text:byte(i + k) or 0]
			if value then count = count + 1 end
			n = n * 64 + (value or 0)
		end
		for k = 1, count - 1 do out[#out + 1] = string.char(floor(n / 256 ^ (3 - k)) % 256) end
	end
	return table.concat(out)
end

-- Notices a text that was cut off or changed.
local function Checksum(text)
	local a, b = 1, 0
	for i = 1, #text do
		a = (a + text:byte(i)) % 65521
		b = (b + a) % 65521
	end
	return ("%04x%04x"):format(b, a)
end

-------------------------------------------------------------------------------
-- Writing
-------------------------------------------------------------------------------

-- Only what makes the item: no enchant, no gems, and nothing about who made it.
local KEEP = { [29] = true, [30] = true, [64] = true }     -- the chosen stats, and the item a set piece was made from
local function ShortLink(link)
	local parts = {}
	for part in ((link:match("item:([%-%d:]+)") or "") .. ":"):gmatch("(.-):") do parts[#parts + 1] = part end
	if not tonumber(parts[1]) then return "" end
	local bonus = tonumber(parts[13]) or 0
	local out = { "item", parts[1], "", "", "", "", "", "", "", parts[9] or "", parts[10] or "", "", parts[12] or "", bonus > 0 and bonus or "" }
	for i = 14, 13 + bonus do out[#out + 1] = parts[i] or "" end
	local more = {}
	for i = 15 + bonus, 14 + bonus + 2 * (tonumber(parts[14 + bonus]) or 0), 2 do
		if KEEP[tonumber(parts[i])] and parts[i + 1] then
			more[#more + 1] = parts[i]
			more[#more + 1] = parts[i + 1]
		end
	end
	if #more > 0 then
		out[#out + 1] = #more / 2
		for _, part in ipairs(more) do out[#out + 1] = part end
	end
	return (table.concat(out, ":"):gsub(":+$", ""))
end

local function LockText(lock)
	if lock.type == "loot" then
		local level = lock.level
		return table.concat({ "loot", lock.id, level and level.track or "", level and (level.special or level.rank) or "" }, ",")
	elseif lock.type == "crafted" then
		return table.concat({ "crafted", lock.id, lock.rank or 5, lock.venom and 1 or 0, lock.crest or "", lock.stat1 or 0, lock.stat2 or 0 }, ",")
	elseif lock.type == "worn" then
		return table.concat({ "worn", lock.id, lock.ilvl or 0, table.concat(lock.stats or { 0, 0, 0, 0 }, "/"), lock.slotKind or "",
			ShortLink(lock.link), lock.sockets }, ",")
	end
	return "empty"
end

-- All choices as text. The same choices always give the same text, so two setups can be compared.
function Share.Text(settings)
	local out = {}
	local function Add(key, ...) out[#out + 1] = key .. "=" .. table.concat({ ... }, ",") end
	Add("o", table.concat(settings.order))
	for stat = 1, 4 do
		local rule = settings.rules[stat]
		local fields = ns.RULE[rule.kind].fields or 0
		local low, high = rule.min, rule.max
		-- A range typed the wrong way round means the same for the search.
		if fields >= 2 and low and high and high < low then low, high = high, low end
		Add("r" .. stat, rule.kind, fields >= 1 and low or "", fields >= 2 and high or "", rule.unit)
	end
	Add("l", settings.level.track, settings.level.rank)
	Add("f", (settings.sources.mplus and "M" or "") .. (settings.sources.raid and "R" or "")
		.. (settings.lateBoss and "L" or "") .. (settings.venomstones and "V" or ""))
	Add("k", settings.flask.stat, settings.flask.rank)
	Add("d", settings.food)
	Add("w", settings.oil)
	Add("e", settings.enchant.mode, settings.enchant.rank)
	Add("j", settings.gems.added, settings.gems.rank, settings.gems.unique, settings.gems.uniqueRank)
	if settings.weapon then Add("h", settings.weapon) end
	for _, slot in ipairs(ns.SLOTS) do
		local lock = settings.locks[slot.key]
		if lock then Add(slot.key, LockText(lock)) end
	end
	local refused = {}
	for id in pairs(settings.excluded) do refused[#refused + 1] = id end
	table.sort(refused)
	if #refused > 0 then Add("x", unpack(refused)) end
	return table.concat(out, ";")
end

-- A name without line breaks, colors or links, and not too long.
function Share.CleanName(name)
	name = (name or ""):gsub("[%c|]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	if #name > 48 then
		local nextByte = name:byte(49)
		name = name:sub(1, 48)
		-- Not in the middle of a letter with an accent.
		if nextByte >= 128 and nextByte < 192 then name = name:gsub("[\192-\255][\128-\191]*$", "") end
	end
	return name
end

-- setup: { name, spec, season, settings, totals }
function Share.Write(setup)
	local text = ("s=%d;y=%d;%s"):format(setup.spec, setup.season, Share.Text(setup.settings))
	if setup.totals then text = text .. ";t=" .. table.concat(setup.totals, "/") end
	-- The name comes last because it can contain anything.
	text = text .. ";n=" .. Share.CleanName(setup.name)
	return ("Statify%d:%s"):format(VERSION, Pack(Checksum(text) .. text))
end

-------------------------------------------------------------------------------
-- Reading
-------------------------------------------------------------------------------

local function Split(text, separator)
	local out = {}
	for part in (text .. separator):gmatch("(.-)" .. separator) do out[#out + 1] = part end
	return out
end

local function Whole(text, low, high)
	local value = tonumber(text or "")
	if value and value >= low and value <= high and value == floor(value) then return value end
	return nil
end

local function OneOf(text, ...)
	for i = 1, select("#", ...) do
		if text == select(i, ...) then return text end
	end
	return nil
end

local function Four(text, high)
	local parts = Split(text or "", "/")
	local out = {}
	for i = 1, 4 do
		out[i] = Whole(parts[i], 0, high)
		if not out[i] then return nil end
	end
	return out
end

local function Track(text) return OneOf(text, "Champion", "Hero", "Myth") end

local WORN_KIND = {}
for _, slot in ipairs(ns.SLOTS) do WORN_KIND[slot.kind] = true end
for _, setup in pairs(ns.SETUPS) do
	for kind in pairs(setup.main) do WORN_KIND[kind] = true end
	for kind in pairs(setup.off or {}) do WORN_KIND[kind] = true end
end

local function ReadLock(text)
	local f = Split(text, ",")
	if f[1] == "empty" then return { type = "empty" } end
	local id = Whole(f[2], 1, 9999999)
	if not id then return nil end
	if f[1] == "loot" then
		local level
		if (f[3] or "") ~= "" then
			level = { track = Track(f[3]), special = OneOf(f[4], "ascended", "late"), rank = Whole(f[4], 1, 6) }
			if not level.track or not (level.special or level.rank) then return nil end
		end
		return { type = "loot", id = id, level = level }
	elseif f[1] == "crafted" then
		local stat1, stat2 = Whole(f[6], 1, 4), Whole(f[7], 1, 4)
		if stat1 == stat2 then stat2 = nil end
		return { type = "crafted", id = id, rank = Whole(f[3], 1, 5) or 5, venom = f[4] == "1" or nil, crest = Track(f[5]), stat1 = stat1, stat2 = stat2 }
	elseif f[1] == "worn" then
		local ilvl, stats = Whole(f[3], 0, 2000), Four(f[4], 9999)
		local link = f[6] and #f[6] < 400 and f[6]:match("^item:[%-%d:]+$")
		if ilvl and stats and WORN_KIND[f[5]] and link and tonumber(link:match("^item:(%d+)")) == id then
			return { type = "worn", id = id, ilvl = ilvl, stats = stats, slotKind = f[5], link = link, sockets = Whole(f[7], 0, 4) }
		end
	end
	return nil
end

local function ReadRule(text)
	local f = Split(text or "", ",")
	local rule = { kind = f[1], unit = OneOf(f[4], "rating", "pct") }
	if not ns.RULE[rule.kind or ""] or not rule.unit then return nil end
	local function Value(part)
		local value = tonumber(part)
		return value and value >= 0 and value <= 99999 and value or nil
	end
	rule.min, rule.max = Value(f[2]), Value(f[3])
	Plan.SetRule(rule, rule.kind)
	return rule
end

local FOODS = { none = true, highest = true, feast = true }
for a = 1, 4 do
	FOODS[tostring(a)] = true
	for b = a + 1, 4 do FOODS[tostring(a * 10 + b)] = true end
end

local function ReadSettings(f, spec)
	local settings = Plan.Defaults(spec)
	local order = {}
	for digit in (f.o or ""):gmatch("%d") do order[#order + 1] = tonumber(digit) end
	if #order ~= 4 then return nil end
	settings.order = order                 -- Plan.Repair looks for doubles
	for stat = 1, 4 do
		settings.rules[stat] = ReadRule(f["r" .. stat])
		if not settings.rules[stat] then return nil end
	end
	local track, rank = (f.l or ""):match("^(%a+),(%d)$")
	settings.level = { track = Track(track) or "Myth", rank = Whole(rank, 1, 6) or 6 }
	local flags = f.f or ""
	settings.sources = { mplus = flags:find("M") ~= nil, raid = flags:find("R") ~= nil }
	settings.lateBoss, settings.venomstones = flags:find("L") ~= nil, flags:find("V") ~= nil

	local flask, enchant, gems = Split(f.k or "", ","), Split(f.e or "", ","), Split(f.j or "", ",")
	settings.flask = { stat = OneOf(flask[1], "auto") or Whole(flask[1], 0, 4) or 0, rank = Whole(flask[2], 1, 2) or 2 }
	settings.enchant = { mode = OneOf(enchant[1], "auto", "none") or Whole(enchant[1], 1, 4) or "auto", rank = Whole(enchant[2], 1, 2) or 2 }
	settings.gems = { added = Whole(gems[1], 0, 9) or 0, rank = Whole(gems[2], 1, 2) or 2,
		unique = Whole(gems[3], 0, 99) or 1, uniqueRank = Whole(gems[4], 1, 2) or 2 }
	settings.food = FOODS[f.d or ""] and (tonumber(f.d) or f.d) or "none"
	settings.oil = Whole(f.w, 0, 2) or 0
	settings.weapon = ns.SETUPS[f.h or ""] and f.h or nil

	for _, slot in ipairs(ns.SLOTS) do
		if f[slot.key] then settings.locks[slot.key] = ReadLock(f[slot.key]) end
	end
	for _, part in ipairs(Split(f.x or "", ",")) do
		local id = Whole(part, 1, 9999999)
		if id then settings.excluded[id] = true end
	end
	return settings
end

-- Returns a setup, or nil and the reason. The settings still need Plan.Repair in their season.
function Share.Read(text)
	local version, rest = (text or ""):match("Statify(%d+):(.*)$")
	if not version then return nil, "This is not a Statify text. It starts with Statify1:" end
	if tonumber(version) > VERSION then return nil, "This text was made with a newer version of Statify." end
	-- Line breaks can be anywhere in it, and other words can follow: takes part after part until it is complete.
	local packed, plain, parts = "", nil, 0
	for part in rest:gmatch("%S+") do
		packed, parts = packed .. part:match("^[%w+/]*"), parts + 1
		local try = Unpack(packed)
		if #try > 8 and Checksum(try:sub(9)) == try:sub(1, 8) then
			plain = try:sub(9)
			break
		end
		if part:find("[^%w+/]") or parts > 200 then break end
	end
	if not plain then return nil, "This text is not complete. Copy it again, from the start to the end." end
	local body, name = plain:match("^(.-);n=(.*)$")
	local fields = {}
	for _, part in ipairs(Split(body or plain, ";")) do
		local key, value = part:match("^(%w+)=(.*)$")
		if key then fields[key] = value end
	end
	local spec, season = Whole(fields.s, 1, 99999), Whole(fields.y, 1, 99)
	if not spec or not season then return nil, "This text cannot be read." end
	if not ns.Seasons[season] then return nil, "This setup is for a season your version of Statify does not have." end
	local settings = ReadSettings(fields, spec)
	if not settings then return nil, "This text cannot be read." end
	return { name = Share.CleanName(name), spec = spec, season = season, settings = settings, totals = fields.t and Four(fields.t, 99999) }
end
