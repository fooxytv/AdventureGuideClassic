-- Second screen: search results, laid out like retail's Premade Groups search.
-- Forever has no sign-up, so where retail has "Sign Up" this has what Forever's
-- own finder offers: whisper the leader, or invite a player who is looking.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Model = ns.Model

local Quest = ns.Quest

local ROW_HEIGHT = 54
local DATA_DISPLAY_WIDTH = 200
-- Between the activity and the zone on a row's second line.
local AREA_GAP = 8
local DELISTED = { r = 0.3, g = 0.3, b = 0.3 }

local function SendTell(name)
	if name and name ~= "" then
		ChatFrameUtil.SendTell(name)
	end
end

-- The right-click menu on a result: the same entries as the stock finder's.
-- Reporting goes through Blizzard's own report window.
local function ShowResultMenu(row)
	local result = Model.DescribeResult(row.resultID)
	if not result or not MenuUtil then
		return
	end
	local resultID, leaderName = row.resultID, result.leaderName

	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(leaderName or "")

		local message = root:CreateButton(L("SEND_MESSAGE", "Send Message"), function()
			SendTell(leaderName)
		end)
		message:SetEnabled(leaderName ~= nil and not result.hasSelf)

		local invite = root:CreateButton(L("GROUP_INVITE", "Group Invite"), function()
			C_PartyInfo.InviteUnit(leaderName)
		end)
		invite:SetEnabled(Model.ResultAction(result) == "invite")

		if result.hasSelf then
			return
		end
		if LFGBrowseUtil_ReportListing then
			root:CreateButton(L("LFG_LIST_REPORT_GROUP_FOR", "Report Group"), function()
				LFGBrowseUtil_ReportListing(resultID, leaderName)
			end)
		end
		if LFGBrowseUtil_ReportAdvertisement then
			root:CreateButton(L("REPORT_GROUP_FINDER_ADVERTISEMENT", "Report Advertisement"), function()
				LFGBrowseUtil_ReportAdvertisement(resultID, leaderName)
			end)
		end
	end)
end

---------------------------------------------------------------------------
-- Class-coloured role icons, as on retail's result rows
---------------------------------------------------------------------------

local ICON_SIZE, ICON_STEP = 20, 22
local MAX_ICON_SLOTS = 5 -- a dungeon group; anything bigger shows role counts
local ROLE_ATLAS = {
	TANK = "groupfinder-icon-role-micro-tank",
	HEALER = "groupfinder-icon-role-micro-heal",
	DAMAGER = "groupfinder-icon-role-micro-dps",
}
local CIRCLE_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local atlasKnown = {}
local function AtlasExists(atlas)
	if atlasKnown[atlas] == nil then
		atlasKnown[atlas] = C_Texture.GetAtlasInfo(atlas) ~= nil
	end
	return atlasKnown[atlas]
end

local function CreateRoleIcon(holder, index)
	local icon = CreateFrame("Frame", nil, holder)
	icon:SetSize(ICON_SIZE, ICON_SIZE)
	icon:SetPoint("LEFT", (index - 1) * ICON_STEP, 0)

	icon.ClassCircle = icon:CreateTexture(nil, "ARTWORK", nil, 1)
	icon.ClassCircle:SetPoint("CENTER")

	icon.RoleIcon = icon:CreateTexture(nil, "ARTWORK", nil, 2)
	icon.RoleIcon:SetSize(13, 13)
	icon.RoleIcon:SetPoint("CENTER")
	return icon
end

-- A filled slot: a disc in the member's class colour with their role on it.
-- Retail has ready-made coloured discs; where this client lacks one, a plain disc
-- is tinted with the class colour instead.
local function ShowMember(icon, member, faded)
	local circle = icon.ClassCircle
	local classAtlas = "groupfinder-icon-class-color-" .. (member.classFilename or ""):lower()
	circle:SetSize(ICON_SIZE - 2, ICON_SIZE - 2)
	if AtlasExists(classAtlas) then
		circle:SetAtlas(classAtlas)
		circle:SetVertexColor(1, 1, 1)
	else
		local color = RAID_CLASS_COLORS[member.classFilename] or NORMAL_FONT_COLOR
		circle:SetTexture(CIRCLE_TEXTURE)
		circle:SetVertexColor(color.r, color.g, color.b)
	end
	circle:SetDesaturated(faded)
	circle:SetAlpha(faded and 0.5 or 1)

	local roleAtlas = ROLE_ATLAS[member.role]
	icon.RoleIcon:SetShown(roleAtlas ~= nil)
	if roleAtlas then
		icon.RoleIcon:SetAtlas(roleAtlas)
		icon.RoleIcon:SetDesaturated(faded)
		icon.RoleIcon:SetAlpha(faded and 0.5 or 1)
	end
end

