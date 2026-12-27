local _, ns = ...

local UI = ns.UI
local L = ns.L
local Model = ns.Model
local Requests = ns.Requests
local Comm = ns.Comm
local NameKey = ns.PlayerName.Key

local ROW_HEIGHT = 32
local ROLE_ATLAS = {
	TANK = "groupfinder-icon-role-micro-tank",
	HEALER = "groupfinder-icon-role-micro-heal",
	DAMAGER = "groupfinder-icon-role-micro-dps",
}

local LOOKUP_GAP = 6
local NAME_LEFT, NAME_WIDTH, SIGN_UP_MARK = 5, 124, 14
local FAILED_TEXT = {
	grouped = { "LFGMODERN_IN_GROUP", "In a group" },
	declined = { "LFGMODERN_INVITE_DECLINED", "Declined" },
	offline = { "PLAYER_OFFLINE", "Offline" },
}
local COLUMN_ART = "Interface\\FriendsFrame\\WhoFrame-ColumnTabs"
local CONVERT_POPUP = "LFGMODERN_CONVERT_TO_RAID"

local function ClassColor(classFile)
	return classFile and RAID_CLASS_COLORS[classFile] or HIGHLIGHT_FONT_COLOR
end

local function AgeText(request)
	local minutes = request.time and math.floor((GetTime() - request.time) / 60) or 0
	if minutes < 1 then
		return ""
	end
	return L("LFGMODERN_MINUTES_AGO", "%dm ago"):format(minutes)
end

local function TellSignUp(name, status)
	local request = Requests.Get(name)
	if request and request.signUp then
		Comm.Send(request.name, "STATUS", { status = status })
	end
end

local Invite
local ForgetAutoInvited
local ExpectRaidGroup

local function PartyIsFull()
	return IsInGroup() and not IsInRaid() and (GetNumGroupMembers() or 0) >= 5
end

-- What is listed now: "raid", "party" or nil, and its size. See
-- Model.ListingSize.
local function Listing()
	local entry = C_LFGList.HasActiveEntryInfo() and C_LFGList.GetActiveEntryInfo()
	return Model.ListingSize(entry and entry.activityIDs)
end

-- Five in the party and everything listed takes five: a raid could not go
-- in, so there is nobody left to invite and no raid to offer.
local function GroupIsFull()
	local kind = Listing()
	return kind == "party" and PartyIsFull()
end

local function AskToConvert(name)
	if
		type(StaticPopupDialogs) ~= "table"
		or type(StaticPopup_Show) ~= "function"
		or type(C_PartyInfo.ConvertToRaid) ~= "function"
	then
		return false
	end
	if not StaticPopupDialogs[CONVERT_POPUP] then
		StaticPopupDialogs[CONVERT_POPUP] = {
			text = L(
				"LFGMODERN_CONVERT_TO_RAID_WARNING",
				"Your party is full. Convert it to a raid and invite %s?\n\n"
					.. "In a raid most quests give no credit, and five-player dungeons may not let you in."
			),
			button1 = L("CONVERT", "Convert"),
			button2 = L("CANCEL", "Cancel"),
			OnAccept = function(_, who)
				if not Requests.Get(who) or not Requests.CanInvite() then
					return
				end
				if PartyIsFull() then
					C_PartyInfo.ConvertToRaid()
				end
				Invite(who, true)
			end,
			timeout = 0,
			whileDead = 1,
			hideOnEscape = 1,
			showAlert = 1,
			preferredIndex = 3,
		}
	end
	return StaticPopup_Show(CONVERT_POPUP, name, nil, name) ~= nil
end

local convertAsked = false

function Invite(name, unasked)
	if not Requests.CanInvite() then
		return
	end
	if not unasked and PartyIsFull() and (GroupIsFull() or AskToConvert(name)) then
		return
	end
	if not unasked then
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		ForgetAutoInvited(name)
	end
	ExpectRaidGroup()
	-- Invited, by whatever route: no longer waiting for room. Without this
	-- InviteWaiting would send a second invite once this one lapsed.
	local request = Requests.Get(name)
	if request then
		request.waitingForRoom = nil
	end
	C_PartyInfo.InviteUnit(name)
	Requests.MarkInvited(name, GetTime())
	TellSignUp(name, "invited")
	UI.RequestsChanged()
end

local function Decline(name)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	TellSignUp(name, "declined")
	Requests.Decline(name)
	UI.RequestsChanged()
end

local lookingUp = false
local lookupSentAt = 0
local lookupAnsweredAt = -10

local function WhoPanelVisible()
	local who = UI.panels and UI.panels.who
	return who ~= nil and who:IsVisible()
end

