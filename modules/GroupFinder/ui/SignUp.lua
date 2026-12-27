local _, ns = ...

local UI = ns.UI
local L = ns.L
local Model = ns.Model
local Options = ns.Options

local NOTE_LETTERS = 200

local dialog

local function TickedRoles()
	local roles = {}
	for _, check in ipairs(dialog.RoleChecks) do
		if check:GetChecked() then
			roles[check.key] = true
		end
	end
	return roles
end

local function UpdateConfirm()
	dialog.ConfirmButton:SetEnabled(next(TickedRoles()) ~= nil)
end

local function Build()
	local parent = UI.frame
	dialog = CreateFrame("Frame", nil, parent, "BasicFrameTemplateWithInset")
	dialog:SetSize(300, 190)
	dialog:SetPoint("CENTER", parent, "CENTER", 0, 20)
	dialog:SetFrameStrata("DIALOG")
	dialog:EnableMouse(true)
	dialog:Hide()

	dialog.Title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	dialog.Title:SetPoint("TOP", 0, -5)

	dialog.Leader = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	dialog.Leader:SetPoint("TOP", 0, -34)

	dialog.RoleChecks = {}
	for index, entry in ipairs(Model.ROLES) do
		local check = CreateFrame("CheckButton", nil, dialog, "UICheckButtonTemplate")
		check:SetSize(24, 24)
		check:SetPoint("TOPLEFT", 52 + (index - 1) * 72, -58)
		check.key = entry.key
		check.Icon = check:CreateTexture(nil, "ARTWORK")
		check.Icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-ROLES")
		check.Icon:SetTexCoord(GetTexCoordsForRole(entry.role))
		check.Icon:SetSize(28, 28)
		check.Icon:SetPoint("LEFT", check, "RIGHT", 0, 0)
		check:SetScript("OnClick", function(self)
			PlaySound(
				self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
					or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF
			)
			UpdateConfirm()
		end)
		check:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(_G[entry.role] or entry.role, 1, 1, 1)
			GameTooltip:Show()
		end)
		check:SetScript("OnLeave", GameTooltip_Hide)
		dialog.RoleChecks[index] = check
	end

	dialog.NoteLabel = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	dialog.NoteLabel:SetPoint("TOPLEFT", 20, -96)
	dialog.NoteLabel:SetText(L("LFGMODERN_SIGN_UP_NOTE", "Note (optional)"))

	dialog.Note = CreateFrame("EditBox", nil, dialog, "InputBoxTemplate")
	dialog.Note:SetSize(256, 20)
	dialog.Note:SetPoint("TOPLEFT", 24, -112)
	dialog.Note:SetAutoFocus(false)
	dialog.Note:SetMaxLetters(NOTE_LETTERS)
	dialog.Note:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)

	dialog.CancelButton = UI.CreateButton(dialog, L("CANCEL", "Cancel"), 110)
	dialog.CancelButton:SetPoint("BOTTOMRIGHT", -12, 12)
	dialog.CancelButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		dialog:Hide()
	end)

	dialog.ConfirmButton = UI.CreateButton(dialog, L("SIGN_UP", "Sign Up"), 110)
	dialog.ConfirmButton:SetPoint("RIGHT", dialog.CancelButton, "LEFT", -6, 0)
	dialog.ConfirmButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local roles = TickedRoles()
		Options.Set("signUpRoles", roles)
		local onConfirm, note = dialog.onConfirm, dialog.Note:GetText() or ""
		dialog:Hide()
		if onConfirm then
			onConfirm(roles, note)
		end
	end)
	dialog.Note:SetScript("OnEnterPressed", function()
		if dialog.ConfirmButton:IsEnabled() then
			dialog.ConfirmButton:Click()
		end
	end)

	dialog:SetScript("OnHide", function(self)
		self.onConfirm = nil
		if self:IsShown() then
			self:Hide()
		end
	end)

	UI.signUp = dialog
end

