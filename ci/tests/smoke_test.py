#!/usr/bin/env python3
"""Load and exercise the addon against a stubbed WoW client.

luacheck parses and check_globals approximates; this runs. It catches the failures
neither can see -- load order mistakes, indexing a nil table, an API branch that was
never taken -- which otherwise only appear after a /reload in game.

Files are read out of Main.xml rather than the .toc, because the .toc lists only
Main.xml. Script and Include elements are followed recursively, so a file is covered
the moment it is wired into the load order.

The addon is loaded once per client. That is the point: the stub owns GetBuildInfo,
WOW_PROJECT_ID and whether C_Seasons exists, so Era, SoD, BCC and Forever can each be
checked here instead of on four machines. Every Compat regression this project has
shipped was a wrong answer to one of those.

Scope: Compat, services/ and data/. The ui/ layer additionally needs ScrollUtil,
CreateDataProvider and CreateScrollBoxListLinearView in the stub.

    python ci/tests/smoke_test.py

Requires: pip install lupa
"""

import re
import sys
from pathlib import Path

try:
    from lupa import LuaRuntime
except ImportError:
    print("smoke_test: lupa is not installed (pip install lupa) - skipping.")
    sys.exit(0)

ROOT = Path(__file__).resolve().parents[2]
STUB = Path(__file__).with_name("wow_stub.lua")
ADDON = "AdventureGuideClassic"

# ui/ needs a widget surface this stub does not carry yet; the rest load the addon's
# own entry point as the client would. SlashCommands, Bindings, Main and Probe are
# wiring for a running client rather than logic worth asserting on.
#
# The embedded libraries are skipped for the same reason as ui/ and not because they
# are third party: they want the client's string aliases and its frame API from their
# first line, and stubbing that to load code we do not maintain would test the stub.
# lib/TomCats still loads -- GlobalFacade is the thing under test.
SKIP = (
    "ui/",
    "lib/LibStub/",
    "lib/CallbackHandler-1.0/",
    "lib/LibDataBroker-1.1/",
    "lib/LibDBIcon-1.0/",
    "SlashCommands.lua",
    "Bindings.lua",
    "Main.lua",
    "Probe.lua",
)

failures = []


# The widget layer, loaded on top of the addon rather than as part of it. These
# files are under ui/ and so skipped above, but only their Construct functions need
# a real frame, and Construct is not called here -- IsTypeFor needs nothing at all.
# Order follows ui/UI.xml, because each type registers itself as it loads and
# GetTypeForContent returns the first match.
WIDGET_FILES = (
    "ui/widgets/Widgets.lua",
    "ui/widgets/WidgetTypeMixin.lua",
    "ui/widgets/CollapsibleSectionWidgetTypeMixin.lua",
    "ui/widgets/Root.lua",
    "ui/widgets/Text.lua",
    "ui/widgets/Heading.lua",
    "ui/widgets/Role.lua",
    "ui/widgets/Section.lua",
    "ui/widgets/Spell.lua",
    "ui/widgets/Ability.lua",
    "ui/widgets/NPC.lua",
)

# ui/UI.lua, loaded the same way and for the same reason: the component registry
# needs nothing but the one CreateFrame the stub already answers, and the order its
# two Init passes run in is not something an in-game look checks cheaply. Getting it
# wrong took the whole journal out -- the landing tab's click reached a component
# registered after it, before that component had built anything.
REGISTRY_FILES = ("ui/UI.lua",)


def check(name, actual, expected):
    if actual != expected:
        failures.append(f"{name}: expected {expected!r}, got {actual!r}")
        print(f"    FAIL {name}: expected {expected!r}, got {actual!r}")
    else:
        print(f"    ok   {name} = {actual!r}")


def xml_files(xml_path, seen):
    """Lua files reachable from an XML file, in load order, following Includes."""
    out = []
    text = xml_path.read_text(encoding="utf-8", errors="replace")
    base = xml_path.parent
    for kind, raw in re.findall(
        r'<(Script|Include)\s+file="([^"]+)"', text, re.IGNORECASE
    ):
        rel = raw.replace("\\", "/")
        # The addon's XML names files from the addon root, not from the including
        # file's own directory -- services/Services.xml says "services/Instance.lua".
        # Root first, then relative, so either convention resolves.
        target = (ROOT / rel).resolve()
        if not target.exists():
            target = (base / rel).resolve()
        try:
            key = target.relative_to(ROOT).as_posix()
        except ValueError:
            continue
        if key in seen:
            continue
        seen.add(key)
        if kind.lower() == "include":
            if target.exists():
                out.extend(xml_files(target, seen))
        else:
            out.append(key)
    return out


def addon_files():
    files = xml_files(ROOT / "Main.xml", set())
    return [f for f in files if not any(f.startswith(s) or f == s for s in SKIP)]


def load_addon(lua, files):
    """Load every file, reproducing the global facade's environment semantics."""
    lua.execute("__ns = {}")

    make_chunk = lua.eval(
        'function(src, name, env)'
        '  if env then return assert(load(src, name, "t", env)) end'
        '  return assert(load(src, name))'
        'end'
    )

    facade = None
    loaded = 0
    for rel in files:
        source = (ROOT / rel).read_text(encoding="utf-8", errors="replace")
        chunk = make_chunk(source, "@" + rel, facade)
        chunk(ADDON, lua.globals().__ns)
        loaded += 1

        # GlobalFacade.lua builds the table and exports SetupGlobalFacade. Calling it
        # here lets the stubbed setfenv capture the real table, which then becomes the
        # _ENV for every later file -- exactly what setfenv(2, globalFacade) does. So
        # the addon's own facade is under test rather than a copy of it.
        if facade is None and rel.endswith("GlobalFacade.lua"):
            lua.execute("__ns.SetupGlobalFacade()")
            facade = lua.globals().__CapturedFacade
            if facade is None:
                raise SystemExit("smoke_test: could not capture the global facade")
    return facade, loaded


def load_widgets(lua, facade):
    """Load the widget types and the UI registry into the same facade environment."""
    make_chunk = lua.eval(
        'function(src, name, env) return assert(load(src, name, "t", env)) end'
    )
    for rel in WIDGET_FILES + REGISTRY_FILES:
        source = (ROOT / rel).read_text(encoding="utf-8", errors="replace")
        make_chunk(source, "@" + rel, facade)(ADDON, lua.globals().__ns)


