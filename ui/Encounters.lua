--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("Encounters")
local components
local encountersScrollBox
local sharedHighlightFrame

--[[
	The boss behind the portrait, in the shape of a unit tooltip: the name, then a
	level line.

	It is anchored where the player keeps their tooltip rather than beside the
	button, since for most people that is the bottom right corner and a tooltip
	appearing over the boss list would cover the thing being pointed at.

	The second line reads the way the game writes a unit's: "Level 19 Humanoid
	Elite". Each part is dropped when the data has none rather than written as a
	placeholder, so a boss with a level but no type reads "Level 19" instead of
	"Level 19 ?? ??". Forever's own bosses have neither and get no line at all --
	tools/gen_npc_meta.py has the sources and what they do not cover.

	The name is taken from the button rather than from the encounter, so whatever
	the list is willing to show is what the tooltip shows. That matters for the
	discovery mode, where an unmet boss reads ??? -- and there the line is left
	off entirely, since a level and a creature type would give away the thing the
	mode exists to withhold.
]]
local function BossDetailLine(encounter)
	if not encounter.level then return nil end
	local parts = { ("Level %s"):format(encounter.level) }
	if encounter.creatureType then parts[#parts + 1] = encounter.creatureType end
	if encounter.classification then parts[#parts + 1] = encounter.classification end
	return table.concat(parts, " ")
end

local function BossOnEnter(self)
	if not self.encounter then return end
	GameTooltip:SetOwner(self, "ANCHOR_NONE")
	if GameTooltip_SetDefaultAnchor then
		GameTooltip_SetDefaultAnchor(GameTooltip, UIParent)
	else
		GameTooltip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -30, 80)
	end
	local name = self.name:GetText() or ""
	GameTooltip:SetText(name)
	if name ~= DiscoveryService.UNKNOWN_NAME then
		local detail = BossDetailLine(self.encounter)
		if detail then GameTooltip:AddLine(detail, 1, 1, 1) end
	end
	GameTooltip:Show()
end

local function BossOnLeave()
	GameTooltip_Hide()
end

local function EncounterButton_OnClick(self)
	local currentEncounter = AdventureGuideNavigationService.GetEncounter()
	-- Compare the encounter tables, not their encounterIDs. Forever's bosses carry
	-- no encounterID yet, so ID equality made every one of them look like the
	-- selected boss -- nil == nil -- and the list refused to change selection.
	-- SetEncounter stores the reference it is given, so identity is exact and is
	-- a stronger test than the ID was.
	if currentEncounter and currentEncounter == self.encounter then
		return
	end

	PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
	AdventureGuideNavigationService.SetEncounter(self.encounter)
	EncounterJournal.encounter.info.encounterTitle:SetText("")
	if self.encounter then
		local encounterName = AdventureGuideNavigationService.GetEncounterName()
		EncounterJournal.encounter.info.encounterTitle:SetText(encounterName)
		components.NavBar.Refresh(encounterName)
	end
	sharedHighlightFrame:SetParent(self)
	sharedHighlightFrame:SetAllPoints(self)
	sharedHighlightFrame:Show()

	local selectedTabName = components.InfoTabs.GetSelectedTabName()
	if selectedTabName == "Overview" then
		local lootContainer = EncounterJournal.encounter.LootContainer
		if lootContainer then
			lootContainer:SetAlpha(0)
		end
		components.Loot.Show()
		C_Timer.After(0.001, function()
			if lootContainer then
				lootContainer:SetAlpha(1)
			end
			components.DynamicContentScroller.ShowOverview()
			components.InfoTabs.Refresh()
		end)
	elseif selectedTabName == "Loot" then
		components.Loot.Show()
		components.InfoTabs.Refresh()
	elseif selectedTabName == "Quest" then
		--[[
			Quests belong to the instance, so an encounter has none of its own. The tab
			only refreshed itself here, which left its now-disabled view on screen
			showing the instance's list with no way back. Fall back to the encounter's
			overview, the same way Model does when a boss has no model.
		]]
		components.DynamicContentScroller.ShowOverview()
		components.InfoTabs.SelectOverview()
		components.InfoTabs.Refresh()
	elseif selectedTabName == "Abilities" then
		--[[
			Most bosses have no abilities recorded, and the tab is disabled for those,
			so switching to one would otherwise leave the previous boss's abilities on
			screen under the new boss's name. Fall back to the overview, the same way
			Quest and Model already do.
		]]
		if (#AdventureGuideNavigationService.GetEncounterAbilities() > 0) then
			components.DynamicContentScroller.ShowAbilities()
		else
			components.DynamicContentScroller.ShowOverview()
			components.InfoTabs.SelectOverview()
		end
		components.InfoTabs.Refresh()
	elseif selectedTabName == "Model" then
		if not components.ModelFrame.Show() then
			components.DynamicContentScroller.ShowOverview()
			components.InfoTabs.SelectOverview()
		end
		components.InfoTabs.Refresh()
	end
end

--[[
	Live boss models: a posed creature model in a boss button in place of the
	static 128x64 portrait, where the boss has been framed.

	A boss gets one only when the option is on, the boss is discovered, it has a
	display id and that display has a pose (CreatureModelService.GetPose: one saved
	on this machine first, then a shipped one). Anything short of that shows the
	picture exactly as before, so a boss nobody has framed never shows as a guess.

	A pose is { zoom, facing, height, side } in Portrait Studio units. The studio
	frames a boss to fill its guide box (61 * GUIDE_SCALE 3.6 = 220 of the model's
	512 height, both centred on the same point), so zoom is scaled by that ratio to
	put the guide box's contents into a 64 high button. side and height pan the
	camera, facing turns the creature.

	A model never moves outside edit mode: it is invisible (alpha 0) while it loads,
	and the moment it has loaded it is framed, set to the stand animation, paused
	and only then shown, so neither the load-in motion nor an idle loop is seen.
	Showing the same display again leaves it paused. One that has not loaded within
	LIVE_LOAD_TIMEOUT gives way to the picture.

	The scroll box recycles buttons, so every load bumps a token and the timeout
	checks it: a timeout meant for the boss a button used to show does nothing to
	the boss it shows now.

	editMode is the framing editor, AGC_EditBossModels below. While it is on a boss
	with no pose yet shows at DefaultPose so there is something to frame.
]]
local LIVE_LOAD_TIMEOUT = 3
local STUDIO_GUIDE_FIT = (61 * 3.6) / 512
local LIVE_DEFAULT_HEIGHT = 2
local liveModels = { }
local editMode = false

local function LiveModelsWanted()
	return SettingsService.GetLiveBossModelsEnabled() or editMode
end

-- The default bust: close in, centred on the upper chest so the crown sits near
-- the top, slightly turned like the shipped portraits. In studio units, like a
-- saved pose, so it converts the same way.
local function DefaultPose(displayId)
	local height = CreatureModelService.GetHeight(displayId) or LIVE_DEFAULT_HEIGHT
	return {
		zoom = 0.45 / STUDIO_GUIDE_FIT,
		height = 0.42 * height,
		facing = 0.35,
		side = 0,
	}
end

local function PoseFor(displayId)
	return CreatureModelService.GetPose(displayId)
		or (editMode and DefaultPose(displayId))
		or nil
end

-- A pose as an AimCameraAt preset, or nil when the display has no pose. The pose
-- is the display's own unless one is passed, as the editor's working copy is.
local function PresetFor(displayId, pose)
	pose = pose or PoseFor(displayId)
	if not pose then return nil end
	return {
		scale = pose.zoom * STUDIO_GUIDE_FIT,
		y = pose.side,
		z = pose.height,
		facing = pose.facing,
	}
end

local function FrameLiveModel(model)
	if not model.displayId then return end
	local preset = PresetFor(model.displayId, model.pose)
	if not preset then return end
	if components and components.ModelFrame and components.ModelFrame.AimCameraAt then
		components.ModelFrame.AimCameraAt(model,
			CreatureModelService.GetHeight(model.displayId), preset)
	end
	if model.SetFacing then model:SetFacing(preset.facing) end
end

-- The stand animation, frozen, so a model is never caught mid-cycle.
local function StandStill(model)
	if type(model.SetAnimation) == "function" then model:SetAnimation(0) end
	if type(model.SetPaused) == "function" then model:SetPaused(true) end
end

local function OnLiveModelLoaded(self)
	-- A late load of the boss this recycled button showed before is not this
	-- boss loading: marking it loaded would leave a blank box and pause early.
	-- A client that reports no display at all (nil, or 0 as some do) is taken at
	-- its word, not refused.
	local shown = type(self.GetDisplayInfo) == "function" and self:GetDisplayInfo()
	if shown and shown > 0 and shown ~= self.displayId then return end
	self.loaded = true
	FrameLiveModel(self)
	-- Stand still from the first visible frame: the stand pose, paused, and only
	-- then shown, so the load-in motion is never seen.
	StandStill(self)
	self:SetAlpha(1)
end

--[[
	The framing editor: AGC_EditBossModels(true) frames each boss in place, in the
	box players will see it in, rather than in the studio's guide box.

	Only in edit mode does a model take the mouse, so outside it the button
	underneath behaves exactly as it always has. In edit mode the model takes the
	clicks instead, so a left-click on it frames rather than selects the boss.

	Every control edits model.pose, the button's working copy, in the studio's
	units and with its steps and limits, and reframes at once. Nothing is stored
	until a right-click saves it under the display id in the studio's own store,
	so framing here and framing in the studio are the same thing.

	Dragging pans with the model following the hand, as the studio's Nudge has it:
	the camera moves the other way to the cursor. The travel is in UI units and
	scaled by the camera's distance, so the creature tracks the cursor at any zoom.
]]
local EDIT_MIN_ZOOM, EDIT_MAX_ZOOM = 0.1, 6
local EDIT_TURN_SPEED = 0.02
local EDIT_PAN_PER_DISTANCE = 0.01
local EDIT_PREFIX = "|cff66ff66[AGC]|r "

local function EditStep()
	return IsShiftKeyDown() and 5 or 1
end

-- A paused model may not redraw a camera change, so every edit unpauses it.
local function Unpause(model)
	if type(model.SetPaused) == "function" then model:SetPaused(false) end
end

-- Same direction as the studio's wheel, so wheel-up does the same in both.
local function OnLiveModelWheel(self, delta)
	if not (editMode and self.pose) then return end
	self.pose.zoom = math.max(EDIT_MIN_ZOOM, math.min(EDIT_MAX_ZOOM,
		self.pose.zoom + 0.1 * delta * EditStep()))
	Unpause(self)
	FrameLiveModel(self)
end

local function CursorInUnits(self)
	local x, y = GetCursorPosition()
	local scale = self:GetEffectiveScale()
	return x / scale, y / scale
end

local function OnLiveModelDrag(self)
	local pose, start = self.pose, self.dragStart
	if not (pose and start) then return end
	local x, y = CursorInUnits(self)
	local dx, dy = x - start.x, y - start.y
	if start.turning then
		pose.facing = start.facing + dx * EDIT_TURN_SPEED
	else
		local height = CreatureModelService.GetHeight(self.displayId)
			or LIVE_DEFAULT_HEIGHT
		-- The camera's distance as AimCameraAt works it out (its distance factor).
		local distance = pose.zoom * STUDIO_GUIDE_FIT * height * 1.2
		local speed = EDIT_PAN_PER_DISTANCE * distance
		pose.side = start.side - dx * speed
		pose.height = start.height - dy * speed
	end
	FrameLiveModel(self)
end

local function StopLiveModelDrag(self)
	self.dragging = false
	self.dragStart = nil
	self:SetScript("OnUpdate", nil)
end

local function SaveLiveModelPose(self)
	if not (SavedVariables and self.displayId and self.pose) then return end
	SavedVariables.PortraitStudioPoses = SavedVariables.PortraitStudioPoses or { }
	local store = SavedVariables.PortraitStudioPoses
	if IsControlKeyDown() then
		store[self.displayId] = nil
		-- Back to whatever stands without it: a shipped pose, or the default bust.
		self.pose = PoseFor(self.displayId)
		Unpause(self)
		FrameLiveModel(self)
		print(EDIT_PREFIX .. ("cleared the framing of display %s."):format(self.displayId))
		return
	end
	local pose = self.pose
	store[self.displayId] = {
		zoom = pose.zoom, facing = pose.facing, height = pose.height, side = pose.side,
	}
	StandStill(self)
	print(EDIT_PREFIX .. ("saved the framing of display %s."):format(self.displayId))
end

local function OnLiveModelMouseDown(self, mouseButton)
	if not (editMode and self.pose) or mouseButton ~= "LeftButton" then return end
	local x, y = CursorInUnits(self)
	self.dragStart = {
		x = x, y = y, turning = IsShiftKeyDown(),
		facing = self.pose.facing, side = self.pose.side, height = self.pose.height,
	}
	self.dragging = true
	Unpause(self)
	self:SetScript("OnUpdate", OnLiveModelDrag)
end

local function OnLiveModelMouseUp(self, mouseButton)
	if mouseButton == "LeftButton" then
		StopLiveModelDrag(self)
	elseif mouseButton == "RightButton" and editMode then
		SaveLiveModelPose(self)
	end
end

local function SetLiveModelMouse(model)
	model:EnableMouse(editMode)
	model:EnableMouseWheel(editMode)
	if not editMode then StopLiveModelDrag(model) end
end

local function GetLiveModel(button)
	if button.liveModel ~= nil then return button.liveModel or nil end
	local ok, model = pcall(CreateFrame, "PlayerModel", nil, button)
	-- Framing needs a custom camera; without one the automatic camera sits inside the model.
	if not (ok and model and type(model.SetDisplayInfo) == "function"
			and type(model.MakeCurrentCameraCustom) == "function"
			and type(model.SetCameraPosition) == "function"
			and type(model.SetCameraTarget) == "function") then
		if ok and model and model.Hide then model:Hide() end
		-- No model frames on this client: remember that and keep the pictures.
		button.liveModel = false
		return nil
	end
	-- Same box as bgImage: 128x64 at TOPLEFT -4, 13.
	model:SetSize(128, 64)
	model:SetPoint("TOPLEFT", button, "TOPLEFT", -4, 13)
	model:SetFrameLevel(button:GetFrameLevel() + 2)
	model:SetScript("OnModelLoaded", OnLiveModelLoaded)
	model:SetScript("OnMouseWheel", OnLiveModelWheel)
	model:SetScript("OnMouseDown", OnLiveModelMouseDown)
	model:SetScript("OnMouseUp", OnLiveModelMouseUp)
	model:SetScript("OnHide", StopLiveModelDrag)
	SetLiveModelMouse(model)
	model.button = button
	liveModels[#liveModels + 1] = model
	button.liveModel = model
	return model
end

local function DropLiveModel(model)
	if not model then return end
	model.displayId = nil
	model.failed = nil
	model.loadToken = (model.loadToken or 0) + 1
	model:Hide()
end

-- A model that has not loaded by now is not going to: show the picture instead.
-- It stays marked failed, so redrawing the same boss keeps the picture rather than
-- showing an empty box again, until RefreshLiveModels clears it for another try.
local function WatchLiveModelLoad(model)
	local token = model.loadToken
	C_Timer.After(LIVE_LOAD_TIMEOUT, function()
		if model.loadToken ~= token or model.loaded then return end
		model.failed = true
		model:Hide()
		model.button.bgImage:Show()
	end)
end

local function LoadLiveModel(model, displayId)
	model:Show()
	if model.displayId ~= displayId then
		-- Recycled onto a different boss: drop the old creature and load this one.
		-- A drag in progress belongs to the old boss and must not carry over.
		StopLiveModelDrag(model)
		model.displayId = displayId
		-- A fresh working copy, so the editor never edits the stored pose itself.
		model.pose = PoseFor(displayId)
		model.failed = nil
		model.loaded = false
		model.loadToken = (model.loadToken or 0) + 1
		-- Invisible until loaded, framed and paused; OnLiveModelLoaded shows it.
		model:SetAlpha(0)
		if type(model.SetPaused) == "function" then model:SetPaused(false) end
		model:ClearModel()
		WatchLiveModelLoad(model)
		model:SetDisplayInfo(displayId)
	end
	FrameLiveModel(model)
end

-- Returns whether a model is showing, so the caller knows to hide the picture.
local function ShowLiveModel(button, encounter, discovered)
	local displayIds = LiveModelsWanted() and discovered
		and CreatureModelService.GetDisplayIds(encounter.encounterID)
	local displayId = displayIds and displayIds[1]
	local model = displayId and PoseFor(displayId) and GetLiveModel(button)
	if not model then
		DropLiveModel(button.liveModel)
		return false
	end
	if model.failed and model.displayId == displayId then
		-- Timed out on this boss already: keep the picture, and the failed mark.
		model:Hide()
		return false
	end
	LoadLiveModel(model, displayId)
	return true
end

-- Reload and reframe every model, after the option or a pose has changed.
function component.RefreshLiveModels()
	for _, model in ipairs(liveModels) do model.displayId = nil end
	component.RefreshEncounters()
end

-- A real global, so it can be /run: see the editor comment above GetLiveModel.
_G.AGC_EditBossModels = function(on)
	editMode = on and true or false
	for _, model in ipairs(liveModels) do SetLiveModelMouse(model) end
	if editMode then
		print(EDIT_PREFIX .. "boss model editing on: wheel zoom, drag pan and lift, "
			.. "Shift-drag turn, right-click save, Ctrl-right-click clear. "
			.. "AGC_EditBossModels(false) to stop.")
	else
		print(EDIT_PREFIX .. "boss model editing off.")
	end
	component.RefreshLiveModels()
end

function component.Init(components_)
	components = components_
	local info = EncounterJournal.encounter.info
	encountersScrollBox = CreateFrame("Frame", nil, info, "WowScrollBoxList")
	EncounterJournal.encounter.info.BossesScrollBox = encountersScrollBox
	encountersScrollBox:SetSize(338, 382)
	encountersScrollBox:SetPoint("BOTTOMLEFT", 25, 1)
	local encountersScrollBar = CreateFrame("EventFrame", nil, info, "MinimalScrollBar")
	EncounterJournal.encounter.info.BossesScrollBar = encountersScrollBar
	encountersScrollBar:SetPoint("TOPLEFT", encountersScrollBox, "TOPRIGHT", 5, -5)
	encountersScrollBar:SetPoint("BOTTOMLEFT", encountersScrollBox, "BOTTOMRIGHT", 5, 5)
	sharedHighlightFrame = CreateFrame("Frame", nil, encountersScrollBox)
	sharedHighlightFrame:Hide()
	local highlightTexture = sharedHighlightFrame:CreateTexture()
	highlightTexture:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	highlightTexture:SetTexCoord(0.00195313, 0.63671875, 0.15820313, 0.21191406)
	highlightTexture:SetAllPoints(sharedHighlightFrame)
	local function BossButtonInitializer(button, encounter)
		button.encounter = encounter
		if (not button.initialized) then
			button:SetSize(325, 55)
			button.DefeatedOverlay = CreateFrame("Button", nil, button)
			button.DefeatedOverlay:SetSize(16, 16)
			button.DefeatedOverlay:SetFrameLevel(150)
			button.DefeatedOverlay:SetPoint("BOTTOMLEFT", 4, 0)
			button.DefeatedOverlay.Icon = button.DefeatedOverlay:CreateTexture(nil, "BACKGROUND")
			Atlas.SetAtlas(button.DefeatedOverlay.Icon, "Map-MarkedDefeated", true)
			button.DefeatedOverlay.Icon:SetPoint("CENTER")
			local creatureFrame = CreateFrame("Frame", nil, button)
			creatureFrame:SetSize(1, 1)
			creatureFrame:SetPoint("TOPLEFT", -4, 13)
			button.bgImage = creatureFrame:CreateTexture()
			button.bgImage:SetDrawLayer("OVERLAY", 6)
			button.bgImage:SetTexture("Interface/EncounterJournal/UI-EJ-BOSS-Default")
			button.bgImage:SetSize(128, 64)
			button.bgImage:SetPoint("TOPLEFT")
			local normal = button:CreateTexture()
			normal:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
			normal:SetTexCoord(0.00195313, 0.63671875, 0.21386719, 0.26757813)
			button:SetNormalTexture(normal)
			local pushed = button:CreateTexture()
			pushed:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
			pushed:SetTexCoord(0.00195313, 0.63671875, 0.10253906, 0.15625000)
			button:SetPushedTexture(pushed)
			local highlight = button:CreateTexture()
			highlight:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
			highlight:SetTexCoord(0.00195313, 0.63671875, 0.15820313, 0.21191406)
			button:SetHighlightTexture(highlight)
			button.name = button:CreateFontString()
			button.name:SetJustifyH("LEFT")
			button.name:SetJustifyV("MIDDLE")
			button.name:SetTextColor(0.87, 0.659, 0.463)
			button.name:SetSize(160, 40)
			button.name:SetPoint("LEFT", 105, -3)
			button:SetFontString(button.name)
			button:SetNormalFontObject("GameFontNormalMed3")
			button:SetHighlightFontObject("GameFontNormalMed3")
			button:SetDisabledFontObject("GameFontHighlightMedium")
			button:SetScript("OnClick", EncounterButton_OnClick)
			button:SetScript("OnEnter", BossOnEnter)
			button:SetScript("OnLeave", BossOnLeave)
			button.initialized = true
		end
		if (encounter and encounter == AdventureGuideNavigationService.GetEncounter()) then
			sharedHighlightFrame:SetParent(button)
			sharedHighlightFrame:SetAllPoints(button)
			sharedHighlightFrame:Show()
		elseif (sharedHighlightFrame:GetParent() == button) then
			sharedHighlightFrame:Hide()
		end
		button.encounter = encounter
		-- A boss this character has not met shows as an unnamed silhouette while the
		-- discovery mode is on. IsDiscovered is always true while it is off.
		local instance = AdventureGuideNavigationService.GetInstance()
		local discovered = DiscoveryService.IsDiscovered(instance and instance.name, encounter)
		button.name:SetText(discovered and encounter.name or DiscoveryService.UNKNOWN_NAME);
		-- These buttons are recycled by the scroll box, so a boss with no portrait
		-- must be given the default explicitly: the one set when the button was
		-- created has long since been overwritten by whichever boss used it last.
		-- Same fallback as ModelFrame does for a missing instance splash.
		button.bgImage:SetTexture((discovered and encounter.portrait)
			or "Interface/EncounterJournal/UI-EJ-BOSS-Default");
		-- A live model in place of the picture, where the boss has been framed.
		if ShowLiveModel(button, encounter, discovered) then
			button.bgImage:Hide()
		else
			button.bgImage:Show()
		end
		if (encounter.defeated == 1) then
			button.DefeatedOverlay:Show()
		else
			button.DefeatedOverlay:Hide()
		end
	end
	local bossView = CreateScrollBoxListLinearView();
	bossView:SetElementExtent(55)
	bossView:SetElementInitializer("Button", BossButtonInitializer);
	bossView:SetPadding(10,0,0,20,15);
	ScrollUtil.InitScrollBoxListWithScrollBar(encountersScrollBox, encountersScrollBar, bossView);
end

function component.SetInstance(instance, dungeonName)
	if not encountersScrollBox then
		return
	end
	local dataProvider = CreateDataProvider();
	encountersScrollBox:SetDataProvider(dataProvider);
	for _, encounter in ipairs(instance) do
		encounter.dungeonName = dungeonName
		dataProvider:Insert(encounter)
	end
end

function component.RefreshEncounters()
	local currentInstance = AdventureGuideNavigationService.GetInstance()

	if currentInstance and currentInstance.name then
		component.SetInstance(currentInstance, currentInstance.name)
	else
		local instanceName = GetInstanceInfo()
		if instanceName and instanceName ~= "" then
			local dungeons = InstanceService.GetDungeons()
			for _, dungeon in ipairs(dungeons) do
				if dungeon.name == instanceName then
					component.SetInstance(dungeon, instanceName)
					return
				end
			end

			local raids = InstanceService.GetRaids()
			for _, raid in ipairs(raids) do
				if raid.name == instanceName then
					component.SetInstance(raid, instanceName)
					return
				end
			end
		end
	end
end

local function CheckLegacyRefreshFlag()
	if _G.AdventureGuideClassic_UI_Encounters_Refresh then
		_G.AdventureGuideClassic_UI_Encounters_Refresh = false
		component.RefreshEncounters()
	end
end

C_Timer.NewTicker(0.5, CheckLegacyRefreshFlag)

UI.Add(component)
