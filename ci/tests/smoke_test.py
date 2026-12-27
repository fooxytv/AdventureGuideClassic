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
#
# ui/PortraitGuide.lua rides along for the same reason: it is a plain module (its
# frame work is guarded behind Attach, which is never called here), and its
# settings clamping and lookup are worth asserting on.
#
# The portrait studio rides along too, with ui/Component.lua for its
# CreateComponent: its file scope makes only bare frames, and its browser's
# instance grouping and done/total counting are plain functions on
# component.Browse. Its frames are built on first open, which nothing here does.
REGISTRY_FILES = ("ui/UI.lua", "ui/Component.lua", "ui/PortraitGuide.lua",
                  "ui/PortraitStudio.lua")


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

    -- Compat.GetItemIcon. The client's own shape first: Forever has no GetItemIcon
    -- global (confirmed in game), the Classic line has it. Then every path in turn,
    -- by swapping the globals out, and nil when none is left.
    local itemIconProblems = {}
    local function ItemIconIs(label, want)
        local got = Compat.GetItemIcon(6948)
        if got ~= want then
            itemIconProblems[#itemIconProblems + 1] =
                label .. "=" .. tostring(got) .. " want " .. tostring(want)
        end
    end
    out.hasItemIconGlobal = _G.GetItemIcon ~= nil and 1 or 0
    ItemIconIs("native", 106948)
    if Compat.GetItemIcon(nil) ~= nil then
        itemIconProblems[#itemIconProblems + 1] = "nilId"
    end
    local savedGlobal, savedC, savedInstant = _G.GetItemIcon, _G.C_Item, _G.GetItemInfoInstant
    local function InstantStub(itemID)
        return itemID, "Armor", "Cloth", "INVTYPE_CHEST", 777
    end
    _G.GetItemIcon = nil
    _G.C_Item = { GetItemIconByID = function() return 111 end }
    _G.GetItemInfoInstant = nil
    ItemIconIs("C_Item.GetItemIconByID", 111)
    _G.C_Item = {}
    _G.GetItemIcon = function() return 222 end
    ItemIconIs("GetItemIcon", 222)
    _G.GetItemIcon = nil
    _G.GetItemInfoInstant = InstantStub
    ItemIconIs("GetItemInfoInstant", 777)
    _G.GetItemInfoInstant = nil
    _G.C_Item = { GetItemInfoInstant = InstantStub }
    ItemIconIs("C_Item.GetItemInfoInstant", 777)
    _G.C_Item = {}
    ItemIconIs("none", nil)
    _G.GetItemIcon, _G.C_Item, _G.GetItemInfoInstant = savedGlobal, savedC, savedInstant
    out.itemIconProblems = table.concat(itemIconProblems, "; ")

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
        Portrait guides: the retail portrait each boss is lined up against in the
        studio. The table is generated, so it is checked for shape rather than
        content, and every key must be an encounter we actually have -- a stale
        or mistyped id would be a guide that never shows.
    ]]
    do
        local known = {}
        for _, instance in ipairs(InstanceService.GetAllInstances()) do
            for _, encounter in ipairs(instance) do
                if encounter.encounterID then known[encounter.encounterID] = true end
            end
        end
        local matches = { display = true, skin = true, model = true,
            name = true, race = true, family = true }
        local entries, malformed, unknown = 0, 0, 0
        for id, entry in pairs(PortraitGuides or {}) do
            entries = entries + 1
            if type(id) ~= "number" or type(entry) ~= "table"
                or type(entry.file) ~= "number" or type(entry.boss) ~= "string"
                or type(entry.name) ~= "string" or not matches[entry.match] then
                malformed = malformed + 1
            end
            if not known[id] then unknown = unknown + 1 end
        end
        out.guidesLoaded = (entries > 0) and 1 or 0
        out.guidesMalformed = malformed
        out.guidesUnknownEncounter = unknown

        -- The picker's catalog: every retail portrait offered for any boss.
        -- Generated, so shape only: a numeric file id and a UI-EJ-BOSS name.
        local catalog, catalogMalformed = 0, 0
        for _, entry in ipairs(PortraitGuideCatalog or {}) do
            catalog = catalog + 1
            if type(entry) ~= "table" or type(entry.file) ~= "number"
                or type(entry.name) ~= "string" or type(entry.boss) ~= "string"
                or not entry.name:find("^UI%-EJ%-BOSS%-") then
                catalogMalformed = catalogMalformed + 1
            end
        end
        out.guideCatalogLoaded = (catalog > 0) and 1 or 0
        out.guideCatalogMalformed = catalogMalformed

        local seed = PortraitGuide.Get(3494)
        out.guideSeed = (seed and seed.file == 607538 and seed.boss == "Ancient Stone Keeper") and 1 or 0
        -- A boss with no retail guide gets the generic outline, never nothing;
        -- only "no boss at all" has no guide.
        local generic = PortraitGuide.Get(-1)
        out.guideMissingIsGeneric = (generic and generic.generic == true
            and generic.file == I.PortraitGuideAverage
            and generic.boss == "Generic outline"
            and PortraitGuide.Get(nil) == nil) and 1 or 0
        -- Nothing may error before Attach, or with no entry.
        local beforeAttach = PortraitGuide.SetEncounter(-1)
        out.guideSetBeforeAttach = (PortraitGuide.SetEncounter(3494) ~= nil
            and beforeAttach ~= nil and beforeAttach.generic == true
            and PortraitGuide.SetEncounter(nil) == nil) and 1 or 0

        local savedWas = SavedVariables.PortraitGuide
        SavedVariables.PortraitGuide = nil
        out.guideDefaultAlpha = PortraitGuide.GetAlpha()
        out.guideDefaultEnabled = PortraitGuide.IsEnabled() and 1 or 0
        PortraitGuide.SetAlpha(7)
        local high = PortraitGuide.GetAlpha()
        PortraitGuide.SetAlpha(-3)
        local low = PortraitGuide.GetAlpha()
        PortraitGuide.SetAlpha(0.25)
        out.guideAlphaClamps = high .. "," .. low .. "," .. PortraitGuide.GetAlpha()
        PortraitGuide.SetEnabled(false)
        out.guideEnabledPersists = (SavedVariables.PortraitGuide.enabled == false
            and not PortraitGuide.IsEnabled()) and 1 or 0
        PortraitGuide.SetEnabled(true)

        --[[
            A guide whose file the client lacks (recent retail ids) draws
            nothing, so it must say so rather than claim a guide. The textures
            are hand-made: the stub's widgets answer nil to everything. `took`
            is what SetTexture returns (nil on a client that reports nothing),
            `readsAs` what GetTextureFileID then says, and a texture without
            that method stands for a client that has neither.
        ]]
        -- `missing` is one file every texture refuses whatever `took` says, and
        -- `tex.file` is the last file a texture was given, so the generic
        -- fallback and the picker's lazy probe can be watched.
        local took, readsAs, reader = true, nil, true
        local missing
        local made = { }
        local setCalls = { }
        local function FakeTexture()
            local tex = { }
            function tex.SetAllPoints() end
            function tex.SetAlpha() end
            function tex.Show() end
            function tex.Hide() end
            function tex.SetTexture(self, file)
                self.file = file
                if file ~= nil then setCalls[file] = (setCalls[file] or 0) + 1 end
                if file ~= nil and file == missing then return false end
                return took
            end
            if reader then
                function tex.GetTextureFileID() return readsAs end
            end
            made[#made + 1] = tex
            return tex
        end
        local box = { CreateTexture = function() return FakeTexture() end }
        local function Loaded(id)
            local entry, loaded = PortraitGuide.SetEncounter(id)
            return tostring(entry ~= nil) .. "/" .. tostring(loaded)
                .. "/" .. tostring(PortraitGuide.IsLoaded())
        end
        PortraitGuide.Attach(box)
        local verdicts = { Loaded(3494) }
        took = false
        verdicts[#verdicts + 1] = Loaded(3494)
        took, readsAs = nil, nil
        verdicts[#verdicts + 1] = Loaded(3494)
        readsAs = 607538
        verdicts[#verdicts + 1] = Loaded(3494)
        verdicts[#verdicts + 1] = Loaded(-1)
        reader = false
        PortraitGuide.Attach(box)
        verdicts[#verdicts + 1] = Loaded(3494)
        out.guideLoadVerdicts = table.concat(verdicts, ",")

        -- The browser's row marker asks without drawing: a file the client
        -- lacks gets no marker, one it has does.
        reader, took = true, false
        PortraitGuide.Attach(box)
        local missingMark = PortraitGuide.Available(3494)
        took = true
        PortraitGuide.Attach(box)
        out.guideAvailable = tostring(missingMark) .. "/"
            .. tostring(PortraitGuide.Available(3494)) .. "/"
            .. tostring(PortraitGuide.Available(-1))

        --[[
            Picks: the maintainer's own choice of retail portrait for a boss,
            from PortraitGuideCatalog. Resolution is pick, then the generated
            entry, then the generic outline. The catalog is the other half's
            data, so a made-up one stands in for it here, and the real one (if
            this build has it) is put back afterwards.
        ]]
        local catalogWas = PortraitGuideCatalog
        local picksWas = SavedVariables.PortraitGuidePicks
        SavedVariables.PortraitGuidePicks = nil
        PortraitGuideCatalog = {
            { file = 111, name = "UI-EJ-BOSS-Hogger", boss = "Hogger the Great" },
            { file = 222, name = "UI-EJ-BOSS-Onyxia", boss = "Onyxia" },
            { file = 333, name = "UI-EJ-BOSS-Ragnaros", boss = "Ragnaros" },
        }
        local function Source(id)
            local entry = PortraitGuide.Get(id)
            if not entry then return "nil" end
            if entry.generic then return "generic" end
            return tostring(entry.match) .. ":" .. tostring(entry.file)
                .. ":" .. tostring(entry.boss)
        end
        local order = { Source(3494), Source(-1) }
        PortraitGuide.SetPick(3494, 222)
        PortraitGuide.SetPick(-1, 333)
        order[#order + 1] = Source(3494)
        order[#order + 1] = Source(-1)
        local picked = PortraitGuide.Get(3494)
        out.guidePickEntry = (picked.name == "UI-EJ-BOSS-Onyxia"
            and PortraitGuide.GetPick(3494) == 222) and 1 or 0
        out.guidePickPersists = (type(SavedVariables.PortraitGuidePicks) == "table"
            and SavedVariables.PortraitGuidePicks[3494] == 222
            and SavedVariables.PortraitGuidePicks[-1] == 333) and 1 or 0
        -- The browser marks a pick as a real guide; the generic outline is not one.
        local availablePicked = PortraitGuide.Available(-1)
        PortraitGuide.SetPick(3494, nil)
        PortraitGuide.SetPick(-1, false)
        order[#order + 1] = Source(3494)
        order[#order + 1] = Source(-1)
        out.guideResolution = table.concat(order, ",")
        out.guidePickCleared = (SavedVariables.PortraitGuidePicks[3494] == nil
            and SavedVariables.PortraitGuidePicks[-1] == nil
            and PortraitGuide.GetPick(3494) == nil) and 1 or 0
        out.guidePickAvailable = tostring(availablePicked) .. "/"
            .. tostring(PortraitGuide.Available(-1))

        -- Chosen before SavedVariables is bound: kept in memory, carried over.
        local sv = SavedVariables
        SavedVariables = nil
        PortraitGuide.SetPick(-2, 111)
        local early = Source(-2)
        SavedVariables = sv
        out.guidePickBeforeBind = early .. "/" .. tostring(PortraitGuide.GetPick(-2))
            .. "/" .. tostring(SavedVariables.PortraitGuidePicks[-2])
        PortraitGuide.SetPick(-2, nil)

        -- The picker's search: boss or portrait name, any case, plain text.
        local function Found(text)
            local parts = { }
            for _, entry in ipairs(PortraitGuide.Search(text)) do
                parts[#parts + 1] = entry.boss
            end
            return table.concat(parts, "+")
        end
        out.guideSearch = table.concat({ Found(""), Found(nil), Found("ONY"),
            Found("boss-hog"), Found("  great "), Found("zzz"), Found("(") }, "|")

        -- No catalog on this build: a pick still resolves, search finds nothing.
        PortraitGuideCatalog = nil
        local okNoCatalog = pcall(function()
            PortraitGuide.SetPick(3494, 444)
        end)
        local bare = PortraitGuide.Get(3494)
        out.guideNoCatalog = (okNoCatalog and bare and bare.file == 444
            and bare.match == "pick" and type(bare.boss) == "string"
            and #PortraitGuide.Search("ony") == 0) and 1 or 0
        PortraitGuide.SetPick(3494, nil)

        --[[
            A file the client lacks falls back to the generic outline in the box,
            while SetEncounter still says false so the label can say so. The
            picker's thumbnails probe each file once and never retry a miss.
        ]]
        missing, took, readsAs, reader = 607538, true, nil, true
        made = { }
        PortraitGuide.Attach(box)
        local overlay = made[1]
        local fellBack, fellLoaded = PortraitGuide.SetEncounter(3494)
        out.guideFallback = tostring(fellBack and fellBack.match) .. "/"
            .. tostring(fellLoaded) .. "/"
            .. tostring(overlay and overlay.file == I.PortraitGuideAverage)
        local thumb = FakeTexture()
        missing = 999
        setCalls = { }
        local first = PortraitGuide.TryFile(thumb, 999)
        local second = PortraitGuide.TryFile(thumb, 999)
        local good = PortraitGuide.TryFile(thumb, 222)
        out.guideTryFile = tostring(first) .. "/" .. tostring(second) .. "/"
            .. tostring(good) .. "/" .. tostring(setCalls[999] or 0)
        missing = nil
        PortraitGuide.SetEncounter(nil)

        PortraitGuideCatalog = catalogWas
        SavedVariables.PortraitGuidePicks = picksWas

        -- A hand entry missing fields must not break the /run helper.
        local printWas = _G.print
        _G.print = function() end
        PortraitGuides[-5] = { file = 1 }
        out.guideHelperTolerant = pcall(_G.AGC_PortraitGuide, -5) and 1 or 0
        PortraitGuides[-5] = nil
        _G.print = printWas
        SavedVariables.PortraitGuide = savedWas
    end

    --[[
        The portrait studio's browser: which client heading an instance goes under,
        its done/total, and what Missing only leaves.

        Made-up instances first, so the verdicts are exact and the same on every
        client: headings in Classic, SoD, TBC, Forever order, instances by name
        under each, a heading with nothing under it dropped, an instance with no
        bosses never listed, and an instance with nothing missing hidden by
        Missing only. Then the real data, for what must hold whatever art has
        landed: the two tabs between them list every instance once, the counts
        agree with the worklist, and the SoD Blackfathom raid is not filed with
        the Era dungeon of the same name.
    ]]
    local studio = UI.GetComponent("PortraitStudio")
    local browse = studio and studio.Browse
    if browse then
        local P = 521744
        local alpha = { name = "Alpha", seasonFilter = "forever",
            { name = "A1", encounterID = 1, portrait = P },
            { name = "A2", encounterID = 2, portrait = 12345 },
            -- No portrait at all: the journal draws its default, so it needs art
            -- just as much as the placeholder does.
            { name = "A3", encounterID = 6 } }
        local beta = { name = "Beta", seasonFilter = "all",
            { name = "B1", encounterID = 3, portrait = "Interface/x" } }
        local gamma = { name = "Gamma", seasonFilter = "exclusive",
            { name = "G1", encounterID = 4, portrait = P } }
        local empty = { name = "Delta", seasonFilter = "tbc" }
        local aardvark = { name = "Aardvark", seasonFilter = "forever",
            { name = "Z1", encounterID = 5, portrait = 777 } }
        local made = { alpha, beta, gamma, empty, aardvark }
        local function Describe(rows)
            local parts = { }
            for _, row in ipairs(rows) do
                parts[#parts + 1] = row.heading and ("[" .. row.heading .. "]")
                    or (row.instance.name .. " " .. row.done .. "/" .. row.total)
            end
            return table.concat(parts, ",")
        end
        local function Names(bosses)
            local parts = { }
            for _, boss in ipairs(bosses) do
                parts[#parts + 1] = boss.name .. (boss.needsArt and "*" or "")
            end
            return table.concat(parts, ",")
        end
        out.studioRowsAll = Describe(browse.InstanceRows(made, false))
        out.studioRowsMissing = Describe(browse.InstanceRows(made, true))
        out.studioWorkAll = Names(browse.WorkList(browse.InstanceRows(made, false), false))
        out.studioWorkMissing = Names(browse.WorkList(browse.InstanceRows(made, true), true))

        local dungeonsTab = browse.TabInstances("dungeons")
        local raidsTab = browse.TabInstances("raids")
        out.studioTabsCoverAll =
            (#dungeonsTab + #raidsTab == #InstanceService.GetAllInstances()) and 1 or 0
        local agree = 1
        for _, tab in ipairs({ dungeonsTab, raidsTab }) do
            local rows = browse.InstanceRows(tab, false)
            local done, total = 0, 0
            for _, row in ipairs(rows) do
                if row.instance then done, total = done + row.done, total + row.total end
            end
            local work = browse.WorkList(rows, false)
            local missing = browse.WorkList(browse.InstanceRows(tab, true), true)
            if total == 0 or #work ~= total or #missing ~= total - done then agree = 0 end
        end
        out.studioCountsAgree = agree
        local function GroupOf(tab, name)
            for _, instance in ipairs(tab) do
                if instance.name == name then return browse.ClientGroup(instance) end
            end
            return "none"
        end
        out.studioBlackfathom = GroupOf(dungeonsTab, "Blackfathom Deeps") .. "/"
            .. GroupOf(raidsTab, "Blackfathom Deeps")

        -- Hyjal Summit's bosses carry no portrait field at all, which used to
        -- count them as done: not N/N, and listed under Missing only.
        local hyjal = "none"
        for _, row in ipairs(browse.InstanceRows(raidsTab, true)) do
            if row.instance and row.instance.name == "Hyjal Summit" then
                hyjal = (row.done < row.total) and "missing" or "done"
            end
        end
        out.studioHyjalMissing = hyjal

        --[[
            The picker list recycles its rows: scrolling the whole catalog
            builds only as many row frames as fit in view (plus one), a reused
            row is fully re-set for its new entry, and a file this client
            lacks clears the thumbnail instead of leaving the last portrait.
            Fill takes the scroll, the matches, the pick, the scroll offset and
            the view height, so no real ScrollFrame is needed. The fake
            texture keeps its old file when it refuses a new one, as the client
            does.
        ]]
        local picker = studio.Picker
        if picker and picker.Fill and PortraitGuide and PortraitGuide.TryFile then
            local frames = 0
            local createFrameWas = CreateFrame
            local function Region()
                local r = { shown = true, points = { } }
                return setmetatable(r, { __index = function(_, key)
                    if key == "SetTexture" then
                        return function(self, file)
                            if file == 990001 then return false end
                            self.file = file
                            return true
                        end
                    end
                    if key == "SetText" then return function(self, s) self.text = s end end
                    if key == "SetShown" then return function(self, s) self.shown = s end end
                    if key == "Show" then return function(self) self.shown = true end end
                    if key == "Hide" then return function(self) self.shown = false end end
                    if key == "SetPoint" then
                        return function(self, ...) self.points[#self.points + 1] = { ... } end
                    end
                    if key == "ClearAllPoints" then
                        return function(self) self.points = { } end
                    end
                    if key == "CreateFontString" or key == "CreateTexture" then
                        return function() return Region() end
                    end
                    if type(key) == "string" and key:match("^%u") then return function() end end
                end })
            end
            CreateFrame = function() frames = frames + 1; return Region() end
            local matches = { }
            for i = 1, 499 do
                matches[i] = { file = 880000 + i, boss = "Boss" .. i,
                    name = "UI-EJ-BOSS-N" .. i }
            end
            matches[498] = { file = 990001, boss = "Missing", name = "UI-EJ-BOSS-Missing" }
            local scroll = { rows = { }, child = Region(), rowHeight = 34 }
            local height = 300
            local budget = math.ceil(height / 34) + 1
            for offset = 0, 498 * 34, 34 * 7 do
                picker.Fill(scroll, matches, nil, offset, height)
            end
            -- Down to the end, where the missing file is in view.
            picker.Fill(scroll, matches, 880499, 498 * 34 - 34 * 3, height)
            local missingRow, lastRow
            for _, row in pairs(scroll.rows) do
                if row.shown and row.entry == matches[498] then missingRow = row end
                if row.shown and row.entry == matches[499] then lastRow = row end
            end
            out.pickRowFrames = (frames > 0 and frames <= budget) and 1 or ("frames:" .. frames)
            out.pickReusedRow = (lastRow and lastRow.name.text == "Boss499"
                and lastRow.thumb.file == 880499 and lastRow.loads == true
                and lastRow.selected.shown == true
                and lastRow.points[1] and lastRow.points[1][3] == -(499 - 1) * 34) and 1 or 0
            -- It reused a row that held a good portrait; the refused file must
            -- leave nothing behind, and the row says so.
            out.pickFailedClears = (missingRow and missingRow.loads == false
                and missingRow.thumb.file == nil
                and missingRow.detail.text == "not on this client") and 1 or 0
            CreateFrame = createFrameWas
        else
            out.pickRowFrames = "no Picker hook"
            out.pickReusedRow = "no Picker hook"
            out.pickFailedClears = "no Picker hook"
        end

        -- The label under the guide box: every match kind worded, a file the
        -- client lacks said so, and nothing at all with the Guide box unticked.
        local label = studio.GuideLabel
        if label then
            local sneed = { boss = "Sneed", match = "name" }
            out.studioGuideLabels = table.concat({
                label({ boss = "A", match = "display" }, true, true),
                label({ boss = "B", match = "race" }, true, true),
                label({ boss = "C", match = "family" }, nil, true),
                label(sneed, false, true),
                label(sneed, true, false),
                label(nil, nil, true),
                label({ match = "skin" }, true, true),
                label({ boss = "Generic outline", generic = true,
                    match = "generic" }, true, true),
                label({ boss = "Generic outline", generic = true,
                    match = "generic" }, false, true),
                label({ boss = "Onyxia", match = "pick" }, true, true),
                label({ boss = "Onyxia", match = "pick" }, false, true),
            }, "|")
        else
            out.studioGuideLabels = "no GuideLabel"
        end
    else
        out.studioRowsAll = "no PortraitStudio component"
    end

    --[[
        Overview text drew as one "..." line: the font string wrapped when its text
        was set, at whatever width its anchors had resolved to by then -- none on a
        first draw, a stale one on a redraw from the pool. Text now gives the font
        string its width explicitly, from the width SetAnchors works out, before
        setting the text. The stub's frames cannot make a font string, so Text's
        Construct gets a hand-made region that logs the width and text calls in order.
        The widths are the panel's: the root is SetSize 320 wide.
    ]]
    do
        local createFrameWas = CreateFrame
        local function Region()
            local r = { shown = true, width = 1, log = { }, scripts = { } }
            return setmetatable(r, { __index = function(_, key)
                if key == "SetText" then return function(self, s) table.insert(self.log, "text:" .. s) end end
                if key == "SetWidth" then return function(self, w) table.insert(self.log, "width:" .. w) end end
                if key == "GetWidth" then return function(self) return self.width end end
                if key == "GetStringHeight" then return function() return 12 end end
                if key == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
                if key == "GetParent" then return function(self) return self.parent end end
                if key == "CreateFontString" or key == "CreateTexture" then
                    return function() return Region() end
                end
                if type(key) == "string" and key:match("^%u") then return function() end end
            end })
        end
        CreateFrame = function() return Region() end
        local textType = Widgets.GetTypeForContent({ text = "x" })
        local root = Region(); root.widgetType = { name = "Root" }; root.type = root.widgetType
        root.widgets = { }; root.width = 320
        local widget = textType:Construct(root)
        widget.parent = root
        root.widgets[1] = widget; widget.idx = 1
        out.textNoSizeHook = (widget.scripts.OnSizeChanged == nil) and 1 or 0
        textType:SetContents(widget, { text = "Same words" })
        -- 320 less the 2 and 12 margins, set before the text, not after.
        out.textWidthBeforeText = table.concat(widget.text.log, "|")
        -- Drawn again with the same string: set afresh, not left as it was.
        widget.text.log = { }
        textType:SetContents(widget, { text = "Same words" })
        out.textSameStringRewraps = table.concat(widget.text.log, "|")
        -- A role row's bulleted line: the section is inset 10, the bullet 18 more.
        local section = Region(); section.widgetType = { name = "Role" }; section.type = section.widgetType
        section.parent = root; section.widgets = { }; section.layoutWidth = 320
        local line = textType:Construct(section)
        line.parent = section
        section.widgets[1] = line; line.idx = 1
        textType:SetContents(line, { text = "Bulleted" }, true)
        out.textBulletedWidth = line.text.log[1]
        CreateFrame = createFrameWas
    end

    --[[
        The level cap, which "at the cap" means everywhere on the Suggested Content
        page. The client's answer on the Classic line, the flavour's on Forever (whose
        mainline-derived answer is unverified) and when pretending; the flavour's too
        when the client has no API.
    ]]
    do
        local apiWas = _G.GetMaxPlayerLevel
        local parts = { tostring(Compat.GetMaxPlayerLevel()) }
        _G.GetMaxPlayerLevel = function() return 62 end
        parts[#parts + 1] = tostring(Compat.GetMaxPlayerLevel())
        _G.GetMaxPlayerLevel = nil
        parts[#parts + 1] = tostring(Compat.GetMaxPlayerLevel())
        _G.GetMaxPlayerLevel = apiWas
        Compat.SetPretend("tbc")
        parts[#parts + 1] = tostring(Compat.GetMaxPlayerLevel())
        Compat.ClearPretend()
        out.maxPlayerLevel = table.concat(parts, ",")
    end

    --[[
        Upgrades for you. The stub's item table is filled for this block and
        emptied after it, so every assertion before it ran against a client that
        knows no items -- which is also the page as it was before upgrades existed.
    ]]
    do
        local ITEMS, EQUIPPED = _G.AGC_TEST_ITEMS, _G.AGC_TEST_EQUIPPED
        local classWas, levelWas = _G.AGC_TEST_CLASS, _G.AGC_TEST_LEVEL
        local CLOTH, LEATHER, MAIL, PLATE, SHIELD = 1, 2, 3, 4, 6
        local LIBRAM, TOTEM = 7, 9
        local AXE2H, MACE1H, SWORD1H, SWORD2H, STAFF, DAGGER, WAND = 1, 4, 7, 8, 10, 15, 19
        local function reset()
            for key in pairs(ITEMS) do ITEMS[key] = nil end
            for key in pairs(EQUIPPED) do EQUIPPED[key] = nil end
            UpgradeService.Invalidate()
        end
        local function armour(id, equipLoc, subclass, ilvl, extra)
            ITEMS[id] = { equipLoc = equipLoc, classID = 4, subclassID = subclass,
                ilvl = ilvl or 30, minLevel = 1 }
            for key, value in pairs(extra or {}) do ITEMS[id][key] = value end
            return id
        end
        local function weapon(id, equipLoc, subclass, ilvl)
            ITEMS[id] = { equipLoc = equipLoc, classID = 2, subclassID = subclass,
                ilvl = ilvl or 30, minLevel = 1 }
            return id
        end
        local function verdict(id)
            UpgradeService.Invalidate()
            return UpgradeService.IsUpgrade(id) and 1 or 0
        end
        local function as(class, level)
            _G.AGC_TEST_CLASS, _G.AGC_TEST_LEVEL = class, level
            UpgradeService.Invalidate()
        end

        -- Compat.GetItemLevel and Compat.GetEquipLoc through each path in turn,
        -- then none: nil, never an error.
        do
            reset()
            armour(990001, "INVTYPE_CHEST", PLATE, 44)
            local problems = {}
            local function levelIs(label, want)
                local got = Compat.GetItemLevel(990001)
                if got ~= want then
                    problems[#problems + 1] = label .. "=" .. tostring(got) .. " want " .. tostring(want)
                end
            end
            local function locIs(label, want)
                local got = Compat.GetEquipLoc(990001)
                if got ~= want then
                    problems[#problems + 1] = label .. "=" .. tostring(got) .. " want " .. tostring(want)
                end
            end
            levelIs("native", 44)
            locIs("native", "INVTYPE_CHEST")
            local _, nativeClass, nativeSub = Compat.GetEquipLoc(990001)
            if nativeClass ~= 4 or nativeSub ~= PLATE then problems[#problems + 1] = "nativeClass" end
            if Compat.GetItemLevel(nil) ~= nil then problems[#problems + 1] = "nilId" end
            if Compat.GetItemLevel(424242) ~= nil then problems[#problems + 1] = "unknownId" end
            ITEMS[990001].uncached = true
            levelIs("uncached", nil)
            locIs("uncachedStatic", "INVTYPE_CHEST")
            ITEMS[990001].uncached = nil

            local saved = { C_Item = _G.C_Item, GetItemInfo = _G.GetItemInfo,
                GetItemInfoInstant = _G.GetItemInfoInstant,
                GetDetailedItemLevelInfo = _G.GetDetailedItemLevelInfo }
            local function only(fields, globals)
                _G.C_Item = fields
                _G.GetItemInfo = globals.GetItemInfo
                _G.GetItemInfoInstant = globals.GetItemInfoInstant
                _G.GetDetailedItemLevelInfo = globals.GetDetailedItemLevelInfo
            end
            local function ret(n) return function() return n, false, n end end
            local function info(n) return function() return "x", "l", 1, n end end
            only({ GetDetailedItemLevelInfo = ret(71) }, {})
            levelIs("C_Item.GetDetailedItemLevelInfo", 71)
            only({}, { GetDetailedItemLevelInfo = ret(72) })
            levelIs("GetDetailedItemLevelInfo", 72)
            only({ GetItemInfo = info(73) }, {})
            levelIs("C_Item.GetItemInfo", 73)
            only({}, { GetItemInfo = info(74) })
            levelIs("GetItemInfo", 74)
            only({}, {})
            levelIs("none", nil)
            local function instant() return 990001, "A", "B", "INVTYPE_HEAD", 1, 4, 1 end
            only({ GetItemInfoInstant = instant }, {})
            locIs("C_Item.GetItemInfoInstant", "INVTYPE_HEAD")
            only({}, { GetItemInfoInstant = instant })
            locIs("GetItemInfoInstant", "INVTYPE_HEAD")
            only({}, {})
            locIs("none", nil)
            only(saved.C_Item, saved)
            out.upgradeCompatProblems = table.concat(problems, "; ")
        end

        -- What each class can take, nothing equipped, so only the equip rule speaks.
        do
            reset()
            local plateChest = armour(990101, "INVTYPE_CHEST", PLATE)
            local mailChest = armour(990102, "INVTYPE_CHEST", MAIL)
            local clothChest = armour(990103, "INVTYPE_CHEST", CLOTH)
            local leatherChest = armour(990104, "INVTYPE_CHEST", LEATHER)
            local clothCloak = armour(990105, "INVTYPE_CLOAK", CLOTH)
            local shield = armour(990106, "INVTYPE_SHIELD", SHIELD)
            local libram = armour(990107, "INVTYPE_RELIC", LIBRAM)
            local totem = armour(990108, "INVTYPE_RELIC", TOTEM)
            local sword2h = weapon(990109, "INVTYPE_2HWEAPON", SWORD2H)
            local wand = weapon(990110, "INVTYPE_RANGEDRIGHT", WAND)
            local staff = weapon(990111, "INVTYPE_2HWEAPON", STAFF)
            local mace1h = weapon(990112, "INVTYPE_WEAPON", MACE1H)
            local offDagger = weapon(990113, "INVTYPE_WEAPONOFFHAND", DAGGER)
            local axe2h = weapon(990114, "INVTYPE_2HWEAPON", AXE2H)
            local shirt = armour(990115, "INVTYPE_BODY", 0)
            local function row(label, ids)
                local parts = {}
                for _, pair in ipairs(ids) do
                    parts[#parts + 1] = pair[1] .. "=" .. verdict(pair[2])
                end
                return label .. ":" .. table.concat(parts, ",")
            end
            local rows = {}
            as("WARRIOR", 60)
            rows[#rows + 1] = row("W60", { { "plate", plateChest }, { "mail", mailChest },
                { "cloth", clothChest }, { "cloak", clothCloak }, { "shield", shield },
                { "2h", sword2h }, { "wand", wand }, { "shirt", shirt } })
            as("WARRIOR", 30)
            rows[#rows + 1] = row("W30", { { "plate", plateChest }, { "mail", mailChest } })
            as("MAGE", 60)
            rows[#rows + 1] = row("M60", { { "cloth", clothChest }, { "leather", leatherChest },
                { "staff", staff }, { "mace", mace1h }, { "shield", shield }, { "wand", wand } })
            as("PALADIN", 60)
            rows[#rows + 1] = row("P60", { { "libram", libram }, { "totem", totem },
                { "staff", staff } })
            as("ROGUE", 60)
            rows[#rows + 1] = row("R60", { { "leather", leatherChest }, { "offhand", offDagger },
                { "axe2h", axe2h } })
            as("PRIEST", 60)
            rows[#rows + 1] = row("Pr60", { { "offhand", offDagger } })
            out.upgradeEquipRules = table.concat(rows, " ")
        end

        --[[
            Druids gained polearms in Wrath (3.0). Every client this stub plays is
            before that, so a polearm is neither usable by a Druid, nor shown by the
            Druid class filter, nor an upgrade; staves and maces still are all three.
            A Wrath-or-later flavour keeps polearms, through Compat.
        ]]
        do
            reset()
            local POLEARM, MACE2H = 6, 5
            local polearm = weapon(990120, "INVTYPE_2HWEAPON", POLEARM, 50)
            local staffD = weapon(990121, "INVTYPE_2HWEAPON", STAFF, 50)
            local maceD = weapon(990122, "INVTYPE_2HWEAPON", MACE2H, 50)
            as("DRUID", 60)
            local function row(id, subclass)
                local item = { itemId = id, classID = 2, subclassID = subclass,
                    equipLoc = "INVTYPE_2HWEAPON" }
                local usable = LootFilterService.IsUsableByPlayer(item, "DRUID", 60) and 1 or 0
                LootFilterService.SetClassFilter("DRUID")
                local shown = LootFilterService.PassesFilter(item) and 1 or 0
                LootFilterService.ClearFilters()
                return usable .. shown .. verdict(id)
            end
            local flavorWas = Compat.flavor
            local parts = { row(polearm, POLEARM), row(staffD, STAFF), row(maceD, MACE2H) }
            Compat.flavor = "wrath"
            parts[#parts + 1] = "wrath:" .. (Compat.DruidsUsePolearms() and 1 or 0)
            Compat.flavor = flavorWas
            out.druidPolearms = table.concat(parts, ",")
        end

        -- Item level against what is worn: higher counts, equal does not; rings and
        -- trinkets against the lower of the pair; an empty slot is beaten by anything.
        do
            reset()
            as("WARRIOR", 60)
            EQUIPPED[5] = armour(990201, "INVTYPE_CHEST", PLATE, 50)
            local same = armour(990202, "INVTYPE_CHEST", PLATE, 50)
            local better = armour(990203, "INVTYPE_CHEST", PLATE, 51)
            EQUIPPED[11] = armour(990204, "INVTYPE_FINGER", 0, 60)
            EQUIPPED[12] = armour(990205, "INVTYPE_FINGER", 0, 40)
            local midRing = armour(990206, "INVTYPE_FINGER", 0, 50)
            local lowRing = armour(990207, "INVTYPE_FINGER", 0, 39)
            EQUIPPED[13] = armour(990208, "INVTYPE_TRINKET", 0, 60)
            local trinket = armour(990209, "INVTYPE_TRINKET", 0, 10)
            local tooHigh = armour(990210, "INVTYPE_HEAD", PLATE, 70, { minLevel = 61 })
            out.upgradeItemLevel = table.concat({
                verdict(same), verdict(better), verdict(midRing), verdict(lowRing),
                verdict(trinket), verdict(tooHigh),
            }, ",")
        end

        --[[
            Something already worn is never its own upgrade. Hand of Justice at 58
            in one trinket slot and a 40 in the other: the lower of the pair is 40,
            so without the rule Hand of Justice beats it. Likewise a worn ring, a
            worn chest piece, and a wishlist item already marked obtained. A second
            copy-level trinket that is not worn still counts, so the rule is about
            the item, not the level.
        ]]
        do
            reset()
            WishlistService.ClearAll()
            as("WARRIOR", 60)
            EQUIPPED[13] = armour(990220, "INVTYPE_TRINKET", 0, 58)
            EQUIPPED[14] = armour(990221, "INVTYPE_TRINKET", 0, 40)
            EQUIPPED[11] = armour(990222, "INVTYPE_FINGER", 0, 55)
            EQUIPPED[5] = armour(990223, "INVTYPE_CHEST", PLATE, 50)
            local otherTrinket = armour(990224, "INVTYPE_TRINKET", 0, 58)
            local obtained = armour(990225, "INVTYPE_NECK", 0, 50)
            WishlistService.AddItem(obtained, "link", "Item", "Boss", "Somewhere")
            WishlistService.IsOnWishlist(obtained).obtainedDate = 1
            out.upgradeSkipsWorn = table.concat({
                verdict(990220), verdict(990222), verdict(990223), verdict(obtained),
                verdict(otherTrinket),
            }, ",")
            WishlistService.ClearAll()
        end

        -- Weapons: a two-hander must beat both hands it replaces, a one-hander does
        -- not count against a worn two-hander, a dual wielder's one-hander is held
        -- against the weaker hand, and a caster's against the main hand alone.
        do
            reset()
            as("WARRIOR", 60)
            EQUIPPED[16] = weapon(990301, "INVTYPE_2HWEAPON", SWORD2H, 50)
            local oneHand = weapon(990302, "INVTYPE_WEAPON", SWORD1H, 60)
            local twoHand = weapon(990303, "INVTYPE_2HWEAPON", AXE2H, 55)
            local shieldUp = armour(990304, "INVTYPE_SHIELD", SHIELD, 70)
            local v1 = { verdict(oneHand), verdict(twoHand), verdict(shieldUp) }
            EQUIPPED[16] = weapon(990305, "INVTYPE_WEAPON", SWORD1H, 50)
            EQUIPPED[17] = armour(990306, "INVTYPE_SHIELD", SHIELD, 55)
            weapon(990307, "INVTYPE_2HWEAPON", AXE2H, 54)
            weapon(990308, "INVTYPE_2HWEAPON", AXE2H, 56)
            local v2 = { verdict(990307), verdict(990308) }
            EQUIPPED[17] = weapon(990309, "INVTYPE_WEAPON", SWORD1H, 40)
            weapon(990310, "INVTYPE_WEAPON", SWORD1H, 45)
            local v3 = { verdict(990310) }
            as("MAGE", 60)
            EQUIPPED[16] = weapon(990311, "INVTYPE_WEAPON", DAGGER, 50)
            EQUIPPED[17] = armour(990312, "INVTYPE_HOLDABLE", 0, 40)
            weapon(990313, "INVTYPE_WEAPON", DAGGER, 45)
            v3[#v3 + 1] = verdict(990313)
            out.upgradeWeapons = table.concat(v1, ",") .. "|" .. table.concat(v2, ",")
                .. "|" .. table.concat(v3, ",")
        end

        --[[
            A held-in-off-hand item is for casters and healers only, so it never
            fills a Warrior's empty off hand. The ranged slot compares like with
            like: a thrown weapon does not beat a Hunter's bow, a gun does; an empty
            slot takes only what the class uses as its ranged weapon -- a Hunter's
            is a bow, gun or crossbow, never a thrown weapon.
        ]]
        do
            local BOW, GUN, THROWN, CROSSBOW = 2, 3, 16, 18
            reset()
            local holdable = armour(990320, "INVTYPE_HOLDABLE", 0, 40)
            local thrown = weapon(990321, "INVTYPE_THROWN", THROWN, 60)
            local gun = weapon(990322, "INVTYPE_RANGEDRIGHT", GUN, 55)
            local crossbow = weapon(990323, "INVTYPE_RANGEDRIGHT", CROSSBOW, 55)
            local bowUp = weapon(990324, "INVTYPE_RANGED", BOW, 60)
            local wandUp = weapon(990325, "INVTYPE_RANGEDRIGHT", WAND, 60)
            local rows = {}
            as("WARRIOR", 60)
            rows[#rows + 1] = "W:holdable=" .. verdict(holdable) .. ",thrown=" .. verdict(thrown)
            EQUIPPED[18] = weapon(990326, "INVTYPE_THROWN", THROWN, 50)
            rows[#rows + 1] = "Wt:bow=" .. verdict(bowUp) .. ",thrown=" .. verdict(990321)
            EQUIPPED[18] = nil
            as("MAGE", 60)
            rows[#rows + 1] = "M:holdable=" .. verdict(holdable)
            EQUIPPED[18] = weapon(990327, "INVTYPE_RANGEDRIGHT", WAND, 50)
            rows[#rows + 1] = "Mw:wand=" .. verdict(wandUp)
            EQUIPPED[18] = nil
            as("HUNTER", 60)
            rows[#rows + 1] = "H:thrown=" .. verdict(thrown) .. ",xbow=" .. verdict(crossbow)
            EQUIPPED[18] = weapon(990328, "INVTYPE_RANGED", BOW, 50)
            rows[#rows + 1] = "Hb:thrown=" .. verdict(thrown) .. ",gun=" .. verdict(gun)
            out.upgradeOffHandAndRanged = table.concat(rows, " ")
        end

        -- Uncached is skipped, not guessed -- the candidate or what is worn -- and
        -- counts once the data arrives, without anything else having to happen.
        do
            reset()
            as("WARRIOR", 60)
            local notified = 0
            UpgradeService.RegisterChangeListener(function() notified = notified + 1 end)
            local cold = armour(990401, "INVTYPE_HEAD", PLATE, 40, { uncached = true })
            EQUIPPED[3] = armour(990402, "INVTYPE_SHOULDER", PLATE, 20, { uncached = true })
            local shoulders = armour(990403, "INVTYPE_SHOULDER", PLATE, 40)
            local before = { UpgradeService.IsUpgrade(cold) and 1 or 0,
                UpgradeService.IsUpgrade(shoulders) and 1 or 0 }
            ITEMS[990401].uncached = nil
            ITEMS[990402].uncached = nil
            _G.__FireEvent("GET_ITEM_INFO_RECEIVED", 990401, true)
            _G.__FireEvent("ITEM_DATA_LOAD_RESULT", 990402, true)
            _G.__RunTimers()
            local after = { UpgradeService.IsUpgrade(cold) and 1 or 0,
                UpgradeService.IsUpgrade(shoulders) and 1 or 0 }
            out.upgradeUncached = table.concat(before, ",") .. "|" .. table.concat(after, ",")
                .. "|" .. (notified > 0 and 1 or 0)
        end

        --[[
            An answer for one item re-judges that item and keeps every settled
            verdict: the warm item is not looked at again after the cold one's data
            arrives. Changing equipment does re-judge everything. Looks are counted
            at Compat.GetEquipLoc, the first thing a verdict reads.
        ]]
        do
            reset()
            as("WARRIOR", 60)
            local warm = armour(990410, "INVTYPE_HEAD", PLATE, 40)
            local cold = armour(990411, "INVTYPE_LEGS", PLATE, 40, { uncached = true })
            UpgradeService.IsUpgrade(warm)
            UpgradeService.IsUpgrade(cold)
            ITEMS[cold].uncached = nil
            _G.__FireEvent("GET_ITEM_INFO_RECEIVED", cold, true)
            _G.__RunTimers()
            local looks = {}
            local getWas = Compat.GetEquipLoc
            Compat.GetEquipLoc = function(id, ...)
                looks[id] = (looks[id] or 0) + 1
                return getWas(id, ...)
            end
            local w = UpgradeService.IsUpgrade(warm) and 1 or 0
            local c = UpgradeService.IsUpgrade(cold) and 1 or 0
            local afterAnswer = { looks[warm] or 0, (looks[cold] or 0) > 0 and 1 or 0 }
            looks = {}
            _G.__FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, true)
            _G.__RunTimers()
            UpgradeService.IsUpgrade(warm)
            Compat.GetEquipLoc = getWas
            out.upgradeKeepsSettledVerdicts = ("%d,%d|%d,%d|%d"):format(w, c,
                afterAnswer[1], afterAnswer[2], (looks[warm] or 0) > 0 and 1 or 0)
        end

        --[[
            A request the server never answered is given up on, but the item is
            still read when next asked about: the client may have cached it since
            without the answer ever being heard. A candidate and a worn item, both
            given up on, both cached afterwards with no event.
        ]]
        do
            reset()
            UpgradeService.ResetRequests()
            as("WARRIOR", 60)
            local timeWas, now = _G.GetTime, 1000
            _G.GetTime = function() return now end
            local late = armour(990420, "INVTYPE_HEAD", PLATE, 40, { uncached = true })
            EQUIPPED[3] = armour(990422, "INVTYPE_SHOULDER", PLATE, 20, { uncached = true })
            local shoulders = armour(990423, "INVTYPE_SHOULDER", PLATE, 40)
            UpgradeService.IsUpgrade(late)
            UpgradeService.IsUpgrade(shoulders)
            -- Past the timeout; asking about something new is what notices it.
            now = now + 60
            UpgradeService.IsUpgrade(armour(990421, "INVTYPE_LEGS", PLATE, 40, { uncached = true }))
            UpgradeService.Invalidate()
            local before = { UpgradeService.IsUpgrade(late) and 1 or 0,
                UpgradeService.IsUpgrade(shoulders) and 1 or 0 }
            ITEMS[late].uncached = nil
            ITEMS[990422].uncached = nil
            UpgradeService.Invalidate()
            out.upgradeReadsAfterGivingUp = table.concat(before, ",") .. "|"
                .. (UpgradeService.IsUpgrade(late) and 1 or 0) .. ","
                .. (UpgradeService.IsUpgrade(shoulders) and 1 or 0)
            _G.GetTime = timeWas
            UpgradeService.ResetRequests()
        end

        -- An instance's count and its best upgrade, and the loot filter's say.
        local probeInstance = {
            name = "Upgrade Halls",
            { name = "First Boss", loot = { { id = 990501 }, { id = 990502 } } },
            { name = "Second Boss", loot = { { id = 990503 }, { id = 990501 } } },
        }
        do
            reset()
            as("WARRIOR", 60)
            EQUIPPED[1] = armour(990500, "INVTYPE_HEAD", PLATE, 40)
            armour(990501, "INVTYPE_HEAD", PLATE, 45)
            armour(990502, "INVTYPE_HEAD", PLATE, 52)
            armour(990503, "INVTYPE_HEAD", CLOTH, 60)
            local count, sample = UpgradeService.CountForInstance(probeInstance)
            out.upgradeCount = tostring(count) .. ":" .. tostring(sample)
            LootFilterService.SetClassFilter("MAGE")
            UpgradeService.Invalidate()
            out.upgradeHonoursFilter = UpgradeService.CountForInstance(probeInstance)
            LootFilterService.ClearFilters()
            UpgradeService.Invalidate()

            -- Discovery mode: an unmet boss's loot is not counted, and meeting the
            -- boss changes the count with nothing else having to drop the cache.
            DiscoveryService.SetEnabled(true)
            local unmet = UpgradeService.CountForInstance(probeInstance)
            ProgressService.MarkDefeated(probeInstance.name, probeInstance[1])
            local met, metBest = UpgradeService.CountForInstance(probeInstance)
            DiscoveryService.SetEnabled(false)
            out.upgradeFollowsDiscovery = unmet .. "|" .. met .. ":" .. tostring(metBest)
                .. "|" .. UpgradeService.CountForInstance(probeInstance)

            -- /run AGC_DebugUpgrades(): one line per item with its reason, then the total.
            local printWas, printed = _G.print, {}
            _G.print = function(...)
                local parts = {}
                for index = 1, select("#", ...) do parts[#parts + 1] = tostring((select(index, ...))) end
                printed[#printed + 1] = table.concat(parts, " ")
            end
            local instanceWas = AdventureGuideNavigationService.GetInstance()
            AdventureGuideNavigationService.SetInstance(probeInstance)
            local debugOk = pcall(_G.AGC_DebugUpgrades)
            AdventureGuideNavigationService.SetInstance(instanceWas)
            _G.print = printWas
            local joined = table.concat(printed, "\\n")
            out.upgradeDebugHelper = (debugOk and #printed == 4
                and joined:find("item level 52 over 40", 1, true)
                and joined:find("not for this class or level", 1, true)
                and joined:find("2 upgrade", 1, true)) and 1 or 0

            -- No item level anywhere: nothing counts, rather than everything.
            local saved = { C_Item = _G.C_Item, GetItemInfo = _G.GetItemInfo,
                GetDetailedItemLevelInfo = _G.GetDetailedItemLevelInfo }
            _G.C_Item = { GetItemInfoInstant = saved.C_Item.GetItemInfoInstant }
            _G.GetItemInfo, _G.GetDetailedItemLevelInfo = nil, nil
            UpgradeService.Invalidate()
            out.upgradeNoneWithoutApi = UpgradeService.CountForInstance(probeInstance)
            _G.C_Item, _G.GetItemInfo = saved.C_Item, saved.GetItemInfo
            _G.GetDetailedItemLevelInfo = saved.GetDetailedItemLevelInfo
            UpgradeService.Invalidate()
        end

        --[[
            The score. Two in-band dungeons, unvisited, quests handed in, so only
            the new term can separate them; then a wishlist item against an upgrade;
            then a raid far out of band with as many upgrades as count.
        ]]
        do
            reset()
            WishlistService.ClearAll()
            ProgressService.ClearAll()
            as("WARRIOR", 30)
            local first, second, raid
            for _, dungeon in ipairs(InstanceService.GetDungeons()) do
                if #InstanceService.GetEncounters(dungeon) > 0 then
                    if not first then first = dungeon elseif not second then second = dungeon end
                end
            end
            for _, candidate in ipairs(InstanceService.GetRaids()) do
                if not raid and #InstanceService.GetEncounters(candidate) > 0 then raid = candidate end
            end
            local was = {}
            for _, inst in ipairs({ first, second, raid }) do
                was[inst] = { inst.minLevel, inst.levelRange, inst.side }
                for _, quest in ipairs(QuestService.GetQuests(inst.name)) do
                    _G.AGC_TEST_COMPLETED_QUESTS[quest.id] = true
                end
            end
            first.minLevel, first.levelRange, first.side = 1, { 28, 32 }, nil
            second.minLevel, second.levelRange, second.side = 1, { 28, 32 }, nil
            raid.minLevel, raid.levelRange, raid.side = 1, { 55, 60 }, nil
            -- Every item an instance drops, so a test can make some of them upgrades.
            local function lootOf(inst)
                local ids, seen = {}, {}
                for _, encounter in ipairs(InstanceService.GetEncounters(inst)) do
                    local loot = AdventureGuideNavigationService.GetEncounterLoot(encounter, inst.name)
                    for _, key in ipairs({ "loot", "sharedLoot", "rareLoot", "veryRareLoot",
                            "extremelyRareLoot" }) do
                        for _, id in ipairs(loot[key] or {}) do
                            if not seen[id] then seen[id] = true ids[#ids + 1] = id end
                        end
                    end
                end
                return ids
            end
            local function makeUpgrades(inst, n)
                local made = 0
                for _, id in ipairs(lootOf(inst)) do
                    if made >= n then break end
                    armour(id, "INVTYPE_NECK", 0, 30)
                    made = made + 1
                end
                UpgradeService.Invalidate()
                return made
            end
            local function entryFor(inst)
                for index, entry in ipairs(SuggestionService.GetRanked()) do
                    if entry.instance == inst then return entry, index end
                end
                return nil, math.huge
            end

            local firstEntry = entryFor(first)
            out.upgradeNoneByDefault = (firstEntry and firstEntry.upgrades == 0
                and firstEntry.upgradeItem == nil) and 1 or 0
            local made = makeUpgrades(second, 1)
            local secondEntry, secondRank = entryFor(second)
            local _, firstRank = entryFor(first)
            out.upgradeLiftsInBand = (made == 1 and secondRank < firstRank) and 1 or 0
            out.upgradeEntryFields = (secondEntry and secondEntry.upgrades == 1
                and secondEntry.upgradeItem == lootOf(second)[1]
                and secondEntry.kind == "unvisited") and 1 or 0

            -- A level out of band as well, so a tie cannot fall to the name: one
            -- wishlist item must beat one upgrade plus a level of fit.
            first.levelRange = { 31, 36 }
            WishlistService.AddItem(990601, "link", "Item", "Boss", first.name)
            _, firstRank = entryFor(first)
            _, secondRank = entryFor(second)
            out.upgradeWishlistOutweighs = (firstRank < secondRank) and 1 or 0
            WishlistService.ClearAll()
            first.levelRange = { 28, 32 }

            -- A raid far out of band is not even counted -- counting would ask the
            -- server about every item it drops -- so it cannot climb on upgrades.
            reset()
            local raidMade = makeUpgrades(raid, 50)
            local raidEntry, raidRank = entryFor(raid)
            _, firstRank = entryFor(first)
            out.upgradeRaidStaysOutOfBand = (raidMade > 0 and raidEntry
                and raidEntry.upgrades == 0 and firstRank < raidRank) and 1 or 0

            -- Three levels outside the band still counts; four does not.
            reset()
            makeUpgrades(second, 1)
            second.levelRange = { 33, 36 }
            local nearEntry = entryFor(second)
            second.levelRange = { 34, 36 }
            UpgradeService.Invalidate()
            local farEntry = entryFor(second)
            out.upgradeNearBandOnly = tostring(nearEntry and nearEntry.upgrades) .. ","
                .. tostring(farEntry and farEntry.upgrades)

            -- No range at all (Forever's own instances): counted only at the cap.
            second.levelRange = nil
            UpgradeService.Invalidate()
            local unknownLow = entryFor(second)
            as("WARRIOR", Compat.GetMaxPlayerLevel())
            local unknownCap = entryFor(second)
            out.upgradeUnknownRangeAtCapOnly = tostring(unknownLow and unknownLow.upgrades) .. ","
                .. tostring(unknownCap and unknownCap.upgrades)
            as("WARRIOR", 30)
            second.levelRange = { 28, 32 }

            for _, inst in ipairs({ first, second, raid }) do
                inst.minLevel, inst.levelRange, inst.side = was[inst][1], was[inst][2], was[inst][3]
            end
            _G.AGC_TEST_COMPLETED_QUESTS = {}
        end

        --[[
            How many items a first open of the page asks the server about.

            The worst first open there is: every item every instance drops is gear
            anyone can wear (a neck) and none of it is cached, so each item-level
            read is a request. Counted as distinct ids reaching GetItemInfo or the
            item-level calls. The ceiling is UpgradeService's in-flight budget, 20:
            a first GetRanked may ask about at most that many, and only for
            instances in or near the band -- never one far outside it.

            Then the refresh: the server answers each request, but with nothing
            usable (the item stays uncached), which is the case that would redraw
            for ever if an answer could re-trigger the same request. Each round
            answers what was asked and runs the timers as the page would. It must
            settle -- a round with no redraw and nothing new asked -- within one
            round per budget's worth of items, plus two. Then the same with a
            server that never answers at all, where time passing must free the
            budget instead.
        ]]
        do
            reset()
            WishlistService.ClearAll()
            ProgressService.ClearAll()
            local BUDGET = 20
            local looked = {}
            local function counting(fn)
                if not fn then return nil end
                return function(id, ...)
                    if id then looked[tonumber(id) or id] = true end
                    return fn(id, ...)
                end
            end
            local saved = { GetItemInfo = _G.GetItemInfo,
                GetDetailedItemLevelInfo = _G.GetDetailedItemLevelInfo,
                cGetItemInfo = C_Item.GetItemInfo,
                cDetailed = C_Item.GetDetailedItemLevelInfo, GetTime = _G.GetTime }
            _G.GetItemInfo = counting(saved.GetItemInfo)
            _G.GetDetailedItemLevelInfo = counting(saved.GetDetailedItemLevelInfo)
            C_Item.GetItemInfo = counting(saved.cGetItemInfo)
            C_Item.GetDetailedItemLevelInfo = counting(saved.cDetailed)
            setmetatable(ITEMS, { __index = function(_, id)
                if type(id) ~= "number" then return nil end
                return { equipLoc = "INVTYPE_NECK", classID = 4, subclassID = 0,
                    ilvl = 30, minLevel = 1, uncached = true }
            end })

            local function lootIds(inst)
                local ids = {}
                for _, encounter in ipairs(InstanceService.GetEncounters(inst)) do
                    local loot = AdventureGuideNavigationService.GetEncounterLoot(encounter, inst.name)
                    for _, key in ipairs({ "loot", "sharedLoot", "rareLoot", "veryRareLoot",
                            "extremelyRareLoot" }) do
                        for _, id in ipairs(loot[key] or {}) do ids[id] = true end
                    end
                end
                return ids
            end
            -- The instances the rule allows, worked out here rather than asked of the
            -- service: in or within three levels of the band, or no band at the cap.
            local function allowed(level)
                local ids, total = {}, 0
                for _, entry in ipairs(SuggestionService.GetRanked()) do
                    local range, near = entry.instance.levelRange, false
                    if range then
                        near = level >= range[1] - 3 and level <= range[2] + 3
                    else
                        near = level >= Compat.GetMaxPlayerLevel()
                    end
                    if near then
                        for id in pairs(lootIds(entry.instance)) do
                            if not ids[id] then ids[id] = true total = total + 1 end
                        end
                    end
                end
                return ids, total
            end
            local function count(set)
                local n = 0
                for _ in pairs(set) do n = n + 1 end
                return n
            end
            local function firstOpen(class, level)
                as(class, level)
                local allowedIds, candidates = allowed(level)
                -- allowed() ran GetRanked too: forget it and start cold.
                UpgradeService.ResetRequests()
                UpgradeService.Invalidate()
                looked = {}
                SuggestionService.GetRanked()
                local strays = 0
                for id in pairs(looked) do
                    if not allowedIds[id] then strays = strays + 1 end
                end
                return count(looked), strays, candidates
            end

            local lowN, lowStrays, lowCandidates = firstOpen("MAGE", 20)
            local capN, capStrays, capCandidates = firstOpen("WARRIOR", Compat.GetMaxPlayerLevel())
            out.upgradeLookupsLow = (lowN > 0 and lowN <= BUDGET) and 1 or 0
            out.upgradeLookupsCap = (capN > 0 and capN <= BUDGET) and 1 or 0
            out.upgradeLookupsStayInBand = lowStrays + capStrays
            out.upgradeLookupNumbers = ("low %d of %d, cap %d of %d"):format(
                lowN, lowCandidates, capN, capCandidates)

            -- Answers that leave the item unknown: settles, one wave per budget.
            local active, redraws = true, 0
            UpgradeService.RegisterChangeListener(function()
                if active then
                    redraws = redraws + 1
                    SuggestionService.GetRanked()
                end
            end)
            local answered = {}
            local function settle(answer, maxRounds)
                for round = 1, maxRounds do
                    local before, fresh = redraws, 0
                    for id in pairs(looked) do
                        if not answered[id] then
                            answered[id] = true
                            fresh = fresh + 1
                            if answer then
                                _G.__FireEvent("GET_ITEM_INFO_RECEIVED", id, true)
                            end
                        end
                    end
                    if not answer then
                        local now = _G.GetTime() + 60
                        _G.GetTime = function() return now end
                    end
                    _G.__RunTimers()
                    if fresh == 0 and redraws == before then return round end
                end
                return -1
            end
            local maxRounds = math.ceil(capCandidates / BUDGET) + 2
            local rounds = settle(true, maxRounds)
            out.upgradeRefreshSettles = (rounds > 0 and count(looked) == capCandidates) and 1 or 0

            UpgradeService.ResetRequests()
            UpgradeService.Invalidate()
            looked, answered = {}, {}
            SuggestionService.GetRanked()
            rounds = settle(false, maxRounds)
            out.upgradeSilentServerSettles = (rounds > 0 and count(looked) == capCandidates) and 1 or 0
            active = false

            setmetatable(ITEMS, nil)
            _G.GetItemInfo = saved.GetItemInfo
            _G.GetDetailedItemLevelInfo = saved.GetDetailedItemLevelInfo
            C_Item.GetItemInfo = saved.cGetItemInfo
            C_Item.GetDetailedItemLevelInfo = saved.cDetailed
            _G.GetTime = saved.GetTime
            UpgradeService.ResetRequests()
        end

        reset()
        _G.AGC_TEST_CLASS, _G.AGC_TEST_LEVEL = classWas, levelWas
        UpgradeService.Invalidate()
    end

    --[[
        Raid lockouts. The stub's saved list is filled for this block and emptied
        after it. Whether a client has the saved-instance API at all is not known
        for Forever, so every assertion that matters is also run with the three
        functions removed, which must leave the page exactly as it was.
    ]]
    do
        local levelWas = _G.AGC_TEST_LEVEL
        local SAVED = _G.AGC_TEST_SAVED
        local API = { "GetNumSavedInstances", "GetSavedInstanceInfo", "RequestRaidInfo" }
        local apiWas = {}
        for _, name in ipairs(API) do apiWas[name] = _G[name] end
        local function withoutApi(fn)
            for _, name in ipairs(API) do _G[name] = nil end
            local ok, a, b = pcall(fn)
            for _, name in ipairs(API) do _G[name] = apiWas[name] end
            if not ok then return "error: " .. tostring(a) end
            return a, b
        end
        local function save(list)
            for key in pairs(SAVED) do SAVED[key] = nil end
            for index, entry in ipairs(list or {}) do SAVED[index] = entry end
        end

        -- Compat: the list as the client gives it, extended counting as saved; nil
        -- without the API.
        save({ { name = "Molten Core", locked = true, resetsIn = 3600, isRaid = true },
            { name = "Zul'Gurub", extended = true, resetsIn = 60, isRaid = true },
            { name = "Shadow Labyrinth", locked = true, resetsIn = 5, isRaid = false } })
        local parts = {}
        for _, entry in ipairs(Compat.GetSavedInstances() or {}) do
            parts[#parts + 1] = ("%s:%s:%d:%s"):format(entry.name, tostring(entry.locked),
                entry.resetsIn, tostring(entry.isRaid))
        end
        out.lockoutCompat = table.concat(parts, ",") .. "|"
            .. tostring(withoutApi(Compat.GetSavedInstances))

        --[[
            Before the server has answered a request this session, nothing is
            known: the API is there and its list is empty or stale, so "not saved"
            would be a guess. No status, no saved field on the ranking, no lockout
            card, until UPDATE_INSTANCE_INFO arrives after RequestRaidInfo (sent at
            PLAYER_ENTERING_WORLD, which an earlier block fired). The answer tells
            the listeners once.
        ]]
        do
            local cap = Compat.GetMaxPlayerLevel()
            _G.AGC_TEST_LEVEL = cap
            WishlistService.ClearAll()
            local raid
            for _, candidate in ipairs(InstanceService.GetRaids()) do
                if not raid and #InstanceService.GetEncounters(candidate) > 0
                        and (not candidate.minLevel or candidate.minLevel <= cap)
                        and not candidate.side then
                    raid = candidate
                end
            end
            WishlistService.AddItem(990702, "link", "Item", "Boss", raid.name)
            local function raidEntry()
                for _, entry in ipairs(SuggestionService.GetRanked()) do
                    if entry.instance == raid then return entry end
                end
            end
            local notified = 0
            LockoutService.RegisterChangeListener(function() notified = notified + 1 end)
            save({})
            local card = SuggestionService.GetCompanion(SuggestionService.GetRanked())
            local entry = raidEntry()
            local before = (LockoutService.Get(raid.name) == nil
                and LockoutService.IsAvailable() == false
                and entry and entry.saved == nil
                and card and card.kind ~= "lockout") and 1 or 0
            _G.__FireEvent("UPDATE_INSTANCE_INFO")
            local lockout = LockoutService.Get(raid.name)
            card = SuggestionService.GetCompanion(SuggestionService.GetRanked())
            local after = (lockout and lockout.saved == false
                and LockoutService.IsAvailable() == true
                and card and card.kind == "lockout") and 1 or 0
            out.lockoutUnknownUntilAnswered = before .. "," .. after .. "," .. notified
            WishlistService.ClearAll()
            _G.AGC_TEST_LEVEL = levelWas
        end

        --[[
            The client's names against ours: case-insensitive, plus the aliases where
            they differ. A dungeon lockout (a TBC heroic) and an expired one are not
            a saved raid; a name that matches nothing is simply not saved.
        ]]
        save({ { name = "Ahn'Qiraj Temple", locked = true, resetsIn = 100, isRaid = true },
            { name = "MOLTEN CORE", locked = true, resetsIn = 200, isRaid = true },
            { name = "Tempest Keep", locked = true, isRaid = true },
            { name = "Hyjal Summit", locked = true, isRaid = true },
            { name = "Sunken Temple", locked = true, isRaid = true },
            { name = "Naxxramas", locked = false, isRaid = true },
            { name = "Zul'Gurub", locked = true, isRaid = false },
            { name = "Nowhere Keep", locked = true, isRaid = true } })
        parts = {}
        for _, name in ipairs({ "Temple of Ahn'Qiraj", "Molten Core", "The Eye",
                "The Battle for Mount Hyjal", "Hyjal Summit", "The Temple of Atal'hakkar",
                "Naxxramas", "Zul'Gurub", "Blackwing Lair" }) do
            local lockout = LockoutService.Get(name)
            parts[#parts + 1] = lockout and (lockout.saved and "1" or "0") or "nil"
        end
        out.lockoutNames = table.concat(parts, ",")
        local aq = LockoutService.Get("Temple of Ahn'Qiraj")
        out.lockoutResetsIn = aq and aq.resetsIn
        out.lockoutAbsentIsNil = withoutApi(function()
            return (LockoutService.Get("Molten Core") == nil
                and LockoutService.IsAvailable() == false) and 1 or 0
        end)

        -- Two raids that fit equally at the cap, so only a lockout can part them.
        local cap = Compat.GetMaxPlayerLevel()
        _G.AGC_TEST_LEVEL = cap
        WishlistService.ClearAll()
        ProgressService.ClearAll()
        UpgradeService.Invalidate()
        local a, b
        for _, raid in ipairs(InstanceService.GetRaids()) do
            if #InstanceService.GetEncounters(raid) > 0 then
                if not a then a = raid elseif not b then b = raid end
            end
        end
        local was = {}
        for _, inst in ipairs({ a, b }) do
            was[inst] = { inst.minLevel, inst.levelRange, inst.side }
            inst.minLevel, inst.levelRange, inst.side = 1, { cap, cap }, nil
            for _, quest in ipairs(QuestService.GetQuests(inst.name)) do
                _G.AGC_TEST_COMPLETED_QUESTS[quest.id] = true
            end
        end
        local function entryFor(inst)
            for index, entry in ipairs(SuggestionService.GetRanked()) do
                if entry.instance == inst then return entry, index end
            end
            return nil, math.huge
        end
        local function order()
            local names = {}
            for _, entry in ipairs(SuggestionService.GetRanked()) do
                names[#names + 1] = entry.name
            end
            return table.concat(names, "|")
        end
        local function companion()
            return SuggestionService.GetCompanion(SuggestionService.GetRanked())
        end

        -- Saved to nothing ranks as before lockouts existed; so does no API, whose
        -- entries carry no saved field at all.
        save({})
        local emptyOrder = order()
        local entryA = entryFor(a)
        local absentOrder, absentSaved = withoutApi(function()
            local entry = entryFor(a)
            return order(), entry and entry.saved
        end)
        out.lockoutAbsentLeavesRanking = (entryA and entryA.saved == false
            and absentOrder == emptyOrder and absentSaved == nil) and 1 or 0

        -- Saved: flagged, carries its reset, and drops below the raid it tied with.
        local _, rankA = entryFor(a)
        local _, rankB = entryFor(b)
        local first, second = a, b
        if rankB < rankA then first, second = b, a end
        save({ { name = first.name, locked = true, resetsIn = 2 * 86400 + 5, isRaid = true } })
        local savedEntry, savedRank = entryFor(first)
        local _, otherRank = entryFor(second)
        out.lockoutSavedPenalty = (savedEntry and savedEntry.saved == true
            and savedEntry.resetsIn == 2 * 86400 + 5 and savedRank > otherRank) and 1 or 0

        --[[
            Saved with bosses still up this lockout: there is something to go back
            for, so no penalty, and the entry says how many are left. Cleared, or
            a client that does not report progress, keeps the penalty. Progress is
            GetSavedInstanceInfo's 11th and 12th returns.
        ]]
        local function bossesLeft(numEncounters, progress)
            save({ { name = first.name, locked = true, resetsIn = 100, isRaid = true,
                numEncounters = numEncounters, progress = progress } })
            local lockout = LockoutService.Get(first.name)
            local entry, rank = entryFor(first)
            local _, other = entryFor(second)
            return tostring(lockout and lockout.bossesLeft) .. ":"
                .. tostring(entry and entry.bossesLeft) .. ":"
                .. (rank > other and "sunk" or "kept")
        end
        out.lockoutBossesLeft = table.concat({ bossesLeft(10, 4), bossesLeft(10, 10),
            bossesLeft(nil, nil) }, ",")

        --[[
            The right-hand card at the cap: the best raid not saved that has a reason
            to go. Saved to it, no reason, no API, or below the cap: no lockout card,
            and the page falls back to what it showed before.
        ]]
        save({})
        WishlistService.AddItem(990701, "link", "Item", "Boss", second.name)
        local card = companion()
        parts = { (card and card.kind == "lockout" and card.instance == second
            and card.wanted == 1 and card.saved == false) and "lockout"
            or ("got " .. tostring(card and card.kind)) }
        save({ { name = second.name, locked = true, resetsIn = 10, isRaid = true } })
        card = companion()
        parts[2] = (card and card.kind ~= "lockout") and "fallback" or "lockout"
        save({})
        WishlistService.ClearAll()
        card = companion()
        parts[3] = (card and card.kind ~= "lockout") and "fallback" or "lockout"
        WishlistService.AddItem(990701, "link", "Item", "Boss", second.name)
        card = withoutApi(companion)
        parts[4] = (type(card) == "table" and card.kind ~= "lockout") and "fallback" or "lockout"
        _G.AGC_TEST_LEVEL = cap - 5
        card = companion()
        parts[5] = (card and card.kind ~= "lockout") and "levelling" or "lockout"
        out.lockoutCompanion = table.concat(parts, ",")
        _G.AGC_TEST_LEVEL = cap

        -- Ranking never asks the server; Request does; the answer tells listeners.
        local before = _G.AGC_TEST_RAID_INFO_REQUESTS
        companion()
        local byRanking = _G.AGC_TEST_RAID_INFO_REQUESTS - before
        LockoutService.Request()
        local byRequest = _G.AGC_TEST_RAID_INFO_REQUESTS - before - byRanking
        local notified = 0
        LockoutService.RegisterChangeListener(function() notified = notified + 1 end)
        _G.__FireEvent("UPDATE_INSTANCE_INFO")
        local absentRequest = withoutApi(function() LockoutService.Request() return "ok" end)
        out.lockoutRefresh = byRanking .. "," .. byRequest .. "," .. notified .. "," .. absentRequest

        for _, inst in ipairs({ a, b }) do
            inst.minLevel, inst.levelRange, inst.side = was[inst][1], was[inst][2], was[inst][3]
        end
        _G.AGC_TEST_COMPLETED_QUESTS = {}
        WishlistService.ClearAll()
        save({})
        _G.AGC_TEST_LEVEL = levelWas
    end

    --[[
        Profession stations. The stub's skills are filled for this block and emptied
        after it. The Classic line answers through the skill-line API and Forever
        through GetProfessions, and each path is also driven alone and with neither.
    ]]
    do
        local levelWas = _G.AGC_TEST_LEVEL
        local SKILLS = _G.AGC_TEST_SKILLS
        local API = { "GetNumSkillLines", "GetSkillLineInfo", "GetProfessions", "GetProfessionInfo" }
        local apiWas = {}
        for _, name in ipairs(API) do apiWas[name] = _G[name] end
        local function restoreApi()
            for _, name in ipairs(API) do _G[name] = apiWas[name] end
        end
        local function skills(list)
            for key in pairs(SKILLS) do SKILLS[key] = nil end
            for index, row in ipairs(list or {}) do SKILLS[index] = row end
        end
        local function render(map)
            local names = {}
            for name, rank in pairs(map or {}) do names[#names + 1] = name .. "=" .. rank end
            table.sort(names)
            return table.concat(names, ",")
        end

        -- Compat.GetProfessions through each API alone, then neither: {} not nil.
        skills({ { name = "Professions", header = true },
            { name = "Mining", rank = 250, max = 300 },
            { name = "Alchemy", rank = 300, max = 300 } })
        local fakes = {}
        do
            local rows = SKILLS
            fakes.GetNumSkillLines = function() return #rows end
            fakes.GetSkillLineInfo = function(index)
                local row = rows[index]
                if not row then return nil end
                return row.name, row.header == true, true, row.rank or 0, 0, 0, row.max or 0
            end
            fakes.GetProfessions = function() return 2, nil, nil, nil, 3 end
            fakes.GetProfessionInfo = function(index)
                local row = rows[index]
                if not row then return nil end
                return row.name, 1, row.rank, row.max
            end
        end
        local function only(names)
            for _, name in ipairs(API) do _G[name] = nil end
            for _, name in ipairs(names) do _G[name] = fakes[name] end
        end
        only({ "GetNumSkillLines", "GetSkillLineInfo" })
        local viaSkills = render(Compat.GetProfessions())
        only({ "GetProfessions", "GetProfessionInfo" })
        local viaProfessions = render(Compat.GetProfessions())
        only({})
        local none = Compat.GetProfessions()
        restoreApi()
        out.professionCompat = viaSkills .. "|" .. viaProfessions .. "|"
            .. (type(none) == "table" and next(none) == nil and "empty" or tostring(none))
            .. "|" .. render(Compat.GetProfessions())

        --[[
            A collapsed header in the skill pane hides its lines from the skill-line
            API. They are read all the same -- the header opened, read and closed
            again, so the pane is left as the player had it -- and not on every
            call: a second read straight after reuses the first, a later one opens
            the headers again. A read made from inside the opening does not open
            anything itself. Without the expand call only the visible lines are
            read, and where GetProfessions answers nothing is opened at all.
        ]]
        do
            skills({ { name = "Class Skills", header = true },
                { name = "Defense", rank = 300 },
                { name = "Professions", header = true },
                { name = "Mining", rank = 250 },
                { name = "Alchemy", rank = 300 },
                { name = "Secondary Skills", header = true },
                { name = "Cooking", rank = 10 },
                { name = "Weapon Skills", header = true },
                { name = "Swords", rank = 1 } })
            local collapsed = { ["Professions"] = true, ["Secondary Skills"] = true }
            local expands, collapses, nested = 0, 0, false
            local function visible()
                local rows, hidden = {}, false
                for _, row in ipairs(SKILLS) do
                    if row.header then
                        hidden = collapsed[row.name] == true
                        rows[#rows + 1] = row
                    elseif not hidden then
                        rows[#rows + 1] = row
                    end
                end
                return rows
            end
            local function closed()
                local names = {}
                for name in pairs(collapsed) do names[#names + 1] = name end
                table.sort(names)
                return table.concat(names, "+")
            end
            local timeWas, now = _G.GetTime, 5000
            local headerApiWas = { _G.ExpandSkillHeader, _G.CollapseSkillHeader }
            _G.GetTime = function() return now end
            only({})
            _G.GetNumSkillLines = function() return #visible() end
            _G.GetSkillLineInfo = function(index)
                local row = visible()[index]
                if not row then return nil end
                return row.name, row.header == true, not collapsed[row.name],
                    row.rank or 0, 0, 0, row.max or 0
            end
            local function expand(index)
                local row = visible()[index]
                if row and row.header and collapsed[row.name] then
                    collapsed[row.name] = nil
                    expands = expands + 1
                    if nested then Compat.GetProfessions() end
                end
            end
            _G.ExpandSkillHeader = expand
            _G.CollapseSkillHeader = function(index)
                local row = visible()[index]
                if row and row.header and not collapsed[row.name] then
                    collapsed[row.name] = true
                    collapses = collapses + 1
                end
            end

            local parts = {}
            parts[#parts + 1] = render(Compat.GetProfessions())
            parts[#parts + 1] = closed()
            parts[#parts + 1] = expands .. "," .. collapses
            parts[#parts + 1] = render(Compat.GetProfessions()) == parts[1]
                and tostring(expands) or "differs"
            now = now + 60
            nested = true
            Compat.GetProfessions()
            nested = false
            parts[#parts + 1] = expands .. "," .. collapses .. "," .. closed()
            now = now + 60
            _G.ExpandSkillHeader = nil
            parts[#parts + 1] = render(Compat.GetProfessions())
            _G.ExpandSkillHeader = expand
            _G.GetProfessions = function() return 4, nil, nil, nil, nil end
            _G.GetProfessionInfo = function(index)
                local row = SKILLS[index]
                return row.name, 1, row.rank, row.max
            end
            now = now + 60
            parts[#parts + 1] = render(Compat.GetProfessions()) .. ":" .. expands
            out.professionCollapsed = table.concat(parts, "|")

            _G.GetTime = timeWas
            _G.ExpandSkillHeader, _G.CollapseSkillHeader = headerApiWas[1], headerApiWas[2]
            restoreApi()
        end

        -- Every station names an instance the addon has.
        local unresolved = {}
        for _, station in ipairs(ProfessionService.GetStations()) do
            if not InstanceService.GetInstanceByName(station.instance) then
                unresolved[#unresolved + 1] = station.instance
            end
        end
        out.professionStationsResolve = table.concat(unresolved, ",")

        --[[
            Thresholds and tags. Below the threshold, at it, a lower-case name from
            the client, no professions, and no API. The Scholomance lab is tagged
            "classic", so TBC has no station there.
        ]]
        local brd = InstanceService.FindClientInstance("Blackrock Depths")
        local scholo = InstanceService.FindClientInstance("Scholomance")
        local function at(instance)
            if not instance then return "absent" end
            local names = {}
            for _, station in ipairs(ProfessionService.StationsFor(instance)) do
                names[#names + 1] = station.profession
            end
            return #names > 0 and table.concat(names, "+") or "none"
        end
        local verdicts = {}
        skills({ { name = "Mining", rank = 229 }, { name = "Blacksmithing", rank = 264 } })
        verdicts[#verdicts + 1] = at(brd)
        skills({ { name = "Mining", rank = 230 }, { name = "Blacksmithing", rank = 265 } })
        verdicts[#verdicts + 1] = at(brd)
        skills({ { name = "mining", rank = 300 } })
        verdicts[#verdicts + 1] = at(brd)
        skills({ { name = "Alchemy", rank = 300 } })
        verdicts[#verdicts + 1] = at(scholo)
        skills({})
        verdicts[#verdicts + 1] = at(brd)
        skills({ { name = "Mining", rank = 300 } })
        only({})
        verdicts[#verdicts + 1] = at(brd) .. ":" .. tostring(ProfessionService.BestStation())
        restoreApi()
        out.professionStations = table.concat(verdicts, ",")

        -- The dungeon's card carries the station; the ranking does not move for it.
        local function order()
            local names = {}
            for _, entry in ipairs(SuggestionService.GetRanked()) do
                names[#names + 1] = entry.name
            end
            return table.concat(names, "|")
        end
        local function entryFor(name)
            for _, entry in ipairs(SuggestionService.GetRanked()) do
                if entry.name == name then return entry end
            end
        end
        local cap = Compat.GetMaxPlayerLevel()
        _G.AGC_TEST_LEVEL = cap
        WishlistService.ClearAll()
        ProgressService.ClearAll()
        skills({})
        local plainOrder = order()
        skills({ { name = "Mining", rank = 230 } })
        local brdEntry = brd and entryFor(brd.name)
        out.professionEntry = brd and ((brdEntry and #brdEntry.stations == 1
            and brdEntry.stations[1].profession == "Mining"
            and order() == plainOrder) and 1 or 0) or -1

        -- One GetRanked reads the skill list once, not once per instance: the
        -- most calls any one skill API gets (whichever this client has).
        do
            local calls = {}
            for _, name in ipairs({ "GetNumSkillLines", "GetProfessions" }) do
                local fn = _G[name]
                if fn then
                    calls[name] = 0
                    _G[name] = function(...)
                        calls[name] = calls[name] + 1
                        return fn(...)
                    end
                end
            end
            SuggestionService.GetRanked()
            restoreApi()
            local most = 0
            for _, n in pairs(calls) do most = math.max(most, n) end
            out.professionReadsPerRanking = most
        end

        --[[
            The right-hand card at the cap: the lockout card first, then the station
            card, then the raid as before. Below the cap, none of the new cards.
        ]]
        local function companion()
            return SuggestionService.GetCompanion(SuggestionService.GetRanked())
        end
        local card = companion()
        local parts = { (card and card.kind == "station" and brd and card.instance == brd
            and card.station and card.station.profession == "Mining") and "station"
            or ("got " .. tostring(card and card.kind)) }
        local raid
        for _, candidate in ipairs(InstanceService.GetRaids()) do
            if not raid and #InstanceService.GetEncounters(candidate) > 0
                    and (not candidate.minLevel or candidate.minLevel <= cap)
                    and not candidate.side then
                raid = candidate
            end
        end
        WishlistService.AddItem(990801, "link", "Item", "Boss", raid.name)
        card = companion()
        parts[2] = card and card.kind or "nil"
        WishlistService.ClearAll()
        _G.AGC_TEST_LEVEL = cap - 5
        card = companion()
        parts[3] = (card and card.kind ~= "station") and "levelling" or "station"
        _G.AGC_TEST_LEVEL = cap
        skills({})
        card = companion()
        parts[4] = (card and card.kind ~= "station") and "fallback" or "station"
        out.professionCompanion = table.concat(parts, ",")

        skills({})
        restoreApi()
        _G.AGC_TEST_LEVEL = levelWas
    end

    --[[
        What a card says, within what its pane can hold. The small panes fit three
        lines of body text above the button and the big one five above its reward
        ring; a sentence too long for the pane's width counts as two. The worst
        cases are built by hand, every reason present at once, and both the lines
        kept and the lines they cost are asserted, so a reworded sentence that
        starts wrapping fails here rather than in game.
    ]]
    do
        local stationBy = {}
        for _, station in ipairs(ProfessionService.GetStations()) do
            stationBy[station.profession] = station
        end
        local anvil, forge = stationBy.Blacksmithing, stationBy.Mining
        local function said(entry, size)
            local lines, used = SuggestionService.Describe(entry, size)
            return table.concat(lines, "|") .. " [" .. used .. "/"
                .. SuggestionService.TEXT_BUDGETS[size].lines .. "]"
        end

        -- The lockout card with a wishlist item and upgrades: the raid's level
        -- range is the reason that gives way.
        out.describeLockoutSmall = said({ kind = "lockout", saved = false, wanted = 2,
            upgrades = 3, quests = 0, stations = {}, levelRange = { 60, 60 },
            defeated = 0, total = 10 }, "small")

        -- The station card for a miner-blacksmith in Blackrock Depths, with every
        -- other reason that dungeon can have: the anvil leads, then the wishlist,
        -- then upgrades; quests, the forge and the level range give way.
        out.describeStationSmall = said({ kind = "station", station = anvil,
            stations = { anvil, forge }, wanted = 1, upgrades = 2, quests = 12,
            levelRange = { 52, 60 }, defeated = 3, total = 20 }, "small")
        out.describeStationNoWishlist = said({ kind = "station", station = anvil,
            stations = { anvil, forge }, wanted = 0, upgrades = 0, quests = 0,
            levelRange = { 52, 60 }, defeated = 3, total = 20 }, "small")

        -- The big pane with every reason at once, a named quest long enough to wrap
        -- among them.
        out.describeLargeEverything = said({ kind = "wishlist", wanted = 3, saved = true,
            bossesLeft = 2, resetsIn = 3 * 86400, upgrades = 4, quests = 1,
            questName = "The Rise of the Machines", stations = { anvil, forge },
            levelRange = { 52, 60 }, defeated = 2, total = 10 }, "large")

        -- An ordinary card keeps its level line, and a saved, cleared raid its reset.
        out.describePartialSmall = said({ kind = "partial", wanted = 0, upgrades = 0,
            quests = 0, stations = {}, levelRange = { 52, 60 }, defeated = 3,
            total = 5 }, "small")
        out.describeSavedCleared = said({ kind = "cleared", saved = true, resetsIn = 86400 + 5,
            bossesLeft = 0, wanted = 0, upgrades = 1, quests = 0, stations = {},
            levelRange = { 60, 60 }, defeated = 10, total = 10 }, "small")
    end

    --[[
        The right-hand carousel: every reminder that applies, best first, where the
        first is what the single card used to show. Written as kinds, with "raid" for
        an instance card that is a raid and "dungeon" for any other instance card, so
        the expectation does not name each client's instances. Driven levelling and
        at the cap, with a wishlist raid and professions, and with each API removed.
    ]]
    do
        local levelWas = _G.AGC_TEST_LEVEL
        local savedWas = _G.AGC_TEST_SAVED
        local SKILLS = _G.AGC_TEST_SKILLS
        local cap = Compat.GetMaxPlayerLevel()
        local raidNames = {}
        for _, raid in ipairs(InstanceService.GetRaids()) do raidNames[raid.name] = true end
        local SPECIAL = { locked = true, lockout = true, station = true, enchant = true }
        local function skills(list)
            for key in pairs(SKILLS) do SKILLS[key] = nil end
            for index, row in ipairs(list or {}) do SKILLS[index] = row end
        end
        local problems = {}
        local function kinds(label)
            local ranked = SuggestionService.GetRanked()
            local reminders = SuggestionService.GetReminders(ranked)
            -- One card per instance, whatever its kind; the enchant card has none.
            local seen, parts = {}, {}
            for _, entry in ipairs(reminders) do
                local key = tostring(entry.name or entry.kind)
                if seen[key] then problems[#problems + 1] = label .. ":dup " .. key end
                seen[key] = true
                if SPECIAL[entry.kind] then
                    parts[#parts + 1] = entry.kind
                else
                    parts[#parts + 1] = raidNames[entry.name] and "raid" or "dungeon"
                end
            end
            return table.concat(parts, "+"), reminders
        end
        local raid
        for _, candidate in ipairs(InstanceService.GetRaids()) do
            if not raid and #InstanceService.GetEncounters(candidate) > 0
                    and (not candidate.minLevel or candidate.minLevel <= cap)
                    and not candidate.side then
                raid = candidate
            end
        end
        local CRAFTER = { { name = "Mining", rank = 230 }, { name = "Blacksmithing", rank = 275 },
            { name = "Alchemy", rank = 300 } }
        WishlistService.ClearAll()
        ProgressService.ClearAll()
        _G.AGC_TEST_SAVED = {}

        local results = {}
        _G.AGC_TEST_LEVEL = cap - 5
        skills({})
        results[#results + 1] = kinds("levelling")
        skills(CRAFTER)
        results[#results + 1] = kinds("levellingCrafter")
        _G.AGC_TEST_LEVEL = cap
        skills({})
        results[#results + 1] = kinds("cap")
        skills(CRAFTER)
        WishlistService.AddItem(990802, "link", "Item", "Boss", raid.name)
        local all, list = kinds("capEverything")
        results[#results + 1] = all
        -- One card per dungeon with a usable station: Blackrock Depths has two.
        local stationCards = {}
        for _, entry in ipairs(list) do
            if entry.kind == "station" then
                stationCards[#stationCards + 1] = entry.name .. "=" .. entry.station.profession
            end
        end
        out.remindersStationCards = table.concat(stationCards, ",")

        -- Each API taken away in turn: its card goes, the rest stay.
        local savedApi = { _G.GetNumSavedInstances, _G.GetSavedInstanceInfo }
        _G.GetNumSavedInstances, _G.GetSavedInstanceInfo = nil, nil
        results[#results + 1] = kinds("noLockoutApi")
        _G.GetNumSavedInstances, _G.GetSavedInstanceInfo = savedApi[1], savedApi[2]
        local skillApi = { _G.GetNumSkillLines, _G.GetSkillLineInfo, _G.GetProfessions,
            _G.GetProfessionInfo }
        _G.GetNumSkillLines, _G.GetSkillLineInfo, _G.GetProfessions, _G.GetProfessionInfo =
            nil, nil, nil, nil
        results[#results + 1] = kinds("noProfessionApi")
        _G.GetNumSkillLines, _G.GetSkillLineInfo, _G.GetProfessions, _G.GetProfessionInfo =
            skillApi[1], skillApi[2], skillApi[3], skillApi[4]
        -- Saved to the wishlist raid: no lockout card, and that raid is not offered again.
        _G.AGC_TEST_SAVED = { { name = raid.name, locked = true, resetsIn = 10, isRaid = true } }
        results[#results + 1] = kinds("savedRaid")
        out.reminders = table.concat(results, ",")
        out.remindersProblems = table.concat(problems, ";")

        --[[
            What the carousel opens on, as kind:instance: levelling and at the cap,
            each with the server's lockout answer and with no saved-instance API. No
            professions, and the wishlist raid from above still wanted.
        ]]
        _G.AGC_TEST_SAVED = {}
        skills({})
        local function firstCard()
            local card = SuggestionService.GetCompanion(SuggestionService.GetRanked())
            return card and (tostring(card.kind) .. ":" .. tostring(card.name)) or "none"
        end
        local function noLockouts()
            _G.GetNumSavedInstances, _G.GetSavedInstanceInfo = nil, nil
            local said = firstCard()
            _G.GetNumSavedInstances, _G.GetSavedInstanceInfo = savedApi[1], savedApi[2]
            return said
        end
        local firsts = {}
        _G.AGC_TEST_LEVEL = cap - 5
        firsts[#firsts + 1] = firstCard()
        firsts[#firsts + 1] = noLockouts()
        _G.AGC_TEST_LEVEL = cap
        firsts[#firsts + 1] = firstCard()
        firsts[#firsts + 1] = noLockouts()
        out.remindersFirst = table.concat(firsts, "|")

        WishlistService.ClearAll()
        skills({})
        _G.AGC_TEST_SAVED = savedWas
        _G.AGC_TEST_LEVEL = levelWas
    end

    --[[
        Where the carousel stands after a refresh or an arrow. Once the reader has
        stepped it: on the card it was showing if that card is still there, wherever
        it moved to; otherwise at the same number, clamped to the list. Before any
        step: the first card, whatever was showing, so a better reminder arriving
        later is what the reader sees. Session-only state lives in ui/Suggest.lua;
        the decision is here so it can be asserted.
    ]]
    do
        local function card(kind, name) return { kind = kind, name = name } end
        local a, b, c = card("locked", "A"), card("station", "B"), card("lockout", "C")
        local key = SuggestionService.ReminderKey
        local at = SuggestionService.ReminderPosition
        out.reminderPosition = table.concat({
            at({ a, b, c }, 2, key(b), true),  -- unchanged list: stays
            at({ c, b, a }, 2, key(a), true),  -- reordered: follows its card
            at({ b, c }, 2, key(b), true),     -- shrank ahead of it: follows
            at({ a, c }, 3, key(card("station", "X")), true), -- its card gone: clamped
            at({ a }, 3, nil, true),           -- shrank under it: clamped
            at({}, 2, key(a), true),           -- nothing left
            at({ a, b, c }, nil, nil, true),   -- first draw
            at({ a, b, c }, 0, nil, true),     -- stepped before the first
            at({ a, b, c }, 4, nil, true),     -- stepped past the last
            tostring(key(card("enchant", nil))),
            at({ c, a, b }, 2, key(a), false), -- never stepped: a lockout arrived first
            at({ a, b, c }, 3, key(c), nil),   -- never stepped: first, not the last shown
            at({}, 2, key(a), false),          -- never stepped, nothing to show
        }, ",")
    end

    --[[
        One card per instance in the carousel: where two kinds name the same place,
        the more specific stays where it stands -- lockout, then station, then the
        unlock, then a plain instance card. The enchant card names no instance.
    ]]
    do
        local function card(kind, name) return { kind = kind, name = name } end
        local function shown(cards)
            local parts = {}
            for _, entry in ipairs(SuggestionService.OneCardPerInstance(cards)) do
                parts[#parts + 1] = entry.kind .. ":" .. tostring(entry.name or "")
            end
            return table.concat(parts, "+")
        end
        out.remindersOnePerInstance = table.concat({
            shown({ card("partial", "BRD"), card("station", "BRD"), card("station", "Scholo"),
                card("enchant", nil) }),
            shown({ card("lockout", "MC"), card("station", "BRD"), card("locked", "BRD"),
                card("wishlist", "MC") }),
            shown({ card("unvisited", "A"), card("locked", "A") }),
            shown({ card("station", "A"), card("station", "A") }),
        }, ",")
    end

    --[[
        The page's redraw requests: one redraw per burst, after a short wait, and
        none while the page is not visible -- an equipment-set swap fires once per
        slot, and two services both hear it. The stub queues timers until run.
    ]]
    do
        for _ = 1, 10 do
            if _G.__RunTimers() == 0 then break end
        end
        local visible, drawn = true, 0
        local request = SuggestionService.CoalescedRequest(function() return visible end,
            function() drawn = drawn + 1 end)
        local parts = {}
        for _ = 1, 12 do request() end
        parts[#parts + 1] = _G.__RunTimers() .. ":" .. drawn
        visible = false
        request()
        parts[#parts + 1] = _G.__RunTimers() .. ":" .. drawn
        visible = true
        request()
        visible = false
        parts[#parts + 1] = _G.__RunTimers() .. ":" .. drawn
        visible = true
        request()
        parts[#parts + 1] = _G.__RunTimers() .. ":" .. drawn
        out.suggestCoalesce = table.concat(parts, ",")
    end

    --[[
        Missing enchants. The stub writes the enchant into the equipped item's link
        (AGC_TEST_ENCHANTS), with empty fields on Forever and zeros on the Classic
        line for a bare item, so each spelling is read on some client. Legs and rings
        count on TBC only, rings only with Enchanting 360; head and shoulders never
        (reputation enchants on TBC, librams elsewhere); the ranged slot never; a
        held-in-off-hand item never; a two-hander once.
    ]]
    do
        local levelWas = _G.AGC_TEST_LEVEL
        local SKILLS = _G.AGC_TEST_SKILLS
        local ITEMS, EQUIPPED, ENCHANTS = _G.AGC_TEST_ITEMS, _G.AGC_TEST_EQUIPPED,
            _G.AGC_TEST_ENCHANTS
        local cap = Compat.GetMaxPlayerLevel()
        local function skills(list)
            for key in pairs(SKILLS) do SKILLS[key] = nil end
            for index, row in ipairs(list or {}) do SKILLS[index] = row end
        end
        local function wear(slot, itemID, item, enchant)
            ITEMS[itemID] = item
            EQUIPPED[slot] = itemID
            ENCHANTS[slot] = enchant
        end
        local function clear()
            for key in pairs(EQUIPPED) do EQUIPPED[key] = nil end
            for key in pairs(ENCHANTS) do ENCHANTS[key] = nil end
        end
        local function missing()
            local names = {}
            for _, row in ipairs(EnchantService.Missing()) do
                names[#names + 1] = row.slotName
                if type(row.slot) ~= "number" or type(row.itemLink) ~= "string" then
                    names[#names + 1] = "badrow"
                end
            end
            return #names > 0 and table.concat(names, "+") or "none"
        end
        local equippedWas = {}
        for key, value in pairs(EQUIPPED) do equippedWas[key] = value end
        clear()

        local ARMOR, WEAPON = 4, 2
        _G.AGC_TEST_LEVEL = cap
        skills({})
        wear(15, 990901, { ilvl = 60, equipLoc = "INVTYPE_CLOAK", classID = ARMOR, subclassID = 1 })
        wear(9, 990902, { ilvl = 60, equipLoc = "INVTYPE_WRIST", classID = ARMOR, subclassID = 4 }, 1883)
        wear(5, 990903, { ilvl = 60, equipLoc = "INVTYPE_CHEST", classID = ARMOR, subclassID = 4 })
        wear(16, 990904, { ilvl = 60, equipLoc = "INVTYPE_2HWEAPON", classID = WEAPON, subclassID = 1 })
        wear(1, 990905, { ilvl = 60, equipLoc = "INVTYPE_HEAD", classID = ARMOR, subclassID = 4 })
        wear(18, 990906, { ilvl = 60, equipLoc = "INVTYPE_RANGED", classID = WEAPON, subclassID = 2 })
        wear(11, 990907, { ilvl = 60, equipLoc = "INVTYPE_FINGER", classID = ARMOR, subclassID = 0 })
        wear(3, 990915, { ilvl = 60, equipLoc = "INVTYPE_SHOULDER", classID = ARMOR, subclassID = 4 })
        wear(7, 990916, { ilvl = 60, equipLoc = "INVTYPE_LEGS", classID = ARMOR, subclassID = 4 })
        local results = { missing() }
        skills({ { name = "Enchanting", rank = 360 } })
        results[#results + 1] = missing()
        skills({ { name = "Enchanting", rank = 359 } })
        results[#results + 1] = missing()
        skills({})

        -- The off hand: a held-in-off-hand item does not count, a shield does.
        wear(16, 990908, { ilvl = 60, equipLoc = "INVTYPE_WEAPONMAINHAND", classID = WEAPON, subclassID = 0 })
        wear(17, 990909, { ilvl = 60, equipLoc = "INVTYPE_HOLDABLE", classID = ARMOR, subclassID = 0 })
        local held = missing()
        wear(17, 990910, { ilvl = 60, equipLoc = "INVTYPE_SHIELD", classID = ARMOR, subclassID = 6 })
        results[#results + 1] = held .. "/" .. missing()

        --[[
            Below the cap only rare-or-better gear within five levels counts, and an
            item the client has not cached is skipped rather than nagged about.
        ]]
        clear()
        _G.AGC_TEST_LEVEL = cap - 10
        wear(15, 990911, { ilvl = 50, minLevel = 48, quality = 2, equipLoc = "INVTYPE_CLOAK", classID = ARMOR, subclassID = 1 })
        wear(5, 990912, { ilvl = 50, minLevel = cap - 15, quality = 3, equipLoc = "INVTYPE_CHEST", classID = ARMOR, subclassID = 4 })
        wear(16, 990913, { ilvl = 45, minLevel = cap - 16, quality = 4, equipLoc = "INVTYPE_WEAPON", classID = WEAPON, subclassID = 0 })
        wear(8, 990914, { ilvl = 50, minLevel = cap - 10, quality = 3, uncached = true, equipLoc = "INVTYPE_FEET", classID = ARMOR, subclassID = 4 })
        results[#results + 1] = missing()

        -- No inventory-link API at all: nothing, not an error.
        local linkApi = _G.GetInventoryItemLink
        _G.GetInventoryItemLink = nil
        local ok, none = pcall(EnchantService.Missing)
        _G.GetInventoryItemLink = linkApi
        results[#results + 1] = (ok and type(none) == "table" and #none == 0) and "noapi" or "error"
        out.enchantMissing = table.concat(results, ",")

        --[[
            The reminder: last in the carousel at the cap, worded within the small
            pane, and no effect on any instance's score.
        ]]
        clear()
        _G.AGC_TEST_LEVEL = cap
        WishlistService.ClearAll()
        local function order()
            local names = {}
            for _, entry in ipairs(SuggestionService.GetRanked()) do names[#names + 1] = entry.name end
            return table.concat(names, "|")
        end
        local bareOrder = order()
        local bareReminders = SuggestionService.GetReminders(SuggestionService.GetRanked())
        local hadEnchant = false
        for _, entry in ipairs(bareReminders) do
            if entry.kind == "enchant" then hadEnchant = true end
        end
        wear(15, 990901, ITEMS[990901])
        wear(9, 990902, ITEMS[990902])
        wear(16, 990908, ITEMS[990908])
        local reminders = SuggestionService.GetReminders(SuggestionService.GetRanked())
        local last = reminders[#reminders]
        out.enchantReminder = table.concat({
            hadEnchant and "bare-had-card" or "bare-none",
            (last and last.kind == "enchant" and last.title == "Enchants") and "last" or "notlast",
            #reminders == #bareReminders + 1 and "added" or "count",
            order() == bareOrder and "unscored" or "moved",
        }, ",")
        local function said(entry)
            local lines, used = SuggestionService.Describe(entry, "small")
            return table.concat(lines, "|") .. " [" .. used .. "/3]"
        end
        out.enchantLine = said(last or {})
        local function slots(...)
            local rows = {}
            for index, name in ipairs({ ... }) do
                rows[index] = { slot = index, slotName = name, itemLink = "item:1" }
            end
            return { kind = "enchant", title = "Enchants", missing = rows }
        end
        out.enchantLineOne = said(slots("cloak"))
        out.enchantLineMany = said(slots("cloak", "chest", "bracers", "gloves", "legs",
            "boots", "main hand", "off hand", "first ring", "second ring"))

        -- Changing gear tells listeners, once per event.
        local told = 0
        EnchantService.RegisterChangeListener(function() told = told + 1 end)
        local fired = _G.__FireEvent("PLAYER_EQUIPMENT_CHANGED", 15, true)
        out.enchantEvent = told .. ":" .. (fired > 0 and "fired" or "unheard")

        -- Enchanting an item that stays worn is not an equipment change: the client
        -- raises UNIT_INVENTORY_CHANGED, for every unit in sight. Only the player's
        -- is passed on.
        told = 0
        _G.__FireEvent("UNIT_INVENTORY_CHANGED", "player")
        local own = told
        _G.__FireEvent("UNIT_INVENTORY_CHANGED", "target")
        _G.__FireEvent("UNIT_INVENTORY_CHANGED", "party1")
        out.enchantInPlaceEvent = own .. "," .. told

        -- /run AGC_DebugEnchants(): a line per slot with its verdict, then the total.
        ENCHANTS[9] = 1883
        local printWas, printed = _G.print, {}
        _G.print = function(...)
            local parts = {}
            for index = 1, select("#", ...) do parts[#parts + 1] = tostring((select(index, ...))) end
            printed[#printed + 1] = table.concat(parts, " ")
        end
        local debugOk = pcall(_G.AGC_DebugEnchants)
        _G.print = printWas
        local joined = table.concat(printed, "\\n")
        out.enchantDebug = (debugOk and joined:find("cloak", 1, true)
            and joined:find("no enchant", 1, true)
            and joined:find("enchanted", 1, true)
            and joined:find("empty", 1, true)) and #printed or 0

        clear()
        for key, value in pairs(equippedWas) do EQUIPPED[key] = value end
        skills({})
        _G.AGC_TEST_LEVEL = levelWas
    end

    --[[
        /agcprobe's three unknowns: the saved-instance API, the skill-line API and
        item level. Which of them each client has is exactly what is not known, so
        the probe is run twice per client -- every one of those APIs present, then
        every one absent -- and must finish without error both times and say what
        it found. Output is captured from print rather than shown.
    ]]
    do
        local PROBE_APIS = {
            "GetNumSavedInstances", "GetSavedInstanceInfo", "RequestRaidInfo",
            "GetNumSkillLines", "GetSkillLineInfo", "GetProfessions",
            "GetProfessionInfo", "C_TradeSkillUI", "GetDetailedItemLevelInfo",
            "C_Item", "GetItemInfo", "GetItemInfoInstant", "GetInventoryItemID",
        }
        local saved = {}
        for _, name in ipairs(PROBE_APIS) do saved[name] = _G[name] end
        local printWas = _G.print
        local lines
        _G.print = function(...)
            local parts = {}
            for index = 1, select("#", ...) do
                parts[#parts + 1] = tostring((select(index, ...)))
            end
            lines[#lines + 1] = table.concat(parts, " ")
        end
        local function run()
            lines = {}
            local ok, err = pcall(function()
                _G.AGC_Probe()
                _G.__RunTimers()
            end)
            return ok and "ok" or ("error: " .. tostring(err))
        end
        local function anyLine(...)
            local needles = { ... }
            for _, line in ipairs(lines) do
                local all = true
                for _, needle in ipairs(needles) do
                    if not line:find(needle, 1, true) then all = false break end
                end
                if all then return 1 end
            end
            return 0
        end

        local askedRaidInfo = false
        local function ItemInfo(itemID)
            return "Item " .. tostring(itemID), "link", 4, 63, 55, "Weapon",
                "Two-Handed Swords", 1, "INVTYPE_2HWEAPON"
        end
        local function Instant(itemID)
            return itemID, "Weapon", "Two-Handed Swords", "INVTYPE_2HWEAPON", 1, 2, 8
        end
        local function Detailed() return 66, false, 66 end
        local SKILLS = {
            { "Professions", true },
            { "Mining", false, nil, 150, 0, 0, 300 },
            { "Cooking", false, nil, 75, 0, 0, 150 },
        }
        _G.GetNumSavedInstances = function() return 1 end
        _G.GetSavedInstanceInfo = function(index)
            if index ~= 1 then return nil end
            return "Molten Core", 409, 3600, 9, true, false, 0, true, 40
        end
        _G.RequestRaidInfo = function() askedRaidInfo = true end
        _G.GetNumSkillLines = function() return #SKILLS end
        _G.GetSkillLineInfo = function(index)
            local row = SKILLS[index]
            if not row then return nil end
            return table.unpack(row, 1, 7)
        end
        _G.GetProfessions = function() return 1, nil, nil, nil, 2 end
        _G.GetProfessionInfo = function(index)
            if index == 1 then return "Alchemy", 1, 200, 300 end
            if index == 2 then return "Cooking", 1, 75, 150 end
            return nil
        end
        _G.C_TradeSkillUI = {}
        _G.GetDetailedItemLevelInfo = Detailed
        _G.C_Item = {
            GetItemInfo = ItemInfo,
            GetItemInfoInstant = Instant,
            GetDetailedItemLevelInfo = Detailed,
        }
        _G.GetItemInfo = ItemInfo
        _G.GetItemInfoInstant = Instant
        _G.GetInventoryItemID = function(_, slot)
            if slot == 16 then return 19019 end
            return nil
        end
        out.probeWithApis = run()
        out.probeAsksRaidInfo = askedRaidInfo and 1 or 0
        out.probeListsSaved = anyLine("Molten Core")
        out.probeListsSkill = anyLine("Mining", "150/300")
        out.probeListsProfession = anyLine("Alchemy", "200/300")
        out.probeSkipsSkillHeaders = 1 - anyLine("Professions", "/")
        out.probeMainHandLevel = anyLine("main hand", "19019", "63")
        out.probeForeverItemLevel = anyLine("Forever item", "63")
        out.probeDetailedLevel = anyLine("66")

        for _, name in ipairs(PROBE_APIS) do _G[name] = nil end
        out.probeWithoutApis = run()
        local unreported = {}
        for _, name in ipairs({
            "GetNumSavedInstances", "GetSavedInstanceInfo", "RequestRaidInfo",
            "GetNumSkillLines", "GetSkillLineInfo", "GetProfessions",
            "GetProfessionInfo", "C_TradeSkillUI", "GetDetailedItemLevelInfo",
            "C_Item.GetDetailedItemLevelInfo",
        }) do
            if anyLine(name .. ":", "absent") == 0 then
                unreported[#unreported + 1] = name
            end
        end
        out.probeReportsAbsent = table.concat(unreported, ",")

        for _, name in ipairs(PROBE_APIS) do _G[name] = saved[name] end
        _G.print = printWas
    end

    --[[
        Find group: matching an instance name to the client's activities. Pure, so it
        is asserted against a list made up here: a leading "The" and punctuation
        ignored, a difficulty in brackets ignored so normal and heroic both come back,
        wings found by their dungeon's name, the alias table, an exact match beating a
        longer name that starts the same, and one category per search.
    ]]
    do
        local activities = {
            { id = 1, fullName = "The Deadmines", shortName = "Deadmines", categoryID = 2 },
            { id = 2, fullName = "Hellfire Ramparts (Normal)", categoryID = 2 },
            { id = 3, fullName = "Hellfire Ramparts (Heroic)", categoryID = 2 },
            { id = 4, fullName = "Dire Maul - East", categoryID = 2 },
            { id = 5, fullName = "Dire Maul - West", categoryID = 2 },
            { id = 6, fullName = "The Stockade", categoryID = 2 },
            { id = 7, fullName = "Sunken Temple", categoryID = 2 },
            { id = 8, fullName = "Karazhan", categoryID = 114 },
            { id = 9, fullName = "Karazhan Crypts", categoryID = 2 },
            { id = 10, fullName = "Magisters' Terrace", categoryID = 2 },
            { id = 11, fullName = "Molten Core", shortName = "MC", categoryID = 114 },
            { id = 12, fullName = "Lower Blackrock Spire", categoryID = 2 },
            { id = 13, fullName = "Upper Blackrock Spire", categoryID = 114 },
            { id = 14, fullName = "Tempest Keep", shortName = "The Eye", categoryID = 114 },
            -- Forever's zones are activities too, in category 116.
            { id = 15, fullName = "Wailing Caverns", categoryID = 116 },
            { id = 16, fullName = "Wailing Caverns", categoryID = 2 },
            { id = 17, fullName = "Hillsbrad Foothills", categoryID = 116 },
        }
        local results = {}
        -- "name|kind" passes the instance's kind, dungeon or raid.
        for _, query in ipairs({
            "Deadmines", "The Deadmines", "hellfire ramparts", "Dire Maul",
            "Stormwind Stockade", "The Temple of Atal'hakkar", "Karazhan",
            "Karazhan Crypts", "Magister's Terrace", "Molten Core", "Blackrock Spire",
            "The Eye", "Gnomeregan", "Wailing Caverns", "Wailing Caverns|dungeon",
            "Karazhan|raid", "Karazhan Crypts|raid", "Molten Core|dungeon",
            "Hillsbrad Foothills|dungeon",
        }) do
            local name, kind = query:match("^([^|]+)|?(.*)$")
            local ids, categoryID = Compat.MatchLFGActivities(name, activities,
                kind ~= "" and kind or nil)
            results[#results + 1] = query .. "=" .. table.concat(ids, "+") .. "@"
                .. tostring(categoryID)
        end
        local okNil, none = pcall(Compat.MatchLFGActivities, "Deadmines", nil)
        results[#results + 1] = (okNil and type(none) == "table" and #none == 0)
            and "nolist" or "error"
        out.lfgMatch = table.concat(results, ";")
    end

    --[[
        Find group (Compat.FindGroup), down its degradation chain one piece at a time.
        Each step reads label=how/planned:what-was-done, where planned is what the
        button's tooltip would promise (Compat.PlanFindGroup) and what was done is the
        search made (@frame by the stock frame's own search, @direct by Compat's),
        the stock frame's selection (sel=category/ids), Browse showing, which opener
        ran, the chat edit box's text, how the tab was switched (via=) and how many
        tab buttons were Clicked -- always 0: on Forever a tab's Click raises.

        A filtered search; the Browse tab found by "Group Browser" (Forever's label,
        beside a BROWSE global that differs), not when two tabs could be it, and not
        among tab globals beyond numTabs; a Browse frame whose flag is set while
        another tab is selected still gets its tab selected; tabs whose Click raises
        are never clicked; without Blizzard's tab handler the tab is set by hand, and
        with no way to set it the window is left as it opened; a frame without the
        select method or without its dropdowns gets Compat's own search; a search in
        flight still gets the selection; a dungeon that shares a
        zone's name searches the dungeon; a pair of difficulties; no match, no activity info, a
        Search that rejects its arguments and no Search at all each leave the window
        open on Browse unfiltered; no Browse tab leaves just the window; no window is
        a line in chat; combat refuses outright; without ChatFrame_OpenChat the edit
        box is filled by hand; with no chat either, nothing. The opener is the one
        per-client difference: Blizzard's toggle where it exists, ShowUIPanel on
        Forever, which has no ToggleLFGParentFrame. Nothing is ever sent.
    ]]
    do
        local retailShaped = _G.ToggleLFGParentFrame == nil
        local deadmines = { name = "The Deadmines" }
        local steps, sent = {}, 0
        local selectCallsWas = 0
        local function step(label, instance, prepare)
            if prepare then prepare() end
            local planned = Compat.PlanFindGroup(instance)
            local how = Compat.FindGroup(instance)
            local lfg = _G.AGC_TEST_LFG
            local did = {}
            local search = lfg.searches[#lfg.searches]
            if search then
                did[#did + 1] = tostring(search.categoryID) .. "/"
                    .. table.concat(search.ids or {}, "+")
                    .. (search.byFrame and "@frame" or "@direct")
                -- That was the last search; n is how many the step made in all.
                did[#did + 1] = "n=" .. #lfg.searches
            end
            -- Visible, not IsShown: on Forever the Browse frame reports shown while
            -- the window is closed.
            local browse = _G.LFGBrowseFrame
            local category = browse and browse.CategoryDropdown
            -- A table, since the stub's widgets answer any missing key with a function.
            if type(category) == "table" and category:GetValue() > 0 then
                did[#did + 1] = "sel=" .. category:GetValue() .. "/"
                    .. table.concat(browse.ActivityDropdown.selectedValues, "+")
            end
            if browse and browse:IsVisible() then did[#did + 1] = "browse" end
            if lfg.opener then did[#did + 1] = lfg.opener end
            if lfg.chatText then
                did[#did + 1] = "chat=" .. lfg.chatText .. "/" .. tostring(lfg.chatVia)
            end
            if lfg.tabRoute then did[#did + 1] = "via=" .. lfg.tabRoute end
            did[#did + 1] = "tabs=" .. lfg.tabClicks
            sent = sent + lfg.sent
            steps[#steps + 1] = label .. "=" .. tostring(how) .. "/" .. tostring(planned)
                .. ":" .. table.concat(did, ",")
            _G.__ResetLFG(retailShaped)
        end
        _G.__ResetLFG(retailShaped)
        step("search", deadmines)
        step("onbrowse", deadmines, function()
            _G.LFGParentFrame:Show()
            _G.LFGParentFrameTab2_OnClick()
            _G.AGC_TEST_LFG.tabRoute = nil
        end)
        step("unlabelled", deadmines, function()
            _G.LFGParentFrameTab2.__text = "Tab"
        end)
        step("localised", deadmines, function()
            _G.LFG_LIST_BROWSE = "Durchsuchen"
            _G.LFGParentFrameTab2.__text = "Durchsuchen"
        end)
        -- Forever's label, with a BROWSE global that says something else.
        step("groupbrowser", deadmines, function()
            _G.BROWSE = "Browse"
            _G.LFGParentFrameTab2.__text = "Group Browser"
        end)
        -- Two tabs that could be Browse: neither is clicked.
        step("twobrowse", deadmines, function()
            _G.LFGParentFrameTab1.__text = "Browse Listings"
            _G.LFGParentFrameTab2.__text = "Group Browser"
        end)
        -- A tab global beyond numTabs is not one of the window's tabs.
        step("beyondtabs", deadmines, function()
            _G.LFGParentFrameTab3.__text = "Browse"
        end)
        -- The Browse frame's own flag left set while the window opens on another
        -- tab: still not on Browse, so its tab is selected.
        step("staleflag", deadmines, function()
            local parent = _G.LFGParentFrame
            _G.LFGBrowseFrame.__shown = true
            parent.Show = function(self) self.__shown = true end
        end)
        -- Every tab's Click raises, on any client, as Forever's did in game: the
        -- search still happens and nothing was clicked.
        step("clickraises", deadmines, function()
            for index = 1, 3 do
                _G["LFGParentFrameTab" .. index].Click = function()
                    local lfg = _G.AGC_TEST_LFG
                    lfg.tabClicks = lfg.tabClicks + 1
                    error("Templates.lua:17: attempt to call a nil value")
                end
            end
        end)
        -- No global tab handler: PanelTemplates_SetTab and the frames by hand.
        step("nohandler", deadmines, function()
            _G.LFGParentFrameTab2_OnClick = nil
        end)
        -- A handler that raises is the same.
        step("handlerraises", deadmines, function()
            _G.LFGParentFrameTab2_OnClick = function() error("handler broke") end
        end)
        -- No way to select a tab at all: the window as it opened.
        step("noroute", deadmines, function()
            _G.LFGParentFrameTab2_OnClick, _G.PanelTemplates_SetTab = nil, nil
        end)
        -- A Browse frame without the select method, or without its dropdowns:
        -- Compat's own search, the frame's selection untouched.
        step("noselect", deadmines, function()
            -- false, not nil: the stub's widgets answer a missing capitalised key
            -- with a function, which would pass for the method. called= is how
            -- often that stand-in ran, and must stay 0.
            _G.LFGBrowseFrame.SetSelectedSearchActivities = false
            selectCallsWas = _G.__CallCount("SetSelectedSearchActivities")
        end)
        steps[#steps] = steps[#steps] .. ",called="
            .. (_G.__CallCount("SetSelectedSearchActivities") - selectCallsWas)
        step("nodropdowns", deadmines, function()
            _G.LFGBrowseFrame.CategoryDropdown = nil
        end)
        -- A search already in flight: the selection is made, no second search.
        step("inflight", deadmines, function()
            _G.LFGBrowseFrame.searching = true
        end)
        -- The frame searched and then raised: that one search is the search, and
        -- Compat does not make a second.
        step("raisedaftersearch", deadmines, function()
            local browse = _G.LFGBrowseFrame
            local original = browse.SetSelectedSearchActivities
            browse.SetSelectedSearchActivities = function(...)
                original(...)
                error("UpdateResults broke")
            end
        end)
        -- The frame searched some other category: not ours, so "window", and still
        -- no second search on top of the one under way.
        step("searchedother", deadmines, function()
            local browse = _G.LFGBrowseFrame
            browse.SetSelectedSearchActivities = function(self)
                self.CategoryDropdown:SetValue(114)
                _G.LFGBrowse_DoSearch()
            end
        end)
        -- A dungeon that is also a zone's name: the dungeon's category, not the zone's.
        step("dungeonnotzone", { name = "Wailing Caverns" })
        step("pair", { name = "Hellfire Ramparts" })
        step("nomatch", { name = "Gnomeregan" })
        _G.C_LFGList.GetActivityInfoTable = nil
        step("noinfo", deadmines)
        _G.C_LFGList.Search = function() error("bad argument #2 to 'Search'") end
        step("searcherror", deadmines)
        _G.C_LFGList.Search = nil
        step("nosearch", deadmines)
        _G.LFGParentFrame.numTabs = 0
        step("notabs", deadmines)
        _G.LFGParentFrame = nil
        step("nowindow", deadmines)
        _G.AGC_TEST_IN_COMBAT = true
        step("combat", deadmines)
        _G.AGC_TEST_IN_COMBAT = false
        _G.LFGParentFrame, _G.ChatFrame_OpenChat = nil, nil
        step("editbox", deadmines)
        _G.LFGParentFrame, _G.ChatEdit_ActivateChat = nil, nil
        step("openchat", deadmines)
        _G.LFGParentFrame, _G.ChatFrame_OpenChat, _G.ChatEdit_ActivateChat = nil, nil, nil
        step("nothing", deadmines)
        step("noname", {})
        out.lfgSteps = table.concat(steps, ";")
        out.lfgSent = sent
        out.lfgCanFindGroup = Compat.CanFindGroup() and 1 or 0
    end

    --[[
        Find group with the Group Finder module loaded: its global,
        AdventureGuideClassic_GroupFinder, read at the click. Each step reads
        label=how/planned/planned-ids:calls,the module's arguments,stock=the stock
        search made,window shown or not.

        A match calls the module once with the category and ids and touches nothing
        stock; no match calls it with nil, nil; a refusal or an error falls through to
        the stock chain unchanged; a wrong apiVersion or a FindGroup that is not a
        function is ignored; combat refuses before the module is asked. With the
        module present and no stock window or chat, CanFindGroup is still true. The
        global is cleared after every step.
    ]]
    do
        local retailShaped = _G.ToggleLFGParentFrame == nil
        local deadmines = { name = "The Deadmines" }
        local steps = {}
        local function step(label, instance, module, prepare)
            local calls = {}
            if module then
                local answer = module.answer
                _G.AdventureGuideClassic_GroupFinder = {
                    apiVersion = module.apiVersion or 1,
                    FindGroup = module.notFunction and true or function(categoryID, ids)
                        calls[#calls + 1] = tostring(categoryID) .. "/"
                            .. (ids and table.concat(ids, "+") or "nil")
                        return answer()
                    end,
                }
            end
            if prepare then prepare() end
            local planned, plannedIDs = Compat.PlanFindGroup(instance)
            local how = Compat.FindGroup(instance)
            local lfg = _G.AGC_TEST_LFG
            local search = lfg.searches[#lfg.searches]
            local parent = _G.LFGParentFrame
            steps[#steps + 1] = label .. "=" .. tostring(how) .. "/" .. tostring(planned)
                .. "/" .. (plannedIDs and #plannedIDs or "-") .. ":" .. #calls
                .. (calls[1] and ("," .. calls[1]) or "")
                .. ",stock=" .. (search and (tostring(search.categoryID) .. "/"
                    .. table.concat(search.ids or {}, "+")) or "none")
                .. "," .. ((parent and parent:IsShown()) and "shown" or "hidden")
            _G.AdventureGuideClassic_GroupFinder = nil
            _G.AGC_TEST_IN_COMBAT = false
            _G.__ResetLFG(retailShaped)
        end
        local function yes() return true end
        _G.__ResetLFG(retailShaped)
        step("absent", deadmines)
        step("match", deadmines, { answer = yes })
        step("nomatch", { name = "Gnomeregan" }, { answer = yes })
        step("refused", deadmines, { answer = function() return false, "unavailable" end })
        step("throws", deadmines, { answer = function() error("module broke") end })
        step("version2", deadmines, { answer = yes, apiVersion = 2 })
        step("notfunction", deadmines, { answer = yes, notFunction = true })
        step("combat", deadmines, { answer = yes }, function()
            _G.AGC_TEST_IN_COMBAT = true
        end)
        _G.AdventureGuideClassic_GroupFinder = { apiVersion = 1, FindGroup = yes }
        _G.LFGParentFrame, _G.ChatEdit_ActivateChat, _G.ChatFrame_OpenChat = nil, nil, nil
        local canWithModule = Compat.CanFindGroup() and 1 or 0
        _G.AdventureGuideClassic_GroupFinder = nil
        local canWithout = Compat.CanFindGroup() and 1 or 0
        _G.__ResetLFG(retailShaped)
        out.lfgModule = table.concat(steps, ";")
        out.lfgModuleCanFindGroup = canWithModule .. "/" .. canWithout
    end

    --[[
        /run AGC_ProbeLFG(): runs with the group finder present and with it gone, and
        says what it found -- the frames and functions, the categories, and activity
        names with their ids.
    ]]
    do
        local retailShaped = _G.ToggleLFGParentFrame == nil
        local printWas, lines = _G.print, {}
        _G.print = function(...)
            local parts = {}
            for index = 1, select("#", ...) do parts[#parts + 1] = tostring((select(index, ...))) end
            lines[#lines + 1] = table.concat(parts, " ")
        end
        local function has(...)
            local needles = { ... }
            for _, line in ipairs(lines) do
                local all = true
                for _, needle in ipairs(needles) do
                    if not line:find(needle, 1, true) then all = false break end
                end
                if all then return true end
            end
            return false
        end
        _G.__ResetLFG(retailShaped)
        local okWith = pcall(_G.AGC_ProbeLFG)
        local withLines = table.concat({
            okWith and "ok" or "error",
            has("LFGParentFrame:", "present") and "parent" or "noparent",
            has("ToggleLFGParentFrame:", retailShaped and "absent" or "present") and "toggle" or "notoggle",
            has("C_LFGList.Search:", "present") and "search" or "nosearch",
            has("LFGParentFrameTab2") and "tabs" or "notabs",
            has("114") and "categories" or "nocategories",
            has("1", "The Deadmines", "Deadmines") and "activity" or "noactivity",
        }, ",")
        -- With an instance named: the frames' members, the module and addons, the
        -- Browse strings, the Dungeons category, and the match and plan for it.
        lines = {}
        local okNamed = pcall(_G.AGC_ProbeLFG, "Wailing Caverns")
        local named = table.concat({
            okNamed and "ok" or "error",
            (has("LFGBrowseFrame members:") and has("IsVisible(f)")) and "members" or "nomembers",
            has("AdventureGuideClassic_GroupFinder:", "absent") and "module" or "nomodule",
            has("addon LFGModern:", "loadable true") and "addons" or "noaddons",
            has("LFG_BROWSE:", "absent") and "strings" or "nostrings",
            has("dungeon activities (category 2):", "4") and "dungeons" or "nodungeons",
            has("6 Wailing Caverns", "1 The Deadmines") and "dungeonrows" or "nodungeonrows",
            has("match for Wailing Caverns:", "dungeon, category 2: 6 Wailing Caverns")
                and "match" or "nomatch",
            has("Find group plan:", "search 6 @2") and "plan" or "noplan",
            has("Browse tab route:", "tab 2 by handler") and "route" or "noroute",
            (has("CategoryDropdown.selectedCategoryID:", "number 0")
                and has("ActivityDropdown.selectedValues:", "table #0 {}")
                and has("LFGBrowseFrame.SetSelectedSearchActivities:", "present"))
                and "state" or "nostate",
        }, ",")
        withLines = withLines .. "|" .. named
        lines = {}
        _G.C_LFGList, _G.LFGParentFrame, _G.LFGBrowseFrame = nil, nil, nil
        local okWithout = pcall(_G.AGC_ProbeLFG)
        out.lfgProbe = withLines .. "|" .. (okWithout and "ok" or "error") .. ","
            .. ((has("C_LFGList:", "absent") and has("LFGBrowseFrame:", "absent"))
                and "absent" or "unreported")
        _G.print = printWas
        _G.__ResetLFG(retailShaped)
    end

    --[[
        The Find group icon beside a card's ring (SuggestionService.OffersFindGroup):
        a wishlist entry and an unsaved raid's lockout card carry it, a saved one,
        a station, the enchant card, a locked instance and an entry with no instance
        do not, and on a client where Compat.PlanFindGroup has nothing to offer
        nothing does. "agrees" checks the icon's cheap test against the plan.
    ]]
    do
        local retailShaped = _G.ToggleLFGParentFrame == nil
        local raid = { name = "Molten Core" }
        local function offers()
            local parts = {}
            for _, entry in ipairs({
                { kind = "wishlist", instance = raid },
                { kind = "lockout", instance = raid, saved = false },
                { kind = "lockout", instance = raid, saved = true },
                { kind = "station", instance = raid },
                { kind = "enchant", title = "Enchants" },
                { kind = "locked", instance = raid },
                { kind = "wishlist", instance = {} },
                { kind = "wishlist" },
            }) do
                parts[#parts + 1] = SuggestionService.OffersFindGroup(entry) and "1" or "0"
            end
            local agrees = (Compat.PlanFindGroup(raid) ~= nil) == Compat.CanFindGroup()
            return table.concat(parts) .. (agrees and "/agrees" or "/disagrees")
        end
        _G.__ResetLFG(retailShaped)
        local possible = offers()
        _G.LFGParentFrame, _G.ChatEdit_ActivateChat, _G.ChatFrame_OpenChat = nil, nil, nil
        _G.ChatFrameUtil = nil
        local impossible = offers()
        out.findGroupIcon = possible .. "|" .. impossible
        _G.__ResetLFG(retailShaped)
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

# Portrait guide data and settings are client-independent.
GUIDE_EXPECTED = {
    "guidesLoaded": 1,
    "guidesMalformed": 0,
    "guidesUnknownEncounter": 0,
    "guideCatalogLoaded": 1,
    "guideCatalogMalformed": 0,
    "guideSeed": 1,
    "guideMissingIsGeneric": 1,
    "guideSetBeforeAttach": 1,
    "guideDefaultAlpha": 0.5,
    "guideDefaultEnabled": 1,
    "guideAlphaClamps": "1,0,0.25",
    "guideEnabledPersists": 1,
    # entry/loaded/IsLoaded: drawn; SetTexture false; no answer and no file id;
    # no answer but a file id; no generated entry (the generic outline); a
    # client with neither to ask.
    "guideLoadVerdicts": "true/true/true,true/false/false,true/false/false,"
                         "true/true/true,true/true/true,true/true/true",
    "guideAvailable": "false/true/false",
    "guideHelperTolerant": 1,
    # pick > generated > generic: before, picked, cleared.
    "guideResolution": "model:607538:Ancient Stone Keeper,generic,"
                       "pick:222:Onyxia,pick:333:Ragnaros,"
                       "model:607538:Ancient Stone Keeper,generic",
    "guidePickEntry": 1,
    "guidePickPersists": 1,
    "guidePickCleared": 1,
    "guidePickAvailable": "true/false",
    "guidePickBeforeBind": "pick:111:Hogger the Great/111/111",
    "guideSearch": "Hogger the Great+Onyxia+Ragnaros|Hogger the Great+Onyxia+Ragnaros"
                   "|Onyxia|Hogger the Great|Hogger the Great||",
    "guideNoCatalog": 1,
    # the entry is still the generated one and says it did not load, while the
    # box draws the generic outline instead of nothing.
    "guideFallback": "model/false/true",
    # a miss is probed once, then remembered; a good file still draws.
    "guideTryFile": "false/false/true/1",
}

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
TEXT_WIDGET_EXPECTED = {
    "textNoSizeHook": 1,
    "textWidthBeforeText": "width:306|text:|text:Same words",
    "textSameStringRewraps": "width:306|text:|text:Same words",
    "textBulletedWidth": "width:278",
}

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

# /agcprobe, run with every saved-instance, skill-line and item-level API present
# and then with none. Same on every client: the stub decides what exists here.
PROBE_EXPECTED = {
    "probeWithApis": "ok",
    "probeAsksRaidInfo": 1,
    "probeListsSaved": 1,
    "probeListsSkill": 1,
    "probeListsProfession": 1,
    "probeSkipsSkillHeaders": 1,
    "probeMainHandLevel": 1,
    "probeForeverItemLevel": 1,
    "probeDetailedLevel": 1,
    "probeWithoutApis": "ok",
    "probeReportsAbsent": "",
}

# Upgrades for you. Driven from the stub's item table, so the same on every client;
# what differs per client is only which namespace answers, which
# upgradeCompatProblems covers.
UPGRADE_EXPECTED = {
    "upgradeCompatProblems": "",
    "upgradeEquipRules": (
        "W60:plate=1,mail=0,cloth=0,cloak=1,shield=1,2h=1,wand=0,shirt=0"
        " W30:plate=0,mail=1"
        " M60:cloth=1,leather=0,staff=1,mace=0,shield=0,wand=1"
        " P60:libram=1,totem=0,staff=0"
        " R60:leather=1,offhand=1,axe2h=0"
        " Pr60:offhand=0"
    ),
    # druid (usable, shown by class filter, upgrade): polearm, staff, 2H mace |
    # a Wrath flavour keeps polearms
    "druidPolearms": "000,111,111,wrath:1",
    # equal, higher, ring over the weaker ring, ring under both, trinket into an
    # empty slot, item above the character's level
    "upgradeItemLevel": "0,1,1,0,1,0",
    # worn trinket over its weaker pair, worn ring, worn chest, obtained wishlist
    # item | an unworn trinket of the same level still counts
    "upgradeSkipsWorn": "0,0,0,0,1",
    # vs a worn 2H: 1H, better 2H, shield | vs 1H + shield: 2H between, 2H above both
    # | dual wielder's 1H vs weaker hand, caster's 1H vs main hand
    "upgradeWeapons": "0,1,0|0,1|1,0",
    # holdables for casters only; the ranged slot compares within a family (bow,
    # gun, crossbow | thrown | wand), and an empty one takes only the class's own
    "upgradeOffHandAndRanged": (
        "W:holdable=0,thrown=1 Wt:bow=0,thrown=1 M:holdable=1 Mw:wand=1"
        " H:thrown=0,xbow=1 Hb:thrown=0,gun=1"
    ),
    "upgradeUncached": "0,0|1,1|1",
    # both upgrades | after the cold item's answer: warm not looked at again, cold
    # re-judged | after an equipment change: warm re-judged
    "upgradeKeepsSettledVerdicts": "1,1|0,1|1",
    "upgradeCount": "2:990502",
    "upgradeHonoursFilter": 0,
    # given up on, still uncached | cached since, with no answer ever heard
    "upgradeReadsAfterGivingUp": "0,0|1,1",
    # discovery on, no boss met | the first boss met | discovery off again
    "upgradeFollowsDiscovery": "0|2:990502|2",
    "upgradeDebugHelper": 1,
    "upgradeNoneWithoutApi": 0,
    "upgradeNoneByDefault": 1,
    "upgradeLiftsInBand": 1,
    "upgradeEntryFields": 1,
    "upgradeWishlistOutweighs": 1,
    "upgradeRaidStaysOutOfBand": 1,
    # 3 levels outside the band counts, 4 does not; no band counts only at the cap.
    "upgradeNearBandOnly": "1,0",
    "upgradeUnknownRangeAtCapOnly": "0,1",
    # A cold first GetRanked asks about at most 20 items (the in-flight budget), at
    # level 20 and at the cap, and none from an instance far outside the band.
    "upgradeLookupsLow": 1,
    "upgradeLookupsCap": 1,
    "upgradeLookupsStayInBand": 0,
    "upgradeRefreshSettles": 1,
    "upgradeSilentServerSettles": 1,
}

# Raid lockouts. Driven from the stub's saved list, so the same on every client.
LOCKOUT_EXPECTED = {
    "lockoutCompat": (
        "Molten Core:true:3600:true,Zul'Gurub:true:60:true,"
        "Shadow Labyrinth:true:5:false|nil"
    ),
    # AQ40, case, Tempest Keep, Hyjal Summit (alias on TBC), Hyjal Summit (Forever's
    # own), Sunken Temple, expired, a dungeon lockout, not saved
    # unknown before the answer (no status, no saved field, no card) | known after
    # | listeners told once
    "lockoutUnknownUntilAnswered": "1,1,1",
    "lockoutNames": "1,1,1,1,1,1,0,0,0",
    "lockoutResetsIn": 100,
    "lockoutAbsentIsNil": 1,
    "lockoutAbsentLeavesRanking": 1,
    "lockoutSavedPenalty": 1,
    # bosses left (service:entry:rank) with 4 of 10 down | all 10 down | no progress
    "lockoutBossesLeft": "6:6:kept,0:0:sunk,nil:nil:sunk",
    # with a reason | saved to it | no reason | no API | below the cap
    "lockoutCompanion": "lockout,fallback,fallback,fallback,levelling",
    # requests made by ranking, by Request, listeners told, Request without the API
    "lockoutRefresh": "0,1,1,ok",
}

# Profession stations. Driven from the stub's skills; TBC differs (set below).
PROFESSION_EXPECTED = {
    # skill lines alone | GetProfessions alone | neither | the client's own path
    "professionCompat": (
        "Alchemy=300,Mining=250|Alchemy=300,Mining=250|empty|Alchemy=300,Mining=250"
    ),
    # every line read through two collapsed headers | both collapsed again | opened
    # and closed twice | a second read opens nothing more | a later read does, once
    # each even when re-entered, and closes them again | no expand call: the visible
    # lines only | GetProfessions answers: its own, plus the visible, nothing opened
    "professionCollapsed": (
        "Alchemy=300,Cooking=10,Defense=300,Mining=250,Swords=1"
        "|Professions+Secondary Skills|2,2|2|4,4,Professions+Secondary Skills"
        "|Defense=300,Swords=1|Defense=300,Mining=250,Swords=1:4"
    ),
    "professionStationsResolve": "",
    # BRD below both thresholds, at both, lower-case "mining" | Scholomance with
    # Alchemy 300 | no professions | no API (and no best station)
    "professionStations": "none,Blacksmithing+Mining,Mining,Alchemy,none,none:nil",
    "professionEntry": 1,
    "professionReadsPerRanking": 1,
    # Card text within its pane: lines kept, then [lines used/budget]. Small panes
    # hold 3 lines at 32 characters, the big one 5 at 35; longer wraps and costs 2.
    "describeLockoutSmall": (
        "Not saved this week.|2 wishlist items drop here.|3 upgrades for you drop here. [3/3]"
    ),
    "describeStationSmall": (
        "The Black Anvil is here.|A wishlist item drops here.|2 upgrades for you drop here. [3/3]"
    ),
    "describeStationNoWishlist": (
        "The Black Anvil is here.|The Black Forge is here.|Levels 52 to 60. [3/3]"
    ),
    "describeLargeEverything": (
        "3 wishlist items drop here.|Saved. 2 bosses left.|4 upgrades for you drop here."
        "|Quest to pick up: The Rise of the Machines. [5/5]"
    ),
    "describePartialSmall": "3 of 5 bosses defeated.|Levels 52 to 60. [2/3]",
    "describeSavedCleared": (
        "All 10 bosses defeated.|Saved. Resets in 1 day.|An upgrade for you drops here. [3/3]"
    ),
    # at the cap | with a lockout reason too | below the cap | no professions
    "professionCompanion": "station,lockout,levelling,fallback",
    # The carousel, per client below: levelling | levelling crafter | cap | cap with
    # a wishlist raid and professions | no saved-instance API | no profession API |
    # saved to the wishlist raid.
    "remindersProblems": "",
    # stepped: stays, follows, follows, clamped, clamped, empty, first, first, last;
    # a card with no instance keys on its kind alone; never stepped: first, first,
    # empty
    "reminderPosition": "2,3,1,2,1,0,1,1,3,enchant:,1,1,0",
    # station beats the plain card | lockout beats the raid, station the unlock |
    # unlock beats the plain card | a repeat goes
    "remindersOnePerInstance": (
        "station:BRD+station:Scholo+enchant:,lockout:MC+station:BRD,locked:A,station:A"
    ),
    # twelve requests: one timer, one redraw | hidden: none | hidden before it
    # fired: no redraw | a later burst: its own redraw
    "suggestCoalesce": "1:1,0:1,1:1,1:2",
    # Missing enchants, Era-shaped (TBC set below): at the cap | with Enchanting 360
    # | 359 | held item / shield in the off hand | below the cap, where only the
    # nearby rare chest counts and the uncached boots are skipped | no link API
    "enchantMissing": (
        "cloak+chest+main hand,cloak+chest+main hand,cloak+chest+main hand,"
        "cloak+chest+main hand/cloak+chest+main hand+off hand,chest,noapi"
    ),
    "enchantReminder": "bare-none,last,added,unscored",
    "enchantLine": "3 slots are missing an enchant: cloak, bracers, main hand. [3/3]",
    "enchantLineOne": "1 slot is missing an enchant: cloak. [2/3]",
    "enchantLineMany": (
        "10 slots are missing an enchant: cloak, chest, bracers, gloves and 6 more. [3/3]"
    ),
    "enchantEvent": "1:fired",
    # the player's inventory | then two other units': still one
    "enchantInPlaceEvent": "1,1",
    # Ten slots and the total.
    "enchantDebug": 11,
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

# The portrait studio's browser. The same on every client: it lists every
# instance unfiltered, so that Forever's bosses can be shot on an Era client.
# A trailing * marks a boss still on the placeholder.
STUDIO_EXPECTED = {
    "studioRowsAll": "[Classic],Beta 1/1,[Season of Discovery],Gamma 0/1,"
                     "[Forever],Aardvark 1/1,Alpha 1/3",
    "studioRowsMissing": "[Season of Discovery],Gamma 0/1,[Forever],Alpha 1/3",
    "studioWorkAll": "B1,G1*,Z1,A1*,A2,A3*",
    "studioWorkMissing": "G1*,A1*,A3*",
    "studioHyjalMissing": "missing",
    "pickRowFrames": 1,
    "pickReusedRow": 1,
    "pickFailedClears": 1,
    "studioGuideLabels": "guide: A (same display)"
                         "|guide: B (same race body - framing only)"
                         "|guide: C (same creature family - pose guide at best)"
                         "|guide: Sneed (same boss name) - not on this client,"
                         " generic outline shown"
                         "|||"
                         "|guide: Generic outline (no retail guide - use Pick guide)"
                         "|guide: Generic outline (no retail guide - use Pick guide)"
                         " - not on this client"
                         "|guide: Onyxia (picked)"
                         "|guide: Onyxia (picked) - not on this client,"
                         " generic outline shown",
    "studioTabsCoverAll": 1,
    "studioCountsAgree": 1,
    "studioBlackfathom": "Classic/Season of Discovery",
}

# flavor, isForever, isClassicLine, isEraClient, isVanillaLoot, isSoD, combat log,
# and which of the seven tagged items survive the loot filter.
EXPECTED = {
    "era": {
        **GUIDE_EXPECTED,
        **FOREVER_RAIDS_ABSENT,
        **STUDIO_EXPECTED,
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
        **TEXT_WIDGET_EXPECTED,
        **PROBE_EXPECTED,
        **UPGRADE_EXPECTED,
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
        **GUIDE_EXPECTED,
        **FOREVER_RAIDS_ABSENT,
        **STUDIO_EXPECTED,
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
        **TEXT_WIDGET_EXPECTED,
        **PROBE_EXPECTED,
        **UPGRADE_EXPECTED,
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
        **GUIDE_EXPECTED,
        **FOREVER_RAIDS_ABSENT,
        **STUDIO_EXPECTED,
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
        **TEXT_WIDGET_EXPECTED,
        **PROBE_EXPECTED,
        **UPGRADE_EXPECTED,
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
        **GUIDE_EXPECTED,
        **FOREVER_RAIDS_PRESENT,
        **STUDIO_EXPECTED,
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
        **TEXT_WIDGET_EXPECTED,
        **PROBE_EXPECTED,
        **UPGRADE_EXPECTED,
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
        **GUIDE_EXPECTED,
        **FOREVER_RAIDS_PRESENT,
        **STUDIO_EXPECTED,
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
        **TEXT_WIDGET_EXPECTED,
        **PROBE_EXPECTED,
        **UPGRADE_EXPECTED,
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

# Compat.GetMaxPlayerLevel: as the client stands, with the API answering 62, with
# no API, and pretending to be TBC. Forever ignores the API's answer.
MAX_PLAYER_LEVEL = {
    "era": "60,62,60,70",
    "sod": "60,62,60,70",
    "tbc": "70,62,70,70",
    "forever": "60,60,60,70",
    "forever_old": "60,60,60,70",
}
# The reminders carousel, as kinds (see the probe), and the station cards it holds.
# Levelling leads with the next door; TBC at 65 and Forever (no minLevel anywhere)
# have none, so the best raid leads, as the single card did. At the cap with a
# wishlist raid the lockout card is that raid, so the best raid is not repeated --
# except on SoD, whose best-ranked raid is another one. Scholomance's lab is
# "classic", so TBC has one station card.
_ERA_STATIONS = "Blackrock Depths=Blacksmithing,Scholomance=Alchemy"
REMINDERS = {
    "era": ("locked,locked+station+station,raid,lockout+station+station,"
            "station+station+raid,lockout,station+station+raid", _ERA_STATIONS),
    "sod": ("locked,locked+station+station,raid,lockout+station+station+raid,"
            "station+station+raid,lockout+raid,station+station+raid", _ERA_STATIONS),
    "tbc": ("raid,raid+station,raid,lockout+station,station+raid,lockout,station+raid",
            "Blackrock Depths=Blacksmithing"),
    "forever": ("raid,raid+station+station,raid,lockout+station+station,"
                "station+station+raid,lockout,station+station+raid", _ERA_STATIONS),
    "forever_old": ("raid,raid+station+station,raid,lockout+station+station,"
                    "station+station+raid,lockout,station+station+raid", _ERA_STATIONS),
}
# The carousel's first card, kind:instance, with a wishlist item in the probe's raid
# and no professions: levelling | levelling, no saved-instance API | at the cap |
# at the cap, no saved-instance API. Levelling never leads with a lockout, so the
# API makes no difference there. At the cap the lockout card is the wishlist raid,
# and without lockout data the best raid leads instead -- on SoD a different one,
# since Blackfathom Deeps is far below the cap.
_HYJAL_FIRST = ("wishlist:Hyjal Summit|wishlist:Hyjal Summit|lockout:Hyjal Summit|"
                "wishlist:Hyjal Summit")
REMINDERS_FIRST = {
    "era": ("locked:Blackwing Lair|locked:Blackwing Lair|lockout:Blackwing Lair|"
            "wishlist:Blackwing Lair"),
    "sod": ("locked:Blackwing Lair|locked:Blackwing Lair|lockout:Blackfathom Deeps|"
            "unvisited:The Temple of Atal'hakkar"),
    "tbc": ("wishlist:Blackwing Lair|wishlist:Blackwing Lair|lockout:Blackwing Lair|"
            "wishlist:Blackwing Lair"),
    "forever": _HYJAL_FIRST,
    "forever_old": _HYJAL_FIRST,
}
# Find group. The matcher is pure and the same everywhere. The chain differs by
# client only in how the window is opened: ToggleLFGParentFrame on the Classic line,
# ShowUIPanel on Forever, which is confirmed to have no toggle.
LFG_MATCH = ";".join((
    "Deadmines=1@2", "The Deadmines=1@2", "hellfire ramparts=2+3@2",
    "Dire Maul=4+5@2", "Stormwind Stockade=6@2", "The Temple of Atal'hakkar=7@2",
    "Karazhan=8@114", "Karazhan Crypts=9@2", "Magister's Terrace=10@2",
    "Molten Core=11@114", "Blackrock Spire=12@2", "The Eye=14@114",
    "Gnomeregan=@nil",
    # The dungeons and raids categories first, by the instance's kind where it is
    # known, both where it is not; any category only when they have nothing.
    "Wailing Caverns=16@2", "Wailing Caverns|dungeon=16@2", "Karazhan|raid=8@114",
    "Karazhan Crypts|raid=9@2", "Molten Core|dungeon=11@114",
    "Hillsbrad Foothills|dungeon=17@116",
    "nolist",
))


def _lfg_steps(opener):
    return ";".join((
        # The stock frame selects the dungeon and searches it itself; the tab is
        # switched by Blizzard's global handler, and no tab button is ever Clicked.
        f"search=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        # Already on Browse: no tab is touched. Unidentifiable: none is.
        "onbrowse=search/search:2/1@frame,n=1,sel=2/1,browse,tabs=0",
        f"unlabelled=window/search:{opener},tabs=0",
        f"localised=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        f"groupbrowser=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        f"twobrowse=window/search:{opener},tabs=0",
        f"beyondtabs=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        f"staleflag=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        f"clickraises=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        f"nohandler=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=panel,tabs=0",
        f"handlerraises=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=panel,tabs=0",
        f"noroute=window/search:{opener},tabs=0",
        f"noselect=search/search:2/1@direct,n=1,browse,{opener},via=handler,tabs=0,called=0",
        f"nodropdowns=search/search:2/1@direct,n=1,browse,{opener},via=handler,tabs=0",
        f"inflight=search/search:sel=2/1,browse,{opener},via=handler,tabs=0",
        # One search each, the frame's: Compat adds none to a search under way.
        f"raisedaftersearch=search/search:2/1@frame,n=1,sel=2/1,browse,{opener},via=handler,tabs=0",
        f"searchedother=window/search:114/@frame,n=1,sel=114/,browse,{opener},via=handler,tabs=0",
        f"dungeonnotzone=search/search:2/6@frame,n=1,sel=2/6,browse,{opener},via=handler,tabs=0",
        f"pair=search/search:2/2+3@frame,n=1,sel=2/2+3,browse,{opener},via=handler,tabs=0",
        f"nomatch=window/window:browse,{opener},via=handler,tabs=0",
        f"noinfo=window/window:browse,{opener},via=handler,tabs=0",
        # The frame's search raised after it had selected; ours raised too.
        f"searcherror=window/search:sel=2/1,browse,{opener},via=handler,tabs=0",
        f"nosearch=window/window:browse,{opener},via=handler,tabs=0",
        f"notabs=window/search:{opener},tabs=0",
        "nowindow=chat/chat:chat=LFG The Deadmines/activate,tabs=0",
        "combat=nil/search:tabs=0",
        "editbox=chat/chat:chat=LFG The Deadmines/activate,tabs=0",
        "openchat=chat/chat:chat=LFG The Deadmines/open,tabs=0",
        "nothing=nil/nil:tabs=0",
        "noname=nil/nil:tabs=0",
    ))


# With the Group Finder module loaded. The same on every client: the stub's Search
# records the ids from whichever argument shape that client takes.
LFG_MODULE_STEPS = ";".join((
    "absent=search/search/1:0,stock=2/1,shown",
    "match=module/module/1:1,2/1,stock=none,hidden",
    "nomatch=module/module/0:1,nil/nil,stock=none,hidden",
    "refused=search/module/1:1,2/1,stock=2/1,shown",
    "throws=search/module/1:1,2/1,stock=2/1,shown",
    "version2=search/search/1:0,stock=2/1,shown",
    "notfunction=search/search/1:0,stock=2/1,shown",
    "combat=nil/module/1:0,stock=none,hidden",
))


# "toggle" in lfgProbe is the probe reporting ToggleLFGParentFrame as each client has
# it: present on the Classic line, absent on Forever.
def _lfg_expected(opener):
    return {
        "lfgMatch": LFG_MATCH,
        "lfgSteps": _lfg_steps(opener),
        "lfgSent": 0,
        "lfgCanFindGroup": 1,
        "lfgModule": LFG_MODULE_STEPS,
        "lfgModuleCanFindGroup": "1/0",
        "lfgProbe": "ok,parent,toggle,search,tabs,categories,activity|"
                    "ok,members,module,addons,strings,dungeons,dungeonrows,match,plan,"
                    "route,state|ok,absent",
        # Wishlist and unsaved lockout only, and nothing where no finder exists.
        "findGroupIcon": "11000000/agrees|00000000/agrees",
    }


for _client, _expected in EXPECTED.items():
    _expected.update(_lfg_expected("panel" if _client.startswith("forever") else "toggle"))
    _expected["maxPlayerLevel"] = MAX_PLAYER_LEVEL[_client]
    _expected.update(LOCKOUT_EXPECTED)
    _expected.update(PROFESSION_EXPECTED)
    _expected["reminders"], _expected["remindersStationCards"] = REMINDERS[_client]
    _expected["remindersFirst"] = REMINDERS_FIRST[_client]
    if _client == "tbc":
        # The Scholomance lab is tagged "classic", so TBC has no station there.
        _expected["professionStations"] = (
            "none,Blacksmithing+Mining,Mining,none,none,none:nil")
        # Legs count on TBC, and the ring with Enchanting 360; head and shoulders,
        # whose enchants come from reputation there, do not.
        _expected["enchantMissing"] = (
            "cloak+chest+legs+main hand,cloak+chest+legs+main hand+first ring,"
            "cloak+chest+legs+main hand,"
            "cloak+chest+legs+main hand/cloak+chest+legs+main hand+off hand,chest,noapi")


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

        # Same on every client; only whether the GetItemIcon global exists differs.
        check(f"{name}.itemIconProblems", probe["itemIconProblems"], "")
        check(f"{name}.hasItemIconGlobal", probe["hasItemIconGlobal"],
              0 if name.startswith("forever") else 1)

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
