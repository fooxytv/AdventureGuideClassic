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
	-- Not upstream's: the client loads an enabled standalone LFGModern before us,
	-- so agc/Guard.lua finds it loaded instead of working out that it will be.
	check(toc.header.OptionalDeps == "LFGModern", path .. ": OptionalDeps is LFGModern")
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
check(#ours == 30, "our TOC reaches 30 files (" .. #ours .. ")")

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
-- module through our TOC. world.bare leaves everything but CreateFrame,
-- SlashCmdList and GetLocale undefined. world.theirs describes a standalone LFGModern: nil for
-- not installed (GetAddOnInfo raises), else { loadable =, reason =, enabled = }.
--
-- enabled is the addon's enable state for this character: 0 off, 2 on. Left out,
-- it is 2 unless the reason is "DISABLED". enabledAny is the state with no
-- character named (0 none, 1 some, 2 all), and defaults to enabled. charLoadable
-- is what IsAddOnLoadable answers for this character's GUID; left out, it is
-- loadable and enabled.
-- world.enableApi says where GetAddOnEnableState lives: "C_AddOns" (the default),
-- "global" (the old one, which takes the character name first) or "none".
-- world.player is what UnitName("player") answers and world.guid what
-- UnitGUID("player") does; false for nil.
local GUID = "Player-5000-0A1B2C3D"

local function fresh(world)
	frames, prints, calls = {}, {}, {}
	CreateFrame = NewFrame
	SlashCmdList = {}
	SLASH_LFGMODERN1, SLASH_LFGMODERN2, SLASH_AGCGROUP1 = nil, nil, nil
	LFGModernDB = nil
	AdventureGuideClassic_GroupFinder = nil
	LFGListUtil_FindQuestGroup = nil
	C_AddOns, C_LFGList, C_LFGInfo, C_Timer, C_CVar, Enum = nil, nil, nil, nil, nil, nil
	LFGVanilla_ToggleFrame, LFGVanilla_ShowFrame, LFGParentFrame = nil, nil, nil
	UnitLevel, UnitName, UnitGUID, UNKNOWNOBJECT, GetAddOnEnableState = nil, nil, nil, nil, nil
	C_ChatInfo, C_FriendList, Settings, Ambiguate, GetTime = nil, nil, nil, nil, nil
	hooksecurefunc, LFGInvitePopup_Update, ChatFrame_AddMessageEventFilter = nil, nil, nil
	-- locales/*.lua ask at file scope which language the client is in.
	GetLocale = function() return "enUS" end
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
			addons[#addons + 1] = { name = "LFGModern", title = "LFGModern", loaded = world.theirsLoaded or false, loadable = world.theirs.loadable,
				reason = world.theirs.reason, enabled = world.theirs.enabled, enabledAny = world.theirs.enabledAny,
				charLoadable = world.theirs.charLoadable }
		end
		if world.renamed then
			addons[#addons + 1] = { name = world.renamed.folder, title = world.renamed.title or "LFGModern",
				loaded = world.renamed.loaded or false, loadable = world.renamed.loadable,
				reason = world.renamed.reason, enabled = world.renamed.enabled, enabledAny = world.renamed.enabledAny }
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
		local player = world.player
		if player == nil then
			player = "Tester"
		end
		local guid = world.guid
		if guid == nil then
			guid = GUID
		end
		-- The addon is named by folder or index; an unknown one raises.
		local function Enabled(key)
			local addon = Find(key)
			if not addon then
				error("AddOn not found: " .. tostring(key))
			end
			local enabled = addon.enabled
			if enabled == nil then
				enabled = addon.reason == "DISABLED" and 0 or 2
			end
			return enabled, addon
		end
		-- C_AddOns.GetAddOnEnableState as Forever answered in game: the truth for
		-- the character's GUID, "some characters" style counts for no character,
		-- and 2 for a character *name*, whatever the ticks say.
		local function EnableState(key, character)
			calls[#calls + 1] = { name = "EnableState", args = { key, character } }
			local enabled, addon = Enabled(key)
			if character == nil then
				return addon.enabledAny or enabled
			elseif character == guid then
				return enabled
			end
			return 2
		end
		local enableApi = world.enableApi or "C_AddOns"
		if enableApi == "C_AddOns" then
			C_AddOns.GetAddOnEnableState = EnableState
		elseif enableApi == "global" then
			-- The old global: character name first, and it predates GUIDs.
			GetAddOnEnableState = function(character, key)
				calls[#calls + 1] = { name = "EnableState", args = { key, character } }
				local enabled, addon = Enabled(key)
				if character == nil then
					return addon.enabledAny or enabled
				end
				return character == player and enabled or 0
			end
		end
		-- C_AddOns.IsAddOnLoadable: per character only when given the GUID.
		-- world.loadableApi = false leaves it out; a function replaces it.
		if type(world.loadableApi) == "function" then
			C_AddOns.IsAddOnLoadable = world.loadableApi
		elseif world.loadableApi ~= false then
			C_AddOns.IsAddOnLoadable = function(key, character)
				calls[#calls + 1] = { name = "IsAddOnLoadable", args = { key, character } }
				local enabled, addon = Enabled(key)
				local loadable = addon.loadable and true or false
				if character == guid then
					if addon.charLoadable ~= nil then
						loadable = addon.charLoadable
					else
						loadable = loadable and enabled > 0
					end
				end
				return loadable, addon.reason
			end
		end
		UNKNOWNOBJECT = "Unknown"
		UnitName = function(unit)
			return unit == "player" and player or nil, nil
		end
		UnitGUID = function(unit)
			return unit == "player" and guid or nil
		end
		Enum = { PremadeGroupFinderStyle = { Vanilla = 1 } }
		C_LFGList = {
			GetPremadeGroupFinderStyle = function() return 1 end,
			Search = record("Search", true),
			GetActivityInfoTable = function(id) return ACTIVITIES[id] end,
			GetAvailableCategories = function() return { 2 } end,
			GetAvailableActivities = function(categoryID) return CATEGORY_ACTIVITIES[categoryID] or {} end,
			GetActiveEntryInfo = function() return nil end,
			HasActiveEntryInfo = function() return false end,
		}
		C_LFGInfo = { CanPlayerUsePremadeGroup = function() return world.canUse ~= false end }
		C_Timer = { After = record("After") }
		-- The level filter is off, so a category's activities are all of them.
		C_CVar = { GetCVarBool = function() return true end, SetCVar = function() end }
		UnitLevel = function() return 20 end
		LFGVanilla_ToggleFrame, LFGVanilla_ShowFrame = theirToggle, theirShow
		LFGParentFrame = NewFrame()
		-- What a running copy reaches for at login and when another player's
		-- copy messages it: the addon-message prefix, the chat filter that
		-- hides "player not found", the options page and the invite window.
		C_ChatInfo = {
			RegisterAddonMessagePrefix = record("RegisterPrefix", true),
			SendAddonMessage = record("AddonMessage", 0),
		}
		C_FriendList = { IsIgnored = function() return false end }
		Ambiguate = function(name) return name end
		GetTime = function() return 1000 end
		ChatFrame_AddMessageEventFilter = record("ChatFilter")
		Settings = {
			RegisterVerticalLayoutCategory = record("SettingsCategory", {}),
			RegisterProxySetting = record("SettingsSetting", {}),
			CreateCheckbox = record("SettingsCheckbox"),
			RegisterAddOnCategory = record("SettingsAddOnCategory"),
		}
		hooksecurefunc = record("hooksecurefunc")
		LFGInvitePopup_Update = function() end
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
-- File scope needs only CreateFrame, SlashCmdList and GetLocale
---------------------------------------------------------------------------

local ok, err = pcall(fresh, { bare = true })
check(ok, "loads with only CreateFrame, SlashCmdList and GetLocale defined (" .. tostring(err) .. ")")
check(ok and ns.agc and ns.agc.standingDown == false, "bare: not standing down")

---------------------------------------------------------------------------
-- A: alone, and D: installed but disabled. The module runs.
---------------------------------------------------------------------------

-- Another player's copy asking whether ours is there. A running copy answers
-- with one PONG; two running copies would answer twice.
local function Ping()
	Fire("CHAT_MSG_ADDON", "LFGModern", "1\tPING", "WHISPER", "Anna-Realm")
end

-- /agcgroup is ours under its own key in both states, so it is never a second
-- name for a handler the standalone copy owns.
local function OwnSlash(label)
	check(SLASH_AGCGROUP1 == "/agcgroup" and type(SlashCmdList.AGCGROUP) == "function", label .. ": /agcgroup")
	check(SLASH_LFGMODERN2 == nil, label .. ": /agcgroup is not a second name for /lfgmodern")
end

local function Runs(label, world)
	fresh(world)
	Fire("ADDON_LOADED", ADDON)
	Fire("PLAYER_LOGIN")
	Ping()
	check(LFGVanilla_ToggleFrame ~= theirToggle and LFGVanilla_ShowFrame ~= theirShow, label .. ": wraps the game's openers")
	check(SLASH_LFGMODERN1 == "/lfgmodern", label .. ": /lfgmodern")
	OwnSlash(label)
	check(ns.agc.standingDown == false, label .. ": not standing down")
	check(#prints == 0, label .. ": prints nothing")
	check(count("RegisterPrefix") == 1 and last("RegisterPrefix").args[1] == "LFGModern", label .. ": registers the LFGModern message prefix once")
	check(count("ChatFilter") == 1, label .. ": adds its chat filter once")
	check(count("SettingsAddOnCategory") == 1, label .. ": adds its options page once")
	check(count("hooksecurefunc") == 1 and last("hooksecurefunc").args[1] == "LFGInvitePopup_Update", label .. ": hooks the invite window once")
	check(count("AddonMessage") == 1 and last("AddonMessage").args[2]:find("^1\tPONG") ~= nil
		and last("AddonMessage").args[4] == "Anna-Realm", label .. ": answers another copy's ping once")
end

-- Standing down: none of what a running copy does at login or on a message, so
-- with a standalone LFGModern there as well each of these happens once, not twice.
local function Silent(label)
	Ping()
	check(count("RegisterPrefix") == 0, label .. ": does not register the message prefix")
	check(count("ChatFilter") == 0, label .. ": adds no chat filter")
	check(count("SettingsCategory") == 0 and count("SettingsAddOnCategory") == 0, label .. ": adds no options page")
	check(count("hooksecurefunc") == 0, label .. ": hooks nothing")
	check(count("AddonMessage") == 0, label .. ": does not answer another copy's ping")
	check(LFGListUtil_FindQuestGroup == nil, label .. ": does not supply LFGListUtil_FindQuestGroup")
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
OwnSlash("B")
check(count("LoadAddOn") == 0, "B: loads nothing")
check(#prints == 1 and prints[1]:find("LFGModern", 1, true) ~= nil, "B: one chat line naming LFGModern")
check(AdventureGuideClassic_GroupFinder == nil, "B: exports nothing")
Silent("B")

---------------------------------------------------------------------------
-- C: LFGModern enabled, loading after us. Ours stands down before it arrives.
---------------------------------------------------------------------------

fresh({ theirsLoaded = false, theirs = { loadable = true } })
check(ns.agc.standingDown == true, "C: standing down")
Fire("ADDON_LOADED", ADDON)
check(LFGVanilla_ToggleFrame == theirToggle and LFGVanilla_ShowFrame == theirShow, "C: ADDON_LOADED wraps nothing")
Fire("PLAYER_LOGIN")
check(LFGVanilla_ToggleFrame == theirToggle and LFGVanilla_ShowFrame == theirShow, "C: PLAYER_LOGIN wraps nothing")
OwnSlash("C")
check(#prints == 1, "C: one chat line")
check(AdventureGuideClassic_GroupFinder == nil, "C: exports nothing")
Silent("C")
-- It loads now, after us: its slash handler and saved variables replace ours,
-- and we put nothing back over them.
SlashCmdList.LFGMODERN = theirSlash
LFGModernDB = theirDB
Fire("ADDON_LOADED", "LFGModern")
Fire("PLAYER_LOGIN")
check(SlashCmdList.LFGMODERN == theirSlash and LFGModernDB == theirDB, "C: once it has loaded, its slash handler and LFGModernDB stay")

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
-- F: enabled for this character, not merely loadable. On Forever, with LFGModern
-- unticked for the character, GetAddOnInfo still answered loadable true with an
-- empty reason, and the module stood down for an addon that never loaded.
---------------------------------------------------------------------------

-- What the game answered: unticked for this character, ticked on others, so
-- GetAddOnEnableState is 0 for the GUID, 1 for nobody and 2 for the name.
local UNTICKED = { loadable = true, reason = "", enabled = 0, enabledAny = 1 }

local function Asked(name, key, character)
	for _, call in ipairs(calls) do
		if call.name == name and call.args[1] == key and call.args[2] == character then
			return true
		end
	end
	return false
end

local function AskedByName(name)
	for _, call in ipairs(calls) do
		if call.name == name and call.args[2] == "Tester" then
			return true
		end
	end
	return false
end

fresh({ theirs = UNTICKED })
check(ns.agc.standingDown == false, "F: loadable but off for this character: not standing down")
check(type(AdventureGuideClassic_GroupFinder) == "table" and type(AdventureGuideClassic_GroupFinder.FindGroup) == "function",
	"F: loadable but off for this character: exports AdventureGuideClassic_GroupFinder")
OwnSlash("F: loadable but off for this character")
check(Asked("EnableState", "LFGModern", GUID), "F: asks C_AddOns.GetAddOnEnableState(\"LFGModern\", guid)")
check(not AskedByName("EnableState") and not AskedByName("IsAddOnLoadable"), "F: never asks C_AddOns by character name")
local saw = ns.agc.saw or {}
check(saw.name == "LFGModern" and saw.matched == "folder" and saw.loaded == false and saw.loadable == true
	and saw.reason == "" and saw.guid == true and saw.state == 0 and saw.charLoadable == false,
	"F: agc.saw records what the guard read")
for _, value in pairs(saw) do
	check(value ~= GUID, "F: agc.saw does not hold the GUID")
end

fresh({ theirs = { loadable = true, enabled = 0, enabledAny = 1 } })
check(ns.agc.standingDown == false, "F: the same with a nil reason: not standing down")

fresh({ theirs = { loadable = true, reason = "", enabled = 0, enabledAny = 0 } })
check(ns.agc.standingDown == false, "F: off for every character: not standing down")

-- State 0 decides by itself, with or without IsAddOnLoadable.
fresh({ loadableApi = false, theirs = UNTICKED })
check(ns.agc.standingDown == false and ns.agc.saw.charLoadable == nil, "F: no IsAddOnLoadable, state 0: not standing down")
fresh({ loadableApi = false, theirs = { loadable = true, enabled = 2 } })
check(ns.agc.standingDown == true, "F: no IsAddOnLoadable, state 2: standing down")

-- Ticked, but the per-character loadable says no.
fresh({ theirs = { loadable = true, enabled = 2, charLoadable = false } })
check(Asked("IsAddOnLoadable", "LFGModern", GUID), "F: asks C_AddOns.IsAddOnLoadable(\"LFGModern\", guid)")
check(ns.agc.standingDown == false and AdventureGuideClassic_GroupFinder ~= nil,
	"F: state 2 but not loadable for this character: the module runs")

-- An IsAddOnLoadable that raises or answers a non-boolean is ignored.
fresh({ theirs = { loadable = true, enabled = 2 }, loadableApi = function() error("boom") end })
check(ns.agc.standingDown == true and ns.agc.saw.charLoadable == nil, "F: IsAddOnLoadable raises: state decides")
fresh({ theirs = { loadable = true, enabled = 2 }, loadableApi = function() return nil end })
check(ns.agc.standingDown == true and ns.agc.saw.charLoadable == nil, "F: IsAddOnLoadable answers nil: state decides")
fresh({ theirs = UNTICKED, loadableApi = function() return 1 end })
check(ns.agc.standingDown == false, "F: IsAddOnLoadable answers a number, state 0: not standing down")

-- The chat line is one sentence for the player, the same whether the standalone
-- copy loaded first or is about to. What the guard read is /agcgroup's to print.
local OFF = "Adventure Guide: Group Finder is off because LFGModern is installed and running,"
	.. " so only one of them runs; disable LFGModern to use this one."
local ON = "Adventure Guide: Group Finder is on."

local function HasDetail(line)
	return line:find("loaded ", 1, true) ~= nil or line:find("state ", 1, true) ~= nil
		or line:find("loadable ", 1, true) ~= nil or line:find("for this character", 1, true) ~= nil
		or line:find("folder", 1, true) ~= nil
end

for label, world in pairs({
	["not loaded yet"] = { theirs = { loadable = true, reason = "", enabled = 2 } },
	["loaded first"] = { theirsLoaded = true, theirs = { loadable = true, enabled = 0 } },
}) do
	fresh(world)
	Fire("ADDON_LOADED", ADDON)
	Fire("PLAYER_LOGIN")
	check(#prints == 1 and prints[1] == OFF, "F: chat line, " .. label .. " (" .. tostring(prints[1]) .. ")")
	check(#prints == 1 and not HasDetail(prints[1]), "F: chat line, " .. label .. ": none of what the guard read")
	check(#prints == 1 and prints[1]:find("\n", 1, true) == nil, "F: chat line, " .. label .. ": one line")
	Fire("PLAYER_LOGIN")
	check(#prints == 1, "F: chat line, " .. label .. ": once per login")
end

fresh({ theirs = { loadable = true, reason = "", enabled = 2 } })
check(ns.agc.standingDown == true, "F: on for this character, not loaded yet: standing down")
check(AdventureGuideClassic_GroupFinder == nil, "F: on for this character, not loaded yet: exports nothing")

-- Loaded is loaded, whatever the enable state says.
fresh({ theirsLoaded = true, theirs = { loadable = true, enabled = 0 } })
check(ns.agc.standingDown == true, "F: already loaded, enable state 0: standing down")
fresh({ theirsLoaded = true, theirs = { loadable = false, reason = "DISABLED", enabled = 0 } })
check(ns.agc.standingDown == true, "F: already loaded, not loadable: standing down")

-- Ticked, but it will not load.
for _, reason in ipairs({ "MISSING", "INTERFACE_VERSION", "DEP_MISSING" }) do
	fresh({ theirs = { loadable = false, reason = reason, enabled = 2 } })
	check(ns.agc.standingDown == false and AdventureGuideClassic_GroupFinder ~= nil,
		"F: on but not loadable (" .. reason .. "): the module runs")
end

-- Clients without C_AddOns.GetAddOnEnableState: the old global takes the
-- character first, and by name, since it predates GUIDs.
fresh({ enableApi = "global", loadableApi = false, theirs = UNTICKED })
check(Asked("EnableState", "LFGModern", "Tester"), "F: old global: called as GetAddOnEnableState(name, \"LFGModern\")")
check(ns.agc.standingDown == false, "F: old global, off for this character: not standing down")
fresh({ enableApi = "global", loadableApi = false, theirs = { loadable = true, enabled = 2 } })
check(ns.agc.standingDown == true, "F: old global, on for this character: standing down")

-- Neither: loadable decides, as it used to.
fresh({ enableApi = "none", loadableApi = false, theirs = UNTICKED })
check(count("EnableState") == 0 and ns.agc.standingDown == true, "F: no GetAddOnEnableState, loadable: standing down")
fresh({ enableApi = "none", loadableApi = false, theirs = { loadable = false, reason = "DISABLED" } })
check(ns.agc.standingDown == false, "F: no GetAddOnEnableState, not loadable: not standing down")

-- The GUID not known yet: ask without a character, where 1 is "on for some".
-- Never the name, which answers 2 whatever is ticked.
for _, guid in ipairs({ false, "", 7 }) do
	local label = "F: GUID " .. (guid == false and "nil" or guid == "" and "\"\"" or "not a string")
	fresh({ guid = guid, theirs = { loadable = true, enabled = 0, enabledAny = 0 } })
	check(count("EnableState") == 1 and Asked("EnableState", "LFGModern", nil), label .. ": asks without a character")
	check(count("IsAddOnLoadable") == 0, label .. ": does not ask IsAddOnLoadable")
	check(ns.agc.saw.guid == false, label .. ": agc.saw says the GUID was not known")
	check(ns.agc.standingDown == false, label .. ", off for everyone: not standing down")
	fresh({ guid = guid, theirs = { loadable = true, enabled = 0, enabledAny = 1 } })
	check(ns.agc.standingDown == true, label .. ", on for some characters: standing down")
end

-- The old global, with the name not known yet: asks without a character.
for _, player in ipairs({ false, "", "Unknown" }) do
	local label = "F: old global, player name " .. (player == false and "nil" or "\"" .. player .. "\"")
	fresh({ enableApi = "global", loadableApi = false, player = player, theirs = { loadable = true, enabled = 0, enabledAny = 0 } })
	check(count("EnableState") == 1 and Asked("EnableState", "LFGModern", nil), label .. ": asks without a character")
	check(ns.agc.standingDown == false, label .. ", off for everyone: not standing down")
	fresh({ enableApi = "global", loadableApi = false, player = player, theirs = { loadable = true, enabled = 0, enabledAny = 1 } })
	check(ns.agc.standingDown == true, label .. ", on for some characters: standing down")
end

-- A GetAddOnEnableState that raises or answers nonsense: loadable decides.
fresh({ loadableApi = false, theirs = UNTICKED, before = function() C_AddOns.GetAddOnEnableState = function() error("boom") end end })
check(ns.agc.standingDown == true, "F: GetAddOnEnableState raises: loadable decides")
fresh({ loadableApi = false, theirs = UNTICKED, before = function() C_AddOns.GetAddOnEnableState = function() return nil end end })
check(ns.agc.standingDown == true, "F: GetAddOnEnableState answers nil: loadable decides")
fresh({ theirs = UNTICKED, before = function() C_AddOns.GetAddOnEnableState = function() error("boom") end end })
check(ns.agc.standingDown == false, "F: GetAddOnEnableState raises: IsAddOnLoadable for the character still decides")

-- The renamed folder goes through the same test, asked about by its folder name.
fresh({ renamed = { folder = "LFGModern-role-filter", title = TITLED, loaded = false, loadable = true, reason = "", enabled = 0, enabledAny = 1 } })
check(ns.agc.standingDown == false and AdventureGuideClassic_GroupFinder ~= nil,
	"F: renamed folder off for this character: the module runs")
check(Asked("EnableState", "LFGModern-role-filter", GUID) and ns.agc.saw.name == "LFGModern-role-filter",
	"F: renamed folder: asked about by its folder name")
fresh({ renamed = { folder = "LFGModern-role-filter", title = TITLED, loaded = false, loadable = true, enabled = 2 } })
check(ns.agc.standingDown == true, "F: renamed folder on for this character: standing down")
fresh({ renamed = { folder = "LFGModern-role-filter", title = TITLED, loaded = true, loadable = true, enabled = 0 } })
check(ns.agc.standingDown == true, "F: renamed folder already loaded, enable state 0: standing down")
fresh({ renamed = { folder = "LFGModern-role-filter", title = TITLED, loaded = false, loadable = false, reason = "MISSING", enabled = 2 } })
check(ns.agc.standingDown == false, "F: renamed folder on but not loadable: not standing down")

---------------------------------------------------------------------------
-- G: /agcgroup. Running, it is /lfgmodern plus "status". Standing down, it only
-- says so. Either way it prints what the guard read, when asked.
---------------------------------------------------------------------------

-- Loads the module, logs in, and replaces whatever owns /lfgmodern with a spy.
local slashed
local function Slash(world)
	fresh(world)
	Fire("ADDON_LOADED", ADDON)
	Fire("PLAYER_LOGIN")
	prints, slashed = {}, {}
	SlashCmdList.LFGMODERN = function(message)
		slashed[#slashed + 1] = message
	end
	return SlashCmdList.AGCGROUP
end

local function NoGUID(label)
	for _, line in ipairs(prints) do
		check(line:find(GUID, 1, true) == nil and line:find("\n", 1, true) == nil, label .. ": one line each, without the GUID")
	end
end

-- Running, alone.
local agcgroup = Slash({ theirs = nil })
agcgroup("")
agcgroup("options")
check(SameList(slashed, { "", "options" }) and #prints == 0, "G: running: /agcgroup does what /lfgmodern does")
agcgroup(" Status")
check(#slashed == 2, "G: running: /agcgroup status does not reach /lfgmodern")
check(#prints == 2 and prints[1] == ON, "G: running: /agcgroup status says it is on (" .. tostring(prints[1]) .. ")")
check(prints[2] == "Adventure Guide: Group Finder found no standalone LFGModern.",
	"G: running, alone: says none was found (" .. tostring(prints[2]) .. ")")

-- Running, with the standalone copy unticked for this character.
agcgroup = Slash({ theirs = UNTICKED })
agcgroup("status")
check(#prints == 2 and prints[1] == ON, "G: running, standalone unticked: says it is on")
check(prints[2] == "Adventure Guide: Group Finder saw LFGModern in folder \"LFGModern\" (found by its folder name):"
	.. " loaded false, state 0, loadable true, for this character false.",
	"G: running, standalone unticked: what the guard read (" .. tostring(prints[2]) .. ")")
NoGUID("G: running, standalone unticked")

-- Standing down, the standalone copy loaded first: status, whatever is typed.
for _, message in ipairs({ "", "status", "options" }) do
	local label = "G: standing down, /agcgroup " .. message
	agcgroup = Slash({ theirsLoaded = true, theirs = { loadable = true, enabled = 2 } })
	check(type(agcgroup) == "function", label .. ": registered")
	agcgroup = agcgroup or function() end
	agcgroup(message)
	check(#slashed == 0, label .. ": does not reach the standalone copy's /lfgmodern")
	check(#prints == 2 and prints[1] == OFF, label .. ": says it is off (" .. tostring(prints[1]) .. ")")
	check(prints[2] == "Adventure Guide: Group Finder saw LFGModern in folder \"LFGModern\" (found by its folder name):"
		.. " loaded true, state 2, loadable true, for this character true.",
		label .. ": what the guard read (" .. tostring(prints[2]) .. ")")
	check(count("LoadAddOn") == 0 and AdventureGuideClassic_GroupFinder == nil, label .. ": loads and exports nothing")
	NoGUID(label)
end

-- Standing down for a renamed folder that has not loaded yet, GUID not known.
agcgroup = Slash({ guid = false, renamed = { folder = "LFGModern-role-filter", title = TITLED, loaded = false, loadable = true, enabled = 2 } })
agcgroup = agcgroup or function() end
agcgroup("")
check(#prints == 2 and prints[1] == OFF, "G: standing down, renamed folder: says it is off")
check(prints[2] == "Adventure Guide: Group Finder saw LFGModern in folder \"LFGModern-role-filter\" (found by its title):"
	.. " loaded false, state 2, loadable true, for this character unknown.",
	"G: standing down, renamed folder: what the guard read (" .. tostring(prints[2]) .. ")")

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
