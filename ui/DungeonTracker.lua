--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	The on-screen dungeon tracker: the bosses of the instance the player is in, a
	tick on each one beaten, and a count in the header.

	Not a UI component. Components are built lazily when the journal first opens,
	and this has to exist from login whether the journal is ever opened or not, so
	the frame is made on PLAYER_LOGIN here and only reaches into the journal when a
	row is clicked. What to draw comes from DungeonTrackerService; this file only
	draws it.
]]

local FRAME_WIDTH = 210
local HEADER_HEIGHT = 20
local ROW_HEIGHT = 28
local PORTRAIT_SIZE = 24
local ICON_SIZE = 16
local PADDING = 6

-- Right side of the screen, below the minimap, where the quest tracker sits.
local DEFAULT_POSITION = { point = "TOPRIGHT", relPoint = "TOPRIGHT", x = -90, y = -260 }

local CHECK_TEXTURE = "Interface\\RaidFrame\\ReadyCheck-Ready"

--[[
	Boss portraits are 128x64 with the boss roughly centred. A square from the
	middle, trimmed a little at the bottom, keeps the face and drops the empty
	sides. Applies the same to the default silhouette and to FileDataID portraits.
]]
local PORTRAIT_LEFT, PORTRAIT_RIGHT, PORTRAIT_TOP, PORTRAIT_BOTTOM = 0.28, 0.72, 0.0, 0.88

local frame
local rowButtons = { }
local currentInstance

local function ApplyPosition()
	local pos = SettingsService.GetDungeonTrackerPosition() or DEFAULT_POSITION
	local point = pos.point or DEFAULT_POSITION.point
	frame:ClearAllPoints()
	frame:SetPoint(point, UIParent, pos.relPoint or point, pos.x or 0, pos.y or 0)
end

local function OnRowClick(button)
	local row = button.row
	if not row or not currentInstance then return end
	-- An undiscovered boss opens the instance only, so the journal cannot name it.
	UI.ShowEncounter(currentInstance.name, row.discovered and row.encounter.name or nil)
end

local function OnRowEnter(button)
	if not button.row then return end
	GameTooltip:SetOwner(button, "ANCHOR_LEFT")
	GameTooltip:SetText(button.row.name)
	GameTooltip:AddLine("Click to open in the journal", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function CreateRowButton(index)
	local button = CreateFrame("Button", nil, frame)
	button:SetSize(FRAME_WIDTH - PADDING * 2, ROW_HEIGHT)
	button:SetPoint("TOPLEFT", frame, "TOPLEFT", PADDING, -(PADDING + HEADER_HEIGHT + (index - 1) * ROW_HEIGHT))
	button:RegisterForClicks("LeftButtonUp")

	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)

	button.portrait = button:CreateTexture(nil, "ARTWORK")
	button.portrait:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
	button.portrait:SetPoint("LEFT", button, "LEFT", 0, 0)
	button.portrait:SetTexCoord(PORTRAIT_LEFT, PORTRAIT_RIGHT, PORTRAIT_TOP, PORTRAIT_BOTTOM)

	button.check = button:CreateTexture(nil, "OVERLAY")
	button.check:SetSize(ICON_SIZE, ICON_SIZE)
	button.check:SetPoint("RIGHT", button, "RIGHT", 0, 0)
	button.check:SetTexture(CHECK_TEXTURE)

	button.name = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.name:SetPoint("LEFT", button.portrait, "RIGHT", 6, 0)
	button.name:SetPoint("RIGHT", button.check, "LEFT", -4, 0)
	button.name:SetJustifyH("LEFT")
	button.name:SetWordWrap(false)

	button:SetScript("OnClick", OnRowClick)
	button:SetScript("OnEnter", OnRowEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

local function DrawRow(button, row)
	button.row = row
	button.portrait:SetTexture(row.portrait)
	button.name:SetText(row.name)
	if row.defeated then
		button.portrait:SetDesaturated(true)
		button.portrait:SetAlpha(0.6)
		button.name:SetTextColor(0.5, 0.5, 0.5)
		button.check:Show()
	else
		button.portrait:SetDesaturated(false)
		button.portrait:SetAlpha(1)
		button.name:SetTextColor(1, 1, 1)
		button.check:Hide()
	end
	button:Show()
end

local function Refresh()
	if not frame then return end
	local instance = DungeonTrackerService.GetCurrentInstance()
	currentInstance = instance
	if not instance or not SettingsService.GetDungeonTrackerEnabled() then
		frame:Hide()
		return
	end
	local rows, defeatedCount, total = DungeonTrackerService.GetRows(instance)
	if total == 0 then
		frame:Hide()
		return
	end

	frame.title:SetText(instance.name or "")
	frame.count:SetText(defeatedCount .. "/" .. total)
	for index, row in ipairs(rows) do
		local button = rowButtons[index]
		if not button then
			button = CreateRowButton(index)
			rowButtons[index] = button
		end
		DrawRow(button, row)
	end
	for index = #rows + 1, #rowButtons do
		rowButtons[index].row = nil
		rowButtons[index]:Hide()
	end
	frame:SetHeight(PADDING * 2 + HEADER_HEIGHT + total * ROW_HEIGHT)
	frame:Show()
end

local function CreateTrackerFrame()
	frame = CreateFrame("Frame", nil, UIParent)
	frame:SetSize(FRAME_WIDTH, PADDING * 2 + HEADER_HEIGHT)
	frame:SetFrameStrata("LOW")
	frame:SetClampedToScreen(true)
	frame:Hide()

	local background = frame:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0, 0, 0, 0.35)

	frame.count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.count:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PADDING, -PADDING)
	frame.count:SetJustifyH("RIGHT")

	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", PADDING, -PADDING)
	frame.title:SetPoint("RIGHT", frame.count, "LEFT", -6, 0)
	frame.title:SetJustifyH("LEFT")
	frame.title:SetWordWrap(false)

	-- The rows are buttons and take their own clicks, so the header is the handle.
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(f) f:StartMoving() end)
	frame:SetScript("OnDragStop", function(f)
		f:StopMovingOrSizing()
		local point, _, relPoint, x, y = f:GetPoint()
		SettingsService.SetDungeonTrackerPosition({
			point = point or DEFAULT_POSITION.point,
			relPoint = relPoint or point or DEFAULT_POSITION.relPoint,
			x = x or 0,
			y = y or 0,
		})
	end)

	ApplyPosition()
end

DungeonTrackerService.RegisterListener(Refresh)

local eventFrame = CreateFrame("Frame")
Compat.RegisterEvents(eventFrame,
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"ZONE_CHANGED_NEW_AREA")
eventFrame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		CreateTrackerFrame()
	end
	Refresh()
end)

--[[
	/run AGC_PreviewTracker("The Deadmines") to see the tracker outside a dungeon;
	/run AGC_PreviewTracker() to go back to the real instance.
]]
_G.AGC_PreviewTracker = function(instanceName)
	DungeonTrackerService.SetPreviewInstance(instanceName)
	if instanceName and not DungeonTrackerService.GetCurrentInstance() then
		print("|cffff5555[AGC]|r no dungeon or raid named " .. tostring(instanceName))
	end
	Refresh()
end
