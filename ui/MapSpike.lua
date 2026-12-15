--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV

SPIKE -- throwaway. A live test panel for the "Diablo-style" dungeon map: the
game's Minimap enlarged, centred and see-through while inside a dungeon.

Reached only through /agcmap or /run AGC_MapSpike(). Nothing touches the
Minimap until the panel has been opened, so a player who never types either is
unaffected; the file's scope only defines functions.

Why it exists: on Forever, centring + SetScale + SetAlpha + a square mask works
until the player walks, then the terrain/dungeon art vanishes while the arrow
and ring stay. Isolated since: SetAlpha alone breaks it; centre alone and scale
alone do not. So translucency has to come from somewhere else, and this panel
lets each candidate be toggled live while walking:

- translucent mask textures (images/MapSpikeMask*.png): SetMaskTexture uses
  the mask's alpha, so a mask below full alpha may see through without SetAlpha
- the parent container's alpha, and SetIgnoreParentAlpha
- a dark backdrop behind an opaque map
- several "refresh tricks", runnable by hand or automatically, to see whether
  any of them brings the art back

Every value changed is captured the first time the panel opens and can be put
back one at a time or all at once with Reset all.
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("MapSpike")

local PREFIX = "|cff33ccff[AGC map]|r "

local SQUARE = "Interface\\Buttons\\WHITE8X8"
-- There is no GetMaskTexture, so the original is assumed to be the stock round
-- mask. Reset only re-applies it when the mask was changed here.
local ROUND = "Textures\\MinimapMask"

local MASKS = {
	{ label = "Original (round)", path = ROUND },
	{ label = "Square WHITE8X8", path = SQUARE },
	{ label = "Square 75%", path = I.MapSpikeMaskSquare75 },
	{ label = "Square 50%", path = I.MapSpikeMaskSquare50 },
	{ label = "Square 30%", path = I.MapSpikeMaskSquare30 },
	{ label = "Round 100%", path = I.MapSpikeMaskRound100 },
	{ label = "Round 75%", path = I.MapSpikeMaskRound75 },
	{ label = "Round 50%", path = I.MapSpikeMaskRound50 },
	{ label = "Round 30%", path = I.MapSpikeMaskRound30 },
	{ label = "Soft round", path = I.MapSpikeMaskSoft100 },
	{ label = "Soft round 50%", path = I.MapSpikeMaskSoft50 },
}

local AUTO_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
	"MINIMAP_UPDATE_ZOOM" }

local panel, backdrop, autoFrame, autoTicker
local orig, origContainer
local cur = { }
local widgets = { }
local syncing = false

local function Say(text) print(PREFIX .. text) end

local function Allowed(quiet)
	if InCombatLockdown() then
		if not quiet then Say("refused: in combat.") end
		return false
	end
	return true
end

-- The container whose alpha/scale/position stands in for the Minimap's own:
-- MinimapCluster where it exists, else whatever the Minimap was parented to.
local function Container()
	if MinimapCluster then return MinimapCluster end
	if orig and orig.parent and orig.parent ~= UIParent then return orig.parent end
	return nil
end

local function CapturePoints(frame)
	local points = { }
	for index = 1, (frame.GetNumPoints and frame:GetNumPoints() or 0) do
		points[index] = { frame:GetPoint(index) }
	end
	return points
end

local function RestorePoints(frame, points)
	frame:ClearAllPoints()
	for _, p in ipairs(points) do
		frame:SetPoint(p[1], p[2], p[3], p[4], p[5])
	end
end

local function Capture()
	if orig then return true end
	if not Minimap then
		Say("no Minimap on this client.")
		return false
	end
	local m = Minimap
	orig = {
		parent = m:GetParent(),
		points = CapturePoints(m),
		scale = m:GetScale(),
		width = m:GetWidth(),
		height = m:GetHeight(),
		alpha = m:GetAlpha(),
		zoom = m:GetZoom(),
		strata = m:GetFrameStrata(),
		level = m:GetFrameLevel(),
		shown = m:IsShown(),
		ignoreParentAlpha = m.GetIgnoreParentAlpha and m:GetIgnoreParentAlpha() or false,
	}
	local c = Container()
	if c then
		origContainer = {
			frame = c,
			points = CapturePoints(c),
			scale = c:GetScale(),
			alpha = c:GetAlpha(),
		}
	end
	return true
end