# Asserted in Lua and handed back as plain values, so nothing depends on how lupa
# marshals a table whose __index falls through to _G.
#
# Loaded with the facade as its environment, exactly like an addon file: Compat and
# the services are on the facade, not in _G, so a chunk compiled against _G would
# find every one of them nil.
PROBE = """
    -- Stands in for Main.lua, which binds SavedVariables on ADDON_LOADED. Services
    -- load before that, so this is the state they are actually called in. Note that
    -- InstanceService.GetExpansionFilter indexes SavedVariables unguarded, unlike
    -- LootFilterService, so without this the first GetDungeons() call errors.
    SavedVariables = SavedVariables or {}

    local out = {}
    out.flavor = Compat.flavor
    out.tocVersion = Compat.tocVersion
    out.isForever = Compat.isForever and 1 or 0
    out.isTBC = Compat.isTBC and 1 or 0
    out.isClassicLine = Compat.isClassicLine and 1 or 0
    out.isEraClient = Compat.isEraClient and 1 or 0
    out.isVanillaLoot = Compat.isVanillaLoot and 1 or 0
    out.isSoD = Compat.IsSoD() and 1 or 0
    out.isEra = Compat.IsEra() and 1 or 0
    out.season = Compat.GetActiveSeason()
    out.combatLogAvailable = Compat.IsEventAvailable("COMBAT_LOG_EVENT_UNFILTERED") and 1 or 0
    -- Exercises both Compat.GetSpellInfo branches: C_Spell on Forever, the global on
    -- the Classic line. One shape for every client would leave one branch dead.
    local spellName, spellIcon = Compat.GetSpellInfo(123)
    out.spellName = spellName or "nil"
    out.spellIcon = spellIcon or 0

    out.tabTemplate = Compat.TabButtonTemplate
    -- The template Compat picks must actually exist on the client it picked it for.
    out.tabTemplateExists = _G[Compat.TabButtonTemplate] ~= nil and 1 or 0
    out.dungeons = #InstanceService.GetDungeons()
    out.raids = #InstanceService.GetRaids()
    out.instances = #InstanceService.GetAllInstances()

    --[[
        Forever's own raids, by name, in each list that matters: the journal's raid
        list, and the client list that kill detection and the tracker read. Both
        must name them on Forever and on nothing else -- "forever" is an unknown tag
        to the Era-side filter, which shows unknown tags, so the order of the checks
        in ShouldIncludeInstance is all that keeps them off Era, SoD and BCC.
    ]]
    local FOREVER_RAIDS = { "Hyjal Summit", "The Barrow Deeps" }
    local function NamesIn(list)
        local present, found = { }, { }
        for _, instance in ipairs(list) do present[instance.name] = true end
        for _, name in ipairs(FOREVER_RAIDS) do
            if present[name] then found[#found + 1] = name end
        end
        return table.concat(found, ",")
    end
    out.foreverRaidsListed = NamesIn(InstanceService.GetRaids())
    out.foreverRaidsClient = NamesIn(InstanceService.GetClientRaids())
    local hyjal, hyjalIsRaid = InstanceService.FindClientInstance("Hyjal Summit")
    out.foreverRaidResolves = (hyjal and hyjalIsRaid) and 1 or 0

    -- A boss tag is read by IsEncounterIncluded, which treats anything it does not
    -- recognise as "on every client". So a misspelt tag ("foverer") silently shows a
    -- boss everywhere; name any such encounter here so CI fails on it.
    local badTags = { }
    for _, instance in ipairs(InstanceService.GetAllInstances()) do
        for _, encounter in ipairs(instance) do
            for _, key in ipairs({ "filter", "seasonFilter" }) do
                local tag = encounter[key]
                if tag ~= nil and tag ~= "all" and tag ~= "forever" and tag ~= "noforever" then
                    badTags[#badTags + 1] = instance.name .. "/" .. tostring(encounter.name)
                        .. ":" .. tostring(tag)
                end
            end
        end
    end
    out.badEncounterTags = table.concat(badTags, ",")

    -- Listed dungeons with a quest the stub's Alliance player can take. A quest file
    -- registered under a name no instance carries would not be counted.
    out.questDungeons = 0
    for _, dungeon in ipairs(InstanceService.GetDungeons()) do
        if QuestService.HasQuests(dungeon.name) then
            out.questDungeons = out.questDungeons + 1
        end
    end

    --[[
        Burning Crusade dungeon quests. Every client loads every quest file, so the
        service answers for Hellfire Ramparts on all five; what differs by client is
        whether the dungeon is listed at all, which takes the journal browsing
        Burning Crusade as well as the client being one.

        A quest file is tied to its instance by name alone. One registered under a
        name no instance carries -- Magisters' Terrace for our Magister's Terrace --
        loads without a word and its tab stays empty, so every name is looked up.
    ]]
    do
        local function ids(quests)
            local parts = { }
            for _, quest in ipairs(quests) do parts[#parts + 1] = tostring(quest.id) end
            return table.concat(parts, ",")
        end
        local factionWas = _G.UnitFactionGroup
        out.tbcQuestsAlliance = ids(QuestService.GetQuests("Hellfire Ramparts"))
        _G.UnitFactionGroup = function() return "Horde", "Horde" end
        out.tbcQuestsHorde = ids(QuestService.GetQuests("Hellfire Ramparts"))
        _G.UnitFactionGroup = factionWas

        local filterWas = SavedVariables.ExpansionFilter
        SavedVariables.ExpansionFilter = "tbc"
        out.tbcQuestDungeons = 0
        for _, dungeon in ipairs(InstanceService.GetDungeons()) do
            -- Forever lists its own dungeons whatever the journal is browsing.
            if dungeon.seasonFilter == "tbc" and QuestService.HasQuests(dungeon.name) then
                out.tbcQuestDungeons = out.tbcQuestDungeons + 1
            end
        end
        SavedVariables.ExpansionFilter = filterWas

        --[[
            Search is not the service: it returns a quest only when this client
            lists the quest's instance, as it does for an instance or its loot. A
            Burning Crusade quest is found on the TBC client with the journal
            browsing Burning Crusade and nowhere else, a Forever quest on Forever
            alone, and a Deadmines quest wherever The Deadmines is listed.
        ]]
        local function searched(text)
            local parts = { }
            for _, result in ipairs(SearchService.SearchQuests(text)) do
                parts[#parts + 1] = result.sourceName .. ":" .. result.quest.id
                    .. ":" .. ((result.instance == InstanceService.FindFilteredInstance(result.sourceName)) and 1 or 0)
            end
            return table.concat(parts, ",")
        end
        out.searchEraQuest = searched("red silk bandanas")
        out.searchForeverQuest = searched("a bit of wet work")
        out.searchTbcQuestBrowsingClassic = searched("weaken the ramparts")
        SavedVariables.ExpansionFilter = "tbc"
        out.searchTbcQuest = searched("weaken the ramparts")
        out.searchEraQuestBrowsingTbc = searched("red silk bandanas")
        SavedVariables.ExpansionFilter = filterWas

        local orphans, seen = { }, { }
        for _, entry in ipairs(QuestService.GetAllQuests()) do
            if not seen[entry.instanceName] then
                seen[entry.instanceName] = true
                if not InstanceService.GetInstanceByName(entry.instanceName) then
                    orphans[#orphans + 1] = entry.instanceName
                end
            end
        end
        table.sort(orphans)
        out.questFilesWithoutInstance = table.concat(orphans, ",")
    end

    -- One item per tag, so the filter's verdict per client is visible at a glance.
    local encounter = { loot = {
        { id = 1, filter = "all" },
        { id = 2, filter = "era" },
        { id = 3, filter = "sod" },
        { id = 4, filter = "classic" },
        { id = 5, filter = "tbc" },
        { id = 6, filter = "forever" },
        { id = 7, filter = "restricted" },
    } }
    local kept = {}
    for _, id in ipairs(AdventureGuideNavigationService.GetEncounterLoot(encounter).loot) do
        kept[#kept + 1] = tostring(id)
    end
    out.loot = table.concat(kept, ",")

    --[[
        Every ability entry in the data has to be claimed by a widget type. Root.lua
        calls SetContents on whatever GetTypeForContent hands back, so an unclaimed
        entry is a Lua error in the journal rather than a gap in the panel -- which
        is what kept the Abilities tab switched off.

        Counted under both expansion filters: GetDungeons hides the TBC instances
        under "classic" and the Era ones under "tbc", so one pass sees half the
        data.
    ]]
    local claimed, unclaimed, miscast = 0, 0, 0
    local previousFilter = SavedVariables.ExpansionFilter
    for _, expansionFilter in ipairs({ "classic", "tbc" }) do
        SavedVariables.ExpansionFilter = expansionFilter
        for _, list in ipairs({ InstanceService.GetDungeons(), InstanceService.GetRaids() }) do
            for _, instance in ipairs(list) do
                for _, encounter in ipairs(instance) do
                    for _, entry in ipairs(encounter.abilities or {}) do
                        local widgetType = Widgets.GetTypeForContent(entry)
                        if widgetType then
                            claimed = claimed + 1
                            --[[
                                Claimed is not enough: the first type whose IsTypeFor
                                passes wins, and Heading registers before Spell, so
                                { spell = N, heading = true } was claimed by Heading
                                and fed SetText a boolean. Only the two collapsible
                                types render a boss ability.
                            ]]
                            if widgetType.name ~= "Spell" and widgetType.name ~= "Ability" then
                                miscast = miscast + 1
                            end
                        else
                            unclaimed = unclaimed + 1
                        end
                    end
                end
            end
        end
    end
    SavedVariables.ExpansionFilter = previousFilter
    out.unclaimedAbilities = unclaimed
    out.miscastAbilities = miscast
    out.claimedAbilities = claimed

    --[[
        The boss tooltip's second line -- "Level 19 Humanoid Elite" -- is built from
        three fields written by tools/gen_npc_meta.py.

        One known boss is asserted outright. Rhahk'Zor is reached through
        GetInstanceByName, which searches the unfiltered set, so this reads the same
        on all five clients rather than depending on which instances each ships.

        The invariant is the one worth having: the tooltip drops the whole line
        without a level, so a creature type with no level beside it is data nothing
        will ever show. Counting them catches a generator that half-filled a file.
    ]]
    local deadmines = InstanceService.GetInstanceByName("The Deadmines")
    local rhahkzor
    for _, encounter in ipairs(deadmines or { }) do
        if encounter.name == "Rhahk'Zor" then rhahkzor = encounter end
    end
    out.bossLevel = rhahkzor and tostring(rhahkzor.level) or "none"
    out.bossCreatureType = rhahkzor and rhahkzor.creatureType or "none"
    out.bossClassification = rhahkzor and rhahkzor.classification or "none"

    local typeWithoutLevel = 0
    for _, instance in ipairs(InstanceService.GetAllInstances()) do
        for _, encounter in ipairs(instance) do
            if encounter.creatureType and not encounter.level then
                typeWithoutLevel = typeWithoutLevel + 1
            end
        end
    end
    out.typeWithoutLevel = typeWithoutLevel

    --[[
        The seasonal window, asked about dates rather than about today -- which is
        the only way its edges can be checked at all, since a test that asked what
        is running now would answer differently every day of the year.

        Both edges are inclusive, so the day before and the day after are checked
        as well as the days themselves.
    ]]
    local function season(month, day)
        return SeasonalService.GetEventFor(month, day) or "none"
    end
    out.seasonBeforeStart = season(10, 17)
    out.seasonOnStart = season(10, 18)
    out.seasonMidway = season(10, 25)
    out.seasonOnEnd = season(11, 1)
    -- The last day it shows, and the first day it does not.
    out.seasonLastDay = season(11, 2)
    out.seasonAfterEnd = season(11, 3)
    out.seasonFarOff = season(3, 14)
    out.seasonNoDate = season(nil, nil)

    --[[
        The wishlist grouped by instance, which is what the wishlist tab draws a row
        from. Only the service side is reachable here, since ui/ needs frames, so the
        grouping, the boss de-duplication and the obtained filter are asserted here
        rather than left to an in-game look.

        Nothing asserts the order of the groups. Four items added in a loop all take
        the same timestamp, and the sort that orders them is not stable, so an order
        assertion would pass or fail on which way pairs() happened to walk.
    ]]
    local function DeadminesGroup(includeObtained)
        for _, group in ipairs(WishlistService.GetGrouped(includeObtained)) do
            if group.name == "The Deadmines" then return group end
        end
        return nil
    end

    WishlistService.ClearAll()
    WishlistService.AddItem(101, "link101", "Item 101", "Mr. Smite", "The Deadmines")
    WishlistService.AddItem(102, "link102", "Item 102", "Mr. Smite", "The Deadmines")
    WishlistService.AddItem(103, "link103", "Item 103", "Cookie", "The Deadmines")
    WishlistService.AddItem(201, "link201", "Item 201", "Ragnaros", "Molten Core")

    out.wishlistGroups = #WishlistService.GetGrouped(false)
    --[[
        Ordered lowest instance first, by the instance's own minLevel: The Deadmines
        at 10 ahead of Molten Core at 60. That is the opposite of the alphabetical
        order the sort falls back to on a tie, so an assertion that passes here
        cannot be passing on the fallback.

        The names have to be the instances' real ones. This said "Deadmines" until
        the levels landed, which no instance is called, so both groups resolved to
        nothing, both sorted at math.huge, and the test asserted the name tie-break
        while claiming to assert the level.

        GetInstanceByName searches the unfiltered set, so Molten Core resolves on
        Forever too even though the journal there does not offer it.
    ]]
    local order = WishlistService.GetGrouped(false)
    out.wishlistSortedByLevel =
        (order[1] and order[1].name == "The Deadmines") and 1 or 0

    local deadmines = DeadminesGroup(false)
    out.wishlistGroupItems = deadmines and #deadmines.items or -1
    -- Two entries name Mr. Smite; the sub-line lists a boss once.
    out.wishlistGroupBosses = deadmines and #deadmines.bosses or -1
    -- The scratch field the de-duplication uses must not reach the view.
    out.wishlistNoScratchField = (deadmines and deadmines.seenBoss == nil) and 1 or 0

    --[[
        Equipping marks rather than deletes, so the entry has to leave the default
        view and still be there when the view asks for it.
    ]]
    WishlistService.GetWishlist()[101].obtainedDate = 1
    out.wishlistObtainedFlag = WishlistService.IsObtained(101) and 1 or 0
    local visible, all = DeadminesGroup(false), DeadminesGroup(true)
    out.wishlistHidesObtained = visible and #visible.items or -1
    out.wishlistShowsObtained = all and #all.items or -1

    --[[
        "Pinned only" shows what you are still hunting. Equipping used to delete the
        entry, which took the row with it; now that it is only marked, the filter has
        to exclude it or the list keeps offering gear already on your back.
    ]]
    WishlistService.ClearAll()
    WishlistService.AddItem(301, "link301", "Item 301", "Mr. Smite", "Deadmines")
    LootFilterService.SetPinnedFilter(true)
    local pinnedItem = { itemId = 301 }
    out.pinnedShowsWanted = LootFilterService.PassesFilter(pinnedItem) and 1 or 0
    --[[
        The loot star, its tooltip and the loot-window glow all ask IsWanted rather
        than IsOnWishlist, because marking leaves an obtained item on the list and
        the broader question would have kept all three lit for gear already worn.
    ]]
    out.wantedWhileHunting = WishlistService.IsWanted(301) and 1 or 0
    WishlistService.GetWishlist()[301].obtainedDate = 1
    out.wantedDropsObtained = WishlistService.IsWanted(301) and 0 or 1
    out.listedKeepsObtained = WishlistService.IsOnWishlist(301) and 1 or 0
    out.pinnedHidesObtained = LootFilterService.PassesFilter(pinnedItem) and 0 or 1
    LootFilterService.SetPinnedFilter(false)
    out.pinnedOffShowsObtained = LootFilterService.PassesFilter(pinnedItem) and 1 or 0

    --[[
        With a level, that wins over the name. Set on the instance table itself,
        which is what GetGrouped reads through InstanceService.
    ]]
    local dungeons = InstanceService.GetDungeons()
    local first, second = dungeons[1], dungeons[2]
    WishlistService.ClearAll()
    WishlistService.AddItem(401, "l", "I", "Boss", first.name)
    WishlistService.AddItem(402, "l", "I", "Boss", second.name)
    -- The one that sorts later by name is given the lower level, so only a level
    -- sort can put it first. Named instances were no good here: the five clients
    -- do not ship the same ones, and "Deadmines" is not "The Deadmines".
    local low, high = first, second
    if second.name < first.name then low, high = second, first end
    -- Put back what was there, not nil. These instances carry a real minLevel now,
    -- and clearing it would leave every later assertion reading a doctored table.
    local lowWas, highWas = low.minLevel, high.minLevel
    low.minLevel, high.minLevel = 60, 10
    local byLevel = WishlistService.GetGrouped(false)
    out.wishlistLevelBeatsName = (byLevel[1].name == high.name) and 1 or 0
    low.minLevel, high.minLevel = lowWas, highWas

    --[[
        An entry saved from the instance page, before the loot rows carried their
        boss, recorded "Unknown". The repair looks the item up in the instance's
        own encounters and gives it the right name back.

        The instance and the item are searched for rather than named, because the
        five clients do not ship the same ones.
    ]]
    WishlistService.ClearAll()
    local repairInstance, repairBoss, repairItem
    for _, candidate in ipairs(InstanceService.GetDungeons()) do
        for _, encounter in ipairs(candidate) do
            local entry = encounter.loot and encounter.loot[1]
            local id = entry and (type(entry) == "table" and entry.id or entry)
            if id and id > 0 then
                repairInstance, repairBoss, repairItem = candidate, encounter, id
                break
            end
        end
        if repairItem then break end
    end
    if repairItem then
        WishlistService.AddItem(repairItem, "link", "Item", "Unknown", repairInstance.name)
        out.repairStartsUnknown =
            (WishlistService.IsOnWishlist(repairItem).sourceBoss == "Unknown") and 1 or 0
        out.repairedCount = WishlistService.RepairSources()
        out.repairNamesTheBoss =
            (WishlistService.IsOnWishlist(repairItem).sourceBoss == repairBoss.name)
                and 1 or 0
        -- Nothing left to do on a second pass.
        out.repairIsIdempotent = (WishlistService.RepairSources() == 0) and 1 or 0
    end

    WishlistService.ClearAll()
    out.wishlistClearedGroups = #WishlistService.GetGrouped(true)

    --[[
        What a class can wear and wield, which the loot row colours red when it
        cannot. Checked as several characters, because a rule that is the same for
        everyone is not the rule being tested -- and the level-40 cases cannot be
        reached at all by asking only about a level 60.

        Note the Paladin and cloth case: CLASS_ARMOR says a Paladin *wants* plate,
        but it can wear cloth perfectly well, so that row must not go red.
    ]]
    local PROF_ARMOR, PROF_WEAPON = 4, 2
    local SUB_CLOTH, SUB_LEATHER, SUB_MAIL, SUB_PLATE, SUB_SHIELD = 1, 2, 3, 4, 6
    local SUB_BOW, SUB_SWORD1H, SUB_STAFF, SUB_DAGGER = 2, 7, 10, 15
    local function canUse(class, level, classID, subclassID, equipLoc)
        local item = { classID = classID, subclassID = subclassID, equipLoc = equipLoc }
        return LootFilterService.IsUsableByPlayer(item, class, level) and 1 or 0
    end

    out.profPlateOnMage = canUse("MAGE", 60, PROF_ARMOR, SUB_PLATE)
    out.profLeatherOnMage = canUse("MAGE", 60, PROF_ARMOR, SUB_LEATHER)
    out.profClothOnMage = canUse("MAGE", 60, PROF_ARMOR, SUB_CLOTH)
    out.profClothOnPaladin = canUse("PALADIN", 60, PROF_ARMOR, SUB_CLOTH)
    out.profPlateOnWarrior60 = canUse("WARRIOR", 60, PROF_ARMOR, SUB_PLATE)
    out.profPlateOnWarrior39 = canUse("WARRIOR", 39, PROF_ARMOR, SUB_PLATE)
    out.profMailOnWarrior39 = canUse("WARRIOR", 39, PROF_ARMOR, SUB_MAIL)
    out.profMailOnHunter39 = canUse("HUNTER", 39, PROF_ARMOR, SUB_MAIL)
    out.profMailOnHunter40 = canUse("HUNTER", 40, PROF_ARMOR, SUB_MAIL)
    out.profShieldOnRogue = canUse("ROGUE", 60, PROF_ARMOR, SUB_SHIELD)
    out.profShieldOnWarrior = canUse("WARRIOR", 60, PROF_ARMOR, SUB_SHIELD)
    -- A cloak is cloth, so without the slot pass every plate wearer would see red.
    out.profCloakOnWarrior =
        canUse("WARRIOR", 60, PROF_ARMOR, SUB_CLOTH, "INVTYPE_CLOAK")
    out.profBowOnWarlock = canUse("WARLOCK", 60, PROF_WEAPON, SUB_BOW)
    out.profDaggerOnWarlock = canUse("WARLOCK", 60, PROF_WEAPON, SUB_DAGGER)
    out.profSwordOnPriest = canUse("PRIEST", 60, PROF_WEAPON, SUB_SWORD1H)
    out.profStaffOnPriest = canUse("PRIEST", 60, PROF_WEAPON, SUB_STAFF)
    -- Neither armour nor weapon, and an unreadable subclass: both pass rather than
    -- being called unusable on a guess.
    out.profUnknownClassPasses = canUse("MAGE", 60, 15, 99)
    out.profUnknownArmorPasses = canUse("MAGE", 60, PROF_ARMOR, 99)
    -- Both Compat.GetSpellDescription branches, one per client shape, and the empty
    -- string the client gives before spell data loads must read back as nil.
    out.spellDescription = Compat.GetSpellDescription(12054) or "nil"
    out.spellDescriptionUnknown = Compat.GetSpellDescription(0) == nil and 1 or 0
    out.spellDescriptionNoId = Compat.GetSpellDescription(nil) == nil and 1 or 0

    -- Only the mainline family can be asked to load spell data; the Classic clients
    -- have the description already, so there is nothing to request.
    out.requestsSpellData = Compat.RequestSpellData(1292602) and 1 or 0
    out.requestSpellDataNoId = Compat.RequestSpellData(nil) and 1 or 0

    --[[
        No ability entry should draw without an icon or a body. A bare { spell = N }
        has neither in the data and the client supplies both, so a miss here means an
        entry shape the icon or description path does not reach -- the two shapes,
        { spell = N } and { id, name, description }, are read differently.
    ]]
    local missingIcon, missingBody = 0, 0
    local prev = SavedVariables.ExpansionFilter
    for _, expansionFilter in ipairs({ "classic", "tbc" }) do
        SavedVariables.ExpansionFilter = expansionFilter
        for _, list in ipairs({ InstanceService.GetDungeons(), InstanceService.GetRaids() }) do
            for _, instance in ipairs(list) do
                for _, encounter in ipairs(instance) do
                    for _, entry in ipairs(encounter.abilities or {}) do
                        local id = entry.spell or entry.id
                        local _, icon = Compat.GetSpellInfo(id)
                        if not icon then missingIcon = missingIcon + 1 end
                        if not (#entry > 0 or entry.description
                            or Compat.GetSpellDescription(id)) then
                            missingBody = missingBody + 1
                        end
                    end
                end
            end
        end
    end
    SavedVariables.ExpansionFilter = prev
    out.abilitiesMissingIcon = missingIcon
    out.abilitiesMissingBody = missingBody
    --[[
        Defeat progress has to survive a reload. It used to live only on the instance
        table, which is rebuilt from the data files on every login, so every tick was
        lost. Round-trip it the way a session would: record, wipe the in-memory field
        the way a fresh login does, hydrate, and check it came back.
    ]]
    -- The first dungeon is not necessarily populated: Forever ships instances the
    -- client lists but we have no encounters for yet. Take the first that has one.
    local probeInstance, probeEncounter
    for _, candidate in ipairs(InstanceService.GetDungeons()) do
        if candidate[1] then
            probeInstance, probeEncounter = candidate, candidate[1]
            break
        end
    end
    if probeEncounter then
        local charKey = UnitName("player") .. "-" .. GetRealmName()

        --[[
            A write before the first read must not replace this character's history.
            Store writes the in-memory table wholesale, so without the load guard in
            ProgressService the first MarkDefeated of a session would leave only the
            boss that triggered it and drop everything earned before.
        ]]
        SavedVariables.Progress = { [charKey] = { defeated = { ["Seeded|Boss"] = true } } }
        ProgressService.MarkDefeated(probeInstance.name, probeEncounter)
        out.progressKeptPriorHistory =
            SavedVariables.Progress[charKey].defeated["Seeded|Boss"] and 1 or 0

        ProgressService.ClearAll()
        out.progressStartsClear = ProgressService.IsDefeated(probeInstance.name, probeEncounter) and 0 or 1

        ProgressService.MarkDefeated(probeInstance.name, probeEncounter)
        out.progressRecorded = ProgressService.IsDefeated(probeInstance.name, probeEncounter) and 1 or 0

        -- Written through to SavedVariables under this character, not the account.
        local stored = SavedVariables.Progress and SavedVariables.Progress[charKey]
        out.progressPersisted = (stored and stored.defeated and next(stored.defeated)) and 1 or 0

        probeEncounter.defeated = 0
        ProgressService.Hydrate()
        out.progressHydrated = probeEncounter.defeated == 1 and 1 or 0

        ProgressService.ClearInstance(probeInstance.name)
        out.progressCleared = ProgressService.IsDefeated(probeInstance.name, probeEncounter) and 0 or 1
        probeEncounter.defeated = 0

        --[[
            Clearing one instance must leave every other instance alone. ClearInstance
            writes the whole in-memory table back, so a fault there wipes the lot
            rather than the one instance asked for.
        ]]
        local otherInstance, otherEncounter
        for _, candidate in ipairs(InstanceService.GetDungeons()) do
            if candidate[1] and candidate.name ~= probeInstance.name then
                otherInstance, otherEncounter = candidate, candidate[1]
                break
            end
        end
        if otherEncounter then
            ProgressService.MarkDefeated(probeInstance.name, probeEncounter)
            ProgressService.MarkDefeated(otherInstance.name, otherEncounter)
            ProgressService.ClearInstance(probeInstance.name)
            out.progressClearIsScoped =
                (ProgressService.IsDefeated(otherInstance.name, otherEncounter)
                    and not ProgressService.IsDefeated(probeInstance.name, probeEncounter))
                and 1 or 0
            ProgressService.ClearAll()
        end

        --[[
            A stored defeat must be clearable even when the instance it belongs to
            cannot be looked up -- filtered out for this client or season, or simply
            gone from the data. ClearInstance used to rebuild its keys by walking
            GetInstanceByName, which returns nil in that case and cleared nothing,
            while Hydrate walks every instance and put the defeat straight back.
        ]]
        ProgressService.MarkDefeated("No Such Instance", { name = "Ghost Boss" })
        ProgressService.ClearInstance("No Such Instance")
        out.progressClearsUnresolvable =
            ProgressService.IsDefeated("No Such Instance", { name = "Ghost Boss" })
                and 0 or 1
        ProgressService.ClearAll()
    end

    --[[
        Two encounters sharing a progress key would mark each other beaten. This is
        why the key is the instance and encounter name rather than encounterID, which
        is not unique: Blackrock Spire gives Pyroguard Emberseer and Solakar
        Flamewreath the same id, and a dungeon and its SoD raid reuse ids across the
        pair.
    ]]
    local seenKey, keyCollisions = {}, 0
    for _, list in ipairs({ InstanceService.GetDungeons(), InstanceService.GetRaids() }) do
        for _, instance in ipairs(list) do
            for _, encounter in ipairs(instance) do
                local key = instance.name .. "|" .. tostring(encounter.name)
                if seenKey[key] then keyCollisions = keyCollisions + 1 end
                seenKey[key] = true
            end
        end
    end
    out.progressKeyCollisions = keyCollisions

    --[[
        Discovery mode must hide a boss that has not been beaten and reveal it when
        it has, without revealing the rest of the instance. Off, it must change
        nothing at all -- that is the default and the common case.

        What everything below rests on is the boss having something to hide. A boss
        with no loot and no abilities measures zero before and zero after, so every
        comparison here would read 0 == 0 and the whole block would go green against
        a mode that did nothing. So the boss is searched for rather than taken as the
        first one going, and the baseline is asserted non-empty rather than assumed.

        Both dimensions are preferred and neither is required, because the data will
        not support requiring them. Dungeon abilities are barely authored yet: 22
        bosses have any on Forever, 2 on Era and TBC, and none at all on SoD, whose
        one dungeon holding them is filtered out. Demanding both would have left SoD
        with no boss to test rather than a weaker test.
    ]]
    --[[
        The bosses this client shows for an instance, in journal order. An instance
        table also holds bosses tagged for another client (The Deadmines carries
        Forever's Sneed and Miner Johnson), so indexing or counting the table itself
        reaches bosses the player never sees. Probes go through this instead.
    ]]
    local function Bosses(instance)
        local list = { }
        for _, encounter in ipairs(InstanceService.GetEncounters(instance)) do
            if type(encounter) == "table" and encounter.name then list[#list + 1] = encounter end
        end
        return list
    end

    local function measure(whichInstance, target)
        AdventureGuideNavigationService.SetInstance(whichInstance)
        AdventureGuideNavigationService.SetEncounter(target)
        local l = AdventureGuideNavigationService.GetEncounterLoot()
        return #l.loot + #l.sharedLoot + #l.rareLoot + #l.veryRareLoot
            + #l.extremelyRareLoot,
            #AdventureGuideNavigationService.GetEncounterAbilities(),
            AdventureGuideNavigationService.GetEncounterName()
    end

    DiscoveryService.SetEnabled(false)
    ProgressService.ClearAll()
    local discInstance, discFirst, discSecond
    -- Pass 1 wants both, pass 2 settles for either.
    for _, wantBoth in ipairs({ true, false }) do
        for _, candidate in ipairs(InstanceService.GetDungeons()) do
            -- Two bosses at least, so "revealing one does not reveal its
            -- neighbour" has a neighbour to check.
            local bosses = Bosses(candidate)
            if #bosses >= 2 then
                for index, target in ipairs(bosses) do
                    local loot, abilities = measure(candidate, target)
                    local enough = wantBoth and (loot > 0 and abilities > 0)
                        or (not wantBoth and loot + abilities > 0)
                    if enough then
                        discInstance, discFirst = candidate, target
                        discSecond = bosses[index == 1 and 2 or 1]
                        break
                    end
                end
            end
            if discInstance then break end
        end
        if discInstance then break end
    end
    if discInstance then
        local first, second = discFirst, discSecond

        ProgressService.ClearAll()
        DiscoveryService.SetEnabled(false)
        local lootOff, abilitiesOff, nameOff = measure(discInstance, first)
        --[[
            The baseline, and the one thing here that may not be empty or wrong:
            every check below is measured against it.
        ]]
        out.discoveryBaselineNonEmpty = (lootOff + abilitiesOff > 0) and 1 or 0
        out.discoveryOffRevealsUnmet =
            AdventureGuideNavigationService.IsEncounterDiscovered(first) and 1 or 0
        out.discoveryOffKeepsName =
            (nameOff ~= DiscoveryService.UNKNOWN_NAME and nameOff == first.name)
                and 1 or 0

        DiscoveryService.SetEnabled(true)
        local lootHidden, abilitiesHidden, nameHidden = measure(discInstance, first)
        out.discoveryHidesUnmet = (lootHidden == 0 and abilitiesHidden == 0) and 1 or 0
        out.discoveryHidesName =
            (nameHidden == DiscoveryService.UNKNOWN_NAME) and 1 or 0

        ProgressService.MarkDefeated(discInstance.name, first)
        local lootShown, abilitiesShown, nameShown = measure(discInstance, first)
        out.discoveryRevealsOnDefeat =
            (lootShown == lootOff and abilitiesShown == abilitiesOff) and 1 or 0
        out.discoveryRevealsName = (nameShown == nameOff) and 1 or 0
        out.discoveryIsPerBoss =
            AdventureGuideNavigationService.IsEncounterDiscovered(second) and 0 or 1

        -- The "2/4 discovered" note. One beaten, out of however many bosses the
        -- instance the search landed on happens to have.
        local found, total = DiscoveryService.GetProgress(discInstance)
        out.discoveryProgressCountsOne =
            (found == 1 and total == #Bosses(discInstance)) and 1 or 0

        --[[
            Resetting the instance makes its bosses alive again; it does not make the
            player forget meeting them. Discovery read the defeat set directly, so a
            routine dungeon reset put ??? back over bosses already seen.
        ]]
        ProgressService.ClearInstance(discInstance.name)
        out.discoverySurvivesReset =
            AdventureGuideNavigationService.IsEncounterDiscovered(first)
                and 1 or 0
        out.discoveryResetClearsDefeat =
            ProgressService.IsDefeated(discInstance.name, first) and 0 or 1

        DiscoveryService.SetEnabled(false)
        ProgressService.ClearAll()
        out.discoveryDefaultsOff = DiscoveryService.IsEnabled() and 0 or 1
    end

    --[[
        The dungeon tracker's service: which instance the player is in, its bosses in
        journal order, and the change notification the frame redraws on.

        The Deadmines is used on every client: it is tagged "all", so every filtered
        list carries it. It shows seven bosses on Era, SoD and BCC and nine on
        Forever, which adds Sneed and Miner Johnson, so the probes below count
        Bosses(deadmines) rather than a fixed seven; trackerTotal pins the number
        per client. Defeats go
        through AGC_MarkDefeated and AGC_ResetInstance, which reach the same
        EncounterObjectives functions a real kill and a real reset do -- those are the
        hook points the notification has to fire from.
    ]]
    do
        local instanceWas = _G.AGC_TEST_INSTANCE
        local trackerChanges = 0
        DungeonTrackerService.RegisterListener(function()
            trackerChanges = trackerChanges + 1
        end)
        ProgressService.ClearAll()

        _G.AGC_TEST_INSTANCE = { name = "Elwynn Forest", type = "none" }
        out.trackerOutsideIsNil = DungeonTrackerService.GetCurrentInstance() == nil and 1 or 0

        _G.AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party" }
        local current = DungeonTrackerService.GetCurrentInstance()
        out.trackerFindsDeadmines = (current and current.name == "The Deadmines") and 1 or 0

        if current then
            local before = trackerChanges
            _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
            out.trackerNotifiesOnKill = trackerChanges > before and 1 or 0

            local rows, defeatedCount, total = DungeonTrackerService.GetRows(current)
            out.trackerTotal = total
            out.trackerDefeated = defeatedCount
            local shown = Bosses(current)
            local inOrder = #rows == total and total > 0 and total == #shown
            for i, row in ipairs(rows) do
                if row.encounter ~= shown[i] or row.name ~= shown[i].name then
                    inOrder = false
                end
            end
            out.trackerRowsInOrder = inOrder and 1 or 0
            out.trackerFirstDefeated = (rows[1] and rows[1].defeated == true) and 1 or 0
            out.trackerSecondAlive = (rows[2] and rows[2].defeated == false) and 1 or 0

            --[[
                A listener runs inside the kill handlers, so one that errors must
                not take the rest of the kill with it, nor the listeners after it.
                The error still has to reach the client's handler, not vanish.
            ]]
            local explode, afterBoom = false, 0
            DungeonTrackerService.RegisterListener(function()
                if explode then error("listener blew up") end
            end)
            DungeonTrackerService.RegisterListener(function()
                afterBoom = afterBoom + 1
            end)
            local gilnid
            for _, encounter in ipairs(current) do
                if encounter.name == "Gilnid" then gilnid = encounter end
            end
            explode = true
            local errorsBefore = #_G.AGC_TEST_ERRORS
            local killOk = pcall(_G.AGC_MarkDefeated, "The Deadmines", "Gilnid")
            explode = false
            out.trackerListenerErrorContained = (killOk and afterBoom == 1
                and gilnid and gilnid.defeated == 1
                and ProgressService.IsDefeated("The Deadmines", gilnid)) and 1 or 0
            out.trackerListenerErrorReported = #_G.AGC_TEST_ERRORS > errorsBefore and 1 or 0

            before = trackerChanges
            _G.AGC_ResetInstance("The Deadmines")
            out.trackerNotifiesOnReset = trackerChanges > before and 1 or 0
            local _, afterReset = DungeonTrackerService.GetRows(current)
            out.trackerResetClears = afterReset == 0 and 1 or 0

            before = trackerChanges
            _G.AGC_ResetAllEncounters()
            out.trackerNotifiesOnResetAll = trackerChanges > before and 1 or 0

            --[[
                Discovery on, nothing met: the row must hide the boss exactly as the
                journal list does, while still carrying the real encounter for the
                click-through. Toggling the mode has to redraw the tracker too.
            ]]
            before = trackerChanges
            DiscoveryService.SetEnabled(true)
            out.trackerNotifiesOnDiscovery = trackerChanges > before and 1 or 0
            local hidden = DungeonTrackerService.GetRows(current)[1]
            out.trackerHidesUndiscovered = (hidden and hidden.name == "???"
                and hidden.portrait == "Interface/EncounterJournal/UI-EJ-BOSS-Default"
                and hidden.discovered == false
                and hidden.encounter.name == "Rhahk'Zor") and 1 or 0
            DiscoveryService.SetEnabled(false)

            before = trackerChanges
            ProgressService.Hydrate()
            out.trackerNotifiesOnHydrate = trackerChanges > before and 1 or 0
        end

        -- Preview overrides the client's answer, and nil hands it back.
        _G.AGC_TEST_INSTANCE = { name = "Elwynn Forest", type = "none" }
        DungeonTrackerService.SetPreviewInstance("The Deadmines")
        local previewed = DungeonTrackerService.GetCurrentInstance()
        out.trackerPreview = (previewed and previewed.name == "The Deadmines") and 1 or 0
        DungeonTrackerService.SetPreviewInstance(nil)
        out.trackerPreviewCleared = DungeonTrackerService.GetCurrentInstance() == nil and 1 or 0

        -- A mistyped preview must not leave the tracker blind to the real instance.
        _G.AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party" }
        DungeonTrackerService.SetPreviewInstance("The Deadmines")
        local typoFound = DungeonTrackerService.SetPreviewInstance("The Deadmine")
        local afterTypo = DungeonTrackerService.GetCurrentInstance()
        out.trackerPreviewTypoClears = (typoFound == false and afterTypo
            and afterTypo.name == "The Deadmines") and 1 or 0
        DungeonTrackerService.SetPreviewInstance(nil)

        -- The expansion filter decides what the tracker can find, so it redraws.
        local filterWas = SavedVariables.ExpansionFilter
        local beforeFilter = trackerChanges
        InstanceService.SetExpansionFilter(InstanceService.GetExpansionFilter())
        out.trackerNotifiesOnFilter = trackerChanges > beforeFilter and 1 or 0
        SavedVariables.ExpansionFilter = filterWas

        --[[
            On SoD, Blackfathom Deeps is both an Era dungeon (restricted) and a SoD
            raid (exclusive). The journal click-through has to land on the one this
            client shows: the raid on SoD, the dungeon everywhere else.
        ]]
        local bfd, bfdIsRaid = InstanceService.ResolveInstance("Blackfathom Deeps")
        out.resolveBlackfathom = bfd and (bfdIsRaid and "raid" or "dungeon") or "none"

        -- A Forever-only dungeon: five bosses there, unknown everywhere else.
        _G.AGC_TEST_INSTANCE = { name = "Alcaz Prison", type = "party" }
        local alcaz = DungeonTrackerService.GetCurrentInstance()
        if alcaz then
            local _, _, alcazTotal = DungeonTrackerService.GetRows(alcaz)
            out.trackerForeverTotal = alcazTotal
        else
            out.trackerForeverTotal = -1
        end

        out.trackerDefaultsOn = SettingsService.GetDungeonTrackerEnabled() and 1 or 0
        SettingsService.SetDungeonTrackerPosition({ anchor = "RIGHT", relativeAnchor = "RIGHT", x = -40, y = 10 })
        local pos = SettingsService.GetDungeonTrackerPosition()
        out.trackerPositionRoundTrips = (pos and pos.anchor == "RIGHT" and pos.relativeAnchor == "RIGHT"
            and pos.x == -40 and pos.y == 10) and 1 or 0
        SettingsService.SetDungeonTrackerPosition(nil)
        out.trackerPositionClears = SettingsService.GetDungeonTrackerPosition() == nil and 1 or 0

        _G.AGC_TEST_INSTANCE = instanceWas
        ProgressService.ClearAll()
    end

    --[[
        The tracker's run clock: started by the first pull inside the tracked
        instance, a split recorded per kill, stopped on the last boss, cleared by a
        reset. The clock is wall-clock seconds, so the stub's GetServerTime is driven
        by AGC_TEST_NOW and every time below is exact.

        Kills and resets go through AGC_MarkDefeated, AGC_MarkInstanceDefeated,
        AGC_ResetInstance and AGC_ResetAllEncounters, which reach the same
        EncounterObjectives functions a real kill and a real reset do.
    ]]
    do
        local instanceWas = _G.AGC_TEST_INSTANCE
        local nowWas = _G.AGC_TEST_NOW
        local savedWas = SavedVariables
        local charKey = UnitName("player") .. "-" .. GetRealmName()
        local runChanges = 0
        DungeonTrackerService.RegisterListener(function()
            runChanges = runChanges + 1
        end)
        ProgressService.ClearAll()
        DungeonTrackerService.ClearRun(nil)

        local deadmines = InstanceService.FindFilteredInstance("The Deadmines")
        out.trackerRunNoneAtFirst = DungeonTrackerService.GetRun(deadmines) == nil and 1 or 0

        -- A pull in the open world starts nothing.
        _G.AGC_TEST_NOW = 1000
        _G.AGC_TEST_INSTANCE = { name = "Elwynn Forest", type = "none" }
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        out.trackerRunNotInOpenWorld = DungeonTrackerService.GetRun(deadmines) == nil and 1 or 0

        -- Nor does one while previewing: the preview is not where the player is.
        DungeonTrackerService.SetPreviewInstance("The Deadmines")
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        out.trackerRunNotInPreview = DungeonTrackerService.GetRun(deadmines) == nil and 1 or 0
        DungeonTrackerService.SetPreviewInstance(nil)

        -- The first pull inside starts the clock, and redraws.
        _G.AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party" }
        local before = runChanges
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        local run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunStartsOnPull = (run and run.instanceName == "The Deadmines"
            and run.startedAt == 1000 and run.endedAt == nil
            and type(run.splits) == "table" and next(run.splits) == nil) and 1 or 0
        out.trackerRunStartNotifies = runChanges > before and 1 or 0

        -- Every later pull is the same run.
        _G.AGC_TEST_NOW = 1050
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        local again = DungeonTrackerService.StartRun(deadmines)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunStartIdempotent = (run and again == run and run.startedAt == 1000) and 1 or 0

        -- A kill records the time since the pull.
        _G.AGC_TEST_NOW = 1075
        _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunKillSplit = (run and run.splits["Rhahk'Zor"] == 75) and 1 or 0
        out.trackerRunLiveAfterFirstKill = (run and run.endedAt == nil) and 1 or 0
        out.trackerRunElapsed = run and DungeonTrackerService.GetElapsed(run, 1100) or -1
        out.trackerRunElapsedNoRun = DungeonTrackerService.GetElapsed(nil, 1100)

        --[[
            /reload: the client hands back what it saved, as a fresh table. Swapping
            SavedVariables for a deep copy is exactly that, and the run has to carry
            on from the saved start, not from the reload.
        ]]
        local function deepcopy(value)
            if type(value) ~= "table" then return value end
            local copy = {}
            for k, v in pairs(value) do copy[k] = deepcopy(v) end
            return copy
        end
        out.trackerRunPersisted = (SavedVariables.TrackerRuns
            and SavedVariables.TrackerRuns[charKey]
            and SavedVariables.TrackerRuns[charKey]["The Deadmines"]
            and SavedVariables.TrackerRuns[charKey]["The Deadmines"].startedAt == 1000) and 1 or 0
        SavedVariables = deepcopy(SavedVariables)
        local reloaded = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunSurvivesReload = (reloaded and reloaded ~= run
            and reloaded.startedAt == 1000 and reloaded.endedAt == nil
            and reloaded.splits["Rhahk'Zor"] == 75) and 1 or 0
        _G.AGC_TEST_NOW = 1200
        _G.AGC_MarkDefeated("The Deadmines", "Sneed's Shredder")
        out.trackerRunKillAfterReload = (SavedVariables.TrackerRuns[charKey]["The Deadmines"]
            .splits["Sneed's Shredder"] == 200) and 1 or 0

        -- The last boss stops the clock; a boss killed twice keeps its first time.
        _G.AGC_TEST_NOW = 1600
        _G.AGC_MarkInstanceDefeated("The Deadmines")
        run = DungeonTrackerService.GetRun(deadmines)
        local splitCount = 0
        for _ in pairs(run and run.splits or {}) do splitCount = splitCount + 1 end
        out.trackerRunEndsOnLastKill = (run and run.endedAt == 1600) and 1 or 0
        out.trackerRunSplitCount = splitCount
        out.trackerRunSplitKept = (run and run.splits["Rhahk'Zor"] == 75) and 1 or 0
        out.trackerRunElapsedFrozen = run and DungeonTrackerService.GetElapsed(run, 5000) or -1

        -- A pull after the end is not a new run.
        _G.AGC_TEST_NOW = 1700
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunEndedStays = (run and run.startedAt == 1000 and run.endedAt == 1600) and 1 or 0

        --[[
            The instance was reset without the reset hook seeing it (the leader reset
            it while the player was outside): every tick is gone but the old run is
            still saved. A fresh pull is a new run, not the old one carrying on.
        ]]
        for _, encounter in ipairs(deadmines) do
            if type(encounter) == "table" then encounter.defeated = 0 end
        end
        _G.AGC_TEST_NOW = 1800
        before = runChanges
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunStaleRestarts = (run and run.startedAt == 1800 and run.endedAt == nil
            and next(run.splits) == nil and runChanges > before) and 1 or 0

        -- A live run with a split, ticks cleared the same way: also stale.
        _G.AGC_TEST_NOW = 1850
        _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
        for _, encounter in ipairs(deadmines) do
            if type(encounter) == "table" then encounter.defeated = 0 end
        end
        _G.AGC_TEST_NOW = 1900
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunStaleLiveRestarts = (run and run.startedAt == 1900
            and next(run.splits) == nil) and 1 or 0

        -- Resetting the instance clears the run, in memory and saved, and redraws.
        before = runChanges
        _G.AGC_ResetInstance("The Deadmines")
        out.trackerRunResetClears = (DungeonTrackerService.GetRun(deadmines) == nil
            and SavedVariables.TrackerRuns[charKey]["The Deadmines"] == nil) and 1 or 0
        out.trackerRunResetNotifies = runChanges > before and 1 or 0

        -- A pull with no kill yet, then a reset: still cleared.
        _G.__FireEvent("PLAYER_REGEN_DISABLED")
        before = runChanges
        _G.AGC_ResetInstance("The Deadmines")
        out.trackerRunResetClearsUnkilled = (DungeonTrackerService.GetRun(deadmines) == nil
            and runChanges > before) and 1 or 0

        -- A kill with no pull before it (a one-shot) starts the run at the kill.
        _G.AGC_TEST_NOW = 2000
        local killOk = pcall(_G.AGC_MarkDefeated, "The Deadmines", "Gilnid")
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunKillBeforeStart = (killOk and run and run.startedAt == 2000
            and run.splits["Gilnid"] == 0 and run.endedAt == nil) and 1 or 0

        -- A run in another instance replaces this one.
        local other
        for _, candidate in ipairs(InstanceService.GetDungeons()) do
            if candidate.name ~= "The Deadmines" and candidate[1] then
                other = candidate
                break
            end
        end
        if other then
            DungeonTrackerService.StartRun(other)
            out.trackerRunOtherDiscards = (DungeonTrackerService.GetRun(deadmines) == nil
                and DungeonTrackerService.GetRun(other) ~= nil
                and SavedVariables.TrackerRuns[charKey]["The Deadmines"] == nil) and 1 or 0
            _G.AGC_ResetAllEncounters()
            out.trackerRunResetAllClears = DungeonTrackerService.GetRun(other) == nil and 1 or 0
        else
            out.trackerRunOtherDiscards = 0
            out.trackerRunResetAllClears = 0
        end

        DungeonTrackerService.StartRun(deadmines)
        DungeonTrackerService.ClearRun(nil)
        out.trackerRunClearAll = DungeonTrackerService.GetRun(deadmines) == nil and 1 or 0

        --[[
            A run begun before SavedVariables is bound must survive the binding,
            not be replaced by whatever was saved last session.
        ]]
        local bound = deepcopy(SavedVariables)
        bound.TrackerRuns = { [charKey] = { ["Stale Place"] = { startedAt = 1, splits = {} } } }
        SavedVariables = nil
        _G.AGC_TEST_NOW = 2500
        DungeonTrackerService.StartRun(deadmines)
        SavedVariables = bound
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunKeptAcrossBind = (run and run.startedAt == 2500
            and DungeonTrackerService.GetRun("Stale Place") == nil
            and SavedVariables.TrackerRuns[charKey]["The Deadmines"] == run) and 1 or 0
        DungeonTrackerService.ClearRun(nil)

        -- The /run helper starts the clock for the previewed instance, no pull.
        _G.AGC_TEST_INSTANCE = { name = "Elwynn Forest", type = "none" }
        _G.AGC_TEST_NOW = 3000
        local outsideOk = pcall(_G.AGC_StartTrackerRun)
        out.trackerRunHelperOutsideSafe = (outsideOk
            and DungeonTrackerService.GetRun(deadmines) == nil) and 1 or 0
        DungeonTrackerService.SetPreviewInstance("The Deadmines")
        _G.AGC_StartTrackerRun()
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunHelperStarts = (run and run.startedAt == 3000) and 1 or 0
        DungeonTrackerService.SetPreviewInstance(nil)
        DungeonTrackerService.ClearRun(nil)

        out.trackerFormat0 = DungeonTrackerService.FormatTime(0)
        out.trackerFormat75 = DungeonTrackerService.FormatTime(75)
        out.trackerFormat3725 = DungeonTrackerService.FormatTime(3725)
        out.trackerFormatNegative = DungeonTrackerService.FormatTime(-5)
        out.trackerFormatFraction = DungeonTrackerService.FormatTime(59.9)

        out.trackerTimerDefaultsOn = SettingsService.GetDungeonTrackerTimerEnabled() and 1 or 0
        SettingsService.SetDungeonTrackerTimerEnabled(false)
        local timerOff = SettingsService.GetDungeonTrackerTimerEnabled()
        SettingsService.SetDungeonTrackerTimerEnabled("yes")
        local timerOn = SettingsService.GetDungeonTrackerTimerEnabled()
        out.trackerTimerSettingCoerces = (timerOff == false and timerOn == true) and 1 or 0
        SettingsService.SetDungeonTrackerTimerEnabled(true)

        -- Style: a known value round-trips, anything else reads as journal.
        local styles = { SettingsService.GetDungeonTrackerStyle() }
        for _, value in ipairs({ "quest", "window", "fancy", 7, "journal" }) do
            SettingsService.SetDungeonTrackerStyle(value)
            styles[#styles + 1] = SettingsService.GetDungeonTrackerStyle()
        end
        SavedVariables.Settings.DungeonTrackerStyle = { }
        styles[#styles + 1] = SettingsService.GetDungeonTrackerStyle()
        out.trackerStyleSetting = table.concat(styles, ",")
        SettingsService.SetDungeonTrackerStyle("journal")

        --[[
            AGC_SimulateKill runs a real kill's whole sequence. The toast manager is
            ui/ and not loaded here, so a recording stand-in takes its place; the
            stub's GetTime never moves, so a second kill of the same boss is inside
            the debounce window, and must still be recorded while not toasted.
        ]]
        local toasts = { }
        _G.AdventureGuideClassicEventToastManager = {
            ShowEncounterDefeatedToast = function(_, name) toasts[#toasts + 1] = name end,
        }
        ProgressService.ClearAll()
        DungeonTrackerService.ClearRun(nil)
        _G.AGC_TEST_NOW = 4000
        DungeonTrackerService.StartRun(deadmines)
        local sneed
        for _, encounter in ipairs(deadmines) do
            if encounter.name == "Sneed's Shredder" then sneed = encounter end
        end
        _G.AGC_TEST_NOW = 4030
        _G.AdventureGuideClassic_UI_Encounters_Refresh = nil
        before = runChanges
        local simOk = pcall(_G.AGC_SimulateKill, "The Deadmines", "Sneed's Shredder")
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerSimulateKillRecords = (simOk and sneed and sneed.defeated == 1
            and ProgressService.IsDefeated("The Deadmines", sneed)
            and run and run.splits["Sneed's Shredder"] == 30
            and runChanges > before
            and _G.AdventureGuideClassic_UI_Encounters_Refresh == true) and 1 or 0
        out.trackerSimulateKillToasts = table.concat(toasts, ",")

        _G.AGC_ResetInstance("The Deadmines")
        local againOk = pcall(_G.AGC_SimulateKill, "The Deadmines", "Sneed's Shredder")
        out.trackerSimulateKillDebounced = (againOk and #toasts == 1
            and sneed.defeated == 1) and 1 or 0

        local usageOk = pcall(_G.AGC_SimulateKill, "The Deadmines")
        local unknownOk = pcall(_G.AGC_SimulateKill, "The Deadmines", "Nobody")
        local _, defeatedAfter = DungeonTrackerService.GetRows(deadmines)
        out.trackerSimulateKillBadArgs = (usageOk and unknownOk and #toasts == 1
            and defeatedAfter == 1) and 1 or 0
        _G.AdventureGuideClassicEventToastManager = nil
        ProgressService.ClearAll()
        _G.AGC_ResetAllEncounters()

        --[[
            The tracker tooltip's wishlist items: the boss's filtered loot joined
            with the wishlist on item ID. Rhahk'Zor drops 872 (tagged classic) and
            5187 (tagged tbc), so which one shows is the client's loot filter at
            work. The sourceBoss given here is deliberately wrong: the join is on
            the ID. The stub's GetItemInfo knows nothing, so names come from the
            stored entry, then the stored link, then the ID.
        ]]
        local bossNamed = { }
        for _, encounter in ipairs(deadmines) do bossNamed[encounter.name] = encounter end
        local function wishIds(items)
            local ids = { }
            for _, item in ipairs(items) do ids[#ids + 1] = tostring(item.itemID) end
            return table.concat(ids, ",")
        end
        WishlistService.ClearAll()
        WishlistService.AddItem(872, "link872", "Item 872", "Unknown", "The Deadmines")
        WishlistService.AddItem(5187, "link5187", "Item 5187", "Unknown", "The Deadmines")
        WishlistService.AddItem(5194, "link5194", "Item 5194", "Cookie", "The Deadmines")
        WishlistService.AddItem(5199, nil, nil, "Gilnid", "The Deadmines")
        WishlistService.AddItem(1156, "|cff0070dd|Hitem:1156::::|h[Lavishly Jeweled Ring]|h|r",
            "Unknown", "Gilnid", "The Deadmines")
        WishlistService.AddItem(5201, "link5201", "Item 5201", "Captain Greenskin", "Elsewhere")

        out.trackerWishlistFiltered = wishIds(
            DungeonTrackerService.GetWishlistItems(deadmines, bossNamed["Rhahk'Zor"]))
        local sneedItems = DungeonTrackerService.GetWishlistItems(deadmines, bossNamed["Sneed's Shredder"])
        local first = sneedItems[1]
        out.trackerWishlistOneBoss = (#sneedItems == 1 and first and first.itemID == 5194
            and first.name == "Item 5194" and first.link == "link5194"
            and first.quality == nil and first.obtained == false) and 1 or 0
        local gilnidItems = DungeonTrackerService.GetWishlistItems(deadmines, bossNamed["Gilnid"])
        out.trackerWishlistNames = (gilnidItems[1] and gilnidItems[1].name or "nil")
            .. "|" .. (gilnidItems[2] and gilnidItems[2].name or "nil")
        out.trackerWishlistByName = #DungeonTrackerService.GetWishlistItems("The Deadmines",
            bossNamed["Captain Greenskin"])
        out.trackerWishlistNoneForBoss = #DungeonTrackerService.GetWishlistItems(deadmines,
            bossNamed["Edwin VanCleef"])
        WishlistService.GetWishlist()[5194].obtainedDate = 1
        sneedItems = DungeonTrackerService.GetWishlistItems(deadmines, bossNamed["Sneed's Shredder"])
        out.trackerWishlistObtained = (#sneedItems == 1 and sneedItems[1].obtained == true) and 1 or 0

        --[[
            Discovery on: nothing for a boss not yet met. Once met, the items show
            even with the journal open on another instance, whose discovery state
            GetEncounterLoot would otherwise have asked about.
        ]]
        local navWas = AdventureGuideNavigationService.GetInstance()
        DiscoveryService.SetEnabled(true)
        ProgressService.ClearAll()
        out.trackerWishlistHidesUndiscovered = #DungeonTrackerService.GetWishlistItems(deadmines,
            bossNamed["Sneed's Shredder"])
        ProgressService.MarkDefeated("The Deadmines", bossNamed["Sneed's Shredder"])
        for _, candidate in ipairs(InstanceService.GetDungeons()) do
            if candidate.name ~= "The Deadmines" then
                AdventureGuideNavigationService.SetInstance(candidate)
                break
            end
        end
        out.trackerWishlistIgnoresJournalInstance = #DungeonTrackerService.GetWishlistItems(deadmines,
            bossNamed["Sneed's Shredder"])
        AdventureGuideNavigationService.SetInstance(navWas)
        DiscoveryService.SetEnabled(false)
        ProgressService.ClearAll()
        WishlistService.ClearAll()

        --[[
            The kill signal the tracker's defeat animation reads. It must fire for a
            boss that has just died, once per death however many detection events
            report it, and never for marks that are not a death happening now: the
            bulk helper and the login hydrate.
        ]]
        _G.AGC_ResetAllEncounters()
        local function killId()
            local kill = DungeonTrackerService.GetLastKill()
            return kill and kill.id or 0
        end
        local id0 = killId()
        _G.AGC_SimulateKill("The Deadmines", "Gilnid")
        local kill = DungeonTrackerService.GetLastKill()
        out.trackerKillSignalFires = (kill and kill.id == id0 + 1
            and kill.instanceName == "The Deadmines" and kill.bossName == "Gilnid"
            and kill.at == GetTime()) and 1 or 0
        _G.AGC_SimulateKill("The Deadmines", "Gilnid")
        out.trackerKillSignalOncePerDeath = (killId() == id0 + 1) and 1 or 0
        _G.AGC_MarkDefeated("The Deadmines", "Cookie")
        out.trackerKillSignalSingleMark = (killId() == id0 + 2) and 1 or 0
        _G.AGC_ResetInstance("The Deadmines")
        _G.AGC_MarkInstanceDefeated("The Deadmines")
        local _, bulkDefeated = DungeonTrackerService.GetRows(deadmines)
        out.trackerKillSignalNotBulk = (bulkDefeated == #Bosses(deadmines)
            and killId() == id0 + 2) and 1 or 0
        for _, encounter in ipairs(deadmines) do encounter.defeated = 0 end
        ProgressService.Hydrate()
        local _, hydrated = DungeonTrackerService.GetRows(deadmines)
        out.trackerKillSignalNotHydrate = (hydrated == #Bosses(deadmines)
            and killId() == id0 + 2) and 1 or 0
        _G.AGC_ResetAllEncounters()

        SavedVariables = savedWas
        DungeonTrackerService.ClearRun(nil)
        _G.AGC_TEST_NOW = nowWas
        _G.AGC_TEST_INSTANCE = instanceWas
        ProgressService.ClearAll()
    end

    --[[
        Walking back into a dungeon you have fully cleared is a new run: the first
        pull clears the ticks and restarts the clock. Only on entering from
        outside -- a /reload inside is the same run -- and never for a raid, whose
        ticks follow the real lockout, nor a partial clear, nor a preview.
    ]]
    do
        local instanceWas = _G.AGC_TEST_INSTANCE
        local nowWas = _G.AGC_TEST_NOW
        local OUTSIDE = { name = "Elwynn Forest", type = "none" }
        local DM = { name = "The Deadmines", type = "party" }
        local deadmines = InstanceService.FindFilteredInstance("The Deadmines")
        -- ticks() walks the whole table, so a boss hidden on this client that got
        -- ticked anyway would make the count overshoot the shown bosses.
        local shownBosses = Bosses(deadmines)
        local DM_BOSSES = #shownBosses
        local lastBoss = shownBosses[DM_BOSSES]
        local function go(where, initialLogin, reloading)
            _G.AGC_TEST_INSTANCE = where
            _G.__FireEvent("PLAYER_ENTERING_WORLD", initialLogin or false, reloading or false)
        end
        local function pull(now)
            _G.AGC_TEST_NOW = now
            _G.__FireEvent("PLAYER_REGEN_DISABLED")
        end
        local function ticks(instance)
            local n = 0
            for _, encounter in ipairs(instance) do
                if type(encounter) == "table" and encounter.defeated == 1 then n = n + 1 end
            end
            return n
        end
        local function clearAll(instance, now)
            _G.AGC_TEST_NOW = now
            for _, encounter in ipairs(instance) do
                if type(encounter) == "table" and encounter.name then
                    _G.AGC_MarkDefeated(instance.name, encounter.name)
                end
            end
        end
        ProgressService.ClearAll()
        DungeonTrackerService.ClearRun(nil)
        go(OUTSIDE, true)

        -- Enter, clear it all, leave, come back, pull: a fresh run.
        go(DM)
        pull(10000)
        clearAll(deadmines, 10100)
        local run = DungeonTrackerService.GetRun(deadmines)
        local setUp = run and run.endedAt == 10100 and ticks(deadmines) == DM_BOSSES
        go(OUTSIDE)
        go(DM)
        local kill = DungeonTrackerService.GetLastKill()
        local killId = kill and kill.id
        pull(20000)
        run = DungeonTrackerService.GetRun(deadmines)
        kill = DungeonTrackerService.GetLastKill()
        out.trackerFreshOnReentry = (setUp and ticks(deadmines) == 0
            and not ProgressService.IsDefeated("The Deadmines", deadmines[1])
            and run and run.startedAt == 20000 and run.endedAt == nil
            and next(run.splits) == nil) and 1 or 0
        out.trackerFreshAnnouncesNoKill = ((kill and kill.id) == killId) and 1 or 0

        -- The pulls after that are the same new run.
        _G.AGC_TEST_NOW = 20060
        _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
        pull(20070)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshRunContinues = (run and run.startedAt == 20000
            and run.splits["Rhahk'Zor"] == 60 and ticks(deadmines) == 1) and 1 or 0

        --[[
            A /reload inside a cleared dungeon is not entering it, whatever was
            remembered before: a real reload forgets the previous location, so the
            remembered "outside" here stands in for the worst case.
        ]]
        clearAll(deadmines, 20100)
        go(OUTSIDE)
        go(DM, false, true)
        pull(21000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotOnReload = (ticks(deadmines) == DM_BOSSES and run
            and run.startedAt == 20000 and run.endedAt == 20100) and 1 or 0

        -- Logging in inside one is.
        go(DM, true, false)
        pull(22000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshOnLogin = (ticks(deadmines) == 0 and run
            and run.startedAt == 22000) and 1 or 0

        -- A partial clear is a run to come back to, not a new one.
        _G.AGC_TEST_NOW = 22050
        _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
        go(OUTSIDE)
        go(DM)
        pull(23000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotOnPartial = (ticks(deadmines) == 1 and run
            and run.startedAt == 22000 and run.splits["Rhahk'Zor"] == 50) and 1 or 0

        -- Previewing is never where the player is.
        clearAll(deadmines, 23100)
        go(OUTSIDE)
        go(DM)
        DungeonTrackerService.SetPreviewInstance("The Deadmines")
        pull(24000)
        DungeonTrackerService.SetPreviewInstance(nil)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotInPreview = (ticks(deadmines) == DM_BOSSES and run
            and run.startedAt == 22000 and run.endedAt == 23100) and 1 or 0
        go(OUTSIDE)

        -- An ended run with a boss no longer ticked is not a full clear.
        lastBoss.defeated = 0
        go(DM)
        pull(25000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNeedsEveryTick = (ticks(deadmines) == DM_BOSSES - 1 and run
            and run.startedAt == 22000 and run.endedAt == 23100) and 1 or 0
        go(OUTSIDE)

        -- Every boss ticked but the run still live, or no run at all: left alone.
        lastBoss.defeated = 1
        DungeonTrackerService.ClearRun(nil)
        _G.AGC_TEST_NOW = 26000
        DungeonTrackerService.StartRun(deadmines)
        go(DM)
        pull(26100)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotForLiveRun = (ticks(deadmines) == DM_BOSSES and run
            and run.startedAt == 26000 and run.endedAt == nil) and 1 or 0
        go(OUTSIDE)
        DungeonTrackerService.ClearRun(nil)
        go(DM)
        pull(27000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotWithoutRun = (ticks(deadmines) == DM_BOSSES and run
            and run.startedAt == 27000) and 1 or 0
        go(OUTSIDE)

        -- A raid's ticks are the real lockout: re-entering a cleared one changes nothing.
        local raid
        for _, candidate in ipairs(InstanceService.GetRaids()) do
            local found = InstanceService.FindFilteredInstance(candidate.name)
            if found == candidate and candidate[1] then
                raid = candidate
                break
            end
        end
        if raid then
            local RAID = { name = raid.name, type = "raid" }
            go(RAID)
            pull(30000)
            clearAll(raid, 30100)
            go(OUTSIDE)
            go(RAID)
            pull(31000)
            run = DungeonTrackerService.GetRun(raid)
            local raidTotal = 0
            for _, encounter in ipairs(raid) do
                if type(encounter) == "table" and encounter.name then raidTotal = raidTotal + 1 end
            end
            out.trackerFreshNotForRaid = (raidTotal > 0 and ticks(raid) == raidTotal and run
                and run.startedAt == 30000 and run.endedAt == 30100) and 1 or 0
            go(OUTSIDE)
        else
            -- No listed raid has a boss to clear.
            out.trackerFreshNotForRaid = -1
        end

        -- Nor anything the client calls a raid, whichever list it came from.
        local DM_AS_RAID = { name = "The Deadmines", type = "raid" }
        go(DM_AS_RAID)
        DungeonTrackerService.ClearRun(nil)
        _G.AGC_ResetInstance("The Deadmines")
        pull(40000)
        clearAll(deadmines, 40100)
        go(OUTSIDE)
        go(DM_AS_RAID)
        pull(41000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotForRaidType = (ticks(deadmines) == DM_BOSSES and run
            and run.startedAt == 40000 and run.endedAt == 40100) and 1 or 0
        go(OUTSIDE)

        DungeonTrackerService.ClearRun(nil)
        _G.AGC_ResetAllEncounters()
        _G.AGC_TEST_NOW = nowWas
        _G.AGC_TEST_INSTANCE = instanceWas
        ProgressService.ClearAll()
    end

    --[[
        Review round: rare spawns do not hold a run open, a run left overnight is
        dropped on the way back in, a corpse run is not a fresh entry, the tracker
        ignores the journal's expansion browse filter, and the wishlist tooltip
        uses the difficulty the player is actually in.
    ]]
    do
        local instanceWas = _G.AGC_TEST_INSTANCE
        local nowWas = _G.AGC_TEST_NOW
        local filterWas = SavedVariables.ExpansionFilter
        local difficultyWas = SavedVariables.Difficulty
        local OUTSIDE = { name = "Elwynn Forest", type = "none" }
        local DM = { name = "The Deadmines", type = "party" }
        local DM_AS_RAID = { name = "The Deadmines", type = "raid" }
        local deadmines = InstanceService.FindFilteredInstance("The Deadmines")
        local runChanges = 0
        DungeonTrackerService.RegisterListener(function() runChanges = runChanges + 1 end)
        local function go(where, initialLogin, reloading)
            _G.AGC_TEST_INSTANCE = where
            _G.__FireEvent("PLAYER_ENTERING_WORLD", initialLogin or false, reloading or false)
        end
        local function pull(now)
            _G.AGC_TEST_NOW = now
            _G.__FireEvent("PLAYER_REGEN_DISABLED")
        end
        local function ticks()
            local n = 0
            for _, encounter in ipairs(deadmines) do
                if type(encounter) == "table" and encounter.defeated == 1 then n = n + 1 end
            end
            return n
        end
        local function fresh()
            DungeonTrackerService.ClearRun(nil)
            _G.AGC_ResetInstance("The Deadmines")
            go(OUTSIDE, true)
        end
        DiscoveryService.SetEnabled(false)
        ProgressService.ClearAll()

        --[[
            A rare spawn is not required: Cookie made "Rare Elite", every other boss
            down ends the run, and re-entering then counts as a full clear. By name,
            not by index: the table also holds bosses another client shows.
        ]]
        local cookie
        local others = { }
        for _, encounter in ipairs(Bosses(deadmines)) do
            if encounter.name == "Cookie" then
                cookie = encounter
            else
                others[#others + 1] = encounter.name
            end
        end
        local function downOthers()
            for _, name in ipairs(others) do _G.AGC_MarkDefeated("The Deadmines", name) end
        end
        local cookieClass = cookie.classification
        cookie.classification = "Rare Elite"
        fresh()
        go(DM)
        pull(50000)
        _G.AGC_TEST_NOW = 50100
        downOthers()
        local run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRunEndsWithoutRares = (cookie.defeated ~= 1 and run
            and run.endedAt == 50100) and 1 or 0
        go(OUTSIDE)
        go(DM)
        pull(51000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshWithoutRares = (ticks() == 0 and run and run.startedAt == 51000) and 1 or 0
        -- Spelled any case, and a missing classification is required.
        cookie.classification = nil
        fresh()
        go(DM)
        pull(52000)
        _G.AGC_TEST_NOW = 52100
        downOthers()
        run = DungeonTrackerService.GetRun(deadmines)
        local unclassifiedRequired = run and run.endedAt == nil
        cookie.classification = "rare elite"
        _G.AGC_MarkDefeated("The Deadmines", deadmines[1].name)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerRareMatchRules = (unclassifiedRequired and run
            and run.endedAt == 52100) and 1 or 0
        cookie.classification = cookieClass

        --[[
            A boss tagged `optional` does not hold a run open either: Forever's
            summoned Jarien and Sothos left standing while the rest of Stratholme
            dies still ends the run. trackerOptionalShown says whether this client
            shows them at all, so the first key is not passing vacuously.
        ]]
        do
            local STRAT = { name = "Stratholme", type = "party" }
            local strat = InstanceService.FindFilteredInstance("Stratholme")
            local shown = 0
            DungeonTrackerService.ClearRun(nil)
            _G.AGC_ResetInstance("Stratholme")
            go(OUTSIDE, true)
            go(STRAT)
            pull(53000)
            _G.AGC_TEST_NOW = 53100
            for _, encounter in ipairs(Bosses(strat)) do
                if encounter.name == "Jarien and Sothos" then
                    shown = 1
                else
                    _G.AGC_MarkDefeated("Stratholme", encounter.name)
                end
            end
            local stratRun = DungeonTrackerService.GetRun(strat)
            out.trackerRunEndsWithoutOptional = (stratRun
                and stratRun.endedAt == 53100) and 1 or 0
            out.trackerOptionalShown = shown
            _G.AGC_ResetInstance("Stratholme")
            DungeonTrackerService.ClearRun(nil)
            go(OUTSIDE)
        end

        --[[
            A run left live overnight: on the way back in the run goes, the ticks
            stay, and the next pull starts a fresh clock. Under four hours, kept.
        ]]
        local HOURS4 = 4 * 3600
        fresh()
        go(DM)
        pull(60000)
        _G.AGC_TEST_NOW = 60100
        _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
        go(OUTSIDE)
        _G.AGC_TEST_NOW = 60000 + HOURS4 - 10
        go(DM)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerStaleKeepsRecent = (run and run.startedAt == 60000) and 1 or 0
        go(OUTSIDE)
        _G.AGC_TEST_NOW = 60000 + HOURS4 + 1
        local before = runChanges
        go(DM)
        out.trackerStaleDropsRun = (DungeonTrackerService.GetRun(deadmines) == nil
            and ticks() == 1 and runChanges > before) and 1 or 0
        pull(80000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerStaleNextPullFresh = (run and run.startedAt == 80000 and ticks() == 1) and 1 or 0

        -- Dungeons only: a raid night runs long, and its run is kept across re-entry.
        fresh()
        go(DM_AS_RAID)
        pull(90000)
        go(OUTSIDE)
        _G.AGC_TEST_NOW = 90000 + HOURS4 + 1
        go(DM_AS_RAID)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerStaleKeepsRaidRun = (run and run.startedAt == 90000) and 1 or 0
        go(OUTSIDE)

        -- An old full clear is still the fresh-run reset's to handle on the pull.
        fresh()
        go(DM)
        pull(100000)
        _G.AGC_TEST_NOW = 100100
        for _, encounter in ipairs(deadmines) do _G.AGC_MarkDefeated("The Deadmines", encounter.name) end
        go(OUTSIDE)
        _G.AGC_TEST_NOW = 100000 + HOURS4 + 1
        go(DM)
        pull(120000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerStaleLeavesFreshReset = (ticks() == 0 and run
            and run.startedAt == 120000) and 1 or 0

        --[[
            A corpse run is not a fresh entry: walking back in as a ghost neither
            clears a full clear's ticks nor drops an old clock.
        ]]
        fresh()
        go(DM)
        pull(130000)
        _G.AGC_TEST_NOW = 130100
        for _, encounter in ipairs(deadmines) do _G.AGC_MarkDefeated("The Deadmines", encounter.name) end
        go(OUTSIDE)
        _G.AGC_TEST_DEAD = true
        _G.AGC_TEST_NOW = 130000 + HOURS4 + 1
        go(DM)
        local runAfterGhost = DungeonTrackerService.GetRun(deadmines)
        _G.AGC_TEST_DEAD = false
        pull(150000)
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerFreshNotOnCorpseRun = (ticks() == #Bosses(deadmines) and run and run.startedAt == 130000
            and runAfterGhost and runAfterGhost.startedAt == 130000) and 1 or 0
        go(OUTSIDE)
        -- A long partial run, died, ran back: still the same clock.
        fresh()
        go(DM)
        pull(160000)
        _G.AGC_TEST_NOW = 160100
        _G.AGC_MarkDefeated("The Deadmines", "Rhahk'Zor")
        go(OUTSIDE)
        _G.AGC_TEST_DEAD = true
        _G.AGC_TEST_NOW = 160000 + HOURS4 + 1
        go(DM)
        _G.AGC_TEST_DEAD = false
        run = DungeonTrackerService.GetRun(deadmines)
        out.trackerStaleNotOnCorpseRun = (run and run.startedAt == 160000) and 1 or 0
        go(OUTSIDE)

        -- The journal's expansion browse filter does not hide where the player is.
        fresh()
        SavedVariables.ExpansionFilter = "tbc"
        _G.AGC_TEST_INSTANCE = DM
        local found = DungeonTrackerService.GetCurrentInstance()
        out.trackerIgnoresBrowseFilter = (found and found.name == "The Deadmines") and 1 or 0
        --[[
            Nor does it hide the kills: ENCOUNTER_END (through the NPC lookup) and
            the helper both tick and record a split, and a reset clears the ticks.
        ]]
        pull(170000)
        _G.AGC_TEST_NOW = 170030
        _G.__FireEvent("ENCOUNTER_END", 0, "Rhahk'Zor", 1, 5, 1)
        _G.AGC_TEST_NOW = 170045
        _G.AGC_MarkDefeated("The Deadmines", "Gilnid")
        run = DungeonTrackerService.GetRun(deadmines)
        local rhahkTicked, gilnidTicked
        for _, encounter in ipairs(deadmines) do
            if encounter.name == "Rhahk'Zor" then rhahkTicked = encounter.defeated == 1 end
            if encounter.name == "Gilnid" then gilnidTicked = encounter.defeated == 1 end
        end
        out.trackerKillsIgnoreBrowseFilter = (rhahkTicked and gilnidTicked and run
            and run.splits["Rhahk'Zor"] == 30 and run.splits["Gilnid"] == 45) and 1 or 0
        deadmines[1].defeated = 1 -- so the reset has something to clear either way
        _G.AGC_ResetInstance("The Deadmines")
        out.trackerResetIgnoresBrowseFilter = (ticks() == 0
            and DungeonTrackerService.GetRun(deadmines) == nil) and 1 or 0
        SavedVariables.ExpansionFilter = filterWas
        out.trackerClientLookupMatchesFiltered = (InstanceService.FindClientInstance("Blackfathom Deeps")
            == InstanceService.FindFilteredInstance("Blackfathom Deeps")) and 1 or 0

        --[[
            The tooltip's wishlist: inside, the client's difficulty decides the TBC
            heroic/normal items; previewing, the journal's. Rhahk'Zor's loot is
            doctored with one of each and put back.
        ]]
        local rhahk = deadmines[1]
        local lootWas = rhahk.loot
        local doctored = { }
        for _, item in ipairs(lootWas or { }) do doctored[#doctored + 1] = item end
        doctored[#doctored + 1] = { id = 90001, filter = "tbc", difficulty = "heroic" }
        doctored[#doctored + 1] = { id = 90002, filter = "tbc", difficulty = "normal" }
        rhahk.loot = doctored
        WishlistService.ClearAll()
        WishlistService.AddItem(90001, "link90001", "Item 90001", "Rhahk'Zor", "The Deadmines")
        WishlistService.AddItem(90002, "link90002", "Item 90002", "Rhahk'Zor", "The Deadmines")
        local function wishIds()
            local ids = { }
            for _, item in ipairs(DungeonTrackerService.GetWishlistItems(deadmines, rhahk)) do
                ids[#ids + 1] = tostring(item.itemID)
            end
            return table.concat(ids, ",")
        end
        SavedVariables.Difficulty = "normal"
        _G.AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party", difficultyID = 2 }
        out.trackerWishlistRealHeroic = wishIds()
        _G.AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party", difficultyID = 1 }
        SavedVariables.Difficulty = "heroic"
        out.trackerWishlistRealNormal = wishIds()
        -- Previewing while really in a heroic: the journal's normal still wins.
        _G.AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party", difficultyID = 2 }
        SavedVariables.Difficulty = "normal"
        DungeonTrackerService.SetPreviewInstance("The Deadmines")
        out.trackerWishlistPreviewJournal = wishIds()
        DungeonTrackerService.SetPreviewInstance(nil)
        rhahk.loot = lootWas
        WishlistService.ClearAll()

        SavedVariables.Difficulty = difficultyWas
        DungeonTrackerService.ClearRun(nil)
        _G.AGC_ResetAllEncounters()
        _G.AGC_TEST_NOW = nowWas
        _G.AGC_TEST_INSTANCE = instanceWas
        ProgressService.ClearAll()
    end

    --[[
        The suggestion ranking.

        Two real instances are doctored and put back, rather than named, because
        the five clients do not ship the same ones and a named instance would make
        this a test of which client is running. Only their relative order is
        asserted, so whatever else ranks between them is free to.
    ]]
    local alpha, beta
    for _, dungeon in ipairs(InstanceService.GetDungeons()) do
        -- An instance with no bosses is never ranked, so it cannot stand in here.
        if #dungeon > 0 then
            if not alpha then alpha = dungeon elseif not beta then beta = dungeon end
        end
    end
    local alphaWas = { alpha.minLevel, alpha.levelRange }
    local betaWas = { beta.minLevel, beta.levelRange }
    -- _G, not the bare name: assigning through the facade would put it on the
    -- facade table and leave the stub's UnitLevel reading _G's unchanged 60.
    local levelWas = _G.AGC_TEST_LEVEL
    WishlistService.ClearAll()
    ProgressService.ClearAll()
    _G.AGC_TEST_LEVEL = 30

    --[[
        Hand in every quest in the pair, so the quest term cannot move either of
        them while the terms below are being asserted.

        Each assertion here separates two instances by a level or two, and an open
        quest is worth two of those -- nineteen Era dungeons carry quest data and
        the pair is whatever the client lists first, so without this the ranking
        turns on which of the two happens to have more quests. That is exactly how
        the "somewhere new" assertion started failing on Forever.
    ]]
    local function handInQuests(instance)
        for _, quest in ipairs(QuestService.GetQuests(instance.name)) do
            _G.AGC_TEST_COMPLETED_QUESTS[quest.id] = true
        end
    end
    local function reopenQuests(instance)
        for _, quest in ipairs(QuestService.GetQuests(instance.name)) do
            _G.AGC_TEST_COMPLETED_QUESTS[quest.id] = nil
        end
    end
    handInQuests(alpha)
    handInQuests(beta)

    --[[
        Found by identity, not by name. Blackfathom Deeps, Gnomeregan and Sunken
        Temple are each a dungeon *and* a raid under the same name, so a name
        search finds the raid when the dungeon is the one being doctored -- which
        is how the door assertion first passed a locked instance.
    ]]
    local function rankOf(instance)
        for index, suggestion in ipairs(SuggestionService.GetRanked()) do
            if suggestion.instance == instance then return index end
        end
        return math.huge
    end
    local function suggestionFor(instance)
        for _, suggestion in ipairs(SuggestionService.GetRanked()) do
            if suggestion.instance == instance then return suggestion end
        end
        return nil
    end

    -- Nothing the player cannot walk into is offered at all.
    alpha.minLevel, alpha.levelRange = 55, { 55, 60 }
    beta.minLevel, beta.levelRange = 1, { 28, 32 }
    out.suggestionRespectsTheDoor = (rankOf(alpha) == math.huge) and 1 or 0

    -- The better level fit leads.
    alpha.minLevel, alpha.levelRange = 1, { 80, 90 }
    out.suggestionPrefersLevelFit = (rankOf(beta) < rankOf(alpha)) and 1 or 0

    -- Untouched reads as untouched, asked before anything below beats a boss.
    local freshSuggestion = suggestionFor(beta)
    out.suggestionKindUnvisited =
        (freshSuggestion and freshSuggestion.kind == "unvisited") and 1 or 0

    --[[
        A wanted item lifts an instance over a slightly better fit, and cannot lift
        one the player has no business in. Alpha is one level out and beta fits, so
        a single item is enough; alpha twenty-five levels out and it is not.
    ]]
    alpha.levelRange = { 31, 36 }
    WishlistService.AddItem(501, "link", "Item", "Boss", alpha.name)
    out.suggestionWishlistLifts = (rankOf(alpha) < rankOf(beta)) and 1 or 0
    alpha.levelRange = { 1, 5 }
    out.suggestionWishlistIsNotAVeto = (rankOf(beta) < rankOf(alpha)) and 1 or 0

    --[[
        Somewhere new edges out somewhere already started, but only just.

        Beta is given the worse band by one level, so the nudge toward new content
        is the only thing that can put it first, and setting that nudge to zero
        flips it. Any wider a gap and the band alone would decide.
    ]]
    WishlistService.ClearAll()
    alpha.levelRange, beta.levelRange = { 28, 32 }, { 31, 36 }
    ProgressService.MarkDefeated(alpha.name, alpha[1])
    out.suggestionPrefersSomewhereNew = (rankOf(beta) < rankOf(alpha)) and 1 or 0

    --[[
        Beaten everything sinks, and says so.

        Alpha is given the better level fit and beta a worse one, so only the
        cleared penalty can put beta first. An earlier version gave both the same
        band, and then the unvisited bonus on beta was enough on its own -- it
        passed with the penalty set to zero, which is no test of the penalty.

        Beta also has a boss beaten, so it is partial rather than unvisited and
        carries no bonus either. What is left between them is the penalty alone.
    ]]
    WishlistService.ClearAll()
    alpha.levelRange, beta.levelRange = { 28, 32 }, { 34, 38 }
    for _, encounter in ipairs(alpha) do
        ProgressService.MarkDefeated(alpha.name, encounter)
    end
    ProgressService.MarkDefeated(beta.name, beta[1])
    out.suggestionClearedSinks = (rankOf(beta) < rankOf(alpha)) and 1 or 0
    local alphaSuggestion = suggestionFor(alpha)
    out.suggestionKindCleared =
        (alphaSuggestion and alphaSuggestion.kind == "cleared") and 1 or 0
    local betaSuggestion = suggestionFor(beta)
    out.suggestionKindPartial =
        (betaSuggestion and betaSuggestion.kind == "partial") and 1 or 0

    --[[
        The other faction's instance is not offered at all.

        This is the Ragefire Chasm bug: on the numbers it is a perfect fit for a
        level-13 Alliance player, so the ranking led with a dungeon that sits
        inside Orgrimmar. The stub plays an Alliance character, so the three
        branches are driven from the tag rather than from the faction.
    ]]
    WishlistService.ClearAll()
    ProgressService.ClearAll()
    alpha.levelRange, beta.levelRange = { 28, 32 }, { 28, 32 }
    --[[
        Saved rather than assumed nil. Alpha is whichever instance the client lists
        first, which could be one of the two that carry a real `side`, and ending
        this block on `nil` would wipe it -- failing the by-name assertions below
        for the wrong reason the moment the dungeon order changes.
    ]]
    local alphaSideWas = alpha.side
    alpha.side = "Horde"
    out.suggestionHidesOtherFaction = (rankOf(alpha) == math.huge) and 1 or 0
    alpha.side = "Alliance"
    out.suggestionKeepsOwnFaction = (rankOf(alpha) ~= math.huge) and 1 or 0
    -- Nil is "either side", which is every instance but those two.
    alpha.side = nil
    out.suggestionNilSideIsEitherFaction = (rankOf(alpha) ~= math.huge) and 1 or 0
    alpha.side = alphaSideWas

    --[[
        And the reported case itself, by name, because a doctored instance proves
        the filter and not the data. Guarded on presence: the five clients do not
        ship the same instances, and one that does not have it is not a failure.

        The level is 30 here, so Ragefire is well inside the door and would be
        ranked if nothing else stopped it.
    ]]
    local ragefire, stockade
    for _, dungeon in ipairs(InstanceService.GetDungeons()) do
        if dungeon.name == "Ragefire Chasm" then ragefire = dungeon end
        if dungeon.name == "Stormwind Stockade" then stockade = dungeon end
    end
    out.ragefireIsHorde = (not ragefire or ragefire.side == "Horde") and 1 or 0
    out.ragefireNotOfferedToAlliance =
        (not ragefire or rankOf(ragefire) == math.huge) and 1 or 0
    out.stockadeIsAlliance = (not stockade or stockade.side == "Alliance") and 1 or 0
    out.stockadeOfferedToAlliance =
        (not stockade or rankOf(stockade) ~= math.huge) and 1 or 0

    -- GetTop never pads beyond what there is.
    out.suggestionTopCapped = (#SuggestionService.GetTop(3) <= 3) and 1 or 0

    alpha.minLevel, alpha.levelRange = alphaWas[1], alphaWas[2]
    beta.minLevel, beta.levelRange = betaWas[1], betaWas[2]
    reopenQuests(alpha)
    reopenQuests(beta)

    --[[
        Open quests lift an instance, and handing them in puts it back.

        A pair again, but chosen for whether they carry quest data rather than taken
        off the top of the list: the one with quests is given the *worse* band by a
        level, so nothing but the quest term can put it first. Both are unvisited and
        neither is wishlisted, so the other terms cancel.

        Quest data ships for Era's nineteen dungeons, Burning Crusade's sixteen and
        Forever's nine. All five
        clients list at least one of them today, so the -1 branch below is a guard
        rather than a path any of them takes: a client that listed none would
        otherwise record a pass for a rule it never checked.

        The one chosen has to have a quest this level-30 character can pick up, or
        there is nothing for the quest term to count. Season of Discovery's first
        dungeon with quests is Blackrock Depths, which only qualified while Rocknot's
        Ale carried the raw database's required level of 1; corrected to 42, none
        of its quests is in reach at 30 and the pair has to come from further down.

        Which quests are in reach is the service's own count, asked for with the
        door lifted the way the assertions below lift it, rather than the rule
        written out again here: a copy by level alone would call a quest for the
        other faction a reason to go.
    ]]
    WishlistService.ClearAll()
    ProgressService.ClearAll()
    local function hasQuestInReach(dungeon)
        local doorWas = dungeon.minLevel
        dungeon.minLevel = 1
        local suggestion = suggestionFor(dungeon)
        dungeon.minLevel = doorWas
        return suggestion ~= nil and suggestion.quests > 0
    end
    local questInstance, plainInstance
    for _, dungeon in ipairs(InstanceService.GetDungeons()) do
        if #dungeon > 0 then
            if not questInstance and hasQuestInReach(dungeon) then
                questInstance = dungeon
            elseif not plainInstance then
                plainInstance = dungeon
            end
        end
    end
    if questInstance and plainInstance then
        local questWas = { questInstance.minLevel, questInstance.levelRange }
        local plainWas = { plainInstance.minLevel, plainInstance.levelRange }
        handInQuests(plainInstance)
        reopenQuests(questInstance)
        questInstance.minLevel, questInstance.levelRange = 1, { 31, 36 }
        plainInstance.minLevel, plainInstance.levelRange = 1, { 28, 32 }
        out.suggestionQuestsLift =
            (rankOf(questInstance) < rankOf(plainInstance)) and 1 or 0
        -- The same instance, once its quests are handed in. The band it was given
        -- is still the worse one, so it drops back.
        handInQuests(questInstance)
        out.suggestionHandedInQuestsDoNotCount =
            (rankOf(plainInstance) < rankOf(questInstance)) and 1 or 0
        --[[
            What the pane reads is the number still open to this character, which
            is not the number of quests the instance has.

            Both of the rules that make those differ are checked by moving the
            count by one, rather than by recomputing it here -- a test that works
            out the expected number the same way the service does would agree with
            it however wrong both were.

            The quest moved is the one the service itself named, so there is no
            second opinion about which quest it was counting.
        ]]
        reopenQuests(questInstance)
        local open = suggestionFor(questInstance)
        out.suggestionNamesAQuest = (open and open.questName ~= nil) and 1 or 0
        local named
        for _, quest in ipairs(QuestService.GetQuests(questInstance.name)) do
            if open and quest.name == open.questName then named = quest break end
        end

        --[[
            Both of the moves below need that named quest, so a service that stopped
            naming one has to read as a failure here rather than as an error -- an
            error aborts the probe and takes every assertion after it with it, which
            reads as a harness fault rather than as the fault it is.
        ]]
        if named then
            -- Handed in: one fewer reason to go.
            _G.AGC_TEST_COMPLETED_QUESTS[named.id] = true
            out.suggestionCountsOpenQuests =
                (suggestionFor(questInstance).quests == open.quests - 1) and 1 or 0
            _G.AGC_TEST_COMPLETED_QUESTS[named.id] = nil

            -- Out of reach: likewise. The quest is doctored rather than the player's
            -- level, so the instance's door and band stay where this block set them.
            local namedMinWas = named.minLevel
            named.minLevel = 99
            out.suggestionIgnoresQuestsAboveLevel =
                (suggestionFor(questInstance).quests == open.quests - 1) and 1 or 0
            named.minLevel = namedMinWas
        else
            out.suggestionCountsOpenQuests = 0
            out.suggestionIgnoresQuestsAboveLevel = 0
        end
        questInstance.minLevel, questInstance.levelRange = questWas[1], questWas[2]
        plainInstance.minLevel, plainInstance.levelRange = plainWas[1], plainWas[2]
    else
        out.suggestionQuestsLift = -1
        out.suggestionHandedInQuestsDoNotCount = -1
        out.suggestionCountsOpenQuests = -1
        out.suggestionIgnoresQuestsAboveLevel = -1
        out.suggestionNamesAQuest = -1
    end
    _G.AGC_TEST_COMPLETED_QUESTS = {}
    _G.AGC_TEST_LEVEL = levelWas
    WishlistService.ClearAll()
    ProgressService.ClearAll()
    --[[
        Where this character left off.

        No client records it. There is no "last zone" to read and the quest log is
        the nearest thing, which answers what is unfinished rather than where they
        were, so LevellingService watches XP land and remembers where. The stub owns
        the zone and whether it counts as an instance, which makes all three rules
        drivable here: repetition before a zone is believed, instances thrown away,
        and the quest log standing in for a character with nothing recorded yet.
    ]]
    local zoneWas, inInstanceWas = _G.AGC_TEST_ZONE, _G.AGC_TEST_IN_INSTANCE
    local questLogWas = _G.AGC_TEST_QUEST_LOG
    _G.AGC_TEST_QUEST_LOG = {}

    -- One gain is not evidence: a quest handed in at Ironforge pays out there.
    LevellingService.Remember(nil)
    _G.AGC_TEST_ZONE = "Ironforge"
    LevellingService.NoteXPGain()
    out.levellingNeedsRepeatedGains =
        (LevellingService.GetWhereYouLeftOff() == nil) and 1 or 0

    -- Three in the same zone is.
    LevellingService.Remember(nil)
    _G.AGC_TEST_ZONE = "Hillsbrad Foothills"
    _G.AGC_TEST_LEVEL = 32
    LevellingService.NoteXPGain()
    LevellingService.NoteXPGain()
    LevellingService.NoteXPGain()
    local leftOff = LevellingService.GetWhereYouLeftOff()
    out.levellingRemembersAZone = (leftOff
            and leftOff.zone == "Hillsbrad Foothills"
            and leftOff.level == 32
            and leftOff.remembered == true) and 1 or 0

    --[[
        XP earned in a dungeon is not levelling in a zone. Clearing Deadmines pays
        a great deal of it, and answering "where were you" with a dungeon is both
        true and useless -- the panes beside this one are the ones for dungeons.
    ]]
    LevellingService.Remember(nil)
    _G.AGC_TEST_IN_INSTANCE = true
    _G.AGC_TEST_ZONE = "The Deadmines"
    LevellingService.NoteXPGain()
    LevellingService.NoteXPGain()
    LevellingService.NoteXPGain()
    out.levellingIgnoresInstanceGains =
        (LevellingService.GetWhereYouLeftOff() == nil) and 1 or 0
    _G.AGC_TEST_IN_INSTANCE = false

    -- How long ago, in whole days, so the pane can say "yesterday" rather than a
    -- timestamp. Set three days back; the service does the arithmetic.
    LevellingService.Remember("Arathi Highlands", 35, time() - 3 * 86400)
    local aged = LevellingService.GetWhereYouLeftOff()
    out.levellingAgesTheMemory = (aged and aged.days == 3) and 1 or 0

    --[[
        The quests still open there, counted off the log's zone headers rather than
        its rows: a row belongs to the header above it, and five rows here are two
        quests in the remembered zone.
    ]]
    LevellingService.Remember("Arathi Highlands", 35)
    _G.AGC_TEST_QUEST_LOG = {
        { title = "Arathi Highlands", isHeader = true },
        { title = "Lost Deathstalkers", questID = 661 },
        { title = "Stromgarde Badge", questID = 664 },
        { title = "Wetlands", isHeader = true },
        { title = "The Absent-Minded Prospector", questID = 1393 },
    }
    local counted = LevellingService.GetWhereYouLeftOff()
    out.levellingCountsQuestsInZone = (counted and counted.quests == 2) and 1 or 0

    -- And their names, which is what the badge on that pane hangs in a tooltip.
    out.levellingNamesTheQuests = (counted and counted.questTitles
            and #counted.questTitles == 2
            and counted.questTitles[1] == "Lost Deathstalkers"
            and counted.questTitles[2] == "Stromgarde Badge") and 1 or 0

    --[[
        Nothing recorded -- a character who was levelling before the addon learned
        to watch -- and the log answers instead, with the zone holding most of it.
        Reported as a deduction rather than a memory, because the pane words it as
        one.
    ]]
    LevellingService.Remember(nil)
    local deduced = LevellingService.GetWhereYouLeftOff()
    out.levellingFallsBackToQuestLog = (deduced
            and deduced.zone == "Arathi Highlands"
            and deduced.quests == 2
            and deduced.remembered == false) and 1 or 0

    --[[
        The classic-line half of the quest log shim, which nothing else here
        reaches: the stub answers as the mainline family does, so C_QuestLog is
        taken away to force the other branch. The same facts arrive as a list
        rather than a table and in a different order, and reading that order wrong
        is the whole risk of the shim.
    ]]
    local getInfoWas = C_QuestLog.GetInfo
    local getCountWas = C_QuestLog.GetNumQuestLogEntries
    C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = nil, nil
    _G.GetNumQuestLogEntries = function() return 2, 1 end
    _G.GetQuestLogTitle = function(index)
        if index == 1 then return "Westfall", nil, nil, true end
        return "Red Linen Goods", 12, nil, false, nil, nil, nil, 5541
    end
    local header = Compat.GetQuestLogEntry(1)
    local row = Compat.GetQuestLogEntry(2)
    out.questLogShimReadsClassicApi = (Compat.GetNumQuestLogEntries() == 2
            and header and header.isHeader == true and header.title == "Westfall"
            and row and row.isHeader == false and row.level == 12
            and row.questID == 5541) and 1 or 0
    C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = getInfoWas, getCountWas
    _G.GetNumQuestLogEntries, _G.GetQuestLogTitle = nil, nil

    LevellingService.Remember(nil)
    _G.AGC_TEST_ZONE, _G.AGC_TEST_IN_INSTANCE = zoneWas, inInstanceWas
    _G.AGC_TEST_QUEST_LOG = questLogWas or {}

    --[[
        The pane beside the big one: what opens up next, which the ranking can
        never offer because it leaves out everything the player cannot enter.

        Driven off the highest door this client ships rather than off a number, so
        it does not become a test of which client is running. At that level nothing
        is above the player, so the two doctored doors are the only candidates.
    ]]
    local ceiling = 0
    for _, instance in ipairs(InstanceService.GetDungeons()) do
        if instance.minLevel and instance.minLevel > ceiling then
            ceiling = instance.minLevel
        end
    end
    for _, instance in ipairs(InstanceService.GetRaids()) do
        if instance.minLevel and instance.minLevel > ceiling then
            ceiling = instance.minLevel
        end
    end
    local alphaMinWas, betaMinWas = alpha.minLevel, beta.minLevel
    _G.AGC_TEST_LEVEL = ceiling
    alpha.minLevel, beta.minLevel = nil, nil
    out.unlockIsNilAtTheCeiling =
        (SuggestionService.GetNextUnlock() == nil) and 1 or 0

    alpha.minLevel = ceiling + 10
    local unlock = SuggestionService.GetNextUnlock()
    out.unlockIsAboveThePlayer = (unlock
            and unlock.instance == alpha
            and unlock.kind == "locked"
            and unlock.unlockLevel == ceiling + 10) and 1 or 0

    -- The nearest door, not the first one the lists happen to hold.
    beta.minLevel = ceiling + 5
    unlock = SuggestionService.GetNextUnlock()
    out.unlockIsTheNearestDoor = (unlock and unlock.instance == beta) and 1 or 0

    -- And that is what the companion pane holds, rather than the runner-up the
    -- arrows used to leave stranded in it.
    local companion = SuggestionService.GetCompanion(SuggestionService.GetRanked())
    out.companionIsTheNextUnlock =
        (companion and companion.instance == beta) and 1 or 0

    --[[
        With nothing left to unlock the character is at the cap, where the raids are
        the content they have not run.

        The -1 branch is for a client whose listed raids carry no encounters, so
        none is ever ranked and there is no raid for the pane to fall back to.
        Forever took it until its own two raids had bosses; no client takes it now.
    ]]
    alpha.minLevel, beta.minLevel = nil, nil
    local raidNames = {}
    for _, instance in ipairs(InstanceService.GetRaids()) do
        if #instance > 0 then raidNames[instance.name] = true end
    end
    if next(raidNames) then
        companion = SuggestionService.GetCompanion(SuggestionService.GetRanked())
        out.companionFallsBackToARaid =
            (companion and raidNames[companion.name] == true) and 1 or 0
    else
        out.companionFallsBackToARaid = -1
    end

    alpha.minLevel, beta.minLevel = alphaMinWas, betaMinWas
    _G.AGC_TEST_LEVEL = levelWas

    --[[
        UI.Init's two passes, with a component registered *after* the one that reaches
        for it -- which is the arrangement that broke.

        ui/UI.xml decides the order of the first pass, so a component acting on
        another from its own Init sees whatever that file's position gives it. The
        journal's landing tab did exactly that: EncounterJournalTabs ends by clicking
        its first tab, and when that became Suggested Content -- five lines further
        down ui/UI.xml -- the click ran against a component whose Init had not run.

        Both halves are asserted. That PostInit runs at all is the fix; that it runs
        after the later component's Init is the whole point of it, and a PostInit
        called from inside the first loop would still pass the first assertion.
    ]]
    local order = {}
    local actor = { Init = function() order[#order + 1] = "actor-init" end,
                    PostInit = function() order[#order + 1] = "actor-post" end }
    local late = { Init = function() order[#order + 1] = "late-init" end }
    UI.Add(actor)
    UI.Add(late)
    UI.Init()
    out.uiRunsPostInit = (order[#order] == "actor-post") and 1 or 0
    local actorPost, lateInit
    for index, step in ipairs(order) do
        if step == "actor-post" then actorPost = index end
        if step == "late-init" then lateInit = index end
    end
    out.uiPostInitWaitsForEveryInit =
        (actorPost and lateInit and lateInit < actorPost) and 1 or 0

    --[[
        Pretending to be another client, which ui/ClientTuner.lua drives.

        Checked from every client rather than one, because the claim is that the
        flags alone decide what shows: a Forever pretend has to give Forever's list
        whichever client is really running. The counts are the same ones asserted
        for each real client below, so the two cannot drift apart.
    ]]
    --[[
        The loot filter is covered here too, and deliberately.

        It reads isVanillaLoot, isEraClient, isTBC and the active season, every one
        of which SetPretend recomputes. If it did not follow, the tuner would show
        the right dungeon list with the wrong loot inside it, which is worse than
        showing nothing: the list is obviously another client's, a drop is not.

        The strings are the same ones asserted for each real client below.
    ]]
    local PRETEND_WANT = {
        { "era", 19, 6, "1,2,4,7" },
        { "sod", 18, 10, "1,3,4" },
        { "tbc", 19, 6, "1,5,7" },
        { "forever", 28, 2, "1,2,4,6,7" },
    }
    local LOOT_PROBE = { { id = 1, filter = "all" }, { id = 2, filter = "era" },
        { id = 3, filter = "sod" }, { id = 4, filter = "classic" },
        { id = 5, filter = "tbc" }, { id = 6, filter = "forever" },
        { id = 7, filter = "restricted" } }

    local function LootNow()
        local kept = { }
        local got = AdventureGuideNavigationService.GetEncounterLoot(
            { name = "Pretend probe", loot = LOOT_PROBE }).loot
        for _, id in ipairs(got) do kept[#kept + 1] = tostring(id) end
        return table.concat(kept, ",")
    end

    local problems = { }
    for _, want in ipairs(PRETEND_WANT) do
        local name, wantDungeons, wantRaids, wantLoot =
            want[1], want[2], want[3], want[4]
        if not Compat.SetPretend(name) then
            problems[#problems + 1] = "SetPretend refused " .. name
        else
            local gotDungeons = #(InstanceService.GetDungeons() or { })
            local gotRaids = #(InstanceService.GetRaids() or { })
            if gotDungeons ~= wantDungeons or gotRaids ~= wantRaids then
                problems[#problems + 1] = ("%s gave %d/%d, wanted %d/%d"):format(
                    name, gotDungeons, gotRaids, wantDungeons, wantRaids)
            end
            local gotLoot = LootNow()
            if gotLoot ~= wantLoot then
                problems[#problems + 1] = ("%s loot gave %s, wanted %s"):format(
                    name, gotLoot, wantLoot)
            end
        end
    end
    if Compat.SetPretend("nonsense") then
        problems[#problems + 1] = "an unknown client name was accepted"
    end
    Compat.ClearPretend()
    if Compat.flavor ~= out.flavor then
        problems[#problems + 1] =
            "ClearPretend left flavor as " .. tostring(Compat.flavor)
    end
    local realLevel = Compat.GetPlayerLevel()
    Compat.SetPretendLevel(42)
    if Compat.GetPlayerLevel() ~= 42 then
        problems[#problems + 1] = "the pretend level was ignored"
    end
    Compat.SetPretendLevel(nil)
    if Compat.GetPlayerLevel() ~= realLevel then
        problems[#problems + 1] = "the real level did not come back"
    end
    out.pretendFailures = table.concat(problems, "; ")

    --[[
        The Forever map button hands off to Leatrix Maps through its slash command,
        so what is checked is each reason for not calling it and, last, the words
        it is called with. Every other client must refuse before looking for it.
    ]]
    local sent, version = "", "1.60.31"
    local addOns = { IsAddOnLoaded = C_AddOns.IsAddOnLoaded, GetAddOnMetadata = C_AddOns.GetAddOnMetadata }
    local leatrix = { LeatrixMapsService.GetStatus("City of Dalaran") }
    C_AddOns.IsAddOnLoaded = function(name) return name == "Leatrix_Maps" end
    C_AddOns.GetAddOnMetadata = function() return version end
    SlashCmdList["Leatrix_Maps"] = function(message) sent = message end
    _G.WorldMapFrame = { IsShown = function() return true end }
    leatrix[#leatrix + 1] = (LeatrixMapsService.GetStatus("Scarlet Enclave"))
    version = "1.60.26"
    leatrix[#leatrix + 1] = (LeatrixMapsService.GetStatus("City of Dalaran"))
    version = "1.60.31"
    _G.LeaMapsDB = { ShowDungeonMaps = "Off" }
    leatrix[#leatrix + 1] = (LeatrixMapsService.GetStatus("City of Dalaran"))
    _G.LeaMapsDB = nil
    LeatrixMapsService.Open("Krol'dok Stronghold")
    leatrix[#leatrix + 1] = sent
    -- Blackmaw Hold's map came later than the rest; before it "blackmaw" opens another.
    version = "1.60.32"
    leatrix[#leatrix + 1] = (LeatrixMapsService.GetStatus("Blackmaw Hold"))
    version = "1.60.33"
    leatrix[#leatrix + 1] = (LeatrixMapsService.GetStatus("Blackmaw Hold"))

    --[[
        Leatrix Maps 1.60.39's dungeon list, in its order. "/ltm dun <word>" takes a
        number as an index, otherwise the first entry whose lowercased name contains
        the word. So each instance's word is run through that same matcher here and
        must land on the entry named for it, not merely on some entry.
    ]]
    -- Source: Leatrix_Maps.lua previewList, Leatrix Maps 1.60.39. Update it together
    -- with SEARCH_WORDS (services/LeatrixMapsService.lua), or when a newer Leatrix
    -- version is to be supported.
    local LEATRIX_LIST = {
        "Ragefire Chasm", "The Deadmines", "Wailing Caverns", "Shadowfang Keep",
        "The Stockade", "Blackfathom Deeps", "Gnomeregan", "Razorfen Kraul",
        "Scarlet Monastery", "Razorfen Downs", "Uldaman", "Zul'Farrak", "Maraudon",
        "Temple of Atal'Hakkar", "Blackrock Depths", "Blackrock Spire", "Molten Core",
        "Blackwing Lair", "Dire Maul", "Scholomance", "Stratholme", "Zul'Gurub",
        "Onyxia's Lair", "Ruins of Ahn'Qiraj", "Temple of Ahn'Qiraj", "Naxxramas",
        "City of Dalaran", "Excavation Site: Wetlands", "The Ruins of Lordaeron",
        "The Hall of Thanes", "The Drowned City", "Krol'dok Stronghold", "Alcaz Prison",
        "Blackmaw Hold", "The Shaper's Terrace",
    }
    local LEATRIX_ENTRY = {
        ["Ragefire Chasm"] = "Ragefire Chasm",
        ["The Deadmines"] = "The Deadmines",
        ["Wailing Caverns"] = "Wailing Caverns",
        ["Shadowfang Keep"] = "Shadowfang Keep",
        ["Stormwind Stockade"] = "The Stockade",
        ["Blackfathom Deeps"] = "Blackfathom Deeps",
        ["Gnomeregan"] = "Gnomeregan",
        ["Razorfen Kraul"] = "Razorfen Kraul",
        ["Scarlet Monastery"] = "Scarlet Monastery",
        ["Razorfen Downs"] = "Razorfen Downs",
        ["Uldaman"] = "Uldaman",
        ["Zul'Farrak"] = "Zul'Farrak",
        ["Maraudon"] = "Maraudon",
        ["The Temple of Atal'hakkar"] = "Temple of Atal'Hakkar",
        ["Blackrock Depths"] = "Blackrock Depths",
        ["Blackrock Spire"] = "Blackrock Spire",
        ["Molten Core"] = "Molten Core",
        ["Blackwing Lair"] = "Blackwing Lair",
        ["Dire Maul"] = "Dire Maul",
        ["Scholomance"] = "Scholomance",
        ["Stratholme"] = "Stratholme",
        ["Zul'Gurub"] = "Zul'Gurub",
        ["Onyxia's Lair"] = "Onyxia's Lair",
        ["Ruins of Ahn'Qiraj"] = "Ruins of Ahn'Qiraj",
        ["Temple of Ahn'Qiraj"] = "Temple of Ahn'Qiraj",
        ["Naxxramas"] = "Naxxramas",
        ["City of Dalaran"] = "City of Dalaran",
        ["Excavation Site: Wetlands"] = "Excavation Site: Wetlands",
        ["Ruins of Lordaeron"] = "The Ruins of Lordaeron",
        ["The Hall of Thanes"] = "The Hall of Thanes",
        ["The Drowned City"] = "The Drowned City",
        ["Krol'dok Stronghold"] = "Krol'dok Stronghold",
        ["Alcaz Prison"] = "Alcaz Prison",
        ["Blackmaw Hold"] = "Blackmaw Hold",
        ["The Shaper's Terrace"] = "The Shaper's Terrace",
    }
    local function LeatrixMatch(word)
        local arg = select(2, string.match(("dun " .. word):lower(), "^(%S+) (%S+)$"))
        if not arg then return nil end
        local index = tonumber(arg)
        if not index then
            for i, name in ipairs(LEATRIX_LIST) do
                if string.find(name:lower(), arg, 1, true) then index = i; break end
            end
        end
        return LEATRIX_LIST[index]
    end
    local wordProblems, checked = {}, {}
    local function CheckWord(instanceName)
        if checked[instanceName] then return end
        checked[instanceName] = true
        local want = LEATRIX_ENTRY[instanceName]
        local status, word = LeatrixMapsService.GetStatus(instanceName)
        local got = word and LeatrixMatch(word)
        -- An instance Leatrix draws no map for (Forever's raids) is fine to leave
        -- uncovered; one it does draw must have a word that reaches it.
        local leatrixHasIt = false
        for _, listName in ipairs(LEATRIX_LIST) do
            if listName == instanceName then leatrixHasIt = true end
        end
        if not want and not leatrixHasIt and not LeatrixMapsService.Covers(instanceName) then
            return
        end
        if not want then
            wordProblems[#wordProblems + 1] = instanceName .. " has no expected entry"
        elseif status ~= "ok" or got ~= want then
            wordProblems[#wordProblems + 1] = ("%s: %s %s opens %s, wanted %s"):format(
                instanceName, tostring(status), tostring(word), tostring(got), want)
        end
    end
    version = "1.60.39"
    if Compat.isForever then
        for _, list in ipairs({ InstanceService.GetDungeons() or {}, InstanceService.GetRaids() or {} }) do
            for _, instance in ipairs(list) do CheckWord(instance.name) end
        end
        for instanceName in pairs(LEATRIX_ENTRY) do CheckWord(instanceName) end
    end
    table.sort(wordProblems)
    out.leatrixWordProblems = table.concat(wordProblems, "; ")

    C_AddOns.IsAddOnLoaded, C_AddOns.GetAddOnMetadata = addOns.IsAddOnLoaded, addOns.GetAddOnMetadata
    SlashCmdList["Leatrix_Maps"], _G.WorldMapFrame = nil, nil
    out.leatrix = table.concat(leatrix, ", ")

    -- Covered means the map button goes to Leatrix even where our own tiles exist,
    -- installed or not, so Forever never opens a blank tiled map. Nowhere else.
    local covered = 0
    for _, list in ipairs({ InstanceService.GetDungeons() or {}, InstanceService.GetRaids() or {} }) do
        for _, instance in ipairs(list) do
            if LeatrixMapsService.Covers(instance.name) then covered = covered + 1 end
        end
    end
    out.leatrixCovered = covered
    out.leatrixCoversUnknown = LeatrixMapsService.Covers("Scarlet Enclave") and 1 or 0

    --[[
        Encounter-level client tags. A boss tagged forever exists only on Forever and
        one tagged noforever everywhere else; an untagged boss is everywhere. One
        synthetic dungeon carries one of each, so what every consumer sees per
        client is visible at a glance: the journal's list, the tracker's rows, the
        discovery total, kill detection by encounter ID (ENCOUNTER_END) and by name
        (AGC_SimulateKill, AGC_MarkDefeated), the run's end, and the wishlist's
        boss attribution.

        Registered last, after every count above, so it cannot shift one of them.
    ]]
    do
        local probeHalls = {
            name = "Probe Halls", seasonFilter = "all",
            { name = "Untagged", encounterID = 99001,
                loot = { { id = 99101 } } },
            { name = "Forever Only", encounterID = 99002, filter = "forever",
                loot = { { id = 99100 } } },
            { name = "Not Forever", encounterID = 99003, filter = "noforever",
                loot = { { id = 99100 } } },
        }
        InstanceService.AddDungeon(probeHalls)
        local function joinNames(list, field)
            local names = { }
            for _, entry in ipairs(list) do
                names[#names + 1] = field and entry[field] or entry.name
            end
            return table.concat(names, ",")
        end
        local function defeatedNames()
            local names = { }
            for _, encounter in ipairs(probeHalls) do
                if encounter.defeated == 1 then names[#names + 1] = encounter.name end
            end
            return table.concat(names, ",")
        end

        out.encounterTagIncluded = joinNames(InstanceService.GetEncounters(probeHalls))
        out.encounterTagFound = InstanceService.FindClientInstance("Probe Halls") == probeHalls
            and 1 or 0
        local rows, _, total = DungeonTrackerService.GetRows(probeHalls)
        out.encounterTagTracker = joinNames(rows) .. "/" .. tostring(total)
        local _, discoveryTotal = DiscoveryService.GetProgress(probeHalls)
        out.encounterTagDiscoveryTotal = discoveryTotal

        local toasts = { }
        _G.AdventureGuideClassicEventToastManager = {
            ShowEncounterDefeatedToast = function(_, name) toasts[#toasts + 1] = name end,
        }
        local instanceWas = _G.AGC_TEST_INSTANCE
        _G.AGC_TEST_INSTANCE = { name = "Probe Halls", type = "party" }
        ProgressService.ClearAll()
        DungeonTrackerService.ClearRun(nil)

        -- By encounter ID, as Forever reports a kill: one ENCOUNTER_END per boss.
        _G.__FireEvent("ENCOUNTER_END", 99001, "Untagged", 1, 5, 1)
        _G.__FireEvent("ENCOUNTER_END", 99002, "Forever Only", 1, 5, 1)
        _G.__FireEvent("ENCOUNTER_END", 99003, "Not Forever", 1, 5, 1)
        out.encounterTagKilledById = defeatedNames()
        local run = DungeonTrackerService.GetRun("Probe Halls")
        out.encounterTagRunEnded = (run and run.endedAt) and 1 or 0
        out.encounterTagProgress = (ProgressService.IsDefeated("Probe Halls", probeHalls[1]) and "U" or "")
            .. (ProgressService.IsDefeated("Probe Halls", probeHalls[2]) and "F" or "")
            .. (ProgressService.IsDefeated("Probe Halls", probeHalls[3]) and "N" or "")
        _G.AGC_ResetInstance("Probe Halls")

        -- By name, through the same lookup and through the bare marking path.
        for _, name in ipairs({ "Untagged", "Forever Only", "Not Forever" }) do
            pcall(_G.AGC_SimulateKill, "Probe Halls", name)
        end
        out.encounterTagKilledByName = defeatedNames()
        _G.AGC_ResetInstance("Probe Halls")
        for _, name in ipairs({ "Untagged", "Forever Only", "Not Forever" }) do
            pcall(_G.AGC_MarkDefeated, "Probe Halls", name)
        end
        out.encounterTagMarked = defeatedNames()
        _G.AGC_ResetInstance("Probe Halls")
        pcall(_G.AGC_MarkInstanceDefeated, "Probe Halls")
        out.encounterTagMarkedAll = defeatedNames()
        _G.AGC_ResetInstance("Probe Halls")

        -- 99100 drops from both tagged bosses; the one this client has is named.
        WishlistService.AddItem(99100, "link", "Item", "Unknown", "Probe Halls")
        WishlistService.RepairSources()
        local entry = WishlistService.GetWishlist()[99100]
        out.encounterTagWishlistBoss = entry and entry.sourceBoss or "none"
        WishlistService.RemoveItem(99100)

        _G.AdventureGuideClassicEventToastManager = nil
        _G.AGC_TEST_INSTANCE = instanceWas
        ProgressService.ClearAll()
        DungeonTrackerService.ClearRun(nil)

        -- The same two tags on a loot entry.
        local kept = { }
        for _, id in ipairs(AdventureGuideNavigationService.GetEncounterLoot({ loot = {
            { id = 1 }, { id = 2, filter = "forever" }, { id = 3, filter = "noforever" },
        } }).loot) do
            kept[#kept + 1] = tostring(id)
        end
        out.lootForeverTags = table.concat(kept, ",")
    end

    --[[
        Loot search asks the client only for items this client's loot filter keeps:
        872 (classic) and 5187 (tbc) on Rhahk'Zor, 276434 (forever) on the Black
        Guard Swordsmith. The stub's item info knows no names, so every kept item is
        requested. An id the client cannot load reports failure, and it must leave
        the pending set, or the search waiting on it never re-runs.
    ]]
    do
        local requestWas = C_Item.RequestLoadItemDataByID
        local requested = { }
        local requests = { }
        C_Item.RequestLoadItemDataByID = function(id)
            requested[id] = true
            requests[#requests + 1] = id
        end
        local reruns = 0
        SearchService.ClearSearch()
        SearchService.SearchLoot("zzz", function() reruns = reruns + 1 end)
        C_Item.RequestLoadItemDataByID = requestWas
        local asked = { }
        for _, id in ipairs({ 872, 5187, 276434 }) do
            asked[#asked + 1] = id .. ":" .. (requested[id] and 1 or 0)
        end
        out.searchRequestsFiltered = table.concat(asked, ",")
        for _, id in ipairs(requests) do
            _G.__FireEvent("ITEM_DATA_LOAD_RESULT", id, false)
        end
        out.searchRerunsAfterFailedLoads = (#requests > 0 and reruns == 1) and 1 or 0
        SearchService.ClearSearch()
    end

    --[[
        The combat log's UNIT_DIED names a creature by NPC ID, which is not an
        encounter ID. Gahz'rilla's encounter ID is 594 and his NPC 7273: a creature
        594 dying must not mark him, 7273 must. Noxxion (no `npcs`) and Archmage
        Arugal (a placeholder `npcs` list shared with other bosses) still match on
        an encounter ID that is their NPC ID, as Era's data relies on. One of The
        Seven (9040) dying does not mark the group fight Chest of The Seven. The dying
        name is deliberately not the boss's, so only the ID can match. The handler
        is called directly: Forever does not register the combat log at all.
        "-" is a boss this client does not show.
    ]]
    do
        local frame
        for _, f in ipairs(_G.__Frames()) do
            if f:IsEventRegistered("CHAT_MSG_SYSTEM") and f:IsEventRegistered("BOSS_KILL")
                and f:IsEventRegistered("UPDATE_MOUSEOVER_UNIT") then
                frame = f
            end
        end
        local infoWas = _G.CombatLogGetCurrentEventInfo
        local instanceWas = _G.AGC_TEST_INSTANCE
        _G.AdventureGuideClassicEventToastManager = nil
        local function verdict(instanceName, bossName, npcId)
            local inst = InstanceService.FindFilteredInstance(instanceName)
            local target
            for _, encounter in ipairs(inst and Bosses(inst) or { }) do
                if encounter.name == bossName then target = encounter end
            end
            if not target then return npcId .. ":-" end
            _G.AGC_ResetInstance(instanceName)
            _G.AGC_TEST_INSTANCE = { name = instanceName, type = "party" }
            _G.CombatLogGetCurrentEventInfo = function()
                return 0, "UNIT_DIED", false, nil, nil, 0, 0,
                    "Creature-0-0-0-0-" .. npcId .. "-0000000000", "Somebody Else"
            end
            frame.__scripts.OnEvent(frame, "COMBAT_LOG_EVENT_UNFILTERED")
            local marked = target.defeated == 1
            _G.AGC_ResetInstance(instanceName)
            return npcId .. ":" .. (marked and 1 or 0)
        end
        out.unitDiedByNpcId = table.concat({
            verdict("Zul'Farrak", "Gahz'rilla", 594),
            verdict("Zul'Farrak", "Gahz'rilla", 7273),
            verdict("Maraudon", "Noxxion", 13282),
            verdict("Shadowfang Keep", "Archmage Arugal", 4275),
            verdict("Blackrock Depths", "Chest of The Seven", 9040),
        }, ",")
        _G.CombatLogGetCurrentEventInfo = infoWas
        _G.AGC_TEST_INSTANCE = instanceWas
        ProgressService.ClearAll()
    end

    --[[
        Quest help data, checked on every quest of both factions. A point is a
        percentage beside the map it is on; one without a map, or outside 0..100,
        is a pin in the wrong place.
    ]]
    do
        local problems, seen = { }, { }
        local points, objectives, turnIns = 0, 0, 0
        -- The largest number in any point. Percentages reach well past 1; a set that
        -- never does was written as fractions, and every pin would land in a corner.
        local largest = 0
        local function isPoint(value)
            if not (type(value) == "table" and #value == 2
                and type(value[1]) == "number" and type(value[2]) == "number"
                and value[1] >= 0 and value[1] <= 100 and value[2] >= 0 and value[2] <= 100) then
                return false
            end
            largest = math.max(largest, value[1], value[2])
            return true
        end
        local function isSide(value) return value == nil or value == "Alliance" or value == "Horde" end
        local function isMap(value) return type(value) == "number" and value > 0 end
        local function named(list)
            if list == nil then return true end
            if type(list) ~= "table" or #list == 0 then return false end
            for _, entry in ipairs(list) do
                if type(entry.id) ~= "number" or type(entry.name) ~= "string"
                    or entry.name == "" then return false end
            end
            return true
        end
        local function inspect(quest)
            if seen[quest] then return end
            seen[quest] = true
            local function bad(why) problems[#problems + 1] = tostring(quest.id) .. " " .. why end
            if quest.startAt ~= nil then
                points = points + 1
                if not isPoint(quest.startAt) then bad("startAt") end
                if not isMap(quest.startZoneMap) then bad("startAt without a map") end
                if quest.startsInside then bad("startAt and startsInside") end
            end
            if quest.endAt ~= nil then
                if not isPoint(quest.endAt) then bad("endAt") end
                if not isMap(quest.endZoneMap) then bad("endAt without a map") end
                if quest.endsInside then bad("endAt and endsInside") end
            end
            if quest.endsInside ~= nil and not (quest.endsInside == true and quest.endedBy) then bad("endsInside") end
            if quest.startsInside ~= nil and quest.startsInside ~= true then bad("startsInside") end
            if not isSide(quest.startSide) then bad("startSide") end
            if quest.startSide and (quest.startKind or not quest.startedBy) then bad("startSide without an NPC") end
            if quest.otherStarts ~= nil then
                if type(quest.otherStarts) ~= "table" or #quest.otherStarts == 0 then bad("otherStarts") end
                if quest.startKind or not quest.startedBy then bad("otherStarts without an NPC") end
                for index, other in ipairs(type(quest.otherStarts) == "table" and quest.otherStarts or { }) do
                    local which = "otherStarts[" .. index .. "] "
                    if type(other.startedBy) ~= "string" or other.startedBy == "" then bad(which .. "startedBy") end
                    if not isSide(other.startSide) then bad(which .. "startSide") end
                    if other.startAt ~= nil then
                        if not isPoint(other.startAt) then bad(which .. "startAt") end
                        if not isMap(other.startZoneMap) then bad(which .. "startAt without a map") end
                        if other.startsInside then bad(which .. "startAt and startsInside") end
                    end
                end
            end
            if quest.startKind ~= nil and quest.startKind ~= "object" and quest.startKind ~= "item" then bad("startKind") end
            if quest.startKind ~= nil and not quest.startedBy then bad("startKind without startedBy") end
            if quest.endKind ~= nil and quest.endKind ~= "object" then bad("endKind") end
            if quest.endedBy ~= nil then turnIns = turnIns + 1 end
            if (quest.endZone or quest.endZoneMap or quest.endAt or quest.endKind) and not quest.endedBy then bad("end fields without endedBy") end
            if quest.objective ~= nil then
                objectives = objectives + 1
                if type(quest.objective) ~= "string" or quest.objective == "" then bad("objective") end
            end
            if not named(quest.requires) then bad("requires") end
            if not named(quest.requiresAll) then bad("requiresAll") end
        end
        local factionWas = _G.UnitFactionGroup
        for _, side in ipairs({ "Alliance", "Horde" }) do
            _G.UnitFactionGroup = function() return side, side end
            for _, entry in ipairs(QuestService.GetAllQuests()) do inspect(entry.quest) end
        end
        _G.UnitFactionGroup = factionWas
        table.sort(problems)
        out.questDataProblems = table.concat(problems, "; ")
        out.questDataHasPoints = points > 0 and 1 or 0
        out.questDataPointsArePercent = largest > 1 and 1 or 0
        out.questDataHasObjectives = objectives > 0 and 1 or 0
        out.questDataHasTurnIns = turnIns > 0 and 1 or 0
    end

    --[[
        What QuestService says about one quest: where it starts, where it is handed in
        and what comes first. The fields are percentages and raw map ids; the answers
        are fractions, and a map id only where this client knows the map.
    ]]
    do
        local quest = {
            id = 990001, name = "Probe Quest", side = "Horde",
            startedBy = "Giver", startZone = "Zone A", startZoneMap = 1456, startAt = { 75.6, 31.2 },
            endedBy = "Crate", endKind = "object", endZone = "Zone B", endZoneMap = 1457,
            endAt = { 35.2, 8.4 },
            requires = { { id = 990002, name = "One" }, { id = 990003, name = "Other" } },
            requiresAll = { { id = 990004, name = "Both" } },
        }
        local inside = { id = 990005, name = "Inside", startedBy = "Rocknot", startZone = "Depths",
            startZoneMap = 243, startsInside = true,
            endedBy = "Plugger", endZone = "Depths", endZoneMap = 243, endsInside = true }
        local fromItem = { id = 990006, name = "Item", startedBy = "A Note", startKind = "item" }
        local bare = { id = 990007, name = "Bare" }
        -- Three givers: the first is the Horde's, the second the Alliance's, the third
        -- anyone's. And one whose every giver is the Horde's.
        local heralds = { id = 990008, name = "Heralds",
            startedBy = "Horde Herald", startedById = 11, startedByDisplay = 21, startSide = "Horde",
            startZone = "Zone A", startZoneMap = 1456, startAt = { 10, 20 },
            otherStarts = {
                { startedBy = "Alliance Herald", startedById = 12, startedByDisplay = 22,
                    startSide = "Alliance", startZone = "Zone B", startZoneMap = 1457, startAt = { 30, 40 } },
                { startedBy = "Either Herald", startedById = 13, startZone = "Depths",
                    startZoneMap = 243, startsInside = true },
            } }
        local hordeOnly = { id = 990009, name = "Horde Only Givers",
            startedBy = "First", startSide = "Horde",
            otherStarts = { { startedBy = "Second", startSide = "Horde" } } }
        local neutralFirst = { id = 990014, name = "Either First", startedBy = "Anyone",
            otherStarts = { { startedBy = "Alliance Herald", startSide = "Alliance" } } }
        local eitherNext = { id = 990015, name = "Either Next", startedBy = "First", startSide = "Horde",
            otherStarts = { { startedBy = "Anyone", startZone = "Depths", startsInside = true },
                { startedBy = "Alliance Herald", startSide = "Alliance" } } }
        -- Prerequisites: two quests of one name, and one for each faction.
        local chained = { id = 990016, name = "Chained",
            requires = { { id = 990010, name = "Twin" }, { id = 990011, name = "Twin" },
                { id = 990012, name = "For the Horde" }, { id = 990013, name = "For the Alliance" } },
            requiresAll = { { id = 990011, name = "Twin" } } }
        local forHorde = { id = 990012, name = "For the Horde", side = "Horde" }
        local forAlliance = { id = 990013, name = "For the Alliance", side = "Alliance" }
        QuestService.Register("__QuestHelpProbe", { quest, inside, fromItem, bare, heralds,
            hordeOnly, neutralFirst, eitherNext, chained, forHorde, forAlliance })

        local function place(p)
            if not p then return "nil" end
            return ("%s|%s|%s|%s|%s|%s"):format(p.name, p.kind, tostring(p.zone), tostring(p.mapID),
                p.x and ("%.3f"):format(p.x) or "nil", p.y and ("%.3f"):format(p.y) or "nil")
        end
        out.questStart = place(QuestService.GetStart(quest))
        out.questTurnIn = place(QuestService.GetTurnIn(quest))
            .. "|" .. tostring(QuestService.GetTurnIn(quest).inside)
        out.questStartInside = place(QuestService.GetStart(inside))
            .. "|" .. tostring(QuestService.GetStart(inside).inside)
        out.questTurnInInside = place(QuestService.GetTurnIn(inside))
            .. "|" .. tostring(QuestService.GetTurnIn(inside).inside)
        out.questStartItem = place(QuestService.GetStart(fromItem))
        out.questStartBare = place(QuestService.GetStart(bare)) .. "," .. place(QuestService.GetTurnIn(bare))

        local getMapInfo = C_Map.GetMapInfo
        C_Map.GetMapInfo = function() return nil end
        out.questStartNoMap = place(QuestService.GetStart(quest))
        out.mapUsableNo = Compat.IsMapUsable(1456) and 1 or 0
        C_Map.GetMapInfo = function() error("raised, as these clients do") end
        out.mapUsableRaise = Compat.IsMapUsable(1456) and 1 or 0
        C_Map.GetMapInfo = getMapInfo
        out.mapUsableYes = (Compat.IsMapUsable(1456) and not Compat.IsMapUsable(nil)) and 1 or 0

        _G.AGC_TEST_COMPLETED_QUESTS[990003] = true
        local function prerequisites(of)
            local parts = { }
            for _, p in ipairs(QuestService.GetPrerequisites(of)) do
                parts[#parts + 1] = ("%d:%s:%d:%s"):format(p.id, p.name, p.done and 1 or 0, p.all and "all" or "any")
            end
            return table.concat(parts, ",")
        end
        out.questPrerequisites = prerequisites(quest)
        _G.AGC_TEST_COMPLETED_QUESTS[990003] = nil
        out.questNoPrerequisites = #QuestService.GetPrerequisites(bare)

        --[[
            The giver for the player's faction, with the id and model that go with
            it, and the prerequisites that are theirs to do. The stub's player is
            Alliance; the same questions are asked again as Horde, and as a character
            whose faction the client does not say.
        ]]
        local function giver(of)
            local p = QuestService.GetStart(of)
            return place(p) .. "|" .. tostring(p.id) .. "|" .. tostring(p.display)
                .. "|" .. tostring(p.side) .. "|" .. tostring(p.inside)
        end
        local factionWas = _G.UnitFactionGroup
        local asked = { }
        for _, side in ipairs({ "Alliance", "Horde", "none" }) do
            if side == "none" then
                _G.UnitFactionGroup = function() return nil end
            else
                _G.UnitFactionGroup = function() return side, side end
            end
            asked[side] = {
                heralds = giver(heralds),
                hordeOnly = place(QuestService.GetStart(hordeOnly)),
                neutralFirst = place(QuestService.GetStart(neutralFirst)),
                eitherNext = giver(eitherNext),
                prerequisites = prerequisites(chained),
            }
        end
        _G.AGC_TEST_COMPLETED_QUESTS[990011] = true
        _G.UnitFactionGroup = function() return "Alliance", "Alliance" end
        out.questPrerequisitesTwinDone = prerequisites(chained)
        _G.AGC_TEST_COMPLETED_QUESTS[990011] = nil
        _G.UnitFactionGroup = factionWas

        out.questStartAlliance = asked.Alliance.heralds
        out.questStartHorde = asked.Horde.heralds
        out.questStartNoFaction = asked.none.heralds
        out.questStartNoneFits = asked.Alliance.hordeOnly .. "," .. asked.Horde.hordeOnly
        out.questStartEitherFirst = asked.Alliance.neutralFirst .. "," .. asked.Horde.neutralFirst
        out.questStartEitherNext = asked.Alliance.eitherNext .. "," .. asked.Horde.eitherNext
        out.questPrerequisitesAlliance = asked.Alliance.prerequisites
        out.questPrerequisitesHorde = asked.Horde.prerequisites
        out.questPrerequisitesNoFaction = asked.none.prerequisites

        local found, where = QuestService.GetByID(990001)
        out.questByID = (found == quest and where == "__QuestHelpProbe"
            and QuestService.GetByID(123456789) == nil) and 1 or 0
        QuestService.Register("__QuestHelpProbe", nil)
        out.questByIDForgets = QuestService.GetByID(990001) == nil and 1 or 0
    end

    --[[
        What an open quest row draws, as data: the objective, where it starts, where
        it is handed in, what comes first. A pin is offered (`role`) only where there
        is both a map this client can open and a point on it.
    ]]
    do
        local quest = {
            id = 990011, name = "Probe Quest", objective = "Speak with the giver.",
            startedBy = "Giver", startZone = "Zone A", startZoneMap = 1456, startAt = { 75.6, 31.25 },
            endedBy = "Crate", endKind = "object", endZone = "Zone B",
            requires = { { id = 990012, name = "One" }, { id = 990013, name = "Other" } },
            requiresAll = { { id = 990014, name = "Both" } },
        }
        local function lines(q)
            local parts = { }
            for _, line in ipairs(QuestService.GetDetailLines(q)) do
                parts[#parts + 1] = table.concat({ line.kind, tostring(line.label), line.text,
                    tostring(line.role), tostring(line.done), tostring(line.mapID), tostring(line.zone) }, "|")
            end
            return table.concat(parts, " ; ")
        end
        _G.AGC_TEST_COMPLETED_QUESTS[990013] = true
        out.questDetailLines = lines(quest)
        _G.AGC_TEST_COMPLETED_QUESTS[990013] = nil

        -- A hand-in with a map and a point is pinned as the hand-in, on its own map.
        out.questDetailTurnInPinned = lines({ id = 990020, name = "x", endedBy = "Crate",
            endKind = "object", endZone = "Zone B", endZoneMap = 1457, endAt = { 35.2, 8.4 } })

        local getMapInfo = C_Map.GetMapInfo
        C_Map.GetMapInfo = function() return nil end
        out.questDetailNoMap = lines({ id = 990015, name = "x", startedBy = "Giver",
            startZone = "Zone A", startZoneMap = 1456, startAt = { 75.6, 31.2 } })
        C_Map.GetMapInfo = getMapInfo

        out.questDetailInside = lines({ id = 990016, name = "x", startedBy = "Rocknot",
            startZone = "Depths", startZoneMap = 243, startsInside = true })
        out.questDetailTurnInInside = lines({ id = 990018, name = "x", endedBy = "Plugger",
            endZone = "Depths", endZoneMap = 243, endsInside = true })
        out.questDetailItem = lines({ id = 990017, name = "x", startedBy = "A Note",
            startKind = "item", objective = "Read it." })

        -- The first giver is the Horde's and has no point; the stub's player is
        -- Alliance, whose giver has one. Both the line and whether there is anything
        -- to open follow the giver this player is sent to.
        local twoSided = { id = 990019, name = "x", startedBy = "Horde Herald", startSide = "Horde",
            startZone = "Zone A",
            otherStarts = { { startedBy = "Alliance Herald", startSide = "Alliance",
                startZone = "Zone B", startZoneMap = 1457, startAt = { 30, 40 } } } }
        local factionWas = _G.UnitFactionGroup
        out.questDetailPicked = lines(twoSided)
        _G.UnitFactionGroup = function() return "Horde", "Horde" end
        out.questDetailPickedHorde = lines(twoSided) .. "/" .. (QuestService.HasDetails(twoSided) and 1 or 0)
        _G.UnitFactionGroup = factionWas

        out.questHasDetails = table.concat({
            QuestService.HasDetails(quest) and 1 or 0,
            QuestService.HasDetails({ id = 1, name = "x", startedBy = "Giver", startZone = "Zone A" }) and 1 or 0,
            QuestService.HasDetails({ id = 1, name = "x", requires = { } }) and 1 or 0,
            QuestService.HasDetails({ id = 1, name = "x", startsInside = true, startedBy = "G" }) and 1 or 0,
            QuestService.HasDetails(nil) and 1 or 0,
        }, ",")
        out.questNoDetailLines = #QuestService.GetDetailLines({ id = 1, name = "x", startedBy = "Giver" })
            + #QuestService.GetDetailLines(nil)

        --[[
            Data that is wrong in ways the generator should never write, and that
            must cost a line rather than raise: a giver with no name, a place said
            to be both inside the dungeon and at a point on a map, and a
            prerequisite missing its id or its name.
        ]]
        local nameless = { id = 990021, name = "x", startedBy = "Horde Herald", startSide = "Horde",
            otherStarts = { { startSide = "Alliance", startZone = "Zone B",
                startZoneMap = 1457, startAt = { 30, 40 } } } }
        local ok, got = pcall(lines, nameless)
        out.questDetailNameless = tostring(ok) .. ":" .. tostring(got) .. ":"
            .. (QuestService.HasDetails(nameless) and 1 or 0)
        nameless.objective = "Do it."
        ok, got = pcall(lines, nameless)
        out.questDetailNamelessObjective = tostring(ok) .. ":" .. tostring(got)
        out.questDetailInsideWithPoint = lines({ id = 990022, name = "x", startedBy = "Rocknot",
            startZone = "Depths", startZoneMap = 1456, startAt = { 10, 20 }, startsInside = true })
        local broken = { id = 990023, name = "x",
            requires = { { id = 990024 }, { name = "No Id" }, { id = 990012, name = "One" } },
            requiresAll = { { name = "No Id Either" }, { id = 990025 } } }
        local parts = { }
        local fine, prerequisites = pcall(QuestService.GetPrerequisites, broken)
        for _, p in ipairs(fine and prerequisites or { }) do
            parts[#parts + 1] = tostring(p.id) .. ":" .. tostring(p.name)
        end
        out.questPrerequisitesMalformed = tostring(fine) .. ":" .. table.concat(parts, ",")

        -- The words for where a place is, shared by the row and the search results.
        out.questPlaceZone = table.concat({
            tostring(QuestService.GetPlaceZone({ zone = "Zone A" })),
            tostring(QuestService.GetPlaceZone({ zone = "Depths Sub Area", inside = true })),
            tostring(QuestService.GetPlaceZone({ })),
            tostring(QuestService.GetPlaceZone(nil)),
        }, ",")
    end

    --[[
        Search names the giver this player is sent to, and where, in the same words
        the Quests tab uses -- not the first giver the data lists, who may be the
        other faction's, and not the sub-area name of a giver inside the dungeon.
    ]]
    do
        QuestService.Register("__QuestHelpProbe", {
            { id = 990030, name = "Probe Errand", startedBy = "Horde Herald", startSide = "Horde",
                startZone = "Zone A",
                otherStarts = { { startedBy = "Alliance Herald", startSide = "Alliance", startZone = "Zone B" } } },
            { id = 990031, name = "Probe Cellar", startedBy = "Probe Cellarman",
                startZone = "Depths Sub Area", startsInside = true },
            { id = 990032, name = "Probe Orphan" },
        })
        local byNameWas = InstanceService.FindFilteredInstance
        InstanceService.FindFilteredInstance = function(name)
            if name == "__QuestHelpProbe" then return { name = name } end
            return byNameWas(name)
        end
        local function found(text)
            local parts = { }
            for _, result in ipairs(SearchService.SearchQuests(text)) do
                parts[#parts + 1] = table.concat({ result.name, tostring(result.giver),
                    tostring(result.giverZone) }, ":")
            end
            return table.concat(parts, ",")
        end
        local factionWas = _G.UnitFactionGroup
        out.searchQuestGiver = found("alliance herald") .. "/" .. found("horde herald")
            .. "/" .. found("probe errand")
        _G.UnitFactionGroup = function() return "Horde", "Horde" end
        out.searchQuestGiverHorde = found("alliance herald") .. "/" .. found("horde herald")
        _G.UnitFactionGroup = factionWas
        out.searchQuestGiverInside = found("probe cellarman")
        out.searchQuestNoGiver = found("probe orphan")
        InstanceService.FindFilteredInstance = byNameWas
        QuestService.Register("__QuestHelpProbe", nil)
    end

    -- Whether to keep the scroll position is the client's constant where it has one.
    do
        local was = _G.ScrollBoxConstants
        _G.ScrollBoxConstants = nil
        local absent = Compat.RetainScrollPosition()
        _G.ScrollBoxConstants = { }
        local without = Compat.RetainScrollPosition()
        _G.ScrollBoxConstants = { RetainScrollPosition = "retain" }
        local present = Compat.RetainScrollPosition()
        _G.ScrollBoxConstants = was
        out.retainScrollPosition = tostring(absent) .. "," .. tostring(without) .. "," .. tostring(present)
    end

    -- The waypoint accessors and the mark. The stub has no waypoint API, because which
    -- clients have one is not known; each case installs the fakes it needs and the
    -- block removes them all on the way out.
    do
        local calls, current = { }, nil
        local function log() local s = table.concat(calls, ","); calls = { }; return s end
        local getMapInfo = C_Map.GetMapInfo

        -- The stub as it stands: no waypoint API at all.
        out.waypointPlanBare = tostring(Compat.PlanWaypoint(1456))
        out.waypointSetBare = tostring(Compat.SetWaypoint(1456, 0.756, 0.312))
        out.waypointClearBare = Compat.ClearWaypoint() and 1 or 0
        C_Map.GetMapInfo = function() return nil end
        out.waypointPlanNoMap = tostring(Compat.PlanWaypoint(1456))
        out.waypointSetNoMap = tostring(Compat.SetWaypoint(1456, 0.5, 0.5))
        C_Map.GetMapInfo = getMapInfo

        C_Map.CanSetUserWaypointOnMap = function(mapID) return mapID ~= 999 end
        C_Map.SetUserWaypoint = function(point)
            current = point
            calls[#calls + 1] = ("set %d %.3f %.3f"):format(point.uiMapID, point.position.x, point.position.y)
        end
        C_Map.GetUserWaypoint = function() return current end
        C_Map.ClearUserWaypoint = function() current = nil; calls[#calls + 1] = "clear" end
        _G.UiMapPoint = { CreateFromCoordinates = function(mapID, x, y)
            return { uiMapID = mapID, position = { x = x, y = y } }
        end }

        -- Without C_SuperTrack the waypoint is still set.
        out.waypointSetNoTrack = tostring(Compat.SetWaypoint(1456, 0.756, 0.312)) .. ":" .. log()
        Compat.ClearWaypoint(); log()

        _G.C_SuperTrack = { SetSuperTrackedUserWaypoint = function(on)
            calls[#calls + 1] = "track " .. tostring(on)
        end }
        out.waypointPlanNative = tostring(Compat.PlanWaypoint(1456)) .. "," .. tostring(Compat.PlanWaypoint(999))
        out.waypointSetNative = tostring(Compat.SetWaypoint(1456, 0.756, 0.312)) .. ":" .. log()
        out.waypointClearOurs = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()
        out.waypointClearTwice = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()

        -- Lost is only ever said of a waypoint we set and can read: never before one is
        -- set, not while it is where we put it, then when the player removes it or
        -- puts their own elsewhere, and not once it has been forgotten. A client that
        -- cannot read one back cannot say it is lost.
        do
            local function lost() return Compat.IsWaypointLost() and 1 or 0 end
            local answers = { lost() }
            Compat.SetWaypoint(1456, 0.756, 0.312)
            answers[#answers + 1] = lost()
            current = nil
            answers[#answers + 1] = lost()
            current = { uiMapID = 1456, position = { x = 0.1, y = 0.9 } }
            answers[#answers + 1] = lost()
            local getWas = C_Map.GetUserWaypoint
            C_Map.GetUserWaypoint = nil
            answers[#answers + 1] = lost()
            C_Map.GetUserWaypoint = getWas
            current = { uiMapID = 1456 }
            answers[#answers + 1] = lost()
            Compat.ClearWaypoint()
            answers[#answers + 1] = lost()
            current = nil
            out.waypointLost = table.concat(answers, ",") .. ":" .. log()
        end

        -- The player places their own after ours: ours is forgotten, theirs is left.
        Compat.SetWaypoint(1456, 0.756, 0.312); log()
        current = { uiMapID = 1456, position = { x = 0.1, y = 0.9 } }
        out.waypointLeavesForeign = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()
            .. ":" .. (current and 1 or 0)
        current = nil

        -- The player removed ours themselves: nothing is left to clear.
        Compat.SetWaypoint(1456, 0.756, 0.312); log()
        current = nil
        out.waypointClearGone = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()

        -- A client that cannot read the waypoint back: there is no telling whether the
        -- one on the map is still ours, so it is left where it is and ours is forgotten.
        local getWas = C_Map.GetUserWaypoint
        Compat.SetWaypoint(1456, 0.756, 0.312); log()
        C_Map.GetUserWaypoint = nil
        out.waypointClearUnreadable = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()
            .. ":" .. (current and 1 or 0)
        C_Map.GetUserWaypoint = getWas
        out.waypointUnreadableForgotten = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()
        current = nil

        -- Read back a hair off, as floats are: still ours.
        Compat.SetWaypoint(1456, 0.756, 0.312); log()
        current = { uiMapID = 1456, position = { x = 0.7565, y = 0.3115 } }
        out.waypointNearEnough = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()

        -- Read back in a shape with no position: not ours, and nothing raises.
        Compat.SetWaypoint(1456, 0.756, 0.312); log()
        current = { uiMapID = 1456 }
        out.waypointNoPosition = (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()
            .. ":" .. (current and 1 or 0)
        current = nil

        -- A raise inside the client call degrades rather than escaping.
        local setWas = C_Map.SetUserWaypoint
        C_Map.SetUserWaypoint = function() error("raised") end
        out.waypointSetRaises = tostring(Compat.SetWaypoint(1456, 0.5, 0.5))
        C_Map.SetUserWaypoint = setWas
        log()

        -- So does making the point: our marker alone, nothing set, nothing to clear.
        local makeWas = _G.UiMapPoint.CreateFromCoordinates
        _G.UiMapPoint.CreateFromCoordinates = function() error("raised") end
        out.waypointMakeRaises = tostring(Compat.SetWaypoint(1456, 0.5, 0.5)) .. ":" .. log()
            .. ":" .. (Compat.ClearWaypoint() and 1 or 0)
        _G.UiMapPoint.CreateFromCoordinates = makeWas

        -- The arrow failing does not undo the waypoint: it is set, and it is ours.
        local trackWas = _G.C_SuperTrack.SetSuperTrackedUserWaypoint
        _G.C_SuperTrack.SetSuperTrackedUserWaypoint = function() error("raised") end
        out.waypointTrackRaises = tostring(Compat.SetWaypoint(1456, 0.756, 0.312)) .. ":" .. log()
            .. ":" .. (Compat.ClearWaypoint() and 1 or 0) .. ":" .. log()
        _G.C_SuperTrack.SetSuperTrackedUserWaypoint = trackWas

        -- The mark.
        local quest = { id = 990021, name = "Marked", startedBy = "Giver", startZone = "Zone A",
            startZoneMap = 1456, startAt = { 75.6, 31.2 },
            endedBy = "Crate", endZone = "Zone B", endZoneMap = 1457, endAt = { 35.2, 8.4 } }
        local other = { id = 990022, name = "Other", startedBy = "Elder", startZone = "Zone C",
            startZoneMap = 1458, startAt = { 10, 20 } }
        local pointless = { id = 990023, name = "No point", startedBy = "Ghost", startZone = "Zone A",
            startZoneMap = 1456 }
        local changes = 0
        QuestService.RegisterMarkListener(function() changes = changes + 1 end)

        local mark = QuestService.SetMark(quest, "start")
        out.markSet = ("%d|%s|%d|%.3f|%.3f|%s|%s"):format(mark.questID, mark.role, mark.mapID,
            mark.x, mark.y, mark.title, tostring(mark.waypoint)) .. ":" .. log()
        local onSet = changes
        -- The game's pin is the marker for this one: ours is drawn on no map.
        out.markNativeNotDrawn = (QuestService.GetMarker() == nil and 1 or 0)
            .. "," .. (QuestService.GetMarkOn(1456) == nil and 1 or 0)
            .. "," .. (QuestService.GetMark() == mark and 1 or 0)

        -- Previewing quest states must not clear it.
        QuestService.SetPreviewState("completed")
        _G.__FireEvent("QUEST_LOG_UPDATE")
        out.markSurvivesPreview = QuestService.GetMark() ~= nil and 1 or 0
        QuestService.SetPreviewState(nil)

        -- Accepted, with Era's argument order and then the mainline family's.
        _G.__FireEvent("QUEST_ACCEPTED", 3, 990021)
        out.markStaysUntilAccepted = QuestService.GetMark() ~= nil and 1 or 0
        _G.AGC_TEST_ON_QUESTS[990021] = true
        _G.__FireEvent("QUEST_ACCEPTED", 3, 990021)
        out.markClearedOnAccept = (QuestService.GetMark() == nil and 1 or 0) .. ":" .. log()
        QuestService.SetMark(other, "start"); log()
        _G.AGC_TEST_ON_QUESTS[990022] = true
        _G.__FireEvent("QUEST_ACCEPTED", 990022)
        out.markClearedOnAcceptMainline = QuestService.GetMark() == nil and 1 or 0
        _G.AGC_TEST_ON_QUESTS[990022] = nil
        log()

        -- A hand-in mark outlives accepting and goes on turn-in.
        QuestService.SetMark(quest, "turnin"); log()
        _G.__FireEvent("QUEST_ACCEPTED", 3, 990021)
        out.markTurnInSurvivesAccept = QuestService.GetMark() ~= nil and 1 or 0
        _G.AGC_TEST_COMPLETED_QUESTS[990021] = true
        _G.__FireEvent("QUEST_TURNED_IN", 990021, 0, 0)
        out.markClearedOnTurnIn = (QuestService.GetMark() == nil and 1 or 0) .. ":" .. log()
        _G.AGC_TEST_ON_QUESTS[990021], _G.AGC_TEST_COMPLETED_QUESTS[990021] = nil, nil

        -- Picking another clears the old waypoint before setting the new one.
        QuestService.SetMark(quest, "start"); log()
        local beforeReplace = changes
        QuestService.SetMark(other, "start")
        out.markReplaceCalls = log() .. "|" .. QuestService.GetMark().questID
        -- Listeners hear once for a set and once for a replace, not once per step.
        out.markNotifiesOnce = onSet .. "," .. (changes - beforeReplace)

        -- A quest already taken has no start left to mark. Asking anyway changes
        -- nothing: not our mark, and not the waypoint the player placed themselves.
        do
            local held = QuestService.GetMark()
            local theirs = { uiMapID = 1456, position = { x = 0.2, y = 0.8 } }
            local ours = current
            current = theirs
            _G.AGC_TEST_ON_QUESTS[990021] = true
            local refused = QuestService.SetMark(quest, "start") == nil
            _G.AGC_TEST_ON_QUESTS[990021] = nil
            _G.AGC_TEST_COMPLETED_QUESTS[990021] = true
            refused = refused and QuestService.SetMark(quest, "turnin") == nil
            _G.AGC_TEST_COMPLETED_QUESTS[990021] = nil
            -- Our own waypoint is put back before the mark is asked for: asking is
            -- what notices a waypoint that is no longer ours, and that is not this case.
            local untouched = current == theirs
            current = ours
            out.markSatisfiedLeavesWaypoint = ((refused and QuestService.GetMark() == held
                and untouched) and 1 or 0) .. ":" .. log() .. ":" .. (changes - beforeReplace)
        end

        -- A quest with no point, or on a map this client lacks, changes nothing.
        out.markRefusesPointless = (QuestService.SetMark(pointless, "start") == nil
            and QuestService.GetMark().questID == 990022) and 1 or 0
        C_Map.GetMapInfo = function() return nil end
        out.markRefusesUnusableMap = (QuestService.SetMark(quest, "start") == nil
            and QuestService.GetMark().questID == 990022) and 1 or 0
        C_Map.GetMapInfo = getMapInfo

        local before = changes
        out.markDismiss = (QuestService.ClearMark() and 1 or 0) .. ":" .. log()
            .. ":" .. (QuestService.GetMark() == nil and 1 or 0) .. ":" .. (changes - before)
        out.markDismissTwice = QuestService.ClearMark() and 1 or 0

        local at = QuestService.SetMarkAt(1456, 0.25, 0.75, "Here")
        out.markAt = ("%s|%s|%d|%s"):format(tostring(at.questID), tostring(at.role), at.mapID, at.title)
        _G.__FireEvent("QUEST_LOG_UPDATE")
        out.markAtSurvivesEvents = QuestService.GetMark() ~= nil and 1 or 0
        QuestService.ClearMark(); log()

        -- Where the game's waypoint cannot be set, or setting it fails, our marker is
        -- the mark: drawn on its own map and no other, and nothing reaches the client.
        do
            local fallback = QuestService.SetMarkAt(999, 0.25, 0.75, "Fallback")
            out.markFallbackDrawn = tostring(fallback.waypoint)
                .. "," .. (QuestService.GetMarker() == fallback and 1 or 0)
                .. "," .. (QuestService.GetMarkOn(999) == fallback and 1 or 0)
                .. "," .. (QuestService.GetMarkOn(1456) == nil and 1 or 0) .. ":" .. log()
            -- It is not tied to the game's waypoint, so the player's pins do not move it.
            current = { uiMapID = 999, position = { x = 0.5, y = 0.5 } }
            _G.__FireEvent("USER_WAYPOINT_UPDATED")
            current = nil
            _G.__FireEvent("USER_WAYPOINT_UPDATED")
            out.markFallbackIgnoresWaypoint = QuestService.GetMark() == fallback and 1 or 0
            QuestService.ClearMark()

            local setWas = C_Map.SetUserWaypoint
            C_Map.SetUserWaypoint = function() error("raised") end
            local failed = QuestService.SetMarkAt(1456, 0.25, 0.75, "Failed")
            C_Map.SetUserWaypoint = setWas
            out.markSetFailsDrawn = tostring(failed.waypoint)
                .. "," .. (QuestService.GetMarkOn(1456) == failed and 1 or 0)
            QuestService.ClearMark(); log()
        end

        -- The mark follows the game's pin. Each answer is whether the mark is gone,
        -- the calls that reached the client, and how many times listeners heard.
        do
            local function after(before)
                local gone = QuestService.GetMark() == nil and 1 or 0
                -- Asked twice: a mark already gone is not announced again.
                QuestService.GetMark()
                return gone .. ":" .. log() .. ":" .. (changes - before)
            end

            -- Still where we put it: the event for our own set changes nothing.
            QuestService.SetMark(quest, "start"); log()
            local before = changes
            _G.__FireEvent("USER_WAYPOINT_UPDATED")
            out.markKeptWhileOurs = after(before)

            -- The player removes the pin: the mark goes, once, and nothing is cleared.
            current = nil
            _G.__FireEvent("USER_WAYPOINT_UPDATED")
            out.markFollowsRemoval = after(before)

            -- The player puts their own pin down instead: the mark goes, theirs stays.
            QuestService.SetMark(quest, "start"); log()
            before = changes
            local theirs = { uiMapID = 1456, position = { x = 0.2, y = 0.8 } }
            current = theirs
            _G.__FireEvent("USER_WAYPOINT_UPDATED")
            out.markFollowsReplace = after(before) .. ":" .. (current == theirs and 1 or 0)
            current = nil

            -- With no event at all, asking for the mark is what notices.
            QuestService.SetMark(quest, "start"); log()
            before = changes
            current = nil
            out.markFollowsLazily = after(before)
            QuestService.SetMark(quest, "start"); log()
            before = changes
            current = nil
            out.markFollowsLazilyOn = (QuestService.GetMarkOn(1456) == nil and 1 or 0) .. ":" .. after(before)

            -- A client that cannot read the waypoint back cannot say it has gone, so
            -- the mark stays until it is taken away from the quest list.
            QuestService.SetMark(quest, "start"); log()
            before = changes
            local getWas = C_Map.GetUserWaypoint
            C_Map.GetUserWaypoint = nil
            _G.__FireEvent("USER_WAYPOINT_UPDATED")
            out.markUnreadableStays = after(before)
            C_Map.GetUserWaypoint = getWas

            -- Clicking the lit pin again takes the game's waypoint with the mark.
            out.markToggleOffClearsNative = (QuestService.ClearMark() and 1 or 0) .. ":" .. log()
                .. ":" .. (current == nil and 1 or 0)
        end

        C_Map.CanSetUserWaypointOnMap, C_Map.SetUserWaypoint = nil, nil
        C_Map.GetUserWaypoint, C_Map.ClearUserWaypoint = nil, nil
        _G.UiMapPoint, _G.C_SuperTrack = nil, nil
    end

    -- Which end of a quest may be marked: the start until the quest is taken, the
    -- hand-in until it is done. The game is asked, not the previewed state, because
    -- that is what clears a mark again.
    do
        local quest = { id = 990031, name = "Markable", startedBy = "Giver", startZone = "Zone A",
            startZoneMap = 1456, startAt = { 75.6, 31.2 },
            endedBy = "Crate", endZone = "Zone B", endZoneMap = 1457, endAt = { 35.2, 8.4 } }
        local function can()
            return (QuestService.CanMark(quest, "start") and 1 or 0) .. ","
                .. (QuestService.CanMark(quest, "turnin") and 1 or 0)
        end
        out.canMarkFresh = can() .. "," .. (QuestService.CanMark(quest, "other") and 1 or 0)
            .. "," .. (QuestService.CanMark(nil, "start") and 1 or 0)
        QuestService.SetPreviewState("completed")
        out.canMarkIgnoresPreview = can()
        QuestService.SetPreviewState(nil)

        _G.AGC_TEST_ON_QUESTS[990031] = true
        out.canMarkTaken = can()
        out.markRefusesTaken = (QuestService.SetMark(quest, "start") == nil
            and QuestService.GetMark() == nil) and 1 or 0
        out.markTurnInWhileTaken = QuestService.SetMark(quest, "turnin") ~= nil and 1 or 0
        QuestService.ClearMark()

        _G.AGC_TEST_COMPLETED_QUESTS[990031] = true
        out.canMarkDone = can()
        out.markRefusesDone = (QuestService.SetMark(quest, "turnin") == nil
            and QuestService.GetMark() == nil) and 1 or 0
        _G.AGC_TEST_ON_QUESTS[990031], _G.AGC_TEST_COMPLETED_QUESTS[990031] = nil, nil
    end

    -- The world map pieces the marker stands on. Every one is looked for, so a client
    -- whose map lacks a piece gets nil or false and never an error.
    do
        local mapWas, hookWas = _G.WorldMapFrame, _G.hooksecurefunc
        local function canvas()
            local c, w, h, s = Compat.GetWorldMapCanvas()
            if not c then return "nil" end
            return ("%s|%s|%s"):format(tostring(w), tostring(h), tostring(s))
        end
        local function all()
            return canvas() .. "," .. tostring(Compat.GetWorldMapID())
                .. "," .. tostring(Compat.HookWorldMap(function() end))
        end

        _G.WorldMapFrame, _G.hooksecurefunc = nil, nil
        out.worldMapAbsent = all()
        _G.WorldMapFrame = { }
        out.worldMapBare = all()

        local size, scale = { 1002, 668 }, 0.5
        local sheet = {
            GetWidth = function() return size[1] end,
            GetHeight = function() return size[2] end,
            GetScale = function() return scale end,
        }
        local hooked, fired = { }, 0
        _G.WorldMapFrame = {
            GetCanvas = function() return sheet end,
            GetMapID = function() return 1456 end,
            OnMapChanged = function() end,
            OnCanvasScaleChanged = "not a function",
            HookScript = function(self, script, fn) hooked[#hooked + 1] = script; hooked[script] = fn end,
        }
        out.worldMapCanvas = canvas() .. "," .. tostring(Compat.GetWorldMapID())
        scale = 0
        out.worldMapCanvasNoScale = canvas()
        sheet.GetScale = nil
        out.worldMapCanvasScaleMissing = canvas()
        size[1] = 0
        out.worldMapCanvasUnsized = canvas()
        size[1] = 1002
        _G.WorldMapFrame.GetCanvas = function() error("raised") end
        _G.WorldMapFrame.GetMapID = function() error("raised") end
        out.worldMapRaises = canvas() .. "," .. tostring(Compat.GetWorldMapID())
        _G.WorldMapFrame.GetMapID = function() return "not an id" end
        out.worldMapIDNotNumber = tostring(Compat.GetWorldMapID())

        -- Without hooksecurefunc only the script hook is left.
        out.worldMapHookScriptOnly = tostring(Compat.HookWorldMap(function() fired = fired + 1 end))
            .. ":" .. table.concat(hooked, ",")
        hooked = { }
        _G.hooksecurefunc = function(owner, method, fn)
            hooked[#hooked + 1] = method; hooked[method] = fn
        end
        out.worldMapHook = tostring(Compat.HookWorldMap(function(...)
            fired = fired + 1 + select("#", ...)
        end)) .. ":" .. table.concat(hooked, ",")
        fired = 0
        -- The callback is told nothing, whatever the map passes its own method.
        hooked.OnMapChanged(_G.WorldMapFrame, 1456)
        hooked.OnShow(_G.WorldMapFrame)
        out.worldMapHookFires = fired

        _G.WorldMapFrame, _G.hooksecurefunc = mapWas, hookWas
    end

    return out

"""

