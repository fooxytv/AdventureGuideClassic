--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

local dungeons = { }
local raids = { }

InstanceService = { }

function InstanceService.AddDungeon(dungeon)
	table.insert(dungeons, dungeon)
end

function InstanceService.AddRaid(raid)
	table.insert(raids, raid)
end

function InstanceService.GetExpansionFilter()
	return SavedVariables.ExpansionFilter or "classic"
end

function InstanceService.SetExpansionFilter(filter)
	SavedVariables.ExpansionFilter = filter
	-- The filter decides which instances the tracker can find, so redraw it.
	DungeonTrackerService.NotifyChanged()
end

function InstanceService.GetDifficulty()
	return SavedVariables.Difficulty or "normal"
end

function InstanceService.SetDifficulty(difficulty)
	SavedVariables.Difficulty = difficulty
end

--[[
	Every registered instance, before any filtering. ForeverContentService needs the
	raw set to decide whether the client's journal agrees with our data, and the
	portrait studio needs it to reach Forever's bosses from an Era client, where
	every filtered list leaves them out by design.
]]
function InstanceService.GetAllInstances()
	local all = { }
	for _, dungeon in ipairs(dungeons) do table.insert(all, dungeon) end
	for _, raid in ipairs(raids) do table.insert(all, raid) end
	return all
end

--[[
	Whether an instance was registered as a raid. For the portrait studio's
	Dungeons and Raids tabs, which list every instance unfiltered and so cannot ask
	FindFilteredInstance -- and cannot go by name, since Season of Discovery's
	raids share theirs with Era dungeons.
]]
function InstanceService.IsRaid(instance)
	for _, raid in ipairs(raids) do
		if raid == instance then return true end
	end
	return false
end

--[[
	Whether this client has the boss. An encounter may carry a client tag under
	`filter` or `seasonFilter`, read in the same order as loot: "forever" for a boss only Forever
	has, "noforever" for one Forever removed or merged. Anything else, untagged
	included, is on every client that has the instance, which is every encounter
	written before the tags existed.

	Only those two tags are read. An encounter-level "sod" or "tbc" would mean
	something different from the instance-level tag of the same name, so it is not
	invented here; add it when a boss needs it.
]]
function InstanceService.IsEncounterIncluded(encounter)
	if type(encounter) ~= "table" then return false end
	local filterType = encounter.seasonFilter or encounter.filter
	if filterType == "forever" then
		return Compat.isForever
	elseif filterType == "noforever" then
		return not Compat.isForever
	end
	return true
end

--[[
	The instance's bosses this client has, in journal order: what to walk instead
	of ipairs(instance) wherever a boss is shown, counted or detected. A new list
	each call, holding the instance's own encounter tables.

	Not used where every boss is wanted on purpose: the portrait studio, and
	clearing defeats (a reset clears a boss this client cannot see, harmlessly).
]]
function InstanceService.GetEncounters(instance)
	local encounters = { }
	if type(instance) ~= "table" then return encounters end
	for _, encounter in ipairs(instance) do
		if InstanceService.IsEncounterIncluded(encounter) then
			table.insert(encounters, encounter)
		end
	end
	return encounters
end

--[[
	Forever has its own instance list, so the client's journal decides what shows
	rather than our season tags. The tags still rule out content that cannot be there
	under any reading -- Season of Discovery instances and TBC instances -- because
	those are ours to know and the journal id for a SoD instance is borrowed from the
	vanilla instance it reuses, so it would otherwise match.
]]
local function ShouldIncludeOnForever(instance, filterType)
	if filterType == "exclusive" or filterType == "sod" then return false end
	if filterType == "tbc" then return false end
	return ForeverContentService.HasInstance(instance)
end

