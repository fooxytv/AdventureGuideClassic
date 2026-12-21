-- People asking to join the group the player has listed.
--
-- Retail has sign-ups: an applicant list with Invite and Decline. Forever's server
-- has none, so people whisper the leader instead. This keeps those whispers as a
-- list of requests, which is as close to an applicant list as an addon can get.
-- Nothing is sent to anyone from here, and nothing is saved between sessions.

local _, ns = ...

local Requests = {}
ns.Requests = Requests

-- Newest first. Each entry: name (as the whisper gave it, realm included when
-- there is one), guid, classFile, message, time.
local list = {}

-- Names are compared without their realm or capitals: a whisper may say
-- "Name-Realm" where the group finder says "Name".
local function Key(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return Ambiguate(name, "none"):lower()
end

local function IndexOf(name)
	local key = Key(name)
	for index, request in ipairs(list) do
		if Key(request.name) == key then
			return index
		end
	end
end

local function IsSelf(name)
	return Key(name) == Key(UnitName("player"))
end

local function IsInMyGroup(name)
	local short = Ambiguate(name, "none")
	return (UnitInParty(short) or UnitInRaid(short)) and true or false
end

-- What the client knows about a whisper's sender from their GUID: class and
-- race. It may know nothing yet when the whisper arrives, so this is asked
-- again each time the request is read until it answers.
local function Identify(request)
	local guid = request.guid
	if request.classFile or type(guid) ~= "string" or guid == "" then
		return
	end
	local className, classFile, race = GetPlayerInfoByGUID(guid)
	request.classFile = classFile
	request.className = classFile and className or nil
	request.race = classFile and race or nil
end

-- A whisper has arrived. Returns "new" for a first request from that player,
-- "updated" for another message from someone already on the list, and nil when
-- the whisper is not a request: the player has no listing up, or it came from
-- themselves or someone already in the group.
function Requests.Add(name, guid, message, now)
	if not Key(name) or not C_LFGList.HasActiveEntryInfo() or IsSelf(name) or IsInMyGroup(name) then
		return nil
	end

	local index = IndexOf(name)
	local request = index and table.remove(list, index) or { name = name }
	request.guid = guid or request.guid
	Identify(request)
	request.message = message or ""
	request.time = now
	table.insert(list, 1, request)
	return index and "updated" or "new"
end

function Requests.Remove(name)
	local index = IndexOf(name)
	if index then
		table.remove(list, index)
	end
	return index ~= nil
end

-- The player has been sent an invite. They stay on the list until they join,
-- since they may not accept.
function Requests.MarkInvited(name)
	local index = IndexOf(name)
	if index then
		list[index].invited = true
	end
	return index ~= nil
end

function Requests.Clear()
	local had = #list > 0
	list = {}
	return had
end

-- Drops requests that no longer apply: all of them once the listing is gone,
-- otherwise those from players who have since joined. True if anything went.
function Requests.Prune()
	if not C_LFGList.HasActiveEntryInfo() then
		return Requests.Clear()
	end
	local changed = false
	for index = #list, 1, -1 do
		if IsInMyGroup(list[index].name) then
			table.remove(list, index)
			changed = true
		end
	end
	return changed
end

function Requests.Count()
	return #list
end

function Requests.List()
	return list
end

function Requests.Get(name)
	local index = IndexOf(name)
	if index then
		Identify(list[index])
	end
	return index and list[index] or nil
end

-- A who search has come back: keep what it says about anyone on the list
-- (level, race, class, zone, guild). True if it told us about someone.
function Requests.Learn(whoResults)
	local changed = false
	for _, found in ipairs(whoResults or {}) do
		local index = IndexOf(found.name)
		if index then
			list[index].who = found
			changed = true
		end
	end
	return changed
end

-- The player has been looked up with a who search, whatever it finds.
function Requests.MarkAsked(name)
	local index = IndexOf(name)
	if index then
		list[index].asked = true
	end
	return index ~= nil
end

-- The newest request nobody has looked up yet, or nil.
function Requests.NextToLookUp()
	for _, request in ipairs(list) do
		if not request.who and not request.asked then
			return request
		end
	end
	return nil
end

-- Everything known about a requester, from wherever it is known: a who search
-- first, then their own listing among these search results, then their GUID.
-- Fields: level, race, class, classFile, area, guild, roles; any may be nil.
function Requests.Details(request, resultIDs)
	Identify(request)
	local who = request.who or {}
	local listing = Requests.Describe(request, resultIDs) or {}
	local function known(value)
		return value ~= nil and value ~= "" and value or nil
	end
	return {
		level = known(who.level) or listing.level,
		race = known(who.race) or request.race,
		class = known(who.class) or request.className,
		classFile = who.classFile or request.classFile or listing.classFile,
		area = known(who.area) or listing.area,
		guild = known(who.guild),
		roles = listing.roles,
	}
end

-- A whisper says who and what class, not level or role. If the same player also
-- has a solo listing among these search results, that fills in the rest.
function Requests.Describe(request, resultIDs)
	local key = Key(request.name)
	for _, resultID in ipairs(resultIDs or {}) do
		local result = ns.Model.DescribeResult(resultID)
		if result and result.isSolo and not result.isDelisted and Key(result.leaderName) == key then
			return {
				level = result.level,
				roles = result.soloRoles,
				area = result.area,
				classFile = result.classFilename,
			}
		end
	end
	return nil
end

-- Whether the local player may invite: alone, or leading or assisting a group.
function Requests.CanInvite()
	return not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") or false
end