local function EndLookup()
	lookingUp = false
	if not WhoPanelVisible() then
		ns.Who.SetListening(false)
	end
end

function UI.IsLookingUp()
	if lookingUp and GetTime() - lookupSentAt > LOOKUP_GAP then
		EndLookup()
	end
	return lookingUp or GetTime() - lookupAnsweredAt < 1
end

local function LookUp(name)
	UI.IsLookingUp()
	if
		not name
		or GetTime() - lookupSentAt < LOOKUP_GAP
		or not Requests.MarkAsked(name, GetTime())
	then
		return
	end
	lookingUp = true
	lookupSentAt = GetTime()
	ns.Who.Lookup(Ambiguate(name, "none"))
end

local function LookUpNext()
	if not ns.Compat.IsForever() or Requests.Count() == 0 or WhoPanelVisible() then
		return
	end
	local now = GetTime()
	local unknown = Requests.NextToLookUp(now)
	if unknown then
		LookUp(unknown.name)
	end
end

if WorldFrame and WorldFrame.HookScript then
	WorldFrame:HookScript("OnMouseDown", LookUpNext)
end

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
		invite:SetEnabled(Requests.CanInvite() and not GroupIsFull())
		root:CreateButton(L("DECLINE", "Decline"), function()
			Decline(name)
		end)
	end)
end

local function CreateIconButton(row, atlas, texture, tooltip)
	return UI.CreateSquareIconButton(row, 24, atlas, texture, tooltip)
end

