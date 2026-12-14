--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV

The retail portrait for a boss, drawn see-through over the portrait studio's guide
box so a new shot can be lined up against it. The box is the 128x64 canvas scaled,
and retail portraits are 128x64, so the texture simply fills it.

Every boss has a guide, resolved in this order:

  1. a pick: the maintainer's own choice from PortraitGuideCatalog (every retail
     boss portrait), made in the studio's picker and saved per encounter in
     SavedVariables.PortraitGuidePicks = { [encounterID] = fileID }, which
     tools/make_bossportrait.py reads back out of the saved file;
  2. the generated entry in PortraitGuides (data/PortraitGuides.lua);
  3. the generic outline, I.PortraitGuideAverage: a soft average silhouette, so
     even a boss with no retail match shows how big a portrait's subject sits.

A retail file this client does not have draws the generic outline in its place,
and SetEncounter still says it did not load so the label can say so.

Settings persist in SavedVariables.PortraitGuide = { enabled, alpha }.
SavedVariables is bound after the files load, so it and the picks are read on use,
and until then both are kept in memory. Nothing here errors when Attach was never
called, a boss has no entry, or the catalog is not part of this build.
]]
select(2, ...).SetupGlobalFacade()

PortraitGuide = { }

local DEFAULT_ALPHA = 0.5

local texture      -- the overlay, once Attach has run
local probe        -- a hidden texture for asking whether a file loads
local currentID    -- last encounter asked for, so a toggle can redraw it
local loaded       -- true drawn, false the client lacks the file, nil not tried
local known = { }  -- file -> whether it loaded, so each is probed once
local memory = { enabled = true, alpha = DEFAULT_ALPHA }
local memoryPicks = { } -- encounterID -> fileID, until SavedVariables is bound
local generic           -- the fallback entry, made on first use
local catalogIndex, indexedCatalog -- fileID -> catalog entry, for that catalog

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

-- The picks, the same Load/Store way as Settings: memory until SavedVariables
-- exists, then the saved table, with anything picked in between carried over.
local function Picks()
	if SavedVariables then
		local stored = SavedVariables.PortraitGuidePicks
		if type(stored) ~= "table" then
			stored = { }
			SavedVariables.PortraitGuidePicks = stored
		end
		for id, file in pairs(memoryPicks) do
			if stored[id] == nil then stored[id] = file end
		end
		return stored
	end
	return memoryPicks
end

local function Generic()
	generic = generic or { file = I.PortraitGuideAverage, generic = true,
		boss = "Generic outline", match = "generic" }
	return generic
end

-- The catalog entry for a file id, or nil. Indexed once per catalog table.
local function CatalogEntry(file)
	local catalog = PortraitGuideCatalog
	if type(catalog) ~= "table" then return nil end
	if indexedCatalog ~= catalog then
		catalogIndex, indexedCatalog = { }, catalog
		for _, entry in ipairs(catalog) do
			if type(entry) == "table" and entry.file ~= nil then
				catalogIndex[entry.file] = entry
			end
		end
	end
	return catalogIndex[file]
end

-- A pick as a guide entry. Without the catalog, or for a file not in it, the
-- pick still draws; it just has no retail boss name to show.
local function PickEntry(file)
	local found = CatalogEntry(file)
	return { file = file, match = "pick",
		boss = found and found.boss or ("file " .. tostring(file)),
		name = found and found.name or nil }
end

function PortraitGuide.Get(encounterID)
	if encounterID == nil then return nil end
	local pick = Picks()[encounterID]
	if pick then return PickEntry(pick) end
	local entry = PortraitGuides and PortraitGuides[encounterID]
	if entry then return entry end
	return Generic()
end

function PortraitGuide.GetPick(encounterID)
	if encounterID == nil then return nil end
	return Picks()[encounterID]
end

