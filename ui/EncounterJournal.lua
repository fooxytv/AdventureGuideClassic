--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("EncounterJournal")
local components
local currentView
local version = C_AddOns.GetAddOnMetadata(addonName, "Version")

function component.Init(components_)
    components = components_
    -- Create the base window and portrait image
    EncounterJournal = CreateFrame("Frame", addonName .. "_EncounterJournal", UIParent, "PortraitFrameTemplate")
    component.frame = EncounterJournal
    EncounterJournal:SetSize(800, 496)
    EncounterJournal:EnableMouse(true)
    EncounterJournal:SetToplevel(true)

    -- Create version icon -- todo: This should be moved to a separate component and moved..
    local emptyRingTexture = "Interface\\Common\\portrait-ring-withbg"
    local helpTexture = "Interface\\Common\\help-i"
    local highlightTexture = "Interface\\Common\\portrait-ring-withbg-highlight"

    EncounterJournal.versionIcon = CreateFrame("Frame", addonName .. "_VersionIcon", EncounterJournal)
    EncounterJournal.versionIcon:SetSize(35, 35)
    EncounterJournal.versionIcon:SetPoint("LEFT", EncounterJournal.portrait, "RIGHT", -5, 12)
    EncounterJournal.versionIcon.emptyRingTexture = EncounterJournal.versionIcon:CreateTexture()
    EncounterJournal.versionIcon.emptyRingTexture:SetAllPoints(EncounterJournal.versionIcon)
    EncounterJournal.versionIcon.emptyRingTexture:SetTexture(emptyRingTexture)
    EncounterJournal.versionIcon.helpTexture = EncounterJournal.versionIcon:CreateTexture(nil, "ARTWORK")
    EncounterJournal.versionIcon.helpTexture:SetAllPoints(EncounterJournal.versionIcon)
    EncounterJournal.versionIcon.helpTexture:SetTexture(helpTexture)
    EncounterJournal.versionIcon.helpTexture:SetBlendMode("ADD")
    EncounterJournal.versionText = EncounterJournal:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    EncounterJournal.versionText:SetPoint("LEFT", EncounterJournal.versionIcon, "RIGHT", 5, 0)
    EncounterJournal.versionText:SetText("v" .. version)
    EncounterJournal.versionText:Hide()
    EncounterJournal.versionIcon:SetScript("OnEnter", function (self)
        -- EncounterJournal.versionText:Show()
        EncounterJournal.versionIcon.emptyRingTexture:SetAllPoints(EncounterJournal.versionIcon)
        EncounterJournal.versionIcon.emptyRingTexture:SetTexture(highlightTexture)
        local name = UnitName("player")
        local class = select(2,UnitClass("player"))
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", -15, -7)
        GameTooltip:AddLine("Information")
        GameTooltip:AddLine("Name: |c"..RAID_CLASS_COLORS[class].colorStr..name.."|r",.65,.85,1)
        GameTooltip:AddLine("Version: |c"..RAID_CLASS_COLORS[class].colorStr..version.."|r",.65,.85,1)
        GameTooltip:AddLine("Release: |c"..RAID_CLASS_COLORS[class].colorStr.."Development".."|r",.65,.85,1)
        GameTooltip:Show()
    end)

    EncounterJournal.versionIcon:SetScript("OnLeave", function(self)
        -- EncounterJournal.versionText:Hide()
        EncounterJournal.versionIcon.emptyRingTexture:SetAllPoints(EncounterJournal.versionIcon)
        EncounterJournal.versionIcon.emptyRingTexture:SetTexture(emptyRingTexture)
        GameTooltip:Hide()
    end)

    EncounterJournal.title = _G[addonName .. "_EncounterJournalTitleText"]
    EncounterJournal.title:SetText("Adventure Guide")
    EncounterJournal.portrait = _G[addonName .. "_EncounterJournalPortrait"]
    EncounterJournal.portrait:SetTexture("Interface\\EncounterJournal\\UI-EJ-PortraitIcon")
    if (not EncounterJournal.portraitMask) then
        local mask = EncounterJournal:CreateMaskTexture()
        mask:SetAllPoints(EncounterJournal.portrait)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        EncounterJournal.portrait:AddMaskTexture(mask)
        EncounterJournal.portraitMask = mask
    end
    if (SavedVariables.EncounterJournalLocation) then
        EncounterJournal:ClearAllPoints()
        EncounterJournal:SetPoint(unpack(SavedVariables.EncounterJournalLocation))
    else
        EncounterJournal:SetPoint("CENTER")
    end
    EncounterJournal:SetScale(SettingsService.GetScale())
    SettingsService.RegisterScaleListener(function(value)
        EncounterJournal:SetScale(value)
    end)
    EncounterJournal:RegisterForDrag("LeftButton")
    EncounterJournal:SetClampedToScreen(true)
    EncounterJournal:SetScript("OnDragStart", function(self)
        EncounterJournal:SetMovable(true)
        if not self.isLocked then
            self:StartMoving()
        end
    end)
    EncounterJournal:SetScript("OnDragStop", function(self)
        EncounterJournal:SetMovable(false)
        self:StopMovingOrSizing()
        SavedVariables.EncounterJournalLocation = { self:GetPoint() }
    end)
    EncounterJournal:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN);
    end)
    EncounterJournal:SetScript("OnHide", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE);
    end)
    EncounterJournal.inset = CreateFrame("Frame", EncounterJournal:GetName() .. "Inset", EncounterJournal, "InsetFrameTemplate")
    EncounterJournal.inset:SetPoint("TOPRIGHT", -4, -60)
    EncounterJournal.inset:SetPoint("BOTTOMLEFT", 4, 5)
    EncounterJournal:SetShown(false)
    table.insert(UISpecialFrames, EncounterJournal:GetName())
