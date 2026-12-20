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

local function ClassOf(guid)
	if type(guid) ~= "string" or guid == "" then
		return nil
	end
	local _, classFile = GetPlayerInfoByGUID(guid)
	return classFile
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
	request.classFile = ClassOf(guid) or request.classFile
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
	return index and list[index] or nil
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
