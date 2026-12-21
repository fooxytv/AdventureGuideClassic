-- The Who list: the game's own "/who" search, which the stock finder keeps on a
-- tab of its window. No frames in here.

local _, ns = ...

local Who = {}
ns.Who = Who

-- The server sends at most this many, however many match.
Who.MAX_SHOWN = 50

-- Sends a who search. Empty text is the game's default: players near your level
-- in your zone. Has to run from a click or key press. Results arrive later, with
-- WHO_LIST_UPDATE.
function Who.Search(text)
	C_FriendList.SendWho(text or "", Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social or nil)
end

-- While true, who results come to the window rather than being printed in chat.
function Who.SetListening(listening)
	C_FriendList.SetWhoToUi(listening and true or false)
end

-- Looks one player up by exact name. The answer comes to the window, not chat,
-- so the caller should stop listening once WHO_LIST_UPDATE has arrived.
function Who.Lookup(name)
	Who.SetListening(true)
	Who.Search(("n-\"%s\""):format(name))
end

-- The results of the last search, in the server's order, and how many players
-- matched in all (which can be more than were sent).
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
