local _, ns = ...
local Options = {}
ns.Options = Options

local DEFAULTS = {
	oneClickSignUp = false,
	autoAcceptInvites = false,
	autoAcceptSignUps = false,
}

function Options.Get(key)
	local saved
	if type(LFGModernDB) == "table" and type(LFGModernDB.options) == "table" then
		saved = LFGModernDB.options[key]
	end
	if saved == nil then
		return DEFAULTS[key]
	end
	return saved
end

function Options.Set(key, value)
	if type(LFGModernDB) ~= "table" then
		LFGModernDB = {}
	end
	if type(LFGModernDB.options) ~= "table" then
		LFGModernDB.options = {}
	end
	LFGModernDB.options[key] = value
end
