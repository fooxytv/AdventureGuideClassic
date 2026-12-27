local _, ns = ...
local Comm = ns.Comm
local Key = ns.PlayerName.Key
local Applications = {}
local PING_WAIT = 3
local YES_FOR, NO_FOR = 300, 60
local APPLY_GRACE = 60
local APPLICATION_FOR = 300
local presence = {}
local applications = {}

ns.Applications = Applications

function Applications.Presence(name, now)
	local key = Key(name)
	local known = key and presence[key]
	if not known then
		return nil
	end
	if known.answer then
		local believedFor = known.answer == "yes" and YES_FOR or NO_FOR
		if now - known.answeredAt < believedFor then
			return known.answer
		end
		if known.answer == "yes" and now - known.answeredAt < YES_FOR + APPLY_GRACE then
			return nil
		end
	elseif now - known.askedAt < PING_WAIT then
		return "asking"
	elseif now - known.askedAt < PING_WAIT + NO_FOR then
		return "no"
	end
	presence[key] = nil
	return nil
end

function Applications.Ask(name, now)
	local key = Key(name)
	if not key or Applications.Presence(name, now) ~= nil then
		return false
	end
	if not Comm.Send(name, "PING", {}) then
		return false
	end
	presence[key] = { askedAt = now }
	return true
end

function Applications.OnPong(sender, fields, now)
	local key = Key(sender)
	local known = key and presence[key]
	if not known or known.answer or now - known.askedAt >= PING_WAIT + NO_FOR then
		return false
	end
	presence[key].answer = fields.listed and "yes" or "no"
	presence[key].answeredAt = now
	presence[key].minLevel, presence[key].maxLevel = fields.minLevel, fields.maxLevel
	return true
end

function Applications.Range(name, now)
	if Applications.Presence(name, now) ~= "yes" then
		return nil
	end
	local known = presence[Key(name)]
	if type(known.minLevel) ~= "number" or type(known.maxLevel) ~= "number" then
		return nil
	end
	return known.minLevel, known.maxLevel
end

local function HasRole(roles)
	return type(roles) == "table" and (roles.tank or roles.healer or roles.dps) and true or false
end

function Applications.Apply(name, roles, note, now)
	local key = Key(name)
	local known = key and presence[key]
	if
		not known
		or known.answer ~= "yes"
		or now - known.answeredAt >= YES_FOR + APPLY_GRACE
		or not HasRole(roles)
	then
		return false
	end
	local _, classFile = UnitClass("player")
	local itemLevel
	if type(GetAverageItemLevel) == "function" then
		local _, equipped = GetAverageItemLevel()
		itemLevel = type(equipped) == "number" and equipped or nil
	end
	local sent = Comm.Send(name, "APPLY", {
		classFile = classFile,
		level = UnitLevel("player"),
		itemLevel = itemLevel,
		roles = roles,
		zone = GetRealZoneText(),
		note = note,
	})
	if not sent then
		return false
	end
	applications[key] = { name = name, roles = roles, status = "applied", changedAt = now }
	return true
end

function Applications.Roles(name, now)
	local status = Applications.Status(name, now)
	if status ~= "applied" and status ~= "invited" then
		return nil
	end
	return applications[Key(name)].roles
end

function Applications.Cancel(name)
	local key = Key(name)
	if not key or not applications[key] then
		return false
	end
	applications[key] = nil
	Comm.Send(name, "CANCEL", {})
	return true
end

function Applications.CancelAll()
	local had = false
	for key, application in pairs(applications) do
		had = true
		if application.status == "applied" then
			Comm.Send(application.name, "CANCEL", {})
		end
		applications[key] = nil
	end
	return had
end

function Applications.Status(name, now)
	local key = Key(name)
	local application = key and applications[key]
	if not application then
		return nil
	end
	if now - application.changedAt >= APPLICATION_FOR then
		applications[key] = nil
		return nil
	end
	return application.status
end

function Applications.OnStatus(sender, fields, now)
	local key = Key(sender)
	local status = key and Applications.Status(sender, now)
	if not status then
		return false
	end
	if fields.status ~= "gone" and (fields.status == status or status == "declined") then
		return false
	end
	if fields.status == "gone" then
		applications[key] = nil
		presence[key] = nil
	else
		applications[key] = {
			name = applications[key].name,
			roles = applications[key].roles,
			status = fields.status,
			changedAt = now,
		}
	end
	return true
end
