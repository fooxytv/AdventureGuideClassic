--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

UpgradeService = { }

--[[
	Which drops would be an upgrade for this character, for Suggested Content.

	A simple, explainable rule rather than stat weights. An item counts when:

	- the journal's own loot filter would show it (LootFilterService.PassesFilter),
	- the character can use it: weapon proficiency, shields and relics from
	  LootFilterService.IsUsableByPlayer, and for armour the type the class should be
	  wearing at this level (GetMaxArmor) rather than anything it could put on -- a
	  Warrior is not told a cloth robe is an upgrade,
	- the character is high enough level to equip it,
	- it is not already worn, in any slot, nor a wishlist item marked obtained,
	- and its item level beats what is worn in that slot. Rings and trinkets are
	  held against the weaker of the pair; an empty slot is beaten by anything.

	Unknown is skipped, never guessed: an item the client has not cached, a worn item
	it has not cached, or a client with no item-level API at all. On that last kind of
	client nothing counts and the page is what it was before upgrades existed. When a
	skipped item's data arrives the counts are dropped and listeners told, so the
	page fills in instead of staying at zero.

	The hands are where "beats what is worn" needs a decision, so these are the ones
	made, each leaning towards not calling something an upgrade:

	- A two-hander must beat both hands it would empty -- the better of main and off
	  hand, so a 1H at 50 with a shield at 55 needs a two-hander above 55.
	- While a two-hander is worn, no one-hander, shield or off-hand item counts. The
	  swap would leave a hand empty, and item level cannot say whether that is better.
	- A one-hander is held against the main hand, or for a class that dual wields and
	  has a weapon in the off hand, against the weaker of the two.
	- An off-hand item only counts against the same kind of off hand (a shield against
	  a shield) or an empty one. Off-hand weapons need Dual Wield, and held items
	  (orbs, tomes) are for casters and healers only.
	- The ranged slot compares within a family -- bow, gun and crossbow; thrown;
	  wand; relic -- and an empty one takes only the family the class uses there.
]]

local ITEM_CLASS_ARMOR = 4
local ARMOR_CLOTH, ARMOR_PLATE = 1, 4

local MAIN_HAND, OFF_HAND = 16, 17

-- Where a piece of gear is worn, by inventory slot. Rings and trinkets have two.
-- Shirts, tabards, bags and ammunition are deliberately missing: they have no item
-- level worth comparing.
local SLOTS = {
	INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
	INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 },
	INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
	INVTYPE_HAND = { 10 }, INVTYPE_CLOAK = { 15 },
	INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
	INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
	INVTYPE_RELIC = { 18 },
}

-- What goes in the hands, which the rules above treat separately.
local HAND_KIND = {
	INVTYPE_2HWEAPON = "twohand",
	INVTYPE_WEAPON = "onehand",
	INVTYPE_WEAPONMAINHAND = "mainhand",
	INVTYPE_WEAPONOFFHAND = "weapon",
	INVTYPE_SHIELD = "shield",
	INVTYPE_HOLDABLE = "holdable",
}

-- What a worn off-hand item is, so a candidate is compared with its own kind.
local OFF_HAND_KIND = {
	INVTYPE_WEAPON = "weapon", INVTYPE_WEAPONOFFHAND = "weapon",
	INVTYPE_SHIELD = "shield", INVTYPE_HOLDABLE = "holdable",
}

--[[
	Who can hold a weapon in each hand, and from what level: Dual Wield is trained at
	10 by Rogues and 20 by Warriors and Hunters. Shamans only get it from a TBC talent
	the addon cannot see, so they are left out rather than guessed at.
]]
local DUAL_WIELD_LEVEL = { ROGUE = 10, WARRIOR = 20, HUNTER = 20 }

--[[
	Who an off-hand "held" item (INVTYPE_HOLDABLE: orbs, tomes) is for. The loot
	filter lets every class see one, which is right for browsing, but as an upgrade
	it is a caster's or healer's piece: a Warrior's empty off hand is not improved by
	an orb. LootFilterService has no caster table to reuse, so the classes are named
	here -- every class with a healing or caster role on these clients.
]]
local HOLDABLE_CLASSES = {
	PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, SHAMAN = true, PALADIN = true,
}