function UI.SignUpRoles()
	local roles = Options.Get("signUpRoles")
	if type(roles) ~= "table" or next(roles) == nil then
		roles = C_LFGListRoles.GetSavedRoles() or {}
	end
	local _, classFile = UnitClass("player")
	roles = Model.PlayableRoles(classFile, roles) or {}
	local offered = {}
	for _, entry in ipairs(Model.ROLES) do
		if roles[entry.key] == true then
			offered[entry.key] = true
		end
	end
	return offered
end

local function CanPlay(key)
	local _, classFile = UnitClass("player")
	local playable = Model.PlayableRoles(classFile, { [key] = true })
	return playable ~= nil and playable[key] == true
end

function UI.ShowSignUp(leaderName, onConfirm)
	if not dialog then
		Build()
	end
	dialog.Title:SetText(L("SIGN_UP", "Sign Up"))
	dialog.Leader:SetText(leaderName or "")
	dialog.leaderName = leaderName
	local roles = UI.SignUpRoles()
	for _, check in ipairs(dialog.RoleChecks) do
		local playable = CanPlay(check.key)
		check:SetEnabled(playable)
		check.Icon:SetDesaturated(not playable)
		check.Icon:SetAlpha(playable and 1 or 0.4)
		check:SetChecked(playable and roles[check.key] == true)
	end
	dialog.Note:SetText("")
	dialog.onConfirm = onConfirm
	UpdateConfirm()
	dialog:Show()
end

local inviteRolesInstalled = false
local awaitingJoin = false
function UI.InstallInviteRoles()
	if inviteRolesInstalled or type(LFGInvitePopup_Update) ~= "function" then
		return
	end
	inviteRolesInstalled = true
	hooksecurefunc(
		"LFGInvitePopup_Update",
		function(inviter, _, _, _, allowMultipleRoles, isQuestSessionActive)
			if type(inviter) ~= "string" then
				return
			end
			local name = inviter:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			local roles = ns.Applications.Roles(name, GetTime())
			if not roles then
				return
			end
			local buttons = {
				tank = LFGInvitePopupRoleButtonTank,
				healer = LFGInvitePopupRoleButtonHealer,
				dps = LFGInvitePopupRoleButtonDPS,
			}
			local open = {}
			for key, button in pairs(buttons) do
				if
					roles[key]
					and button
					and button.checkButton
					and button.checkButton:IsEnabled()
				then
					open[#open + 1] = button.checkButton
				end
			end
			if #open == 0 or (#open > 1 and not allowMultipleRoles) then
				return
			end
			for _, button in pairs(buttons) do
				if button and button.checkButton then
					button.checkButton:SetChecked(false)
				end
			end
			for _, checkButton in ipairs(open) do
				checkButton:SetChecked(true)
			end
			if LFGInvitePopup_UpdateAcceptButton then
				LFGInvitePopup_UpdateAcceptButton()
			end

			if
				Options.Get("autoAcceptInvites") ~= true
				or isQuestSessionActive
				or type(AcceptGroup) ~= "function"
			then
				return
			end
			local function Ticked(button)
				return (button and button.checkButton and button.checkButton:GetChecked()) and true
					or false
			end
			AcceptGroup(Ticked(buttons.tank), Ticked(buttons.healer), Ticked(buttons.dps))
			print(
				L(
					"LFGMODERN_AUTO_ACCEPTED",
					"LFGModern: accepted the invite from %s, whose group you signed up to."
				):format(name)
			)
			awaitingJoin = true
		end
	)

	local joined = CreateFrame("Frame")
	joined:RegisterEvent("GROUP_ROSTER_UPDATE")
	joined:RegisterEvent("PARTY_INVITE_CANCEL")
	joined:SetScript("OnEvent", function(_, event)
		if not awaitingJoin then
			return
		end
		if event == "PARTY_INVITE_CANCEL" then
			awaitingJoin = false
		elseif IsInGroup() then
			awaitingJoin = false
			if type(StaticPopupSpecial_Hide) == "function" and LFGInvitePopup then
				StaticPopupSpecial_Hide(LFGInvitePopup)
			end
		end
	end)
end

function UI.SignUpLeader()
	return dialog and dialog:IsShown() and dialog.leaderName or nil
end

function UI.HideSignUp()
	if dialog then
		dialog:Hide()
	end
end
