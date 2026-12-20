-- Fourth screen: your listing and the people asking to join it, each with a tick
-- to invite and a cross to decline, the way retail's applicant list reads.
--
-- Forever has no sign-ups, so a "request" here is a whisper you received while
-- listed (see services/Requests.lua). Declining only clears the row: nothing is
-- sent to the other player.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Model = ns.Model
local Requests = ns.Requests

local ROW_HEIGHT = 28
local ROLE_ATLAS = {
	TANK = "groupfinder-icon-role-micro-tank",
	HEALER = "groupfinder-icon-role-micro-heal",
	DAMAGER = "groupfinder-icon-role-micro-dps",
}

local function ClassColor(classFile)
	return classFile and RAID_CLASS_COLORS[classFile] or HIGHLIGHT_FONT_COLOR
end

-- "3 min ago", or nothing for a request under a minute old.
local function AgeText(request)
	local minutes = request.time and math.floor((GetTime() - request.time) / 60) or 0
	if minutes < 1 then
		return ""
	end
	return L("LFGMODERN_MINUTES_AGO", "%d min ago"):format(minutes)
end

local function Invite(name)
	if not Requests.CanInvite() then
		return
	end
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	-- The request stays, marked as invited, until they actually join.
	C_PartyInfo.InviteUnit(name)
	Requests.MarkInvited(name)
	UI.RequestsChanged()
end

local function Decline(name)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	Requests.Remove(name)
	UI.RequestsChanged()
end

-- The right-click menu on a request: reply, invite, decline.
local function ShowRequestMenu(row)
	local name = row.requestName
	if not name or not MenuUtil then
		return
	end
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(name)
		root:CreateButton(L("SEND_MESSAGE", "Send Message"), function()
			ChatFrameUtil.SendTell(name)
		end)
		local invite = root:CreateButton(L("GROUP_INVITE", "Group Invite"), function()
			Invite(name)
		end)
		invite:SetEnabled(Requests.CanInvite())
		root:CreateButton(L("DECLINE", "Decline"), function()
			Decline(name)
		end)
	end)
end

-- The tick and the cross on a row.
local function CreateIconButton(row, texture, tooltip)
	local button = CreateFrame("Button", nil, row)
	button:SetSize(20, 20)
	button:SetNormalTexture(texture)
	button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

