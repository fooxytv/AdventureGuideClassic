local _, ns = ...
local Key = ns.PlayerName.Key
local Comm = {}
ns.Comm = Comm

Comm.PREFIX = "LFGModern"
Comm.VERSION = 1

local MAX_BYTES = 255
local MAX_ZONE, MAX_NOTE = 64, 200
local MAX_ITEM_LEVEL = 9999

local SEPARATOR = "\t"
local ROLE_LETTERS = {
	{ key = "tank", letter = "T" },
	{ key = "healer", letter = "H" },
	{ key = "dps", letter = "D" },
}
local ROLE_KEYS = { T = "tank", H = "healer", D = "dps" }
local STATUSES = { invited = true, declined = true, gone = true }
local UTF8_CHAR = "[\1-\127\194-\244][\128-\191]*"

local NOT_FOUND_WINDOW = 5
local WINDOW, MAX_IN_WINDOW = 2, 3

local recentlySent = {}
local handlers = {}
local heard = {}

function Comm.Clean(text, maxChars, maxBytes)
	if type(text) ~= "string" then
		return ""
	end
	text = text:gsub("|", ""):gsub("%c", "")
	local kept, chars, bytes = {}, 0, 0
	for char in text:gmatch(UTF8_CHAR) do
		if chars >= maxChars or (maxBytes and bytes + #char > maxBytes) then
			break
		end
		chars, bytes = chars + 1, bytes + #char
		kept[chars] = char
	end
	return table.concat(kept)
end

local function IsClass(token)
	return type(token) == "string"
		and type(RAID_CLASS_COLORS) == "table"
		and RAID_CLASS_COLORS[token] ~= nil
end

local function IsLevel(level)
	return type(level) == "number"
		and level >= 1
		and level <= GetMaxPlayerLevel()
		and level == math.floor(level)
end

local function IsItemLevel(itemLevel)
	return type(itemLevel) == "number"
		and itemLevel >= 1
		and itemLevel <= MAX_ITEM_LEVEL
		and itemLevel == math.floor(itemLevel)
end

local function IsLevelLimit(level)
	return level == 0 or IsLevel(level)
end

local function RoleLetters(roles)
	local letters = ""
	for _, entry in ipairs(ROLE_LETTERS) do
		if type(roles) == "table" and roles[entry.key] then
			letters = letters .. entry.letter
		end
	end
	return letters
end

local function Join(kind, ...)
	return table.concat({ tostring(Comm.VERSION), kind, ... }, SEPARATOR)
end

function Comm.Encode(kind, fields)
	fields = type(fields) == "table" and fields or {}
	if kind == "PING" or kind == "CANCEL" then
		return Join(kind)
	elseif kind == "PONG" then
		if fields.listed and IsLevelLimit(fields.minLevel) and IsLevelLimit(fields.maxLevel) then
			return Join(kind, "1", ("%d"):format(fields.minLevel), ("%d"):format(fields.maxLevel))
		end
		return Join(kind, fields.listed and "1" or "0")
	elseif kind == "STATUS" then
		return STATUSES[fields.status] and Join(kind, fields.status) or nil
	elseif kind == "APPLY" then
		local letters = RoleLetters(fields.roles)
		if not IsClass(fields.classFile) or not IsLevel(fields.level) or letters == "" then
			return nil
		end
		local zone = Comm.Clean(fields.zone, MAX_ZONE)
		local withoutNote =
			Join(kind, fields.classFile, ("%d"):format(fields.level), letters, zone, "")
		local itemLevel = ""
		if IsItemLevel(fields.itemLevel and math.floor(fields.itemLevel)) then
			itemLevel = SEPARATOR .. ("%d"):format(math.floor(fields.itemLevel))
		end
		return withoutNote
			.. Comm.Clean(fields.note, MAX_NOTE, MAX_BYTES - #withoutNote - #itemLevel)
			.. itemLevel
	end
	return nil
end

function Comm.SameName(a, b)
	local key = Key(a)
	return key ~= nil and key == Key(b)
end

function Comm.Send(target, kind, fields)
	local text = Comm.Encode(kind, fields)
	if not text or not Key(target) or not ns.Compat.IsForever() then
		return false
	end
	recentlySent[target] = GetTime()
	local result = C_ChatInfo.SendAddonMessage(Comm.PREFIX, text, "WHISPER", target)
	if result == false or (type(result) == "number" and result ~= 0) then
		return false
	end
	return true
end

local function HideNotFound(_, _, message)
	if type(message) ~= "string" or type(ERR_CHAT_PLAYER_NOT_FOUND_S) ~= "string" then
		return false
	end
	local now = GetTime()
	for name, when in pairs(recentlySent) do
		if now - when >= NOT_FOUND_WINDOW then
			recentlySent[name] = nil
		elseif message == ERR_CHAT_PLAYER_NOT_FOUND_S:format(name) then
			return true
		end
	end
	return false
end

function Comm.On(kind, handler)
	handlers[kind] = handler
end

local function TooMany(sender, kind, now)
	for key, entry in pairs(heard) do
		if now - entry.since >= WINDOW then
			heard[key] = nil
		end
	end
	local key = Key(sender) .. SEPARATOR .. kind
	local entry = heard[key]
	if not entry then
		heard[key] = { since = now, count = 1 }
		return false
	end
	entry.count = entry.count + 1
	return entry.count > MAX_IN_WINDOW
end

local function OnAddonMessage(prefix, text, channel, sender)
	if prefix ~= Comm.PREFIX or channel ~= "WHISPER" or not Key(sender) then
		return
	end
	if Comm.SameName(sender, UnitName("player")) then
		return
	end
	if
		C_FriendList.IsIgnored
		and (C_FriendList.IsIgnored(sender) or C_FriendList.IsIgnored(Ambiguate(sender, "none")))
	then
		return
	end
	local kind, fields = Comm.Decode(text)
	local handler = kind and handlers[kind]
	if not handler then
		return
	end
	local now = GetTime()
	if TooMany(sender, kind, now) then
		return
	end
	handler(sender, fields, now)
end

function Comm.Simulate(sender, text)
	local kind, fields = Comm.Decode(text)
	local handler = kind and handlers[kind]
	if not handler or not Key(sender) then
		return false
	end
	handler(sender, fields, GetTime())
	return true
end

local listener = CreateFrame("Frame")
listener:RegisterEvent("PLAYER_LOGIN")
listener:RegisterEvent("CHAT_MSG_ADDON")
listener:SetScript("OnEvent", function(_, event, ...)
	if not ns.Compat.IsForever() then
		return
	end
	if event == "PLAYER_LOGIN" then
		C_ChatInfo.RegisterAddonMessagePrefix(Comm.PREFIX)
		if
			type(ChatFrameUtil) == "table"
			and type(ChatFrameUtil.AddMessageEventFilter) == "function"
		then
			ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", HideNotFound)
		elseif type(ChatFrame_AddMessageEventFilter) == "function" then
			ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", HideNotFound)
		end
	elseif event == "CHAT_MSG_ADDON" then
		OnAddonMessage(...)
	end
end)

local function Split(text)
	local parts, from = {}, 1
	while true do
		local at = text:find(SEPARATOR, from, true)
		if not at then
			parts[#parts + 1] = text:sub(from)
			return parts
		end
		parts[#parts + 1] = text:sub(from, at - 1)
		from = at + 1
	end
end

function Comm.Decode(text)
	if type(text) ~= "string" or #text > MAX_BYTES then
		return nil
	end
	local parts = Split(text)
	if parts[1] ~= tostring(Comm.VERSION) then
		return nil
	end
	local kind = parts[2]
	if kind == "PING" or kind == "CANCEL" then
		return kind, {}
	elseif kind == "PONG" then
		if parts[3] ~= "1" and parts[3] ~= "0" then
			return nil
		end
		local minLevel, maxLevel
		if parts[4] ~= nil or parts[5] ~= nil then
			if not parts[4] or not parts[5] then
				return nil
			end
			minLevel = parts[4]:match("^%d%d?%d?$") and tonumber(parts[4])
			maxLevel = parts[5]:match("^%d%d?%d?$") and tonumber(parts[5])
			if
				not minLevel
				or not maxLevel
				or not IsLevelLimit(minLevel)
				or not IsLevelLimit(maxLevel)
			then
				return nil
			end
		end
		return kind, { listed = parts[3] == "1", minLevel = minLevel, maxLevel = maxLevel }
	elseif kind == "STATUS" then
		if not STATUSES[parts[3]] then
			return nil
		end
		return kind, { status = parts[3] }
	elseif kind == "APPLY" then
		local classFile, levelText, letters, zone, note =
			parts[3], parts[4], parts[5], parts[6], parts[7]
		if not note or not IsClass(classFile) then
			return nil
		end
		local level = levelText:match("^%d%d?%d?$") and tonumber(levelText)
		if not level or not IsLevel(level) then
			return nil
		end
		if not letters:match("^[THD]+$") or #letters > #ROLE_LETTERS then
			return nil
		end
		local roles = {}
		for letter in letters:gmatch(".") do
			roles[ROLE_KEYS[letter]] = true
		end
		local itemLevel
		if parts[8] ~= nil then
			itemLevel = parts[8]:match("^%d%d?%d?%d?$") and tonumber(parts[8])
			if not IsItemLevel(itemLevel) then
				return nil
			end
		end
		return kind,
			{
				classFile = classFile,
				level = level,
				itemLevel = itemLevel,
				roles = roles,
				zone = Comm.Clean(zone, MAX_ZONE),
				note = Comm.Clean(note, MAX_NOTE),
			}
	end
	return nil
end
