local _, ns = ...

local PlayerName = {}
ns.PlayerName = PlayerName

function PlayerName.Key(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return Ambiguate(name, "none"):lower()
end