--[[
	The ranged slot holds several kinds of thing, and item level only compares within
	a kind: a thrown weapon is not an upgrade over a Hunter's bow, whatever its level.
	So a candidate counts against a worn item of the same family, or against an empty
	slot when the family is the one the class uses there -- a Hunter's ranged weapon
	is a bow, gun or crossbow, never a thrown one, while a Warrior or Rogue pulls with
	either. An unknown class has no family, so nothing counts in the slot for it.
]]
local RANGED_SLOT = 18
local ITEM_CLASS_WEAPON = 2
local BOW, GUN, CROSSBOW, WAND = 2, 3, 18, 19
local LAUNCHERS = { [BOW] = true, [GUN] = true, [CROSSBOW] = true }

local RANGED_FAMILIES = {
	HUNTER = { launcher = true },
	WARRIOR = { launcher = true, thrown = true },
	ROGUE = { launcher = true, thrown = true },
	PRIEST = { wand = true }, MAGE = { wand = true }, WARLOCK = { wand = true },
	PALADIN = { relic = true }, DRUID = { relic = true }, SHAMAN = { relic = true },
}

local function RangedFamily(equipLoc, classID, subclassID)
	if equipLoc == "INVTYPE_RELIC" then return "relic" end
	if equipLoc == "INVTYPE_THROWN" then return "thrown" end
	if classID == ITEM_CLASS_WEAPON then
		if subclassID == WAND then return "wand" end
		if LAUNCHERS[subclassID] then return "launcher" end
	end
	return nil
end

local LOOT_KEYS = { "loot", "sharedLoot", "rareLoot", "veryRareLoot", "extremelyRareLoot" }

local verdicts = { }
local counts = { }
local signature
local listeners = { }

--[[
	Asking the server, kept to a trickle.

	Reading an uncached item's level is a request to the server, and a first open of
	Suggested Content at the cap reaches hundreds of items. So at most REQUEST_BUDGET
	requests are out at once; an item past that waits its turn, reported as not
	known yet, and is asked about once earlier answers free the budget. A request
	not answered within REQUEST_TIMEOUT seconds is given up on, so a server that
	never answers cannot hold the budget for ever.

	An item's answer refreshes the page once, never twice. Without that, an item the
	server answers while still giving no item level would be asked about again on the
	redraw, answered again, and redraw again, for as long as the page is open.

	None of this is cleared by Invalidate: it is about the client's item cache, which
	does not change when the character does.
]]
local REQUEST_BUDGET = 20
local REQUEST_TIMEOUT = 10
local GAVE_UP = "gave up"

local asked = { }      -- itemID -> GetTime() of the request, while unanswered
local settled = { }    -- itemID -> true once answered or found cached; GAVE_UP if timed out
local notified = { }   -- itemID -> true once its answer has refreshed the page

local function PlayerClass()
	return select(2, UnitClass("player"))
end

local function PlayerLevel()
	-- Through Compat so the tuner's pretend level reaches this as it does the ranking.
	return Compat.GetPlayerLevel()
end

--[[
	Everything a verdict depends on besides the items themselves. When it changes the
	cache is stale, which catches a loot-filter change or a pretend level without each
	of those having to tell this service about it.
]]
local function CurrentSignature()
	local difficulty = SavedVariables and InstanceService.GetDifficulty() or "normal"
	return table.concat({
		tostring(PlayerLevel()), tostring(PlayerClass()),
		tostring(LootFilterService.GetClassFilter()),
		tostring(LootFilterService.GetArmorFilter()),
		tostring(LootFilterService.GetPinnedFilter()),
		tostring(difficulty),
	}, "|")
end

function UpgradeService.Invalidate()
	verdicts = { }
	counts = { }
	signature = nil
end

-- Forget every request made, as a fresh login would. For tests.
function UpgradeService.ResetRequests()
	asked = { }
	settled = { }
	notified = { }
end

local function CheckSignature()
	local current = CurrentSignature()
	if current ~= signature then
		UpgradeService.Invalidate()
		signature = current
	end
end

function UpgradeService.RegisterChangeListener(listener)
	if type(listener) == "function" then
		table.insert(listeners, listener)
	end
end

--[[
	Drop what is stale and tell the page, once, shortly after the last of a burst.
	Equipping fires one event per slot and a cold cache answers one item at a time,
	so redrawing on each would redraw dozens of times for one change.

	How much is stale depends on what happened. Equipment or level changes every
	verdict. Item data arriving changes only the verdicts of the items that arrived,
	plus the pending ones -- an item that was waiting its turn to be asked, or one
	whose worn counterpart was not cached -- since the answer may be what they were
	waiting for. Every settled verdict is kept, so a wave of answers does not make
	the page re-judge hundreds of items it already had answers for. The counts are
	always dropped; rebuilding them from kept verdicts is cheap.
]]
local changeScheduled = false
local retryScheduled = false
local fullChange = false
local arrived = { }

