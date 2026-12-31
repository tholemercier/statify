-- Statify - settings, the search and the commands.

local ADDON, ns = ...
local Plan, Solver, Game, Characters, Window, W = ns.Plan, ns.Solver, ns.Game, ns.Characters, ns.Window, ns.Widgets
local Loot, LootWindow, Key = ns.Loot, ns.LootWindow, ns.Characters.Key

ns.version = C_AddOns.GetAddOnMetadata(ADDON, "Version")

local function Print(text)
	print("|cffffd100Statify:|r " .. text)
end
ns.Print = Print

-------------------------------------------------------------------------------
-- Settings, saved per character, season and specialization
-------------------------------------------------------------------------------

local function Copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for k, v in pairs(value) do out[k] = Copy(v) end
	return out
end
ns.Copy = Copy

-- Adds what is missing, for example after an update of the addon.
local function Fill(target, defaults)
	for key, value in pairs(defaults) do
		if target[key] == nil then
			target[key] = value
		elseif type(value) == "table" and type(target[key]) == "table" then
			Fill(target[key], value)
		end
	end
end

-- What stays useful in another season. Chosen items and the gear level do not.
local CARRY_OVER = { "order", "rules", "sources", "flask", "food", "oil", "enchant", "gems", "weapon" }

local function NewSettings(spec, fresh)
	local settings = Plan.Defaults(spec)
	for season in pairs(ns.Seasons) do
		local other = not fresh and season ~= ns.season and ns.char.settings[Key(season, spec)]
		if other then
			for _, key in ipairs(CARRY_OVER) do settings[key] = Copy(other[key]) end
			return settings
		end
	end
	-- Starts with the added sockets and the unique gem the character has right now.
	local added, unique = Game.WornGems()
	settings.gems.added = added or settings.gems.added
	settings.gems.unique = unique or settings.gems.unique
	return settings
end

local function ClearResults()
	ns.results, ns.resultIndex, ns.stale = nil, 1, false
	ns.search, ns.searching = nil, false
end

function ns.SelectSpec(spec, fresh)
	ns.spec = spec
	local all, key = ns.char.settings, Key(ns.season, spec)
	all[key] = all[key] or NewSettings(spec, fresh)
	ns.settings = all[key]
	Fill(ns.settings, Plan.Defaults(spec))
	Plan.Repair(ns.settings, spec)
	ClearResults()
	Game.Calibrate(spec)
	ns.Picker.Close()
	Window.Refresh()
end

-- Plans for a character, with the specialization it plays.
function ns.SelectCharacter(char)
	ns.char = char
	ns.SelectSpec(Characters.StartSpec(char))
end

function ns.ResetSettings()
	local key = Key(ns.season, ns.spec)
	ns.char.settings[key], ns.char.current[key] = nil, nil
	ns.SelectSpec(ns.spec, true)
	Print("settings of this specialization are back to the start.")
end

local function ChangeSeason(id)
	if id == ns.season then return false end
	Plan.UseSeason(id)
	ns.db.season = id
	Game.ForgetSeason()
	return true
end

function ns.SelectSeason(id)
	if not ChangeSeason(id) then return end
	ns.SelectSpec(ns.spec)
	Game.Preload()
end

-- Works with other settings from now on, for example a saved setup, and searches with them.
-- totals: the combination to show afterwards, when it is found again.
function ns.UseSettings(char, season, spec, settings, totals)
	ns.char = char
	local changed = ChangeSeason(season)
	char.settings[Key(season, spec)] = Copy(settings)
	ns.SelectSpec(spec)
	if changed then Game.Preload() end
	if ns.settings.sources.mplus or ns.settings.sources.raid then ns.Search(totals) end
end

-- The season chosen last time, otherwise the newest one this game version has.
local function StartSeason()
	local id = ns.db.season
	if not ns.Seasons[id or 0] then
		id = 2
		for season, data in pairs(ns.Seasons) do
			if season > id and select(4, GetBuildInfo()) >= data.interface then id = season end
		end
	end
	if id ~= ns.season then Plan.UseSeason(id) end