# Quest help data. Every client loads every quest file, so the answers are the same
# on all five.
QUEST_HELP_EXPECTED = {
    # Hellfire Ramparts: Dark Tidings, from the letter a boss drops, and Weaken the
    # Ramparts are each one quest id per faction, and the heroic daily is either side's.
    "tbcQuestsAlliance": "9587,9575,11354",
    "tbcQuestsHorde": "9588,9572,11354",
    "questFilesWithoutInstance": "",
    "questDataProblems": "",
    "questDataHasPoints": 1,
    "questDataPointsArePercent": 1,
    "questDataHasObjectives": 1,
    "questDataHasTurnIns": 1,
    "questStart": "Giver|npc|Zone A|1456|0.756|0.312",
    "questTurnIn": "Crate|object|Zone B|1457|0.352|0.084|false",
    "questStartInside": "Rocknot|npc|Depths|243|nil|nil|true",
    "questTurnInInside": "Plugger|npc|Depths|243|nil|nil|true",
    "questStartItem": "A Note|item|nil|nil|nil|nil",
    "questStartBare": "nil,nil",
    "questStartNoMap": "Giver|npc|Zone A|nil|0.756|0.312",
    "mapUsableNo": 0, "mapUsableRaise": 0, "mapUsableYes": 1,
    "questPrerequisites": "990002:One:0:any,990003:Other:1:any,990004:Both:0:all",
    "questNoPrerequisites": 0,
    # name|kind|zone|map|x|y, then the giver's id, model, side and whether it is inside.
    "questStartAlliance": "Alliance Herald|npc|Zone B|1457|0.300|0.400|12|22|Alliance|false",
    "questStartHorde": "Horde Herald|npc|Zone A|1456|0.100|0.200|11|21|Horde|false",
    "questStartNoFaction": "Horde Herald|npc|Zone A|1456|0.100|0.200|11|21|Horde|false",
    "questStartNoneFits": "First|npc|nil|nil|nil|nil,First|npc|nil|nil|nil|nil",
    "questStartEitherFirst": "Anyone|npc|nil|nil|nil|nil,Anyone|npc|nil|nil|nil|nil",
    "questStartEitherNext": "Anyone|npc|Depths|nil|nil|nil|nil|nil|nil|true,"
                            "First|npc|nil|nil|nil|nil|nil|nil|Horde|false",
    "questPrerequisitesAlliance": "990010:Twin:0:any,990013:For the Alliance:0:any,990011:Twin:0:all",
    "questPrerequisitesHorde": "990010:Twin:0:any,990012:For the Horde:0:any,990011:Twin:0:all",
    "questPrerequisitesNoFaction": "990010:Twin:0:any,990012:For the Horde:0:any,"
                                   "990013:For the Alliance:0:any,990011:Twin:0:all",
    "questPrerequisitesTwinDone": "990010:Twin:1:any,990013:For the Alliance:0:any,990011:Twin:1:all",
    "questByID": 1, "questByIDForgets": 1,
    # kind|label|text|role|done|mapID|zone. A role is what a pin acts on, and the map
    # id is the map it opens: both or neither.
    "questDetailLines": "objective|nil|Speak with the giver.|nil|nil|nil|nil"
                        " ; start|Start|Giver, Zone A 75.6, 31.2|start|nil|1456|Zone A"
                        " ; turnin|Hand in|Crate, Zone B|nil|nil|nil|Zone B"
                        " ; requires|First|One or Other|nil|true|nil|nil"
                        " ; requires|First|Both|nil|false|nil|nil",
    "questDetailTurnInPinned": "turnin|Hand in|Crate, Zone B 35.2, 8.4|turnin|nil|1457|Zone B",
    "questDetailNoMap": "start|Start|Giver, Zone A 75.6, 31.2|nil|nil|nil|Zone A",
    "questDetailInside": "start|Start|Rocknot, inside the dungeon|nil|nil|nil|Depths",
    "questDetailTurnInInside": "turnin|Hand in|Plugger, inside the dungeon|nil|nil|nil|Depths",
    "questDetailItem": "objective|nil|Read it.|nil|nil|nil|nil ; start|Start|A Note (item)|nil|nil|nil|nil",
    "questDetailPicked": "start|Start|Alliance Herald, Zone B 30.0, 40.0|start|nil|1457|Zone B",
    "questDetailPickedHorde": "/0",
    "questHasDetails": "1,0,0,1,0",
    "questNoDetailLines": 0,
    "questDetailNameless": "true::0",
    "questDetailNamelessObjective": "true:objective|nil|Do it.|nil|nil|nil|nil",
    "questDetailInsideWithPoint": "start|Start|Rocknot, inside the dungeon|nil|nil|nil|Depths",
    "questPrerequisitesMalformed": "true:990012:One",
    "questPlaceZone": "Zone A,inside the dungeon,nil,nil",
    # name:giver:where, for three searches as Alliance, then two as Horde.
    "searchQuestGiver": "Probe Errand:Alliance Herald:Zone B//Probe Errand:Alliance Herald:Zone B",
    "searchQuestGiverHorde": "/Probe Errand:Horde Herald:Zone A",
    "searchQuestGiverInside": "Probe Cellar:Probe Cellarman:inside the dungeon",
    "searchQuestNoGiver": "Probe Orphan:nil:nil",
    # instance:quest id:whether the instance is the one this client lists. The
    # Deadmines is listed on all five; with the journal browsing Classic, which is
    # where it starts, no Burning Crusade dungeon is listed even on the TBC client.
    "searchEraQuest": "The Deadmines:214:1",
    "searchTbcQuestBrowsingClassic": "",
    "retainScrollPosition": "nil,nil,retain",
    # Waypoints: the word is the route taken, and what follows the colon is every call
    # that reached the client, in order.
    "waypointPlanBare": "marker", "waypointSetBare": "marker", "waypointClearBare": 0,
    "waypointPlanNoMap": "nil", "waypointSetNoMap": "nil",
    "waypointSetNoTrack": "native:set 1456 0.756 0.312",
    "waypointPlanNative": "native,marker",
    "waypointSetNative": "native:set 1456 0.756 0.312,track true",
    "waypointClearOurs": "1:clear",
    "waypointClearTwice": "0:",
    # Never set, ours, removed, replaced, unreadable, unrecognised, forgotten.
    "waypointLost": "0,0,1,1,0,0,0:set 1456 0.756 0.312,track true",
    "waypointLeavesForeign": "0::1",
    "waypointClearGone": "0:",
    "waypointClearUnreadable": "0::1",
    "waypointUnreadableForgotten": "0:",
    "waypointNearEnough": "1:clear",
    "waypointNoPosition": "0::1",
    "waypointSetRaises": "marker",
    "waypointMakeRaises": "marker::0",
    "waypointTrackRaises": "native:set 1456 0.756 0.312:1:clear",
    "markNotifiesOnce": "1,1",
    "markSatisfiedLeavesWaypoint": "1::1",
    "markSet": "990021|start|1456|0.756|0.312|Giver|native:set 1456 0.756 0.312,track true",
    # No marker of ours, none on its own map, and the mark still held.
    "markNativeNotDrawn": "1,1,1",
    # The route, then: it is the marker, on its own map, and on no other.
    "markFallbackDrawn": "marker,1,1,1:",
    "markFallbackIgnoresWaypoint": 1,
    "markSetFailsDrawn": "marker,1",
    # Whether the mark went, the calls that reached the client, the listeners told.
    "markKeptWhileOurs": "0::0",
    "markFollowsRemoval": "1::1",
    "markFollowsReplace": "1::1:1",
    "markFollowsLazily": "1::1",
    "markFollowsLazilyOn": "1:1::1",
    "markUnreadableStays": "0::0",
    "markToggleOffClearsNative": "1:clear:1",
    "markSurvivesPreview": 1,
    "markStaysUntilAccepted": 1,
    "markClearedOnAccept": "1:clear",
    "markClearedOnAcceptMainline": 1,
    "markTurnInSurvivesAccept": 1,
    "markClearedOnTurnIn": "1:clear",
    "markReplaceCalls": "clear,set 1458 0.100 0.200,track true|990022",
    "markRefusesPointless": 1,
    "markRefusesUnusableMap": 1,
    "markDismiss": "1:clear:1:1",
    "markDismissTwice": 0,
    "markAt": "nil|nil|1456|Here",
    "markAtSurvivesEvents": 1,
    # start,turnin, then an unknown role and no quest.
    "canMarkFresh": "1,1,0,0",
    "canMarkIgnoresPreview": "1,1",
    "canMarkTaken": "0,1",
    "markRefusesTaken": 1,
    "markTurnInWhileTaken": 1,
    "canMarkDone": "0,0",
    "markRefusesDone": 1,
    # canvas as width|height|scale, then the map id, then whether anything was hooked.
    "worldMapAbsent": "nil,nil,false",
    "worldMapBare": "nil,nil,false",
    "worldMapCanvas": "1002|668|0.5,1456",
    "worldMapCanvasNoScale": "1002|668|1",
    "worldMapCanvasScaleMissing": "1002|668|1",
    "worldMapCanvasUnsized": "nil",
    "worldMapRaises": "nil,nil",
    "worldMapIDNotNumber": "nil",
    "worldMapHookScriptOnly": "true:OnShow",
    "worldMapHook": "true:OnMapChanged,OnShow",
    "worldMapHookFires": 2,
}

