-- First screen: the big category buttons with "Start a Group" and "Find a Group"
-- underneath, as on retail's Premade Groups tab.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Model = ns.Model

-- Texture coordinates of the glow strips in retail's category button art.
local GLOW_TEXTURE = "Interface\\PVPFrame\\PvPMegaQueue"
local GLOW_SELECTED = { 0.00195313, 0.63867188, 0.76953125, 0.83007813 }
local GLOW_HIGHLIGHT = { 0.00195313, 0.63867188, 0.70703125, 0.76757813 }

local function CreateCategoryButton(panel)
	local button = CreateFrame("Button", nil, panel)
	-- Sizes are the ones Forever's own category button uses. On this client the
	-- picture and its frame are different native sizes, so both are stretched to
	-- the button instead of drawn at their own size.
	button:SetSize(380, 60)

	button.Icon = button:CreateTexture(nil, "BACKGROUND")
	button.Icon:SetPoint("TOPLEFT", 5, -8)
	button.Icon:SetPoint("BOTTOMRIGHT", -5, 5)

	button.Cover = button:CreateTexture(nil, "ARTWORK")
	button.Cover:SetAtlas("groupfinder-button-cover")
	button.Cover:SetAllPoints()

	button.SelectedTexture = button:CreateTexture(nil, "OVERLAY")
	button.SelectedTexture:SetTexture(GLOW_TEXTURE)
	button.SelectedTexture:SetTexCoord(unpack(GLOW_SELECTED))
	button.SelectedTexture:SetBlendMode("ADD")
	button.SelectedTexture:SetSize(366, 48)
	button.SelectedTexture:SetPoint("CENTER")
	button.SelectedTexture:Hide()

	button:SetHighlightTexture(GLOW_TEXTURE, "ADD")
	local highlight = button:GetHighlightTexture()
	highlight:ClearAllPoints()
	highlight:SetSize(366, 48)
	highlight:SetPoint("CENTER")
	highlight:SetTexCoord(unpack(GLOW_HIGHLIGHT))

	button.Label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	button.Label:SetPoint("LEFT", 20, 0)
	button.Label:SetJustifyH("LEFT")

	button:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		ns.state.categoryID = self.categoryID
		panel:Refresh()
	end)
	return button
end

function UI.BuildCategory()
	local panel = UI.NewPanel("category")
	local state = ns.state

	panel.Label = panel:CreateFontString(nil, "ARTWORK", "QuestFont_Huge")
	panel.Label:SetPoint("TOP", 20, -32)
	panel.Label:SetTextColor(1, 0.82, 0)
	panel.Label:SetShadowOffset(1, -1)
	panel.Label:SetShadowColor(0, 0, 0)
	panel.Label:SetText(L("LFGLIST_NAME", "Premade Groups"))

	panel.Inset = UI.CreateInset(panel, -60, 28)

	panel.CategoryButtons = {}

	-- The stock finder's "ignore suggested level" setting. It decides which
	-- categories are listed here at all (Raids is hidden until you are high
	-- enough for one), so it has to be reachable from this screen.
	local ignoreLevelText = L("LFG_LIST_IGNORE_SUGGESTED_LEVEL", "Ignore suggested level")
	panel.IgnoreLevel = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	panel.IgnoreLevel:SetSize(24, 24)
	panel.IgnoreLevel:SetPoint("BOTTOMLEFT", panel.Inset, "BOTTOMLEFT", 10, 8)
	panel.IgnoreLevel:SetHitRectInsets(0, -150, 0, 0)
	panel.IgnoreLevel.Label = panel.IgnoreLevel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	panel.IgnoreLevel.Label:SetPoint("LEFT", panel.IgnoreLevel, "RIGHT", 2, 0)
	panel.IgnoreLevel.Label:SetText(ignoreLevelText)
	panel.IgnoreLevel:SetScript("OnClick", function(self)
		local checked = self:GetChecked() and true or false
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		Model.SetIgnoreSuggestedLevel(checked)
		panel:Refresh()
	end)

	panel.StartGroupButton = UI.CreateButton(panel, L("START_A_GROUP", "Start a Group"))
	panel.StartGroupButton:SetPoint("BOTTOMLEFT", 6, 4)
	-- Opens the create screen: on the current listing if there is one, to edit it,
	-- otherwise on a fresh one for the highlighted category.
	function UI.StartOrEditGroup()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		-- With a listing up this edits it, whatever category is highlighted.
		if C_LFGList.HasActiveEntryInfo() then
			state.categoryID = Model.GetActiveCategory() or state.categoryID
			C_LFGList.CopyActiveEntryInfoToCreationFields()
			state.playstyle = Model.GetActivePlaystyle()
		else
			C_LFGList.ClearCreationTextFields()
		end
		state.selected = Model.InitialSelection(state.categoryID)
		state.questID = nil
		state.createFromSearch = false
		UI.ShowPanel("create")
	end
	panel.StartGroupButton:SetScript("OnClick", UI.StartOrEditGroup)

	panel.FindGroupButton = UI.CreateButton(panel, L("LFG_LIST_FIND_A_GROUP", "Find a Group"))
	panel.FindGroupButton:SetPoint("BOTTOMRIGHT", -8, 4)
	panel.FindGroupButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		state.filter = {}
		state.questID = nil
		UI.StartSearch()
		UI.ShowPanel("search")
	end)

	function panel:Refresh()
		local categories = Model.GetCategories()
		local hasEntry = C_LFGList.HasActiveEntryInfo()
		self.IgnoreLevel:SetChecked(Model.IgnoresSuggestedLevel())

		-- Keep the highlight on something that is still on offer. With a listing
		-- up, start on its category.
		local stillThere = false
		for _, category in ipairs(categories) do
			stillThere = stillThere or category.id == state.categoryID
		end
		if not stillThere then
			state.categoryID = hasEntry and Model.GetActiveCategory() or nil
		end

		for index, category in ipairs(categories) do
			local button = self.CategoryButtons[index]
			if not button then
				button = CreateCategoryButton(self)
				if index == 1 then
					button:SetPoint("TOP", self.Inset, "TOP", 0, -14)
				else
					button:SetPoint("TOP", self.CategoryButtons[index - 1], "BOTTOM", 0, -8)
				end
				self.CategoryButtons[index] = button
			end
			button.categoryID = category.id
			button.Label:SetText(category.name)
			button.Icon:SetAtlas(category.atlas)
			button.SelectedTexture:SetShown(category.id == state.categoryID)
			button:Show()
		end
		for index = #categories + 1, #self.CategoryButtons do
			self.CategoryButtons[index]:Hide()
		end

		local picked = state.categoryID ~= nil
		self.FindGroupButton:SetEnabled(picked)

		-- Only the leader of a group may list it; say so rather than just greying out.
		local canEdit = Model.CanEdit()
		self.StartGroupButton:SetEnabled(canEdit and (picked or hasEntry))
		self.StartGroupButton:SetText(hasEntry and L("LFG_LIST_EDIT", "Edit") or L("START_A_GROUP", "Start a Group"))
		local leaderOnly = hasEntry and L("LFG_LIST_ONLY_LEADER_UPDATE", "") or L("LFG_LIST_ONLY_LEADER_CREATE", "")
		UI.SetButtonReason(self.StartGroupButton, not canEdit and leaderOnly or nil)
	end

	function panel:OnEvent(event)
		if event == "LFG_LIST_AVAILABILITY_UPDATE" or event == "LFG_LIST_ACTIVE_ENTRY_UPDATE"
			or event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
			self:Refresh()
		end
	end
end