local function SummaryText(details)
	local parts = {}
	if details.level then
		parts[#parts + 1] = L("UNIT_LEVEL_TEMPLATE", "Level %d"):format(details.level)
	end
	parts[#parts + 1] = details.race
	parts[#parts + 1] = details.class
	return table.concat(parts, " ")
end

local function RolesText(details)
	local roles = {}
	for _, entry in ipairs(Model.ROLES) do
		if details.roles and details.roles[entry.key] then
			roles[#roles + 1] = _G[entry.role] or entry.role
		end
	end
	return table.concat(roles, ", ")
end

local function ShowRequestTooltip(row)
	local request = Requests.Get(row.requestName)
	if not request then
		return
	end
	local details = Requests.Details(request, row.panel.resultIDs)
	local color = ClassColor(details.classFile)
	local gold, white, grey, green =
		NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GRAY_FONT_COLOR, GREEN_FONT_COLOR
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(request.name, color.r, color.g, color.b)
	local summary = SummaryText(details)
	if summary ~= "" then
		GameTooltip:AddLine(summary, white.r, white.g, white.b)
	end

	for _, fact in ipairs({
		{ L("ZONE", "Zone"), details.area },
		{ L("GUILD", "Guild"), details.guild },
		{ L("ROLE", "Role"), RolesText(details) },
		{
			L("STAT_AVERAGE_ITEM_LEVEL", "Item Level"),
			details.itemLevel and tostring(details.itemLevel) or nil,
		},
	}) do
		if fact[2] and fact[2] ~= "" then
			GameTooltip:AddDoubleLine(
				fact[1],
				fact[2],
				gold.r,
				gold.g,
				gold.b,
				white.r,
				white.g,
				white.b
			)
		end
	end

	if request.message ~= "" then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine('"' .. request.message .. '"', gold.r, gold.g, gold.b, true)
		local age = AgeText(request)
		if age ~= "" then
			GameTooltip:AddLine(age, grey.r, grey.g, grey.b)
		end
	end

	if details.note and details.note ~= request.message then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine('"' .. details.note .. '"', gold.r, gold.g, gold.b, true)
	end

	GameTooltip:AddLine(" ")
	if details.isSignUp then
		GameTooltip:AddLine(
			L("LFGMODERN_SIGNED_UP", "Signed up with LFGModern"),
			grey.r,
			grey.g,
			grey.b
		)
	end
	if not request.who and not details.isSignUp then
		GameTooltip:AddLine(
			L("LFGMODERN_CLICK_TO_LOOK_UP", "<Click to look up level and location>"),
			green.r,
			green.g,
			green.b
		)
	end
	GameTooltip:AddLine(
		L("LFGMODERN_RIGHT_CLICK_OPTIONS", "<Right click for options>"),
		green.r,
		green.g,
		green.b
	)
	GameTooltip:Show()
end

local function CreateRowWidgets(row, panel)
	row.Background = row:CreateTexture(nil, "BACKGROUND")
	row.Background:SetAtlas("common-button-list-large")
	row.Background:SetPoint("TOPLEFT", 0, -1)
	row.Background:SetPoint("BOTTOMRIGHT", 0, 1)

	row.SignUpMark = row:CreateTexture(nil, "ARTWORK")
	row.SignUpMark:SetAtlas("groupfinder-eye-frame")
	row.SignUpMark:SetSize(SIGN_UP_MARK, SIGN_UP_MARK)
	row.SignUpMark:SetPoint("LEFT", NAME_LEFT, 0)
	row.SignUpMark:Hide()

	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.Name:SetPoint("LEFT", NAME_LEFT, 0)
	row.Name:SetWidth(NAME_WIDTH)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)

	row.Roles = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Roles:SetPoint("LEFT", 136, -1)
	row.Roles:SetJustifyH("LEFT")

	row.ItemLevel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.ItemLevel:SetPoint("LEFT", 194, 0)
	row.ItemLevel:SetJustifyH("LEFT")

	row.Level = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Level:SetPoint("LEFT", 234, 0)
	row.Level:SetJustifyH("LEFT")

	row.Status = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Status:SetJustifyH("RIGHT")
	row.Status:SetWordWrap(false)

	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAtlas("common-button-list-large-hover")
	row.Highlight:SetBlendMode("ADD")
	row.Highlight:SetAllPoints(row.Background)

	row.DeclineButton = CreateIconButton(
		row,
		"groupfinder-icon-redx",
		"Interface\\RaidFrame\\ReadyCheck-NotReady",
		L("DECLINE", "Decline")
	)
	row.DeclineButton:SetPoint("RIGHT", -8, 0)
	row.DeclineButton:SetScript("OnClick", function()
		Decline(row.requestName)
	end)

	row.InviteButton = UI.CreateButton(row, L("INVITE", "Invite"), 52)
	row.InviteButton:SetHeight(20)
	row.InviteButton:SetNormalFontObject("GameFontNormalSmall")
	row.InviteButton:SetHighlightFontObject("GameFontHighlightSmall")
	row.InviteButton:SetDisabledFontObject("GameFontDisableSmall")
	row.InviteButton:SetPoint("RIGHT", row.DeclineButton, "LEFT", -4, 0)
	row.InviteButton:SetScript("OnClick", function()
		Invite(row.requestName)
	end)

	row.Status:SetPoint("LEFT", 254, 0)
	row.Status:SetPoint("RIGHT", row.InviteButton, "LEFT", -5, 0)

	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			ShowRequestMenu(self)
		else
			LookUp(self.requestName)
		end
	end)

	row:SetScript("OnEnter", ShowRequestTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)

	row.panel = panel
end

local function UpdateRow(row)
	local request = Requests.Get(row.requestName)
	if not request then
		return
	end
	local details = Requests.Details(request, row.panel.resultIDs)
	local color = ClassColor(details.classFile)
	row.Name:SetText(request.name)
	row.Name:SetTextColor(color.r, color.g, color.b)
	local markRoom = details.isSignUp and SIGN_UP_MARK + 2 or 0
	row.SignUpMark:SetShown(details.isSignUp)
	row.Name:ClearAllPoints()
	row.Name:SetPoint("LEFT", NAME_LEFT + markRoom, 0)
	row.Name:SetWidth(NAME_WIDTH - markRoom)

	local roles = ""
	for _, entry in ipairs(Model.ROLES) do
		if details.roles and details.roles[entry.key] then
			roles = roles .. CreateAtlasMarkup(ROLE_ATLAS[entry.role], 18, 18)
		end
	end
	row.Roles:SetText(roles)
	row.Level:SetText(details.level or "")
	row.ItemLevel:SetText(details.itemLevel or "")

	local failed = request.failed and FAILED_TEXT[request.failed]
	if request.invited then
		row.Status:SetText(L("LFG_LIST_APP_INVITED", "Invited"))
		row.Status:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
	elseif failed then
		row.Status:SetText(L(failed[1], failed[2]))
		row.Status:SetTextColor(RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
		row.Name:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)
	else
		row.Status:SetText(AgeText(request))
		row.Status:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)
	end

	row.InviteButton:SetShown(not request.invited)
	local canInvite = Requests.CanInvite()
	local full = GroupIsFull()
	row.InviteButton:SetEnabled(canInvite and not full)
	UI.SetButtonReason(
		row.InviteButton,
		not canInvite and L("LFGMODERN_ONLY_LEADER_INVITES", "Only the group leader can invite.")
			or full and L("ERR_GROUP_FULL", "Your group is full.")
			or nil
	)
end

local function CreateRoleCount(panel, role)
	local holder = CreateFrame("Frame", nil, panel)
	holder:SetSize(36, 18)
	holder.role = role
	holder.Icon = holder:CreateTexture(nil, "ARTWORK")
	holder.Icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-ROLES")
	holder.Icon:SetTexCoord(GetTexCoordsForRole(role))
	holder.Icon:SetSize(18, 18)
	holder.Icon:SetPoint("RIGHT")
	holder.Count = holder:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	holder.Count:SetPoint("RIGHT", holder.Icon, "LEFT", -3, 0)
	return holder
end

local function CreateColumnHeader(panel, text, width)
	local header = CreateFrame("Frame", nil, panel)
	header:SetSize(width, 24)
	header.Left = header:CreateTexture(nil, "BACKGROUND")
	header.Left:SetTexture(COLUMN_ART)
	header.Left:SetSize(5, 24)
	header.Left:SetPoint("TOPLEFT")
	header.Left:SetTexCoord(0, 0.078125, 0, 0.75)
	header.Right = header:CreateTexture(nil, "BACKGROUND")
	header.Right:SetTexture(COLUMN_ART)
	header.Right:SetSize(4, 24)
	header.Right:SetPoint("RIGHT")
	header.Right:SetTexCoord(0.90625, 0.96875, 0, 0.75)
	header.Middle = header:CreateTexture(nil, "BACKGROUND")
	header.Middle:SetTexture(COLUMN_ART)
	header.Middle:SetHeight(24)
	header.Middle:SetPoint("LEFT", header.Left, "RIGHT")
	header.Middle:SetPoint("RIGHT", header.Right, "LEFT")
	header.Middle:SetTexCoord(0.078125, 0.90625, 0, 0.75)
	header.Label = header:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	header.Label:SetPoint("LEFT", 8, 0)
	header.Label:SetText(text)
	return header
end

function UI.BuildRequests()
	local panel = UI.NewPanel("requests")
	local state = ns.state

	panel.InfoBackground = panel:CreateTexture(nil, "BACKGROUND")
	if not panel.InfoBackground:SetAtlas("groupfinder-background-dungeons") then
		panel.InfoBackground:SetAtlas("groupfinder-background")
	end
	panel.InfoBackground:SetPoint("TOPLEFT", 4, -22)
	panel.InfoBackground:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", -6, -90)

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
	panel.Comment:SetJustifyH("LEFT")
	panel.Comment:SetWordWrap(false)

	panel.RoleCounts = {}
	for index, entry in ipairs(Model.ROLES) do
		local holder = CreateRoleCount(panel, entry.role)
		if index == 1 then
			holder:SetPoint("BOTTOMRIGHT", panel.InfoBackground, "BOTTOMRIGHT", -8 - 2 * 40, 8)
		else
			holder:SetPoint("LEFT", panel.RoleCounts[index - 1], "RIGHT", 4, 0)
		end
		panel.RoleCounts[index] = holder
	end
	panel.ClassRoles = CreateFrame("Frame", nil, panel)
	panel.ClassRoles:SetPoint("BOTTOMRIGHT", panel.InfoBackground, "BOTTOMRIGHT", -8, 7)
	panel.ClassRoles:Hide()

	panel.Total = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.Total:SetPoint("RIGHT", panel.RoleCounts[1], "LEFT", -10, 0)
	panel.Comment:SetPoint("RIGHT", panel.Total, "LEFT", -8, 0)

	panel.Inset = UI.CreateInset(panel, -124, 28)

	panel.Columns = {}
	for index, column in ipairs({
		{ width = 131, text = L("NAME", "Name") },
		{ width = 58, text = L("ROLE", "Role") },
		{ width = 40, text = L("ITEM_LEVEL_ABBR", "iLvl") },
		{ width = 46, text = L("LEVEL", "Level") },
	}) do
		local header = CreateColumnHeader(panel, column.text, column.width)
		if index == 1 then
			header:SetPoint("BOTTOMLEFT", panel.Inset, "TOPLEFT", 0, 0)
		else
			header:SetPoint("LEFT", panel.Columns[index - 1], "RIGHT", 0, 0)
		end
		panel.Columns[index] = header
	end

	panel.RefreshButton = UI.CreateRefreshButton(panel, L("LFG_LIST_REFRESH", "Refresh"))
	panel.RefreshButton:SetPoint("BOTTOMRIGHT", panel.Inset, "TOPRIGHT", 1, -1)
	panel.RefreshButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local unknown = Requests.NextToLookUp()
		if unknown then
			LookUp(unknown.name)
		elseif state.categoryID then
			UI.StartSearch()
		end
		Requests.Prune()
		panel:Refresh()
	end)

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
	panel.Status:SetPoint("TOP", panel.Inset, "TOP", 0, -30)
	panel.Status:SetWidth(280)

	panel.EditButton = UI.CreateButton(panel, L("LFG_LIST_EDIT", "Edit"), 100)
	panel.EditButton:SetPoint("BOTTOMRIGHT", -8, 4)
	panel.EditButton:SetScript("OnClick", function()
		UI.StartOrEditGroup()
	end)

	panel.UnlistButton = UI.CreateButton(panel, L("UNLIST_MY_GROUP", "Unlist My Group"), 130)
	panel.UnlistButton:SetPoint("RIGHT", panel.EditButton, "LEFT", -2, 0)
	panel.UnlistButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if C_LFGList.HasActiveEntryInfo() then
			state.submitted = true
			C_LFGList.RemoveListing()
		end
	end)

	panel.FindPlayersButton =
		UI.CreateButton(panel, L("LFGMODERN_FIND_PLAYERS", "Find Players"), 110)
	panel.FindPlayersButton:SetPoint("BOTTOMLEFT", 6, 4)
	panel.FindPlayersButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		state.groupsOnly = false
		if state.categoryID then
			UI.StartSearch()
		end
		UI.ShowPanel("search")
	end)

	function panel:UpdateHeader()
		local entry = Model.DescribeActiveEntry()
		self.Heading:SetText(entry and entry.title or "")
		self.Playstyle:SetText(entry and entry.playstyle or "")
		self.Comment:SetText(entry and entry.comment or "")

		local members, slots
		if not IsInGroup() then
			members = Model.MySoloMembers()
			slots = #members
		else
			members = Model.MyGroupMembers()
			slots = 5
		end
		local asMembers = #members > 0
		self.ClassRoles:SetShown(asMembers)
		for _, holder in ipairs(self.RoleCounts) do
			holder:SetShown(not asMembers)
		end
		if asMembers then
			UI.ShowClassRoles(self.ClassRoles, members, slots, false)
			self.Total:SetText("")
		else
			local counts = Model.MyGroupCounts()
			for _, holder in ipairs(self.RoleCounts) do
				holder.Count:SetText(counts[holder.role])
			end
			self.Total:SetText(L("LFGMODERN_MEMBER_COUNT", "%d in group"):format(counts.total))
		end

		local canEdit = Model.CanEdit()
		local leaderOnly = not canEdit and L("LFG_LIST_ONLY_LEADER_UPDATE", "") or nil
		self.UnlistButton:SetEnabled(canEdit)
		self.EditButton:SetEnabled(canEdit)
		UI.SetButtonReason(self.UnlistButton, leaderOnly)
		UI.SetButtonReason(self.EditButton, leaderOnly)
	end

	function panel:Refresh()
		if not C_LFGList.HasActiveEntryInfo() then
			UI.ShowPanel("category")
			return
		end
		self:UpdateHeader()
		Requests.Lapse(GetTime())

		local _, results = C_LFGList.GetFilteredSearchResults()
		self.resultIDs = results or {}

		local elements = {}
		for index, request in ipairs(Requests.List()) do
			elements[index] = { name = request.name }
		end
		self.ScrollBox:SetDataProvider(
			CreateDataProvider(elements),
			ScrollBoxConstants.RetainScrollPosition
		)
		self.Status:SetText(
			#elements == 0
					and L(
						"LFGMODERN_NO_REQUESTS",
						"No requests yet. Players who whisper you will appear here."
					)
				or ""
		)
	end

	function panel:OnEvent(event)
		if
			event == "GROUP_ROSTER_UPDATE"
			or event == "PARTY_LEADER_CHANGED"
			or event == "PLAYER_ROLES_ASSIGNED"
			or event == "LFG_LIST_ROLE_UPDATE"
			or event == "LFG_LIST_ACTIVE_ENTRY_UPDATE"
			or event == "LFG_LIST_SEARCH_RESULTS_RECEIVED"
		then
			self:Refresh()
		end
	end
