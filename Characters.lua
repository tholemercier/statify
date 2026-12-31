-- Statify - the classes, and your characters. A character joins the list when it logs in for the first time.

local _, ns = ...
local Game = ns.Game

local Characters = {}
ns.Characters = Characters

-------------------------------------------------------------------------------
-- Classes and specializations, always with their English names
-------------------------------------------------------------------------------

-- In the order of the game's own class numbers.   armor: 1 cloth, 2 leather, 3 mail, 4 plate
local CLASSES = {
	{ file = "WARRIOR", name = "Warrior", armor = 4, { id = 71, name = "Arms" }, { id = 72, name = "Fury" }, { id = 73, name = "Protection" } },
	{ file = "PALADIN", name = "Paladin", armor = 4, { id = 65, name = "Holy" }, { id = 66, name = "Protection" }, { id = 70, name = "Retribution" } },
	{ file = "HUNTER", name = "Hunter", armor = 3, { id = 253, name = "Beast Mastery" }, { id = 254, name = "Marksmanship" }, { id = 255, name = "Survival" } },
	{ file = "ROGUE", name = "Rogue", armor = 2, { id = 259, name = "Assassination" }, { id = 260, name = "Outlaw" }, { id = 261, name = "Subtlety" } },
	{ file = "PRIEST", name = "Priest", armor = 1, { id = 256, name = "Discipline" }, { id = 257, name = "Holy" }, { id = 258, name = "Shadow" } },
	{ file = "DEATHKNIGHT", name = "Death Knight", armor = 4, { id = 250, name = "Blood" }, { id = 251, name = "Frost" }, { id = 252, name = "Unholy" } },
	{ file = "SHAMAN", name = "Shaman", armor = 3, { id = 262, name = "Elemental" }, { id = 263, name = "Enhancement" }, { id = 264, name = "Restoration" } },
	{ file = "MAGE", name = "Mage", armor = 1, { id = 62, name = "Arcane" }, { id = 63, name = "Fire" }, { id = 64, name = "Frost" } },
	{ file = "WARLOCK", name = "Warlock", armor = 1, { id = 265, name = "Affliction" }, { id = 266, name = "Demonology" }, { id = 267, name = "Destruction" } },
	{ file = "MONK", name = "Monk", armor = 2, { id = 268, name = "Brewmaster" }, { id = 270, name = "Mistweaver" }, { id = 269, name = "Windwalker" } },
	{ file = "DRUID", name = "Druid", armor = 2, { id = 102, name = "Balance" }, { id = 103, name = "Feral" }, { id = 104, name = "Guardian" }, { id = 105, name = "Restoration" } },
	{ file = "DEMONHUNTER", name = "Demon Hunter", armor = 2, { id = 577, name = "Havoc" }, { id = 581, name = "Vengeance" }, { id = 1480, name = "Devourer" } },
	{ file = "EVOKER", name = "Evoker", armor = 3, { id = 1467, name = "Devastation" }, { id = 1468, name = "Preservation" }, { id = 1473, name = "Augmentation" } },
}

local specs = {}
for class, data in ipairs(CLASSES) do
	for _, spec in ipairs(data) do specs[spec.id] = { name = spec.name, class = class } end
end

-- { id, name } of every specialization of a class
function Characters.Specs(class)
	return CLASSES[class] or {}
end

function Characters.SpecName(spec)
	return specs[spec] and specs[spec].name or "?"
end

-- The number of the class a specialization belongs to, or nil.
function Characters.ClassOf(spec)
	return specs[spec] and specs[spec].class
end

function Characters.ClassName(class)
	return CLASSES[class] and CLASSES[class].name or "?"
end

-- Class sets have one version for every kind of armor.
function Characters.ArmorType()
	local class = CLASSES[ns.me.class]
	return class and class.armor
end

-------------------------------------------------------------------------------
-- The characters
--   ns.me    the one being played: loot, bonus rolls and /statify check are always about it
--   ns.char  the one the window plans for, at the start the same one
-------------------------------------------------------------------------------

-- What every character keeps for itself, everything else is shared. The keys are "season:specialization".
--   settings  what was set in the window       sheets   percentages without any rating, by specialization
--   current   name of the loaded setup         unsaved  settings that were replaced by loading one
--   lists     the combination shown last       pools, rolled  what bonus roll chests can still give, and gave
-- Next to them: name, realm, class, and spec and worn as they were when it was played last.
local OWN = { "settings", "sheets", "current", "unsaved", "lists", "pools", "rolled" }

function Characters.Key(season, spec)
	return season .. ":" .. spec
end

-- Adds the character that just logged in, or finds it again.
function Characters.LogIn()
	local all = ns.db.characters
	local name, realm, class = Game.Me()
	local key = name .. "-" .. realm
	local me = all[key] or {}
	me.key, me.name, me.realm, me.class = key, name, realm, class
	all[key] = me
	for id, char in pairs(all) do
		for _, part in ipairs(OWN) do char[part] = char[part] or {} end
		-- The special classes of some limited events have no gear data.
		if not CLASSES[char.class] then all[id] = nil end
	end
	ns.me, ns.char = me, me
end

-- Keeps what can only be read while the character is played.
function Characters.Remember()
	local spec, worn = Game.CurrentSpec(), Game.Worn(ns.me)
	ns.me.spec = spec or ns.me.spec
	if next(worn) then ns.me.worn = worn end
	if spec then ns.me.sheets[spec] = Game.ReadSheet() or ns.me.sheets[spec] end
end

-- The specialization to start with: the one played now or last, otherwise the first of the class.
-- nil for the special classes of some limited events.
function Characters.StartSpec(char)
	local first = Characters.Specs(char.class)[1]
	return char == ns.me and Game.CurrentSpec() or char.spec or first and first.id
end

-- The character being played first, then the others by name.
function Characters.List()
	local out = {}
	for _, char in pairs(ns.db.characters) do out[#out + 1] = char end
	table.sort(out, function(a, b)
		if a == ns.me or b == ns.me then return a == ns.me and b ~= ns.me end
		if a.name ~= b.name then return a.name < b.name end
		return a.realm < b.realm
	end)
	return out
end

-- The name in the color of the class. The realm is only added when two characters have the same name.
function Characters.Name(char)
	local text = char.name
	for _, other in pairs(ns.db.characters) do
		if other ~= char and other.name == char.name then text = char.name .. "-" .. char.realm end
	end
	local class = CLASSES[char.class]
	local color = class and C_ClassColor.GetClassColor(class.file)
	return color and color:WrapTextInColorCode(text) or text
end

-- Takes a character off the list, with everything that was saved for it.
function Characters.Remove(char)
	local setups = ns.db.setups
	for i = #setups, 1, -1 do
		if setups[i].char == char.key then table.remove(setups, i) end
	end
	ns.db.characters[char.key] = nil
	if ns.char == char then ns.SelectCharacter(ns.me) end
end
