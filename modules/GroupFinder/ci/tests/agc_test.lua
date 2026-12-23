-- Tests for Adventure Guide's own files in this module: the TOCs, the load list,
-- standing down for a standalone LFGModern, and the export. Upstream's files are
-- covered by model_test.lua and ui_smoke_test.lua; this covers what is ours.
--
--     lua ci/tests/agc_test.lua        (from modules/GroupFinder)
--
-- Lua 5.1 syntax throughout, so it runs under the game's Lua as well as CI's 5.4.

local unpack = unpack or table.unpack
local say = print

local failures, checks = 0, 0
local function check(condition, what)
	checks = checks + 1
	if not condition then
		failures = failures + 1
		say("FAIL " .. what)
	end
end

local ADDON = "AdventureGuideClassic_GroupFinder"
local TOCS = { ADDON .. "_Mainline.toc", ADDON .. "_Camelot.toc" }

---------------------------------------------------------------------------
-- Reading manifests
---------------------------------------------------------------------------

-- A TOC's "## Key: value" header, the files it names, and its raw lines.
local function ReadToc(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local toc = { header = {}, files = {}, lines = {} }
	for line in file:lines() do
		line = line:gsub("\r", "")
		toc.lines[#toc.lines + 1] = line
		local key, value = line:match("^##%s*([%w%-]+):%s*(.-)%s*$")
		if key then
			toc.header[key] = value
		elseif not line:match("^%s*#") and line:match("%S") then
			toc.files[#toc.files + 1] = line:match("^%s*(.-)%s*$")
		end
	end
	file:close()
	return toc
end

-- Every Script a TOC or XML file reaches, in load order, the way the client
-- follows them: a TOC names one file per line, an XML file names them in
-- <Script> and <Include> elements.
local function ScriptList(path, out)
	out = out or {}
	local dir = path:match("^(.*/)") or ""
	local isToc = path:match("%.toc$") ~= nil
	for line in io.lines(path) do
		line = line:gsub("\r", "")
		local kind, file = line:match('<(%a+) file="([^"]+)"')
		if isToc then
			kind, file = nil, nil
			if not line:match("^%s*#") then
				file = line:match("^%s*(%S.-)%s*$")
				kind = file and (file:match("%.xml$") and "Include" or "Script")
			end
		end
		if file then
			file = dir .. file:gsub("\\", "/")
			if kind == "Include" then
				ScriptList(file, out)
			elseif kind == "Script" then
				out[#out + 1] = file
			end
		end
	end
	return out
end

local function SameList(a, b)
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

local function Exists(path)
	local file = io.open(path, "r")
	if file then
		file:close()
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Manifest
---------------------------------------------------------------------------

local mainline, camelot = ReadToc(TOCS[1]), ReadToc(TOCS[2])
check(mainline ~= nil, TOCS[1] .. " exists")
check(camelot ~= nil, TOCS[2] .. " exists")
if not (mainline and camelot) then
	say(("%d checks, %d failed"):format(checks, failures))
	os.exit(1)
end

-- Upstream's own TOC is the source for these; our two must follow it.
local upstream = ReadToc("LFGModern.toc")
check(upstream ~= nil and upstream.header.Interface ~= nil and upstream.header.SavedVariables ~= nil,
	"LFGModern.toc names an Interface and SavedVariables")
upstream = upstream or { header = {} }

for _, path in ipairs(TOCS) do
	local toc = ReadToc(path)
	check(toc.header.Title == "Adventure Guide: Group Finder", path .. ": Title")
	check(toc.header.Interface == upstream.header.Interface, path .. ": Interface matches LFGModern.toc")
	check(toc.header.SavedVariables == upstream.header.SavedVariables, path .. ": SavedVariables matches LFGModern.toc")
	check(toc.header.SavedVariablesPerCharacter == upstream.header.SavedVariablesPerCharacter,
		path .. ": SavedVariablesPerCharacter matches LFGModern.toc")
	check(toc.header.Group == "AdventureGuideClassic", path .. ": Group is AdventureGuideClassic")
	check(toc.header.Dependencies == nil and toc.header.RequiredDeps == nil, path .. ": no Dependencies line")
	check(SameList(toc.files, { "GroupFinder.xml" }), path .. ": loads GroupFinder.xml only")

	-- The addon list icon is upstream's choice, so a change there is mirrored.
	check(toc.header.IconAtlas == upstream.header.IconAtlas, path .. ": IconAtlas matches LFGModern.toc")

	-- A path the game cannot find is a silently blank icon, not an error.
	local icon = toc.header.IconTexture or ""
	local prefix = "Interface\\AddOns\\" .. ADDON .. "\\"
	if icon:sub(1, #prefix) == prefix then
		local file = icon:sub(#prefix + 1):gsub("\\", "/") .. ".png"
		check(Exists(file), path .. ": IconTexture names a file we ship (" .. file .. ")")
	end
end
check(mainline.header["X-TocFlavor"] == "mainline", TOCS[1] .. ": X-TocFlavor mainline")
check(camelot.header["X-TocFlavor"] == "camelot", TOCS[2] .. ": X-TocFlavor camelot")

local function WithoutFlavor(lines)
	local out = {}
	for _, line in ipairs(lines) do
		if not line:match("^## X%-TocFlavor:") then
			out[#out + 1] = line
		end
	end
	return out
end
check(SameList(WithoutFlavor(mainline.lines), WithoutFlavor(camelot.lines)),
	"the two TOCs differ only in X-TocFlavor")

-- Drift: upstream's Main.xml is the load order. Ours is that list with our two
-- files added, so an upstream change to Main.xml fails here on the next sync.
local expected = {}
for _, file in ipairs(ScriptList("Main.xml")) do
	expected[#expected + 1] = file
	if file == "Compat.lua" then
		expected[#expected + 1] = "agc/Guard.lua"
	end
end
expected[#expected + 1] = "agc/Export.lua"
local ours = ScriptList(TOCS[1])
check(SameList(ours, expected), "GroupFinder.xml is Main.xml plus agc/Guard.lua after Compat.lua and agc/Export.lua last")
check(#ours == 18, "our TOC reaches 18 files (" .. #ours .. ")")

---------------------------------------------------------------------------
-- Fake client
---------------------------------------------------------------------------

local frames, prints, calls

local function record(name, result)
	return function(...)
		calls[#calls + 1] = { name = name, args = { ... } }
		return result
	end
end

local function count(name)
	local n = 0
	for _, call in ipairs(calls) do
		if call.name == name then
			n = n + 1
		end
	end
	return n
end

local function last(name)
	for i = #calls, 1, -1 do
		if calls[i].name == name then
			return calls[i]
		end
	end
end

-- Frames record what they listen for, so an event reaches only its listeners.
local function NewFrame()
	local frame = { events = {}, scripts = {} }
	function frame:RegisterEvent(event) self.events[event] = true end
	function frame:UnregisterEvent(event) self.events[event] = nil end
	function frame:SetScript(script, handler) self.scripts[script] = handler end
	function frame:HookScript(script, handler)
		local old = self.scripts[script]
		self.scripts[script] = old and function(...) old(...) handler(...) end or handler
	end
	frames[#frames + 1] = frame
	return frame
end

local function Fire(event, ...)
	for _, frame in ipairs(frames) do
		if frame.events[event] and frame.scripts.OnEvent then
			frame.scripts.OnEvent(frame, event, ...)
		end
	end
end

local ACTIVITIES = {
	[101] = { fullName = "The Deadmines", categoryID = 2, minLevelSuggestion = 17, maxLevelSuggestion = 26 },
	[102] = { fullName = "Wailing Caverns", categoryID = 2, minLevelSuggestion = 17, maxLevelSuggestion = 24 },
}
local CATEGORY_ACTIVITIES = { [2] = { 101, 102 } }

-- Their functions, standing in for whichever addon wrapped the game's openers.
local theirToggle, theirShow = function() end, function() end
local theirSlash = function() end
local theirDB, staleDB = { position = "theirs" }, { position = "stale" }

local ns

-- Resets every global the files read or write, sets up the world, loads the
-- module through our TOC. world.bare leaves everything but CreateFrame and
-- SlashCmdList undefined. world.theirs describes a standalone LFGModern: nil for
-- not installed (GetAddOnInfo raises), else { loadable =, reason = }.
local function fresh(world)
	frames, prints, calls = {}, {}, {}
	CreateFrame = NewFrame
	SlashCmdList = {}
	SLASH_LFGMODERN1, SLASH_LFGMODERN2 = nil, nil
	LFGModernDB = nil
	AdventureGuideClassic_GroupFinder = nil
	LFGListUtil_FindQuestGroup = nil
	C_AddOns, C_LFGList, C_LFGInfo, C_Timer, C_CVar, Enum = nil, nil, nil, nil, nil, nil
	LFGVanilla_ToggleFrame, LFGVanilla_ShowFrame, LFGParentFrame = nil, nil, nil
	UnitLevel = nil
	print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[i] = tostring((select(i, ...)))
		end
		prints[#prints + 1] = table.concat(parts, " ")
	end

	if not world.bare then
		-- The addon list: ours, a standalone LFGModern under its own folder name
		-- (world.theirs), and one under another (world.renamed: folder, title,
		-- loaded, loadable). world.ourTitle lets ours claim the title LFGModern.
		local addons = { { name = ADDON, title = world.ourTitle or "Adventure Guide: Group Finder", loaded = true, loadable = true } }
		if world.theirs ~= nil then
			addons[#addons + 1] = { name = "LFGModern", title = "LFGModern", loaded = world.theirsLoaded or false, loadable = world.theirs.loadable }
		end
		if world.renamed then
			addons[#addons + 1] = { name = world.renamed.folder, title = world.renamed.title or "LFGModern",
				loaded = world.renamed.loaded or false, loadable = world.renamed.loadable }
		end
		local function Find(key)
			for index, addon in ipairs(addons) do
				if key == index or key == addon.name then
					return addon
				end
			end
		end
		C_AddOns = {
			IsAddOnLoaded = function(name)
				local addon = Find(name)
				return name == "LFGModern" and world.theirsLoaded or (addon ~= nil and addon.name ~= ADDON and addon.loaded) or false
			end,
			GetNumAddOns = function() return #addons end,
			GetAddOnInfo = function(key)
				local addon = Find(key)
				if not addon then
					error("AddOn not found: " .. tostring(key))
				end
				return addon.name, addon.title, "", addon.loadable, addon.reason, "INSECURE", false
			end,
			LoadAddOn = record("LoadAddOn"),
		}
		Enum = { PremadeGroupFinderStyle = { Vanilla = 1 } }
		C_LFGList = {
			GetPremadeGroupFinderStyle = function() return 1 end,
			Search = record("Search", true),
			GetActivityInfoTable = function(id) return ACTIVITIES[id] end,
			GetAvailableCategories = function() return { 2 } end,
			GetAvailableActivities = function(categoryID) return CATEGORY_ACTIVITIES[categoryID] or {} end,
			GetActiveEntryInfo = function() return nil end,
		}
		C_LFGInfo = { CanPlayerUsePremadeGroup = function() return world.canUse ~= false end }
		C_Timer = { After = record("After") }
		-- The level filter is off, so a category's activities are all of them.
		C_CVar = { GetCVarBool = function() return true end, SetCVar = function() end }
		UnitLevel = function() return 20 end
		LFGVanilla_ToggleFrame, LFGVanilla_ShowFrame = theirToggle, theirShow
		LFGParentFrame = NewFrame()
	end

	if world.before then
		world.before()
	end

	ns = {}
	for _, file in ipairs(ScriptList(TOCS[1])) do
		assert(loadfile(file))(ADDON, ns)
	end
	return ns
end

---------------------------------------------------------------------------
-- File scope needs only CreateFrame and SlashCmdList
---------------------------------------------------------------------------

local ok, err = pcall(fresh, { bare = true })
check(ok, "loads with only CreateFrame and SlashCmdList defined (" .. tostring(err) .. ")")
check(ok and ns.agc and ns.agc.standingDown == false, "bare: not standing down")

---------------------------------------------------------------------------
-- A: alone, and D: installed but disabled. The module runs.
---------------------------------------------------------------------------

local function Runs(label, world)
	fresh(world)
	Fire("ADDON_LOADED", ADDON)
	Fire("PLAYER_LOGIN")
	check(LFGVanilla_ToggleFrame ~= theirToggle and LFGVanilla_ShowFrame ~= theirShow, label .. ": wraps the game's openers")
	check(SLASH_LFGMODERN1 == "/lfgmodern", label .. ": /lfgmodern")
	check(SLASH_LFGMODERN2 == "/agcgroup", label .. ": /agcgroup")
	check(ns.agc.standingDown == false, label .. ": not standing down")
	check(#prints == 0, label .. ": prints nothing")
end

Runs("A", { theirs = nil })
Runs("D", { theirs = { loadable = false, reason = "DISABLED" } })

---------------------------------------------------------------------------
-- B: LFGModern loaded first. Ours stands down and leaves theirs alone.
---------------------------------------------------------------------------

fresh({
	theirsLoaded = true,
	theirs = { loadable = true },
	before = function()
		SLASH_LFGMODERN1 = "/lfgmodern"
		SlashCmdList.LFGMODERN = theirSlash
		LFGModernDB = theirDB
	end,
})
check(ns.agc.standingDown == true, "B: standing down")
-- Our saved variables load after our files, over theirs.
LFGModernDB = staleDB
Fire("ADDON_LOADED", ADDON)
Fire("PLAYER_LOGIN")
Fire("LFG_LIST_SHOW_SEARCH", { 101 })
check(LFGVanilla_ToggleFrame == theirToggle and LFGVanilla_ShowFrame == theirShow, "B: their openers are not wrapped again")
check(SlashCmdList.LFGMODERN == theirSlash, "B: their slash handler is put back")
check(LFGModernDB == theirDB, "B: their LFGModernDB is put back")
check(SLASH_LFGMODERN2 == nil, "B: no /agcgroup")
check(count("LoadAddOn") == 0, "B: loads nothing")
check(#prints == 1 and prints[1]:find("LFGModern", 1, true) ~= nil, "B: one chat line naming LFGModern")
check(AdventureGuideClassic_GroupFinder == nil, "B: exports nothing")

---------------------------------------------------------------------------
-- C: LFGModern enabled, loading after us. Ours stands down before it arrives.
---------------------------------------------------------------------------

fresh({ theirsLoaded = false, theirs = { loadable = true } })
check(ns.agc.standingDown == true, "C: standing down")
Fire("ADDON_LOADED", ADDON)
check(LFGVanilla_ToggleFrame == theirToggle and LFGVanilla_ShowFrame == theirShow, "C: ADDON_LOADED wraps nothing")
Fire("PLAYER_LOGIN")
check(LFGVanilla_ToggleFrame == theirToggle and LFGVanilla_ShowFrame == theirShow, "C: PLAYER_LOGIN wraps nothing")
check(SLASH_LFGMODERN2 == nil, "C: no /agcgroup")
check(#prints == 1, "C: one chat line")
check(AdventureGuideClassic_GroupFinder == nil, "C: exports nothing")

---------------------------------------------------------------------------
-- E: the standalone copy under another folder name (a GitHub zip unpacks as
-- "LFGModern-role-filter"). Found by its TOC title instead.
---------------------------------------------------------------------------

local TITLED = "|cff33ff99LFGModern|r"

fresh({ renamed = { folder = "LFGModern-role-filter", title = TITLED, loaded = true, loadable = true },
	before = function() SlashCmdList.LFGMODERN = theirSlash; LFGModernDB = theirDB end })
check(ns.agc.standingDown == true, "E: renamed folder loaded first: standing down")
LFGModernDB = staleDB
Fire("ADDON_LOADED", ADDON)
check(LFGModernDB == theirDB and SlashCmdList.LFGMODERN == theirSlash, "E: renamed folder loaded first: theirs put back")

fresh({ renamed = { folder = "LFGModern-role-filter", title = "LFGModern", loaded = false, loadable = true } })
check(ns.agc.standingDown == true, "E: renamed folder loadable and loading later: standing down")
check(AdventureGuideClassic_GroupFinder == nil, "E: renamed folder loadable: exports nothing")

fresh({ renamed = { folder = "LFGModern-role-filter", title = "LFGModern", loaded = false, loadable = false } })
check(ns.agc.standingDown == false and AdventureGuideClassic_GroupFinder ~= nil, "E: renamed folder disabled: the module runs")

fresh({ renamed = { folder = "SomethingElse", title = "Other Addon", loaded = true, loadable = true } })
check(ns.agc.standingDown == false, "E: another addon with another title is not matched")

fresh({ ourTitle = "LFGModern" })
check(ns.agc.standingDown == false, "E: our own folder never matches itself")

---------------------------------------------------------------------------
-- The export Adventure Guide calls: AdventureGuideClassic_GroupFinder.FindGroup
---------------------------------------------------------------------------

-- Scenario A, with ns.Open replaced by a spy once loaded. UI.StartSearch stays
-- real, so C_LFGList.Search is what shows whether a search went out.
local opened, openResult
local function Exported(world)
	fresh(world)
	Fire("ADDON_LOADED", ADDON)
	Fire("PLAYER_LOGIN")
	opened, openResult = {}, true
	ns.Open = function(panel)
		opened[#opened + 1] = panel
		return openResult
	end
	calls = {}
	return AdventureGuideClassic_GroupFinder
end

local function reset()
	calls, opened, openResult = {}, {}, true
end

local function Keys(set)
	local out = {}
	for key in pairs(set) do
		out[#out + 1] = key
	end
	table.sort(out)
	return out
end

local api = Exported({ theirs = nil })
check(type(api) == "table" and api.apiVersion == 1, "export: apiVersion 1")
check(type(api) == "table" and type(api.FindGroup) == "function", "export: FindGroup is a function")
local FindGroup = api and api.FindGroup or function() end
local state = ns.state

local result, reason = FindGroup(2, { 102, 101 })
local search = last("Search")
local args = search and search.args or {}
check(result == true and reason == nil, "FindGroup(2, {102, 101}) returns true")
check(count("Search") == 1, "FindGroup(2, {102, 101}) sends one search")
check(args[1] == 2 and args[2] == 0 and args[3] == 0 and args[4] == nil and args[5] == false and args[6] == nil
	and type(args[7]) == "table" and SameList(args[7], { 101, 102 }),
	"FindGroup(2, {102, 101}) searches category 2 for 101 and 102")
check(state.categoryID == 2 and state.questID == nil, "FindGroup sets the category and clears the quest")
check(SameList(Keys(state.filter), { 101, 102 }) and state.filter[101] == true and state.filter[102] == true,
	"FindGroup ticks the activities in the filter")
check(SameList(opened, { "search" }), "FindGroup opens the window on the search panel")

reset()
result = FindGroup(nil, { 101 })
search = last("Search")
check(result == true and search ~= nil and search.args[1] == 2, "FindGroup(nil, {101}) takes the category from the activity")

for _, list in ipairs({ "nil", "{}" }) do
	reset()
	if list == "nil" then
		result = FindGroup(2)
	else
		result = FindGroup(2, {})
	end
	search = last("Search")
	check(result == true and search ~= nil and SameList(search.args[7], CATEGORY_ACTIVITIES[2]),
		"FindGroup(2, " .. list .. ") searches the whole category")
	check(next(state.filter) == nil, "FindGroup(2, " .. list .. ") leaves the filter empty")
end

local bad = {
	{ "FindGroup(\"Deadmines\")", { "Deadmines" } },
	{ "FindGroup(nil, 101)", { nil, 101 }, 2 },
	{ "FindGroup(nil, {\"x\"})", { nil, { "x" } }, 2 },
	{ "FindGroup(2, {\"x\"})", { 2, { "x" } } },
	{ "FindGroup(2, 101)", { 2, 101 } },
	{ "FindGroup(nil, {})", { nil, {} }, 2 },
}
for _, case in ipairs(bad) do
	reset()
	result, reason = FindGroup(unpack(case[2], 1, case[3] or #case[2]))
	check(result == false and reason == "bad-arguments", case[1] .. " is refused as bad-arguments")
	check(count("Search") == 0 and #opened == 0, case[1] .. " sends nothing")
end

-- Both nil: Adventure Guide could not match a dungeon, so just open the finder.
reset()
result, reason = FindGroup(nil, nil)
check(result == true and reason == nil, "FindGroup(nil, nil) returns true")
check(SameList(opened, { "search" }), "FindGroup(nil, nil) opens the window on the search tab")
check(count("Search") == 0, "FindGroup(nil, nil) sends no search")

reset()
result, reason = FindGroup()
check(result == true and count("Search") == 0 and SameList(opened, { "search" }), "FindGroup() behaves as (nil, nil)")

reset()
openResult = false
result, reason = FindGroup(nil, nil)
check(result == false and reason == "unavailable", "FindGroup(nil, nil) is unavailable when the window will not open")
check(count("Search") == 0, "FindGroup(nil, nil) sends no search when the window will not open")

reset()
result, reason = FindGroup(nil, { 999 })
check(result == false and reason == "unknown-activity", "FindGroup(nil, {999}) is refused as unknown-activity")
check(count("Search") == 0 and #opened == 0, "FindGroup(nil, {999}) sends nothing")

reset()
openResult = false
result, reason = FindGroup(2, { 101 })
check(result == false and reason == "unavailable", "FindGroup is unavailable when the window will not open")
check(count("Search") == 0, "FindGroup sends no search when the window will not open")

-- The two halves of Core.lua's CanOpen, checked before anything is sent.
Exported({ theirs = nil, canUse = false })
result, reason = AdventureGuideClassic_GroupFinder.FindGroup(2, { 101 })
check(result == false and reason == "unavailable", "FindGroup is unavailable when premade groups are not allowed")
check(count("Search") == 0 and #opened == 0, "FindGroup sends nothing when premade groups are not allowed")

Exported({ theirs = nil })
C_LFGList.GetPremadeGroupFinderStyle = function() return 2 end
result, reason = AdventureGuideClassic_GroupFinder.FindGroup(2, { 101 })
check(result == false and reason == "unavailable", "FindGroup is unavailable off Forever's finder")
check(count("Search") == 0 and #opened == 0, "FindGroup sends nothing off Forever's finder")

say(("%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
