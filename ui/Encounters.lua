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
	SPIKE (spike/live-boss-models): a live, posed creature model in each boss
	button instead of the static 128x64 portrait. Throwaway -- here to find out
	whether it looks and performs well enough, not to be merged as is.

	Alcaz Prison only. /run AGC_LiveBossModels(false) puts the pictures back,
	/run AGC_LiveBossModels(true) brings the models back. Two optional extra
	arguments tune the default framing live: AGC_LiveBossModels(true, zoom, lift),
	zoom as a camera distance multiple and lift as a fraction of model height.

	Framing: the boss's Portrait Studio pose if one is saved for its display id,
	else the default head-and-shoulders below. A studio pose was dialled in to fill
	the studio's guide box (61 * GUIDE_SCALE 3.6 = 220 of the model's 512 height,
	both centred on the same point), so its zoom is scaled by that ratio to put
	the guide box's contents into a 64 high button.
]]
local LIVE_INSTANCE = "Alcaz Prison"
local LIVE_SETTLE_DELAY = 5.0
local STUDIO_GUIDE_FIT = (61 * 3.6) / 512
local LIVE_DEFAULT_HEIGHT = 2
local liveModelsOn = true
local liveModels = { }
-- The default bust: close in, centred on the upper chest so the crown sits near
-- the top, slightly turned like the shipped portraits.
local liveDefault = { zoom = 0.45, lift = 0.42, facing = 0.35 }

local function LivePreset(displayId)
	local poses = SavedVariables and SavedVariables.PortraitStudioPoses
	local saved = poses and poses[displayId]
	if saved then
		return {
			scale = (saved.zoom or 1) * STUDIO_GUIDE_FIT,
			y = saved.side or 0,
			z = saved.height or 0,
			facing = saved.facing or 0,
		}
	end
	local height = CreatureModelService.GetHeight(displayId) or LIVE_DEFAULT_HEIGHT
	return {
		scale = liveDefault.zoom,
		y = 0,
		z = liveDefault.lift * height,
		facing = liveDefault.facing,
	}
end

local function FrameLiveModel(model)
	if not model.displayId then return end
	local preset = LivePreset(model.displayId)
	if components and components.ModelFrame and components.ModelFrame.AimCameraAt then
		components.ModelFrame.AimCameraAt(model,
			CreatureModelService.GetHeight(model.displayId), preset)
	end
	if model.SetFacing then model:SetFacing(preset.facing) end
end

--[[
	SPIKE: drop shadow. A second model of the same display behind the main one,
	offset down-right, turned into a black silhouette at partial strength, like
	the soft shadow the static portraits carry. /run AGC_LiveBossShadow(false|true).

	Silhouette, first that the client has: fog (black, starting at the camera,
	so the whole creature is fully fogged), else lighting with no ambient or
	diffuse light. Strength through SetModelAlpha, else the frame's SetAlpha.
	The method each shadow got is recorded and printed by AGC_LiveBossStats().
]]
local LIVE_SHADOW_DX, LIVE_SHADOW_DY = 2, -2
local LIVE_SHADOW_ALPHA = 0.55
local liveShadowOn = true

