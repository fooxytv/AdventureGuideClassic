--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	The release notes behind the what's-new window, and when that window opens.

	data/WhatsNew.lua registers one entry per version:

		{ version = "1.11.0",
		  features = { { title = "...", text = "...", image = I.WhatsNew_Name } },
		  changes = { "...", "..." } }

	Versions are compared by number on their base -- "1.11.0-alpha.8ee50ae" is
	1.11.0 -- so every alpha of a release counts as that release, and "1.10.0" is
	newer than "1.9.2". Anything that does not read as X.Y.Z is treated as no
	version at all: it never errors and never opens the window.

	The last version the player has seen notes for is account-wide, in
	SavedVariables.WhatsNewSeen, as a base version. Services load before
	SavedVariables is bound, so the in-memory copy is the source of truth until it
	exists, as LootFilterService does it.
]]

WhatsNewService = { }

local entries = { }
local byVersion = { }
local seenInMemory = nil

-- {major, minor, patch} as numbers, or nil. A leading "v" (as on a tag) and a
-- "-alpha.x"/"-beta.x"/"+build" suffix are allowed; a fourth number is not.
function WhatsNewService.ParseVersion(s)
	if type(s) ~= "string" then return nil end
	local major, minor, patch, rest = s:match("^v?(%d+)%.(%d+)%.(%d+)(.*)$")
	if not major then return nil end
	if rest ~= "" and not rest:match("^[%-%+]") then return nil end
	return { tonumber(major), tonumber(minor), tonumber(patch) }
end

function WhatsNewService.BaseVersion(s)
	local p = WhatsNewService.ParseVersion(s)
	if not p then return nil end
	return ("%d.%d.%d"):format(p[1], p[2], p[3])
end

-- -1, 0 or 1 as a is older than, the same as, or newer than b. A version that
-- cannot be read sorts below every one that can, and two of them are equal.
function WhatsNewService.Compare(a, b)
	local pa, pb = WhatsNewService.ParseVersion(a), WhatsNewService.ParseVersion(b)
	if not pa or not pb then
		if pa then return 1 end
		if pb then return -1 end
		return 0
	end
	for i = 1, 3 do
		if pa[i] > pb[i] then return 1 end
		if pa[i] < pb[i] then return -1 end
	end
	return 0
end

-- The base of the loaded .toc's version, or nil when it cannot be read -- which
-- includes a packager token left unsubstituted.
function WhatsNewService.GetCurrentVersion()
	return WhatsNewService.BaseVersion(Compat.GetAddOnVersion())
end

--[[
	Adds entries. Each is stored under its base version, with features and changes
	defaulting to empty lists; one that is not a table or has no readable version
	is skipped. A version registered twice keeps the later entry.
]]
function WhatsNewService.Register(list)
	if type(list) ~= "table" then return end
	for _, entry in ipairs(list) do
		local base = type(entry) == "table" and WhatsNewService.BaseVersion(entry.version)
		if base then
			local stored = {
				version = base,
				features = type(entry.features) == "table" and entry.features or { },
				changes = type(entry.changes) == "table" and entry.changes or { },
			}
			if byVersion[base] then
				for i, existing in ipairs(entries) do
					if existing.version == base then
						table.remove(entries, i)
						break
					end
				end
			end
			byVersion[base] = stored
			entries[#entries + 1] = stored
		end
	end
	table.sort(entries, function(a, b)
		return WhatsNewService.Compare(a.version, b.version) > 0
	end)
end

-- Every entry, newest first. A fresh list, so a caller may keep or reorder it.
function WhatsNewService.GetEntries()
	local copy = { }
	for i, entry in ipairs(entries) do copy[i] = entry end
	return copy
end

function WhatsNewService.GetEntry(version)
	local base = WhatsNewService.BaseVersion(version)
	return base and byVersion[base] or nil
end

function WhatsNewService.GetSeenVersion()
	if SavedVariables and SavedVariables.WhatsNewSeen ~= nil then
		return SavedVariables.WhatsNewSeen
	end
	return seenInMemory
end

-- Records the base of version as seen. A version that cannot be read is ignored.
function WhatsNewService.MarkSeen(version)
	local base = WhatsNewService.BaseVersion(version)
	if not base then return end
	seenInMemory = base
	if SavedVariables then
		SavedVariables.WhatsNewSeen = base
	end
end

-- Forgets the seen version, so the next login counts as a first install. For
-- testing (AGC_WhatsNewReset); nothing in normal play calls it.
function WhatsNewService.ResetSeen()
	seenInMemory = nil
	if SavedVariables then
		SavedVariables.WhatsNewSeen = nil
	end
end

--[[
	The entry to open at login, or nil. Opens only when the setting is on, the
	current version can be read and has notes, and the player has not seen notes
	for this version or a newer one. First install (nothing seen) counts as new.
	Asking does not mark anything seen; the caller does that when it shows them.
]]
function WhatsNewService.ShouldShowOnLogin()
	if not SettingsService.GetWhatsNewOnUpdate() then return nil end
	local current = WhatsNewService.GetCurrentVersion()
	if not current then return nil end
	local entry = byVersion[current]
	if not entry then return nil end
	local seen = WhatsNewService.GetSeenVersion()
	if seen ~= nil and WhatsNewService.Compare(seen, current) >= 0 then return nil end
	return entry
end
