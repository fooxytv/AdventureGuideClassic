--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

SuggestionService = { }

--[[
	What to do next, ranked.

	Retail answers this with C_AdventureJournal, which exists on no client this
	addon runs on, so the ranking is ours. It is built from three things the guide
	already knows -- the player's level against the instance's, what they have
	beaten, and what they are still hunting -- and deliberately from nothing else.

	A score rather than tiers. Tiers were the first attempt and they rank badly:
	putting "has a wishlist item" above everything means one item parked in Molten
	Core outranks the dungeon a level-20 player should actually be in. A score lets
	a wishlist pull content up without letting it ignore the level entirely.

	Lower is better throughout, so the sort reads like a distance.
]]

--[[
	How far outside the recommended band the player is, in levels. Zero anywhere
	inside it, so every well-matched instance ties and the other terms decide.
]]
local function LevelDistance(instance, playerLevel)
	local range = instance.levelRange
	if not range then return nil end
	local low, high = range[1], range[2]
	if playerLevel < low then return low - playerLevel end
	if playerLevel > high then return playerLevel - high end
	return 0
end

--[[
	What an instance with no level range scores.

	Forever's eleven instances have none -- AtlasLoot has never heard of them and
	nothing in the client records one -- so they cannot be placed against the
	player at all. Twelve puts them below anything that fits and above content the
	player has outgrown by a wide margin, which is the honest position for "we do
	not know": offerable, never confidently first.
]]
local UNKNOWN_LEVEL_DISTANCE = 12

-- Beaten everything here. Not hidden, because a player may want the loot again,
-- but far enough down that it never leads.
local CLEARED_PENALTY = 25

-- A small pull toward somewhere new, enough to break a tie between two instances
-- that fit equally well and no more.
local UNVISITED_BONUS = 2

-- Each still-wanted item pulls an instance up a level's worth of fit, to a limit.
-- Five items is already a reason to go; fifty is not ten times the reason.
local WANTED_WEIGHT = 3
local WANTED_CAP = 5

--[[
	An open quest pulls an instance up too, a little less hard than a wanted item.

	Deliberately less: a wishlist entry is loot the player went and chose, where a
	dungeon quest is one the game handed out. Capped for the same reason as the
	loot -- Blackrock Depths has a dozen, and twelve is not twelve times the reason
	to go.
]]
local QUEST_WEIGHT = 2
local QUEST_CAP = 4

--[[
	Drops that would be an upgrade, the weakest pull of all: inferred from item level
	rather than chosen, so one wishlist item outweighs three of them. Capped like the
	rest, and low enough that a raid the player is far below cannot use upgrades to
	jump the dungeon they belong in -- four levels' worth at most.
]]
local UPGRADE_WEIGHT = 1
local UPGRADE_CAP = 4

--[[
	Which instances have their upgrades counted at all.

	Counting reads every drop's item level, and for an item the client has not
	cached that read is a request to the server, so counting every instance on a
	first open asked about several hundred items at once. Only content the player
	could sensibly run is worth the question: inside the band or within three levels
	of it, which at the cap is the raids and the cap dungeons. An instance with no
	band -- Forever's own -- is counted at the cap only, which is where its unknown
	position puts it. Anything else scores no upgrades and asks about nothing.
]]
local UPGRADE_NEAR = 3

--[[
	Saved to a raid this week and cleared it: nothing to be had there until it resets,
	so it sinks as far as a cleared instance does, for the same reason. A lockout with
	bosses still up is somewhere to go back to, so it takes no penalty; one whose
	progress the client does not report is treated as cleared, as before progress
	was read.
]]
local SAVED_PENALTY = 25

local function WorthCountingUpgrades(instance, playerLevel)
	local distance = LevelDistance(instance, playerLevel)
	if distance then return distance <= UPGRADE_NEAR end
	return playerLevel >= Compat.GetMaxPlayerLevel()
end

