local _, ns = ...
local Key = ns.PlayerName.Key
local Requests = {}
ns.Requests = Requests

local INVITE_LASTS = 60
local RETRY_AFTER, MAX_ASKS = 20, 2
local ROLE_WORDS = {
	tank = { "tank", "tanks", "tanking" },
	healer = { "heal", "heals", "healer", "healing", "hlr" },
	dps = { "dps", "dd", "dmg", "damage" },
}
local ROLE_GLOBALS = { tank = "TANK", healer = "HEALER", dps = "DAMAGER" }
local INVITE_ANSWERS = {
	{ global = "ERR_ALREADY_IN_GROUP_S", failed = "grouped" },
	{ global = "ERR_DECLINE_GROUP_S", failed = "declined" },
	{ global = "ERR_BAD_PLAYER_NAME_S", failed = "offline" },
}

local list = {}
local cleared
local declined = {}
local joined = {}

local function IndexOf(name)
	local key = Key(name)
	for index, request in ipairs(list) do
		if Key(request.name) == key then
			return index
		end
	end
end

local function Lapse(now)
	local changed = false
	for _, request in ipairs(list) do
		if
			request.invited
			and request.invitedAt
			and now
			and now - request.invitedAt >= INVITE_LASTS
		then
			request.invited, request.invitedAt = nil, nil
			changed = true
		end
	end
	return changed
end
Requests.Lapse = Lapse

local function IsSelf(name)
	return Key(name) == Key(UnitName("player"))
end

local function IsInMyGroup(name)
	local short = Ambiguate(name, "none")
	return (UnitInParty(short) or UnitInRaid(short)) and true or false
end
Requests.IsInMyGroup = IsInMyGroup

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

function Requests.RolesIn(message)
	if type(message) ~= "string" then
		return nil
	end
	local text = message:lower()
	local said = {}
	for word in text:gmatch("%a+") do
		said[word] = true
	end
	local roles
	for key, words in pairs(ROLE_WORDS) do
		local localName = _G[ROLE_GLOBALS[key]]
		local found = type(localName) == "string"
			and localName ~= ""
			and text:find(localName:lower(), 1, true) ~= nil
		for _, word in ipairs(words) do
			found = found or said[word] == true
		end
		if found then
			roles = roles or {}
			roles[key] = true
		end
	end
	return roles
end

function Requests.Add(name, guid, message, now)
	if not Key(name) or not C_LFGList.HasActiveEntryInfo() or IsSelf(name) or IsInMyGroup(name) then
		return nil
	end

	local index = IndexOf(name)
	local request = index and table.remove(list, index) or { name = name }
	request.guid = guid or request.guid
	Identify(request)
	request.whispered = true
	request.message = message or ""
	request.roles = Requests.RolesIn(message) or request.roles
	request.time = now
	request.invited = nil
	request.failed = nil
	table.insert(list, 1, request)
	return index and "updated" or "new"
end

function Requests.AddSignUp(name, signUp, now)
	if not Key(name) or not C_LFGList.HasActiveEntryInfo() or IsSelf(name) or IsInMyGroup(name) then
		return nil
	end
	if declined[Key(name)] then
		return nil, "declined"
	end

	Lapse(now)
	local index = IndexOf(name)
	local request = index and table.remove(list, index)
		or { name = name, message = signUp.note or "" }
	request.signUp = signUp
	request.signedUp = true
	request.time = now
	request.failed = nil
	table.insert(list, 1, request)
	return index and "updated" or "new"
end

