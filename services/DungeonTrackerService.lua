--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	What the on-screen dungeon tracker draws, and nothing about how it draws it:
	which instance the player is in, its bosses in journal order, and a listener
	list fired when defeat state changes.

	Kept free of frames so the smoke test can drive all of it headless.
]]
DungeonTrackerService = { }

local DEFAULT_PORTRAIT = "Interface/EncounterJournal/UI-EJ-BOSS-Default"

local previewName = nil
local listeners = { }

--[[
	Matched by exact name against the filtered lists, as
	AdventureGuideNavigationService.AutoNavigateToCurrentInstance does. The filtered
	lists are also what kill detection marks, so an instance found any other way
	would never tick.
]]
local function FindInstanceByName(instanceName)
	return (InstanceService.FindFilteredInstance(instanceName))
end

--[[
	Test seam for the /run preview helper: pretend to be inside this instance.
	nil goes back to asking the client. A name this client does not show clears the
	preview rather than leaving the tracker blind to the real instance, and returns
	false so the helper can say so.
]]
function DungeonTrackerService.SetPreviewInstance(instanceName)
	local found = instanceName == nil or FindInstanceByName(instanceName) ~= nil
	previewName = found and instanceName or nil
	DungeonTrackerService.NotifyChanged()
	return found
end

function DungeonTrackerService.GetCurrentInstance()
	if previewName then
		return FindInstanceByName(previewName)
	end
	local instanceName, instanceType = GetInstanceInfo()
	if instanceType ~= "party" and instanceType ~= "raid" then
		return nil
	end
	return FindInstanceByName(instanceName)
end

--[[
	One row per boss, in journal order. A boss the player has not discovered gets
	the journal's own "???" and default portrait here, so no consumer can reveal it
	by accident.
]]
function DungeonTrackerService.GetRows(instance)
	local rows = { }
	local defeatedCount = 0
	if not instance then return rows, 0, 0 end
	for _, encounter in ipairs(instance) do
		if type(encounter) == "table" and encounter.name then
			local discovered = DiscoveryService.IsDiscovered(instance.name, encounter) and true or false
			local defeated = encounter.defeated == 1
			if defeated then defeatedCount = defeatedCount + 1 end
			table.insert(rows, {
				encounter = encounter,
				name = discovered and encounter.name or DiscoveryService.UNKNOWN_NAME,
				portrait = (discovered and encounter.portrait) or DEFAULT_PORTRAIT,
				defeated = defeated,
				discovered = discovered,
			})
		end
	end
	return rows, defeatedCount, #rows
end

function DungeonTrackerService.RegisterListener(fn)
	if type(fn) == "function" then
		table.insert(listeners, fn)
	end
end

--[[
	Defeat state changed somewhere: a kill, an instance reset, a reset of
	everything, the login hydrate, or discovery mode switching.

	Called from inside the kill handlers, so a listener's error must not escape:
	it would skip the rest of the kill path (the toast, the journal's refresh
	flag) and every listener after it. Each call is pcall'd and a failure is
	handed to the client's error handler, so it still surfaces as a Lua error
	popup rather than being swallowed.
]]
function DungeonTrackerService.NotifyChanged()
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn)
		if not ok then
			local handler = geterrorhandler and geterrorhandler()
			if handler then handler(err) end
		end
	end
end