--[[
	Items still wanted, by the instance they were taken from.

	Keyed on the instance *name*, because that is all a wishlist entry stores.
	RepairSources exists for the same reason and fixes the entries that recorded
	"Unknown" before the loot rows carried their boss.
]]
local function WantedByInstance()
	local counts, samples = { }, { }
	if not WishlistService then return counts, samples end
	for _, data in ipairs(WishlistService.GetAllItems()) do
		local name = data.sourceInstance
		if name and WishlistService.IsWanted(data.itemID) then
			counts[name] = (counts[name] or 0) + 1
			samples[name] = samples[name] or data
		end
	end
	return counts, samples
end

--[[
	Bosses beaten, read from ProgressService rather than DiscoveryService.

	GetProgress answers about *discovery* and returns the total twice while that
	mode is off, which would make every instance look finished to this.
]]
local function DefeatedCount(instance)
	local defeated = 0
	for _, encounter in ipairs(InstanceService.GetEncounters(instance)) do
		if ProgressService.IsDefeated(instance.name, encounter) then
			defeated = defeated + 1
		end
	end
	return defeated
end

--[[
	Quests here that are still worth walking in with, and one of them to name.

	Still worth it means: not already handed in, and not above the player's level,
	since a quest that cannot be picked up yet is not a reason to go now. The
	faction filter is QuestService's own, so a Horde player is never pulled toward
	an Alliance quest.

	Quest data ships for Era's nineteen dungeons, so most instances answer zero and
	the term simply drops out of their score. That includes every raid and every TBC
	dungeon, which is a gap in the data rather than a judgement about them.
]]
local function OutstandingQuests(instance, playerLevel)
	if not QuestService then return 0, nil end
	local count, sample = 0, nil
	for _, quest in ipairs(QuestService.GetQuests(instance.name)) do
		local reachable = not quest.minLevel or playerLevel >= quest.minLevel
		if reachable and QuestService.GetState(quest.id) ~= "completed" then
			count = count + 1
			sample = sample or quest
		end
	end
	return count, sample
end

local function PlayerLevel()
	-- Through Compat so the tuner's pretend level reaches the ranking.
	return Compat.GetPlayerLevel()
end

--[[
	Which of the four things to say about an instance. SuggestionService.Describe
	turns this into the card's headline, so the choice is testable without frames.
]]
local function KindFor(wanted, defeated, total)
	if wanted > 0 then return "wishlist" end
	if defeated == 0 then return "unvisited" end
	if defeated < total then return "partial" end
	return "cleared"
end

--[[
	Every instance this client shows, dungeons then raids. Both lists are already
	filtered for the client and the season by InstanceService, so this is only
	putting them end to end.
]]
local function AllInstances()
	local instances = { }
	for _, dungeon in ipairs(InstanceService.GetDungeons()) do
		table.insert(instances, dungeon)
	end
	for _, raid in ipairs(InstanceService.GetRaids()) do
		table.insert(instances, raid)
	end
	return instances
end

-- Raids by name, because an entry carries the instance table and not which list
-- it came out of. ui/Suggest.lua works the same question out the same way.
local function RaidNames()
	local names = { }
	for _, raid in ipairs(InstanceService.GetRaids()) do
		names[raid.name] = true
	end
	return names
end

--[[
	The other side's instance, which is the same argument as the door below.
	Ragefire Chasm is inside Orgrimmar and the Stockade inside Stormwind, so
	offering one to the wrong faction is offering somewhere that cannot be walked
	into -- and Ragefire outranked everything for a level-13 Alliance player,
	because on the numbers alone it is a perfect fit.

	`side` is QuestService's own tag and means the same here. Nil is either side,
	which is every instance but those two: the filter only excludes what is
	genuinely locked, and is deliberately not a guess about where a faction is
	welcome. Browsing is untouched -- the journal still lists both, as retail's
	does; this is only about what the addon *recommends*.
]]
local function WrongFaction(instance)
	return instance.side ~= nil and instance.side ~= UnitFactionGroup("player")
end