# The dungeon tracker reads The Deadmines on every client, so its verdicts are the
# same on all five. Only trackerForeverTotal, a Forever-only dungeon, differs and is
# set per client below.
TRACKER_EXPECTED = {
    "trackerOutsideIsNil": 1,
    "trackerFindsDeadmines": 1,
    "trackerNotifiesOnKill": 1,
    "trackerTotal": 7,
    "trackerDefeated": 1,
    "trackerRowsInOrder": 1,
    "trackerFirstDefeated": 1,
    "trackerSecondAlive": 1,
    "trackerListenerErrorContained": 1,
    "trackerListenerErrorReported": 1,
    "trackerNotifiesOnDiscovery": 1,
    "trackerHidesUndiscovered": 1,
    "trackerNotifiesOnReset": 1,
    "trackerResetClears": 1,
    "trackerNotifiesOnResetAll": 1,
    "trackerNotifiesOnHydrate": 1,
    "trackerPreview": 1,
    "trackerPreviewCleared": 1,
    "trackerPreviewTypoClears": 1,
    "trackerNotifiesOnFilter": 1,
    "trackerDefaultsOn": 1,
    "trackerPositionRoundTrips": 1,
    "trackerPositionClears": 1,
    "trackerRunNoneAtFirst": 1,
    "trackerRunNotInOpenWorld": 1,
    "trackerRunNotInPreview": 1,
    "trackerRunStartsOnPull": 1,
    "trackerRunStartNotifies": 1,
    "trackerRunStartIdempotent": 1,
    "trackerRunKillSplit": 1,
    "trackerRunLiveAfterFirstKill": 1,
    "trackerRunElapsed": 100,
    "trackerRunElapsedNoRun": 0,
    "trackerRunPersisted": 1,
    "trackerRunSurvivesReload": 1,
    "trackerRunKillAfterReload": 1,
    "trackerRunEndsOnLastKill": 1,
    "trackerRunSplitCount": 7,
    "trackerRunSplitKept": 1,
    "trackerRunElapsedFrozen": 600,
    "trackerRunEndedStays": 1,
    "trackerRunStaleRestarts": 1,
    "trackerRunStaleLiveRestarts": 1,
    "trackerRunKeptAcrossBind": 1,
    "trackerRunResetClears": 1,
    "trackerRunResetNotifies": 1,
    "trackerRunResetClearsUnkilled": 1,
    "trackerRunKillBeforeStart": 1,
    "trackerRunOtherDiscards": 1,
    "trackerRunResetAllClears": 1,
    "trackerRunClearAll": 1,
    "trackerRunHelperOutsideSafe": 1,
    "trackerRunHelperStarts": 1,
    "trackerFormat0": "0:00",
    "trackerFormat75": "1:15",
    "trackerFormat3725": "1:02:05",
    "trackerFormatNegative": "0:00",
    "trackerFormatFraction": "0:59",
    "trackerTimerDefaultsOn": 1,
    "trackerTimerSettingCoerces": 1,
    "trackerFreshOnReentry": 1,
    "trackerFreshAnnouncesNoKill": 1,
    "trackerFreshRunContinues": 1,
    "trackerFreshNotOnReload": 1,
    "trackerFreshOnLogin": 1,
    "trackerFreshNotOnPartial": 1,
    "trackerFreshNotInPreview": 1,
    "trackerFreshNotForRaid": 1,
    "trackerFreshNotForRaidType": 1,
    "trackerFreshNeedsEveryTick": 1,
    "trackerFreshNotForLiveRun": 1,
    "trackerFreshNotWithoutRun": 1,
    "trackerRunEndsWithoutRares": 1,
    "trackerFreshWithoutRares": 1,
    "trackerRareMatchRules": 1,
    "trackerRunEndsWithoutOptional": 1,
    "trackerStaleKeepsRecent": 1,
    "trackerStaleDropsRun": 1,
    "trackerStaleNextPullFresh": 1,
    "trackerStaleKeepsRaidRun": 1,
    "trackerKillsIgnoreBrowseFilter": 1,
    "trackerResetIgnoresBrowseFilter": 1,
    "trackerStaleLeavesFreshReset": 1,
    "trackerFreshNotOnCorpseRun": 1,
    "trackerStaleNotOnCorpseRun": 1,
    "trackerIgnoresBrowseFilter": 1,
    "trackerClientLookupMatchesFiltered": 1,
    # TBC-tagged test items, so only the TBC client shows any (overridden there).
    "trackerWishlistRealHeroic": "",
    "trackerWishlistRealNormal": "",
    "trackerWishlistPreviewJournal": "",
    "trackerStyleSetting": "journal,quest,window,journal,journal,journal,journal",
    "trackerSimulateKillRecords": 1,
    "trackerSimulateKillToasts": "Sneed's Shredder",
    "trackerSimulateKillDebounced": 1,
    "trackerSimulateKillBadArgs": 1,
    "trackerWishlistOneBoss": 1,
    "trackerWishlistNames": "Item 5199|Lavishly Jeweled Ring",
    "trackerWishlistByName": 1,
    "trackerWishlistNoneForBoss": 0,
    "trackerWishlistObtained": 1,
    "trackerWishlistHidesUndiscovered": 0,
    "trackerWishlistIgnoresJournalInstance": 1,
    "trackerKillSignalFires": 1,
    "trackerKillSignalOncePerDeath": 1,
    "trackerKillSignalSingleMark": 1,
    "trackerKillSignalNotBulk": 1,
    "trackerKillSignalNotHydrate": 1,
}

