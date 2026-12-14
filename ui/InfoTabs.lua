--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("InfoTabs")
local components
local overviewTab, lootTab, questTab, abilitiesTab, modelTab
local selectedTab
local isOverviewTabSelected = true
local isLootTabSelected = false
local isQuestTabSelected = false
local isAbilitiesTabSelected = false
local isModelTabSelected = false

local function AddTab(label)
	local tab = CreateFrame("Button", nil, EncounterJournal.encounter.info)
	tab:SetFrameLevel(510)
	tab:SetSize(63, 57)
	local normalTexture = tab:CreateTexture()
	normalTexture:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	normalTexture:SetSize(63, 57)
	normalTexture:SetTexCoord(0.25585938, 0.37890625, 0.90332031, 0.95898438)
	tab:SetNormalTexture(normalTexture)
	local pushedTexture = tab:CreateTexture()
	pushedTexture:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	pushedTexture:SetSize(63, 57)
	pushedTexture:SetTexCoord(0.12890625, 0.25195313, 0.90332031, 0.95898438)
	tab:SetPushedTexture(pushedTexture)
	local disabledTexture = tab:CreateTexture()
	disabledTexture:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	disabledTexture:SetSize(63, 57)
	disabledTexture:SetTexCoord(0.25585938, 0.37890625, 0.90332031, 0.95898438)
	disabledTexture:SetDesaturated(true)
	tab:SetDisabledTexture(disabledTexture)
	local highlightTexture = tab:CreateTexture()
	highlightTexture:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	highlightTexture:SetSize(63, 57)
	highlightTexture:SetTexCoord(0.00195313, 0.12500000, 0.90332031, 0.95898438)
	tab:SetHighlightTexture(highlightTexture)
	tab.unselected = tab:CreateTexture(nil, "OVERLAY")
	tab.unselected:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	tab.unselected:SetSize(48, 43)
	tab.unselected:SetPoint("RIGHT", -6, 0)
	tab.selected = tab:CreateTexture(nil, "OVERLAY")
	tab.selected:SetTexture("Interface/EncounterJournal/UI-EncounterJournalTextures")
	tab.selected:SetSize(48, 43)
	tab.selected:SetPoint("CENTER", tab.unselected, "CENTER", 0, 0)
	tab.selected:Hide()
	return tab
end

