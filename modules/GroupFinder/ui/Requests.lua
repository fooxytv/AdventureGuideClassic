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

local ROW_HEIGHT = 32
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

-- A whisper says who, not what level or where. A who search for that one player
-- fills those in. Has to run from a click, and the server answers one at a time.
local lookingUp = false
local lookupSentAt = 0
local lookupAnsweredAt = -10

-- Whether who results arriving now are the answer to one of these lookups and
-- not something the player asked to see. The game opens the Who list when
-- results come in; Core keeps it shut while this is true. The second after an
-- answer counts too, as the game may ask for the list just after the event.
-- The server ignores who searches sent too close together, and one it ignores
-- is never answered: a lookup with no answer after this long is given up on.
local LOOKUP_GAP = 6

local function WhoPanelVisible()
	local who = UI.panels and UI.panels.who
	return who ~= nil and who:IsVisible()
end

-- The lookup is over, answered or not: who results go back to chat, unless the
-- Who screen is up and wants them.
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
	UI.IsLookingUp() -- gives up on one that was never answered
	-- Too soon after the last search and the server would drop this one.
	if not name or GetTime() - lookupSentAt < LOOKUP_GAP or not Requests.MarkAsked(name, GetTime()) then
		return
	end
	lookingUp = true
	lookupSentAt = GetTime()
	ns.Who.Lookup(Ambiguate(name, "none"))
end

-- Looks up whoever on the list still needs it, without being asked. A who
-- search is only allowed during a click, so this rides on the player's own
-- clicks in the game world: the next one after a whisper arrives does it.
local function LookUpNext()
	-- Not while the Who screen is up: its results are the player's own search.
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
local function CreateIconButton(row, atlas, texture, tooltip)
	-- The same square button as Refresh, smaller, with the group finder's tick
	-- or cross on it.
	return UI.CreateSquareIconButton(row, 24, atlas, texture, tooltip)
end

