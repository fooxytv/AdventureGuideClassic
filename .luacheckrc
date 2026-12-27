-- Luacheck configuration for Adventure Guide Classic

-- 5.1 because that is what the client runs, and because this addon depends on
-- setfenv, which does not exist in 5.2+.
std = "lua51"
max_line_length = false

exclude_files = {
    "ci/**",
    "tools/**",
    -- Third-party and vendored. Not ours to fix, and linting it only buries
    -- the findings that are.
    "lib/**",
    -- A separate addon with its own .luacheckrc, linted on its own in CI.
    "modules/**",
}

-- Every file starts with `select(2, ...).SetupGlobalFacade()`, which does
-- `setfenv(2, globalFacade)` -- so the file's environment is a table whose
-- __index falls through to _G. luacheck cannot see through setfenv, so every
-- name below reads to it as a plain global and has to be declared here.
--
-- That is what makes this list worth keeping accurate rather than silencing:
-- with the 11x diagnostics on, a mistyped API name is caught here instead of
-- resolving to nil through the facade and failing silently in game.

globals = {
    -- Namespaces and services the addon defines
    "UI", "Widgets", "Atlas", "DynamicTable", "SavedVariables",
    "SavedVariablesName", "addonName", "LayerProbe",
    "AdventureGuideNavigationService", "AdventureObjectives",
    "CreatureModelService", "DungeonMapService", "DungeonTrackerService",
    "EncounterObjective",
    "HyperlinkService",
    "ProgressService", "DiscoveryService",
    "EnchantService",
    "InstanceService", "LeatrixMapsService", "LockoutService", "LootFilterService",
    "ModelPresetService", "NPCService", "ProfessionService",
    "SearchService", "SettingsService", "SpellsByLevelService",
    "LevellingService",
    "SeasonalService", "SuggestionService",
    "TierTokenService", "TokenizedTextService", "UpgradeService", "WishlistService",

    -- Frames and widget mixins the addon creates. EncounterJournal is in here
    -- rather than read_globals because the addon builds its entire frame tree
    -- onto it, and SlashCmdList because it registers handlers into it -- both
    -- are writes, and read_globals would reject them as read-only.
    "EncounterJournal", "SlashCmdList",
    "Compat", "ForeverContentService", "QuestService",
    "AdventureGuideClassicEventToastManager", "DungeonMapFrame", "DungeonMap",
    "MapNavBar", "CollapsibleSectionWidgetTypeMixin", "WidgetTypeMixin",

    -- Mapping lookups (ui/mappings)
    "GetColorMapping", "GetDungeonInstanceMapping", "GetEquipMapping",
    "GetEquipRestrictions", "GetSeasons",

    -- Data tables and filter constants the addon defines
    "DUNGEONS", "RAIDS", "npcs",
    "FILTER_AOE", "FILTER_DAMAGE_DEALER", "FILTER_HEALER", "FILTER_OTHER",
    "FILTER_PERSONAL_RESPONSIBILITY", "FILTER_TANK",

    -- From lib/TomCats (excluded from linting, but it defines this)
    "I",

    -- ui/MinimapButton.lua, read from SlashCommands and Settings
    "MinimapButton",

    -- ui/PortraitGuide.lua's retail-guide overlay, read guarded from
    -- ui/PortraitStudio.lua so the studio works without it
    "PortraitGuide",

    -- The embedded libraries' registry. LibDataBroker and LibDBIcon are reached
    -- through it rather than by name, so it is the only one declared here.
    "LibStub",

    -- Another addon's, not ours: EllesmereUI's skinning API, read in
    -- ui/EllesmereUISkin.lua. Absent on Era and BCC, which its own client gate
    -- blocks, so it is read guarded and never assigned.
    "EllesmereUI",

    -- Another addon's again: Leatrix Maps' saved variables, read guarded in
    -- services/LeatrixMapsService.lua to see whether its dungeon maps are on.
    "LeaMapsDB",

    -- Saved variables, per the .toc
    "AdventureGuideClassic_Account", "AdventureGuideClassic_Lockout",

    -- Slash commands and the debug/test entry points driven from todo.md
    "SLASH_ADVENTUREGUIDECLASSIC1", "SLASH_AGCTEST1",
    "AdventureGuideClassic_DebugEvents",
    "AGC_CheckEquipped", "AGC_DebugEnchants", "AGC_DebugLootFilter", "AGC_DebugUpgrades",
    "AGC_ResetAllEncounters",
    "AGC_ResetInstance", "AGC_ToggleDebug", "AGC_Wishlist",
    "AGC_ModelDump", "AGC_ModelPoke", "AGC_PortraitGuide",
    "PortraitGuides",
    -- data/PortraitGuideCatalog.lua: every retail boss portrait, for the studio's
    -- guide picker. Read guarded from ui/PortraitGuide.lua and ui/PortraitStudio.lua.
    "PortraitGuideCatalog",
    "AGC_NpcDisplays", "AGC_NpcPreview", "AGC_PreviewQuests", "AGC_QuestHelp", "AGC_Probe", "AGC_ProbeEvents",
    "AGC_ProbeLFG", "AGC_ProbeWaypoint", "AGC_Waypoint",
    "AGC_Ids", "SLASH_AGCIDS1",
    "AGC_MarkDefeated", "AGC_MarkInstanceDefeated", "AGC_ProgressDump",
    "AGC_SimulateKill",
    "AGC_SetLeftOff",
    "AGC_PreviewTracker", "AGC_StartTrackerRun",
    "AGC_ResetAllDungeons",
    "AGC_TextDump",
    "SLASH_AGCPROBE1", "SLASH_AGCPROBEEVENTS1",
    "TestBossDefeatedToast", "TestBossDefeatedToastCustom",
    "TestLevelUpToast", "TestLevelUpToastAt",
    "TestWishlistToast", "TestWishlistToastCustom",
}