--[[
	ignoreUserFilter leaves out the journal's expansion browse filter and keeps only
	what the client and season allow: what the player can be standing in, as
	opposed to what the journal is currently browsing.
]]
local function ShouldIncludeInstance(instance, ignoreUserFilter)
	local filterType = instance.seasonFilter or "all"

	--[[
		Forever's own instances. Checked ahead of everything else so the tag can never
		leak onto a client that does not have the content -- on Era, SoD and TBC it is
		an unrecognised tag, and unrecognised tags fall through to "show".
	]]
	if filterType == "forever" then
		return Compat.isForever
	end

	if Compat.isForever then
		return ShouldIncludeOnForever(instance, filterType)
	end

	local activeSeason = Compat.GetActiveSeason()
	local isTBC = Compat.isTBC
	local userFilter = not ignoreUserFilter and InstanceService.GetExpansionFilter() or nil

	if filterType == "tbc" and not isTBC then
		return false
	end

	if userFilter == "classic" then
		if filterType == "tbc" then
			return false
		end
	elseif userFilter == "tbc" then
		if filterType ~= "tbc" then
			return false
		end
	end

	if filterType == "exclusive" and activeSeason ~= 2 then
		return false
	elseif filterType == "restricted" and activeSeason == 2 then
		return false
	end

	return true
end

--[[
	Instances are listed by the name the player actually sees.

	Registration order is by file name, which is close but not the same: Stormwind
	Stockade lives in The_Stockade.lua, and Forever's instances are registered after
	the vanilla ones, so both land in the wrong place without this.
]]
local function ByDisplayName(a, b)
	return (a.name or "") < (b.name or "")
end

function InstanceService.GetDungeons()
	local filteredDungeons = { }
	for _, dungeon in ipairs(dungeons) do
		if ShouldIncludeInstance(dungeon) then
			table.insert(filteredDungeons, dungeon)
		end
	end
	table.sort(filteredDungeons, ByDisplayName)
	return filteredDungeons
end

function InstanceService.GetRaids()
	local filteredRaids = { }
	for _, raid in ipairs(raids) do
		if ShouldIncludeInstance(raid) then
			table.insert(filteredRaids, raid)
		end
	end
	table.sort(filteredRaids, ByDisplayName)
	return filteredRaids
end

--[[
	The instance this client shows under that name, and whether it is a raid. Only
	the filtered lists: on SoD, Blackfathom Deeps, Gnomeregan and The Temple of
	Atal'hakkar exist both as an Era dungeon and as a SoD raid, and only one of each
	pair belongs to the client.
]]
function InstanceService.FindFilteredInstance(name)
	if not name then return nil end
	for _, dungeon in ipairs(InstanceService.GetDungeons()) do
		if dungeon.name == name then return dungeon, false end
	end
	for _, raid in ipairs(InstanceService.GetRaids()) do
		if raid.name == name then return raid, true end
	end
	return nil
end

--[[
	GetDungeons and GetRaids without the journal's expansion browse filter: what
	this client and season have, for kill detection and resets, which are about
	where the player is rather than what the journal is browsing.
]]
local function ClientList(list)
	local out = { }
	for _, instance in ipairs(list) do
		if ShouldIncludeInstance(instance, true) then
			table.insert(out, instance)
		end
	end
	table.sort(out, ByDisplayName)
	return out
end

function InstanceService.GetClientDungeons()
	return ClientList(dungeons)
end

function InstanceService.GetClientRaids()
	return ClientList(raids)
end

--[[
	FindFilteredInstance without the journal's expansion browse filter: the instance
	this client and season have under that name, and whether it is a raid. For
	where the player is standing, which a TBC player browsing only TBC content is
	still free to be in The Deadmines. The SoD twins resolve as they do above, since
	that is the season's rule, not the browse filter's.
]]
function InstanceService.FindClientInstance(name)
	if not name then return nil end
	for _, dungeon in ipairs(InstanceService.GetClientDungeons()) do
		if dungeon.name == name then return dungeon, false end
	end
	for _, raid in ipairs(InstanceService.GetClientRaids()) do
		if raid.name == name then return raid, true end
	end
	return nil
end

--[[
	FindFilteredInstance, falling back to every registered instance for a name the
	filters hide. The second value says which list it came from.
]]
function InstanceService.ResolveInstance(name)
	local instance, isRaid = InstanceService.FindFilteredInstance(name)
	if instance then return instance, isRaid end
	for _, dungeon in ipairs(dungeons) do
		if dungeon.name == name then return dungeon, false end
	end
	for _, raid in ipairs(raids) do
		if raid.name == name then return raid, true end
	end
	return nil
end

function InstanceService.GetInstanceByName(name)
	for _, dungeon in ipairs(dungeons) do
		if dungeon.name == name then return dungeon end
	end
	for _, raid in ipairs(raids) do
		if raid.name == name then return raid end
	end
	return nil
end
