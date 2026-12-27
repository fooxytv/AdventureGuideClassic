local _, ns = ...

local Who = {}
ns.Who = Who

Who.MAX_SHOWN = 50

function Who.Search(text)
	C_FriendList.SendWho(text or "", Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social or nil)
end

function Who.SetListening(listening)
	C_FriendList.SetWhoToUi(listening and true or false)
end

function Who.Lookup(name)
	Who.SetListening(true)
	Who.Search(('n-"%s"'):format(name))
end

function Who.Results()
	local shown, total = C_FriendList.GetNumWhoResults()
	local results = {}
	for index = 1, shown or 0 do
		local info = C_FriendList.GetWhoInfo(index)
		if info and info.fullName and info.fullName ~= "" then
			results[#results + 1] = {
				name = info.fullName,
				level = info.level,
				class = info.classStr or "",
				classFile = info.filename,
				race = info.raceStr or "",
				area = info.area or "",
				guild = info.fullGuildName or "",
			}
		end
	end
	return results, total or #results
end