end

-- Called after every change of a setting.
function ns.Changed()
	if ns.searching then ns.search, ns.searching = nil, false end
	if ns.results then ns.stale = true end
	Window.Refresh()
end

-- Chooses an item for a slot, or gives the slot back to the search (lock = nil).
function ns.SetLock(key, lock)
	local locks = ns.settings.locks
	locks[key] = lock
	if lock then
		if lock.id then ns.settings.excluded[lock.id] = nil end
		local pair = ns.SLOT[key].pair
		if pair and locks[pair] and lock.id and locks[pair].id == lock.id then locks[pair] = nil end
		if key == "MAINHAND" and not Plan.WeaponsFit(ns.settings, ns.spec) then
			locks.OFFHAND = nil
		elseif key == "OFFHAND" and not Plan.WeaponsFit(ns.settings, ns.spec) then
			locks.MAINHAND = nil
		end
	end
	ns.Changed()
end

-- Keeps an item of the shown result.
function ns.LockEntry(key, entry)
	if entry.kind == "loot" then
		ns.SetLock(key, { type = "loot", id = entry.id, level = entry.level })
	end
end

-------------------------------------------------------------------------------
-- The search, spread over several frames so the game keeps running
-------------------------------------------------------------------------------

local FRAME_BUDGET = 0.008   -- seconds of work per frame
local MAX_RESULTS = 8

function ns.CurrentPlan()
	return ns.results and ns.results[ns.resultIndex] or nil
end

-- What is on screen is the list for the loot window.
local function ResultShown()
	local plan = ns.CurrentPlan()
	if plan then Loot.SetList(plan) end
	Window.Refresh()
	LootWindow.Refresh()
end

function ns.ShowResult(index)
	if ns.results and ns.results[index] then
		ns.resultIndex = index
		ResultShown()
	end
end

-- The place of a combination in the results, by its totals.
local function IndexOf(results, totals)
	local wanted = totals and table.concat(totals, "/")
	for index, result in ipairs(results) do
		if table.concat(result.totals, "/") == wanted then return index end
	end
	return 1
end

local worker = CreateFrame("Frame")
worker:Hide()

