--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

LockoutService = { }

--[[
	Which raids this character is saved to this week, for Suggested Content.

	Read through Compat.GetSavedInstances, so on a client without the saved-instance
	API every answer is nil and the page is what it was before lockouts existed --
	never "not saved" on the strength of an API that is not there.

	Only raid lockouts count. A TBC heroic dungeon lockout says nothing about the
	normal version the journal is showing, and an expired lockout the client still
	lists is not a lockout.
]]

--[[
	The client's name for a raid against ours, where they differ. Everything else is
	matched by name, ignoring case ("The Temple of Atal'Hakkar" against our
	"Atal'hakkar"). Keys and values are lower case.

	- "Ahn'Qiraj Temple" is the client's name for what the journal calls the Temple
	  of Ahn'Qiraj.
	- "Tempest Keep" is the instance The Eye is in.
	- "Hyjal Summit" is the client's name for The Battle for Mount Hyjal on TBC. On
	  Forever it is the name of Forever's own raid, which the exact match finds first;
	  the alias only ever reaches the TBC raid, which Forever does not list.
	- "Sunken Temple" is Season of Discovery's raid in The Temple of Atal'hakkar.

	Onyxia's Lair matches by name, though our file for it is not registered at
	present (see data/Data.xml), so nothing asks about it. A saved name that matches
	none of ours is simply a raid this addon does not list.
]]
local ALIASES = {
	["ahn'qiraj temple"] = "temple of ahn'qiraj",
	["tempest keep"] = "the eye",
	["hyjal summit"] = "the battle for mount hyjal",
	["sunken temple"] = "the temple of atal'hakkar",
}

local function Matches(clientName, ourName)
	local client, ours = clientName:lower(), ourName:lower()
	return client == ours or ALIASES[client] == ours
end

--[[
	Whether the server has answered this session. The API being there is not enough:
	until the answer to a RequestRaidInfo arrives, the client's list is empty or left
	over, and reading it as "not saved" would be a guess. So nothing is known until
	UPDATE_INSTANCE_INFO has arrived at least once after a request.
]]
local requested, answered = false, false

function LockoutService.IsAvailable()
	return answered and Compat.GetSavedInstances() ~= nil
end

-- Bosses still up this lockout, or nil when the client does not say.
local function BossesLeft(numEncounters, progress)
	if not (numEncounters and progress) or numEncounters <= 0 then return nil end
	return math.max(numEncounters - progress, 0)
end

--[[
	{ saved = true, resetsIn = seconds, bossesLeft = n } for a raid this character is
	saved to (bossesLeft nil when the client does not report progress),
	{ saved = false } for one it is not, and nil when the client cannot say -- no
	API, or no answer from the server yet. Read fresh each time: the list is a few
	entries and the client already holds it.
]]
function LockoutService.Get(instanceName)
	if not answered then return nil end
	local saved = Compat.GetSavedInstances()
	if not saved then return nil end
	if not instanceName then return { saved = false } end
	for _, entry in ipairs(saved) do
		if entry.isRaid and entry.locked and Matches(entry.name, instanceName) then
			return { saved = true, resetsIn = entry.resetsIn,
				bossesLeft = BossesLeft(entry.numEncounters, entry.encounterProgress) }
		end
	end
	return { saved = false }
end

--[[
	Ask the server for a fresh list. Called when the character enters the world and
	when Suggested Content is opened -- never from the ranking, because the answer
	redraws the page, and a redraw that asked again would never stop.
]]
function LockoutService.Request()
	if Compat.RequestSavedInstances() then requested = true end
end

local listeners = { }

function LockoutService.RegisterChangeListener(listener)
	if type(listener) == "function" then
		table.insert(listeners, listener)
	end
end

local eventFrame = CreateFrame("Frame")
Compat.RegisterEvents(eventFrame, "PLAYER_ENTERING_WORLD", "UPDATE_INSTANCE_INFO")
eventFrame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_ENTERING_WORLD" then
		LockoutService.Request()
		return
	end
	-- An update nobody asked for yet says nothing this session can rely on.
	if not requested then return end
	answered = true
	for _, listener in ipairs(listeners) do
		listener()
	end
end)