local function Defaults()
	cur.centre = false
	cur.clusterCentre = false
	cur.scale = orig.scale
	cur.clusterScale = origContainer and origContainer.scale or 1
	cur.size = orig.width
	cur.alpha = orig.alpha
	cur.parentAlpha = origContainer and origContainer.alpha or 1
	cur.ignoreParentAlpha = orig.ignoreParentAlpha and true or false
	cur.backdrop = false
	cur.backdropAlpha = 0.6
	cur.mask = 1
	cur.maskTouched = false
	cur.autoTrick = cur.autoTrick or 1
	cur.auto = false
end

--------------------------------------------------------------------------------
-- Changes. Each applies at once; each has a way back to the captured value.
--------------------------------------------------------------------------------

local Apply = { }

function Apply.Centre(on)
	local m = Minimap
	cur.centre = on and true or false
	if cur.centre then
		m:SetParent(UIParent)
		m:ClearAllPoints()
		m:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	else
		m:SetParent(orig.parent)
		RestorePoints(m, orig.points)
		m:SetFrameStrata(orig.strata)
		m:SetFrameLevel(orig.level)
	end
end

function Apply.ClusterCentre(on)
	if not origContainer then return end
	local c = origContainer.frame
	cur.clusterCentre = on and true or false
	if cur.clusterCentre then
		c:ClearAllPoints()
		c:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	else
		RestorePoints(c, origContainer.points)
	end
end

function Apply.Scale(value)
	cur.scale = value
	Minimap:SetScale(value)
end

function Apply.ClusterScale(value)
	if not origContainer then return end
	cur.clusterScale = value
	origContainer.frame:SetScale(value)
end

function Apply.Size(value)
	cur.size = value
	Minimap:SetSize(value, value)
end

function Apply.Alpha(value)
	cur.alpha = value
	Minimap:SetAlpha(value)
end

function Apply.ParentAlpha(value)
	if not origContainer then return end
	cur.parentAlpha = value
	origContainer.frame:SetAlpha(value)
end

function Apply.IgnoreParentAlpha(on)
	if not Minimap.SetIgnoreParentAlpha then return end
	cur.ignoreParentAlpha = on and true or false
	Minimap:SetIgnoreParentAlpha(cur.ignoreParentAlpha)
end

local function PlaceBackdrop()
	if not backdrop then return end
	local m = Minimap
	backdrop:ClearAllPoints()
	backdrop:SetPoint("TOPLEFT", m, "TOPLEFT", -6, 6)
	backdrop:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", 6, -6)
	backdrop:SetFrameStrata(m:GetFrameStrata())
	backdrop:SetFrameLevel(math.max(0, (m:GetFrameLevel() or 1) - 1))
end

function Apply.Backdrop(on)
	cur.backdrop = on and true or false
	if cur.backdrop and not backdrop then
		backdrop = CreateFrame("Frame", nil, UIParent)
		local fill = backdrop:CreateTexture(nil, "BACKGROUND")
		fill:SetAllPoints(backdrop)
		fill:SetColorTexture(0, 0, 0, 1)
	end
	if not backdrop then return end
	if cur.backdrop then
		PlaceBackdrop()
		backdrop:SetAlpha(cur.backdropAlpha)
		backdrop:Show()
	else
		backdrop:Hide()
	end
end

function Apply.BackdropAlpha(value)
	cur.backdropAlpha = value
	if backdrop then backdrop:SetAlpha(value) end
end

function Apply.Mask(index)
	cur.mask = index
	cur.maskTouched = true
	Minimap:SetMaskTexture(MASKS[index].path)
end

function Apply.Zoom(level)
	local m = Minimap
	local levels = m.GetZoomLevels and m:GetZoomLevels() or 6
	level = math.max(0, math.min(levels - 1, level))
	m:SetZoom(level)
end

--------------------------------------------------------------------------------
-- Refresh tricks. Each is separate so it is clear which one, if any, works.
--------------------------------------------------------------------------------