read_globals = {
    -- API namespaces
    "C_AddOns", "C_Item", "C_KeyBindings", "C_Seasons", "C_Spell", "C_Timer",
    -- Nameplates are the layer probe's last resort for a creature GUID when
    -- nothing is targeted. Guarded at the call site: not every client has it.
    "C_NamePlate",

    -- Widgets and frames
    -- os.date, which the client exposes bare. SeasonalService reads today's
    -- month and day from it to decide whether an event is running.
    "date",
    "CreateFrame", "UIParent", "GameTooltip", "GameTooltip_Hide",
    -- Puts a tooltip wherever the player keeps theirs. Old FrameXML, but
    -- the boss tooltip guards for it rather than assuming every client has it.
    "GameTooltip_SetDefaultAnchor",
    "UISpecialFrames", "Settings",

    -- Mixins and helpers
    "Mixin", "CreateFromMixins", "CreateColor", "AutoScalingFontStringMixin",
    "ScrollUtil", "ScrollBoxConstants", "CreateDataProvider", "CreateScrollBoxListLinearView",
    "CreateScrollBoxListGridView", "ScrollFrame_OnLoad",
    "PanelTemplates_SetTab", "PanelTemplates_TabResize",
    "PanelTemplates_Tab_OnClick",
    "NavBar_Initialize", "NavBar_Reset", "NavBar_AddButton",
    "UIFrameFadeIn", "UIFrameFadeOut", "UIFrameFadeRemoveFrame",
    "SetPortraitTextureFromCreatureDisplayID",

    -- Dropdowns (legacy UIDropDownMenu, still what Classic ships)
    "CloseDropDownMenus", "UIDropDownMenu_AddButton",
    "UIDropDownMenu_CreateInfo", "UIDropDownMenu_Initialize",
    "UIDropDownMenu_SetSelectedValue", "UIDropDownMenu_SetText",
    "UIDropDownMenu_SetWidth",

    -- Legacy options panel. Only reached in the else branch of a
    -- `if Settings and Settings.RegisterCanvasLayoutCategory` guard, for
    -- clients predating the Settings API.
    "InterfaceOptions_AddCategory", "InterfaceOptionsFrame_OpenToCategory",

    -- Encounter journal, quest log, map and lockout APIs
    "C_EncounterJournal", "C_QuestLog", "C_Map", "C_CombatLog",
    -- The game's own waypoint. Not on every client, so Compat.SetWaypoint tests for
    -- each call; C_Navigation is only reported by AGC_ProbeWaypoint.
    "UiMapPoint", "C_SuperTrack", "C_Navigation",
    "EJ_GetInstanceByIndex", "EJ_GetNumTiers",
    "GetNumSavedInstances", "GetSavedInstanceInfo", "INSTANCE_RESET_SUCCESS",
    -- Asks the server for the saved list again. Read through _G in Compat, which
    -- does without it.
    "RequestRaidInfo",
    -- The classic-line half of Compat.GetQuestLogEntry. Both are gone on the
    -- mainline family, where C_QuestLog answers instead, so each call site
    -- tests for them.
    "GetNumQuestLogEntries", "GetQuestLogTitle",
    "WorldMapFrame", "OpenWorldMap", "ShowUIPanel",
    -- Compat.HookWorldMap, to be told after the fact that the world map changed.
    "hooksecurefunc",

    -- Project constants. Only Compat.lua and Probe.lua should read these
    -- directly; everything else asks Compat. Declared because those two do.
    "WOW_PROJECT_ID", "WOW_PROJECT_CLASSIC", "WOW_PROJECT_MAINLINE",

    -- Unit, item and world queries
    "GetBuildInfo", "GetInstanceInfo", "GetRealmName", "GetTime",
    "IsInInstance", "InCombatLockdown", "UnitClass", "UnitFactionGroup",
    -- Where the player is, for the levelling reminder. GetRealZoneText is
    -- the zone proper; GetZoneText stands in for it and can be the PvP
    -- name, which is why it is only the fallback.
    "GetRealZoneText", "GetZoneText",
    "UnitGUID", "UnitLevel", "UnitName",
    -- Group size, so the layer probe can borrow a group member's target.
    "IsInRaid", "GetNumGroupMembers",
    -- Where the tracker's listener list reports a listener's error, so it
    -- surfaces without breaking the kill handler that fired it.
    "geterrorhandler",
    "GetInventoryItemID", "GetItemInfo", "GetItemInfoInstant",
    -- The equipped item's link, whose second field is its enchant (EnchantService).
    "GetInventoryItemLink",
    -- The enchant card's button opens the character pane, out of combat only.
    "ToggleCharacter", "PaperDollFrame",
    -- Find group (Compat.FindGroup, AGC_ProbeLFG): the Looking For Group window and
    -- its API, and the chat edit box it falls back to. All read through _G and
    -- feature-detected, since which clients carry which is mostly not known.
    "C_LFGList", "LFGParentFrame", "LFGBrowseFrame", "ToggleLFGParentFrame",
    "LFGListingFrame", "LFGWhoListFrame", "LFGBrowse_DoSearch",
    "ChatFrameUtil", "ChatEdit_ActivateChat", "ChatEdit_ChooseBoxForSend",
    "DEFAULT_CHAT_FRAME",
    -- The Group Finder module's export, a sister addon's, read through _G at the
    -- click by Compat.FindGroup and absent unless that addon is loaded.
    "AdventureGuideClassic_GroupFinder",
    -- GetItemIcon is only read through _G inside Compat.GetItemIcon, and
    -- QUESTION_MARK_ICON has a literal fallback beside it, so neither has to exist
    -- on every client.
    "GetItemIcon", "QUESTION_MARK_ICON",
    -- The level cap, read through _G inside Compat.GetMaxPlayerLevel, which has a
    -- per-flavour fallback, so it does not have to exist on every client.
    "GetMaxPlayerLevel",
    -- Skill and profession lists, read through _G inside Compat.GetProfessions:
    -- the skill-line pair on the Classic line, GetProfessions on the mainline
    -- family. Either may be missing. The header pair opens and closes a collapsed
    -- header in the skill pane, whose lines the skill-line pair does not list.
    "GetNumSkillLines", "GetSkillLineInfo", "GetProfessions", "GetProfessionInfo",
    "ExpandSkillHeader", "CollapseSkillHeader",
    "GetSpellInfo", "GetSpellTexture", "GetBindingByKey",
    "GetLootSlotLink", "GetNumLootItems",
    "ITEM_QUALITY_COLORS", "RAID_CLASS_COLORS",
    "CombatLogGetCurrentEventInfo",

    -- Input, sound, chat
    "GetBindingKey", "SetBinding", "GetCursorPosition",
    "IsControlKeyDown", "IsShiftKeyDown",
    -- Read and restored by the portrait studio, which writes lossless screenshots
    -- while it is open and puts the client's own setting back on the way out.
    "GetCVar", "SetCVar",
    "PlaySound", "PlaySoundFile", "SOUNDKIT", "Screenshot",
    -- The studio prints the guide box as a pixel rectangle for the build tool,
    -- and a screenshot is in physical pixels rather than UI units.
    "GetPhysicalScreenSize",
    "ChatEdit_InsertLink", "ChatFrame_OpenChat", "DressUpItemLink",

    -- Lua/WoW shims
    "strsplit", "wipe", "nop", "floor", "mod", "time",
    -- The tracker's run clock prefers the server's clock to the local one.
    "GetServerTime",
    -- A corpse run back into a dungeon is not a fresh entry for the tracker.
    "UnitIsDeadOrGhost",

    -- Encounter-journal section flags, used by data/ to tag boss abilities.
    -- TANK, HEALER, DAMAGE, ALL, IMPORTANT and INTERRUPT are confirmed in the
    -- Classic client's UI source; DISPEL, CURSE, MELEE and BLEED are not, and
    -- the mirror does not ship GlobalStrings, so they are declared here on the
    -- strength of the others rather than verified. If a boss ability's flag
    -- comes out nil in game, start here.
    "TANK", "HEALER", "DAMAGE", "DAMAGER", "ALL", "IMPORTANT", "INTERRUPT",
    "DISPEL", "CURSE", "MELEE", "BLEED",
}
