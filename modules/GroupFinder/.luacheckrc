-- Luacheck configuration for LFGModern

-- 5.1 because that is what the client runs.
std = "lua51"
max_line_length = false

exclude_files = {
    "ci/**",
}

-- Every global the addon touches is listed here, and the undefined-global
-- diagnostics stay on (see ci/scripts/lint.sh), so a mistyped API name is caught
-- by the lint instead of turning up in game as a nil. ci/scripts/check_globals.py
-- checks the source against the same two lists without needing luacheck.

-- Written to.
globals = {
    -- The slash command.
    "SLASH_LFGMODERN1", "SlashCmdList",

    -- Registering the window as a game panel, or as one Escape closes.
    "UIPanelWindows", "UISpecialFrames",

    -- The game's pop-up dialogs: ui/Requests.lua adds one, to ask before a
    -- full party is converted to a raid.
    "StaticPopupDialogs",

    -- Saved setting: where the window was dragged to.
    "LFGModernDB",

    -- The game's "open the group finder" calls, which Core.lua wraps.
    "LFGVanilla_ToggleFrame", "LFGVanilla_ShowFrame",

    -- Called by Blizzard's quest tracker button; missing on Forever, so
    -- ui/trackers/Blizzard.lua supplies it.
    "LFGListUtil_FindQuestGroup",
}

-- Only read.
read_globals = {
    -- API namespaces
    "C_AddOns", "C_ChatInfo", "C_CVar", "C_FriendList", "C_LFGInfo", "C_LFGList", "C_LFGListRoles",
    "C_PartyInfo", "C_QuestLog", "C_Texture", "C_Timer",
    "Constants", "Enum", "Settings",

    -- API functions
    "Ambiguate", "CreateFrame", "GetAverageItemLevel", "GetLocale", "GetMaxPlayerLevel","GetNumGroupMembers", "GetPlayerInfoByGUID",
    "GetRealZoneText", "GetTime", "InCombatLockdown",
    "InitiateRolePoll", "IsInGroup", "IsInRaid", "PlaySound", "UnitExists",
    "UnitClass", "UnitGroupRolesAssigned",
    "UnitInParty", "UnitInRaid", "UnitIsGroupAssistant", "UnitIsGroupLeader",
    "UnitLevel", "UnitName", "UnitSetRole",
    "hooksecurefunc", "print", "strcmputf8i",

    -- Blizzard UI code
    "LFGInvitePopupRoleButtonDPS", "LFGInvitePopupRoleButtonHealer", "LFGInvitePopupRoleButtonTank",
    "LFGInvitePopup_Update", "LFGInvitePopup_UpdateAcceptButton",
    "AcceptGroup", "LFGInvitePopup", "StaticPopupSpecial_Hide", "StaticPopup_Show", "StaticPopup_Hide","ChatFrame_AddMessageEventFilter",
    "ChatFrameUtil", "CreateAtlasMarkup", "FriendsFrame_ShowDropdown", "CreateDataProvider",
    "CreateScrollBoxListLinearView", "GameTooltip", "GameTooltip_Hide",
    "GetTexCoordsForRole", "HideUIPanel", "Menu", "MenuUtil", "ScrollBoxConstants",
    "ScrollUtil", "ShowUIPanel", "UIParent", "WorldFrame",

    -- Blizzard's own group finder and quest tracker, which the addon leans on
    "LFGBrowseGroupDataDisplay_Update",
    "LFGBrowseUtil_GetBestDisplayTypeForActivityIDs",
    "LFGBrowseUtil_ReportAdvertisement", "LFGBrowseUtil_ReportListing",
    "LFGBrowseUtil_SortSearchResults", "LFGListingComment", "LFGParentFrame", "LFGWhoListFrame",
    "QuestObjectiveTracker",

    -- Questie, when it is installed: ui/trackers/Questie.lua puts the quest
    -- button on its tracker.
    "QuestieLoader",

    -- EllesmereUI, when it is installed: ui/trackers/Ellesmere.lua puts the
    -- quest button on its tracker.
    "EllesmereUI",

    -- Constants, colours and strings
    "ERR_CHAT_PLAYER_NOT_FOUND_S",
    "GRAY_FONT_COLOR", "GREEN_FONT_COLOR", "HIGHLIGHT_FONT_COLOR",
    "LIGHTGREEN_FONT_COLOR", "NORMAL_FONT_COLOR", "RAID_CLASS_COLORS",
    "RED_FONT_COLOR", "SOUNDKIT", "LE_PARTY_CATEGORY_HOME",
    "LFGBROWSE_ACTIVITY_COUNT", "LFG_LIST_ONLY_LEADER_CREATE",
    "LFG_LIST_ONLY_LEADER_UPDATE", "LFG_LIST_TOO_MANY_ACTIVITIES_SELECTED",
    "LFG_LIST_TOO_MANY_FOR_ACTIVITY",
}