-- "Level 21 Dwarf Priest", from whichever of the three are known.
local function SummaryText(details)
	local parts = {}
	if details.level then
		parts[#parts + 1] = L("UNIT_LEVEL_TEMPLATE", "Level %d"):format(details.level)
	end
	parts[#parts + 1] = details.race
	parts[#parts + 1] = details.class
	return table.concat(parts, " ")
end

-- "Tank, Healer": the roles the player listed themselves as, if they did.
local function RolesText(details)
	local roles = {}
	for _, entry in ipairs(Model.ROLES) do
		if details.roles and details.roles[entry.key] then
			roles[#roles + 1] = _G[entry.role] or entry.role
		end
	end
	return table.concat(roles, ", ")
end

-- Hovering a request: who they are, where they are and what they said.
local function ShowRequestTooltip(row)
	local request = Requests.Get(row.requestName)
	if not request then
		return
	end
	local details = Requests.Details(request, row.panel.resultIDs)
	local color = ClassColor(details.classFile)
	local gold, white, grey, green = NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GRAY_FONT_COLOR, GREEN_FONT_COLOR
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(request.name, color.r, color.g, color.b)
	local summary = SummaryText(details)
	if summary ~= "" then
		GameTooltip:AddLine(summary, white.r, white.g, white.b)
	end

	-- What is known about them, one labelled line each.
	for _, fact in ipairs({
		{ L("ZONE", "Zone"), details.area },
		{ L("GUILD", "Guild"), details.guild },
		{ L("ROLE", "Role"), RolesText(details) },
	}) do
		if fact[2] and fact[2] ~= "" then
			GameTooltip:AddDoubleLine(fact[1], fact[2], gold.r, gold.g, gold.b, white.r, white.g, white.b)
		end
	end

	-- What they said, and when.
	if request.message ~= "" then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("\"" .. request.message .. "\"", gold.r, gold.g, gold.b, true)
		local age = AgeText(request)
		if age ~= "" then
			GameTooltip:AddLine(age, grey.r, grey.g, grey.b)
		end
	end

	GameTooltip:AddLine(" ")
	if not request.who then
		GameTooltip:AddLine(L("LFGMODERN_CLICK_TO_LOOK_UP", "<Click to look up level and location>"), green.r, green.g, green.b)
	end
	GameTooltip:AddLine(L("LFGMODERN_RIGHT_CLICK_OPTIONS", "<Right click for options>"), green.r, green.g, green.b)
	GameTooltip:Show()
end

local function CreateRowWidgets(row, panel)
	-- One line per player, as in retail's applicant list: name, roles, level,
	-- status, then a tick to invite and a cross to decline.
	-- The card the stock finder draws its own rows on.
	row.Background = row:CreateTexture(nil, "BACKGROUND")
	row.Background:SetAtlas("common-button-list-large")
	row.Background:SetPoint("TOPLEFT", 0, -1)
	row.Background:SetPoint("BOTTOMRIGHT", 0, 1)

	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.Name:SetPoint("LEFT", 5, 0)
	row.Name:SetWidth(150)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)

	row.Roles = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	-- Each column starts under its heading's text: the heading's left edge,
	-- less the 3 the rows are inset, plus the 8 its text is.
	row.Roles:SetPoint("LEFT", 162, -1)
	row.Roles:SetJustifyH("LEFT")

	row.Level = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Level:SetPoint("LEFT", 222, 0)
	row.Level:SetJustifyH("LEFT")

	row.Status = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Status:SetPoint("LEFT", 258, 0)
	row.Status:SetJustifyH("LEFT")

	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAtlas("common-button-list-large-hover")
	row.Highlight:SetBlendMode("ADD")
	row.Highlight:SetAllPoints(row.Background)

	row.DeclineButton = CreateIconButton(row, "groupfinder-icon-redx", "Interface\\RaidFrame\\ReadyCheck-NotReady", L("DECLINE", "Decline"))
	row.DeclineButton:SetPoint("RIGHT", -8, 0)
	row.DeclineButton:SetScript("OnClick", function()
		Decline(row.requestName)
	end)

	-- Retail's applicant rows: an "Invite" button in words, and a small cross.
	row.InviteButton = UI.CreateButton(row, L("INVITE", "Invite"), 58)
	row.InviteButton:SetHeight(20)
	row.InviteButton:SetNormalFontObject("GameFontNormalSmall")
	row.InviteButton:SetHighlightFontObject("GameFontHighlightSmall")
	row.InviteButton:SetDisabledFontObject("GameFontDisableSmall")
	row.InviteButton:SetPoint("RIGHT", row.DeclineButton, "LEFT", -4, 0)
	row.InviteButton:SetScript("OnClick", function()
		Invite(row.requestName)
	end)

	-- A click looks the player up; everything else, including replying, is on
	-- the right-click menu.
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			ShowRequestMenu(self)
		else
			LookUp(self.requestName)
		end
	end)

	-- What they said is not on the row; hovering shows it.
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

	-- Roles are only known when the player has a listing of their own; level
	-- comes from that or from looking them up.
	local roles = ""
	for _, entry in ipairs(Model.ROLES) do
		if details.roles and details.roles[entry.key] then
			roles = roles .. CreateAtlasMarkup(ROLE_ATLAS[entry.role], 18, 18)
		end
	end
	row.Roles:SetText(roles)
	row.Level:SetText(details.level or "")

	if request.invited then
		row.Status:SetText(L("LFG_LIST_APP_INVITED", "Invited"))
		row.Status:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
	else
		row.Status:SetText(AgeText(request))
		row.Status:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)
	end

	-- Once invited the row says so and the button has done its job.
	row.InviteButton:SetShown(not request.invited)
	row.InviteButton:SetEnabled(Requests.CanInvite())
end

-- How many of one role the group has and that role's icon, for the listing
-- header: "1 [tank]", as retail writes it.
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

-- A column heading over the list, with the tab art retail's applicant list (and
-- the Who list) use. Built here because that template is not always loaded.
local COLUMN_ART = "Interface\\FriendsFrame\\WhoFrame-ColumnTabs"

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