local TRICKS = {
	{ label = "Hide/Show", run = function(m)
		local was = m:IsShown()
		m:Hide()
		-- A real hide: shown again a moment later rather than in the same frame.
		if was then C_Timer.After(0.05, function() m:Show() end) end
	end },
	{ label = "Re-mask", run = function(m)
		m:SetMaskTexture(MASKS[cur.mask].path)
	end },
	{ label = "Size +1", run = function(m)
		local w, h = m:GetWidth(), m:GetHeight()
		m:SetSize(w + 1, h + 1)
		m:SetSize(w, h)
	end },
	{ label = "Scale +0.01", run = function(m)
		local s = m:GetScale()
		m:SetScale(s + 0.01)
		m:SetScale(s)
	end },
	{ label = "Zoom nudge", run = function(m)
		local z = m:GetZoom()
		local levels = m.GetZoomLevels and m:GetZoomLevels() or 6
		m:SetZoom(z + 1 < levels and z + 1 or z - 1)
		m:SetZoom(z)
	end },
	{ label = "UpdateBlips", run = function(m)
		if m.UpdateBlips then m:UpdateBlips() else return "n/a" end
	end },
	-- No getters exist for these two, so the stock paths are re-applied. The POI
	-- arrow path is from memory, not verified on these clients.
	{ label = "Player arrow", run = function(m)
		if m.SetPlayerTexture then
			m:SetPlayerTexture("Interface\\Minimap\\MinimapArrow")
		else
			return "n/a"
		end
	end },
	{ label = "POI arrow", run = function(m)
		if m.SetStaticPOIArrowTexture then
			m:SetStaticPOIArrowTexture("Interface\\Minimap\\ROTATING-MINIMAPGUIDEARROW")
		else
			return "n/a"
		end
	end },
}

local function RunTrick(index, quiet)
	if not Allowed(quiet) then return end
	local result = TRICKS[index].run(Minimap)
	if not quiet then
		Say(TRICKS[index].label .. (result and (": " .. result) or " done."))
	end
end

local function AutoTick()
	if cur.auto then RunTrick(cur.autoTrick, true) end
end

function Apply.Auto(on)
	cur.auto = on and true or false
	if cur.auto then
		if not autoFrame then
			autoFrame = CreateFrame("Frame")
			autoFrame:SetScript("OnEvent", AutoTick)
		end
		Compat.RegisterEvents(autoFrame, unpack(AUTO_EVENTS))
		if not autoTicker then autoTicker = C_Timer.NewTicker(0.5, AutoTick) end
	else
		if autoFrame then autoFrame:UnregisterAllEvents() end
		if autoTicker then autoTicker:Cancel() end
		autoTicker = nil
	end
end

--------------------------------------------------------------------------------
-- Reset and reporting
--------------------------------------------------------------------------------

local Sync

local function ResetAll()
	if not orig then return end
	Apply.Auto(false)
	local m = Minimap
	m:SetParent(orig.parent)
	RestorePoints(m, orig.points)
	m:SetScale(orig.scale)
	m:SetSize(orig.width, orig.height)
	m:SetAlpha(orig.alpha)
	if cur.maskTouched then m:SetMaskTexture(ROUND) end
	m:SetZoom(orig.zoom)
	m:SetFrameStrata(orig.strata)
	m:SetFrameLevel(orig.level)
	if m.SetIgnoreParentAlpha then m:SetIgnoreParentAlpha(orig.ignoreParentAlpha) end
	if orig.shown and not m:IsShown() then m:Show() end
	if origContainer then
		local c = origContainer.frame
		RestorePoints(c, origContainer.points)
		c:SetScale(origContainer.scale)
		c:SetAlpha(origContainer.alpha)
	end
	if backdrop then backdrop:Hide() end
	Defaults()
	if Sync then Sync() end
end

local function Fmt(value)
	if type(value) == "number" then return ("%.2f"):format(value) end
	return tostring(value)
end

local function OnOff(value) return value and "on" or "off" end

local function StatusText()
	local m = Minimap
	if not m then return "no Minimap" end
	local parent = m:GetParent()
	local levels = m.GetZoomLevels and m:GetZoomLevels() or "?"
	local effAlpha = m.GetEffectiveAlpha and Fmt(m:GetEffectiveAlpha()) or "n/a"
	local indoors = _G.IsIndoors and (IsIndoors() and "indoors" or "outdoors") or "indoors ?"
	local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
	local zone = _G.GetMinimapZoneText and GetMinimapZoneText() or "?"
	return ("zoom %s/%s  scale %s (eff %s)  w %s  alpha %s (eff %s)  parent %s\n%s  %s #%s  zone %s"):format(
		tostring(m:GetZoom()), tostring(levels), Fmt(m:GetScale()), Fmt(m:GetEffectiveScale()),
		Fmt(m:GetWidth()), Fmt(m:GetAlpha()), effAlpha,
		tostring(parent and parent:GetName() or parent), indoors,
		tostring(name), tostring(instanceID), tostring(zone))
end