function component.Init(components_)
	components = components_
	overviewTab = AddTab("Overview")
	selectedTab = overviewTab
	EncounterJournal.encounter.info.overviewTab = overviewTab
	overviewTab:SetPoint("TOPLEFT", EncounterJournal.encounter.info, "TOPRIGHT", -12, -35)
	overviewTab.unselected:SetTexCoord(0.85546875, 0.94921875, 0.52441406, 0.56640625)
	overviewTab.selected:SetTexCoord(0.90234375, 0.99609375, 0.26953125, 0.31152344)
	overviewTab:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR", 0, 0)
		GameTooltip:AddLine("Overview")
		GameTooltip:Show()
	end)
	overviewTab:SetScript("OnLeave", function (self)
		GameTooltip:Hide()
	end)
	overviewTab:SetScript("OnClick", function()
		if (AdventureGuideNavigationService.GetEncounter()) then
			components.DynamicContentScroller.ShowOverview()
		else
			components.InstanceOverview.Show(AdventureGuideNavigationService.GetInstance())
		end
		selectedTab = overviewTab
		component.Refresh()
		--tab.onclickFunc()
		--PanelTemplates_Tab_OnClick(tab, EncounterJournal.encounter.info)
		--PanelTemplates_SetTab(EncounterJournal.encounter.info, tabIdx)
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		isOverviewTabSelected = true
		isLootTabSelected = false
		isQuestTabSelected = false
		isAbilitiesTabSelected = false
		isModelTabSelected = false
	end)
	lootTab = AddTab("Loot")
	EncounterJournal.encounter.info.lootTab = lootTab
	lootTab:SetPoint("TOP", overviewTab, "BOTTOM", 0, 2)
	lootTab.unselected:SetTexCoord(0.73046875, 0.82421875, 0.61816406, 0.66015625)
	lootTab.selected:SetTexCoord(0.63281250, 0.72656250, 0.61816406, 0.66015625)
	lootTab:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR", 0, 0)
		GameTooltip:AddLine("Loot")
		GameTooltip:Show()
	end)
	lootTab:SetScript("OnLeave", function (self)
		GameTooltip:Hide()
	end)
	lootTab:SetScript("OnClick", function()
		components.Loot.Show()
		selectedTab = lootTab
		component.Refresh()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		isOverviewTabSelected = false
		isLootTabSelected = true
		isQuestTabSelected = false
		isAbilitiesTabSelected = false
		isModelTabSelected = false
	end)

	modelTab = AddTab("Model")
	EncounterJournal.encounter.info.modelTab = modelTab
	modelTab:SetPoint("TOP", lootTab, "BOTTOM", 0, 2)
	modelTab.unselected:SetTexCoord(0.90234375, 1, 0.662109375, 0.705078125)
	modelTab.selected:SetTexCoord(0.8046875, 0.900390625, 0.662109375, 0.705078125)
	modelTab:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR", 0, 0)
		GameTooltip:AddLine("Model")
		GameTooltip:Show()
	end)
	modelTab:SetScript("OnLeave", function ()
		GameTooltip:Hide()
	end)
	modelTab:SetScript("OnClick", function()
		if not components.ModelFrame.Show() then return end
		selectedTab = modelTab
		component.Refresh()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		isOverviewTabSelected = false
		isLootTabSelected = false
		isQuestTabSelected = false
		isAbilitiesTabSelected = false
		isModelTabSelected = true
	end)

	--[[
		Quests belong to the instance rather than to a boss, so unlike Loot and Model
		this one is live on the instance page and disabled once an encounter is open.

		The icon is a standalone quest texture, not a crop of
		UI-EncounterJournalTextures: that sheet has no quest art. It needs re-anchoring
		because AddTab lays its artwork out for that sheet's wide crops, and a square
		icon left on those anchors sits off to the right.
	]]
	questTab = AddTab("Quest")
	EncounterJournal.encounter.info.questTab = questTab
	questTab:SetPoint("TOP", modelTab, "BOTTOM", 0, 2)
	for _, texture in ipairs({ questTab.unselected, questTab.selected }) do
		texture:ClearAllPoints()
		texture:SetTexture("Interface/GossipFrame/AvailableQuestIcon")
		texture:SetSize(25, 25)
		texture:SetPoint("CENTER", questTab, "CENTER")
		texture:SetDrawLayer("OVERLAY")
	end
	questTab:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR", 0, 0)
		GameTooltip:AddLine("Quests")
		GameTooltip:Show()
	end)
	questTab:SetScript("OnLeave", function ()
		GameTooltip:Hide()
	end)
	questTab:SetScript("OnClick", function()
		components.QuestList.Show(AdventureGuideNavigationService.GetInstance())
		selectedTab = questTab
		component.Refresh()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		isOverviewTabSelected = false
		isLootTabSelected = false
		isQuestTabSelected = true
		isAbilitiesTabSelected = false
		isModelTabSelected = false
	end)

	--[[
		Anchored under Quest rather than under Loot, where the commented-out version
		had it: that was written before Model and Quest existed, and would push both
		down a row. Appending leaves the four tabs already verified in game alone.

		Enabled only for a boss that has abilities recorded. 240 of the 389 encounters
		in the data have none, so this is greyed out more often than not -- the same
		way Model is when a boss has no creature display.
	]]
	abilitiesTab = AddTab("Abilities")
	EncounterJournal.encounter.info.abilitiesTab = abilitiesTab
	abilitiesTab:SetPoint("TOP", questTab, "BOTTOM", 0, 2)
	abilitiesTab.unselected:SetTexCoord(0.904296875, 0.99609375, 0.70703125, 0.748046875)
	abilitiesTab.selected:SetTexCoord(0.806640625, 0.8984375, 0.70703125, 0.748046875)
	abilitiesTab:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR", 0, 0)
		GameTooltip:AddLine("Abilities")
		GameTooltip:Show()
	end)
	abilitiesTab:SetScript("OnLeave", function ()
		GameTooltip:Hide()
	end)
	abilitiesTab:SetScript("OnClick", function()
		components.DynamicContentScroller.ShowAbilities()
		selectedTab = abilitiesTab
		component.Refresh()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		isOverviewTabSelected = false
		isLootTabSelected = false
		isQuestTabSelected = false
		isAbilitiesTabSelected = true
		isModelTabSelected = false
	end)
end

local function selectTab(tab)
	tab.selected:Show()
	tab.unselected:Hide()
	tab:SetHighlightLocked(true)
	tab:SetEnabled(true)
end

local function unselectTab(tab)
	tab.selected:Hide()
	tab.unselected:Show()
	tab:SetHighlightLocked(false)
	tab:SetEnabled(true)
	tab.unselected:SetDesaturated(false)
end

local function disableTab(tab)
	tab.selected:Hide()
	tab.unselected:Show()
	tab:SetHighlightLocked(false)
	tab:SetEnabled(false)
	tab.unselected:SetDesaturated(true)
end

