--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("Settings")
local components
local settingsPanel
local SETTINGS_LEFT_PADDING = 16
local SETTINGS_ROW_HEIGHT = 36
local SETTINGS_CHECKBOX_WIDTH = 300

local function SetSliderLabel(slider, suffix, text)
	local name = slider:GetName()
	local byGlobal = name and _G[name .. suffix]
	local byKey = slider[suffix]
	if byGlobal then byGlobal:SetText(text) end
	if byKey and byKey ~= byGlobal then byKey:SetText(text) end
end

local function CreateOptionsSlider(parent, name, label, description, rowIndex, minValue, maxValue, step, getValue, setValue)
	local SLIDER_ROW_HEIGHT = 56
	local row = CreateFrame("Frame", "AGCSettings" .. name .. "Row", parent)
	row:SetSize(360, SLIDER_ROW_HEIGHT)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -rowIndex * SLIDER_ROW_HEIGHT)
	local labelText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	labelText:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	labelText:SetText(label)
	local valueText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	valueText:SetPoint("LEFT", labelText, "RIGHT", 8, 0)
	local slider = CreateFrame("Slider", "AGCSettings" .. name .. "Slider", row, "OptionsSliderTemplate")
	slider:SetPoint("TOPLEFT", labelText, "BOTTOMLEFT", 0, -8)
	slider:SetWidth(220)
	slider:SetMinMaxValues(minValue, maxValue)
	slider:SetValueStep(step)
	slider:SetObeyStepOnDrag(true)
	SetSliderLabel(slider, "Low", tostring(minValue))
	SetSliderLabel(slider, "High", tostring(maxValue))
	SetSliderLabel(slider, "Text", "")
	local descText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	descText:SetPoint("LEFT", slider, "RIGHT", 12, 0)
	descText:SetText(description)
	descText:SetTextColor(0.6, 0.6, 0.6)
	descText:SetJustifyH("LEFT")
	local function Refresh()
		local v = getValue()
		slider:SetValue(v)
		valueText:SetText(string.format("%.2fx", v))
	end
	slider:SetScript("OnValueChanged", function(self, value)
		valueText:SetText(string.format("%.2fx", value))
		setValue(value)
	end)
	Refresh()
	row.slider = slider
	row.Refresh = Refresh
	return row
end

local function CreateToastPositionRow(parent, name, label, toastType, rowIndex)
	local ROW_HEIGHT = 60
	local row = CreateFrame("Frame", "AGCSettings" .. name .. "PositionRow", parent)
	row:SetSize(500, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -rowIndex * ROW_HEIGHT)
	local labelText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	labelText:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	labelText:SetText(label)
	local valueText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	valueText:SetPoint("LEFT", labelText, "RIGHT", 8, 0)
	local scaleMin, scaleMax = SettingsService.GetScaleBounds()
	local slider = CreateFrame("Slider", "AGCSettings" .. name .. "ScaleSlider", row, "OptionsSliderTemplate")
	slider:SetPoint("TOPLEFT", labelText, "BOTTOMLEFT", 0, -10)
	slider:SetWidth(180)
	slider:SetMinMaxValues(scaleMin, scaleMax)
	slider:SetValueStep(0.05)
	slider:SetObeyStepOnDrag(true)
	SetSliderLabel(slider, "Low", tostring(scaleMin))
	SetSliderLabel(slider, "High", tostring(scaleMax))
	SetSliderLabel(slider, "Text", "")
	local unlockBtn = CreateFrame("Button", "AGCSettings" .. name .. "UnlockBtn", row, "UIPanelButtonTemplate")
	unlockBtn:SetSize(120, 22)
	unlockBtn:SetPoint("LEFT", slider, "RIGHT", 16, 0)
	local resetBtn = CreateFrame("Button", "AGCSettings" .. name .. "ResetBtn", row, "UIPanelButtonTemplate")
	resetBtn:SetSize(70, 22)
	resetBtn:SetPoint("LEFT", unlockBtn, "RIGHT", 4, 0)
	resetBtn:SetText("Reset")
	local function RefreshUnlockText()
		if AdventureGuideClassicEventToastManager:IsPreviewing(toastType) then
			unlockBtn:SetText("Lock Position")
		else
			unlockBtn:SetText("Unlock Position")
		end
	end
	local function Refresh()
		local v = SettingsService.GetToastScale(toastType)
		slider:SetValue(v)
		valueText:SetText(string.format("%.2fx", v))
		RefreshUnlockText()
	end
	slider:SetScript("OnValueChanged", function(self, value)
		valueText:SetText(string.format("%.2fx", value))
		SettingsService.SetToastScale(toastType, value)
	end)
	unlockBtn:SetScript("OnClick", function(self)
		local mgr = AdventureGuideClassicEventToastManager
		if mgr:IsPreviewing(toastType) then
			mgr:StopPreview()
		else
			if mgr:IsPreviewing() then mgr:StopPreview() end
			mgr:StartPreview(toastType)
		end
		RefreshUnlockText()
	end)
	resetBtn:SetScript("OnClick", function()
		SettingsService.ResetToastPosition(toastType)
		if AdventureGuideClassicEventToastManager:IsPreviewing(toastType) then
			AdventureGuideClassicEventToastManager:StopPreview()
			AdventureGuideClassicEventToastManager:StartPreview(toastType)
			RefreshUnlockText()
		end
	end)
	Refresh()
	row.slider = slider
	row.unlockBtn = unlockBtn
	row.resetBtn = resetBtn
	row.toastType = toastType
	row.Refresh = Refresh
	return row