# The synthetic Probe Halls: an untagged boss, a forever one and a noforever one.
# Every consumer sees the untagged boss plus whichever tagged one the client has.
ENCOUNTER_TAGS_NOT_FOREVER = {
    "encounterTagIncluded": "Untagged,Not Forever",
    "encounterTagFound": 1,
    "encounterTagTracker": "Untagged,Not Forever/2",
    "encounterTagDiscoveryTotal": 2,
    "encounterTagKilledById": "Untagged,Not Forever",
    "encounterTagRunEnded": 1,
    "encounterTagProgress": "UN",
    "encounterTagKilledByName": "Untagged,Not Forever",
    "encounterTagMarked": "Untagged,Not Forever",
    "encounterTagMarkedAll": "Untagged,Not Forever",
    "encounterTagWishlistBoss": "Not Forever",
    "lootForeverTags": "1,3",
    "trackerOptionalShown": 0,
}
ENCOUNTER_TAGS_FOREVER = {
    "encounterTagIncluded": "Untagged,Forever Only",
    "encounterTagFound": 1,
    "encounterTagTracker": "Untagged,Forever Only/2",
    "encounterTagDiscoveryTotal": 2,
    "encounterTagKilledById": "Untagged,Forever Only",
    "encounterTagRunEnded": 1,
    "encounterTagProgress": "UF",
    "encounterTagKilledByName": "Untagged,Forever Only",
    "encounterTagMarked": "Untagged,Forever Only",
    "encounterTagMarkedAll": "Untagged,Forever Only",
    "encounterTagWishlistBoss": "Forever Only",
    "lootForeverTags": "1,2",
    "trackerOptionalShown": 1,
}