function Requests.SignUpNames()
	local names = {}
	for _, request in ipairs(list) do
		if request.signUp then
			names[#names + 1] = request.name
		end
	end
	return names
end

function Requests.Remove(name)
	local index = IndexOf(name)
	if index then
		table.remove(list, index)
	end
	return index ~= nil
end

function Requests.Decline(name)
	local index = IndexOf(name)
	if index and (list[index].signUp or list[index].signedUp) then
		declined[Key(name)] = list[index].name
	end
	return Requests.Remove(name)
end

function Requests.DeclinedNames()
	local names = {}
	for _, name in pairs(declined) do
		names[#names + 1] = name
	end
	table.sort(names)
	return names
end

function Requests.RemoveSignUp(name)
	local index = IndexOf(name)
	local request = index and list[index]
	if not request or not request.signUp then
		return false
	end
	if request.whispered then
		request.signUp = nil
	else
		table.remove(list, index)
	end
	return true
end

function Requests.MarkInvited(name, now)
	local index = IndexOf(name)
	if index then
		list[index].invited = true
		list[index].invitedAt = now
		list[index].failed = nil
	end
	return index ~= nil
end

function Requests.InviteAnswer(message)
	if type(message) ~= "string" then
		return false
	end
	for _, request in ipairs(list) do
		if request.invited then
			local short = Ambiguate(request.name, "none")
			for _, answer in ipairs(INVITE_ANSWERS) do
				local line = _G[answer.global]
				if
					type(line) == "string"
					and (message == line:format(request.name) or message == line:format(short))
				then
					request.invited = nil
					request.failed = answer.failed
					return true
				end
			end
		end
	end
	return false
end

function Requests.Clear()
	local had = #list > 0
	if had or next(declined) or next(joined) then
		cleared = { list = list, declined = declined, joined = joined }
	end
	list = {}
	declined = {}
	joined = {}
	return had
end

function Requests.Restore()
	local was = cleared
	cleared = nil
	if not was or #list > 0 then
		return false
	end
	list, declined, joined = was.list, was.declined, was.joined
	return #list > 0
end

function Requests.Discard()
	cleared = nil
end

function Requests.Prune()
	if not C_LFGList.HasActiveEntryInfo() then
		return Requests.Clear()
	end
	local changed = false
	for index = #list, 1, -1 do
		if IsInMyGroup(list[index].name) then
			joined[Key(list[index].name)] = true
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

function Requests.MarkAsked(name, now)
	local index = IndexOf(name)
	if index then
		list[index].asked = (list[index].asked or 0) + 1
		list[index].askedAt = now
	end
	return index ~= nil
end

function Requests.NextToLookUp(now)
	for _, request in ipairs(list) do
		local asked = request.asked or 0
		local retry = now and asked < MAX_ASKS and now - (request.askedAt or now) >= RETRY_AFTER
		if not request.who and not request.signUp and (asked == 0 or retry) then
			return request
		end
	end
	return nil
end

function Requests.Details(request, resultIDs)
	Identify(request)
	local who = request.who or {}
	local listing = Requests.Describe(request, resultIDs) or {}
	local function known(value)
		return value ~= nil and value ~= "" and value or nil
	end
	local signUp = request.signUp or {}
	return {
		level = signUp.level or known(who.level) or listing.level,
		itemLevel = signUp.itemLevel,
		race = known(who.race) or request.race,
		class = known(who.class) or request.className,
		classFile = signUp.classFile or who.classFile or request.classFile or listing.classFile,
		area = known(signUp.zone) or known(who.area) or listing.area,
		guild = known(who.guild),
		roles = signUp.roles or listing.roles or request.roles,
		note = known(signUp.note),
		isSignUp = request.signUp ~= nil,
	}
end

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

function Requests.HasJoined(name)
	local key = Key(name)
	return key ~= nil and joined[key] == true
end

-- raidLimit is the size of the raid that was listed, where there is one: a
-- raid of ten is full at ten. Without it a raid is full at forty.
function Requests.HasRoom(now, raidLimit)
	Lapse(now)
	local raidSize = type(raidLimit) == "number" and raidLimit > 5 and raidLimit or 40
	local members = math.max(GetNumGroupMembers() or 0, 1)
	for _, request in ipairs(list) do
		if request.invited then
			members = members + 1
		end
	end
	return members < (IsInRaid() and raidSize or 5)
end

function Requests.CanInvite()
	return not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") or false
end