end

--[[
	`rowIndex` counts 36px rows from the top of the container, which only places a
	row correctly where every row above it is also a checkbox. A slider row is
	56px, so pass `anchorBelow` to sit under one instead of guessing a fractional
	index.
]]
local function CreateOptionsCheckbox(parent, name, label, description, rowIndex, getValue, setValue, anchorBelow)
	local row = CreateFrame("Frame", "AGCSettings" .. name .. "Row", parent)
	row:SetSize(SETTINGS_CHECKBOX_WIDTH, SETTINGS_ROW_HEIGHT)
	if (anchorBelow) then
		row:SetPoint("TOPLEFT", anchorBelow, "BOTTOMLEFT", SETTINGS_LEFT_PADDING, 0)
	else
		row:SetPoint("TOPLEFT", parent, "TOPLEFT", SETTINGS_LEFT_PADDING, -rowIndex * SETTINGS_ROW_HEIGHT)
	end

	local labelText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	labelText:SetPoint("LEFT", row, "LEFT", 0, 4)
	labelText:SetText(label)

	local checkbox = CreateFrame("CheckButton", "AGCSettings" .. name .. "Checkbox", row, "InterfaceOptionsCheckButtonTemplate")
	checkbox:SetPoint("LEFT", labelText, "RIGHT", 8, 0)

	local templateText = _G[checkbox:GetName() .. "Text"]
	if templateText then
		templateText:SetText("")
	end

	local descText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	descText:SetPoint("TOPLEFT", labelText, "BOTTOMLEFT", 0, -2)
	descText:SetText(description)
	descText:SetTextColor(0.6, 0.6, 0.6)
	descText:SetJustifyH("LEFT")
	checkbox:SetChecked(getValue())
	checkbox:SetScript("OnClick", function(self)
		local checked = self:GetChecked()
		setValue(checked)
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	end)
	row.checkbox = checkbox
	row.label = labelText
	row.description = descText
	row.getValue = getValue
	row.setValue = setValue

	--[[
		Greys the row out where the setting cannot apply, rather than leaving a live
		checkbox that does nothing.
	]]
	function row.SetAvailable(available, reason)
		if available then
			checkbox:Enable()
			labelText:SetTextColor(1, 0.82, 0)
			return
		end
		checkbox:Disable()
		labelText:SetTextColor(0.5, 0.5, 0.5)
		if reason then descText:SetText(reason) end
	end

	return row
end

