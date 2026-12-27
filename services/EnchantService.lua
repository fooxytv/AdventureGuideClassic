--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

EnchantService = { }

--[[
	Equipped gear with no enchant, for a reminder card on Suggested Content.

	The enchant is the second field of the equipped item's link -- item:id:enchant:...
	-- so nothing is scanned, no tooltip is read and nothing is asked of the server.
	A bare item writes that field empty on the modern client and as 0 on older ones;
	both read as none.

	It is a reminder only: it never touches an instance's score.
]]

--[[
	The slots that count, in paper-doll order, tagged per client the way loot is.

	Head and shoulders never. Their enchants are librams and arcanums on Era and
	Forever and reputation rewards on TBC: earned rather than bought or crafted, which
	is not something to nag a player about. Legs on TBC only, where leg armour and
	spellthread are crafted; on Era and Forever leg enchants are librams too. Rings
	only on TBC, and only for a character whose Enchanting reaches the first ring
	enchant (360). The ranged slot never. The off hand only when it holds a weapon or
	a shield -- a held-in-off-hand item takes no enchant. A two-hander fills the main
	hand and leaves the off hand empty, so it counts once without anything special
	here.
]]
local SLOTS = {
	{ slot = 15, name = "cloak" },
	{ slot = 5, name = "chest" },
	{ slot = 9, name = "bracers" },
	{ slot = 10, name = "gloves" },
	{ slot = 7, name = "legs", filter = "tbc" },
	{ slot = 8, name = "boots" },
	{ slot = 16, name = "main hand" },
	{ slot = 17, name = "off hand", offHand = true },
	{ slot = 11, name = "first ring", filter = "tbc", ring = true },
	{ slot = 12, name = "second ring", filter = "tbc", ring = true },
}

local RING_SKILL = 360

--[[
	Below the cap, only gear worth the gold: rare or better, and needing a level
	within five of the character's. Gear about to be replaced is not worth a nag.
]]
local RARE = 3
local NEAR_LEVELS = 5

local OFF_HAND_TAKES_ENCHANT = {
	INVTYPE_WEAPON = true,
	INVTYPE_WEAPONOFFHAND = true,
	INVTYPE_SHIELD = true,
}

-- A fishing pole is a two-handed weapon to the client, and not worth an enchant.
local WEAPON_CLASS, FISHING_POLE = 2, 20

local function OnThisClient(entry)
	return AdventureGuideNavigationService.ShouldIncludeLootItem({
		id = entry.slot,
		filter = entry.filter,
	})
end

local function ItemIDOf(link)
	return tonumber(link:match("item:(%-?%d+)"))
end

-- The enchant id, 0 for none: an empty field and a 0 both mean bare.
local function EnchantOf(link)
	return tonumber(link:match("item:%-?%d+:(%-?%d*)")) or 0
end

--[[
	What one evaluation needs to know about the character, read once rather than per
	slot. The Enchanting rank is read only if a ring slot asks, which is only on TBC.
]]
local function Context()
	local level = Compat.GetPlayerLevel()
	local context = {
		getLink = GetInventoryItemLink,
		level = level,
		atCap = level >= Compat.GetMaxPlayerLevel(),
	}
	function context.CanEnchantRings()
		if context.ringSkill == nil then
			local rank = ProfessionService and ProfessionService.GetRank("Enchanting")
			context.ringSkill = (rank or 0) >= RING_SKILL
		end
		return context.ringSkill
	end
	return context
end

-- Whether a slot is missing an enchant worth having, why, and the item's link.
local function Verdict(entry, context)
	if not OnThisClient(entry) then return false, "not counted on this client" end
	if entry.ring and not context.CanEnchantRings() then
		return false, ("needs Enchanting %d"):format(RING_SKILL)
	end
	local link = context.getLink("player", entry.slot)
	if not link then return false, "empty" end
	local itemID = ItemIDOf(link)
	if not itemID then return false, "unreadable link", link end
	if EnchantOf(link) ~= 0 then return false, "enchanted", link end

	local equipLoc, classID, subclassID = Compat.GetEquipLoc(itemID)
	if entry.offHand and not OFF_HAND_TAKES_ENCHANT[equipLoc or ""] then
		return false, ("no enchant, but %s is not a weapon or shield"):format(
			tostring(equipLoc or "an unknown item")), link
	end
	if classID == WEAPON_CLASS and subclassID == FISHING_POLE then
		return false, "no enchant, but a fishing pole", link
	end
	if context.atCap then return true, "no enchant, at the level cap", link end

	-- Below the cap the item's own data decides, and an uncached item is skipped
	-- rather than nagged about.
	local quality = Compat.GetItemQuality(itemID)
	local required = Compat.GetItemRequiredLevel(itemID)
	if not (quality and required) then return false, "item not cached yet", link end
	if quality < RARE then return false, "no enchant, but below rare quality", link end
	if required < context.level - NEAR_LEVELS then
		return false, ("no enchant, but it needs level %d, more than %d below yours"):format(
			required, NEAR_LEVELS), link
	end
	return true, ("no enchant, rare or better and needs level %d"):format(required), link
end

--[[
	Every counted slot whose item has no enchant and is worth one, as
	{ { slot, slotName, itemLink } } in paper-doll order. Empty on a client with no
	GetInventoryItemLink. Read fresh each time: at most ten links the client
	already holds, so there is nothing to cache or go stale.
]]
function EnchantService.Missing()
	local found = { }
	local context = Context()
	if not context.getLink then return found end
	for _, entry in ipairs(SLOTS) do
		local counts, _, link = Verdict(entry, context)
		if counts then
			found[#found + 1] = { slot = entry.slot, slotName = entry.name, itemLink = link }
		end
	end
	return found
end

local listeners = { }

function EnchantService.RegisterChangeListener(listener)
	if type(listener) == "function" then
		table.insert(listeners, listener)
	end
end

--[[
	Gear changing changes the answer, and so does a level, which moves the cap and the
	five-level window. Listeners redraw; nothing here fires an event, so a redraw
	cannot come back round.

	Enchanting an item that stays worn is not an equipment change, so
	UNIT_INVENTORY_CHANGED is listened for too. That one is raised for every unit in
	sight and several times for one change, so only the player's is passed on, and
	nothing is debounced here: the one listener, the Suggested Content page, is
	SuggestionService.CoalescedRequest, which makes a burst one redraw and does
	nothing while the page is not shown. A listener that redraws at once would need
	its own.
]]
local eventFrame = CreateFrame("Frame")
Compat.RegisterEvents(eventFrame, "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
	"UNIT_INVENTORY_CHANGED")
eventFrame:SetScript("OnEvent", function(_, event, unit)
	if event == "UNIT_INVENTORY_CHANGED" and unit ~= "player" then return end
	for _, listener in ipairs(listeners) do
		listener()
	end
end)

--[[
	/run AGC_DebugEnchants() -- every slot, whether it counts as missing an enchant,
	and why.
]]
local function DebugEnchants()
	local prefix = "|cff00ff00[AGC Enchants]|r"
	local context = Context()
	if not context.getLink then
		print(prefix, "This client has no GetInventoryItemLink, so nothing is checked.")
		return
	end
	for _, entry in ipairs(SLOTS) do
		local counts, reason, link = Verdict(entry, context)
		print(prefix, counts and "|cffff5555missing|r" or "fine", entry.name, link or "",
			"--", reason)
	end
	print(prefix, #EnchantService.Missing() .. " slot(s) missing an enchant.")
end

_G.AGC_DebugEnchants = DebugEnchants