local function Work(settings, spec)
	local deadline = ns.deadline
	local pending = 0
	local function Tick(amount)
		pending = pending + amount
		if pending > 3000 then
			pending = 0
			if GetTimePreciseSec() > deadline then
				coroutine.yield()
				deadline = ns.deadline
			end
		end
	end
	local problem, info = Plan.Build(settings, spec)
	local found = Solver.Run(problem, Tick)
	local results, seen = {}, {}
	for _, result in ipairs(found) do
		-- Alternatives that reach the same totals add nothing to look at.
		local key = table.concat(result.totals, "/")
		if not seen[key] and #results < MAX_RESULTS then
			seen[key] = true
			results[#results + 1] = Plan.Read(result, info, settings)
		end
	end
	coroutine.yield()       -- drawing the result gets its own frame
	return results
end

local function GoOn()
	ns.paused = false
	if ns.search then
		worker:Show()
		Window.Refresh()
	end
end

worker:SetScript("OnUpdate", function(self)
	local thread = ns.search
	if not thread then
		self:Hide()
		return
	end
	if Game.InFight() then
		self:Hide()
		ns.paused = true
		Window.Refresh()
		Game.AfterFight(GoOn)
		return
	end
	ns.deadline = GetTimePreciseSec() + FRAME_BUDGET
	local ok, results = coroutine.resume(thread)
	if not ok then
		ns.search, ns.searching = nil, false
		self:Hide()
		Window.Refresh()
		-- Shows up in the normal Lua error display, with the place it came from.
		error(results .. "\n" .. debugstack(thread), 0)
	end
	if coroutine.status(thread) == "dead" then
		ns.search, ns.searching = nil, false
		ns.results, ns.resultIndex, ns.stale = results, IndexOf(results, ns.wantedTotals), false
		self:Hide()
		ResultShown()
	end
end)

function ns.Search(totals)
	if ns.searching then return end
	ns.wantedTotals = totals
	Game.Calibrate(ns.spec)
	local settings, spec = ns.settings, ns.spec
	ns.searching = true
	ns.search = coroutine.create(function() return Work(settings, spec) end)
	worker:Show()
	Window.Refresh()
end

-------------------------------------------------------------------------------
-- /statify check: a text that can be copied
-------------------------------------------------------------------------------

local report
local function ShowReport()
	if not report then
		report = W.Window("StatifyReportFrame", 700, 460, "Statify check - Ctrl+A, Ctrl+C to copy", "DIALOG")
		report:SetPoint("CENTER")
		local area = W.TextArea(report, 672, 414)
		area:SetPoint("TOPLEFT", 14, -32)
		report.box = area.box
		report.box:SetScript("OnEscapePressed", function() report:Hide() end)
	end
	report.box:SetText(Game.Report() .. "\n\n" .. Loot.Report())
	report:Show()
	report.box:SetFocus()
	report.box:HighlightText()
end

-------------------------------------------------------------------------------
-- Start and commands
-------------------------------------------------------------------------------

local function Ready()
	if ns.spec then return true end
	local spec = Characters.StartSpec(ns.me)
	if not spec then
		Print("there is no gear data for this class.")
		return false
	end
	StartSeason()
	ns.SelectSpec(spec)
	Game.Preload()
	return true
end

function ns.Toggle()
	if Ready() then Window.Toggle() end
end

function ns.Open()
	if Ready() and not Window.IsShown() then Window.Toggle() end
end

function ns.OpenLoot()
	if LootWindow.IsShown() then
		LootWindow.Close()
	elseif Ready() then
		-- Next to the main window its specialization counts, otherwise the one that gets the loot.
		LootWindow.Open(nil, Window.IsShown() and ns.char == ns.me and ns.spec or Loot.SpecFor(ns.season) or Characters.StartSpec(ns.me))
	end
end

function Statify_OnAddonCompartmentClick(_, button)
	if button == "RightButton" then ns.OpenLoot() else ns.Toggle() end
end

SLASH_STATIFY1 = "/statify"
SlashCmdList.STATIFY = function(text)
	text = text:lower():match("^%s*(.-)%s*$")
	if text == "" then
		ns.Toggle()
	elseif text == "loot" then
		ns.OpenLoot()
	elseif text == "check" then
		if Ready() then ShowReport() end
	elseif text == "reset" then
		if Ready() then ns.ResetSettings() end
	else
		Print("/statify opens the window, /statify loot shows what is still missing and your bonus rolls, /statify check compares the numbers with the game, /statify reset starts over.")
	end
end

-- The game needs a moment until gear and stats are complete.
local function RememberSoon()
	C_Timer.After(5, function() Game.AfterFight(Characters.Remember) end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
events:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name ~= ADDON then return end
		StatifyDB = StatifyDB or {}
		ns.db = StatifyDB
		-- One file for all characters. characters: see Characters.lua   setups: saved under a name
		-- roll, chests: learned from offered bonus rolls   lootLevel, alerts: choices in the loot window
		Fill(ns.db, { characters = {}, setups = {}, roll = {}, chests = {}, lootLevel = {}, alerts = { mplus = true, raid = true } })
		Characters.LogIn()
		events:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_ENTERING_WORLD" then
		RememberSoon()
	elseif name == "player" then
		RememberSoon()
		local spec = Game.CurrentSpec()
		-- The window follows, unless it plans for another character.
		if ns.spec and ns.char == ns.me and spec and spec ~= ns.spec then ns.SelectSpec(spec) end
	end
end)