-- "Level 21 - Tank, Healer - Westfall - 3 min ago", for the tooltip: the first
-- three from the player's own listing if they have one.
local function DetailText(request, described)
	local parts = {}
	if described then
		if described.level then
			parts[#parts + 1] = L("UNIT_LEVEL_TEMPLATE", "Level %d"):format(described.level)
		end
		local roles = {}
		for _, entry in ipairs(Model.ROLES) do
			if described.roles and described.roles[entry.key] then
				roles[#roles + 1] = _G[entry.role] or entry.role
			end
		end
		if #roles > 0 then
			parts[#parts + 1] = table.concat(roles, ", ")
		end
		if described.area then
			parts[#parts + 1] = described.area
		end
	end
	local age = AgeText(request)
	if age ~= "" then
		parts[#parts + 1] = age
	end
	return table.concat(parts, " - ")
end

local function CreateRowWidgets(row, panel)
	-- One line per player, as in retail's applicant list: name, roles, level,
	-- status, then a tick to invite and a cross to decline.
	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.Name:SetPoint("LEFT", 8, 0)
	row.Name:SetWidth(140)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)

	row.Roles = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Roles:SetPoint("LEFT", 154, 0)
	row.Roles:SetJustifyH("LEFT")

	row.Level = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Level:SetPoint("LEFT", 214, 0)
	row.Level:SetJustifyH("LEFT")

	row.Status = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Status:SetPoint("LEFT", 250, 0)
	row.Status:SetJustifyH("LEFT")

	row.Divider = row:CreateTexture(nil, "BACKGROUND")
	row.Divider:SetColorTexture(1, 1, 1, 0.08)
	row.Divider:SetHeight(1)
	row.Divider:SetPoint("BOTTOMLEFT", 4, 0)
	row.Divider:SetPoint("BOTTOMRIGHT", -4, 0)

	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

	row.DeclineButton = CreateIconButton(row, "Interface\\RaidFrame\\ReadyCheck-NotReady", L("DECLINE", "Decline"))
	row.DeclineButton:SetPoint("RIGHT", -6, 0)
	row.DeclineButton:SetScript("OnClick", function()
		Decline(row.requestName)
	end)

	row.InviteButton = CreateIconButton(row, "Interface\\RaidFrame\\ReadyCheck-Ready", L("INVITE", "Invite"))
	row.InviteButton:SetPoint("RIGHT", row.DeclineButton, "LEFT", -6, 0)
	row.InviteButton:SetScript("OnClick", function()
		Invite(row.requestName)
	end)

	-- Everything else, including replying, is on the right-click menu.
	row:RegisterForClicks("RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			ShowRequestMenu(self)
		end
	end)

	-- What they said is not on the row; hovering shows it.
	row:SetScript("OnEnter", function(self)
		local request = Requests.Get(self.requestName)
		if not request then
			return
		end
		local described = Requests.Describe(request, self.panel.resultIDs)
		local color = ClassColor(request.classFile or (described and described.classFile))
		local detail = DetailText(request, described)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(request.name, color.r, color.g, color.b)
		if detail ~= "" then
			GameTooltip:AddLine(detail, 1, 1, 1, true)
		end
		if request.message ~= "" then
			GameTooltip:AddLine("\"" .. request.message .. "\"", NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)

	row.panel = panel
end

local function UpdateRow(row)
	local request = Requests.Get(row.requestName)
	if not request then
		return
	end
	local described = Requests.Describe(request, row.panel.resultIDs)
	local color = ClassColor(request.classFile or (described and described.classFile))
	row.Name:SetText(request.name)
	row.Name:SetTextColor(color.r, color.g, color.b)

	-- Roles and level are only known when the player has a listing of their own.
	local roles = ""
	for _, entry in ipairs(Model.ROLES) do
		if described and described.roles and described.roles[entry.key] then
			roles = roles .. CreateAtlasMarkup(ROLE_ATLAS[entry.role], 16, 16) .. " "
		end
	end
	row.Roles:SetText(roles)
	row.Level:SetText(described and described.level or "")

	if request.invited then
		row.Status:SetText(L("LFG_LIST_APP_INVITED", "Invited"))
		row.Status:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
	else
		row.Status:SetText(AgeText(request))
		row.Status:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)
	end

	local canInvite = Requests.CanInvite()
	row.InviteButton:SetEnabled(canInvite)
	row.InviteButton:SetAlpha(canInvite and 1 or 0.35)
end

-- One role's icon and how many of it the group has, for the listing header.
local function CreateRoleCount(panel, role)
	local holder = CreateFrame("Frame", nil, panel)
	holder:SetSize(40, 18)
	holder.role = role
	holder.Icon = holder:CreateTexture(nil, "ARTWORK")
	holder.Icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-ROLES")
	holder.Icon:SetTexCoord(GetTexCoordsForRole(role))
	holder.Icon:SetSize(18, 18)
	holder.Icon:SetPoint("LEFT")
	holder.Count = holder:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	holder.Count:SetPoint("LEFT", holder.Icon, "RIGHT", 4, 0)
	return holder
end

-- The screen the window sits on while you are listed, as on retail: your listing
-- across the top, who has asked to join underneath, Unlist and Edit at the bottom.
function UI.BuildRequests()
	local panel = UI.NewPanel("requests")
	local state = ns.state

	-- Your listing.
	panel.Heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	panel.Heading:SetPoint("TOPLEFT", 66, -28)
	panel.Heading:SetWidth(240)
	panel.Heading:SetJustifyH("LEFT")
	panel.Heading:SetWordWrap(false)

	panel.Playstyle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	panel.Playstyle:SetPoint("TOPLEFT", panel.Heading, "BOTTOMLEFT", 0, -3)
	panel.Playstyle:SetJustifyH("LEFT")
	panel.Playstyle:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)

	panel.Comment = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	panel.Comment:SetPoint("TOPLEFT", 12, -72)
	panel.Comment:SetPoint("RIGHT", -70, 0)
	panel.Comment:SetJustifyH("LEFT")
	panel.Comment:SetWordWrap(false)

	-- Who is in the group so far: tanks, healers, damage, and the total.
	panel.RoleCounts = {}
	for index, entry in ipairs(Model.ROLES) do
		local holder = CreateRoleCount(panel, entry.role)
		holder:SetPoint("TOPRIGHT", -12, -26 - (index - 1) * 19)
		panel.RoleCounts[index] = holder
	end
	panel.Total = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.Total:SetPoint("RIGHT", panel.RoleCounts[2], "LEFT", -12, 0)

	panel.Inset = UI.CreateInset(panel, -90, 28)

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
		row.requestName = data.name
		UpdateRow(row)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(panel.ScrollBox, panel.ScrollBar, view)

	panel.Status = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.Status:SetPoint("CENTER", panel.Inset)
	panel.Status:SetWidth(280)

	panel.UnlistButton = UI.CreateButton(panel, L("UNLIST_MY_GROUP", "Unlist My Group"), 140)
	panel.UnlistButton:SetPoint("BOTTOMLEFT", 6, 4)
	panel.UnlistButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if C_LFGList.HasActiveEntryInfo() then
			state.submitted = true
			C_LFGList.RemoveListing()
		end
	end)

	panel.EditButton = UI.CreateButton(panel, L("LFG_LIST_EDIT", "Edit"), 110)
	panel.EditButton:SetPoint("BOTTOMRIGHT", -8, 4)
	panel.EditButton:SetScript("OnClick", function()
		UI.StartOrEditGroup()
	end)

	-- The search results, where lone players can be invited from.
	panel.FindPlayersButton = UI.CreateButton(panel, L("LFGMODERN_FIND_PLAYERS", "Find Players"), 120)
	panel.FindPlayersButton:SetPoint("RIGHT", panel.EditButton, "LEFT", -4, 0)
	panel.FindPlayersButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		UI.ShowPanel("search")
	end)

	function panel:UpdateHeader()
		local entry = Model.DescribeActiveEntry()
		self.Heading:SetText(entry and entry.title or "")
		self.Playstyle:SetText(entry and entry.playstyle or "")
		self.Comment:SetText(entry and entry.comment or "")

		if IsInGroup() then
			-- A group: how many of each role it has so far.
			local counts = Model.MyGroupCounts()
			for _, holder in ipairs(self.RoleCounts) do
				holder.Count:SetText(counts[holder.role])
				holder.Icon:SetDesaturated(false)
				holder.Icon:SetAlpha(1)
			end
			self.Total:SetText(counts.total)
		else
			-- On your own: the roles you are listed as able to fill, lit up, so
			-- you can see what other players see.
			local roles = C_LFGListRoles.GetRoles() or {}
			for index, holder in ipairs(self.RoleCounts) do
				local listed = roles[Model.ROLES[index].key] == true
				holder.listed = listed
				holder.Count:SetText("")
				holder.Icon:SetDesaturated(not listed)
				holder.Icon:SetAlpha(listed and 1 or 0.3)
			end
			self.Total:SetText("")
		end

		-- Only the leader of a group may change or remove its listing.
		local canEdit = Model.CanEdit()
		local leaderOnly = not canEdit and L("LFG_LIST_ONLY_LEADER_UPDATE", "") or nil
		self.UnlistButton:SetEnabled(canEdit)
		self.EditButton:SetEnabled(canEdit)
		UI.SetButtonReason(self.UnlistButton, leaderOnly)
		UI.SetButtonReason(self.EditButton, leaderOnly)
	end

	function panel:Refresh()
		-- Nothing listed any more (it ran out, or the leader took it down): this
		-- screen has nothing to show.
		if not C_LFGList.HasActiveEntryInfo() then
			UI.ShowPanel("category")
			return
		end
		self:UpdateHeader()

		-- The current search results, to look each requester up in.
		local _, results = C_LFGList.GetFilteredSearchResults()
		self.resultIDs = results or {}

		local elements = {}
		for index, request in ipairs(Requests.List()) do
			elements[index] = { name = request.name }
		end
		self.ScrollBox:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.RetainScrollPosition)
		self.Status:SetText(#elements == 0
			and L("LFGMODERN_NO_REQUESTS", "No requests yet. Players who whisper you will appear here.") or "")
	end

	function panel:OnEvent(event)
		if event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED"
			or event == "PLAYER_ROLES_ASSIGNED" or event == "LFG_LIST_ROLE_UPDATE"
			or event == "LFG_LIST_ACTIVE_ENTRY_UPDATE"
			or event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
			self:Refresh()
		end
	end