--[[
	Every instance this character could walk into today, ranked.

	An instance the player is too low for is left out rather than ranked badly.
	"Suggested content" that cannot be entered is not a suggestion, and the door is
	the one number that is not a matter of taste. An instance with no minLevel --
	Forever's -- has no door to fail, so it stays.
]]
function SuggestionService.GetRanked()
	local playerLevel = PlayerLevel()
	local counts, samples = WantedByInstance()
	local raids = RaidNames()
	local ranked = { }
	-- Read once here rather than once per instance by StationsFor.
	local ranks = ProfessionService and ProfessionService.Get()

	for _, instance in ipairs(AllInstances()) do
		local total = #InstanceService.GetEncounters(instance)
		local locked = instance.minLevel and playerLevel < instance.minLevel
		if total > 0 and not locked and not WrongFaction(instance) then
			local wanted = counts[instance.name] or 0
			local defeated = DefeatedCount(instance)
			local distance = LevelDistance(instance, playerLevel) or UNKNOWN_LEVEL_DISTANCE
			local score = distance
			if defeated >= total then
				score = score + CLEARED_PENALTY
			elseif defeated == 0 then
				score = score - UNVISITED_BONUS
			end
			score = score - math.min(wanted, WANTED_CAP) * WANTED_WEIGHT
			local quests, questSample = OutstandingQuests(instance, playerLevel)
			score = score - math.min(quests, QUEST_CAP) * QUEST_WEIGHT
			-- Zero on a client with no item-level API, so the term drops out there,
			-- and zero without asking for anything far outside the band.
			local upgrades, upgradeItem = 0, nil
			if UpgradeService and WorthCountingUpgrades(instance, playerLevel) then
				upgrades, upgradeItem = UpgradeService.CountForInstance(instance)
			end
			score = score - math.min(upgrades, UPGRADE_CAP) * UPGRADE_WEIGHT
			-- Raids only. nil on a client with no saved-instance API, so neither the
			-- field nor the penalty exists there.
			local lockout = raids[instance.name] and LockoutService
				and LockoutService.Get(instance.name)
			if lockout and lockout.saved and not ((lockout.bossesLeft or 0) > 0) then
				score = score + SAVED_PENALTY
			end
			table.insert(ranked, {
				instance = instance,
				name = instance.name,
				kind = KindFor(wanted, defeated, total),
				score = score,
				wanted = wanted,
				wantedItem = samples[instance.name],
				quests = quests,
				questName = questSample and questSample.name,
				upgrades = upgrades,
				upgradeItem = upgradeItem,
				saved = lockout and lockout.saved,
				resetsIn = lockout and lockout.resetsIn,
				bossesLeft = lockout and lockout.bossesLeft,
				-- Stations the character can use here. A line on the card, not a
				-- score term: a station is a reason to visit, not to run the place.
				stations = ProfessionService and ProfessionService.StationsFor(instance, ranks) or { },
				defeated = defeated,
				total = total,
				levelRange = instance.levelRange,
			})
		end
	end

	-- Name breaks ties, so the order is stable rather than dependent on which way
	-- the instance lists happened to be built.
	table.sort(ranked, function(a, b)
		if a.score ~= b.score then return a.score < b.score end
		return a.name < b.name
	end)
	return ranked
end

