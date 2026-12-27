local _, ns = ...

local UI = ns.UI
local Requests = ns.Requests
local Comm = ns.Comm

local TEST_PLAYERS = {
	{
		classFile = "WARRIOR",
		roles = { tank = true, dps = true },
		zone = "Westfall",
		note = "can tank or dps",
	},
	{ classFile = "PRIEST", roles = { healer = true }, zone = "Duskwood", note = "" },
	{ classFile = "MAGE", roles = { dps = true }, zone = "Stormwind City", note = "have water" },
	{
		classFile = "PALADIN",
		roles = { tank = true, healer = true, dps = true },
		zone = "Elwynn Forest",
		note = "any role, know the fights",
	},
	{ classFile = "WARLOCK", roles = { dps = true }, zone = "Redridge Mountains", note = "" },
	{
		classFile = "DRUID",
		roles = { healer = true, dps = true },
		zone = "Darkshore",
		note = "heals preferred",
	},
	{ classFile = "ROGUE", roles = { dps = true }, zone = "Stranglethorn Vale", note = "" },
	{
		classFile = "HUNTER",
		roles = { dps = true },
		zone = "Loch Modan",
		note = "long note to see where it is cut: been here many times and can lead the way",
	},
	{ classFile = "SHAMAN", roles = { healer = true }, zone = "The Barrens", note = "" },
}
local TEST_WHISPERS = { "inv pls", "can heal, invite?", "tank here", "room for one more dps?" }
local TEST_MAX = 40

function UI.AddTestRequests(wanted)
	if not C_LFGList.HasActiveEntryInfo() then
		return nil
	end
	wanted = math.max(1, math.min(tonumber(wanted) or 8, TEST_MAX))
	local maxLevel = GetMaxPlayerLevel()
	local before = Requests.Count()
	for index = 1, wanted do
		local name = "Test " .. index
		if index % 3 == 0 then
			Requests.Add(name, nil, TEST_WHISPERS[(index / 3 - 1) % #TEST_WHISPERS + 1], GetTime())
		else
			local player = TEST_PLAYERS[(index - 1) % #TEST_PLAYERS + 1]
			local level = math.max(1, math.min(maxLevel, (index * 13) % maxLevel + 1))
			local text = Comm.Encode("APPLY", {
				classFile = player.classFile,
				level = level,
				roles = player.roles,
				zone = player.zone,
				note = player.note,
				itemLevel = 20 + level * 3 + index,
			})
			text = text
				or Comm.Encode("APPLY", {
					classFile = "WARRIOR",
					level = level,
					roles = { tank = true, dps = true },
					zone = player.zone,
					note = player.note,
					itemLevel = 20 + level * 3 + index,
				})
			if text then
				Comm.Simulate(name, text)
			end
		end
	end
	UI.RequestsChanged()
	return Requests.Count() - before
end
