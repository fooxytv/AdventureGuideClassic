--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

ProfessionService = { }

--[[
	Crafting stations that stand inside a dungeon, for Suggested Content: the Black
	Anvil in Blackrock Depths, say, is a reason for a blacksmith to go there that has
	nothing to do with its loot.

	The stations are a short fixed list in data/ProfessionStations.lua, registered
	here. A station is offered when the character has its profession at minSkill or
	above, the client shows the instance, and the station's client tag passes.

	Professions come from Compat.GetProfessions, whose names are the client's own
	localised strings. They are compared with the English names in the data, ignoring
	case. That works on an English client; on any other "Forgeron" never equals
	"Blacksmithing", and the page simply offers no station -- it never offers a wrong
	one. A translation table would be a localisation system for one line of the page.
]]

local stations = { }

function ProfessionService.Register(list)
	for _, station in ipairs(list or { }) do
		table.insert(stations, station)
	end
end

function ProfessionService.GetStations()
	return stations
end

-- The character's professions, { [name] = rank }; empty when the client cannot say.
function ProfessionService.Get()
	return Compat.GetProfessions()
end

local function SkillIn(ranks, profession)
	local wanted = profession:lower()
	for name, rank in pairs(ranks) do
		if name:lower() == wanted then return rank end
	end
	return nil
end

-- The character's rank in one profession, by its English name; nil without it.
function ProfessionService.GetRank(profession, ranks)
	return SkillIn(ranks or Compat.GetProfessions(), profession)
end

--[[
	Whether this client has the station, by the same tag rule loot uses: `filter` (or
	`seasonFilter`) of "all", "era", "classic", "tbc" and the rest. That rule wants
	an id, which a station does not have, so the instance name stands in for one.
]]
local function OnThisClient(station)
	return AdventureGuideNavigationService.ShouldIncludeLootItem({
		id = station.instance,
		filter = station.filter,
		seasonFilter = station.seasonFilter,
	})
end

local function Usable(station, ranks)
	if not OnThisClient(station) then return false end
	local rank = SkillIn(ranks, station.profession)
	return rank ~= nil and rank >= station.minSkill
end

--[[
	The stations this character can use inside an instance, in the data's order.
	`ranks` is a ProfessionService.Get() the caller already holds: the ranking asks
	about every instance, and reading the whole skill list once per instance is a
	walk of every skill line thirty times over for one page draw.
]]
function ProfessionService.StationsFor(instance, ranks)
	local found = { }
	if type(instance) ~= "table" or not instance.name then return found end
	ranks = ranks or Compat.GetProfessions()
	for _, station in ipairs(stations) do
		if station.instance == instance.name and Usable(station, ranks) then
			found[#found + 1] = station
		end
	end
	return found
end

--[[
	Every station this character can use, with its instance, as { { station, instance } },
	in the data's order -- which is the priority -- and only where this client shows the
	instance. Empty when there is none.
]]
function ProfessionService.UsableStations(ranks)
	ranks = ranks or Compat.GetProfessions()
	local found = { }
	for _, station in ipairs(stations) do
		if Usable(station, ranks) then
			local instance = InstanceService.FindClientInstance(station.instance)
			if instance then
				found[#found + 1] = { station = station, instance = instance }
			end
		end
	end
	return found
end

--[[
	The station for the right-hand card, and its instance: the first of UsableStations.
	nil when there is none.
]]
function ProfessionService.BestStation()
	local best = ProfessionService.UsableStations()[1]
	if not best then return nil end
	return best.station, best.instance
end
