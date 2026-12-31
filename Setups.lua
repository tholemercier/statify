-- Statify - setups saved under a name, the menu with them and the characters, and setups as a text to copy.

local _, ns = ...
local Characters, Share, W = ns.Characters, ns.Share, ns.Widgets

local Setups = {}
ns.Setups = Setups

local GOOD, BAD, INFO, DIM = "ff66dd66", "ffff7766", "ffc0c0c0", "ff999999"
local Key = Characters.Key

-- A setup belongs to one character, season and specialization: { name, char, season, spec, settings, totals }
local function Find(char, season, spec, name)
	for index, setup in ipairs(ns.db.setups) do
		if setup.char == char.key and setup.season == season and setup.spec == spec and setup.name == name then return setup, index end
	end
	return nil
end

-- A saved setup with exactly these settings.
local function FindSame(char, season, spec, settings)
	local text = Share.Text(settings)
	for _, setup in ipairs(ns.db.setups) do
		if setup.char == char.key and setup.season == season and setup.spec == spec and Share.Text(setup.settings) == text then return setup end
	end
	return nil
end

-------------------------------------------------------------------------------
-- Saving and loading
-------------------------------------------------------------------------------

-- The setup the window works with right now, or nil.
function Setups.Current()
	local name = ns.char.current[Key(ns.season, ns.spec)]
	return name and Find(ns.char, ns.season, ns.spec, name) or nil
end

-- Did anything change since the setup was saved?
function Setups.IsChanged(setup)
	return Share.Text(setup.settings) ~= Share.Text(ns.settings)
end

-- Saves the current settings. A setup with the same name is replaced.
function Setups.Save(name)
	name = Share.CleanName(name)
	if name == "" then return false end
	local setup = Find(ns.char, ns.season, ns.spec, name)
	if not setup then
		setup = { name = name, char = ns.char.key, season = ns.season, spec = ns.spec }
		table.insert(ns.db.setups, setup)
	end
	local plan = ns.CurrentPlan()
	setup.settings = ns.Copy(ns.settings)
	-- Brings the same alternative back later.
	setup.totals = plan and not ns.stale and not ns.searching and ns.Copy(plan.totals) or nil
	ns.char.current[Key(ns.season, ns.spec)] = name
	ns.Loot.NameList(name)
	ns.Window.Refresh()
	return true
end

function Setups.Load(setup)
	local char, key = ns.db.characters[setup.char], Key(setup.season, setup.spec)
	-- Work that was never saved is kept, so loading a setup cannot destroy it.
	local old = char.settings[key]
	if old and not FindSame(char, setup.season, setup.spec, old) then char.unsaved[key] = ns.Copy(old) end
	char.current[key] = setup.name
	ns.UseSettings(char, setup.season, setup.spec, setup.settings, setup.totals)
end

-- The kept work, when it is not saved under a name by now.
local function Unsaved()
	local settings = ns.char.unsaved[Key(ns.season, ns.spec)]
	return settings and not FindSame(ns.char, ns.season, ns.spec, settings) and settings or nil
end

function Setups.LoadUnsaved()
	local settings, key = Unsaved(), Key(ns.season, ns.spec)
	if not settings then return end
	-- The other way round again: what is in the window now becomes the kept one.
	ns.char.unsaved[key] = not FindSame(ns.char, ns.season, ns.spec, ns.settings) and ns.Copy(ns.settings) or nil
	ns.char.current[key] = nil
	ns.UseSettings(ns.char, ns.season, ns.spec, settings)
end

function Setups.Delete(setup)
	local char = ns.db.characters[setup.char]
	local _, index = Find(char, setup.season, setup.spec, setup.name)
	if not index then return end
	table.remove(ns.db.setups, index)
	local key = Key(setup.season, setup.spec)
	if char.current[key] == setup.name then char.current[key] = nil end
	ns.Window.Refresh()
end