-- function component.Refresh()
-- 	selectTab(selectedTab)
-- 	if (selectedTab ~= overviewTab) then
-- 		unselectTab(overviewTab)
-- 	end
-- 	if (selectedTab ~= lootTab) then
-- 		if (AdventureGuideNavigationService.GetEncounter()) then
-- 			unselectTab(lootTab)
-- 		else
-- 			disableTab(lootTab)
-- 		end
-- 	end

	-- Comment out the below code
	-- disableTab(questTab)
	-- disableTab(abilitiesTab)
	-- disableTab(modelTab)
	-- if (selectedTab ~= abilitiesTab) then
	-- 	if (AdventureGuideNavigationService.GetEncounter()) then
	-- 		unselectTab(abilitiesTab)
	-- 	else
	-- 		disableTab(abilitiesTab)
	-- 	end
	-- end
	-- if (selectedTab ~= modelTab) then
	-- 	if (AdventureGuideNavigationService.GetEncounter()) then
	-- 		unselectTab(modelTab)
	-- 	else
	-- 		disableTab(modelTab)
	-- 	end
	-- end
-- end

function component.SelectOverview()
	selectedTab = overviewTab
	isOverviewTabSelected = true
	isLootTabSelected = false
	isQuestTabSelected = false
	isAbilitiesTabSelected = false
	isModelTabSelected = false
end

function component.SelectQuests()
	selectedTab = questTab
	isOverviewTabSelected = false
	isLootTabSelected = false
	isQuestTabSelected = true
	isAbilitiesTabSelected = false
	isModelTabSelected = false
end

--[[
	Draw the page the selected tab stands for.

	Refresh paints the tab strip from selectedTab; it does not put anything in the
	frame. Something else always had to do that, and on reopening the journal that
	something showed the overview unconditionally -- so the Loot tab sat lit above
	the overview's text. This is the missing half.

	The conditions are the ones Refresh uses to decide whether a tab is enabled at
	all, so a tab that cannot be drawn here is one that would be disabled anyway,
	and it falls back to the overview exactly as switching boss already does.
]]
function component.ShowSelectedView()
	local encounter = AdventureGuideNavigationService.GetEncounter()
	local instance = AdventureGuideNavigationService.GetInstance()

	local function FallBackToOverview()
		if encounter then
			components.DynamicContentScroller.ShowOverview()
		elseif instance then
			components.InstanceOverview.Show(instance)
		end
		component.SelectOverview()
	end

	if selectedTab == lootTab and (encounter or #InstanceService.GetEncounters(instance) > 0) then
		components.Loot.Show()
	elseif selectedTab == questTab and not encounter
			and instance and QuestService.HasQuests(instance.name) then
		components.QuestList.Show(instance)
	elseif selectedTab == modelTab and encounter
			and CreatureModelService.HasModels(encounter.encounterID) then
		if not components.ModelFrame.Show() then
			FallBackToOverview()
		end
	elseif selectedTab == abilitiesTab
			and #AdventureGuideNavigationService.GetEncounterAbilities() > 0 then
		components.DynamicContentScroller.ShowAbilities()
	else
		FallBackToOverview()
	end
	component.Refresh()
end

function component.Refresh()
	selectTab(selectedTab)
	if (selectedTab ~= overviewTab) then
		unselectTab(overviewTab)
	end
	if (selectedTab ~= lootTab) then
		-- Enabled on the instance page too, where it lists every boss's loot at once.
		local lootInstance = AdventureGuideNavigationService.GetInstance()
		if (AdventureGuideNavigationService.GetEncounter()
			or (lootInstance and #InstanceService.GetEncounters(lootInstance) > 0)) then
			unselectTab(lootTab)
		else
			disableTab(lootTab)
		end
	end
	if (selectedTab ~= questTab) then
		local instance = AdventureGuideNavigationService.GetInstance()
		if (not AdventureGuideNavigationService.GetEncounter()
			and instance and QuestService.HasQuests(instance.name)) then
			unselectTab(questTab)
		else
			disableTab(questTab)
		end
	end
	if (selectedTab ~= modelTab) then
		local encounter = AdventureGuideNavigationService.GetEncounter()
		if (encounter and CreatureModelService.HasModels(encounter.encounterID)) then
			unselectTab(modelTab)
		else
			disableTab(modelTab)
		end
	end
	if (selectedTab ~= abilitiesTab) then
		-- Empty when there is no encounter at all, so the instance page disables it
		-- without a second check.
		if (#AdventureGuideNavigationService.GetEncounterAbilities() > 0) then
			unselectTab(abilitiesTab)
		else
			disableTab(abilitiesTab)
		end
	end
end

function component.GetSelectedTabName()
	if isOverviewTabSelected then
		return "Overview"
	end
	if isLootTabSelected then
		return "Loot"
	end
	if isQuestTabSelected then
		return "Quest"
	end
	if isAbilitiesTabSelected then
		return "Abilities"
	end
	if isModelTabSelected then
		return "Model"
	end
end

UI.Add(component)
