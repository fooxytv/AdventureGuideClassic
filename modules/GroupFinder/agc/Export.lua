-- Adventure Guide's, not upstream's. Loads last (see GroupFinder.xml), so the
-- whole module exists by now.
--
-- Running: adds /agcgroup next to /lfgmodern, and exports
-- AdventureGuideClassic_GroupFinder for Adventure Guide to feature-detect.
-- Standing down (see agc/Guard.lua): exports nothing, undoes the two things our
-- files did to a standalone LFGModern that loaded first, and says once why this
-- one is off.
--
-- /agcgroup          running: what /lfgmodern does. Standing down: the status.
-- /agcgroup status   whether this one is on, and what agc/Guard.lua read.

local addonName, ns = ...
local agc = ns.agc

local function IsNumberList(list)
	for _, value in ipairs(list) do
		if type(value) ~= "number" then
			return false
		end
	end
	return true
end

-- Opens the window on search results for a category, narrowed to some of its
-- activities. It sends a search, so call it from a click.
--   categoryID   number, or nil for the category of activityIDs[1]
--   activityIDs  array of activity IDs, or nil or empty for the whole category
-- Both nil: just opens the window on its search panel and sends no search.
-- Returns true when the window opened on its search panel; otherwise false and
-- "bad-arguments", "unknown-activity" or "unavailable".
-- IDs rather than an instance name: Adventure Guide already matches its instances
-- to Blizzard's activities, and this module has no instance data.
local function FindGroup(categoryID, activityIDs)
	if categoryID ~= nil and type(categoryID) ~= "number" then
		return false, "bad-arguments"
	end
	if activityIDs ~= nil and (type(activityIDs) ~= "table" or not IsNumberList(activityIDs)) then
		return false, "bad-arguments"
	end

	-- Both nil: Adventure Guide could not match a dungeon to an activity. Open on
	-- the search tab as it stands and send nothing.
	if categoryID == nil and activityIDs == nil then
		if not (ns.Compat.IsForever() and C_LFGInfo.CanPlayerUsePremadeGroup()) then
			return false, "unavailable"
		end
		if not ns.Open("search") then
			return false, "unavailable"
		end
		return true
	end

	activityIDs = activityIDs or {}

	if categoryID == nil then
		if activityIDs[1] == nil then
			return false, "bad-arguments"
		end
		local info = C_LFGList.GetActivityInfoTable(activityIDs[1])
		categoryID = info and info.categoryID
		if not categoryID then
			return false, "unknown-activity"
		end
	end

	-- The two halves of Core.lua's CanOpen, checked first so that no search is
	-- sent for a window that cannot open.
	if not (ns.Compat.IsForever() and C_LFGInfo.CanPlayerUsePremadeGroup()) then
		return false, "unavailable"
	end

	-- What ns.OpenQuest does, for activities rather than a quest.
	local state = ns.state
	state.categoryID = categoryID
	state.questID = nil
	state.filter = {}
	ns.Model.SetMany(state.filter, activityIDs, true)
	-- Open first: it can still refuse (the Blizzard finder fails to load), and a
	-- search must not go out for a window that did not show. The window is up by
	-- the time the server answers, and UpdateResults redraws it as "searching".
	if not ns.Open("search") then
		return false, "unavailable"
	end
	ns.UI.StartSearch()
	local panel = ns.UI.panels and ns.UI.panels.search
	if panel and panel.UpdateResults then
		panel:UpdateResults()
	end
	return true
end

local OFF = "Adventure Guide: Group Finder is off because LFGModern is installed and running,"
	.. " so only one of them runs; disable LFGModern to use this one."

-- Whether this one is on, then what agc/Guard.lua read, so a wrong stand-down can
-- be told from one paste.
local function PrintStatus()
	print(agc.standingDown and OFF or "Adventure Guide: Group Finder is on.")
	local saw = agc.saw
	if saw == nil then
		print("Adventure Guide: Group Finder found no standalone LFGModern.")
		return
	end
	print(("Adventure Guide: Group Finder saw LFGModern in folder \"%s\" (found by its %s):"
		.. " loaded %s, state %s, loadable %s, for this character %s."):format(
		tostring(saw.name), saw.matched == "title" and "title" or "folder name",
		tostring(saw.loaded), tostring(saw.state), tostring(saw.loadable),
		saw.guid and tostring(saw.charLoadable) or "unknown"))
end

-- /agcgroup under a key of its own, never as a second name for /lfgmodern: when
-- this one stands down, that handler is the standalone copy's. It registers only
-- SLASH_LFGMODERN1 and SlashCmdList.LFGMODERN, so AGCGROUP collides with nothing.
_G.SLASH_AGCGROUP1 = "/agcgroup"

if not agc.standingDown then
	SlashCmdList.AGCGROUP = function(message)
		if (message or ""):lower():match("^%s*status") then
			PrintStatus()
		else
			SlashCmdList.LFGMODERN(message)
		end
	end
	_G.AdventureGuideClassic_GroupFinder = {
		apiVersion = 1,
		FindGroup = FindGroup,
	}
	return
end

-- Nothing here to open, so whatever is typed after it, /agcgroup only reports.
SlashCmdList.AGCGROUP = function()
	PrintStatus()
end

-- Our SlashCommands.lua replaced its handler.
if agc.theirSlash then
	SlashCmdList.LFGMODERN = agc.theirSlash
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" then
		if name == addonName then
			-- Our saved variables have just replaced its LFGModernDB.
			if agc.theirDB ~= nil then
				LFGModernDB = agc.theirDB
			end
			self:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "PLAYER_LOGIN" then
		-- One sentence for the player. /agcgroup has what agc/Guard.lua read.
		print(OFF)
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)
