--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	The on-screen dungeon tracker: the bosses of the instance the player is in, a
	tick on each one beaten, a count and the run clock in the header, and the time
	each boss died.

	Not a UI component. Components are built lazily when the journal first opens,
	and this has to exist from login whether the journal is ever opened or not, so
	the frame is made on PLAYER_LOGIN here and only reaches into the journal when a
	row is clicked. What to draw comes from DungeonTrackerService; this file only
	draws it.

	One frame owns the position and the dragging. Each style ("skin") draws into
	its own child layer, built the first time that style is chosen and kept: WoW
	cannot destroy a region, so a switch hides the old layer whole -- and with it
	every texture, string and row it made -- and shows the new one. The frame, and
	so the position, never changes.
]]

-- Right side of the screen, below the minimap, where the quest tracker sits.
local DEFAULT_POSITION = { anchor = "TOPRIGHT", relativeAnchor = "TOPRIGHT", x = -90, y = -260 }

local CHECK_TEXTURE = "Interface\\RaidFrame\\ReadyCheck-Ready"

--[[
	Boss portraits are 128x64 with the boss roughly centred. A square from the
	middle, trimmed a little at the bottom, keeps the face and drops the empty
	sides. Applies the same to the default silhouette and to FileDataID portraits.
]]
local PORTRAIT_LEFT, PORTRAIT_RIGHT, PORTRAIT_TOP, PORTRAIT_BOTTOM = 0.28, 0.72, 0.0, 0.88
local PORTRAIT_SIZE = 24
local ICON_SIZE = 16
-- One width for every style, so switching never moves the frame's edges.
local TRACKER_WIDTH = 230
local NO_INSETS = { 0, 0, 0, 0 }

local frame
local currentInstance
local activeStyle
local layers = { }
-- Set by the window style's close button; cleared on the next zone change.
local dismissed = false
-- The run the clock is counting, while there is a live one on screen.
local liveRun
local ticker
local Refresh

local function ApplyPosition()
	local pos = SettingsService.GetDungeonTrackerPosition() or DEFAULT_POSITION
	local anchor = pos.anchor or DEFAULT_POSITION.anchor
	frame:ClearAllPoints()
	frame:SetPoint(anchor, UIParent, pos.relativeAnchor or anchor, pos.x or 0, pos.y or 0)
end

local function StartDrag()
	frame:StartMoving()
end

local function StopDrag()
	frame:StopMovingOrSizing()
	local point, _, relPoint, x, y = frame:GetPoint()
	SettingsService.SetDungeonTrackerPosition({
		anchor = point or DEFAULT_POSITION.anchor,
		relativeAnchor = relPoint or point or DEFAULT_POSITION.relativeAnchor,
		x = x or 0,
		y = y or 0,
	})
end

-- A mouse-enabled strip that drags the whole tracker, for parts of a skin that
-- sit outside the frame or where the frame itself takes no mouse.
local function CreateDragHandle(parent)
	local handle = CreateFrame("Frame", nil, parent)
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", StartDrag)
	handle:SetScript("OnDragStop", StopDrag)
	return handle
end

local function OnRowClick(button)
	local row = button.row
	if not row or not currentInstance then return end
	-- An undiscovered boss opens the instance only, so the journal cannot name it.
	UI.ShowEncounter(currentInstance.name, row.discovered and row.encounter.name or nil)
end

--[[
	The wishlist items this boss drops, under its name, each coloured by ItemColor.
	Obtained ones are grey and say so. Nothing for an undiscovered
	boss: the service returns nothing for one either, and this keeps it that way
	even if that changes.
]]
--[[
	Every item reads the same way, a plain name in its quality colour: the client's
	quality when the item is cached, else the colour code the stored link starts
	with, else white.
]]
local function ItemColor(item)
	local color = item.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
	if color then return color.r, color.g, color.b end
	if type(item.link) == "string" then
		local r, g, b = item.link:match("^|c%x%x(%x%x)(%x%x)(%x%x)")
		if r then
			return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
		end
	end
	return 1, 1, 1
end