local function ShowEmptySlot(icon)
	local circle = icon.ClassCircle
	icon.RoleIcon:Hide()
	circle:SetDesaturated(false)
	if AtlasExists("groupfinder-icon-emptyslot") then
		circle:SetSize(ICON_SIZE - 2, ICON_SIZE - 2)
		circle:SetAtlas("groupfinder-icon-emptyslot")
		circle:SetVertexColor(1, 1, 1)
		circle:SetAlpha(1)
	else
		circle:SetSize(7, 7)
		circle:SetTexture(CIRCLE_TEXTURE)
		circle:SetVertexColor(0.5, 0.5, 0.5)
		circle:SetAlpha(0.6)
	end
end

-- A group too big to draw member by member (a raid, a ten-player dungeon) shows
-- how many of each role it has: a number beside a disc in the role's colour, at
-- the same scale as the class discs so every row reads alike.
local COUNT_STEP = 38
local COUNTS_WIDTH = 3 * COUNT_STEP
local ROLE_COUNTS = {
	{ role = "TANK", r = 0.22, g = 0.38, b = 0.68 },
	{ role = "HEALER", r = 0.20, g = 0.55, b = 0.30 },
	{ role = "DAMAGER", r = 0.65, g = 0.20, b = 0.20 },
}

local function ShowRoleCounts(holder, counts, faded)
	holder.Slots = holder.Slots or {}
	holder:SetSize(COUNTS_WIDTH, ICON_SIZE)
	for index, entry in ipairs(ROLE_COUNTS) do
		local slot = holder.Slots[index]
		if not slot then
			slot = CreateFrame("Frame", nil, holder)
			slot:SetSize(COUNT_STEP, ICON_SIZE)
			slot:SetPoint("LEFT", (index - 1) * COUNT_STEP, 0)
			slot.Disc = slot:CreateTexture(nil, "ARTWORK", nil, 1)
			slot.Disc:SetTexture(CIRCLE_TEXTURE)
			slot.Disc:SetSize(ICON_SIZE - 2, ICON_SIZE - 2)
			slot.Disc:SetPoint("RIGHT", -1, 0)
			slot.RoleIcon = slot:CreateTexture(nil, "ARTWORK", nil, 2)
			slot.RoleIcon:SetAtlas(ROLE_ATLAS[entry.role])
			slot.RoleIcon:SetSize(13, 13)
			slot.RoleIcon:SetPoint("CENTER", slot.Disc, "CENTER")
			slot.Count = slot:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
			slot.Count:SetPoint("RIGHT", slot.Disc, "LEFT", -3, 0)
			holder.Slots[index] = slot
		end
		slot.Count:SetText(counts[entry.role] or 0)
		if faded then
			slot.Disc:SetVertexColor(0.35, 0.35, 0.35)
			slot.Count:SetTextColor(DELISTED.r, DELISTED.g, DELISTED.b)
		else
			slot.Disc:SetVertexColor(entry.r, entry.g, entry.b)
			slot.Count:SetTextColor(HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
		end
		slot.RoleIcon:SetDesaturated(faded)
		slot.RoleIcon:SetAlpha(faded and 0.5 or 1)
	end
end

-- Draws `members` ({ classFilename, role } each) into a holder frame as a strip
-- of `slots` discs, empty ones for the places not yet filled. Also used for the
-- player's own party on the "your group" screen.
function UI.ShowClassRoles(holder, members, slots, faded)
	holder.Icons = holder.Icons or {}
	holder:SetSize(slots * ICON_STEP, ICON_SIZE)
	for index = 1, slots do
		local icon = holder.Icons[index]
		if not icon then
			icon = CreateRoleIcon(holder, index)
			holder.Icons[index] = icon
		end
		if members[index] then
			ShowMember(icon, members[index], faded)
		else
			ShowEmptySlot(icon)
		end
		icon:Show()
	end
	for index = slots + 1, #holder.Icons do
		holder.Icons[index]:Hide()
	end
end

local function UpdateClassRoles(row, slots, faded)
	UI.ShowClassRoles(row.ClassRoles, Model.GetResultMembers(row.resultID), slots, faded)
end

---------------------------------------------------------------------------
-- Tooltip: who is in the group and where each of them is
---------------------------------------------------------------------------

local function ColorText(color, text)
	local function byte(value)
		return math.floor(value * 255 + 0.5)
	end
	return ("|cff%02x%02x%02x%s|r"):format(byte(color.r), byte(color.g), byte(color.b), text)
end

local function RoleMarkup(member, isSolo)
	local roles = {}
	if isSolo and member.lfgRoles then
		-- Someone looking on their own lists every role they are willing to play.
		if member.lfgRoles.tank then roles[#roles + 1] = "TANK" end
		if member.lfgRoles.healer then roles[#roles + 1] = "HEALER" end
		if member.lfgRoles.dps then roles[#roles + 1] = "DAMAGER" end
	else
		roles[1] = member.role
	end
	local markup = ""
	for _, role in ipairs(roles) do
		if ROLE_ATLAS[role] then
			markup = markup .. CreateAtlasMarkup(ROLE_ATLAS[role], 14, 14) .. " "
		end
	end
	return markup
end

local function ShowResultTooltip(row)
	local result = Model.DescribeResult(row.resultID)
	if not result then
		return
	end

	local tip = GameTooltip
	tip:SetOwner(row, "ANCHOR_RIGHT", 8, 0)
	tip:SetText(result.activityText, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)

	if result.isDelisted then
		tip:AddLine(L("LFG_LIST_ENTRY_DELISTED", "Delisted"), RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
	elseif result.newPlayerFriendly then
		tip:AddLine(L("LFG_LIST_NEW_PLAYER_FRIENDLY_HEADER", "New Players Welcome"), GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
	end

	if result.playstyle then
		tip:AddLine(result.playstyle, GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
	end

	-- Leader first, then the rest in role order. Name and level on the left,
	-- where they are on the right.
	local members = Model.GetResultMembers(row.resultID)
	local function AddMember(member)
		local color = RAID_CLASS_COLORS[member.classFilename] or NORMAL_FONT_COLOR
		local left = RoleMarkup(member, result.isSolo) .. ColorText(color, member.name or "")
		if member.level then
			left = left .. ColorText(GRAY_FONT_COLOR, ("  %s %d"):format(L("LEVEL_ABBR", "Lvl"), member.level))
		end
		tip:AddDoubleLine(left, member.area or "", 1, 1, 1, 1, 1, 1)
	end
	if #members > 0 then
		tip:AddLine(" ")
	end
	for _, member in ipairs(members) do
		if member.isLeader then
			AddMember(member)
		end
	end
	for _, member in ipairs(members) do
		if not member.isLeader then
			AddMember(member)
		end
	end

	if not result.isSolo then
		local counts = C_LFGList.GetSearchResultMemberCounts(row.resultID) or {}
		tip:AddLine(" ")
		tip:AddLine(L("LFG_LIST_TOOLTIP_MEMBERS", "Members: %d (%d/%d/%d)"):format(
			result.numMembers, counts.TANK or 0, counts.HEALER or 0, counts.DAMAGER or 0))
	end

	if result.comment ~= "" then
		tip:AddLine(" ")
		tip:AddLine(L("LFG_LIST_COMMENT_FORMAT", "%s"):format(result.comment), 1, 1, 1, true)
	end

	if #result.activityIDs > 1 then
		tip:AddLine(" ")
		for _, activityID in ipairs(result.activityIDs) do
			local activity = C_LFGList.GetActivityInfoTable(activityID)
			if activity then
				tip:AddLine(Model.ActivityName(activity), 1, 1, 1)
			end
		end
	end

	local defeated = C_LFGList.GetSearchResultEncounterInfo(row.resultID)
	if defeated and #defeated > 0 then
		tip:AddLine(" ")
		tip:AddLine(L("LFG_LIST_BOSSES_DEFEATED", "Bosses Defeated"))
		for _, bossName in ipairs(defeated) do
			tip:AddLine(bossName, RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
		end
	end

	tip:Show()
end

local function CreateRowWidgets(row, panel)
	row:RegisterForClicks("LeftButtonUp")

	row.ResultBG = row:CreateTexture(nil, "BACKGROUND")
	row.ResultBG:SetPoint("TOPLEFT", 3, -2)
	row.ResultBG:SetPoint("BOTTOMRIGHT", -3, 0)
	row.ResultBG:SetColorTexture(1, 1, 1, 0.04)

	row.Selected = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.Selected:SetAtlas("groupfinder-highlightbar-blue")
	row.Selected:SetBlendMode("ADD")
	row.Selected:SetPoint("TOPLEFT", 3, -3)
	row.Selected:SetPoint("BOTTOMRIGHT", -3, -1)
	row.Selected:Hide()

	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAtlas("groupfinder-highlightbar-blue")
	row.Highlight:SetBlendMode("ADD")
	row.Highlight:SetPoint("TOPLEFT", 3, -3)
	row.Highlight:SetPoint("BOTTOMRIGHT", -3, -1)

	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.Name:SetPoint("TOPLEFT", 10, -6)
	row.Name:SetHeight(14)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)

	row.ActivityName = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.ActivityName:SetPoint("TOPLEFT", row.Name, "BOTTOMLEFT")
	row.ActivityName:SetHeight(15)
	row.ActivityName:SetJustifyH("LEFT")
	row.ActivityName:SetWordWrap(false)

	-- Where the leader is, at the right-hand end of the activity line. A text
	-- of its own, so it is the activity that gets cut short and never the zone.
	row.Area = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Area:SetPoint("TOPRIGHT", row.Name, "BOTTOMRIGHT")
	row.Area:SetHeight(15)
	row.Area:SetJustifyH("RIGHT")
	row.Area:SetWordWrap(false)
	row.Area:Hide()

	row.Comment =row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Comment:SetPoint("TOPLEFT", row.ActivityName, "BOTTOMLEFT")
	row.Comment:SetHeight(15)
	row.Comment:SetJustifyH("LEFT")
	row.Comment:SetWordWrap(false)

	-- Blizzard's own role-count / class-icon strip from Forever's finder, so the
	-- right-hand side of a row is exactly what the stock window draws. If the
	-- template is ever renamed the row still works without it.
	local ok, display = pcall(CreateFrame, "Frame", nil, row, "LFGVanillaListGroupDataDisplayTemplate")
	if ok and display then
		display:SetPoint("RIGHT", -2, -1)
		display.showDelistButton = false
		row.DataDisplay = display
	end

	-- For a dungeon-sized group, retail's class-coloured role icons take the
	-- strip's place.
	row.ClassRoles = CreateFrame("Frame", nil, row)
	row.ClassRoles:SetPoint("RIGHT", -10, -1)
	row.ClassRoles.Icons = {}

	-- And for a bigger group, our own counts per role.
	row.RoleCounts = CreateFrame("Frame", nil, row)
	row.RoleCounts:SetPoint("RIGHT", -10, -1)
	row.RoleCounts:Hide()
	row.ClassRoles:Hide()

	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			ShowResultMenu(self)
			return
		end
		local result = Model.DescribeResult(self.resultID)
		if not result or result.isDelisted or result.hasSelf then
			return
		end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local state = ns.state
		state.selectedResult = state.selectedResult ~= self.resultID and self.resultID or nil
		panel:UpdateRows()
		panel:UpdateButtons()
	end)

	-- Retail signs you up on a double click; the nearest thing here is a whisper.
	row:SetScript("OnDoubleClick", function(self)
		local result = Model.DescribeResult(self.resultID)
		if result and not result.isDelisted and not result.hasSelf then
			SendTell(result.leaderName)
		end
	end)

	row:SetScript("OnEnter", ShowResultTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function UpdateRow(row)
	local result = Model.DescribeResult(row.resultID)
	if not result then
		row.Name:SetText("")
		row.ActivityName:SetText("")
		row.Area:Hide()
		row.Comment:SetText("")
		row.Selected:Hide()
		row.ClassRoles:Hide()
		row.RoleCounts:Hide()
		if row.DataDisplay then
			row.DataDisplay:Hide()
		end
		return
	end

	-- What goes on the right: class-coloured role icons for a dungeon-sized
	-- group, otherwise Blizzard's strip (role counts, a lone player's roles, or
	-- the comment).
	local displayType, maxPlayers
	if LFGBrowseUtil_GetBestDisplayTypeForActivityIDs then
		displayType, maxPlayers = LFGBrowseUtil_GetBestDisplayTypeForActivityIDs(result.activityIDs)
	end
	local listsMembers = displayType ~= nil
		and (displayType == Enum.LFGListDisplayType.RoleEnumerate or displayType == Enum.LFGListDisplayType.ClassEnumerate)
	local useClassRoles = listsMembers and not result.isSolo
		and maxPlayers ~= nil and maxPlayers > 0 and maxPlayers <= MAX_ICON_SLOTS
	-- A bigger group whose strip would be about its members' roles gets counts.
	-- Anything else (a player count, a comment, nothing) is left to Blizzard's.
	local useRoleCounts = not useClassRoles and not result.isSolo
		and (listsMembers or (displayType ~= nil and displayType == Enum.LFGListDisplayType.RoleCount))
	-- A lone player gets the same discs as a group: one in their class colour
	-- for each role they list, starting where a group's first disc does.
	local useSoloRoles = result.isSolo and not result.hasSelf and result.classFilename ~= nil

	-- Worked out from the window rather than the row: a row has no width yet the
	-- first time it is filled in.
	local rowWidth = UI.WIDTH - 39
	local rightWidth = 0
	if useClassRoles then
		rightWidth = maxPlayers * ICON_STEP + 12
	elseif useSoloRoles then
		rightWidth = MAX_ICON_SLOTS * ICON_STEP + 12
	elseif useRoleCounts then
		rightWidth = COUNTS_WIDTH + 12
	elseif row.DataDisplay then
		rightWidth = DATA_DISPLAY_WIDTH
	end
	local textWidth = rowWidth - 20 - rightWidth
	row.Name:SetWidth(textWidth)
	row.Comment:SetWidth(textWidth)

	local nameColor = result.classFilename and RAID_CLASS_COLORS[result.classFilename] or NORMAL_FONT_COLOR
	local activityColor = GRAY_FONT_COLOR
	local commentColor = HIGHLIGHT_FONT_COLOR
	if result.isDelisted then
		nameColor, activityColor, commentColor = DELISTED, DELISTED, DELISTED
	elseif result.hasSelf then
		activityColor = LIGHTGREEN_FONT_COLOR or GREEN_FONT_COLOR
	end

	local name = result.leaderName or ""
	if result.isSolo and result.level then
		name = ("%s  |cff808080%s %d|r"):format(name, L("LEVEL_ABBR", "Lvl"), result.level)
	end
	row.Name:SetText(name)
	row.Name:SetTextColor(nameColor.r, nameColor.g, nameColor.b)

	-- Activity on the left, where the leader (or lone player) is on the right.
	-- A group listed for a quest shows the quest instead of the zone it is under.
	local activityText = result.questID and Quest.Title(result.questID) or result.activityText
	if result.hasSelf then
		activityText = L("LFG_SELF_LISTING", activityText)
	end
	row.ActivityName:SetText(activityText)
	row.ActivityName:SetTextColor(activityColor.r, activityColor.g, activityColor.b)

	-- The zone takes the room its name needs, up to half the line, and the
	-- activity is cut short to fit beside it.
	local areaWidth = 0
	local showArea = result.area ~= nil and not result.hasSelf
	if showArea then
		local areaColor = result.isDelisted and DELISTED or HIGHLIGHT_FONT_COLOR
		row.Area:SetWidth(0) -- no fixed width, so the next line measures the whole name
		row.Area:SetText(result.area)
		row.Area:SetTextColor(areaColor.r, areaColor.g, areaColor.b)
		areaWidth = math.min(math.ceil(row.Area:GetStringWidth()), math.floor(textWidth / 2))
		row.Area:SetWidth(areaWidth)
	end
	row.Area:SetShown(showArea)
	row.ActivityName:SetWidth(textWidth - (showArea and areaWidth + AREA_GAP or 0))

	local useStrip = not useClassRoles and not useSoloRoles and not useRoleCounts and displayType ~= nil
	row.ClassRoles:SetShown(useClassRoles or useSoloRoles)
	row.RoleCounts:SetShown(useRoleCounts)
	if row.DataDisplay then
		row.DataDisplay:SetShown(useStrip)
	end
	if useClassRoles then
		UpdateClassRoles(row, maxPlayers, result.isDelisted)
	elseif useSoloRoles then
		local members = Model.SoloMembers(result.classFilename, result.soloRoles)
		UI.ShowClassRoles(row.ClassRoles, members, #members, result.isDelisted)
		-- As wide as a full group's, so the discs start in the same place.
		row.ClassRoles:SetWidth(MAX_ICON_SLOTS * ICON_STEP)
	elseif useRoleCounts then
		ShowRoleCounts(row.RoleCounts, C_LFGList.GetSearchResultMemberCounts(row.resultID) or {}, result.isDelisted)
	elseif row.DataDisplay and displayType ~= nil then
		LFGBrowseGroupDataDisplay_Update(row.DataDisplay, displayType, maxPlayers,
			C_LFGList.GetSearchResultMemberCounts(row.resultID),
			result.isDelisted, result.isSolo, result.soloRoles, result.comment, result.hasSelf)
	end

	-- Some activities show the comment in the right-hand strip instead of role
	-- counts; do not print it twice.
	local commentShownOnRight = useStrip and displayType == Enum.LFGListDisplayType.Comment
	local comment = commentShownOnRight and "" or result.comment

	-- Third line: the playstyle in green, as retail shows it, then the note.
	if result.playstyle then
		local playstyle = result.isDelisted and result.playstyle or ColorText(GREEN_FONT_COLOR, result.playstyle)
		comment = comment ~= "" and (playstyle .. "  " .. comment) or playstyle
	end
	row.Comment:SetText(comment)
	row.Comment:SetTextColor(commentColor.r, commentColor.g, commentColor.b)

	row.Selected:SetShown(ns.state.selectedResult == row.resultID)
end

-- A selection whose every lookup answers "not collapsed", for building the filter
-- menu, which always lists every activity.
local NOTHING_COLLAPSED = setmetatable({}, { __index = function() return false end })

local function SetupFilterMenu(panel)
	local state = ns.state

	local function IsSelected(activityID)
		return state.filter[activityID] == true
	end
	local function Toggle(activityID)
		state.filter[activityID] = not state.filter[activityID] or nil
		UI.StartSearch()
		panel:UpdateResults()
	end
	local function IsGroupSelected(row)
		return Model.GroupState(row.activityIDs, state.filter) ~= "none"
	end
	local function ToggleGroup(row)
		Model.SetMany(state.filter, row.activityIDs, Model.GroupState(row.activityIDs, state.filter) == "none")
		UI.StartSearch()
		panel:UpdateResults()
	end

	panel.FilterDropdown:SetupMenu(function(_, root)
		if not state.categoryID then
			return
		end
		local parent = root
		for _, row in ipairs(Model.GetActivityRows(state.categoryID, NOTHING_COLLAPSED)) do
			if row.kind == "group" then
				local header = root:CreateCheckbox(row.name, IsGroupSelected, ToggleGroup, row)
				-- Several groups: each gets a sub-menu. One group: a flat list.
				parent = row.canCollapse and header or root
			elseif row.indent then
				parent:CreateCheckbox(row.name, IsSelected, Toggle, row.activityID)
			else
				root:CreateCheckbox(row.name, IsSelected, Toggle, row.activityID)
			end
		end

		-- Playstyle, under its own heading as in retail's filter menu. This one
		-- narrows the results already fetched, so it needs no new search.
		root:CreateDivider()
		root:CreateTitle(L("GROUP_FINDER_FILTER_PLAYSTYLE", "Playstyle"))
		for _, entry in ipairs(Model.PLAYSTYLES) do
			root:CreateCheckbox(Model.PlaystyleName(entry.value),
				function(value) return state.playstyleFilter[value] == true end,
				function(value)
					state.playstyleFilter[value] = not state.playstyleFilter[value] or nil
					panel:UpdateResults()
				end,
				entry.value)
		end

		-- The stock finder's setting: list activities whatever level they suggest.
		root:CreateDivider()
		root:CreateCheckbox(L("LFG_LIST_IGNORE_SUGGESTED_LEVEL", "Ignore suggested level"),
			Model.IgnoresSuggestedLevel,
			function() Model.SetIgnoreSuggestedLevel(not Model.IgnoresSuggestedLevel()) end)
	end)
end

-- A tick box for the row of role filters under the dropdown. `extraWidth` is how
-- far the clickable area reaches to the right, over the icon or label beside it.
local function CreateFilterCheck(panel, extraWidth, tooltip, onToggle)
	local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check:SetHitRectInsets(0, -extraWidth, 0, 0)
	check:SetScript("OnClick", function(self)
		local checked = self:GetChecked() and true or false
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		onToggle(checked)
		panel:UpdateResults()
	end)
	check:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip, nil, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	check:SetScript("OnLeave", GameTooltip_Hide)
	return check
end

-- Makes a tick box clickable through its text label, and no further: a reach
-- wider than the label covers whatever tick box comes next in the row.
local function ReachOverLabel(check)
	check:SetHitRectInsets(0, -(math.ceil(check.Label:GetStringWidth()) + 4), 0, 0)
end

function UI.BuildSearch()
	local panel = UI.NewPanel("search")
	local state = ns.state

	panel.CategoryName = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	panel.CategoryName:SetPoint("TOPLEFT", 66, -28)
	panel.CategoryName:SetJustifyH("LEFT")

	panel.FilterDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
	panel.FilterDropdown:SetPoint("TOPLEFT", 66, -46)
	panel.FilterDropdown:SetWidth(270)
	panel.FilterDropdown:SetDefaultText(L("ALL", "All"))

	panel.RefreshButton = UI.CreateRefreshButton(panel, L("LFG_LIST_REFRESH", "Refresh"))
	panel.RefreshButton:SetPoint("LEFT", panel.FilterDropdown, "RIGHT", 4, 0)
	panel.RefreshButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		UI.StartSearch()
		panel:UpdateResults()
	end)

	-- Role filter, out in the open because it is the one that gets flipped most:
	-- tick a role to see players who can fill it and groups that still need it.
	-- Narrows what is already fetched, so it needs no new search.
	panel.RoleChecks = {}
	for index, entry in ipairs(Model.ROLES) do
		local check = CreateFilterCheck(panel, 24, _G[entry.role] or entry.role, function(checked)
			state.roleFilter[entry.role] = checked or nil
		end)
		check:SetPoint("TOPLEFT", 12 + (index - 1) * 50, -74)
		check.role = entry.role
		check.Icon = check:CreateTexture(nil, "ARTWORK")
		check.Icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-ROLES")
		check.Icon:SetTexCoord(GetTexCoordsForRole(entry.role))
		check.Icon:SetSize(24, 24)
		check.Icon:SetPoint("LEFT", check, "RIGHT", 0, 0)
		panel.RoleChecks[index] = check
	end

	-- For a leader who is recruiting: lone players only, no groups.
	local playersOnlyText = L("LFGMODERN_PLAYERS_ONLY", "Players only")
	panel.PlayersOnly = CreateFilterCheck(panel, 110, L("LFGMODERN_PLAYERS_ONLY_TOOLTIP", "Hide groups and show only players who are looking for one."), function(checked)
		state.playersOnly = checked
	end)
	panel.PlayersOnly:SetPoint("TOPLEFT", 166, -74)
	panel.PlayersOnly.Label = panel.PlayersOnly:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.PlayersOnly.Label:SetPoint("LEFT", panel.PlayersOnly, "RIGHT", 2, 0)
	panel.PlayersOnly.Label:SetText(playersOnlyText)
	ReachOverLabel(panel.PlayersOnly)

	-- Only who is in the zone you are in: meeting stones do not summon on
	-- Forever, so someone far away is a long wait.
	panel.Nearby = CreateFilterCheck(panel, 50, L("LFGMODERN_NEARBY_TOOLTIP", "Show only groups and players in the zone you are in."), function(checked)
		state.nearbyOnly = checked
	end)
	panel.Nearby:SetPoint("TOPLEFT", 262, -74)
	panel.Nearby.Label = panel.Nearby:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.Nearby.Label:SetPoint("LEFT", panel.Nearby, "RIGHT", 2, 0)
	panel.Nearby.Label:SetText(L("LFGMODERN_NEARBY", "Nearby"))
	ReachOverLabel(panel.Nearby)

	-- People who have whispered while your group is listed. Only there when
	-- somebody has.
	panel.RequestsButton = UI.CreateButton(panel, "", 104)
	panel.RequestsButton:SetPoint("TOPRIGHT", -8, -75)
	panel.RequestsButton:Hide()
	panel.RequestsButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		UI.ShowPanel("requests")
	end)

	function panel:UpdateRequestsButton()
		local waiting = ns.Requests.Count()
		self.RequestsButton:SetText(L("LFGMODERN_REQUESTS_COUNT", "Requests (%d)"):format(waiting))
		self.RequestsButton:SetShown(waiting > 0)
	end

	panel.Inset = UI.CreateInset(panel, -100, 28)

	panel.ScrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
	panel.ScrollBox:SetPoint("TOPLEFT", panel.Inset, "TOPLEFT", 3, -4)
	panel.ScrollBox:SetPoint("BOTTOMRIGHT", panel.Inset, "BOTTOMRIGHT", -22, 4)

	panel.ScrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
	panel.ScrollBar:SetPoint("TOPLEFT", panel.ScrollBox, "TOPRIGHT", 6, -2)
	panel.ScrollBar:SetPoint("BOTTOMLEFT", panel.ScrollBox, "BOTTOMRIGHT", 6, 2)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", function(row, data)
		if not row.Name then
			CreateRowWidgets(row, panel)
		end
		row.resultID = data.resultID
		UpdateRow(row)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(panel.ScrollBox, panel.ScrollBar, view)

	panel.Status = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.Status:SetPoint("CENTER", panel.Inset)
	panel.Status:SetWidth(280)

	-- Looking for a quest group and finding none: offer to start one, as retail
	-- does.
	panel.StartGroupButton = UI.CreateButton(panel, L("LFG_LIST_START_A_GROUP", "Start a Group"), 104)
	panel.StartGroupButton:SetPoint("TOP", panel.Status, "BOTTOM", 0, -12)
	panel.StartGroupButton:Hide()
	panel.StartGroupButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		C_LFGList.ClearCreationTextFields()
		if state.questID then
			state.selected = Quest.ZoneSelection(state.categoryID, GetRealZoneText())
		else
			-- What was searched for is what the group is for, as far as the
			-- create screen offers it: a search can be for something outside
			-- the player's level range, which that screen does not list.
			state.selected = {}
			for _, activityID in ipairs(Model.GetFilteredActivities(state.categoryID)) do
				if state.filter[activityID] then
					state.selected[activityID] = true
				end
			end
			if not next(state.selected) then
				state.selected = Model.InitialSelection(state.categoryID)
			end
		end
		state.createFromSearch = true
		UI.ShowPanel("create")
	end)

	panel.BackButton = UI.CreateButton(panel, L("BACK", "Back"), 110)
	panel.BackButton:SetPoint("BOTTOMLEFT", 6, 4)
	panel.BackButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		state.questID = nil
		-- With a listing up, back is "your group".
		UI.ShowPanel(C_LFGList.HasActiveEntryInfo() and "requests" or "category")
	end)

	panel.InviteButton = UI.CreateButton(panel, L("GROUP_INVITE", "Invite"), 110)
	panel.InviteButton:SetPoint("BOTTOMRIGHT", -8, 4)
	panel.InviteButton:SetScript("OnClick", function()
		local result = state.selectedResult and Model.DescribeResult(state.selectedResult)
		if Model.ResultAction(result) == "invite" then
			C_PartyInfo.InviteUnit(result.leaderName)
		end
	end)

	panel.MessageButton = UI.CreateButton(panel, L("SEND_MESSAGE", "Send Message"), 120)
	panel.MessageButton:SetPoint("RIGHT", panel.InviteButton, "LEFT", -4, 0)
	panel.MessageButton:SetScript("OnClick", function()
		local result = state.selectedResult and Model.DescribeResult(state.selectedResult)
		if result then
			SendTell(result.leaderName)
		end
	end)

	function panel:UpdateRows()
		self.ScrollBox:ForEachFrame(UpdateRow)
	end

	function panel:UpdateButtons()
		local result = state.selectedResult and Model.DescribeResult(state.selectedResult)
		if result and result.isDelisted then
			state.selectedResult, result = nil, nil
		end
		self.MessageButton:SetEnabled(result ~= nil)
		self.InviteButton:SetEnabled(Model.ResultAction(result) == "invite")
	end

	function panel:UpdateResults()
		local total, results = 0, {}
		local questResults = 0 -- in a quest search, how many results are for the quest itself
		local listed = 0 -- what the search found, before our own filters narrow it
		if not state.searching and not state.searchFailed then
			total, results = C_LFGList.GetFilteredSearchResults()
			results = results or {}
			listed = #results
			results = Model.FilterByPlaystyle(results, state.playstyleFilter)
			results = Model.FilterByRole(results, state.roleFilter, state.playersOnly)
			if LFGBrowseUtil_SortSearchResults then
				LFGBrowseUtil_SortSearchResults(results)
			end
			-- After the sort, so groups for the quest stay ahead of the rest of
			-- the zone.
			if state.questID then
				local zone = Quest.ZoneSelection(state.categoryID, GetRealZoneText())
				results, questResults = Quest.FilterResults(results, state.questID, zone)
				-- Nearby narrows the zone's other listings only: a group for the
				-- quest itself is wanted wherever its leader happens to stand.
				if state.nearbyOnly then
					local forQuest, others = {}, {}
					for index, resultID in ipairs(results) do
						local list = index <= questResults and forQuest or others
						list[#list + 1] = resultID
					end
					for _, resultID in ipairs(Model.FilterByArea(others, GetRealZoneText())) do
						forQuest[#forQuest + 1] = resultID
					end
					results = forQuest
				end
			elseif state.nearbyOnly then
				results = Model.FilterByArea(results, GetRealZoneText())
			end
		end

		local elements = {}
		local selectedListed = false
		for index, resultID in ipairs(results) do
			elements[index] = { resultID = resultID }
			selectedListed = selectedListed or resultID == state.selectedResult
		end
		-- A result filtered off the list is no longer selected: the buttons
		-- must not act on something the player cannot see.
		if not selectedListed then
			state.selectedResult = nil
		end
		self.ScrollBox:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.RetainScrollPosition)

		if state.searching then
			self.Status:SetText(L("SEARCHING", "Searching..."))
		elseif state.searchFailed then
			self.Status:SetText(L("LFG_LIST_SEARCH_FAILED", "Search failed."))
		elseif #results == 0 then
			self.Status:SetText(L("LFG_LIST_NO_RESULTS_FOUND", "No results found."))
		else
			self.Status:SetText("")
		end

		-- Offered whenever nobody is listed: for the quest itself in a quest
		-- search, at all in any other (a list our own filters emptied does not
		-- count: there are groups, just not shown). With an empty list it sits
		-- under the "no results" line; with the zone's other listings showing
		-- it moves to the top right, where "your group" goes once listed (the
		-- two are never shown together).
		local nobodyListed
		if state.questID then
			nobodyListed = questResults == 0
		else
			nobodyListed = listed == 0
		end
		-- Only on the server's word: a search it never answered also leaves an
		-- empty list, and says nothing about who is listed.
		local offerStart = nobodyListed and state.searchAnswered
			and not state.searching and not state.searchFailed
			and not C_LFGList.HasActiveEntryInfo() and Model.CanEdit()
		if offerStart then
			self.StartGroupButton:ClearAllPoints()
			if #results == 0 then
				self.StartGroupButton:SetPoint("TOP", self.Status, "BOTTOM", 0, -12)
			else
				self.StartGroupButton:SetPoint("TOPRIGHT", -8, -75)
			end
		end
		self.StartGroupButton:SetShown(offerStart)

		self:UpdateButtons()
	end

	function panel:Refresh()
		-- Opened for a quest, the heading is the quest.
		self.CategoryName:SetText(state.questID and Quest.Title(state.questID) or UI.CategoryName(state.categoryID))
		SetupFilterMenu(self)
		for _, check in ipairs(self.RoleChecks) do
			check:SetChecked(state.roleFilter[check.role] == true)
		end
		self.PlayersOnly:SetChecked(state.playersOnly)
		self.Nearby:SetChecked(state.nearbyOnly)
		self:UpdateRequestsButton()
		self:UpdateResults()
	end

	function panel:OnEvent(event, ...)
		if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" or event == "LFG_LIST_SEARCH_FAILED" then
			self:UpdateResults()
		elseif event == "LFG_LIST_SEARCH_RESULT_UPDATED" then
			local resultID = ...
			-- In a quest search a changed note can change which results are
			-- shown and in what order, and with Nearby a leader who moves zone
			-- joins or leaves the list, so the whole list is worked out again.
			if state.questID or state.nearbyOnly then
				self:UpdateResults()
				return
			end
			self.ScrollBox:ForEachFrame(function(row)
				if row.resultID == resultID then
					UpdateRow(row)
				end
			end)
			self:UpdateButtons()
		elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
			self:UpdateButtons()
		elseif event == "LFG_LIST_AVAILABILITY_UPDATE" then
			SetupFilterMenu(self)
		elseif event == "ZONE_CHANGED_NEW_AREA" then
			-- Nearby, and a quest search's zone listings, go by where you are.
			if state.nearbyOnly or state.questID then
				self:UpdateResults()
			end
		end
	end
end