end

function component.SetCurrentView(newView)
    if (currentView and currentView ~= newView) then
        currentView:Hide()
        currentView = newView
        currentView:Show()
    else
        currentView = newView
        currentView:Show()
    end
end

UI.Add(component)

local initialized = false

local function EnsureInitialized()
    if (not initialized) then
        UI.Init()
        initialized = true
    end
end

function UI.ToggleEncounterJournal()
    EnsureInitialized()

    local wasHidden = not EncounterJournal:IsShown()
    EncounterJournal:SetShown(not EncounterJournal:IsShown())
    --[[
        Reopening lands on the tab it was closed on. It used to land on the overview
        however it was left, while the tab strip still showed the old tab selected,
        so the Loot tab sat lit above the overview's text.

        Closing did half of that: the branch below used to show the overview on the
        way out as well, which threw the loot view away before it could be returned
        to. There is nothing to draw in a frame that is being hidden, so it is gone.
    ]]
    if wasHidden and EncounterJournal:IsShown() then
        local autoNavigated = AdventureGuideNavigationService.AutoNavigateToCurrentInstance(components)
        if not autoNavigated
                and (AdventureGuideNavigationService.GetEncounter()
                    or AdventureGuideNavigationService.GetInstance()) then
            components.InfoTabs.ShowSelectedView()
        end
    end
end

local function FindEncounter(instance, bossName)
    for _, encounter in ipairs(instance) do
        if encounter.name == bossName then return encounter end
    end
    return nil
end

--[[
    Land on a boss with its loot open, which is the same place the search results go.
    Callers only hold names, so the instance and the boss are resolved back to their
    tables here. A boss name that matches nothing leaves the instance's page showing.

    Safe to call before the journal has ever been opened: it initialises the UI first,
    and it shows the journal if hidden but never hides it. It does not run the
    auto-navigate that ToggleEncounterJournal does on open, because that would pick the
    current instance over the boss asked for.

    Forever bosses carry no encounterID, so the nav bar is given nil for it, exactly as
    the search results do; the boss is matched by name.
]]
function UI.ShowEncounter(instanceName, bossName)
    local instance = InstanceService.GetInstanceByName(instanceName)
    if not instance then return end
    EnsureInitialized()
    -- Showing the journal plays its own open sound in OnShow, so the page-turn
    -- sound is only for a journal that was already open.
    if EncounterJournal:IsShown() then
        PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
    else
        EncounterJournal:Show()
    end
    AdventureGuideNavigationService.Reset()
    --[[
        Clicking through leaves the journal showing a dungeon or a raid, so the lit
        tab has to agree with that rather than still claiming the wishlist, and the
        instance list behind it has to be the one Home will draw. The nav bar works
        dungeon-or-raid out from the selection itself, so this only has to match it.
    ]]
    local isRaid = false
    for _, raid in ipairs(InstanceService.GetRaids() or { }) do
        if raid.name == instance.name then
            isRaid = true
            break
        end
    end
    AdventureGuideNavigationService.SetInstances(
            isRaid and InstanceService.GetRaids() or InstanceService.GetDungeons())
    components.InstanceSelect.SetTitle(isRaid and RAIDS or DUNGEONS)
    components.EncounterJournalTabs.SelectTab(
            isRaid and EncounterJournal.raidsTab or EncounterJournal.dungeonsTab)
    AdventureGuideNavigationService.SetInstance(instance)
    local encounter = bossName and FindEncounter(instance, bossName)
    if encounter then
        AdventureGuideNavigationService.SetEncounter(encounter)
    end
    components.EncounterFrame.ShowInstanceInfo(instance)
    components.NavBar.SetInstance(instance)
    if encounter then
        components.NavBar.SetEncounter(encounter.encounterID)
        components.NavBar.Refresh(AdventureGuideNavigationService.GetEncounterName())
        if components.Loot and components.Loot.Show then
            components.Loot.Show()
        end
    end
end