local function Changed(full)
	if full then
		UpgradeService.Invalidate()
	else
		for itemID in pairs(arrived) do
			verdicts[itemID] = nil
		end
		for itemID, verdict in pairs(verdicts) do
			if verdict.pending then verdicts[itemID] = nil end
		end
		counts = { }
	end
	arrived = { }
	for _, listener in ipairs(listeners) do
		listener()
	end
end

local function ScheduleChanged(full)
	if full then fullChange = true end
	if changeScheduled then return end
	changeScheduled = true
	C_Timer.After(0.5, function()
		changeScheduled = false
		local wasFull = fullChange
		fullChange = false
		Changed(wasFull)
	end)
end

-- Requests still out, giving up on any older than the timeout.
local function InFlight()
	local now, count = GetTime(), 0
	for itemID, at in pairs(asked) do
		if now - at > REQUEST_TIMEOUT then
			asked[itemID] = nil
			settled[itemID] = GAVE_UP
		else
			count = count + 1
		end
	end
	return count
end

--[[
	An item's level and required level, within the request budget. The third return
	is true when the item was not read at all because the budget is spent; a retry
	is then queued, so the items left waiting are reached even if no answer ever
	comes. `free` is for what the character is wearing: a handful of items, nearly
	always cached, that every verdict needs.

	An item given up on is still read, outside the budget and without being counted
	as asked again: the client may have cached it since with the answer never heard,
	and returning early here left it unknown until a /reload. Once the read succeeds
	it is settled like any other. If it is still uncached the read asks the server
	again, outside the budget -- but only when its verdict is re-judged, which is
	once per change rather than once per draw.
]]
local function ReadItem(itemID, free)
	if not (settled[itemID] or asked[itemID] or free) and InFlight() >= REQUEST_BUDGET then
		if not retryScheduled then
			retryScheduled = true
			C_Timer.After(REQUEST_TIMEOUT, function()
				retryScheduled = false
				Changed()
			end)
		end
		return nil, nil, true
	end
	local level = Compat.GetItemLevel(itemID)
	local required = Compat.GetItemRequiredLevel(itemID)
	if level and (required or free) then
		asked[itemID] = nil
		settled[itemID] = true
	elseif not settled[itemID] and not asked[itemID] then
		asked[itemID] = GetTime()
	end
	return level, required
end

--[[
	The item level of what is worn in a slot: 0 for an empty slot, nil when the worn
	item is not cached yet (and it is then waited for), plus the worn item's equipLoc,
	classID and subclassID.
]]
local function Worn(slot)
	local itemID = GetInventoryItemID("player", slot)
	if not itemID then return 0, nil end
	local level = ReadItem(itemID, true)
	if not level then return nil, nil end
	return level, Compat.GetEquipLoc(itemID)
end

--[[
	Whether the character already has this very item: worn in any slot, or a wishlist
	item the wishlist has already marked obtained. A worn ring or trinket would
	otherwise be held against the weaker of its pair -- itself or its partner -- and
	be called an upgrade over the partner. Bags are not searched; the wishlist's own
	mark is the only record of ownership the addon keeps without scanning them.
]]
local FIRST_SLOT, LAST_SLOT = 1, 19

local function AlreadyHave(itemID)
	for slot = FIRST_SLOT, LAST_SLOT do
		if GetInventoryItemID("player", slot) == itemID then return true end
	end
	return WishlistService.IsObtained(itemID) == true
end

local function CanDualWield(class, level)
	local from = DUAL_WIELD_LEVEL[class]
	return from ~= nil and level >= from
end

