local _, ns = ...

local UI = ns.UI
local L = ns.L
local Options = ns.Options

local category

local function HasSettingsPages()
	return type(Settings) == "table"
		and type(Settings.RegisterVerticalLayoutCategory) == "function"
		and type(Settings.RegisterProxySetting) == "function"
		and type(Settings.CreateCheckbox) == "function"
		and type(Settings.RegisterAddOnCategory) == "function"
end

function UI.InstallOptions()
	if category or not HasSettingsPages() then
		return
	end
	category = Settings.RegisterVerticalLayoutCategory("LFGModern")

	local setting = Settings.RegisterProxySetting(
		category,
		"LFGMODERN_ONE_CLICK_SIGN_UP",
		Settings.VarType and Settings.VarType.Boolean or "boolean",
		L("LFGMODERN_ONE_CLICK", "Sign up with one click"),
		false,
		function()
			return Options.Get("oneClickSignUp") == true
		end,
		function(value)
			Options.Set("oneClickSignUp", value and true or false)
		end
	)
	Settings.CreateCheckbox(
		category,
		setting,
		L(
			"LFGMODERN_ONE_CLICK_TIP",
			"For when you join a group.\n\n"
				.. "Off: Sign Up opens a window to pick your roles and add a note.\n\n"
				.. "On: Sign Up sends at once, with the roles you used last time and no note."
		)
	)

	local accept = Settings.RegisterProxySetting(
		category,
		"LFGMODERN_AUTO_ACCEPT_INVITES",
		Settings.VarType and Settings.VarType.Boolean or "boolean",
		L("LFGMODERN_AUTO_ACCEPT", "Accept invites from groups I signed up to"),
		false,
		function()
			return Options.Get("autoAcceptInvites") == true
		end,
		function(value)
			Options.Set("autoAcceptInvites", value and true or false)
		end
	)
	Settings.CreateCheckbox(
		category,
		accept,
		L(
			"LFGMODERN_AUTO_ACCEPT_TIP",
			"For when you join a group.\n\n"
				.. "Off: when a leader you signed up to invites you, the invite window opens with your roles ticked, and you click Accept.\n\n"
				.. "On: you join at once, with the roles you signed up as, and chat says so.\n\n"
				.. "Invites from anyone you did not sign up to always ask."
		)
	)

	local remove = Settings.RegisterProxySetting(
		category,
		"LFGMODERN_AUTO_REMOVE_OUT_OF_RANGE",
		Settings.VarType and Settings.VarType.Boolean or "boolean",
		L("LFGMODERN_AUTO_REMOVE", "Remove players Auto Accept invited at the wrong level"),
		false,
		function()
			return Options.Get("autoRemoveOutOfRange") == true
		end,
		function(value)
			Options.Set("autoRemoveOutOfRange", value and true or false)
		end
	)
	Settings.CreateCheckbox(
		category,
		remove,
		L(
			"LFGMODERN_AUTO_REMOVE_TIP",
			"For when you lead a group with Auto Accept ticked.\n\n"
				.. "Auto Accept goes by the level a sign-up says. Once the player has joined, the game shows their real level.\n\n"
				.. "Off: if that is outside your level range, you are asked whether to remove them.\n\n"
				.. "On: they are removed at once, and chat says who and why.\n\n"
				.. "Players you invite yourself are never removed."
		)
	)

	Settings.RegisterAddOnCategory(category)
end

function UI.OpenOptions()
	if
		not category
		or type(Settings.OpenToCategory) ~= "function"
		or type(category.GetID) ~= "function"
	then
		return false
	end
	Settings.OpenToCategory(category:GetID())
	return true
end