end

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

local function AutoAcceptRange()
	local entry = C_LFGList.GetActiveEntryInfo()
	if not entry then
		return nil, nil
	end
	return ns.Model.AutoAcceptLevels(
		entry.activityIDs or {},
		ns.Options.Get("autoAcceptMinLevel"),
		ns.Options.Get("autoAcceptMaxLevel")
	)
end

Comm.On("PING", function(sender)
	local listed = C_LFGList.HasActiveEntryInfo()
	local minLevel, maxLevel
	if listed and ns.Options.Get("autoAcceptSignUps") == true then
		minLevel, maxLevel = AutoAcceptRange()
	end
	Comm.Send(sender, "PONG", { listed = listed, minLevel = minLevel, maxLevel = maxLevel })
end)

local OUT_OF_RANGE_POPUP = "LFGMODERN_OUT_OF_RANGE"

local autoInvited = {}

function ForgetAutoInvited(name)
	autoInvited[NameKey(name)] = nil
end

local function Remove(name)
	C_PartyInfo.UninviteUnit(Ambiguate(name, "none"))
end

local function AskToRemove(name, level, range)
	if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
		return false
	end
	if not StaticPopupDialogs[OUT_OF_RANGE_POPUP] then
		StaticPopupDialogs[OUT_OF_RANGE_POPUP] = {
			text = "",
			button1 = L("REMOVE", "Remove"),
			button2 = L("LFGMODERN_KEEP", "Keep"),
			OnAccept = function(_, who)
				if who and Requests.IsInMyGroup(who) and Requests.CanInvite() then
					Remove(who)
				end
			end,
			timeout = 0,
			whileDead = 1,
			hideOnEscape = 1,
			showAlert = 1,
			multiple = 1,
			preferredIndex = 3,
		}
	end
	StaticPopupDialogs[OUT_OF_RANGE_POPUP].text = L(
		"LFGMODERN_OUT_OF_RANGE_ASK",
		"%s is level %d, outside your Auto Accept range of %s.\n\nRemove them from the group?"
	):format(name, level, range)
	return StaticPopup_Show(OUT_OF_RANGE_POPUP, nil, nil, name) ~= nil