# Forever's own raids, Hyjal Summit and The Barrow Deeps: listed, and reachable by
# kill detection, on Forever and nowhere else.
FOREVER_RAIDS_ABSENT = {
    "foreverRaidsListed": "",
    "foreverRaidsClient": "",
    "foreverRaidResolves": 0,
    "badEncounterTags": "",
}

FOREVER_RAIDS_PRESENT = {
    "foreverRaidsListed": "Hyjal Summit,The Barrow Deeps",
    "foreverRaidsClient": "Hyjal Summit,The Barrow Deeps",
    "foreverRaidResolves": 1,
    "badEncounterTags": "",
}

# flavor, isForever, isClassicLine, isEraClient, isVanillaLoot, isSoD, combat log,
# and which of the seven tagged items survive the loot filter.
EXPECTED = {
    "era": {
        **FOREVER_RAIDS_ABSENT,
        "resolveBlackfathom": "dungeon",
        "pretendFailures": "",
        "flavor": "era", "isForever": 0, "isClassicLine": 1, "isEraClient": 1,
        "isVanillaLoot": 1, "isSoD": 0, "isEra": 1, "combatLogAvailable": 1,
        "loot": "1,2,4,7", "dungeons": 19, "raids": 6, "questDungeons": 17,
        "tbcQuestDungeons": 0, "searchTbcQuest": "",
        "spellName": "Spell 123", "spellIcon": 1, "tabTemplateExists": 1,
        "tabTemplate": "CharacterFrameTabButtonTemplate",
        "seasonBeforeStart": "none",
        "seasonOnStart": "hallowsend",
        "seasonMidway": "hallowsend",
        "seasonOnEnd": "hallowsend",
        "seasonLastDay": "hallowsend",
        "seasonAfterEnd": "none",
        "seasonFarOff": "none",
        "seasonNoDate": "none",
        "unclaimedAbilities": 0,
        "miscastAbilities": 0,
        "bossLevel": "19",
        "bossCreatureType": "Humanoid",
        "bossClassification": "Elite",
        "typeWithoutLevel": 0,
        "suggestionRespectsTheDoor": 1,
        "suggestionPrefersLevelFit": 1,
        "suggestionWishlistLifts": 1,
        "suggestionWishlistIsNotAVeto": 1,
        "suggestionClearedSinks": 1,
        "suggestionKindCleared": 1,
        "suggestionKindUnvisited": 1,
        "suggestionKindPartial": 1,
        "suggestionPrefersSomewhereNew": 1,
        "suggestionHidesOtherFaction": 1,
        "suggestionKeepsOwnFaction": 1,
        "suggestionNilSideIsEitherFaction": 1,
        "ragefireIsHorde": 1,
        "ragefireNotOfferedToAlliance": 1,
        "stockadeIsAlliance": 1,
        "stockadeOfferedToAlliance": 1,
        "suggestionTopCapped": 1,
        "suggestionQuestsLift": 1,
        "suggestionHandedInQuestsDoNotCount": 1,
        "suggestionCountsOpenQuests": 1,
        "suggestionIgnoresQuestsAboveLevel": 1,
        "suggestionNamesAQuest": 1,
        "levellingNeedsRepeatedGains": 1,
        "levellingRemembersAZone": 1,
        "levellingIgnoresInstanceGains": 1,
        "levellingAgesTheMemory": 1,
        "levellingCountsQuestsInZone": 1,
        "levellingNamesTheQuests": 1,
        "levellingFallsBackToQuestLog": 1,
        "questLogShimReadsClassicApi": 1,
        "unlockIsNilAtTheCeiling": 1,
        "unlockIsAboveThePlayer": 1,
        "unlockIsTheNearestDoor": 1,
        "companionIsTheNextUnlock": 1,
        "companionFallsBackToARaid": 1,
        "uiRunsPostInit": 1,
        "uiPostInitWaitsForEveryInit": 1,
        "wishlistGroups": 2,
        "wishlistSortedByLevel": 1,
        "wishlistLevelBeatsName": 1,
        "wishlistGroupItems": 3,
        "wishlistGroupBosses": 2,
        "wishlistNoScratchField": 1,
        "wishlistObtainedFlag": 1,
        "wishlistHidesObtained": 2,
        "wishlistShowsObtained": 3,
        "wishlistClearedGroups": 0,
        "repairStartsUnknown": 1,
        "repairedCount": 1,
        "repairNamesTheBoss": 1,
        "repairIsIdempotent": 1,
        "profPlateOnMage": 0,
        "profLeatherOnMage": 0,
        "profClothOnMage": 1,
        "profClothOnPaladin": 1,
        "profPlateOnWarrior60": 1,
        "profPlateOnWarrior39": 0,
        "profMailOnWarrior39": 1,
        "profMailOnHunter39": 0,
        "profMailOnHunter40": 1,
        "profShieldOnRogue": 0,
        "profShieldOnWarrior": 1,
        "profCloakOnWarrior": 1,
        "profBowOnWarlock": 0,
        "profDaggerOnWarlock": 1,
        "profSwordOnPriest": 0,
        "profStaffOnPriest": 1,
        "profUnknownClassPasses": 1,
        "profUnknownArmorPasses": 1,
        "pinnedShowsWanted": 1,
        "wantedWhileHunting": 1,
        "wantedDropsObtained": 1,
        "listedKeepsObtained": 1,
        "pinnedHidesObtained": 1,
        "pinnedOffShowsObtained": 1,
        "leatrix": "unsupported, unsupported, unsupported, unsupported, , unsupported, unsupported",
        "leatrixWordProblems": "",
        "leatrixCovered": 0,
        "leatrixCoversUnknown": 0,
        "spellDescription": "Description of spell 12054",
        "spellDescriptionUnknown": 1,
        "spellDescriptionNoId": 1,
        "requestSpellDataNoId": 0,
        "requestsSpellData": 0,
        "abilitiesMissingIcon": 0,
        "abilitiesMissingBody": 0,
        "progressKeptPriorHistory": 1,
        "progressStartsClear": 1,
        "progressRecorded": 1,
        "progressPersisted": 1,
        "progressHydrated": 1,
        "progressCleared": 1,
        "progressClearIsScoped": 1,
        "progressClearsUnresolvable": 1,
        "progressKeyCollisions": 0,
        "discoveryBaselineNonEmpty": 1,
        "discoveryOffRevealsUnmet": 1,
        "discoveryOffKeepsName": 1,
        "discoveryHidesUnmet": 1,
        "discoveryHidesName": 1,
        "discoveryRevealsOnDefeat": 1,
        "discoveryRevealsName": 1,
        "discoveryIsPerBoss": 1,
        "discoveryProgressCountsOne": 1,
        "discoverySurvivesReset": 1,
        "discoveryResetClearsDefeat": 1,
        "discoveryDefaultsOff": 1,
        **TRACKER_EXPECTED,
        **QUEST_HELP_EXPECTED,
        "searchForeverQuest": "",
        **ENCOUNTER_TAGS_NOT_FOREVER,
        "trackerForeverTotal": -1,
        "trackerWishlistFiltered": "872",
        "searchRequestsFiltered": "872:1,5187:0,276434:0",
        "searchRerunsAfterFailedLoads": 1,
        "unitDiedByNpcId": "594:-,7273:-,13282:1,4275:1,9040:0",
    },
    "sod": {
        **FOREVER_RAIDS_ABSENT,
        "resolveBlackfathom": "raid",
        "pretendFailures": "",
        "flavor": "era", "isForever": 0, "isClassicLine": 1, "isEraClient": 1,
        "isVanillaLoot": 1, "isSoD": 1, "isEra": 0, "combatLogAvailable": 1,
        "loot": "1,3,4", "dungeons": 18, "raids": 10, "questDungeons": 14,
        "tbcQuestDungeons": 0, "searchTbcQuest": "",
        "spellName": "Spell 123", "spellIcon": 1, "tabTemplateExists": 1,
        "tabTemplate": "CharacterFrameTabButtonTemplate",
        "seasonBeforeStart": "none",
        "seasonOnStart": "hallowsend",
        "seasonMidway": "hallowsend",
        "seasonOnEnd": "hallowsend",
        "seasonLastDay": "hallowsend",
        "seasonAfterEnd": "none",
        "seasonFarOff": "none",
        "seasonNoDate": "none",
        "unclaimedAbilities": 0,
        "miscastAbilities": 0,
        "bossLevel": "19",
        "bossCreatureType": "Humanoid",
        "bossClassification": "Elite",
        "typeWithoutLevel": 0,
        "suggestionRespectsTheDoor": 1,
        "suggestionPrefersLevelFit": 1,
        "suggestionWishlistLifts": 1,
        "suggestionWishlistIsNotAVeto": 1,
        "suggestionClearedSinks": 1,
        "suggestionKindCleared": 1,
        "suggestionKindUnvisited": 1,
        "suggestionKindPartial": 1,
        "suggestionPrefersSomewhereNew": 1,
        "suggestionHidesOtherFaction": 1,
        "suggestionKeepsOwnFaction": 1,
        "suggestionNilSideIsEitherFaction": 1,
        "ragefireIsHorde": 1,
        "ragefireNotOfferedToAlliance": 1,
        "stockadeIsAlliance": 1,
        "stockadeOfferedToAlliance": 1,
        "suggestionTopCapped": 1,
        "suggestionQuestsLift": 1,
        "suggestionHandedInQuestsDoNotCount": 1,
        "suggestionCountsOpenQuests": 1,
        "suggestionIgnoresQuestsAboveLevel": 1,
        "suggestionNamesAQuest": 1,
        "levellingNeedsRepeatedGains": 1,
        "levellingRemembersAZone": 1,
        "levellingIgnoresInstanceGains": 1,
        "levellingAgesTheMemory": 1,
        "levellingCountsQuestsInZone": 1,
        "levellingNamesTheQuests": 1,
        "levellingFallsBackToQuestLog": 1,
        "questLogShimReadsClassicApi": 1,
        "unlockIsNilAtTheCeiling": 1,
        "unlockIsAboveThePlayer": 1,
        "unlockIsTheNearestDoor": 1,
        "companionIsTheNextUnlock": 1,
        "companionFallsBackToARaid": 1,
        "uiRunsPostInit": 1,
        "uiPostInitWaitsForEveryInit": 1,
        "wishlistGroups": 2,
        "wishlistSortedByLevel": 1,
        "wishlistLevelBeatsName": 1,
        "wishlistGroupItems": 3,
        "wishlistGroupBosses": 2,
        "wishlistNoScratchField": 1,
        "wishlistObtainedFlag": 1,
        "wishlistHidesObtained": 2,
        "wishlistShowsObtained": 3,
        "wishlistClearedGroups": 0,
        "repairStartsUnknown": 1,
        "repairedCount": 1,
        "repairNamesTheBoss": 1,
        "repairIsIdempotent": 1,
        "profPlateOnMage": 0,
        "profLeatherOnMage": 0,
        "profClothOnMage": 1,
        "profClothOnPaladin": 1,
        "profPlateOnWarrior60": 1,
        "profPlateOnWarrior39": 0,
        "profMailOnWarrior39": 1,
        "profMailOnHunter39": 0,
        "profMailOnHunter40": 1,
        "profShieldOnRogue": 0,
        "profShieldOnWarrior": 1,
        "profCloakOnWarrior": 1,
        "profBowOnWarlock": 0,
        "profDaggerOnWarlock": 1,
        "profSwordOnPriest": 0,
        "profStaffOnPriest": 1,
        "profUnknownClassPasses": 1,
        "profUnknownArmorPasses": 1,
        "pinnedShowsWanted": 1,
        "wantedWhileHunting": 1,
        "wantedDropsObtained": 1,
        "listedKeepsObtained": 1,
        "pinnedHidesObtained": 1,
        "pinnedOffShowsObtained": 1,
        "leatrix": "unsupported, unsupported, unsupported, unsupported, , unsupported, unsupported",
        "leatrixWordProblems": "",
        "leatrixCovered": 0,
        "leatrixCoversUnknown": 0,
        "spellDescription": "Description of spell 12054",
        "spellDescriptionUnknown": 1,
        "spellDescriptionNoId": 1,
        "requestSpellDataNoId": 0,
        "requestsSpellData": 0,
        "abilitiesMissingIcon": 0,
        "abilitiesMissingBody": 0,
        "progressKeptPriorHistory": 1,
        "progressStartsClear": 1,
        "progressRecorded": 1,
        "progressPersisted": 1,
        "progressHydrated": 1,
        "progressCleared": 1,
        "progressClearIsScoped": 1,
        "progressClearsUnresolvable": 1,
        "progressKeyCollisions": 0,
        "discoveryBaselineNonEmpty": 1,
        "discoveryOffRevealsUnmet": 1,
        "discoveryOffKeepsName": 1,
        "discoveryHidesUnmet": 1,
        "discoveryHidesName": 1,
        "discoveryRevealsOnDefeat": 1,
        "discoveryRevealsName": 1,
        "discoveryIsPerBoss": 1,
        "discoveryProgressCountsOne": 1,
        "discoverySurvivesReset": 1,
        "discoveryResetClearsDefeat": 1,
        "discoveryDefaultsOff": 1,
        **TRACKER_EXPECTED,
        **QUEST_HELP_EXPECTED,
        "searchForeverQuest": "",
        **ENCOUNTER_TAGS_NOT_FOREVER,
        "trackerForeverTotal": -1,
        "trackerWishlistFiltered": "872",
        "searchRequestsFiltered": "872:1,5187:0,276434:0",
        "searchRerunsAfterFailedLoads": 1,
        "unitDiedByNpcId": "594:-,7273:-,13282:1,4275:1,9040:0",
    },
    "tbc": {
        **FOREVER_RAIDS_ABSENT,
        "resolveBlackfathom": "dungeon",
        "pretendFailures": "",
        "flavor": "tbc", "isForever": 0, "isClassicLine": 1, "isEraClient": 0,
        "isVanillaLoot": 0, "isSoD": 0, "isEra": 0, "combatLogAvailable": 1,
        "loot": "1,5,7", "dungeons": 19, "raids": 6, "questDungeons": 17,
        # All sixteen Burning Crusade dungeons, once the journal is browsing them.
        "tbcQuestDungeons": 16,
        # Search finds their quests then, and no longer The Deadmines' -- as it
        # finds the instances themselves.
        "searchTbcQuest": "Hellfire Ramparts:9575:1", "searchEraQuestBrowsingTbc": "",
        "spellName": "Spell 123", "spellIcon": 1, "tabTemplateExists": 1,
        "tabTemplate": "CharacterFrameTabButtonTemplate",
        "seasonBeforeStart": "none",
        "seasonOnStart": "hallowsend",
        "seasonMidway": "hallowsend",
        "seasonOnEnd": "hallowsend",
        "seasonLastDay": "hallowsend",
        "seasonAfterEnd": "none",
        "seasonFarOff": "none",
        "seasonNoDate": "none",
        "unclaimedAbilities": 0,
        "miscastAbilities": 0,
        "bossLevel": "19",
        "bossCreatureType": "Humanoid",
        "bossClassification": "Elite",
        "typeWithoutLevel": 0,
        "suggestionRespectsTheDoor": 1,
        "suggestionPrefersLevelFit": 1,
        "suggestionWishlistLifts": 1,
        "suggestionWishlistIsNotAVeto": 1,
        "suggestionClearedSinks": 1,
        "suggestionKindCleared": 1,
        "suggestionKindUnvisited": 1,
        "suggestionKindPartial": 1,
        "suggestionPrefersSomewhereNew": 1,
        "suggestionHidesOtherFaction": 1,
        "suggestionKeepsOwnFaction": 1,
        "suggestionNilSideIsEitherFaction": 1,
        "ragefireIsHorde": 1,
        "ragefireNotOfferedToAlliance": 1,
        "stockadeIsAlliance": 1,
        "stockadeOfferedToAlliance": 1,
        "suggestionTopCapped": 1,
        "suggestionQuestsLift": 1,
        "suggestionHandedInQuestsDoNotCount": 1,
        "suggestionCountsOpenQuests": 1,
        "suggestionIgnoresQuestsAboveLevel": 1,
        "suggestionNamesAQuest": 1,
        "levellingNeedsRepeatedGains": 1,
        "levellingRemembersAZone": 1,
        "levellingIgnoresInstanceGains": 1,
        "levellingAgesTheMemory": 1,
        "levellingCountsQuestsInZone": 1,
        "levellingNamesTheQuests": 1,
        "levellingFallsBackToQuestLog": 1,
        "questLogShimReadsClassicApi": 1,
        "unlockIsNilAtTheCeiling": 1,
        "unlockIsAboveThePlayer": 1,
        "unlockIsTheNearestDoor": 1,
        "companionIsTheNextUnlock": 1,
        "companionFallsBackToARaid": 1,
        "uiRunsPostInit": 1,
        "uiPostInitWaitsForEveryInit": 1,
        "wishlistGroups": 2,
        "wishlistSortedByLevel": 1,
        "wishlistLevelBeatsName": 1,
        "wishlistGroupItems": 3,
        "wishlistGroupBosses": 2,
        "wishlistNoScratchField": 1,
        "wishlistObtainedFlag": 1,
        "wishlistHidesObtained": 2,
        "wishlistShowsObtained": 3,
        "wishlistClearedGroups": 0,
        "repairStartsUnknown": 1,
        "repairedCount": 1,
        "repairNamesTheBoss": 1,
        "repairIsIdempotent": 1,
        "profPlateOnMage": 0,
        "profLeatherOnMage": 0,
        "profClothOnMage": 1,
        "profClothOnPaladin": 1,
        "profPlateOnWarrior60": 1,
        "profPlateOnWarrior39": 0,
        "profMailOnWarrior39": 1,
        "profMailOnHunter39": 0,
        "profMailOnHunter40": 1,
        "profShieldOnRogue": 0,
        "profShieldOnWarrior": 1,
        "profCloakOnWarrior": 1,
        "profBowOnWarlock": 0,
        "profDaggerOnWarlock": 1,
        "profSwordOnPriest": 0,
        "profStaffOnPriest": 1,
        "profUnknownClassPasses": 1,
        "profUnknownArmorPasses": 1,
        "pinnedShowsWanted": 1,
        "wantedWhileHunting": 1,
        "wantedDropsObtained": 1,
        "listedKeepsObtained": 1,
        "pinnedHidesObtained": 1,
        "pinnedOffShowsObtained": 1,
        "leatrix": "unsupported, unsupported, unsupported, unsupported, , unsupported, unsupported",
        "leatrixWordProblems": "",
        "leatrixCovered": 0,
        "leatrixCoversUnknown": 0,
        "spellDescription": "Description of spell 12054",
        "spellDescriptionUnknown": 1,
        "spellDescriptionNoId": 1,
        "requestSpellDataNoId": 0,
        "requestsSpellData": 0,
        "abilitiesMissingIcon": 0,
        "abilitiesMissingBody": 0,
        "progressKeptPriorHistory": 1,
        "progressStartsClear": 1,
        "progressRecorded": 1,
        "progressPersisted": 1,
        "progressHydrated": 1,
        "progressCleared": 1,
        "progressClearIsScoped": 1,
        "progressClearsUnresolvable": 1,
        "progressKeyCollisions": 0,
        "discoveryBaselineNonEmpty": 1,
        "discoveryOffRevealsUnmet": 1,
        "discoveryOffKeepsName": 1,
        "discoveryHidesUnmet": 1,
        "discoveryHidesName": 1,
        "discoveryRevealsOnDefeat": 1,
        "discoveryRevealsName": 1,
        "discoveryIsPerBoss": 1,
        "discoveryProgressCountsOne": 1,
        "discoverySurvivesReset": 1,
        "discoveryResetClearsDefeat": 1,
        "discoveryDefaultsOff": 1,
        **TRACKER_EXPECTED,
        **QUEST_HELP_EXPECTED,
        "searchForeverQuest": "",
        **ENCOUNTER_TAGS_NOT_FOREVER,
        "trackerForeverTotal": -1,
        "trackerWishlistFiltered": "5187",
        # Inside: the client's difficulty. Previewing: the journal's (normal then).
        "trackerWishlistRealHeroic": "90001",
        "trackerWishlistRealNormal": "90002",
        "trackerWishlistPreviewJournal": "90002",
        "searchRequestsFiltered": "872:0,5187:1,276434:0",
        "searchRerunsAfterFailedLoads": 1,
        "unitDiedByNpcId": "594:-,7273:-,13282:1,4275:1,9040:0",
    },
    # The build that broke 1.8.0: WOW_PROJECT_ID 18, neither mainline nor classic.
    #
    # Note isEra = 0 while era-tagged loot is still kept. Those are two different
    # tests with the same name: Compat.IsEra() requires isEraClient, which Forever is
    # not, while GetEncounterLoot has its own local isEra = isClassicClient and not
    # isSoD, and isClassicClient there is isVanillaLoot -- true on Forever. The local
    # is what admits the loot. Worth knowing before "simplifying" either one.
    #
    # era and classic loot is kept here on purpose. Compat.isVanillaLoot is
    # deliberately wider than isEraClient -- Forever shares vanilla's item ids
    # wherever it shares an instance -- so loot tagged era or classic belongs on it
    # and only tbc loot does not. The 28 dungeons are Era's 19 plus Forever's 9:
    # with the journal cold, ForeverContentService falls back to ABSENT_ON_FOREVER
    # and unknown beats hidden. The 2 raids are Forever's own, Hyjal Summit and The
    # Barrow Deeps; Onyxia's Lair, its third, is unregistered in data/Data.xml.
    "forever": {
        **FOREVER_RAIDS_PRESENT,
        "resolveBlackfathom": "dungeon",
        "pretendFailures": "",
        "flavor": "forever", "isForever": 1, "isClassicLine": 0, "isEraClient": 0,
        "isVanillaLoot": 1, "isSoD": 0, "isEra": 0, "combatLogAvailable": 0,
        "loot": "1,2,4,6,7", "dungeons": 28, "raids": 2, "questDungeons": 26,
        "tbcQuestDungeons": 0, "searchTbcQuest": "",
        "spellName": "Spell 123", "spellIcon": 1, "tabTemplateExists": 1,
        "tabTemplate": "PanelTabButtonTemplate",
        "seasonBeforeStart": "none",
        "seasonOnStart": "hallowsend",
        "seasonMidway": "hallowsend",
        "seasonOnEnd": "hallowsend",
        "seasonLastDay": "hallowsend",
        "seasonAfterEnd": "none",
        "seasonFarOff": "none",
        "seasonNoDate": "none",
        "unclaimedAbilities": 0,
        "miscastAbilities": 0,
        "bossLevel": "19",
        "bossCreatureType": "Humanoid",
        "bossClassification": "Elite",
        "typeWithoutLevel": 0,
        "suggestionRespectsTheDoor": 1,
        "suggestionPrefersLevelFit": 1,
        "suggestionWishlistLifts": 1,
        "suggestionWishlistIsNotAVeto": 1,
        "suggestionClearedSinks": 1,
        "suggestionKindCleared": 1,
        "suggestionKindUnvisited": 1,
        "suggestionKindPartial": 1,
        "suggestionPrefersSomewhereNew": 1,
        "suggestionHidesOtherFaction": 1,
        "suggestionKeepsOwnFaction": 1,
        "suggestionNilSideIsEitherFaction": 1,
        "ragefireIsHorde": 1,
        "ragefireNotOfferedToAlliance": 1,
        "stockadeIsAlliance": 1,
        "stockadeOfferedToAlliance": 1,
        "suggestionTopCapped": 1,
        "suggestionQuestsLift": 1,
        "suggestionHandedInQuestsDoNotCount": 1,
        "suggestionCountsOpenQuests": 1,
        "suggestionIgnoresQuestsAboveLevel": 1,
        "suggestionNamesAQuest": 1,
        "levellingNeedsRepeatedGains": 1,
        "levellingRemembersAZone": 1,
        "levellingIgnoresInstanceGains": 1,
        "levellingAgesTheMemory": 1,
        "levellingCountsQuestsInZone": 1,
        "levellingNamesTheQuests": 1,
        "levellingFallsBackToQuestLog": 1,
        "questLogShimReadsClassicApi": 1,
        "unlockIsNilAtTheCeiling": 1,
        "unlockIsAboveThePlayer": 1,
        "unlockIsTheNearestDoor": 1,
        "companionIsTheNextUnlock": 1,
        "companionFallsBackToARaid": 1,
        "uiRunsPostInit": 1,
        "uiPostInitWaitsForEveryInit": 1,
        "wishlistGroups": 2,
        "wishlistSortedByLevel": 1,
        "wishlistLevelBeatsName": 1,
        "wishlistGroupItems": 3,
        "wishlistGroupBosses": 2,
        "wishlistNoScratchField": 1,
        "wishlistObtainedFlag": 1,
        "wishlistHidesObtained": 2,
        "wishlistShowsObtained": 3,
        "wishlistClearedGroups": 0,
        "repairStartsUnknown": 1,
        "repairedCount": 1,
        "repairNamesTheBoss": 1,
        "repairIsIdempotent": 1,
        "profPlateOnMage": 0,
        "profLeatherOnMage": 0,
        "profClothOnMage": 1,
        "profClothOnPaladin": 1,
        "profPlateOnWarrior60": 1,
        "profPlateOnWarrior39": 0,
        "profMailOnWarrior39": 1,
        "profMailOnHunter39": 0,
        "profMailOnHunter40": 1,
        "profShieldOnRogue": 0,
        "profShieldOnWarrior": 1,
        "profCloakOnWarrior": 1,
        "profBowOnWarlock": 0,
        "profDaggerOnWarlock": 1,
        "profSwordOnPriest": 0,
        "profStaffOnPriest": 1,
        "profUnknownClassPasses": 1,
        "profUnknownArmorPasses": 1,
        "pinnedShowsWanted": 1,
        "wantedWhileHunting": 1,
        "wantedDropsObtained": 1,
        "listedKeepsObtained": 1,
        "pinnedHidesObtained": 1,
        "pinnedOffShowsObtained": 1,
        "leatrix": "missing, nomap, outdated, disabled, dun krol'dok, outdated, ok",
        "leatrixWordProblems": "",
        "leatrixCovered": 28,
        "leatrixCoversUnknown": 0,
        "spellDescription": "Description of spell 12054",
        "spellDescriptionUnknown": 1,
        "spellDescriptionNoId": 1,
        "requestSpellDataNoId": 0,
        "requestsSpellData": 1,
        "abilitiesMissingIcon": 0,
        "abilitiesMissingBody": 0,
        "progressKeptPriorHistory": 1,
        "progressStartsClear": 1,
        "progressRecorded": 1,
        "progressPersisted": 1,
        "progressHydrated": 1,
        "progressCleared": 1,
        "progressClearIsScoped": 1,
        "progressClearsUnresolvable": 1,
        "progressKeyCollisions": 0,
        "discoveryBaselineNonEmpty": 1,
        "discoveryOffRevealsUnmet": 1,
        "discoveryOffKeepsName": 1,
        "discoveryHidesUnmet": 1,
        "discoveryHidesName": 1,
        "discoveryRevealsOnDefeat": 1,
        "discoveryRevealsName": 1,
        "discoveryIsPerBoss": 1,
        "discoveryProgressCountsOne": 1,
        "discoverySurvivesReset": 1,
        "discoveryResetClearsDefeat": 1,
        "discoveryDefaultsOff": 1,
        **TRACKER_EXPECTED,
        **QUEST_HELP_EXPECTED,
        "searchForeverQuest": "Alcaz Prison:96381:1",
        **ENCOUNTER_TAGS_FOREVER,
        "trackerForeverTotal": 5,
        # The Deadmines' seven plus Forever's Sneed and Miner Johnson.
        "trackerTotal": 9,
        "trackerRunSplitCount": 9,
        "trackerWishlistFiltered": "872",
        "searchRequestsFiltered": "872:1,5187:0,276434:1",
        "searchRerunsAfterFailedLoads": 1,
        "unitDiedByNpcId": "594:0,7273:1,13282:1,4275:1,9040:0",
    },
    # Older Forever, reporting WOW_PROJECT_MAINLINE. A fix must satisfy both.
    "forever_old": {
        **FOREVER_RAIDS_PRESENT,
        "resolveBlackfathom": "dungeon",
        "pretendFailures": "",
        "flavor": "forever", "isForever": 1, "isClassicLine": 0, "isEraClient": 0,
        "isVanillaLoot": 1, "isSoD": 0, "isEra": 0, "combatLogAvailable": 0,
        "loot": "1,2,4,6,7", "dungeons": 28, "raids": 2, "questDungeons": 26,
        "tbcQuestDungeons": 0, "searchTbcQuest": "",
        "spellName": "Spell 123", "spellIcon": 1, "tabTemplateExists": 1,
        "tabTemplate": "PanelTabButtonTemplate",
        "seasonBeforeStart": "none",
        "seasonOnStart": "hallowsend",
        "seasonMidway": "hallowsend",
        "seasonOnEnd": "hallowsend",
        "seasonLastDay": "hallowsend",
        "seasonAfterEnd": "none",
        "seasonFarOff": "none",
        "seasonNoDate": "none",
        "unclaimedAbilities": 0,
        "miscastAbilities": 0,
        "bossLevel": "19",
        "bossCreatureType": "Humanoid",
        "bossClassification": "Elite",
        "typeWithoutLevel": 0,
        "suggestionRespectsTheDoor": 1,
        "suggestionPrefersLevelFit": 1,
        "suggestionWishlistLifts": 1,
        "suggestionWishlistIsNotAVeto": 1,
        "suggestionClearedSinks": 1,
        "suggestionKindCleared": 1,
        "suggestionKindUnvisited": 1,
        "suggestionKindPartial": 1,
        "suggestionPrefersSomewhereNew": 1,
        "suggestionHidesOtherFaction": 1,
        "suggestionKeepsOwnFaction": 1,
        "suggestionNilSideIsEitherFaction": 1,
        "ragefireIsHorde": 1,
        "ragefireNotOfferedToAlliance": 1,
        "stockadeIsAlliance": 1,
        "stockadeOfferedToAlliance": 1,
        "suggestionTopCapped": 1,
        "suggestionQuestsLift": 1,
        "suggestionHandedInQuestsDoNotCount": 1,
        "suggestionCountsOpenQuests": 1,
        "suggestionIgnoresQuestsAboveLevel": 1,
        "suggestionNamesAQuest": 1,
        "levellingNeedsRepeatedGains": 1,
        "levellingRemembersAZone": 1,
        "levellingIgnoresInstanceGains": 1,
        "levellingAgesTheMemory": 1,
        "levellingCountsQuestsInZone": 1,
        "levellingNamesTheQuests": 1,
        "levellingFallsBackToQuestLog": 1,
        "questLogShimReadsClassicApi": 1,
        "unlockIsNilAtTheCeiling": 1,
        "unlockIsAboveThePlayer": 1,
        "unlockIsTheNearestDoor": 1,
        "companionIsTheNextUnlock": 1,
        "companionFallsBackToARaid": 1,
        "uiRunsPostInit": 1,
        "uiPostInitWaitsForEveryInit": 1,
        "wishlistGroups": 2,
        "wishlistSortedByLevel": 1,
        "wishlistLevelBeatsName": 1,
        "wishlistGroupItems": 3,
        "wishlistGroupBosses": 2,
        "wishlistNoScratchField": 1,
        "wishlistObtainedFlag": 1,
        "wishlistHidesObtained": 2,
        "wishlistShowsObtained": 3,
        "wishlistClearedGroups": 0,
        "repairStartsUnknown": 1,
        "repairedCount": 1,
        "repairNamesTheBoss": 1,
        "repairIsIdempotent": 1,
        "profPlateOnMage": 0,
        "profLeatherOnMage": 0,
        "profClothOnMage": 1,
        "profClothOnPaladin": 1,
        "profPlateOnWarrior60": 1,
        "profPlateOnWarrior39": 0,
        "profMailOnWarrior39": 1,
        "profMailOnHunter39": 0,
        "profMailOnHunter40": 1,
        "profShieldOnRogue": 0,
        "profShieldOnWarrior": 1,
        "profCloakOnWarrior": 1,
        "profBowOnWarlock": 0,
        "profDaggerOnWarlock": 1,
        "profSwordOnPriest": 0,
        "profStaffOnPriest": 1,
        "profUnknownClassPasses": 1,
        "profUnknownArmorPasses": 1,
        "pinnedShowsWanted": 1,
        "wantedWhileHunting": 1,
        "wantedDropsObtained": 1,
        "listedKeepsObtained": 1,
        "pinnedHidesObtained": 1,
        "pinnedOffShowsObtained": 1,
        "leatrix": "missing, nomap, outdated, disabled, dun krol'dok, outdated, ok",
        "leatrixWordProblems": "",
        "leatrixCovered": 28,
        "leatrixCoversUnknown": 0,
        "spellDescription": "Description of spell 12054",
        "spellDescriptionUnknown": 1,
        "spellDescriptionNoId": 1,
        "requestSpellDataNoId": 0,
        "requestsSpellData": 1,
        "abilitiesMissingIcon": 0,
        "abilitiesMissingBody": 0,
        "progressKeptPriorHistory": 1,
        "progressStartsClear": 1,
        "progressRecorded": 1,
        "progressPersisted": 1,
        "progressHydrated": 1,
        "progressCleared": 1,
        "progressClearIsScoped": 1,
        "progressClearsUnresolvable": 1,
        "progressKeyCollisions": 0,
        "discoveryBaselineNonEmpty": 1,
        "discoveryOffRevealsUnmet": 1,
        "discoveryOffKeepsName": 1,
        "discoveryHidesUnmet": 1,
        "discoveryHidesName": 1,
        "discoveryRevealsOnDefeat": 1,
        "discoveryRevealsName": 1,
        "discoveryIsPerBoss": 1,
        "discoveryProgressCountsOne": 1,
        "discoverySurvivesReset": 1,
        "discoveryResetClearsDefeat": 1,
        "discoveryDefaultsOff": 1,
        **TRACKER_EXPECTED,
        **QUEST_HELP_EXPECTED,
        "searchForeverQuest": "Alcaz Prison:96381:1",
        **ENCOUNTER_TAGS_FOREVER,
        "trackerForeverTotal": 5,
        # The Deadmines' seven plus Forever's Sneed and Miner Johnson.
        "trackerTotal": 9,
        "trackerRunSplitCount": 9,
        "trackerWishlistFiltered": "872",
        "searchRequestsFiltered": "872:1,5187:0,276434:1",
        "searchRerunsAfterFailedLoads": 1,
        "unitDiedByNpcId": "594:0,7273:1,13282:1,4275:1,9040:0",
    },
}


