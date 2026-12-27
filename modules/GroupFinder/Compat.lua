local _, ns = ...

local Compat = {}
ns.Compat = Compat

function Compat.IsForever()
	return C_LFGList ~= nil
		and C_LFGList.GetPremadeGroupFinderStyle ~= nil
		and Enum.PremadeGroupFinderStyle ~= nil
		and C_LFGList.GetPremadeGroupFinderStyle() == Enum.PremadeGroupFinderStyle.Vanilla
end
