--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV

The retail portrait for a boss, drawn see-through over the portrait studio's guide
box so a new shot can be lined up against it. The box is the 128x64 canvas scaled,
and retail portraits are 128x64, so the texture simply fills it.

Data is PortraitGuides (data/PortraitGuides.lua). Settings persist in
SavedVariables.PortraitGuide = { enabled, alpha }. SavedVariables is bound after
the files load, so it is read on use, and until then the choice is kept in memory.
Nothing here errors when Attach was never called or a boss has no entry.
]]
select(2, ...).SetupGlobalFacade()

PortraitGuide = { }

local DEFAULT_ALPHA = 0.5

local texture      -- the overlay, once Attach has run
local currentID    -- last encounter asked for, so a toggle can redraw it
local memory = { enabled = true, alpha = DEFAULT_ALPHA }

local function Settings()
	if SavedVariables then
		SavedVariables.PortraitGuide = SavedVariables.PortraitGuide or { }
		local stored = SavedVariables.PortraitGuide
		-- Carry over anything chosen before SavedVariables existed.
		if stored.enabled == nil then stored.enabled = memory.enabled end
		if stored.alpha == nil then stored.alpha = memory.alpha end
		return stored
	end
	return memory
end

local function Clamp(a)
	a = tonumber(a) or DEFAULT_ALPHA
	if a < 0 then return 0 end
	if a > 1 then return 1 end
	return a
end

function PortraitGuide.Get(encounterID)
	return PortraitGuides and PortraitGuides[encounterID] or nil
end

function PortraitGuide.IsEnabled()
	return Settings().enabled ~= false
end

function PortraitGuide.GetAlpha()
	return Clamp(Settings().alpha)
end

local function Refresh()
	if not texture then return end
	local entry = currentID and PortraitGuide.Get(currentID)
	if entry and PortraitGuide.IsEnabled() then
		texture:SetTexture(entry.file)
		texture:SetAlpha(PortraitGuide.GetAlpha())
		texture:Show()
	else
		texture:Hide()
	end
end

--[[
	The texture is on the ARTWORK layer of the guide frame: above the model (the
	guide frame itself sits over it) and below the guide's own outlines, tick and
	crown line, which are all OVERLAY. So the measuring lines stay readable on top
	of the portrait. The guide frame takes no mouse and is hidden while shooting,
	and a child texture hides with it.
]]
function PortraitGuide.Attach(guideFrame)
	if not guideFrame or not guideFrame.CreateTexture then return end
	texture = guideFrame:CreateTexture(nil, "ARTWORK")
	texture:SetAllPoints(guideFrame)
	texture:Hide()
	Refresh()
end

function PortraitGuide.SetEncounter(encounterID)
	currentID = encounterID
	Refresh()
	return PortraitGuide.Get(encounterID)
end

function PortraitGuide.SetEnabled(enabled)
	Settings().enabled = enabled and true or false
	memory.enabled = enabled and true or false
	Refresh()
end

function PortraitGuide.SetAlpha(alpha)
	alpha = Clamp(alpha)
	Settings().alpha = alpha
	memory.alpha = alpha
	Refresh()
end

_G.AGC_PortraitGuide = function(encounterID)
	local entry = PortraitGuide.Get(encounterID)
	if not entry then
		print("[AGC] no portrait guide for encounter " .. tostring(encounterID))
		return
	end
	print(("[AGC] guide %s: file %s, retail boss %s (%s), match %s"):format(
		tostring(encounterID), tostring(entry.file), entry.boss, entry.name, entry.match))
end