end

-- The list changed: redraw whatever is showing it.
function UI.RequestsChanged()
	if not UI.frame then
		return
	end
	local search, requests = UI.panels.search, UI.panels.requests
	if search and search.UpdateRequestsButton then
		search:UpdateRequestsButton()
	end
	if requests and requests:IsVisible() then
		requests:Refresh()
	end
end

---------------------------------------------------------------------------
-- Collecting requests
---------------------------------------------------------------------------
-- Runs from login, not from the window being opened: a whisper that arrives
-- while the window is closed is still a request.
local listener = CreateFrame("Frame")
listener:RegisterEvent("CHAT_MSG_WHISPER")
listener:RegisterEvent("GROUP_ROSTER_UPDATE")
listener:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
listener:SetScript("OnEvent", function(_, event, ...)
	if not ns.Compat.IsForever() then
		return
	end
	local changed
	if event == "CHAT_MSG_WHISPER" then
		local message, sender = ...
		local guid = select(12, ...)
		local outcome = Requests.Add(sender, guid, message, GetTime())
		changed = outcome ~= nil
		-- Only the first whisper from someone announces itself.
		if outcome == "new" and SOUNDKIT.IG_PLAYER_INVITE then
			PlaySound(SOUNDKIT.IG_PLAYER_INVITE)
		end
	else
		changed = Requests.Prune()
	end
	if changed then
		UI.RequestsChanged()
	end
end)