def main():
    files = addon_files()
    print(f"smoke_test: {len(files)} files from Main.xml, skipping {len(SKIP)} patterns\n")

    for name, expected in EXPECTED.items():
        print(f"  == {name} ==")
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(STUB.read_text(encoding="utf-8"))
        lua.globals().__SetClient(name)

        facade, loaded = load_addon(lua, files)
        load_widgets(lua, facade)
        make_probe = lua.eval(
            'function(src, env) return assert(load(src, "@probe", "t", env)) end'
        )
        probe = make_probe(PROBE, facade)()
        print(f"    ok   loaded {loaded} files, toc {probe['tocVersion']}")
        print(f"    ok   {probe['claimedAbilities']} ability entries claimed by a widget type")

        for key, want in expected.items():
            check(f"{name}.{key}", probe[key], want)

        # Era and Forever must not both offer the same instance list; a count of zero
        # would mean the data layer never registered anything at all.
        if probe["instances"] == 0:
            failures.append(f"{name}: no instances registered")
            print(f"    FAIL {name}: no instances registered")
        else:
            print(f"    ok   {name}.instances = {probe['instances']}"
                  f" ({probe['dungeons']} dungeons, {probe['raids']} raids)")
        print()

    if failures:
        print(f"smoke_test: {len(failures)} failure(s)")
        for f in failures:
            print(f"  {f}")
        return 1
    print("smoke_test: all checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