--[[
	The item level a candidate has to beat, or nil and why not. See the header for
	the rules about hands.
]]
local function Baseline(item, class, level)
	local equipLoc = item.equipLoc
	local slots = SLOTS[equipLoc]
	if slots and slots[1] == RANGED_SLOT then
		local family = RangedFamily(equipLoc, item.classID, item.subclassID)
		local worn, wornLoc, wornClass, wornSubclass = Worn(RANGED_SLOT)
		if not worn then return nil, "the worn item is not cached yet" end
		if not wornLoc then
			local families = RANGED_FAMILIES[class]
			if not (family and families and families[family]) then
				return nil, "not this class's kind of ranged item"
			end
			return 0
		end
		if family == nil or family ~= RangedFamily(wornLoc, wornClass, wornSubclass) then
			return nil, "a different kind of ranged item is worn"
		end
		return worn
	end
	if slots then
		local lowest
		for _, slot in ipairs(slots) do
			local worn = Worn(slot)
			if not worn then return nil, "the worn item is not cached yet" end
			if not lowest or worn < lowest then lowest = worn end
		end
		return lowest
	end

	local kind = HAND_KIND[equipLoc]
	local mainLevel, mainLoc = Worn(MAIN_HAND)
	local offLevel, offLoc = Worn(OFF_HAND)
	if not mainLevel or not offLevel then return nil, "the worn weapon is not cached yet" end

	if kind == "twohand" then
		return math.max(mainLevel, offLevel)
	end
	if mainLoc == "INVTYPE_2HWEAPON" then
		return nil, "a two-hander is worn"
	end
	if kind == "onehand" then
		if CanDualWield(class, level) and OFF_HAND_KIND[offLoc] == "weapon" then
			return math.min(mainLevel, offLevel)
		end
		return mainLevel
	end
	if kind == "mainhand" then
		return mainLevel
	end
	-- An off-hand item: a weapon, a shield or something held.
	local wornKind = OFF_HAND_KIND[offLoc]
	if wornKind and wornKind ~= kind then
		return nil, "a different kind of off-hand is worn"
	end
	return offLevel
end

local function CanUse(item, class, level)
	if item.equipLoc == "INVTYPE_WEAPONOFFHAND" and not CanDualWield(class, level) then
		return false
	end
	if item.equipLoc == "INVTYPE_HOLDABLE" and not HOLDABLE_CLASSES[class] then
		return false
	end
	local isBodyArmour = item.classID == ITEM_CLASS_ARMOR
		and item.subclassID and item.subclassID >= ARMOR_CLOTH and item.subclassID <= ARMOR_PLATE
		and item.equipLoc ~= "INVTYPE_CLOAK"
	if isBodyArmour then
		-- An unknown class has no armour type to want, so nothing counts for it.
		return LootFilterService.GetMaxArmor(class, level) == item.subclassID
	end
	return LootFilterService.IsUsableByPlayer(item, class, level)
end

--[[
	Whether one item is an upgrade, why, and by how many item levels. The cheap
	static checks come first so the item-level reads -- which ask the server for an
	uncached item -- are only made for gear this character could actually wear.
]]
local function Judge(itemID)
	local equipLoc, classID, subclassID = Compat.GetEquipLoc(itemID)
	if not equipLoc then return false, "no item data on this client" end
	if not (SLOTS[equipLoc] or HAND_KIND[equipLoc]) then return false, "not gear worth comparing" end

	local item = { itemId = itemID, classID = classID, subclassID = subclassID, equipLoc = equipLoc }
	if not LootFilterService.PassesFilter(item) then return false, "hidden by the loot filter" end

	local class, level = PlayerClass(), PlayerLevel()
	if not CanUse(item, class, level) then return false, "not for this class or level" end
	if AlreadyHave(itemID) then return false, "already worn or obtained" end

	local itemLevel, required, waiting = ReadItem(itemID)
	if waiting then return false, "waiting its turn to be asked for" end
	if not itemLevel or not required then return false, "not cached yet" end
	if required > level then return false, ("needs level %d"):format(required) end

	local baseline, why = Baseline(item, class, level)
	if not baseline then return false, why end
	if itemLevel <= baseline then
		return false, ("item level %d, not above %d"):format(itemLevel, baseline)
	end
	return true, ("item level %d over %d"):format(itemLevel, baseline), itemLevel - baseline
end

--[[
	The reasons that are about item data not being here yet rather than about the
	item. A verdict with one of these is pending: it is judged again whenever any
	item's data arrives, where a settled verdict is kept (see Changed).
]]
local PENDING_REASONS = {
	["waiting its turn to be asked for"] = true,
	["not cached yet"] = true,
	["the worn item is not cached yet"] = true,
	["the worn weapon is not cached yet"] = true,
}