--[[
	The catalog entries whose boss or portrait name contains `text`, ignoring
	case and treating it as plain text (a search for "(" must not be a pattern
	error). Blank text is the whole catalog. In catalog order, which is by boss.
]]
function PortraitGuide.Search(text)
	local found = { }
	local catalog = PortraitGuideCatalog
	if type(catalog) ~= "table" then return found end
	local needle = type(text) == "string" and text:lower():match("^%s*(.-)%s*$") or ""
	for _, entry in ipairs(catalog) do
		if type(entry) == "table" and (needle == ""
			or tostring(entry.boss or ""):lower():find(needle, 1, true)
			or tostring(entry.name or ""):lower():find(needle, 1, true)) then
			found[#found + 1] = entry
		end
	end
	return found
end

function PortraitGuide.IsEnabled()
	return Settings().enabled ~= false
end

function PortraitGuide.GetAlpha()
	return Clamp(Settings().alpha)
end

--[[
	Whether `tex` took `file`. A guide can name a retail file id this client does
	not have, and then draws nothing. SetTexture says so where the client reports
	it (true or false); where it returns nothing, the texture is asked what it now
	holds. A client with neither to ask is given the benefit of the doubt.
]]
local function Took(tex, file)
	local ok = tex:SetTexture(file)
	if ok ~= nil then return ok and true or false end
	local read = tex.GetTextureFileID or tex.GetTexture
	if not read then return true end
	return read(tex) ~= nil
end

local function Refresh()
	loaded = nil
	if not texture then return end
	local entry = currentID and PortraitGuide.Get(currentID)
	if entry and PortraitGuide.IsEnabled() then
		loaded = Took(texture, entry.file)
		known[entry.file] = loaded
		-- A retail file this client lacks would leave the box empty; the generic
		-- outline at least shows the size. `loaded` keeps saying false.
		if not loaded and not entry.generic then Took(texture, Generic().file) end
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
	probe = guideFrame:CreateTexture(nil, "BACKGROUND")
	probe:Hide()
	known = { }
	Refresh()
end

-- Returns the entry, and whether its file loaded: true drawn, false the client
-- lacks it, nil not tried (no entry, the guide off, or Attach not yet run).
function PortraitGuide.SetEncounter(encounterID)
	currentID = encounterID
	Refresh()
	return PortraitGuide.Get(encounterID), loaded
end

-- Whether the guide box is showing a portrait right now.
function PortraitGuide.IsLoaded()
	return loaded == true
end

--[[
	Whether an encounter has a real guide -- a pick or a generated entry, not the
	generic outline -- that this client can draw, without drawing it: for the
	browser's row marker. Each file is tried once on the hidden probe. Before
	Attach there is nothing to try it on, so an entry is taken on trust.
]]
function PortraitGuide.Available(encounterID)
	local entry = PortraitGuide.Get(encounterID)
	if not entry or entry.generic then return false end
	if known[entry.file] == nil and probe then
		known[entry.file] = Took(probe, entry.file)
	end
	return known[entry.file] ~= false
end

--[[
	Draw `file` on `tex` -- a picker thumbnail -- and say whether it loaded. A
	file already found missing is not tried again, and the texture is cleared so
	a reused row does not keep the last one's portrait. The picker calls this only
	for rows scrolled into view, so hundreds of catalog files are never all
	loaded at once.
]]
function PortraitGuide.TryFile(tex, file)
	if not (tex and file ~= nil) then return false end
	if known[file] == false then
		tex:SetTexture(nil)
		return false
	end
	known[file] = Took(tex, file)
	-- A refused file can leave the previous one on a reused thumbnail.
	if not known[file] then tex:SetTexture(nil) end
	return known[file]
end

--[[
	Pick `file` (a catalog file id) as the guide for an encounter, or clear the
	pick with nil or false, which falls back to the generated entry or the generic
	outline. Redraws at once when that encounter is the one showing, so clicking
	down the picker compares each against the model live.
]]
function PortraitGuide.SetPick(encounterID, file)
	if encounterID == nil then return end
	file = file and tonumber(file) or nil
	local stored = Picks()
	stored[encounterID] = file
	memoryPicks[encounterID] = file
	if encounterID == currentID then Refresh() end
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
		tostring(encounterID), tostring(entry.file), tostring(entry.boss),
		tostring(entry.name), tostring(entry.match)))
end
