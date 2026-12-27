--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
The mark on the world map: one icon where a quest starts or is handed in, on a client
where the game's own waypoint could not be set there.

QuestService holds the mark -- which place, on which map -- and decides when it goes
and whether it is ours to draw at all: where the game's waypoint was set, the game's
pin is the mark and QuestService.GetMarker answers nil. This file only draws what it
is handed. There is at most one, so there is one frame, made the first time there is
something to show and moved about afterwards.

It is a plain frame of ours standing on the map's canvas, placed by fraction of the
canvas's size the way ui/Map.lua places a boss on a dungeon map. It is deliberately not
one of the map's own pins: those live in pools the game's code walks, and an addon
frame in among them is how the world map comes to refuse an action in combat. Nothing
of the map's is touched; we are only told, after the fact, when it changes
(Compat.HookWorldMap).

On a client whose world map lacks the canvas, the marker never shows and nothing
errors.
]]
local component = UI.CreateComponent("MapMarker")

-- On screen, whatever the map's zoom. See Place.
local SIZE = 24

-- The game's own quest marks, the same files the quest list's state icons use: the
-- exclamation mark for where a quest is picked up, the question mark for where it is
-- handed in. Files rather than atlas names, which do not resolve on every client.
local ICON_START = "Interface/GossipFrame/AvailableQuestIcon"
local ICON_TURNIN = "Interface/GossipFrame/ActiveQuestIcon"

-- How far above the canvas the marker sits, to clear the map's own icons, and the
-- highest level a frame may have.
local LIFT = 3000
local MAX_FRAME_LEVEL = 9999

-- How often, in seconds, a marker on show checks the canvas it was placed against.
local RECHECK = 0.1

local marker
local watching = false

-- The canvas size and scale the marker was last placed against. See Recheck.
local placed = { }

local function HideMarker()
	if marker then marker:Hide() end
end

--[[
The map is supposed to say when its canvas changes, and Compat.HookWorldMap listens.
But the marker was seen standing well away from its place on a map opened for the
first time, which is what a canvas that was sized or scaled after the marker was
placed, without a word, would look like. So a marker on show does not take the map's
word for it: it looks at the canvas itself now and then and is placed again if the
size or scale it was placed against is no longer the canvas's.

Only while the marker is shown, which is only while the map is open on its zone.
]]
local function Recheck(self, elapsed)
	self.sinceCheck = (self.sinceCheck or 0) + elapsed
	if self.sinceCheck < RECHECK then return end
	self.sinceCheck = 0
	local canvas, width, height, scale = Compat.GetWorldMapCanvas()
	if not canvas or width ~= placed.width or height ~= placed.height or scale ~= placed.scale then
		component.Refresh()
	end
end

local function BuildMarker(canvas)
	marker = CreateFrame("Button", nil, canvas)
	marker:SetSize(SIZE, SIZE)
	-- The right button only: a right click takes the mark away, and a left click does
	-- nothing to it. A left click is still stopped here, because a frame that takes the
	-- mouse takes every button, so the map does not zoom through the marker either.
	marker:RegisterForClicks("RightButtonUp")

	marker.icon = marker:CreateTexture(nil, "ARTWORK")
	marker.icon:SetAllPoints()
	marker:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")

	marker:SetScript("OnClick", function(_, button)
		if button == "RightButton" then QuestService.ClearMark() end
	end)
	marker:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.title or "Marked place", 1, 0.82, 0)
		GameTooltip:AddLine("Right-click to remove the mark.", 1, 1, 1)
		GameTooltip:Show()
	end)
	marker:SetScript("OnLeave", GameTooltip_Hide)
	-- The mark can go while the cursor is on it -- by this right click, or by the quest
	-- being accepted -- and a hidden frame is not always told the cursor has left.
	marker:SetScript("OnHide", function(self)
		if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
	end)
	marker:SetScript("OnUpdate", Recheck)
	marker:Hide()
end

--[[
Puts the marker at the mark's point on the canvas.

The canvas is scaled as the map zooms, and a child of it is scaled with it. So the
marker is given the inverse scale, which holds it at one size on screen, and its offset
is multiplied back by the canvas scale, because an anchor offset is measured in the
anchored frame's own units. Where the client cannot say what the scale is, it is 1 and
the marker simply grows and shrinks with the map.
]]
local function Place(mark, canvas, width, height, scale)
	marker.title = mark.title
	marker.icon:SetTexture(mark.role == "turnin" and ICON_TURNIN or ICON_START)
	marker:SetScale(1 / scale)
	marker:ClearAllPoints()
	marker:SetPoint("CENTER", canvas, "TOPLEFT", mark.x * width * scale, -mark.y * height * scale)
	marker:SetFrameLevel(math.min(canvas:GetFrameLevel() + LIFT, MAX_FRAME_LEVEL))
	placed.width, placed.height, placed.scale = width, height, scale
	marker:Show()
end

--[[
Shows the marker if the world map is on the mark's map, and hides it otherwise.

Called when the mark changes, when the map changes, zooms, resizes or opens, after we
open the map ourselves, and by the marker itself when the canvas has changed under it.
Safe at any time: with no mark of ours to draw it does nothing but hide.

The map is watched from the first time there is a marker to draw, and not before, so a
player who never marks anything, or whose marks are all the game's own pins, has
nothing of ours attached to their world map. If the map frame is not there yet to be
watched, the next refresh tries again.
]]
function component.Refresh()
	if not QuestService.GetMarker() then
		HideMarker()
		return
	end
	if not watching then
		watching = Compat.HookWorldMap(component.Refresh)
	end

	local mark = QuestService.GetMarkOn(Compat.GetWorldMapID())
	if not mark then
		HideMarker()
		return
	end
	local canvas, width, height, scale = Compat.GetWorldMapCanvas()
	if not canvas then
		HideMarker()
		return
	end
	if not marker then BuildMarker(canvas) end
	Place(mark, canvas, width, height, scale)
end

--[[
Opens the world map at a zone. Not through OpenWorldMap, even though it exists
everywhere. It is a one-line wrapper for WorldMapFrame:HandleUserActionOpenSelf, which
Era's world map does not have, so on Era the call got past the guard and then raised
inside Blizzard's own file.

SetMapID comes from MapCanvasMixin and is there on every client this addon supports,
so it is the one asked first, with OpenWorldMap kept only as a fallback.

true when the map was put on `mapID`. A map this client does not know is refused
before anything is opened; see Compat.IsMapUsable for what happens otherwise.
]]
function component.OpenMap(mapID)
	if not Compat.IsMapUsable(mapID) then return false end
	local opened = false
	local frame = WorldMapFrame
	if frame and type(frame.SetMapID) == "function" then
		if not frame:IsShown() then
			if type(ShowUIPanel) == "function" then
				ShowUIPanel(frame)
			else
				frame:Show()
			end
		end
		opened = pcall(frame.SetMapID, frame, mapID) and true or false
	end
	if not opened and type(OpenWorldMap) == "function" then
		opened = pcall(OpenWorldMap, mapID) and true or false
	end
	-- The map may only now exist to be watched, and may already have been on this zone,
	-- in which case nothing told us it changed.
	component.Refresh()
	return opened
end

function component.Init()
	QuestService.RegisterMarkListener(component.Refresh)
end

UI.Add(component)