local function Verdict(itemID)
	local cached = verdicts[itemID]
	if not cached then
		local isUpgrade, reason, margin = Judge(itemID)
		cached = { isUpgrade = isUpgrade, reason = reason, margin = margin or 0,
			pending = PENDING_REASONS[reason] == true }
		verdicts[itemID] = cached
	end
	return cached
end

function UpgradeService.IsUpgrade(itemID)
	if not itemID then return false end
	CheckSignature()
	return Verdict(itemID).isUpgrade == true
end

-- Every item an instance drops on this client, once each, in boss order. Undiscovered
-- bosses give nothing, through GetEncounterLoot, so this reveals no more than the
-- journal does.
local function InstanceItems(instance)
	local items, seen = { }, { }
	for _, encounter in ipairs(InstanceService.GetEncounters(instance)) do
		local loot = AdventureGuideNavigationService.GetEncounterLoot(encounter, instance.name)
		for _, key in ipairs(LOOT_KEYS) do
			for _, itemID in ipairs(loot[key] or { }) do
				if not seen[itemID] then
					seen[itemID] = true
					items[#items + 1] = itemID
				end
			end
		end
	end
	return items
end

--[[
	How many upgrades an instance drops, and the best of them -- the biggest step up
	in item level, the first such in boss order on a tie -- for the reward ring.

	A count is only as good as the bosses it was made from: InstanceItems gives
	nothing for a boss not yet discovered, so the count is kept with how many of the
	instance's bosses were discovered when it was made and made again when that
	changes -- a boss met, or discovery mode switched. That is per instance, which is
	why it is here and not in the signature: meeting one boss re-counts one instance.
]]
function UpgradeService.CountForInstance(instance)
	if type(instance) ~= "table" then return 0, nil end
	CheckSignature()
	local discovered = DiscoveryService.GetProgress(instance)
	local cached = counts[instance]
	if not cached or cached.discovered ~= discovered then
		local count, best, bestMargin = 0, nil, 0
		for _, itemID in ipairs(InstanceItems(instance)) do
			local verdict = Verdict(itemID)
			if verdict.isUpgrade then
				count = count + 1
				if verdict.margin > bestMargin then
					best, bestMargin = itemID, verdict.margin
				end
			end
		end
		cached = { count = count, best = best, discovered = discovered }
		counts[instance] = cached
	end
	return cached.count, cached.best
end

--[[
	Item data arriving for something that was skipped as uncached is the one event
	that changes a count without the character doing anything, so it is the one that
	has to be listened for or the page would sit at zero. Both item events, for the
	reason ui/Loot.lua gives: which one a client raises is not something to guess.

	Only an answer to a request of ours counts, and only once per item (see the
	budget above). A failed answer still frees the budget, so it refreshes too: the
	items waiting their turn are asked about on the redraw.
]]
local eventFrame = CreateFrame("Frame")
Compat.RegisterEvents(eventFrame, "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
	"GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT")
eventFrame:SetScript("OnEvent", function(_, event, itemID)
	if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
		if not itemID or notified[itemID] then return end
		if not (asked[itemID] or settled[itemID] == GAVE_UP) then return end
		notified[itemID] = true
		asked[itemID] = nil
		settled[itemID] = true
		arrived[itemID] = true
		ScheduleChanged(false)
		return
	end
	-- Equipment or level: every verdict depends on those.
	ScheduleChanged(true)
end)

-- The pinned filter reads the wishlist, so a wishlist change can change a verdict.
WishlistService.RegisterChangeListener(function()
	UpgradeService.Invalidate()
end)

--[[
	/run AGC_DebugUpgrades() -- every item the selected instance drops, and why it
	does or does not count as an upgrade for this character.
]]
local function DebugUpgrades()
	local instance = AdventureGuideNavigationService.GetInstance()
	local prefix = "|cff00ff00[AGC Upgrades]|r"
	if not instance then
		print(prefix, "Select an instance in the journal first.")
		return
	end
	CheckSignature()
	local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	for _, itemID in ipairs(InstanceItems(instance)) do
		local verdict = Verdict(itemID)
		local name = getInfo and getInfo(itemID)
		print(prefix, (verdict.isUpgrade and "|cff00ff00yes|r" or "no"),
			itemID, name or "", "--", verdict.reason)
	end
	local count, best = UpgradeService.CountForInstance(instance)
	print(prefix, instance.name .. ":", count, "upgrade(s), best", tostring(best))
end

_G.AGC_DebugUpgrades = DebugUpgrades