-- The screen the window sits on while you are listed, as on retail: your listing
-- across the top, who has asked to join underneath, Unlist and Edit at the bottom.
function UI.BuildRequests()
	local panel = UI.NewPanel("requests")
	local state = ns.state

	-- Your listing, on the banner retail puts behind it.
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
	panel.Comment:SetPoint("RIGHT", -130, 0)
	panel.Comment:SetJustifyH("LEFT")
	panel.Comment:SetWordWrap(false)

	-- Who is in the group so far: tanks, healers, damage, in a row at the
	-- banner's bottom right.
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
	-- A party is drawn member by member instead, as groups are in the search
	-- results: a disc in each one's class colour with their role on it, and an
	-- empty disc for each place still open.
	panel.ClassRoles = CreateFrame("Frame", nil, panel)
	panel.ClassRoles:SetPoint("BOTTOMRIGHT", panel.InfoBackground, "BOTTOMRIGHT", -8, 7)
	panel.ClassRoles:Hide()

	-- How many are in the group in all: members with no role set are in no
	-- role's count.
	panel.Total = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.Total:SetPoint("RIGHT", panel.RoleCounts[1], "LEFT", -10, 0)

	panel.Inset = UI.CreateInset(panel, -124, 28)

	-- Column headings on the list's top edge, as on retail's applicant list.
	-- Their widths put each over its column in the rows below.
	panel.Columns = {}
	for index, column in ipairs({
		{ width = 157, text = L("NAME", "Name") },
		{ width = 60, text = L("ROLE", "Role") },
		{ width = 48, text = L("LEVEL", "Level") },
	}) do
		local header = CreateColumnHeader(panel, column.text, column.width)
		if index == 1 then
			header:SetPoint("BOTTOMLEFT", panel.Inset, "TOPLEFT", 0, 0)
		else
			header:SetPoint("LEFT", panel.Columns[index - 1], "RIGHT", 0, 0)
		end
		panel.Columns[index] = header
	end

	-- Refresh: look up the next requester whose level and location are not
	-- known or, when there is none, search again so requesters who are listed
	-- themselves show their role.
	panel.RefreshButton = UI.CreateRefreshButton(panel, L("LFG_LIST_REFRESH", "Refresh"))
	panel.RefreshButton:SetPoint("BOTTOMRIGHT", panel.Inset, "TOPRIGHT", 1, -1)
	panel.RefreshButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		-- The game allows one such request per click: a second in the same
		-- click is blocked. So a click looks up a requester while any is
		-- waiting, and searches again once none is.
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

	-- Along the bottom as on retail: browse on the left, Unlist and Edit on the right.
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

	-- The search results, where lone players can be invited from.
	panel.FindPlayersButton = UI.CreateButton(panel, L("LFGMODERN_FIND_PLAYERS", "Find Players"), 110)
	panel.FindPlayersButton:SetPoint("BOTTOMLEFT", 6, 4)
	panel.FindPlayersButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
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

		-- Drawn with the class-coloured role discs of the search results:
		--  * on your own, one disc for each role you are listed as, so you can
		--    see what other players see;
		--  * in a party, one per member and an empty one per open place;
		--  * a raid is too big for that and shows a count per role.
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
local roleAssumed = false
local listener = CreateFrame("Frame")
listener:RegisterEvent("CHAT_MSG_WHISPER")
listener:RegisterEvent("GROUP_ROSTER_UPDATE")
listener:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
listener:RegisterEvent("WHO_LIST_UPDATE")
listener:SetScript("OnEvent", function(_, event, ...)
	if not ns.Compat.IsForever() then
		return
	end
	local changed
	if event == "WHO_LIST_UPDATE" then
		-- Any who search may happen to include someone on the list.
		changed = Requests.Learn(ns.Who.Results())
		if lookingUp then
			lookupAnsweredAt = GetTime()
			EndLookup()
		elseif not WhoPanelVisible() and not ns.useBlizzardWindow and ns.Open("who") then
			-- Results the player asked for some other way (a /who too long
			-- for chat): the game shows those in the Who list, so ours opens.
			UI.panels.who:OnEvent("WHO_LIST_UPDATE")
		end
	elseif event == "CHAT_MSG_WHISPER" then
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
		-- Listed as one role on your own, then a group forms: take that role
		-- up, once, so the group shows you as what you said you would play.
		-- Decided once per group, when it forms, and only for a group that
		-- came of a listing: never put back after the player clears it.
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