end

local AUTO_INVITED_FOR = 90
local LEVEL_CHECK_WINDOW = 10
local REMOVAL_WAIT, LEVEL_WAIT = 3, 2

local CheckAutoInvited
local recheckPending = false
local function CheckAgainIn(seconds)
	if recheckPending then
		return
	end
	recheckPending = true
	C_Timer.After(seconds, function()
		recheckPending = false
		CheckAutoInvited()
	end)
end

local function SayOutOfRange(invited)
	local range = ns.Model.LevelRangeText(invited.minLevel, invited.maxLevel) or ""
	if not AskToRemove(invited.name, invited.level, range) then
		print(
			L(
				"LFGMODERN_OUT_OF_RANGE_SAID",
				"LFGModern: %s is level %d, outside your Auto Accept range of %s."
			):format(invited.name, invited.level, range)
		)
	end
end

function CheckAutoInvited()
	local now = GetTime()
	for key, invited in pairs(autoInvited) do
		local inGroup = Requests.IsInMyGroup(invited.name)
		if invited.removingAt then
			if not inGroup then
				autoInvited[key] = nil
				print(
					L(
						"LFGMODERN_OUT_OF_RANGE_REMOVED",
						"LFGModern: removed %s, who is level %d, outside your Auto Accept range of %s."
					):format(
						invited.name,
						invited.level,
						ns.Model.LevelRangeText(invited.minLevel, invited.maxLevel) or ""
					)
				)
			elseif now - invited.removingAt >= REMOVAL_WAIT then
				autoInvited[key] = nil
				SayOutOfRange(invited)
			else
				CheckAgainIn(REMOVAL_WAIT)
			end
		elseif not invited.verifyUntil and now >= invited.at + AUTO_INVITED_FOR then
			autoInvited[key] = nil
		elseif invited.verifyUntil and not inGroup then
			autoInvited[key] = nil
		elseif inGroup then
			invited.verifyUntil = invited.verifyUntil or now + LEVEL_CHECK_WINDOW
			local level = UnitLevel(Ambiguate(invited.name, "none"))
			if type(level) ~= "number" or level <= 0 then
				if now < invited.verifyUntil then
					CheckAgainIn(LEVEL_WAIT)
				end
			else
				local honest = level == invited.claimed or level == invited.claimed + 1
				if honest or ns.Model.LevelInRange(level, invited.minLevel, invited.maxLevel) then
					autoInvited[key] = nil
				else
					invited.level = level
					if ns.Options.Get("autoRemoveOutOfRange") == true and Requests.CanInvite() then
						invited.removingAt = now
						Remove(invited.name)
						CheckAgainIn(REMOVAL_WAIT)
					else
						autoInvited[key] = nil
						SayOutOfRange(invited)
					end
				end
			end
		end
	end