local function Silhouette(model)
	local method
	if type(model.SetFogColor) == "function" and type(model.SetFogNear) == "function"
		and type(model.SetFogFar) == "function" then
		model:SetFogColor(0, 0, 0)
		model:SetFogNear(0)
		model:SetFogFar(0.1)
		method = "fog"
	elseif type(model.SetLight) == "function" then
		-- The table form is the modern signature, the long list the old one.
		local ok = pcall(model.SetLight, model, true, {
			omnidirectional = false, point = CreateVector3D and CreateVector3D(0, 0, 0) or nil,
			ambientIntensity = 0, ambientColor = CreateColor and CreateColor(0, 0, 0) or nil,
			diffuseIntensity = 0, diffuseColor = CreateColor and CreateColor(0, 0, 0) or nil,
		})
		if not ok then
			ok = pcall(model.SetLight, model, true, false, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
		end
		method = ok and "light" or "none"
	else
		method = "none"
	end
	if type(model.SetModelAlpha) == "function" then
		model:SetModelAlpha(LIVE_SHADOW_ALPHA)
		method = method .. "+modelalpha"
	else
		model:SetAlpha(LIVE_SHADOW_ALPHA)
		method = method .. "+alpha"
	end
	model.silhouetteMethod = method
end

local function OnLiveModelLoaded(self)
	FrameLiveModel(self)
	if self.isShadow then Silhouette(self) end
	-- Hold still once the turn-and-settle animation after loading is done. Each
	-- model pauses LIVE_SETTLE_DELAY after its own load, so a shadow that loads
	-- with its creature freezes on the same frame of the animation.
	-- The token drops a pause meant for a display this button no longer shows.
	local token = self.loadToken
	C_Timer.After(LIVE_SETTLE_DELAY, function()
		if self.loadToken == token and type(self.SetPaused) == "function" then
			self:SetPaused(true)
		end
	end)
end

local function NewLiveModel(button, levelOffset, dx, dy)
	local ok, model = pcall(CreateFrame, "PlayerModel", nil, button)
	if not (ok and model and type(model.SetDisplayInfo) == "function") then
		return nil
	end
	-- Same box as bgImage: 128x64 at TOPLEFT -4, 13.
	model:SetSize(128, 64)
	model:SetPoint("TOPLEFT", button, "TOPLEFT", -4 + dx, 13 + dy)
	model:SetFrameLevel(button:GetFrameLevel() + levelOffset)
	model:EnableMouse(false)
	model:SetScript("OnModelLoaded", OnLiveModelLoaded)
	liveModels[#liveModels + 1] = model
	return model
end

local function GetLiveModel(button)
	if button.liveModel ~= nil then return button.liveModel or nil end
	local model = NewLiveModel(button, 2, 0, 0)
	if not model then
		button.liveModel = false
		return nil
	end
	-- The shadow sits one level below its creature.
	model.shadow = NewLiveModel(button, 1, LIVE_SHADOW_DX, LIVE_SHADOW_DY)
	if model.shadow then model.shadow.isShadow = true end
	button.liveModel = model
	return model
end

local function DropLiveModel(model)
	if not model then return end
	model.displayId = nil
	model.loadToken = (model.loadToken or 0) + 1
	model:Hide()
end

local function LoadLiveModel(model, displayId)
	model:Show()
	if model.displayId ~= displayId then
		-- Recycled onto a different boss: drop the old creature and load this one.
		model.displayId = displayId
		model.loadToken = (model.loadToken or 0) + 1
		if type(model.SetPaused) == "function" then model:SetPaused(false) end
		model:ClearModel()
		model:SetDisplayInfo(displayId)
	end
	FrameLiveModel(model)
	if model.isShadow then Silhouette(model) end
end

-- Returns whether a model is showing, so the caller knows to hide the picture.
local function ShowLiveModel(button, encounter, instance, discovered)
	local displayIds = liveModelsOn and discovered
		and instance and instance.name == LIVE_INSTANCE
		and CreatureModelService.GetDisplayIds(encounter.encounterID)
	local displayId = displayIds and displayIds[1]
	local model = displayId and GetLiveModel(button)
	if not model then
		if button.liveModel then
			DropLiveModel(button.liveModel)
			DropLiveModel(button.liveModel.shadow)
		end
		return false
	end
	LoadLiveModel(model, displayId)
	if model.shadow then
		if liveShadowOn then
			LoadLiveModel(model.shadow, displayId)
		else
			DropLiveModel(model.shadow)
		end
	end
	return true
end

local function ReloadLiveModels()
	-- Force every model to reload and reframe with the new settings.
	for _, model in ipairs(liveModels) do model.displayId = nil end
	component.RefreshEncounters()
end

_G.AGC_LiveBossModels = function(on, zoom, lift)
	liveModelsOn = on and true or false
	if zoom then liveDefault.zoom = zoom end
	if lift then liveDefault.lift = lift end
	ReloadLiveModels()
	print(("|cff66ff66[AGC]|r live boss models %s (zoom %.2f, lift %.2f)"):format(
		liveModelsOn and "on" or "off", liveDefault.zoom, liveDefault.lift))
end

_G.AGC_LiveBossShadow = function(on)
	liveShadowOn = on and true or false
	ReloadLiveModels()
	print(("|cff66ff66[AGC]|r live boss shadows %s"):format(liveShadowOn and "on" or "off"))
end

-- Crude cost readout, to compare shadows on and off.
_G.AGC_LiveBossStats = function()
	local shown, shadows, shadowsShown = 0, 0, 0
	local methods = { }
	for _, model in ipairs(liveModels) do
		if model:IsVisible() then shown = shown + 1 end
		if model.isShadow then
			shadows = shadows + 1
			if model:IsVisible() then
				shadowsShown = shadowsShown + 1
				local method = model.silhouetteMethod or "not yet loaded"
				methods[method] = (methods[method] or 0) + 1
			end
		end
	end
	print(("|cff66ff66[AGC]|r model frames %d (%d visible), shadows %d (%d visible), %.1f fps"):format(
		#liveModels, shown, shadows, shadowsShown, GetFramerate()))
	for method, count in pairs(methods) do
		print(("|cff66ff66[AGC]|r   silhouette %s: %d"):format(method, count))
	end
end
-- END SPIKE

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
		-- SPIKE: a live model in place of the picture, where there is one.
		if ShowLiveModel(button, encounter, instance, discovered) then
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