-- A name that is still free for this character, season and specialization.
local function FreeName(char, season, spec, name)
	local free, n = name, 2
	while Find(char, season, spec, free) do
		free = ("%s (%d)"):format(name, n)
		n = n + 1
	end
	return free
end

-- Adds a setup that came as text and loads it.
function Setups.Import(setup)
	local char = ns.db.characters[setup.char]
	local same = FindSame(char, setup.season, setup.spec, setup.settings)
	if not same then
		for _, lock in pairs(setup.settings.locks) do
			if lock.type == "worn" then lock.shared = true end
		end
		setup.name = FreeName(char, setup.season, setup.spec, setup.name ~= "" and setup.name or "Shared setup")
		table.insert(ns.db.setups, setup)
	end
	Setups.Load(same or setup)
	return same or setup
end

-------------------------------------------------------------------------------
-- The menu of the profile line: saved setups and characters
-------------------------------------------------------------------------------

local function About(season, spec)
	return ("%s, %s"):format(Characters.SpecName(spec), ns.Seasons[season].season)
end

-- What a setup is about: { "Haste: at least 1200, then stop", ... }
local function Describe(setup)
	local out = {}
	for _, stat in ipairs(setup.settings.order) do
		out[#out + 1] = W.Color(ns.STAT_COLOR[stat], ns.STAT_NAME[stat]) .. " " .. ns.Window.RuleText(setup.settings.rules[stat])
	end
	local chosen = 0
	for _ in pairs(setup.settings.locks) do chosen = chosen + 1 end
	local level = setup.settings.level
	local sources = setup.settings.sources
	out[#out + 1] = ("%s %d/6, %s"):format(level.track, level.rank,
		sources.mplus and sources.raid and "Mythic+ and raid" or sources.raid and "raid only" or "Mythic+ only")
	if chosen > 0 then out[#out + 1] = chosen == 1 and "1 slot chosen by hand" or chosen .. " slots chosen by hand" end
	return out
end

local function SetupLine(setup, current)
	local changed = setup == current and Setups.IsChanged(setup)
	return { value = setup, text = setup.name .. "  " .. W.Color(DIM, About(setup.season, setup.spec) .. (changed and " (changed)" or "")), tip = function(tooltip)
		tooltip:SetText(setup.name, 1, 1, 1)
		for _, line in ipairs(Describe(setup)) do tooltip:AddLine(line, 0.8, 0.8, 0.8) end
		if changed then tooltip:AddLine("Changed since it was saved. Choose it again to go back, or press Save.", 1, 0.82, 0, true) end
	end }
end

local function SetupList(current)
	local out = {}
	for _, char in ipairs(Characters.List()) do
		local title = { title = Characters.Name(char) }
		for _, setup in ipairs(ns.db.setups) do
			if setup.char == char.key then
				if title then
					if #out > 0 then out[#out + 1] = { divider = true } end
					out[#out + 1] = title
					title = nil
				end
				out[#out + 1] = SetupLine(setup, current)
			end
		end
	end
	if #out == 0 then out[1] = { title = W.Color(DIM, "None yet. Press Save to keep what you set.") } end
	return out
end

local function CharacterList()
	local out = {}
	for i, char in ipairs(Characters.List()) do
		out[i] = { value = char, text = Characters.Name(char) .. "  " .. W.Color(DIM,
			Characters.SpecName(Characters.StartSpec(char)) .. " " .. Characters.ClassName(char.class)) }
	end
	if #out == 1 then out[2] = { title = W.Color(DIM, "Log in with another character once to add it.") } end
	return out
end

function Setups.Menu()
	local current = Setups.Current()
	local out = { { menu = "Saved setups", options = SetupList(current) }, { menu = "My characters", options = CharacterList() } }
	local more = {}
	if Unsaved() then more[#more + 1] = { button = "Back to my settings before loading", action = Setups.LoadUnsaved } end
	-- The question is the second step, so one wrong click deletes nothing.
	if current then
		more[#more + 1] = { menu = "Delete this setup", options = {
			{ button = ("Yes, delete %s"):format(current.name), action = function() Setups.Delete(current) end } } }
	end
	if ns.char ~= ns.me then
		local char = ns.char
		more[#more + 1] = { menu = "Remove this character", options = {
			{ button = ("Yes, remove %s and its saved setups"):format(Characters.Name(char)), action = function() Characters.Remove(char) end } } }
	end
	if #more > 0 then out[#out + 1] = { divider = true } end
	for _, line in ipairs(more) do out[#out + 1] = line end
	return out
end

-- What is marked in the menu.
function Setups.Chosen()
	return ns.char, Setups.Current()
end

function Setups.Choose(value)
	if not value.class then return Setups.Load(value) end
	local again = value == ns.char
	ns.SelectCharacter(value)
	-- The character that is already shown, but with a setup: back to its own settings.
	if again and Setups.Current() then
		if Unsaved() then return Setups.LoadUnsaved() end
		ns.char.current[Key(ns.season, ns.spec)] = nil
		ns.Window.Refresh()
	end
end

-- The text of the closed menu.
function Setups.Shown()
	local current, text = Setups.Current(), Characters.Name(ns.char)
	if not current then return text end
	return text .. " - " .. current.name .. (Setups.IsChanged(current) and W.Color(DIM, " (changed)") or "")
end

-------------------------------------------------------------------------------
-- The window for the name
-------------------------------------------------------------------------------

local save

local function ShowSaveState()
	local name = Share.CleanName(save.box:GetText())
	local exists = name ~= "" and Find(ns.char, ns.season, ns.spec, name) ~= nil
	save.button:SetEnabled(name ~= "")
	save.button:SetText(exists and "Replace" or "Save")
	save.info:SetText(exists and W.Color("ffffd100", "This name exists already and will be replaced.")
		or W.Color(INFO, ("For %s, %s"):format(Characters.Name(ns.char), About(ns.season, ns.spec))))
end

function Setups.OpenSave()
	if not save then
		save = W.Window("StatifySaveFrame", 380, 136, "Save this setup", "DIALOG")
		save:SetPoint("CENTER", 0, 60)
		local label = W.Text(save, "GameFontHighlightSmall")
		label:SetPoint("TOPLEFT", 20, -43)
		label:SetText("Name")
		save.box = CreateFrame("EditBox", nil, save, "InputBoxTemplate")
		save.box:SetSize(280, 22)
		save.box:SetPoint("TOPLEFT", 78, -37)
		save.box:SetAutoFocus(false)
		save.box:SetMaxLetters(40)
		save.box:SetScript("OnTextChanged", ShowSaveState)
		save.info = W.Text(save, "GameFontHighlightSmall")
		save.info:SetPoint("TOPLEFT", 74, -66)
		local function Done()
			if Setups.Save(save.box:GetText()) then save:Hide() end
		end
		save.box:SetScript("OnEnterPressed", Done)
		save.box:SetScript("OnEscapePressed", function() save:Hide() end)
		save.button = W.Button(save, "Save", 110, Done)
		save.button:SetPoint("BOTTOMRIGHT", -16, 16)
		local cancel = W.Button(save, "Cancel", 90, function() save:Hide() end)
		cancel:SetPoint("RIGHT", save.button, "LEFT", -6, 0)
	end
	local current = Setups.Current()
	save.box:SetText(current and current.name or "")
	ShowSaveState()
	save:Show()
	save.box:SetFocus()
	save.box:HighlightText()
end

-------------------------------------------------------------------------------
-- The window for the text
-------------------------------------------------------------------------------

local share

-- The setup in the window as text.
function Setups.Text()
	local current, plan = Setups.Current(), ns.CurrentPlan()
	return Share.Write({ name = current and current.name or "", season = ns.season, spec = ns.spec, settings = ns.settings,
		totals = plan and not ns.stale and plan.totals or nil })
end

-- The character a setup of a class is for: the one in the window, otherwise the one being played, otherwise another one.
local function CharacterOf(class)
	if ns.char.class == class then return ns.char end
	for _, char in ipairs(Characters.List()) do
		if char.class == class then return char end
	end
	return nil
end

-- Reads a pasted text: the setup, or nil and what is wrong with it.
function Setups.Check(text)
	if not text:find("%S") then return nil end
	local setup, problem = Share.Read(text)
	if not setup then return nil, problem end
	local class = Characters.ClassOf(setup.spec)
	if not class then return nil, "This setup is for a specialization your version of Statify does not have." end
	local char = CharacterOf(class)
	if not char then
		return nil, ("This setup is for another class: %s %s. Log in once with a character of this class, then it can be loaded."):format(
			Characters.SpecName(setup.spec), Characters.ClassName(class))
	end
	setup.char = char.key
	return setup
end

local function ShowImport()
	local setup, problem = Setups.Check(share.import.box:GetText())
	share.setup = setup
	share.load:SetEnabled(setup ~= nil)
	if setup then
		local lines = Describe(setup)
		share.state:SetText(W.Color(GOOD, setup.name ~= "" and setup.name or "Shared setup")
			.. W.Color(INFO, (" - for %s, %s"):format(Characters.Name(ns.db.characters[setup.char]), About(setup.season, setup.spec))) .. "\n" .. table.concat(lines, ", "))
	else
		share.state:SetText(problem and W.Color(BAD, problem) or "")
	end
end

function Setups.OpenShare()
	if not share then
		local width = 560
		share = W.Window("StatifyShareFrame", width, 392, "Share a setup", "DIALOG")
		share:SetPoint("CENTER", 0, 20)
		local function Title(text, hint, y)
			local title = W.Text(share, "GameFontNormal")
			title:SetPoint("TOPLEFT", 18, y)
			title:SetText(text)
			local more = W.Text(share, "GameFontDisableSmall")
			more:SetPoint("LEFT", title, "RIGHT", 10, -1)
			more:SetText(hint)
		end
		Title("Your setup as text", "Click it, then Ctrl+C to copy", -36)
		share.export = W.TextArea(share, width - 34, 96)
		share.export:SetPoint("TOPLEFT", 17, -56)
		local box = share.export.box
		-- For copying only: anything typed is undone.
		box:SetScript("OnTextChanged", function(self, typed)
			if typed then
				self:SetText(share.text)
				self:HighlightText()
			end
		end)
		box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		box:SetScript("OnEscapePressed", function() share:Hide() end)

		Title("Load a setup from text", "Paste it here with Ctrl+V", -168)
		share.import = W.TextArea(share, width - 34, 96)
		share.import:SetPoint("TOPLEFT", 17, -188)
		share.import.box:SetScript("OnTextChanged", ShowImport)
		share.import.box:SetScript("OnEscapePressed", function() share:Hide() end)
		share.state = W.Text(share, "GameFontHighlightSmall")
		share.state:SetPoint("TOPLEFT", 19, -292)
		share.state:SetSize(width - 38, 54)
		share.state:SetJustifyV("TOP")
		share.state:SetWordWrap(true)
		share.state:SetSpacing(2)
		share.load = W.Button(share, "Save and load it", 150, function()
			if not share.setup then return end
			local setup = Setups.Import(share.setup)
			share:Hide()
			ns.Print(("setup %s loaded."):format(setup.name))
		end)
		share.load:SetPoint("BOTTOMRIGHT", -16, 14)
	end
	share.text = Setups.Text()
	share.export.box:SetText(share.text)
	share.import.box:SetText("")
	ShowImport()
	share:Show()
	share.export.box:SetFocus()
	share.export.box:HighlightText()
end