local function AddWishlistLines(row)
	if not (row.discovered and currentInstance) then return end
	local items = DungeonTrackerService.GetWishlistItems(currentInstance, row.encounter)
	if #items == 0 then return end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("On your wishlist", 1, 0.82, 0)
	for _, item in ipairs(items) do
		if item.obtained then
			GameTooltip:AddLine(item.name .. " (obtained)", 0.5, 0.5, 0.5)
		else
			GameTooltip:AddLine(item.name, ItemColor(item))
		end
	end
	GameTooltip:AddLine(" ")
end

local function OnRowEnter(button)
	if not button.row then return end
	GameTooltip:SetOwner(button, "ANCHOR_LEFT")
	GameTooltip:SetText(button.row.name)
	AddWishlistLines(button.row)
	GameTooltip:AddLine("Click to open in the journal", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

--------------------------------------------------------------------------------
-- Skins
--
-- All share TRACKER_WIDTH. Each one gives its metrics (the four insets, header and
-- row height), optionally a template, clampInsets and mouseOnFrame = false, and
--   Build(layer, skin)                 the layer's own chrome and header strings
--   BuildRow(button)                   the regions of one row
--   DrawHeader(layer, instance, defeated, total, timeText)
--   DrawRow(button, row, splitText)
-- timeText and splitText are nil when there is nothing to show.
--------------------------------------------------------------------------------

-- Count on the right, the clock to its left, the name taking what is left.
local function BuildHeaderLine(layer, skin)
	layer.count = layer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	layer.count:SetPoint("TOPRIGHT", layer, "TOPRIGHT", -skin.right, -skin.top)
	layer.count:SetJustifyH("RIGHT")

	layer.clock = layer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	layer.clock:SetPoint("RIGHT", layer.count, "LEFT", -8, 0)
	layer.clock:SetJustifyH("RIGHT")

	layer.title = layer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	layer.title:SetPoint("TOPLEFT", layer, "TOPLEFT", skin.left, -skin.top)
	layer.title:SetPoint("RIGHT", layer.clock, "LEFT", -6, 0)
	layer.title:SetJustifyH("LEFT")
	layer.title:SetWordWrap(false)
end

local function DrawHeader(layer, instance, defeated, total, timeText)
	layer.title:SetText(instance.name or "")
	layer.count:SetText(defeated .. "/" .. total)
	layer.clock:SetText(timeText or "")
	layer.clock:SetShown(timeText ~= nil)
end

local function DrawSplit(button, splitText)
	button.split:SetText(splitText or "")
	button.split:SetShown(splitText ~= nil)
end

-- Portrait, name, split time and tick: the journal's row, used by the window too.
local function BuildPortraitRow(button)
	button.portrait = button:CreateTexture(nil, "ARTWORK")
	button.portrait:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
	button.portrait:SetPoint("LEFT", button, "LEFT", 0, 0)
	button.portrait:SetTexCoord(PORTRAIT_LEFT, PORTRAIT_RIGHT, PORTRAIT_TOP, PORTRAIT_BOTTOM)

	button.check = button:CreateTexture(nil, "OVERLAY")
	button.check:SetSize(ICON_SIZE, ICON_SIZE)
	button.check:SetPoint("RIGHT", button, "RIGHT", 0, 0)
	button.check:SetTexture(CHECK_TEXTURE)
	button.checkSize = ICON_SIZE

	button.split = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.split:SetPoint("RIGHT", button.check, "LEFT", -4, 0)
	button.split:SetJustifyH("RIGHT")
	button.split:SetTextColor(0.6, 0.6, 0.6)

	button.name = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.name:SetPoint("LEFT", button.portrait, "RIGHT", 6, 0)
	button.name:SetPoint("RIGHT", button.split, "LEFT", -4, 0)
	button.name:SetJustifyH("LEFT")
	button.name:SetWordWrap(false)
end

local function DrawPortraitRow(button, row, splitText)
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
	DrawSplit(button, splitText)
end

local SKINS = { }

-- Today's look: a dark translucent panel with portraits.
SKINS.journal = {
	left = 6, right = 6, top = 6, bottom = 6, header = 20, row = 28,
	-- The name's colour while the boss is alive, which the defeat animation wipes away.
	aliveName = { 1, 1, 1 },
	Build = function(layer, skin)
		local background = layer:CreateTexture(nil, "BACKGROUND")
		background:SetAllPoints()
		background:SetColorTexture(0, 0, 0, 0.35)
		BuildHeaderLine(layer, skin)
	end,
	BuildRow = BuildPortraitRow,
	DrawHeader = DrawHeader,
	DrawRow = DrawPortraitRow,
}

-- Like Blizzard's quest tracker: no box, a gold header, plain objective lines.
SKINS.quest = {
	left = 0, right = 0, top = 0, bottom = 0, header = 18, row = 16,
	aliveName = { 0.8, 0.8, 0.8 },
	mouseOnFrame = false,
	Build = function(layer, skin)
		BuildHeaderLine(layer, skin)
		-- The frame takes no mouse in this style; the header strip is the handle.
		layer.handle = CreateDragHandle(layer)
		layer.handle:SetPoint("TOPLEFT", layer, "TOPLEFT", 0, 0)
		layer.handle:SetPoint("TOPRIGHT", layer, "TOPRIGHT", 0, 0)
		layer.handle:SetHeight(skin.header)
	end,
	BuildRow = function(button)
		button.check = button:CreateTexture(nil, "OVERLAY")
		button.check:SetSize(12, 12)
		button.check:SetPoint("LEFT", button, "LEFT", 0, 0)
		button.check:SetTexture(CHECK_TEXTURE)
		button.checkSize = 12

		button.dash = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		button.dash:SetPoint("LEFT", button, "LEFT", 3, 0)
		button.dash:SetText("-")

		button.split = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		button.split:SetPoint("RIGHT", button, "RIGHT", 0, 0)
		button.split:SetJustifyH("RIGHT")
		button.split:SetTextColor(0.6, 0.6, 0.6)

		button.name = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		button.name:SetPoint("LEFT", button, "LEFT", 14, 0)
		button.name:SetPoint("RIGHT", button.split, "LEFT", -4, 0)
		button.name:SetJustifyH("LEFT")
		button.name:SetWordWrap(false)
	end,
	DrawHeader = DrawHeader,
	DrawRow = function(button, row, splitText)
		button.name:SetText(row.name)
		if row.defeated then
			button.name:SetTextColor(0.5, 0.5, 0.5)
			button.check:Show()
			button.dash:Hide()
		else
			button.name:SetTextColor(0.8, 0.8, 0.8)
			button.check:Hide()
			button.dash:Show()
		end
		DrawSplit(button, splitText)
	end,
}

--[[
	A standard Blizzard dialog: the UI-DialogBox border and background, the header
	banner carrying the instance name, and a close button. BackdropTemplate, as
	ui/Loot.lua and ui/ClientTuner.lua already use on every client; the textures
	are the classic dialog art every client ships.
]]
local BANNER_MIN_WIDTH, BANNER_MAX_WIDTH = 200, TRACKER_WIDTH + 50
-- The plate in the middle of UI-DialogBox-Header is a little under half its width.
local BANNER_TEXT_SHARE = 0.45

--[[
	The banner grows with the name, up to a cap, and a name too long for the cap
	at GameFontNormal drops to GameFontNormalSmall, so "The Temple of Atal'Hakkar"
	fits whole rather than being cut.
]]
local function DrawWindowHeader(layer, instance, defeated, total, timeText)
	local title = layer.title
	title:SetFontObject("GameFontNormal")
	title:SetText(instance.name or "")
	local textWidth = title:GetStringWidth() or 0
	if textWidth > BANNER_MAX_WIDTH * BANNER_TEXT_SHARE then
		title:SetFontObject("GameFontNormalSmall")
		textWidth = title:GetStringWidth() or 0
	end
	local bannerWidth = math.min(math.max(textWidth / BANNER_TEXT_SHARE, BANNER_MIN_WIDTH), BANNER_MAX_WIDTH)
	layer.banner:SetWidth(bannerWidth)
	title:SetWidth(bannerWidth * 0.5)
	layer.handle:SetWidth(bannerWidth * 0.5 + 20)

	layer.count:SetText(defeated .. "/" .. total)
	layer.clock:SetText(timeText or "")
	layer.clock:SetShown(timeText ~= nil)
end

SKINS.window = {
	left = 16, right = 16, top = 30, bottom = 14, header = 18, row = 28,
	aliveName = { 1, 1, 1 },
	template = "BackdropTemplate",
	-- The banner rides 12px above the frame and, at its widest, 25px past each side.
	clampInsets = { -(BANNER_MAX_WIDTH - TRACKER_WIDTH) / 2, (BANNER_MAX_WIDTH - TRACKER_WIDTH) / 2, 12, 0 },
	Build = function(layer, skin)
		if layer.SetBackdrop then
			layer:SetBackdrop({
				bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
				edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
				tile = true, tileSize = 32, edgeSize = 32,
				insets = { left = 11, right = 12, top = 12, bottom = 11 },
			})
		end

		layer.banner = layer:CreateTexture(nil, "ARTWORK")
		layer.banner:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
		layer.banner:SetSize(BANNER_MIN_WIDTH, 52)
		layer.banner:SetPoint("TOP", layer, "TOP", 0, 12)

		layer.title = layer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		layer.title:SetPoint("TOP", layer.banner, "TOP", 0, -13)
		layer.title:SetWordWrap(false)

		-- The banner's plate is a drag handle too; it is the part that looks like one.
		layer.handle = CreateDragHandle(layer)
		layer.handle:SetPoint("TOP", layer.banner, "TOP", 0, -4)
		layer.handle:SetSize(BANNER_MIN_WIDTH * 0.5 + 20, 26)

		layer.clock = layer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		layer.clock:SetPoint("TOPLEFT", layer, "TOPLEFT", skin.left, -skin.top)
		layer.clock:SetJustifyH("LEFT")

		layer.count = layer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		layer.count:SetPoint("TOPRIGHT", layer, "TOPRIGHT", -skin.right, -skin.top)
		layer.count:SetJustifyH("RIGHT")

		-- Hides the tracker until the next zone change, not the setting.
		layer.close = CreateFrame("Button", nil, layer, "UIPanelCloseButton")
		layer.close:SetSize(24, 24)
		layer.close:SetPoint("TOPRIGHT", layer, "TOPRIGHT", -5, -5)
		layer.close:SetFrameLevel(layer.handle:GetFrameLevel() + 2)
		layer.close:SetScript("OnClick", function()
			dismissed = true
			Refresh()
		end)
	end,
	BuildRow = BuildPortraitRow,
	DrawHeader = DrawWindowHeader,
	DrawRow = DrawPortraitRow,
}

--------------------------------------------------------------------------------
-- The defeat animation
--
-- About a second, and only for a kill that has just happened, as the service's
-- GetLastKill reports it: a soft gold band sweeps the row left to right, the
-- boss's alive look is wiped away behind it to show the defeated look, and the
-- tick pops in at the end.
--
-- The row itself is drawn in its final, defeated state throughout. The animation
-- is only what is laid over it -- the band, and a copy of the alive name,
-- portrait and dash in a frame that clips them and shrinks from the left -- plus
-- the tick's size and alpha. So stopping it at any point, for any reason, is:
-- hide the overlays and restore the tick. Nothing is redrawn and a row cannot be
-- left half-grey.
--
-- Driven by OnUpdate and its elapsed time, which every client has. Without
-- SetClipsChildren the copy cannot be cut, so it fades out over the sweep
-- instead. The band needs no clipping: it is made of thin slices, and the ones
-- outside the row are hidden.
--------------------------------------------------------------------------------

local SWEEP_TIME, POP_TIME = 0.75, 0.25
local GLOW_PROFILE = { 0.12, 0.3, 0.55, 0.8, 0.55, 0.3, 0.12 }
local GLOW_SLICE = 5
local GLOW_WIDTH = #GLOW_PROFILE * GLOW_SLICE
-- A kill older than this happened while the tracker could not show it; no replay.
local KILL_FRESH_SECONDS = 2
local seenKillId = 0

local function BuildDefeatFx(button)
	local fx = { slices = { } }

	fx.clip = CreateFrame("Frame", nil, button)
	fx.clip:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
	fx.clip:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
	fx.clip:SetFrameLevel(button:GetFrameLevel() + 1)
	fx.clips = type(fx.clip.SetClipsChildren) == "function"
	if fx.clips then
		fx.clip:SetClipsChildren(true)
	end
	-- Anchored to the row's own regions, so they stay put while the clip shrinks.
	fx.name = fx.clip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fx.name:SetAllPoints(button.name)
	fx.name:SetJustifyH("LEFT")
	fx.name:SetWordWrap(false)
	if button.portrait then
		fx.portrait = fx.clip:CreateTexture(nil, "ARTWORK")
		fx.portrait:SetAllPoints(button.portrait)
		fx.portrait:SetTexCoord(PORTRAIT_LEFT, PORTRAIT_RIGHT, PORTRAIT_TOP, PORTRAIT_BOTTOM)
	end
	if button.dash then
		fx.dash = fx.clip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fx.dash:SetAllPoints(button.dash)
		fx.dash:SetText("-")
	end

	fx.glow = CreateFrame("Frame", nil, button)
	fx.glow:SetAllPoints(button)
	fx.glow:SetFrameLevel(button:GetFrameLevel() + 2)
	for i, alpha in ipairs(GLOW_PROFILE) do
		local slice = fx.glow:CreateTexture(nil, "OVERLAY")
		slice:SetColorTexture(1, 0.82, 0.3, alpha)
		slice:SetBlendMode("ADD")
		slice:SetSize(GLOW_SLICE, button.rowHeight)
		fx.slices[i] = slice
	end

	fx.clip:Hide()
	fx.glow:Hide()
	button.defeatFx = fx
	return fx
end

local function DrawDefeatFrame(button)
	local state, fx = button.defeatAnim, button.defeatFx
	local width = button.rowWidth
	local sweep = math.min(state.t / SWEEP_TIME, 1)

	-- The band's centre runs from just off the left edge to just off the right.
	local centre = -GLOW_WIDTH / 2 + sweep * (width + GLOW_WIDTH)
	for i, slice in ipairs(fx.slices) do
		local x = centre - GLOW_WIDTH / 2 + (i - 1) * GLOW_SLICE
		slice:ClearAllPoints()
		slice:SetPoint("TOPLEFT", button, "TOPLEFT", x, 0)
		slice:SetShown(x >= 0 and x + GLOW_SLICE <= width)
	end
	fx.glow:SetShown(sweep < 1)

	-- Behind the band, the alive copy is gone and the defeated row shows through.
	if fx.clips then
		local remaining = width - math.min(math.max(centre, 0), width)
		fx.clip:SetWidth(math.max(remaining, 1))
		fx.clip:SetShown(remaining >= 1)
	else
		fx.clip:SetWidth(width)
		fx.clip:SetAlpha(1 - sweep)
		fx.clip:SetShown(sweep < 1)
	end

	-- The tick: hidden through the sweep, then up past full size and back.
	local size = button.checkSize
	if state.t < SWEEP_TIME then
		button.check:SetAlpha(0)
	else
		local pop = math.min((state.t - SWEEP_TIME) / POP_TIME, 1)
		local scale = pop < 0.6 and (0.5 + 0.8 * pop / 0.6) or (1.3 - 0.3 * (pop - 0.6) / 0.4)
		button.check:SetAlpha(math.min(pop / 0.4, 1))
		button.check:SetSize(size * scale, size * scale)
	end
end

-- Ends the animation where it stands; the row underneath is already final.
local function StopDefeatAnim(button)
	if not button.defeatAnim then return end
	button.defeatAnim = nil
	button:SetScript("OnUpdate", nil)
	button.defeatFx.clip:Hide()
	button.defeatFx.glow:Hide()
	button.check:SetAlpha(1)
	button.check:SetSize(button.checkSize, button.checkSize)
end

local function OnDefeatUpdate(button, elapsed)
	local state = button.defeatAnim
	if not state then
		button:SetScript("OnUpdate", nil)
		return
	end
	state.t = state.t + (elapsed or 0)
	if state.t >= SWEEP_TIME + POP_TIME then
		StopDefeatAnim(button)
		return
	end
	DrawDefeatFrame(button)
end

-- The copy follows the row: a redraw mid-animation may change the name (??? to
-- the real one) or the portrait.
local function SyncDefeatAnim(button)
	local fx = button.defeatFx
	fx.name:SetText(button.row.name)
	if fx.portrait then fx.portrait:SetTexture(button.row.portrait) end
	DrawDefeatFrame(button)
end

local function StartDefeatAnim(button, skin)
	local fx = button.defeatFx or BuildDefeatFx(button)
	button.defeatAnim = { t = 0, encounter = button.row.encounter }
	local alive = skin.aliveName
	fx.name:SetTextColor(alive[1], alive[2], alive[3])
	if fx.dash then fx.dash:SetTextColor(alive[1], alive[2], alive[3]) end
	button:SetScript("OnUpdate", OnDefeatUpdate)
	SyncDefeatAnim(button)
end

local function StopLayerAnims(layer)
	for _, button in ipairs(layer.rows) do
		StopDefeatAnim(button)
	end
end

-- The last kill, once: nil when it has been seen already or is too old to show.
local function TakeNewKill()
	local kill = DungeonTrackerService.GetLastKill()
	if not kill or kill.id == seenKillId then return nil end
	seenKillId = kill.id
	if GetTime() - kill.at > KILL_FRESH_SECONDS then return nil end
	return kill
end

--------------------------------------------------------------------------------
-- Layers and rows
--------------------------------------------------------------------------------

local function CreateRowButton(layer, index)
	local skin = layer.skin
	local button = CreateFrame("Button", nil, layer)
	button.rowWidth = TRACKER_WIDTH - skin.left - skin.right
	button.rowHeight = skin.row
	button:SetSize(button.rowWidth, skin.row)
	button:SetPoint("TOPLEFT", layer, "TOPLEFT", skin.left, -(skin.top + skin.header + (index - 1) * skin.row))
	button:RegisterForClicks("LeftButtonUp")

	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)

	skin.BuildRow(button)

	button:SetScript("OnClick", OnRowClick)
	button:SetScript("OnEnter", OnRowEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

local function GetLayer(style)
	local layer = layers[style]
	if layer then return layer end
	local skin = SKINS[style]
	layer = CreateFrame("Frame", nil, frame, skin.template)
	layer:SetAllPoints(frame)
	layer.skin = skin
	layer.style = style
	layer.rows = { }
	skin.Build(layer, skin)
	layers[style] = layer
	return layer
end

-- Called on every refresh, shown or not, so a switch made while hidden is
-- already in place when the tracker next appears.
local function ApplyStyle()
	local style = SettingsService.GetDungeonTrackerStyle()
	if not SKINS[style] then style = "journal" end
	if style ~= activeStyle then
		if activeStyle and layers[activeStyle] then
			StopLayerAnims(layers[activeStyle])
			layers[activeStyle]:Hide()
			-- The close button belongs to the window style; a switch brings it back.
			dismissed = false
		end
		activeStyle = style
		local layer = GetLayer(style)
		layer:Show()
		local skin = layer.skin
		frame:SetWidth(TRACKER_WIDTH)
		-- Quest style draws no box, so only its header handle and rows take clicks.
		frame:EnableMouse(skin.mouseOnFrame ~= false)
		-- Lets the clamp keep parts drawn outside the frame (the window banner) on screen.
		local insets = skin.clampInsets or NO_INSETS
		frame:SetClampRectInsets(insets[1], insets[2], insets[3], insets[4])
		frame.layer = layer
	end
	return layers[activeStyle]
end

--------------------------------------------------------------------------------
-- The clock
--------------------------------------------------------------------------------

local function StopTicker()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

-- One ticker, only while a live run is on screen. Each tick is a full refresh,
-- which is a handful of rows.
local function UpdateTicker()
	if liveRun and frame:IsVisible() then
		if not ticker then
			-- Twice a second, so the whole-second clock never skips or repeats a
			-- second when the ticks drift against the second boundary.
			ticker = C_Timer.NewTicker(0.5, function() Refresh() end)
		end
	else
		StopTicker()
	end
end

local function HideTracker()
	if frame.layer then StopLayerAnims(frame.layer) end
	liveRun = nil
	frame:Hide()
	StopTicker()
end

Refresh = function()
	if not frame then return end
	-- Taken first, so a kill the tracker cannot show now is never replayed later.
	local kill = TakeNewKill()
	local layer = ApplyStyle()
	local skin = layer.skin
	local instance = DungeonTrackerService.GetCurrentInstance()
	currentInstance = instance
	if not instance or dismissed or not SettingsService.GetDungeonTrackerEnabled() then
		HideTracker()
		return
	end
	local rows, defeatedCount, total = DungeonTrackerService.GetRows(instance)
	if total == 0 then
		HideTracker()
		return
	end

	-- The run is recorded whether or not the clock is shown; this only gates drawing.
	local run = SettingsService.GetDungeonTrackerTimerEnabled() and DungeonTrackerService.GetRun(instance) or nil
	local timeText = run and DungeonTrackerService.FormatTime(DungeonTrackerService.GetElapsed(run)) or nil
	skin.DrawHeader(layer, instance, defeatedCount, total, timeText)

	for index, row in ipairs(rows) do
		local button = layer.rows[index]
		if not button then
			button = CreateRowButton(layer, index)
			layer.rows[index] = button
		end
		-- Keyed by the encounter's real name: row.name is "???" for an undiscovered boss.
		local split = run and row.defeated and run.splits and run.splits[row.encounter.name]
		-- A row now showing another boss, or one no longer beaten, ends its animation.
		local anim = button.defeatAnim
		if anim and (anim.encounter ~= row.encounter or not row.defeated) then
			StopDefeatAnim(button)
		end
		button.row = row
		skin.DrawRow(button, row, split and DungeonTrackerService.FormatTime(split) or nil)
		button:Show()
		if kill and row.defeated and kill.instanceName == instance.name
			and kill.bossName == row.encounter.name then
			StartDefeatAnim(button, skin)
		elseif button.defeatAnim then
			-- DrawRow just put the tick back; the animation has it until the pop.
			SyncDefeatAnim(button)
		end
	end
	for index = #rows + 1, #layer.rows do
		StopDefeatAnim(layer.rows[index])
		layer.rows[index].row = nil
		layer.rows[index]:Hide()
	end
	frame:SetHeight(skin.top + skin.header + total * skin.row + skin.bottom)
	frame:Show()

	liveRun = run and not run.endedAt and run or nil
	UpdateTicker()
end

local function CreateTrackerFrame()
	frame = CreateFrame("Frame", nil, UIParent)
	frame:SetSize(TRACKER_WIDTH, 1)
	frame:SetFrameStrata("LOW")
	frame:SetClampedToScreen(true)
	frame:Hide()
	layers = { }
	activeStyle = nil

	-- The rows are buttons and take their own clicks, so the header is the handle.
	-- Whether the frame's own area takes the mouse is the style's call (ApplyStyle).
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", StartDrag)
	frame:SetScript("OnDragStop", StopDrag)
	-- Also covers the whole UI being hidden and shown again (Alt-Z).
	frame:SetScript("OnShow", UpdateTicker)
	frame:SetScript("OnHide", StopTicker)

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
	else
		dismissed = false
	end
	Refresh()
end)

--[[
	/run AGC_PreviewTracker("The Deadmines") to see the tracker outside a dungeon;
	/run AGC_PreviewTracker() to go back to the real instance.
]]
_G.AGC_PreviewTracker = function(instanceName)
	if not DungeonTrackerService.SetPreviewInstance(instanceName) then
		print("|cffff5555[AGC]|r no dungeon or raid named " .. tostring(instanceName))
	end
	dismissed = false
	Refresh()
end