end

local EXPIRED_POPUP = "LFGMODERN_LISTING_EXPIRED"
local EXPIRY_WINDOW = 5

local expiredAt
local ended

local function RememberEnded(activityIDs)
	ended = {
		at = GetTime(),
		activityIDs = activityIDs,
		autoAccept = ns.Options.Get("autoAcceptSignUps") == true,
		minLevel = ns.Options.Get("autoAcceptMinLevel"),
		maxLevel = ns.Options.Get("autoAcceptMaxLevel"),
	}
end

local function AskToRelist()
	local now = GetTime()
	if
		not expiredAt
		or now - expiredAt >= EXPIRY_WINDOW
		or not ended
		or now - ended.at >= EXPIRY_WINDOW
	then
		return
	end
	if
		type(StaticPopupDialogs) ~= "table"
		or type(StaticPopup_Show) ~= "function"
		or not ns.Model.CanRelist(ended.activityIDs)
	then
		return
	end
	expiredAt = nil
	local was = ended
	if not StaticPopupDialogs[EXPIRED_POPUP] then
		StaticPopupDialogs[EXPIRED_POPUP] = {
			text = L(
				"LFGMODERN_LISTING_EXPIRED",
				"Your listing has timed out and is no longer shown to other players.\n\nList it again?"
			),
			button1 = L("LFGMODERN_LIST_AGAIN", "List Again"),
			button2 = L("CANCEL", "Cancel"),
			OnAccept = function(_, data)
				if data and data == ended and Model.Relist(data.activityIDs) then
					ns.state.submitted = true
				end
			end,
			timeout = 0,
			whileDead = 1,
			hideOnEscape = 1,
			preferredIndex = 3,
		}
	end
	local function HideStock()
		if type(StaticPopup_Hide) == "function" then
			StaticPopup_Hide("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
		end
	end
	HideStock()
	C_Timer.After(0, HideStock)
	StaticPopup_Show(EXPIRED_POPUP, nil, nil, was)
end

local function RestoreAfterRelist(activityIDs)
	local was = ended
	ended = nil
	if not Model.ConfirmRelist(activityIDs) or not was then
		Requests.Discard()
		return false
	end
	if was.autoAccept then
		ns.Options.Set("autoAcceptSignUps", true)
	end
	if was.minLevel ~= nil then
		ns.Options.Set("autoAcceptMinLevel", was.minLevel)
	end
	if was.maxLevel ~= nil then
		ns.Options.Set("autoAcceptMaxLevel", was.maxLevel)
	end
	return Requests.Restore()
end

-- Auto Accept for one sign-up: invited if it is in the level range and there
-- is room. With no room it is marked as waiting for some, which is what lets
-- InviteWaiting come back to it. Returns "invited", "full" or nil.
local function AutoAccept(request, now)
	local signUp = request and request.signUp
	if
		ns.Options.Get("autoAcceptSignUps") ~= true
		or not signUp
		or request.invited
		or Requests.HasJoined(request.name)
		or not Requests.CanInvite()
	then
		return nil
	end
	local entry = C_LFGList.GetActiveEntryInfo()
	local minLevel, maxLevel = ns.Model.AutoAcceptLevels(
		entry and entry.activityIDs or {},
		ns.Options.Get("autoAcceptMinLevel"),
		ns.Options.Get("autoAcceptMaxLevel")
	)
	if not ns.Model.LevelInRange(signUp.level, minLevel, maxLevel) then
		return nil
	end
	local _, size = Listing()
	if not Requests.HasRoom(now, size) then
		request.waitingForRoom = true
		return "full"
	end
	Invite(request.name, true)
	autoInvited[NameKey(request.name)] = {
		name = request.name,
		claimed = signUp.level,
		minLevel = minLevel,
		maxLevel = maxLevel,
		at = now,
	}
	return "invited"
end

-- A party holds five, so a raid listing's sign-ups past that wait until the
-- group is a raid. This invites them then. Only those Auto Accept had no room
-- for: an invite that was sent and went unanswered is not sent again.
local function InviteWaiting(now)
	local kind = Listing()
	if kind ~= "raid" or not IsInRaid() or ns.Options.Get("autoAcceptSignUps") ~= true then
		return false
	end
	local waiting = {}
	for _, request in ipairs(Requests.List()) do
		if request.waitingForRoom then
			waiting[#waiting + 1] = request
		end
	end
	local invited = false
	for _, request in ipairs(waiting) do
		invited = AutoAccept(request, now) == "invited" or invited
	end
	return invited
end

Comm.On("APPLY", function(sender, fields, now)
	local outcome, why = Requests.AddSignUp(sender, fields, now)
	if outcome == "new" and SOUNDKIT.IG_PLAYER_INVITE then
		PlaySound(SOUNDKIT.IG_PLAYER_INVITE)
	end
	if outcome then
		if AutoAccept(Requests.Get(sender), now) == "full" then
			local kind = Listing()
			if PartyIsFull() and kind ~= "party" and not convertAsked then
				convertAsked = AskToConvert(sender)
			end
		end
		UI.RequestsChanged()
	else
		Comm.Send(sender, "STATUS", { status = why == "declined" and "declined" or "gone" })
	end
end)

Comm.On("CANCEL", function(sender)
	if Requests.RemoveSignUp(sender) then
		UI.RequestsChanged()
	end
end)

-- A group formed for a raid listing is made a raid as soon as it exists,
-- so the leader is not stopped at five. Only a group that forms while the
-- raid is listed: a party that was already there, when the raid was listed or
-- when the game was reloaded, is the leader's to convert. Tried once for a
-- group: if the server refuses, the party stays a party and the leader is
-- asked at five instead.
local raidGroupExpected = false
local convertTried = false

-- Alone, with a raid listed: the next group is for that raid.
function ExpectRaidGroup()
	if not IsInGroup() then
		local kind = Listing()
		raidGroupExpected = kind == "raid"
		convertTried = false
	end
end

local function ConvertForRaidListing()
	if not IsInGroup() then
		ExpectRaidGroup()
		return
	end
	if
		not raidGroupExpected
		or convertTried
		or IsInRaid()
		or not UnitIsGroupLeader("player")
		or type(C_PartyInfo.ConvertToRaid) ~= "function"
	then
		return
	end
	local kind = Listing()
	if kind == "raid" then
		convertTried = true
		C_PartyInfo.ConvertToRaid()
	end
end

local roleAssumed = false
local wasListed = false
local wasFull = false
local liveActivities
local listener = CreateFrame("Frame")
listener:RegisterEvent("CHAT_MSG_WHISPER")
listener:RegisterEvent("CHAT_MSG_SYSTEM")
listener:RegisterEvent("GROUP_ROSTER_UPDATE")
listener:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
listener:RegisterEvent("WHO_LIST_UPDATE")
listener:RegisterEvent("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
listener:SetScript("OnEvent", function(_, event, ...)
	if not ns.Compat.IsForever() then
		return
	end
	local changed
	if event == "LFG_LIST_ENTRY_EXPIRED_TIMEOUT" then
		expiredAt = GetTime()
		AskToRelist()
	elseif event == "WHO_LIST_UPDATE" then
		changed = Requests.Learn(ns.Who.Results())
		if lookingUp then
			lookupAnsweredAt = GetTime()
			EndLookup()
		elseif not WhoPanelVisible() and not ns.useBlizzardWindow and ns.Open("who") then
			UI.panels.who:OnEvent("WHO_LIST_UPDATE")
		end
	elseif event == "CHAT_MSG_SYSTEM" then
		changed = Requests.InviteAnswer((...))
	elseif event == "CHAT_MSG_WHISPER" then
		local message, sender = ...
		local guid = select(12, ...)
		local outcome = Requests.Add(sender, guid, message, GetTime())
		changed = outcome ~= nil
		if outcome == "new" and SOUNDKIT.IG_PLAYER_INVITE then
			PlaySound(SOUNDKIT.IG_PLAYER_INVITE)
		end
	else
		local listed = C_LFGList.HasActiveEntryInfo() and true or false
		local justListed, justEnded = listed and not wasListed, wasListed and not listed
		if event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" and not listed then
			Model.ConfirmRelist(nil)
		end
		if listed then
			local entry = C_LFGList.GetActiveEntryInfo()
			liveActivities = entry and entry.activityIDs or liveActivities
		elseif justEnded then
			RememberEnded(liveActivities)
			liveActivities = nil
		end
		if wasListed and not listed and ns.Options.Get("autoAcceptSignUps") then
			ns.Options.Set("autoAcceptSignUps", false)
		end
		if wasListed and not listed then
			convertAsked = false
			for _, key in ipairs({ "autoAcceptMinLevel", "autoAcceptMaxLevel" }) do
				if ns.Options.Get(key) ~= nil then
					ns.Options.Set(key, nil)
				end
			end
		end
		wasListed = listed
		if not listed then
			for _, name in ipairs(Requests.SignUpNames()) do
				Comm.Send(name, "STATUS", { status = "gone" })
			end
			for _, name in ipairs(Requests.DeclinedNames()) do
				Comm.Send(name, "STATUS", { status = "gone" })
			end
		end
		if IsInGroup() and ns.Applications.CancelAll() and UI.ApplicationsChanged then
			UI.ApplicationsChanged()
		end
		ConvertForRaidListing()
		CheckAutoInvited()
		changed = Requests.Prune()
		changed = InviteWaiting(GetTime()) or changed
		local full = GroupIsFull()
		if full ~= wasFull then
			wasFull = full
			changed = true
		end
		if justEnded then
			AskToRelist()
		elseif justListed and RestoreAfterRelist(liveActivities) then
			changed = true
		end
		if not IsInGroup() then
			roleAssumed = false
		elseif not roleAssumed and not InCombatLockdown() then
			roleAssumed = true
			local role = C_LFGList.HasActiveEntryInfo() and Model.RoleToAssume()
			if role then
				UnitSetRole("player", role)
			end
		end
	end
	if changed then
		UI.RequestsChanged()
	end
end)