--[[
	The top few, for the three panes the tab draws. Asking for more than there are
	returns what there is rather than padding.
]]
function SuggestionService.GetTop(count)
	local ranked = SuggestionService.GetRanked()
	local top = { }
	for index = 1, math.min(count or 3, #ranked) do
		top[index] = ranked[index]
	end
	return top
end
--[[
	The next instance that opens up, for the "coming up" pane.

	GetRanked deliberately leaves out anything the player is too low to enter, so
	the three panes can only ever show today. That makes the door the one thing the
	tab never mentions, and the door is the most useful thing to know at level 22:
	Scarlet Monastery is four levels away.

	The lowest minLevel above the player, name breaking a tie so the pane does not
	swap between two dungeons that unlock together. An instance with no minLevel --
	Forever's have none -- has no door to be waiting at, so it is not a candidate.
]]
function SuggestionService.GetNextUnlock()
	local playerLevel = PlayerLevel()
	local best
	for _, instance in ipairs(AllInstances()) do
		local minLevel = instance.minLevel
		if #InstanceService.GetEncounters(instance) > 0 and minLevel and minLevel > playerLevel
				and (not best or minLevel < best.minLevel
					or (minLevel == best.minLevel and instance.name < best.instance.name)) then
			best = { instance = instance, minLevel = minLevel }
		end
	end
	if not best then return nil end
	return {
		instance = best.instance,
		name = best.instance.name,
		kind = "locked",
		unlockLevel = best.minLevel,
		total = #best.instance,
		defeated = 0,
		levelRange = best.instance.levelRange,
	}
end

--[[
	What the pane beside the big one holds: reminders, content the ranking cannot
	offer. See GetReminders, at the bottom of this file.

	Deliberately not the second-ranked suggestion. That pane is read next to the
	big one rather than after it, so repeating the same list there wastes the only
	other place on the page -- and the big pane's arrows move it alone.
]]

-- An entry shown as another kind of card: the same instance and reasons, its own
-- kind, so the view words it as that card.
local function AsCard(entry, kind)
	local card = { }
	for key, value in pairs(entry) do card[key] = value end
	card.kind = kind
	return card
end

--[[
	The best-ranked raid not saved this week with something to go for: a wishlist
	item or an upgrade. Nothing on a client that cannot say what is saved, because
	"not saved this week" would be a claim the client never backed.
]]
local function LockoutCard(ranked, raids)
	if not (LockoutService and LockoutService.IsAvailable()) then return nil end
	for _, entry in ipairs(ranked) do
		if raids[entry.name] and entry.saved == false
				and ((entry.wanted or 0) > 0 or (entry.upgrades or 0) > 0) then
			return AsCard(entry, "lockout")
		end
	end
	return nil
end

--[[
	The station cards: one per dungeon with a station this character can use, on the
	ranked entry for that dungeon so the card carries the same reasons as its own. One
	per dungeon rather than one per station, because Blackrock Depths has both the
	Black Anvil and the Black Forge: two cards there would be the same place twice, and
	the card already names the second station as one of its lines. The first usable
	station in the data's order leads. A dungeon not in the ranking gets no card -- it
	is then not somewhere this character can walk into.
]]
local function StationCards(ranked)
	local cards = { }
	if not ProfessionService then return cards end
	local done = { }
	for _, usable in ipairs(ProfessionService.UsableStations()) do
		local name = usable.instance.name
		if not done[name] then
			done[name] = true
			for _, entry in ipairs(ranked) do
				if entry.name == name then
					local card = AsCard(entry, "station")
					card.station = usable.station
					cards[#cards + 1] = card
					break
				end
			end
		end
	end
	return cards
end

--[[
	The enchant card: the equipped slots missing an enchant worth having
	(EnchantService.Missing). Not about an instance, so it has no name, and it is
	never part of the ranking.
]]
local function EnchantCard()
	if not EnchantService then return nil end
	local missing = EnchantService.Missing()
	if #missing == 0 then return nil end
	return { kind = "enchant", title = "Enchants", missing = missing }
end

--[[
	What a card says, as lines, within what its pane can hold.

	The words used to live in ui/Suggest.lua, beside the frames. They moved here when
	a card could carry more reasons than its pane has room for: which reasons survive
	is a decision, and a decision is tested without frames like the rest of this file.
	The view only joins the lines.

	How much a pane holds was measured off the layout, in lines of SystemFont_Med1
	(about 13pt, with 2pt spacing, so about 15pt a line):

	- small: the description starts about 52pt down a 161pt pane and the button
	  sits at 108, so three lines, at 240pt wide.
	- large: five lines between the title and the reward ring, at 264pt wide.

	A sentence wider than the pane wraps, and is counted from its length rather
	than measured, since measuring needs a font string. The estimate is deliberately
	pessimistic: 7.5pt a character, where mixed-case English in that face averages
	under 7, so a line holds 32 characters on a small pane and 35 on the large. A
	sentence over that wraps, and a wrapped sentence is charged a line per (width
	less six characters), the six standing in for the word pushed down at each
	break. So every long sentence costs at least two.

	The reasons are offered in priority order and each is kept only if it fits what
	is left, so a long one gives way to a shorter one after it rather than taking
	the pane: the card's own headline (what kind of card it is), its lockout
	status, then the wishlist, upgrades, quests, crafting stations, and the level
	range last.
]]
local CHAR_WIDTH = 7.5
local WRAP_SLACK = 6

SuggestionService.TEXT_BUDGETS = {
	small = { lines = 3, width = 240 },
	large = { lines = 5, width = 264 },
}

local function LineCost(text, perLine)
	local length = #text
	if length <= perLine then return 1 end
	return math.ceil(length / (perLine - WRAP_SLACK))
end

--[[
	"3 slots are missing an enchant: cloak, bracers, main hand." Worded to fit a small
	pane on its own, since it is the enchant card's only line: when every slot named
	would not fit, the tail is counted instead -- "cloak, chest, bracers, gloves and 6 more."
]]
local function EnchantLine(missing)
	local names = { }
	for index, row in ipairs(missing or { }) do names[index] = row.slotName end
	local count = #names
	if count == 0 then return nil end
	local lead = count == 1 and "1 slot is missing an enchant: "
		or ("%d slots are missing an enchant: "):format(count)
	local small = SuggestionService.TEXT_BUDGETS.small
	local perLine = math.floor(small.width / CHAR_WIDTH)
	local text = lead .. table.concat(names, ", ") .. "."
	for shown = count - 1, 1, -1 do
		if LineCost(text, perLine) <= small.lines then break end
		text = ("%s%s and %d more."):format(lead, table.concat(names, ", ", 1, shown),
			count - shown)
	end
	return text
end

local function WantedLine(count)
	return count == 1 and "A wishlist item drops here."
		or ("%d wishlist items drop here."):format(count)
end

--[[
	"Saved. 3 bosses left." while some are up this lockout; otherwise "Saved. Resets
	in 2 days." -- days while there are some, then hours.
]]
local function SavedLine(seconds, bossesLeft)
	if bossesLeft and bossesLeft > 0 then
		return bossesLeft == 1 and "Saved. 1 boss left."
			or ("Saved. %d bosses left."):format(bossesLeft)
	end
	seconds = seconds or 0
	local days = math.floor(seconds / 86400)
	if days >= 2 then return ("Saved. Resets in %d days."):format(days) end
	if days == 1 then return "Saved. Resets in 1 day." end
	local hours = math.ceil(seconds / 3600)
	if hours > 1 then return ("Saved. Resets in %d hours."):format(hours) end
	if hours == 1 then return "Saved. Resets within the hour." end
	return "Saved this week."
end

-- The one line that says what kind of card this is.
local function Headline(entry)
	local kind = entry.kind
	if kind == "wishlist" then return WantedLine(entry.wanted) end
	-- The right-hand card at the cap: a raid this character could walk into this week.
	if kind == "lockout" then return "Not saved this week." end
	-- The right-hand card for a crafter: the station leads, and is not repeated below.
	if kind == "station" then return entry.station and entry.station.text or nil end
	-- The enchant card is about gear, not a place, and this is all it says.
	if kind == "enchant" then return EnchantLine(entry.missing) end
	-- The door, which is the one thing the other panes never mention: they only ever
	-- show what can be entered today.
	if kind == "locked" then return ("Opens at level %d."):format(entry.unlockLevel or 0) end
	if kind == "unvisited" then return "You have never set foot in here." end
	if kind == "partial" then
		return ("%d of %d bosses defeated."):format(entry.defeated, entry.total)
	end
	return ("All %d bosses defeated."):format(entry.total)
end

-- Every reason the card could give, most useful first.
local function Reasons(entry)
	local reasons = { }
	local function add(text)
		if text then reasons[#reasons + 1] = text end
	end
	add(Headline(entry))
	-- A raid this character is saved to says so, whichever card it is on.
	if entry.saved then add(SavedLine(entry.resetsIn, entry.bossesLeft)) end
	-- Said here for every card but the wishlist one, whose headline it already is.
	if entry.kind ~= "wishlist" and (entry.wanted or 0) > 0 then
		add(WantedLine(entry.wanted))
	end
	local upgrades = entry.upgrades or 0
	if upgrades == 1 then
		add("An upgrade for you drops here.")
	elseif upgrades > 1 then
		add(("%d upgrades for you drop here."):format(upgrades))
	end
	--[[
		The quests, named when there is one of them. A single quest's name is the
		useful thing to say; nine names would be the pane's whole contents, so those
		are counted instead.
	]]
	local quests = entry.quests or 0
	if quests == 1 and entry.questName then
		add(("Quest to pick up: %s."):format(entry.questName))
	elseif quests == 1 then
		add("One quest here is still open.")
	elseif quests > 1 then
		add(("%d quests here are still open."):format(quests))
	end
	for _, station in ipairs(entry.stations or { }) do
		if station ~= entry.station then add(station.text) end
	end
	-- An instance with no range -- Forever's -- simply has one line fewer.
	local range = entry.levelRange
	if range then
		add(range[1] == range[2] and ("Level %d."):format(range[1])
			or ("Levels %d to %d."):format(range[1], range[2]))
	end
	return reasons
end

--[[
	The lines for one card on a pane of `size` ("small" or "large"), and how many
	lines of the pane's budget they take.
]]
function SuggestionService.Describe(entry, size)
	local budget = SuggestionService.TEXT_BUDGETS[size] or SuggestionService.TEXT_BUDGETS.small
	local perLine = math.floor(budget.width / CHAR_WIDTH)
	local lines, used = { }, 0
	for _, text in ipairs(Reasons(entry)) do
		local cost = LineCost(text, perLine)
		if used + cost <= budget.lines then
			lines[#lines + 1] = text
			used = used + cost
		end
	end
	return lines, used
end

--[[
	Whether a card carries the round Find group icon beside its ring: a wishlist entry,
	or a raid's lockout card while the raid is not saved, on a client where
	Compat.FindGroup can do something. That last test is Compat.CanFindGroup, which is
	Compat.PlanFindGroup's own "anything at all?" without its activity read -- the
	icon is decided on every refill, and the activity list is only read on a hover or
	a click. Pure, so it is asserted without frames.
]]
function SuggestionService.OffersFindGroup(entry)
	local instance = entry and entry.instance
	local name = type(instance) == "table" and instance.name
	if type(name) ~= "string" or name == "" then return false end
	local kind = entry.kind
	if kind ~= "wishlist" and not (kind == "lockout" and not entry.saved) then return false end
	return Compat.CanFindGroup() and true or false
end

--[[
	Which reminder a card is, for telling two apart: its kind and its instance. The
	carousel follows the card it is showing by this across a refresh, and GetReminders
	never holds two with the same one.
]]
function SuggestionService.ReminderKey(entry)
	if not entry then return nil end
	return tostring(entry.kind) .. ":" .. tostring(entry.name or "")
end

--[[
	Where the carousel stands in `reminders`, given the position it had, the key of
	the card it was showing (nil after an arrow, which asks for a position outright),
	and whether the reader has stepped it since the page was opened.

	Not stepped: the first card, always. The first card is the best reminder, and
	until the reader has chosen another one a better reminder arriving later -- the
	server's lockout answer putting a lockout card at the front, say -- is what they
	should see, not whatever happened to be first a moment ago.

	Stepped: a redraw comes often -- the wishlist, gear, lockouts and item data all
	trigger one -- and must not throw the reader back to the first card. So the card
	being shown is followed to wherever it now sits; if it has gone, the position is
	kept, clamped to the list, so a list that shrank under it lands on its last card
	rather than on nothing.

	0 for an empty list. Pure, so it is asserted without frames.
]]
function SuggestionService.ReminderPosition(reminders, position, shownKey, stepped)
	local count = #reminders
	if count == 0 then return 0 end
	if not stepped then return 1 end
	if shownKey then
		for index, entry in ipairs(reminders) do
			if SuggestionService.ReminderKey(entry) == shownKey then return index end
		end
	end
	position = math.floor(tonumber(position) or 1)
	return math.min(math.max(position, 1), count)
end

--[[
	How specific each kind of reminder is about its instance, for OneCardPerInstance.
	A lockout card says the most (go this week, and why), a station card names
	something to do there, the unlock a door; any other card is the instance's plain
	ranked entry, a fallback.
]]
local SPECIFICITY = { lockout = 4, station = 3, locked = 2 }

--[[
	`cards` with no instance twice. Where two kinds name the same instance -- the
	runner-up and a station card both Blackrock Depths -- the more specific one stays
	where it stands and the other goes; between equals the first stays. A card with
	no instance, the enchant card, is always kept. Pure, so it is asserted without
	frames.
]]
function SuggestionService.OneCardPerInstance(cards)
	local best = { }
	for _, card in ipairs(cards) do
		local name = card.name
		if name then
			local rank = SPECIFICITY[card.kind] or 1
			if not best[name] or rank > best[name].rank then
				best[name] = { rank = rank, card = card }
			end
		end
	end
	local kept = { }
	for _, card in ipairs(cards) do
		if not card.name or best[card.name].card == card then
			kept[#kept + 1] = card
		end
	end
	return kept
end

--[[
	Every reminder for the right-hand carousel, best first. The carousel replaced a
	single card that showed whichever of these won by priority, so nothing is hidden
	now because something else won the slot -- and the first is exactly what that card
	showed, so the page opens as it did.

	- Levelling: what is next to unlock -- or, past the last door, the best-ranked
	  raid, else the runner-up -- then a card for each dungeon with a station the
	  character can use. The lockout card is for the cap only: a levelling character
	  is not choosing between this week's raids.
	- At the level cap (Compat's, not a number here): the lockout card -- the
	  best-ranked raid the character is not saved to this week and has a reason to
	  run -- then the station cards, the unlock if there somehow is one, and the
	  best-ranked raid unless the lockout card is already that raid. The runner-up
	  only when there is nothing else.
	- At any level, last: the enchant card, when equipped gear worth enchanting has
	  none.

	No two share an instance: where two would, the more specific card stays
	(OneCardPerInstance). Takes the ranked list rather than asking for it again,
	because the caller has just built one.
]]
function SuggestionService.GetReminders(ranked)
	ranked = ranked or SuggestionService.GetRanked()

	local reminders = { }
	local function add(card)
		if card then reminders[#reminders + 1] = card end
	end

	local unlock = SuggestionService.GetNextUnlock()
	local atCap = PlayerLevel() >= Compat.GetMaxPlayerLevel()
	local raids = RaidNames()
	local bestRaid
	for _, entry in ipairs(ranked) do
		if raids[entry.name] then
			bestRaid = entry
			break
		end
	end

	if atCap then
		add(LockoutCard(ranked, raids))
		for _, card in ipairs(StationCards(ranked)) do add(card) end
		add(unlock)
		-- Dropped below when the lockout card is already this raid.
		add(bestRaid)
		if #reminders == 0 then add(ranked[2]) end
	else
		add(unlock or bestRaid or ranked[2])
		for _, card in ipairs(StationCards(ranked)) do add(card) end
	end

	-- Last at any level: gear, not somewhere to go, so it never leads.
	add(EnchantCard())

	return SuggestionService.OneCardPerInstance(reminders)
end

-- The carousel's first card: what the page shows before any arrow is pressed.
function SuggestionService.GetCompanion(ranked)
	return SuggestionService.GetReminders(ranked)[1]
end

--[[
	A redraw request for the page that coalesces a burst into one redraw.

	One change reaches the page several ways: gear changing is heard by both
	UpgradeService and EnchantService, and an equipment-set swap raises
	PLAYER_EQUIPMENT_CHANGED once per slot, so a single swap asked for a couple of
	dozen full redraws. Each of those ranks every instance.

	So a request while one is already waiting adds nothing, and the redraw happens
	once the burst has had REFRESH_DELAY to finish. Nothing is asked for, or drawn,
	while `isVisible()` says no -- `IsVisible` rather than `IsShown`, because the page
	stays shown inside a closed journal -- and that loses nothing, because opening the
	page redraws it. Returns the request function.
]]
local REFRESH_DELAY = 0.15

function SuggestionService.CoalescedRequest(isVisible, refresh, delay)
	local pending = false
	return function()
		if pending or not isVisible() then return end
		pending = true
		C_Timer.After(delay or REFRESH_DELAY, function()
			pending = false
			if isVisible() then refresh() end
		end)
	end
end
