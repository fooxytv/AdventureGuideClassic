local _, ns = ...

local UI = ns.UI
local L = ns.L
local Model = ns.Model

local ROW_HEIGHT = 22
local ROLES = { "TANK", "HEALER", "DAMAGER" }
local ROLE_KEY = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" }

local CHECK_TICK = "Interface\\Buttons\\UI-CheckBox-Check"
local CHECK_PARTIAL = "Interface\\Buttons\\UI-MultiCheck-Up"

local COMMENT_HOME_WIDTH, COMMENT_HOME_HEIGHT = 394, 47
local EDGE_LEFT, EDGE_RIGHT = 14, 16
local COLUMN_WIDTH, COLUMN_RIGHT = 200, 232
local LIST_TOP = 60
local CONTROLS_HEIGHT, CONTROLS_BASE_LIST = 92, 92
local FORM_EDGE = 28

local function CreateCheckButton(parent, size)
	local check = CreateFrame("CheckButton", nil, parent)
	check:SetSize(size, size)
	check:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
	check:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
	check:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
	check:SetCheckedTexture(CHECK_TICK)
	check:SetDisabledCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
	return check
end

local function PlayCheckSound(checked)
	PlaySound(
		checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
			or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF
	)
end

local function LevelText(row)
	if row.minLevel == row.maxLevel or row.maxLevel == 0 then
		if row.minLevel == 0 then
			return ""
		end
		return L("LFD_LEVEL_FORMAT_SINGLE", "(%d)"):format(row.minLevel)
	end
	return L("LFD_LEVEL_FORMAT_RANGE", "(%d - %d)"):format(row.minLevel, row.maxLevel)
end

local function CreateActivityRowWidgets(frame, panel)
	frame.Expand = CreateFrame("Button", nil, frame)
	frame.Expand:SetSize(16, 16)
	frame.Expand:SetPoint("LEFT", 2, 0)
	frame.Expand:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")

	frame.Check = CreateCheckButton(frame, 26)

	frame.Name = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	frame.Name:SetPoint("LEFT", frame.Check, "RIGHT", 2, 0)
	frame.Name:SetJustifyH("LEFT")
	frame.Name:SetWordWrap(false)

	frame.Level = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	frame.Level:SetPoint("RIGHT", -6, 0)
	frame.Level:SetJustifyH("RIGHT")

	frame.Check:SetScript("OnClick", function(self)
		local row = frame.row
		local selected = ns.state.selected
		if row.kind == "group" then
			Model.SetMany(
				selected,
				row.activityIDs,
				Model.GroupState(row.activityIDs, selected) == "none"
			)
		else
			selected[row.activityID] = self:GetChecked() or nil
		end
		PlayCheckSound(self:GetChecked())
		panel:UpdateRows()
		panel:UpdateLevels()
		panel:UpdateButtons()
	end)

	frame.Expand:SetScript("OnClick", function()
		local row = frame.row
		ns.state.collapsed[row.groupID] = not row.collapsed
		panel:UpdateActivities()
	end)
end