local function ControlsText()
	return ("centre=%s clusterCentre=%s scale=%s clusterScale=%s size=%s alpha=%s parentAlpha=%s "
		.. "ignoreParentAlpha=%s backdrop=%s(%s) mask=%s auto=%s(%s)"):format(
		OnOff(cur.centre), OnOff(cur.clusterCentre), Fmt(cur.scale), Fmt(cur.clusterScale),
		Fmt(cur.size), Fmt(cur.alpha), Fmt(cur.parentAlpha), OnOff(cur.ignoreParentAlpha),
		OnOff(cur.backdrop), Fmt(cur.backdropAlpha), MASKS[cur.mask].label,
		OnOff(cur.auto), TRICKS[cur.autoTrick].label)
end

local function PrintState()
	Say(ControlsText())
	Say((StatusText():gsub("\n", "  ")))
end

--------------------------------------------------------------------------------
-- The panel
--------------------------------------------------------------------------------

local WIDTH = 400
local ROW = 26

-- Guarded: a widget is refused in combat and snaps back to the current value.
local function Guarded(fn)
	return function(...)
		if syncing then return end
		if not Allowed() then
			Sync()
			return
		end
		fn(...)
		Sync()
	end
end

local function Label(parent, text, x, y, font)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetText(text)
	return fs
end

local function Button(parent, text, x, y, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 20)
	b:SetPoint("TOPLEFT", x, y)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function Check(parent, text, x, y, onClick)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(22, 22)
	c:SetPoint("TOPLEFT", x, y + 2)
	c:SetScript("OnClick", onClick)
	c.label = Label(parent, text, x + 24, y - 3)
	return c
end

