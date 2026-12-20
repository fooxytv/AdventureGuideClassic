-- Which client the addon is running on. The one place that asks; nothing else
-- should read the client's version or finder style directly.

local _, ns = ...

local Compat = {}
ns.Compat = Compat

-- Forever is the client with the "vanilla style" group finder. On anything else
-- the addon stays out of the way.
function Compat.IsForever()
	return C_LFGList ~= nil
		and C_LFGList.GetPremadeGroupFinderStyle ~= nil
		and Enum.PremadeGroupFinderStyle ~= nil
		and C_LFGList.GetPremadeGroupFinderStyle() == Enum.PremadeGroupFinderStyle.Vanilla
end
