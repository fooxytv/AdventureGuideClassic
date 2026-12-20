-- The Who tab: search for players by name, zone, class or level, as "/who" does,
-- and whisper or invite from the list. The stock finder has this on its third
-- side tab; this is the same thing in our window.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Who = ns.Who
local Requests = ns.Requests

local ROW_HEIGHT = 20

local function SendTell(name)
	if name and name ~= "" then
		ChatFrameUtil.SendTell(name)
	end
end

local function Invite(name)
	if name and name ~= "" and Requests.CanInvite() then
		C_PartyInfo.InviteUnit(name)
	end
end

-- Right-click: the game's own player menu (whisper, invite, add friend, ignore)
-- when this client has it, otherwise the two things that matter here.
local function ShowPlayerMenu(row)
	local name = row.playerName
	if not name then
		return
	end
	if FriendsFrame_ShowDropdown then
		FriendsFrame_ShowDropdown(name, 1)
	elseif MenuUtil then
		MenuUtil.CreateContextMenu(row, function(_, root)
			root:CreateTitle(name)
			root:CreateButton(L("SEND_MESSAGE", "Send Message"), function() SendTell(name) end)
			local invite = root:CreateButton(L("GROUP_INVITE", "Group Invite"), function() Invite(name) end)
			invite:SetEnabled(Requests.CanInvite())
		end)
	end
end

local function CreateRowWidgets(row, panel)
	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	row.Name:SetPoint("LEFT", 8, 0)
	row.Name:SetWidth(112)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)

	row.Level = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Level:SetPoint("LEFT", 124, 0)
	row.Level:SetWidth(24)
	row.Level:SetJustifyH("CENTER")

	row.Class = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Class:SetPoint("LEFT", 154, 0)
	row.Class:SetWidth(76)
	row.Class:SetJustifyH("LEFT")
	row.Class:SetWordWrap(false)

	row.Zone = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Zone:SetPoint("LEFT", 234, 0)
	row.Zone:SetPoint("RIGHT", -4, 0)
	row.Zone:SetJustifyH("LEFT")
	row.Zone:SetWordWrap(false)

	row.Selected = row:CreateTexture(nil, "BACKGROUND")
	row.Selected:SetAllPoints()
	row.Selected:SetColorTexture(1, 0.82, 0, 0.15)
	row.Selected:Hide()

	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		panel.selected = self.playerName
		panel:UpdateRows()
		if button == "RightButton" then
			ShowPlayerMenu(self)
		end
	end)

	-- The guild does not fit on the row.
	row:SetScript("OnEnter", function(self)
		local player = self.player
		if not player then
			return
		end
		local color = player.classFile and RAID_CLASS_COLORS[player.classFile] or HIGHLIGHT_FONT_COLOR
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(player.name, color.r, color.g, color.b)
		GameTooltip:AddLine(L("UNIT_LEVEL_TEMPLATE", "Level %d"):format(player.level or 0) .. " " .. player.race .. " " .. player.class, 1, 1, 1)
		if player.guild ~= "" then
			GameTooltip:AddLine("<" .. player.guild .. ">", 1, 1, 1)
		end
		if player.area ~= "" then
			GameTooltip:AddLine(player.area, 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function UpdateRow(row, panel)
	local player = row.player
	local color = player.classFile and RAID_CLASS_COLORS[player.classFile] or HIGHLIGHT_FONT_COLOR
	row.Name:SetText(player.name)
	row.Level:SetText(player.level)
	row.Class:SetText(player.class)
	row.Class:SetTextColor(color.r, color.g, color.b)
	row.Zone:SetText(player.area)
	row.Selected:SetShown(panel.selected == player.name)
end

function UI.BuildWho()
	local panel = UI.NewPanel("who")

	panel.Heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	panel.Heading:SetPoint("TOPLEFT", 66, -28)
	panel.Heading:SetJustifyH("LEFT")
	panel.Heading:SetText(L("WHO_LIST", "Who List"))

	local function Search()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		panel.selected = nil
		Who.Search(panel.SearchBox:GetText())
		panel.SearchBox:ClearFocus()
	end

	-- Name, zone, class or level range, exactly as typed after "/who".
	panel.SearchBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
	panel.SearchBox:SetSize(250, 20)
	panel.SearchBox:SetPoint("TOPLEFT", 72, -50)
	panel.SearchBox:SetAutoFocus(false)
	panel.SearchBox:SetScript("OnEnterPressed", Search)
	panel.SearchBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

	panel.SearchButton = UI.CreateButton(panel, L("SEARCH", "Search"), 90)
	panel.SearchButton:SetPoint("LEFT", panel.SearchBox, "RIGHT", 8, 0)
	panel.SearchButton:SetScript("OnClick", Search)

	panel.Inset = UI.CreateInset(panel, -78, 28)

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
		row.player = data.player
		row.playerName = data.player.name
		UpdateRow(row, panel)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(panel.ScrollBox, panel.ScrollBar, view)

	panel.Status = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	panel.Status:SetPoint("CENTER", panel.Inset)
	panel.Status:SetWidth(280)

	-- "12 Players Total", as on the stock list.
	panel.Totals = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	panel.Totals:SetPoint("BOTTOMLEFT", 12, 9)
	panel.Totals:SetJustifyH("LEFT")

	panel.InviteButton = UI.CreateButton(panel, L("GROUP_INVITE", "Group Invite"), 110)
	panel.InviteButton:SetPoint("BOTTOMRIGHT", -8, 4)
	panel.InviteButton:SetScript("OnClick", function()
		Invite(panel.selected)
	end)

	panel.MessageButton = UI.CreateButton(panel, L("SEND_MESSAGE", "Send Message"), 120)
	panel.MessageButton:SetPoint("RIGHT", panel.InviteButton, "LEFT", -4, 0)
	panel.MessageButton:SetScript("OnClick", function()
		SendTell(panel.selected)
	end)

	function panel:UpdateButtons()
		self.MessageButton:SetEnabled(self.selected ~= nil)
		self.InviteButton:SetEnabled(self.selected ~= nil and Requests.CanInvite())
	end

	function panel:UpdateRows()
		self.ScrollBox:ForEachFrame(function(row)
			UpdateRow(row, self)
		end)
		self:UpdateButtons()
	end

	function panel:UpdateResults()
		local results, total = Who.Results()
		local elements, stillThere = {}, false
		for index, player in ipairs(results) do
			elements[index] = { player = player }
			stillThere = stillThere or player.name == self.selected
		end
		if not stillThere then
			self.selected = nil
		end
		self.ScrollBox:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.RetainScrollPosition)

		local totals = L("WHO_FRAME_TOTAL_TEMPLATE", "%d Players Total"):format(total)
		if total > Who.MAX_SHOWN then
			totals = totals .. "  " .. L("WHO_FRAME_SHOWN_TEMPLATE", "(%d shown)"):format(Who.MAX_SHOWN)
		end
		self.Totals:SetText(self.searched and totals or "")
		self.Status:SetText(self.searched and #elements == 0 and L("LFG_LIST_NO_RESULTS_FOUND", "No results found.") or "")
		self:UpdateButtons()
	end

	function panel:Refresh()
		self:UpdateResults()
	end

	-- While this tab is up, who results come here and not to the chat window.
	panel:SetScript("OnShow", function()
		Who.SetListening(true)
	end)
	panel:SetScript("OnHide", function()
		Who.SetListening(false)
	end)

	function panel:OnEvent(event)
		if event == "WHO_LIST_UPDATE" then
			self.searched = true
			self:UpdateResults()
		elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
			self:UpdateButtons()
		end
	end
end