function component.Init(components_)
	if settingsPanel then return end
	components = components_

	settingsPanel = CreateFrame("Frame", "AdventureGuideClassicSettings", UIParent)
	settingsPanel.name = "Adventure Guide Classic"

	--[[
		The rows outgrew the height Blizzard gives a canvas category, so they live in
		a scroll frame and everything below is parented to `content`. Its height is
		measured in OnShow, once the frames have real coordinates -- a fixed number
		would need editing every time a section is added.
	]]
	local scroll = CreateFrame("ScrollFrame", "AGCSettingsScroll", settingsPanel)
	scroll:SetPoint("TOPLEFT")
	scroll:SetPoint("BOTTOMRIGHT", -8, 4)
	scroll.scrollBarX = -8
	scroll.scrollBarTopY = -6
	scroll.scrollBarBottomY = 6
	scroll.scrollBarTemplate = "MinimalScrollBar"
	local content = CreateFrame("Frame", nil, scroll)
	content:SetPoint("TOPLEFT")
	content:SetSize(560, 600)
	scroll:SetScrollChild(content)
	ScrollFrame_OnLoad(scroll)
	settingsPanel.scrollContent = content

	local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Adventure Guide Classic")

	local version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "Unknown"
	local subtitle = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetText("Version: " .. version)
	subtitle:SetTextColor(0.6, 0.6, 0.6)

	local toastHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	toastHeader:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -24)
	toastHeader:SetText("Toast Notifications")
	toastHeader:SetTextColor(1, 0.82, 0)

	local toastDesc = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	toastDesc:SetPoint("TOPLEFT", toastHeader, "BOTTOMLEFT", 0, -4)
	toastDesc:SetText("Configure which on-screen notifications are displayed.")
	toastDesc:SetTextColor(0.6, 0.6, 0.6)

	local toastContainer = CreateFrame("Frame", "AGCSettingsToastContainer", content)
	toastContainer:SetPoint("TOPLEFT", toastDesc, "BOTTOMLEFT", 0, -8)
	toastContainer:SetSize(400, 222)

	settingsPanel.levelUpRow = CreateOptionsCheckbox(
		toastContainer,
		"LevelUp",
		"Level Up Toast",
		"Show a notification when your character levels up",
		0,
		function() return SettingsService.GetToastEnabled("LevelUp") end,
		function(val) SettingsService.SetToastEnabled("LevelUp", val) end
	)

	settingsPanel.levelUpSpellsRow = CreateOptionsCheckbox(
		toastContainer,
		"LevelUpSpells",
		"Show Learnable Spells",
		"On level up, also show the abilities you can now train (Classic Era only)",
		1,
		function() return SettingsService.GetLevelUpSpellsEnabled() end,
		function(val) SettingsService.SetLevelUpSpellsEnabled(val) end
	)

	--[[
		The spell rows are authored against vanilla's training levels, so the setting
		is inert anywhere but Era and SoD.
	]]
	settingsPanel.levelUpSpellsRow.SetAvailable(Compat.isEraClient,
		Compat.isForever
			and "Not available on Forever, which shows new abilities itself"
			or "Only available on Classic Era")

	settingsPanel.bossDefeatedRow = CreateOptionsCheckbox(
		toastContainer,
		"BossDefeated",
		"Boss Defeated Toast",
		"Show a notification when a dungeon or raid boss is defeated",
		2,
		function() return SettingsService.GetToastEnabled("BossDefeated") end,
		function(val) SettingsService.SetToastEnabled("BossDefeated", val) end
	)

	settingsPanel.wishlistRow = CreateOptionsCheckbox(
		toastContainer,
		"WishlistItem",
		"Wishlist Item Found Toast",
		"Show a notification when an item on your wishlist drops",
		3,
		function() return SettingsService.GetToastEnabled("WishlistItem") end,
		function(val) SettingsService.SetToastEnabled("WishlistItem", val) end
	)

	settingsPanel.whatsNewRow = CreateOptionsCheckbox(
		toastContainer,
		"WhatsNew",
		"Show What's New After Updates",
		"Open the what's-new window once after the addon updates. Also /agc whatsnew.",
		4,
		function() return SettingsService.GetWhatsNewOnUpdate() end,
		function(val) SettingsService.SetWhatsNewOnUpdate(val) end
	)

	-- Its own row: beside the checkbox it would sit over the description.
	local whatsNewButtonRow = CreateFrame("Frame", "AGCSettingsWhatsNewButtonRow", toastContainer)
	whatsNewButtonRow:SetSize(SETTINGS_CHECKBOX_WIDTH, 30)
	whatsNewButtonRow:SetPoint("TOPLEFT", toastContainer, "TOPLEFT", SETTINGS_LEFT_PADDING, -5 * SETTINGS_ROW_HEIGHT)
	local whatsNewButton = CreateFrame("Button", "AGCSettingsWhatsNewButton", whatsNewButtonRow, "UIPanelButtonTemplate")
	whatsNewButton:SetSize(140, 22)
	whatsNewButton:SetPoint("TOPLEFT", whatsNewButtonRow, "TOPLEFT", 0, -2)
	whatsNewButton:SetText("Show What's New")
	-- The options close first, so the splash stands alone: closed afterwards, they
	-- would take the splash with them (see component.Close).
	whatsNewButton:SetScript("OnClick", function()
		component.Close()
		WhatsNewWindow.Show()
	end)
	settingsPanel.whatsNewButton = whatsNewButton

	local discoveryHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	discoveryHeader:SetPoint("TOPLEFT", toastContainer, "BOTTOMLEFT", 0, -8)
	discoveryHeader:SetText("Discovery")
	discoveryHeader:SetTextColor(1, 0.82, 0)

	local discoveryDesc = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	discoveryDesc:SetPoint("TOPLEFT", discoveryHeader, "BOTTOMLEFT", 0, -4)
	discoveryDesc:SetText("Let the journal fill in as you play instead of reading ahead.")
	discoveryDesc:SetTextColor(0.6, 0.6, 0.6)

	local discoveryContainer = CreateFrame("Frame", "AGCSettingsDiscoveryContainer", content)
	discoveryContainer:SetPoint("TOPLEFT", discoveryDesc, "BOTTOMLEFT", 0, -8)
	discoveryContainer:SetSize(400, 52)

	settingsPanel.discoveryRow = CreateOptionsCheckbox(
		discoveryContainer,
		"DiscoveryMode",
		"Discovery Mode",
		"Bosses you have not defeated stay unnamed, with their abilities and loot hidden. Set per character.",
		0,
		function() return DiscoveryService.IsEnabled() end,
		function(val) DiscoveryService.SetEnabled(val) end
	)

	local appearanceHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	appearanceHeader:SetPoint("TOPLEFT", discoveryContainer, "BOTTOMLEFT", 0, -8)
	appearanceHeader:SetText("Appearance")
	appearanceHeader:SetTextColor(1, 0.82, 0)

	local appearanceDesc = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	appearanceDesc:SetPoint("TOPLEFT", appearanceHeader, "BOTTOMLEFT", 0, -4)
	appearanceDesc:SetText("Adjust how the Adventure Guide window is displayed.")
	appearanceDesc:SetTextColor(0.6, 0.6, 0.6)

	local appearanceContainer = CreateFrame("Frame", "AGCSettingsAppearanceContainer", content)
	appearanceContainer:SetPoint("TOPLEFT", appearanceDesc, "BOTTOMLEFT", 0, -8)
	appearanceContainer:SetSize(400, 116)

	local scaleMin, scaleMax = SettingsService.GetScaleBounds()
	settingsPanel.scaleRow = CreateOptionsSlider(
		appearanceContainer,
		"Scale",
		"Window Scale",
		"Resize the Adventure Guide window. Useful if text is being clipped.",
		0,
		scaleMin,
		scaleMax,
		0.05,
		function() return SettingsService.GetScale() end,
		function(val) SettingsService.SetScale(val) end
	)

	--[[
		`/agc button` already toggled this; it was just undiscoverable. The state
		lives in LibDBIcon's saved table either way, so the two agree without
		either of them owning it.
	]]
	settingsPanel.minimapButtonRow = CreateOptionsCheckbox(
		appearanceContainer,
		"MinimapButton",
		"Show Minimap Button",
		"The button on the minimap that opens the journal. Also toggled with /agc button.",
		nil,
		function() return MinimapButton.IsShown() end,
		function(val) MinimapButton.SetShown(val) end,
		settingsPanel.scaleRow
	)

	local toastPosHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	toastPosHeader:SetPoint("TOPLEFT", appearanceContainer, "BOTTOMLEFT", 0, -8)
	toastPosHeader:SetText("Toast Position & Scale")
	toastPosHeader:SetTextColor(1, 0.82, 0)

	local toastPosDesc = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	toastPosDesc:SetPoint("TOPLEFT", toastPosHeader, "BOTTOMLEFT", 0, -4)
	toastPosDesc:SetText("Scale each toast and drag it to where you want on the screen.")
	toastPosDesc:SetTextColor(0.6, 0.6, 0.6)

	local toastPosContainer = CreateFrame("Frame", "AGCSettingsToastPositionContainer", content)
	toastPosContainer:SetPoint("TOPLEFT", toastPosDesc, "BOTTOMLEFT", 0, -8)
	toastPosContainer:SetSize(500, 200)

	settingsPanel.levelUpPositionRow = CreateToastPositionRow(toastPosContainer, "LevelUp", "Level Up", "LevelUp", 0)
	settingsPanel.bossDefeatedPositionRow = CreateToastPositionRow(toastPosContainer, "BossDefeated", "Boss Defeated", "BossDefeated", 1)
	settingsPanel.wishlistPositionRow = CreateToastPositionRow(toastPosContainer, "WishlistItem", "Wishlist Item", "WishlistItem", 2)

	settingsPanel:SetScript("OnShow", function()
		settingsPanel.levelUpRow.checkbox:SetChecked(SettingsService.GetToastEnabled("LevelUp"))
		settingsPanel.levelUpSpellsRow.checkbox:SetChecked(SettingsService.GetLevelUpSpellsEnabled())
		settingsPanel.bossDefeatedRow.checkbox:SetChecked(SettingsService.GetToastEnabled("BossDefeated"))
		settingsPanel.wishlistRow.checkbox:SetChecked(SettingsService.GetToastEnabled("WishlistItem"))
		settingsPanel.whatsNewRow.checkbox:SetChecked(SettingsService.GetWhatsNewOnUpdate())
		settingsPanel.minimapButtonRow.checkbox:SetChecked(MinimapButton.IsShown())
		settingsPanel.minimapButtonRow.SetAvailable(MinimapButton.IsAvailable(),
			"Unavailable: this copy of the addon shipped without LibDBIcon.")
		settingsPanel.scaleRow.Refresh()
		settingsPanel.levelUpPositionRow.Refresh()
		settingsPanel.bossDefeatedPositionRow.Refresh()
		settingsPanel.wishlistPositionRow.Refresh()
		local top, bottom = content:GetTop(), toastPosContainer:GetBottom()
		if top and bottom then
			content:SetHeight(math.max(top - bottom + 24, 1))
		end
	end)

	settingsPanel:SetScript("OnHide", function()
		if AdventureGuideClassicEventToastManager:IsPreviewing() then
			AdventureGuideClassicEventToastManager:StopPreview()
			settingsPanel.levelUpPositionRow.Refresh()
			settingsPanel.bossDefeatedPositionRow.Refresh()
			settingsPanel.wishlistPositionRow.Refresh()
		end
	end)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		local category = Settings.RegisterCanvasLayoutCategory(settingsPanel, settingsPanel.name)
		Settings.RegisterAddOnCategory(category)
		settingsPanel.category = category
	else
		InterfaceOptions_AddCategory(settingsPanel)
	end

	component.panel = settingsPanel
end

function component.Open()
	if Settings and Settings.OpenToCategory then
		Settings.OpenToCategory(settingsPanel.category or settingsPanel.name)
	else
		InterfaceOptionsFrame_OpenToCategory(settingsPanel)
		InterfaceOptionsFrame_OpenToCategory(settingsPanel) -- Called twice as workaround for Blizzard bug
	end
end

--[[
	Closes the options window if it is open. Blizzard's own close (its X, its
	Close button, Escape) goes back to the game menu with ToggleGameMenu(), which
	runs CloseSpecialWindows() and so hides every UISpecialFrames window too --
	the what's-new splash among them. Close(true) is SettingsPanel's own way to
	skip that trip back. Clients that predate SettingsPanel have
	InterfaceOptionsFrame instead.
]]
function component.Close()
	if SettingsPanel and SettingsPanel:IsShown() then
		if SettingsPanel.Close then
			SettingsPanel:Close(true)
		else
			HideUIPanel(SettingsPanel)
		end
	elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
		HideUIPanel(InterfaceOptionsFrame)
	end
end

UI.Add(component)

local settingsInitFrame = CreateFrame("Frame")
settingsInitFrame:RegisterEvent("PLAYER_LOGIN")
settingsInitFrame:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		component.Init({})
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)