local function UpdateActivityRow(frame)
	local row = frame.row
	local selected = ns.state.selected
	frame.Check:ClearAllPoints()

	if row.kind == "group" then
		frame.Expand:SetShown(row.canCollapse)
		frame.Expand:SetNormalTexture(
			row.collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
				or "Interface\\Buttons\\UI-MinusButton-Up"
		)
		frame.Check:SetPoint("LEFT", row.canCollapse and 20 or 4, 0)

		local groupState = Model.GroupState(row.activityIDs, selected)
		frame.Check:SetCheckedTexture(groupState == "some" and CHECK_PARTIAL or CHECK_TICK)
		frame.Check:SetChecked(groupState ~= "none")

		frame.Name:SetText(row.name)
		frame.Name:SetTextColor(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
		frame.Level:SetText("")
		return
	end

	frame.Expand:Hide()
	frame.Check:SetPoint("LEFT", row.indent and 20 or 4, 0)
	frame.Check:SetCheckedTexture(CHECK_TICK)
	frame.Check:SetChecked(selected[row.activityID] == true)

	local level = UnitLevel("player")
	local color = HIGHLIGHT_FONT_COLOR
	if row.maxLevel ~= 0 and row.maxLevel < level then
		color = GRAY_FONT_COLOR
	elseif row.minLevel ~= 0 and row.minLevel > level then
		color = RED_FONT_COLOR
	end
	frame.Name:SetText(row.name)
	frame.Name:SetTextColor(color.r, color.g, color.b)
	frame.Level:SetText(LevelText(row))
	frame.Level:SetTextColor(color.r, color.g, color.b)
end

local function CreateRoleButton(panel, role)
	local button = CreateFrame("Button", nil, panel)
	button:SetSize(40, 40)
	button:SetNormalTexture("Interface\\LFGFrame\\UI-LFG-ICON-ROLES")
	button:GetNormalTexture():SetTexCoord(GetTexCoordsForRole(role))
	button.role = role

	button.Check = CreateCheckButton(button, 24)
	button.Check:SetPoint("BOTTOMLEFT", -5, -5)

	local function Save(checkedByIcon)
		if checkedByIcon then
			button.Check:SetChecked(not button.Check:GetChecked())
		end
		PlayCheckSound(button.Check:GetChecked())
		if not panel:SaveRoles() then
			button.Check:SetChecked(not button.Check:GetChecked())
		end
	end
	button.Check:SetScript("OnClick", function()
		Save(false)
	end)
	button:SetScript("OnClick", function()
		Save(true)
	end)

	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(_G[role] or role)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

local function BorrowCommentBox(panel, height, bottom, width)
	local box = LFGListingComment
	if not box then
		return nil
	end
	if not panel.commentHome then
		panel.commentHome = box:GetParent()
		box.EditBox:HookScript("OnTextChanged", function()
			if panel:IsVisible() then
				panel:UpdateButtons()
			end
		end)
	end

	width = width or UI.WIDTH - 30
	box:SetParent(panel)
	box:ClearAllPoints()
	box:SetPoint("BOTTOM", -1, bottom)
	box:SetSize(width, height)
	box.EditBox:SetWidth(width - 18)
	box:Show()
	return box
end

local function ReturnCommentBox(panel)
	local box = LFGListingComment
	if not box or not panel.commentHome or box:GetParent() ~= panel then
		return
	end
	box.EditBox:ClearFocus()
	box:SetParent(panel.commentHome)
	box:ClearAllPoints()
	box:SetPoint("BOTTOM", 0, 19)
	box:SetSize(COMMENT_HOME_WIDTH, COMMENT_HOME_HEIGHT)
	box.EditBox:SetWidth(COMMENT_HOME_WIDTH - 18)
end

function UI.BuildCreate()
	local panel = UI.NewPanel("create")
	local state = ns.state

	panel.CategoryName = panel:CreateFontString(nil, "ARTWORK", "QuestFont_Huge")
	panel.CategoryName:SetPoint("TOP", 20, -32)
	panel.CategoryName:SetTextColor(1, 0.82, 0)

	panel.Inset = UI.CreateInset(panel, -LIST_TOP, CONTROLS_BASE_LIST + CONTROLS_HEIGHT)

	panel.FormInset = UI.CreateInset(panel, -LIST_TOP, 28)
	panel.FormInset:SetFrameLevel(panel:GetFrameLevel())
	panel.FormInset:Hide()
	panel.DetailsLabel = panel.FormInset:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.DetailsLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", FORM_EDGE, -(LIST_TOP + 14))
	panel.DetailsLabel:SetText(L("LFG_LIST_DETAILS", "Details"))
	panel.RoleLabel = panel.FormInset:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.RoleLabel:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", FORM_EDGE, 216)
	panel.RoleLabel:SetText(L("ROLE", "Role"))

	panel.PlaystyleDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
	panel.PlaystyleDropdown:SetWidth(COLUMN_WIDTH)
	panel.PlaystyleDropdown:SetDefaultText(L("GROUP_FINDER_FILTER_PLAYSTYLE", "Playstyle"))
	panel.PlaystyleDropdown:SetupMenu(function(_, root)
		local function IsSelected(value)
			return (state.playstyle or 0) == value
		end
		local function SetSelected(value)
			state.playstyle = Model.CleanPlaystyle(value)
		end
		for _, entry in ipairs(Model.PLAYSTYLES) do
			root:CreateRadio(Model.PlaystyleName(entry.value), IsSelected, SetSelected, entry.value)
		end
		root:CreateRadio(L("NONE", "None"), IsSelected, SetSelected, 0)
	end)

	panel.ScrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
	panel.ScrollBox:SetPoint("TOPLEFT", panel.Inset, "TOPLEFT", 3, -4)
	panel.ScrollBox:SetPoint("BOTTOMRIGHT", panel.Inset, "BOTTOMRIGHT", -22, 4)

	panel.ScrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
	panel.ScrollBar:SetPoint("TOPLEFT", panel.ScrollBox, "TOPRIGHT", 6, -2)
	panel.ScrollBar:SetPoint("BOTTOMLEFT", panel.ScrollBox, "BOTTOMRIGHT", 6, 2)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Frame", function(frame, row)
		if not frame.Check then
			CreateActivityRowWidgets(frame, panel)
		end
		frame.row = row
		UpdateActivityRow(frame)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(panel.ScrollBox, panel.ScrollBar, view)

	panel.RoleButtons = {}
	for index, role in ipairs(ROLES) do
		panel.RoleButtons[index] = CreateRoleButton(panel, role)
	end

	panel.GroupRoleDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
	panel.GroupRoleDropdown:SetWidth(COLUMN_WIDTH)
	panel.GroupRoleDropdown:SetDefaultText(L("ROLE", "Role"))
	panel.GroupRoleDropdown:SetupMenu(function(_, root)
		local function IsSelected(role)
			return UnitGroupRolesAssigned("player") == role
		end
		local function SetSelected(role)
			UnitSetRole("player", role)
		end
		for _, role in ipairs(ROLES) do
			root:CreateRadio(_G[role] or role, IsSelected, SetSelected, role)
		end
	end)

	panel.RolePollButton = UI.CreateButton(panel, L("ROLE_POLL", "Role Check"), COLUMN_WIDTH)
	panel.RolePollButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		InitiateRolePoll()
	end)

	panel.NewPlayerFriendly = CreateCheckButton(panel, 26)
	panel.NewPlayerFriendly.Icon = panel.NewPlayerFriendly:CreateTexture(nil, "ARTWORK")
	panel.NewPlayerFriendly.Icon:SetAtlas("newplayerchat-chaticon-newcomer")
	panel.NewPlayerFriendly.Icon:SetSize(20, 20)
	panel.NewPlayerFriendly.Icon:SetPoint("LEFT", panel.NewPlayerFriendly, "RIGHT", 2, 0)
	panel.NewPlayerFriendly.Label =
		panel.NewPlayerFriendly:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	panel.NewPlayerFriendly.Label:SetPoint("LEFT", panel.NewPlayerFriendly.Icon, "RIGHT", 4, 0)
	panel.NewPlayerFriendly.Label:SetWidth(120)
	panel.NewPlayerFriendly.Label:SetJustifyH("LEFT")
	panel.NewPlayerFriendly.Label:SetText(
		L("LFG_LIST_NEW_PLAYER_FRIENDLY_HEADER", "New Player Friendly")
	)
	panel.NewPlayerFriendly:SetScript("OnClick", function(self)
		PlayCheckSound(self:GetChecked())
	end)
	panel.NewPlayerFriendly:SetScript("OnEnter", function(self)
		local text = L("LFG_LIST_NEW_PLAYER_FRIENDLY_TOOLTIP", nil)
		if text then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(text, nil, nil, nil, nil, true)
			GameTooltip:Show()
		end
	end)
	panel.NewPlayerFriendly:SetScript("OnLeave", GameTooltip_Hide)

	panel.AutoAccept = CreateCheckButton(panel, 26)
	panel.AutoAccept.Label =
		panel.AutoAccept:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.AutoAccept.Label:SetPoint("LEFT", panel.AutoAccept, "RIGHT", 2, 0)
	panel.AutoAccept.Label:SetJustifyH("LEFT")
	panel.AutoAccept.Label:SetText(L("LFG_LIST_AUTO_ACCEPT", "Auto Accept"))
	panel.AutoAccept:SetScript("OnClick", function(self)
		PlayCheckSound(self:GetChecked())
		ns.Options.Set("autoAcceptSignUps", self:GetChecked() and true or false)
	end)
	panel.AutoAccept:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(L("LFG_LIST_AUTO_ACCEPT", "Auto Accept"), 1, 1, 1)
		GameTooltip:AddLine(
			L(
				"LFGMODERN_AUTO_ACCEPT_SIGN_UPS_TIP",
				"Players who sign up with LFGModern are invited at once, while the group has room. Whispers still wait for you.\n\n"
					.. "Unticks itself when the listing comes down."
			),
			nil,
			nil,
			nil,
			true
		)
		GameTooltip:Show()
	end)
	panel.AutoAccept:SetScript("OnLeave", GameTooltip_Hide)

	local function CreateLevelBox(optionKey)
		local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
		box:SetSize(26, 20)
		box:SetAutoFocus(false)
		box:SetNumeric(true)
		box:SetMaxLetters(2)
		box:SetJustifyH("CENTER")
		box:SetScript("OnEscapePressed", function(self)
			self:ClearFocus()
		end)
		box:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
		end)
		box:SetScript("OnTextChanged", function(self, userInput)
			if userInput then
				ns.Options.Set(optionKey, tonumber(self:GetText()) or 0)
			end
		end)
		box:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(L("LFGMODERN_AUTO_ACCEPT_LEVELS", "Auto Accept levels"), 1, 1, 1)
			GameTooltip:AddLine(
				L(
					"LFGMODERN_AUTO_ACCEPT_LEVELS_TIP",
					"Auto Accept only invites players between these levels. Anyone else who signs up waits for you to invite or decline.\n\n"
						.. "Empty is no limit. While Auto Accept is ticked, players with LFGModern see this range on your listing."
				),
				nil,
				nil,
				nil,
				true
			)
			GameTooltip:Show()
		end)
		box:SetScript("OnLeave", GameTooltip_Hide)
		return box
	end

	panel.MaxLevel = CreateLevelBox("autoAcceptMaxLevel")
	panel.MinLevel = CreateLevelBox("autoAcceptMinLevel")
	panel.MinLevel:SetPoint("RIGHT", panel.MaxLevel, "LEFT", -16, 0)
	panel.LevelDash = panel.MinLevel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.LevelDash:SetPoint("LEFT", panel.MinLevel, "RIGHT", 3, 0)
	panel.LevelDash:SetText("-")
	panel.LevelLabel = panel.MinLevel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.LevelLabel:SetPoint("RIGHT", panel.MinLevel, "LEFT", -10, 0)
	panel.LevelLabel:SetText(L("LFGMODERN_LEVEL_SHORT", "Lvl"))

	local function Place(widget, point, x, y)
		widget:ClearAllPoints()
		widget:SetPoint(point, x, y)
	end

	function panel:LayoutForm()
		local width = UI.WIDTH - 2 * FORM_EDGE
		self.PlaystyleDropdown:SetWidth(width)
		Place(self.PlaystyleDropdown, "BOTTOMLEFT", FORM_EDGE, 246)
		for index, button in ipairs(self.RoleButtons) do
			Place(button, "BOTTOMLEFT", FORM_EDGE + 4 + (index - 1) * 56, 168)
		end
		self.GroupRoleDropdown:SetWidth(COLUMN_WIDTH)
		Place(self.GroupRoleDropdown, "BOTTOMLEFT", FORM_EDGE, 180)
		self.RolePollButton:SetWidth(width - COLUMN_WIDTH - 8)
		Place(self.RolePollButton, "BOTTOMLEFT", FORM_EDGE + COLUMN_WIDTH + 8, 181)
		Place(self.AutoAccept, "BOTTOMLEFT", FORM_EDGE - 2, 122)
		Place(self.MaxLevel, "BOTTOMRIGHT", -FORM_EDGE, 125)
		Place(self.NewPlayerFriendly, "BOTTOMLEFT", FORM_EDGE - 2, 88)
	end

	function panel:Layout(base)
		self.PlaystyleDropdown:SetWidth(COLUMN_WIDTH)
		self.GroupRoleDropdown:SetWidth(COLUMN_WIDTH)
		self.RolePollButton:SetWidth(COLUMN_WIDTH)
		Place(self.PlaystyleDropdown, "BOTTOMLEFT", EDGE_LEFT, base + 58)
		Place(self.AutoAccept, "BOTTOMLEFT", COLUMN_RIGHT, base + 57)
		Place(self.MaxLevel, "BOTTOMRIGHT", -EDGE_RIGHT, base + 60)
		for index, button in ipairs(self.RoleButtons) do
			Place(button, "BOTTOMLEFT", EDGE_LEFT + 4 + (index - 1) * 56, base + 7)
		end
		Place(self.GroupRoleDropdown, "BOTTOMLEFT", EDGE_LEFT, base + 28)
		Place(self.RolePollButton, "BOTTOMLEFT", EDGE_LEFT, base + 2)
		Place(self.NewPlayerFriendly, "BOTTOMLEFT", COLUMN_RIGHT, base + 14)
	end

	panel.BackButton = UI.CreateButton(panel, L("BACK", "Back"), 110)
	panel.BackButton:SetPoint("BOTTOMLEFT", 6, 4)
	panel.BackButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		UI.ShowPanel((state.questID or state.createFromSearch) and "search" or "category")
	end)

	panel.PostButton = UI.CreateButton(panel, "", 130)
	panel.PostButton:SetPoint("BOTTOMRIGHT", -8, 4)
	panel.PostButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		panel:SaveRoles()
		if
			Model.Submit(
				state.selected,
				panel.NewPlayerFriendly:GetChecked(),
				state.questID,
				state.playstyle
			)
		then
			state.submitted = true
		end
	end)

	panel.UnlistButton = UI.CreateButton(panel, L("LFG_LIST_UNLIST", "Unlist"), 110)
	panel.UnlistButton:SetPoint("RIGHT", panel.PostButton, "LEFT", -4, 0)
	panel.UnlistButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if C_LFGList.HasActiveEntryInfo() then
			state.submitted = true
			C_LFGList.RemoveListing()
		end
	end)

	function panel:SaveRoles()
		if IsInGroup(LE_PARTY_CATEGORY_HOME) then
			return true
		end
		local roles = {}
		for _, button in ipairs(self.RoleButtons) do
			roles[ROLE_KEY[button.role]] = button.Check:GetChecked() and true or false
		end
		return C_LFGListRoles.SetRoles(roles)
	end

	function panel:LoadRoles()
		local roles = C_LFGList.HasActiveEntryInfo() and C_LFGListRoles.GetRoles()
			or C_LFGListRoles.GetSavedRoles()
		local solo = not IsInGroup(LE_PARTY_CATEGORY_HOME)
		for _, button in ipairs(self.RoleButtons) do
			button.Check:SetChecked(roles and roles[ROLE_KEY[button.role]] or false)
			button:SetShown(solo)
		end

		self.GroupRoleDropdown:SetShown(not solo)
		self.RolePollButton:SetShown(not solo)
		if not solo then
			self.GroupRoleDropdown:GenerateMenu()
			self.RolePollButton:SetEnabled(
				UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
			)
		end
	end

	function panel:GetComment()
		local box = LFGListingComment
		return box and box.EditBox:GetText() or ""
	end

	function panel:UpdateRows()
		self.ScrollBox:ForEachFrame(UpdateActivityRow)
	end

	function panel:UpdateLevels()
		local activityIDs = {}
		for activityID in pairs(state.selected or {}) do
			activityIDs[#activityIDs + 1] = activityID
		end
		local min, max = Model.AutoAcceptLevels(
			activityIDs,
			ns.Options.Get("autoAcceptMinLevel"),
			ns.Options.Get("autoAcceptMaxLevel")
		)
		self.MinLevel:SetText(min > 0 and tostring(min) or "")
		self.MaxLevel:SetText(max > 0 and tostring(max) or "")
	end

	function panel:UpdateActivities()
		local rows = self.autoChoose and {}
			or Model.GetActivityRows(state.categoryID, state.collapsed)
		self.ScrollBox:SetDataProvider(
			CreateDataProvider(rows),
			ScrollBoxConstants.RetainScrollPosition
		)
	end

	function panel:UpdateButtons()
		local hasEntry = C_LFGList.HasActiveEntryInfo()
		local ok, reason = Model.CanList(state.selected, self:GetComment(), self.autoChoose)

		if hasEntry then
			self.PostButton:SetText(L("LFG_POST_GROUP_UPDATE", "Update"))
		elseif IsInGroup(LE_PARTY_CATEGORY_HOME) then
			self.PostButton:SetText(L("LFG_POST_GROUP_PARTY", "List Group"))
		else
			self.PostButton:SetText(L("LFG_POST_GROUP_SOLO", "List Self"))
		end
		self.PostButton:SetEnabled(ok)
		UI.SetButtonReason(self.PostButton, reason)

		self.UnlistButton:SetShown(hasEntry)
		self.UnlistButton:SetEnabled(Model.CanEdit())
		self.NewPlayerFriendly:SetEnabled(Model.CanEdit())
		self.PlaystyleDropdown:SetEnabled(Model.CanEdit())
	end

	function panel:Refresh()
		local info = C_LFGList.GetLfgCategoryInfo(state.categoryID)
		if not info then
			UI.ShowPanel("category")
			return
		end
		self.CategoryName:SetText(state.questID and ns.Quest.Title(state.questID) or info.name)

		self.autoChoose = info.autoChooseActivity and true or false
		self.Inset:SetShown(not self.autoChoose)
		self.ScrollBox:SetShown(not self.autoChoose)
		self.ScrollBar:SetShown(not self.autoChoose)

		local box
		self.FormInset:SetShown(self.autoChoose)
		if self.autoChoose then
			self:LayoutForm()
			box = BorrowCommentBox(self, 120, 288, UI.WIDTH - 2 * FORM_EDGE)
		else
			self:Layout(CONTROLS_BASE_LIST)
			box = BorrowCommentBox(self, 47, 36)
		end
		if box then
			local authenticated = C_LFGList.IsPlayerAuthenticatedForLFG(state.categoryID)
			local prompt = self.autoChoose and L("DESCRIPTION_OF_YOUR_GROUP_MANDATORY", "")
				or L("DESCRIPTION_OF_YOUR_GROUP", "")
			if box.EditBox.Instructions then
				box.EditBox.Instructions:SetText(
					authenticated and prompt or L("LFG_AUTHENTICATOR_DESCRIPTION_BOX", prompt)
				)
			end
			box.EditBox:SetEnabled(authenticated)
		end

		local entry = C_LFGList.GetActiveEntryInfo()
		if not entry then
			for _, key in ipairs({ "autoAcceptMinLevel", "autoAcceptMaxLevel" }) do
				if ns.Options.Get(key) ~= nil then
					ns.Options.Set(key, nil)
				end
			end
		end
		self.NewPlayerFriendly:SetChecked(entry and entry.newPlayerFriendly or false)
		self.AutoAccept:SetChecked(ns.Options.Get("autoAcceptSignUps") == true)

		self.PlaystyleDropdown:GenerateMenu()

		self:LoadRoles()
		self:UpdateActivities()
		self:UpdateLevels()
		self:UpdateButtons()
	end

	function panel:OnEvent(event)
		if event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
			self:LoadRoles()
			self:UpdateButtons()
		elseif event == "LFG_LIST_ROLE_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" then
			self:LoadRoles()
		elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
			self:UpdateButtons()
		elseif event == "LFG_LIST_AVAILABILITY_UPDATE" then
			self:UpdateActivities()
		end
	end

	panel:SetScript("OnHide", function(self)
		ReturnCommentBox(self)
	end)
end