local sliderCount = 0
local function Slider(parent, text, y, min, max, step, key, apply, origValue)
	sliderCount = sliderCount + 1
	local label = Label(parent, text, 14, y - 2)
	-- Named because OptionsSliderTemplate hangs its Low/High/Text off the name.
	local name = "AGCMapSpikeSlider" .. sliderCount
	local s = CreateFrame("Slider", name, parent, "OptionsSliderTemplate")
	s:SetPoint("TOPLEFT", 150, y)
	s:SetWidth(170)
	s:SetMinMaxValues(min, max)
	s:SetValueStep(step)
	if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
	for _, suffix in ipairs({ "Low", "High", "Text" }) do
		local region = _G[name .. suffix]
		if region then region:SetText("") end
	end
	s:SetScript("OnValueChanged", Guarded(function(_, value) apply(value) end))
	s.key, s.label, s.text = key, label, text
	Button(parent, "orig", 334, y + 2, 50, Guarded(function() apply(origValue()) end))
	widgets[#widgets + 1] = s
	return s
end

function Sync()
	if not panel then return end
	syncing = true
	for _, w in ipairs(widgets) do
		if w.key then
			local v = cur[w.key]
			if w.isCheck then
				w:SetChecked(v and true or false)
			else
				w:SetValue(v)
				w.label:SetText(("%s  %s"):format(w.text, Fmt(v)))
			end
		end
	end
	panel.maskName:SetText(MASKS[cur.mask].label)
	for index, radio in ipairs(panel.radios) do radio:SetChecked(index == cur.autoTrick) end
	syncing = false
end

local function Build()
	if panel then return panel end
	panel = CreateFrame("Frame", "AGCMapSpike", UIParent, "BackdropTemplate")
	panel:SetPoint("TOPLEFT", 40, -120)
	panel:SetFrameStrata("DIALOG")
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
	if panel.SetBackdrop then
		panel:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		panel:SetBackdropColor(0, 0, 0, 0.9)
	end

	local y = -10
	Label(panel, "Map spike -- drag to move", 14, y, "GameFontNormal")
	y = y - 22

	local function CheckRow(text, x, key, apply)
		local c = Check(panel, text, x, y, Guarded(function(self) apply(self:GetChecked()) end))
		c.key, c.isCheck = key, true
		widgets[#widgets + 1] = c
		return c
	end

	CheckRow("Centre (reparent)", 10, "centre", Apply.Centre)
	CheckRow("Cluster centre", 200, "clusterCentre", Apply.ClusterCentre)
	y = y - ROW

	Slider(panel, "Scale", y, 1, 5, 0.05, "scale", Apply.Scale, function() return orig.scale end)
	y = y - ROW
	Slider(panel, "Cluster scale", y, 1, 5, 0.05, "clusterScale", Apply.ClusterScale,
		function() return origContainer and origContainer.scale or 1 end)
	y = y - ROW
	Slider(panel, "Size", y, 140, 700, 10, "size", Apply.Size, function() return orig.width end)
	y = y - ROW
	Slider(panel, "Alpha (breaks art)", y, 0.2, 1, 0.05, "alpha", Apply.Alpha,
		function() return orig.alpha end)
	y = y - ROW
	Slider(panel, "Parent alpha", y, 0.2, 1, 0.05, "parentAlpha", Apply.ParentAlpha,
		function() return origContainer and origContainer.alpha or 1 end)
	y = y - ROW

	local ignore = CheckRow(Minimap.SetIgnoreParentAlpha and "Ignore parent alpha"
		or "Ignore parent alpha (n/a)", 10, "ignoreParentAlpha", Apply.IgnoreParentAlpha)
	if not Minimap.SetIgnoreParentAlpha then ignore:Disable() end
	CheckRow("Dark backdrop", 200, "backdrop", Apply.Backdrop)
	y = y - ROW
	Slider(panel, "Backdrop alpha", y, 0, 1, 0.05, "backdropAlpha", Apply.BackdropAlpha,
		function() return 0.6 end)
	y = y - ROW

	Label(panel, "Mask", 14, y - 3)
	Button(panel, "<", 150, y, 24, Guarded(function()
		Apply.Mask((cur.mask - 2) % #MASKS + 1)
	end))
	panel.maskName = Label(panel, "", 180, y - 3)
	Button(panel, ">", 300, y, 24, Guarded(function()
		Apply.Mask(cur.mask % #MASKS + 1)
	end))
	Button(panel, "orig", 334, y, 50, Guarded(function() Apply.Mask(1) end))
	y = y - ROW

	Label(panel, "Zoom", 14, y - 3)
	Button(panel, "-", 150, y, 30, Guarded(function() Apply.Zoom(Minimap:GetZoom() - 1) end))
	Button(panel, "+", 184, y, 30, Guarded(function() Apply.Zoom(Minimap:GetZoom() + 1) end))
	Button(panel, "Nudge", 218, y, 70, function() RunTrick(5) end)
	Button(panel, "orig", 334, y, 50, Guarded(function() Apply.Zoom(orig.zoom) end))
	y = y - ROW

	Label(panel, "Refresh tricks (tick = the one Auto nudge runs)", 14, y - 3)
	y = y - 20
	panel.radios = { }
	for index, trick in ipairs(TRICKS) do
		local column = (index - 1) % 2
		local x = 10 + column * 190
		local radio = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		radio:SetSize(22, 22)
		radio:SetPoint("TOPLEFT", x, y + 1)
		radio:SetScript("OnClick", function()
			cur.autoTrick = index
			Sync()
		end)
		panel.radios[index] = radio
		Button(panel, trick.label, x + 24, y, 150, function() RunTrick(index) end)
		if column == 1 then y = y - 24 end
	end
	y = y - 6

	CheckRow("Auto nudge (zone events + every 0.5s)", 10, "auto", Apply.Auto)
	y = y - ROW

	Button(panel, "Reset all", 14, y, 90, function()
		if Allowed() then ResetAll(); Say("everything restored.") end
	end)
	Button(panel, "Print", 110, y, 70, PrintState)
	Button(panel, "Close", 314, y, 70, function() panel:Hide() end)
	y = y - ROW

	panel.status = Label(panel, "", 14, y)
	panel.status:SetWidth(WIDTH - 28)
	if panel.status.SetJustifyH then panel.status:SetJustifyH("LEFT") end
	y = y - 44

	panel:SetSize(WIDTH, -y)

	-- Status twice a second, and only while the panel is on screen.
	local elapsed = 0
	panel:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + (delta or 0)
		if elapsed < 0.5 then return end
		elapsed = 0
		panel.status:SetText(StatusText())
	end)
	-- A frame is shown when made; Toggle would read that as already open.
	panel:Hide()
	return panel
end

local function Open()
	if not Allowed() then return false end
	if not Capture() then return false end
	if cur.scale == nil then Defaults() end
	Build()
	Sync()
	panel.status:SetText(StatusText())
	panel:Show()
	return true
end

local function Toggle()
	if panel and panel:IsShown() then
		panel:Hide()
		return
	end
	Open()
end

-- For the smoke test: the logic without going through widget clicks.
component.Open = Open
component.Toggle = Toggle
component.Apply = Apply
component.ResetAll = ResetAll
component.RunTrick = RunTrick
component.Masks = MASKS
component.Tricks = TRICKS
component.Captured = function() return orig, origContainer end
component.ControlsText = ControlsText

function component.Init()
end

_G.AGC_MapSpike = Toggle
_G.SLASH_AGCMAP1 = "/agcmap"
SlashCmdList["AGCMAP"] = Toggle

UI.Add(component)
