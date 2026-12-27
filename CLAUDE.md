# AdventureGuideClassic

A dungeon and raid journal for the Classic-line WoW clients, modelled on retail's
Encounter Journal. One codebase, five TOCs.

This file exists so an agent or a new contributor does not have to re-derive the
architecture by reading everything. It records the things that are **not** obvious from
the code — the patterns that will mislead you, and the conventions that are easy to
break by accident.

## Clients

| TOC | Interface | Client |
|---|---|---|
| `AdventureGuideClassic.toc` | 11509 | Classic Era (also SoD) |
| `AdventureGuideClassic_Classic.toc` | 11509 | Era, packager flavour name |
| `AdventureGuideClassic_BCC.toc` | 20506 | Burning Crusade Classic |
| `AdventureGuideClassic_Mainline.toc` | 16001 | Forever |
| `AdventureGuideClassic_Camelot.toc` | 16001 | Forever, packager flavour name |

`ci/scripts/publish.sh` bumps the version in **every** TOC; never bump one by hand.

## Load order

`Main.xml` is the single entry point and the order in it matters:

1. `Templates.xml`
2. `lib/TomCats/GlobalFacade.lua` — must be first code
3. `Compat.lua` — client detection, before anything that branches on the client
4. `lib/TomCats/Images.lua`, MinimapButton, `DynamicTable.lua`, `Atlas.lua`
5. `services/Services.xml`, `data/Data.xml`, `ui/UI.xml`, `ui/InstanceSelectTemplates.xml`
6. `SlashCommands.lua`, `Bindings.lua`, `Main.lua`, `Probe.lua`, `LayerProbe.lua`

Nothing in step 6 depends on the order *within* it: the slash handlers are closures that
run long after every file has loaded, so a diagnostic added there can go at the end.

## The global facade — read this before writing any file

Every source file starts with:

```lua
select(2, ...).SetupGlobalFacade()
```

That `setfenv`s the file to a shared facade table whose `__index` falls through to `_G`.
Consequences that catch people out:

- Assigning what looks like a global puts it **on the facade, not in `_G`**. That is why
  services can write `LootFilterService = {}` and see each other. If you need a genuine
  global — a slash-command helper, a `/run`-able test function — write `_G.Name = ...`
  explicitly, as `ui/EventToastManager.lua` does for its `TestLevelUpToast` helpers.
- `CreateFrame`, `ScrollUtil`, `CreateDataProvider` and `CreateScrollBoxListLinearView`
  are cached on the facade deliberately, so another addon overwriting those globals
  cannot break us. Use the bare names; they resolve to the cached copies.
- Because of `setfenv`, these files will not load in stock Lua 5.2+ without a stub. See
  *Checking work without the game* below.

## Client detection lives in exactly one place

`Compat.lua` resolves the client once, and is the only file that should read `GetBuildInfo()`
or `WOW_PROJECT_ID` *to decide anything*. Everything else asks it:

- Flags: `Compat.flavor` (`era` / `tbc` / `wrath` / `cata` / `forever` / `retail`),
  `isForever`, `isRetail`, `isTBC`, `isClassicLine`, `isEraClient`, `isVanillaLoot`
  (Era **or** Forever), `tocVersion`
- Season: `GetActiveSeason()`, `HasActiveSeason()`, `IsSoD()`, `IsEra()` — `C_Seasons`
  does not exist on every client, so never call it directly
- Shims: `GetSpellInfo(spellID)` (modern `C_Spell` returns a table, not a list),
  `TabButtonTemplate` (`CharacterFrameTabButtonTemplate` is missing on Forever)
- Events: `RegisterEvents(frame, ...)`, `IsEventAvailable(event)`

The one deliberate exception is `Probe.lua`, the `/agcprobe` diagnostic dump, which
reports `GetBuildInfo()` and `WOW_PROJECT_ID` raw because that is the point of it —
it answers "what does the addon think it is running on", so it must not go through
the layer being checked.

**If you need a new client difference, add an accessor to `Compat.lua`.** Do not add a
build check elsewhere. Detecting Forever needs *both* the project ID and the interface
version, which is exactly the kind of thing that goes wrong when it is duplicated.

## UI components

```lua
local component = UI.CreateComponent("Loot")   -- top of file
-- ...
UI.Add(component)                              -- bottom of file
```

`UI.Init()` calls each `component.Init(components)`, passing the registry, so components
reach each other as `components.EncounterFrame`. `UI.GetComponent(name)` also works.
Register the file in `ui/UI.xml`. By convention `component.Show()` rebuilds and displays
the view.

### Widget types are matched in registration order

`Widgets.GetTypeForContent` returns the **first** type whose `IsTypeFor` passes, and the
order is the order of the `<Script>` lines in `ui/UI.xml`. So two types that both claim a
content table are resolved by load order, not by which fits better.

Keep each `IsTypeFor` narrow enough that only one can match. Testing a key for mere
truthiness is how this goes wrong: `Heading` claimed any table with a `heading` key, so
abilities written `{ spell = N, heading = true }` reached it instead of `Spell` and it
called `SetText(true)`. A heading is its text, so it now requires a string.

`ci/tests/smoke_test.py` asserts both that every ability entry is claimed and that the
claimant is `Spell` or `Ability` — claimed by *something* was not a strong enough check.

## Data shapes that will surprise you

- **An instance table *is* its array of encounters**, and also carries `name`. So
  `for _, encounter in ipairs(instance)` walks the bosses. There is no
  `instance.encounters`. To walk only the bosses this client has, use
  `InstanceService.GetEncounters(instance)` (see *Encounter tags*).
- Loot categories on an encounter: `loot`, `sharedLoot`, `rareLoot`, `veryRareLoot`,
  `extremelyRareLoot`.
- `AdventureGuideNavigationService.GetEncounterLoot([encounter])` returns **item IDs**
  with season and difficulty filtering already applied, defaulting to the selected
  encounter. Pass one explicitly to read another boss without navigating to it.
- `LootFilterService.PassesFilter(lootItem)` is the single gate for what the loot view
  shows. Add a filter there rather than filtering at a call site.
- Wishlist entries are **per character**, keyed `"Name-Realm"` under
  `SavedVariables.Wishlists`.

## Artwork

Two patterns, and both are easy to get wrong:

- **`I` is a path generator, not a table of assets.** `lib/TomCats/Images.lua` gives `I`
  a metatable returning `Interface\AddOns\AdventureGuideClassic\images\<key>.png` for
  *any* key. `I.Anything` is therefore never `nil`, so a typo is a silently blank
  texture rather than an error.
- **Use `Atlas.lua`, not `SetAtlas`.** Retail atlas *names* do not reliably resolve in
  the client atlas database on these clients, even when the art exists. `Atlas.lua`
  keeps hand-recorded entries (tex coords plus size) pointing at a sheet we ship in
  `images/`, and `Atlas.SetAtlas()` applies them. Raw Blizzard texture *file* paths
  (`Interface/EncounterJournal/...`) do work directly and are used throughout.

## SavedVariables

`Main.lua` binds `SavedVariables` to `_G.AdventureGuideClassic_Account` on
`ADDON_LOADED`. **Services load before that happens**, so they follow a Load/Store
pattern: in-memory state is the source of truth and is mirrored into SavedVariables once
it exists. `LootFilterService` is the clearest example. Copy it rather than reading
`SavedVariables` at file scope.

## Events and taint

- `Compat.RegisterEvents` skips events the client restricts. Registering a restricted
  event (`COMBAT_LOG_EVENT_UNFILTERED` on some clients) raises
  `ADDON_ACTION_FORBIDDEN`.
- **`pcall` does not suppress `ADDON_ACTION_FORBIDDEN`.** Wrapping a forbidden call
  changes nothing; the popup still fires. Don't try to pre-warm or prime Blizzard
  journal APIs.

## Line endings

`.gitattributes` stores `*.lua`, `*.xml` and `*.toc` as LF in the repository and checks
them out as **CRLF**; `*.sh` is LF everywhere so CI shebangs work. Any script that
rewrites a file wholesale will turn a one-line change into a whole-file diff. If a diff
looks far too large, `git add --renormalize .` is the fix.

**Everything else has no rule**, so git falls back to whoever's `core.autocrlf` is
running. A Windows checkout has it `true` and writes CRLF working copies; the CI
container's git has it unset and reads that CRLF as genuine content. So a `git add .`
run in the container commits a repo-wide line-ending flip -- thousands of changed
lines with no content change. **Stage named files, never `git add .`, from inside a
container.** A commit whose insertions exactly equal its deletions is this bug.

## Checking work without the game

Most logic here can be verified before it ever reaches a client:

- `luac -p <files>` catches syntax errors.
- To exercise a service, load it with a stub environment. The facade's `setfenv` does
  not exist in modern Lua, so stub it and pass your own `_ENV`:

```lua
local env = setmetatable({}, { __index = _G })
env.SavedVariables = {}
local src = assert(io.open("services/LootFilterService.lua")):read("a")
local chunk = assert(load(src, "LootFilterService", "t", env))
chunk("AdventureGuideClassic", { SetupGlobalFacade = function() end })
env.LootFilterService.PassesFilter(...)  -- the real code, no game needed
```

Anything touching frames, templates or textures still needs an in-game pass, and so
does anything client-specific. Say plainly which of the two a change has had.

### The three gates

```sh
python ci/tests/smoke_test.py      # loads the addon five times, once per client
python ci/scripts/check_globals.py # every global read must be declared
./ci/scripts/lint.sh               # luacheck, 11x on
```

`.github/workflows/ci.yaml` runs all three on every push. They are deliberately
**not** in `main.yaml`: a release has already been decided by the time a `v*.*.*` tag
exists, and a lint nit is not a reason to fail a CurseForge upload.

**`ci/tests/smoke_test.py` is the one to reach for first.** It follows `Script` and
`Include` from `Main.xml`, loads every registered file against `ci/tests/wow_stub.lua`, and
asserts `Compat`'s flags, the loot filter's verdicts and the instance counts -- once
each for `era`, `sod`, `tbc`, `forever` and `forever_old`. The stub owns
`GetBuildInfo`, `WOW_PROJECT_ID` and whether `C_Seasons` exists at all, so a
client-specific change can be checked here instead of on four machines. It needs
`pip install lupa` and exits 0 without it.

Rather than reimplement the facade, the stub **captures** it: `GlobalFacade.lua` loads
normally and the table handed to the stubbed `setfenv` becomes the `_ENV` every later
file loads with. So the addon's own facade is under test, not a copy of it. Anything
loaded that way -- including a throwaway probe chunk -- must be compiled with that
table as its `_ENV`, or `Compat` and the services read as nil.

Two things it does not cover: `ui/`, which additionally needs `ScrollUtil`,
`CreateDataProvider` and `CreateScrollBoxListLinearView` stubbed, and anything whose
behaviour is visual. **If an expectation and the code disagree, suspect the
expectation.** Both times it has fired so far the harness was wrong and the addon was
right.

`.luacheckrc` is not decorative. `lint.sh` leaves the `11x` undefined-global codes
**on**, so it is the enumeration of every name allowed to resolve through the facade
to `_G`. A legitimate new API goes in that list; do not restore the ignore.

### Testing a branch in game

`./ci/scripts/deploy-branch.sh <flavour>` stamps the branch name into the `.toc`
version before packaging, so the in-game addon list says which build is loaded rather
than two builds both reporting the same version. The `.toc` edits are restored on the
way out, including on failure.

## Releasing

Branch to release type:

| Branch | Publishes |
|---|---|
| `develop` | alpha |
| `release/*` | beta |
| `main` | release |

The **tag** decides what the workflow publishes, not the branch: a tag containing
`alpha` or `beta` publishes as that, anything else publishes as a release. The table
above is the convention the tags are expected to agree with.

`ci/scripts/publish.sh <bump> [alpha|beta]` bumps the version across every TOC, commits
and tags **locally only** — its push and `gh release` steps are commented out, so
pushing the tag is a separate, deliberate step. `<bump>` is `major`, `minor`, `patch` or
`none`; `none` keeps the version and only re-stamps the prerelease suffix, while
anything else bumps from the base version with an existing suffix stripped (so `minor`
on `1.8.0-alpha.x` gives `1.9.0`, not `1.8.1`).

### Which number to bump

A pre-release is a pre-release **of** the version it names: `1.8.0-alpha.abc1234` sorts
*before* `1.8.0`. So every alpha cut while 1.8.0 is being built keeps the same base and
only re-stamps the suffix, which is what `none` is for and is the normal case during
development.

The base changes when a new release **starts**, not while one is being built:

| Situation | Bump |
|---|---|
| More alphas toward the release being built | `none` |
| Fixes after a stable release shipped | `patch` |
| Features after a stable release shipped | `minor` |

**Measure the scope from the last stable, not from the last alpha.** A release that took
a dozen alphas reads as nothing but fixes if you compare it with the alpha before it,
while being a large release next to what players actually last received.

The trap this avoids is reaching for `patch` because the recent work was fixes, when the
version those fixes belong to has not shipped yet. Cutting 1.8.1 while 1.8.0 exists only
as an alpha leaves a version number that was never released and understates the release.

So the first question is which versions actually shipped:

```sh
git tag | grep -E '^v?[0-9]+\.[0-9]+\.[0-9]+$'
```

Publish from the branch matching the release type, never from a feature branch.
`develop` and `main` both require a pull request.

### Cutting a stable release

`develop` -> `release/X.Y.Z` -> `main`, never `develop` -> `main`. Each step is small; the
order is what matters, because only the last one is public.

```sh
git checkout -b release/X.Y.Z develop
./ci/scripts/publish.sh none          # strips the prerelease suffix: 1.8.1-alpha.x -> 1.8.1
git tag -d vX.Y.Z                     # publish.sh tags locally; this one belongs on main
git push -u origin release/X.Y.Z
gh pr create --base main --head release/X.Y.Z
gh pr merge <n> --merge --admin       # a merge commit, not a squash
git checkout main && git pull
git tag -a vX.Y.Z -m "Release X.Y.Z"
git push origin vX.Y.Z                # this is the step that publishes
```

Four things that are easy to get wrong:

- **`--merge`, not `--squash`.** The release branch has to stay an ancestor of `main`, or
  the merge-back below has nothing to merge and the histories diverge for good.
- **`--admin` is needed.** `main` requires an approving review and GitHub will not let a
  pull request be approved by its own author, so a solo maintainer cannot satisfy it
  honestly. This is the documented bypass, not a shortcut.
- **The tag goes on `main`'s merge commit**, which is where `v1.7.1` and `v1.8.0` sit.
  `publish.sh` makes one on the release branch; delete it.
- **Nothing is public until the last line.** Branch pushes and merges publish nothing;
  only a `v*.*.*` tag triggers the workflow, which rewrites `## Version:` from the tag
  before building.

### After a stable release ships

Two steps, both mechanical, both easy to forget and both needed before the next piece of
work. They were skipped after 1.7.1 and had to be done later before 1.8.1 could start.

**Merge `main` back into `develop`.** The release's version stamp lives on the release
branch and reaches `main` through the release pull request, so without this `develop` never
sees it and the two histories drift. Done after 1.6.1 (`4a4575b`), skipped after 1.7.1.

The five `.toc` files **conflict on every merge-back**, and always will: `develop` carries
a prerelease stamp while `main` carries the released one, so the `## Version:` line differs
by construction. Take `main`'s side -- recovering that stamp is the point of the merge --
and let the bump below move it on:

```sh
git merge --no-ff --no-commit origin/main
for f in $(git diff --name-only --diff-filter=U); do
    git checkout --theirs -- "$f" && git add "$f"
done
git commit
```

**Resolve and commit the merge before stamping.** `version.sh` rewrites `## Version:` with
`sed`, which has no idea what a conflict marker is: run on a conflicted tree it rewrites
both sides and leaves every `.toc` with two version lines. Check with
`grep -c '^## Version:' *.toc` -- the answer is 1 for each.

**Bump `develop`'s base.** A pre-release sorts *before* the version it names, so leaving
`develop` on `X.Y.Z-alpha` once `X.Y.Z` has shipped leaves it below what players have:

```sh
./ci/scripts/version.sh patch alpha    # -> X.Y.(Z+1)-alpha.<sha>
./ci/scripts/version.sh minor alpha    # -> X.(Y+1).0-alpha.<sha>  if features are next
```

`version.sh` rather than `publish.sh` when only the `.toc` should change: `publish.sh`
also commits and creates a tag.

The distinction that matters: `none` is right *while* a release is being built, and wrong
*after* it has shipped. `1.8.1-alpha.x` is correct on `develop` until `v1.8.1` is tagged,
and below what players have the moment it is.

Who is allowed to approve, merge and publish is a personal delegation rather than a
property of this project, so it is not recorded here — committing it would hand the same
standing authority to anyone else's agent working in a clone or fork. It lives in
`CLAUDE.local.md`, which is gitignored and imported below if present.

@CLAUDE.local.md

## Changing this file

Agents read these instructions and act on them, so an edit here can change behaviour as
surely as an edit to a Lua file — and this is a public repository that accepts pull
requests. Review changes to `CLAUDE.md` with the same care as code, and be suspicious of
any that arrive alongside unrelated changes. Never put credentials, tokens or private
URLs in it.

## Loot and instance data tags

Loot entries carry a client tag, as `filter` or `seasonFilter` -- both keys work and mean
the same thing:

| Tag | Shown on |
|---|---|
| `all` | every client (the default) |
| `era` | Classic Era only, not SoD, not TBC |
| `sod` | Season of Discovery only |
| `classic` | Era and SoD, not TBC |
| `tbc` | TBC only |
| `forever` | Forever (1.60.x) only |
| `noforever` | everywhere *except* Forever |
| `exclusive` | legacy spelling of `sod` |
| `restricted` | legacy: everywhere *except* SoD |

TBC items may also carry `difficulty = "normal"` or `"heroic"`; without it an item shows
on both.

```lua
loot = {
    { id = 872, filter = "era" },                          -- Era only
    { id = 872, filter = "classic" },                      -- Era and SoD
    { id = 27448, filter = "tbc", difficulty = "heroic" },  -- TBC heroic only
}
```

### Encounter tags

A boss (an entry in an instance's array) may carry `filter` too, but **only `forever`
and `noforever` are read** there: a boss only Forever has, and one Forever removed or
merged. Any other value, or none, means the boss is on every client that shows the
instance. Tag rather than delete: Era still needs the boss Forever dropped.

`InstanceService.IsEncounterIncluded(encounter)` is the one decision, and
`InstanceService.GetEncounters(instance)` is the filtered list. **Walk that, not
`ipairs(instance)`**, anywhere a boss is shown, counted or detected: the journal list,
loot, discovery, the tracker, kill detection, map markers, search, suggestions and the
wishlist all do. The deliberate exceptions are the portrait studio, which needs every
boss, and resets, where clearing a boss the client cannot see is harmless.

```lua
{
    name = "Miner Johnson",
    filter = "forever",          -- Forever only
    encounterID = 1234,          -- illustrative; matched by ENCOUNTER_END / BOSS_KILL
    loot = { { id = 273289, filter = "forever" } },
},
```

`optional = true` marks a boss a full clear routinely skips -- summoned, sought out,
or behind an event (Forever's Jarien and Sothos, Isalien, Gahz'rilla). The dungeon
tracker does not wait for it: a run ends, and re-entry counts as a fresh run, with it
still standing. Rare spawns (`classification` containing "Rare") are already treated
that way. A boss that is neither counts, so leave the tag off anything a clear must
include: on a boss that should hold the run open it ends the clock early.

### `side`, for the two faction-locked instances

An instance may carry `side = "Horde"` or `side = "Alliance"`. Nil means either side,
which is everything except **Ragefire Chasm** (inside Orgrimmar) and the **Stormwind
Stockade** (inside Stormwind). `side` is the same tag `QuestService` reads on a quest.

It is read by `SuggestionService` only, and deliberately: the journal still *lists* both,
as retail's Encounter Journal does, and only what the addon **recommends** is filtered.
Suggesting a dungeon the character cannot walk into is the same mistake as suggesting one
they are too low for, which is why it sits beside the `minLevel` check.

Do not tag an instance merely because it is in the other faction's territory —
Gnomeregan, Deadmines and Shadowfang Keep are all reachable by both, and tagging them
would hide content players legitimately run.

Dungeons tag the same way. **Era raids do not tag at all**: all eleven in
`data/Raids/era/` carry a `season` boolean instead and have no instance-level
`seasonFilter`. `ShouldIncludeInstance` in `services/Instance.lua` returns inside its
`instance.season ~= nil` branch, so adding a tag to one of them would have no effect
either. TBC and Forever raids do carry tags, and those work.

The consequence is that nothing excludes an Era raid from a TBC client, which is why
Naxxramas shows on BCC. Tracked in the issues; do not add a tag to an Era raid and expect
it to be read.

## In-game helpers

`/agc` opens the journal. `/run` the rest:

| Helper | Does |
|---|---|
| `AGC_Probe()` | what the addon thinks it is running on |
| `AGC_ProbeEvents()` | which events this client refuses to register (`/agcprobeevents`); raises one real error per restricted event |
| `AGC_ProbeLFG("Wailing Caverns")` | the group finder as Find group sees it: which LFG frames, tabs, members and `C_LFGList` functions exist, the two frames' table and function keys, the Group Finder module and addons, the Browse strings, the categories, the first 15 activities, the Dungeons category's first 30, and Find group's match and plan for the named instance (no argument: the one you are in); opens nothing |
| `AGC_Layer()` | which layer/shard the character is on (`/agc layer`), read off a nearby creature's GUID; no client exposes a layer API |
| `AGC_PreviewQuests("active")` | draw every quest row in that state (`available`, `active`, `completed`; no argument to clear) |
| `AGC_QuestHelp(questID)` | print what an open quest row would say about that dungeon quest (the game's quest id): its detail lines, which carry a pin, and where each prerequisite stands |
| `AGC_Waypoint(1453, 0.5, 0.5)` | mark a point as a quest pin would and open the map there: map id, then x and y from 0 to 1 across and down; no arguments clears the mark |
| `AGC_ProbeWaypoint()` | what this client offers for marking a place: the waypoint calls, the route `Compat` would take and the map canvas; sets and clears nothing |
| `AGC_DebugLootFilter()` | why the selected encounter's loot was filtered |
| `AGC_DebugEnchants()` | each gear slot's verdict for the missing-enchants card, and why |
| `AGC_DebugUpgrades()` | every item the selected instance drops, and why it does or does not count as an upgrade |
| `AGC_ToggleDebug()` | encounter-detection debug printing |
| `AGC_MarkDefeated("Deadmines", "Mr. Smite")` | mark one boss beaten without beating it |
| `AGC_SimulateKill("The Deadmines", "Mr. Smite")` | everything a real kill does: the mark, the split, the journal refresh, then the toast and sound (debounced like a real kill: the same boss again within 5s is recorded but not toasted) |
| `AGC_MarkInstanceDefeated("Deadmines")` | mark every boss in an instance |
| `AGC_ResetInstance("Deadmines")` | clear defeated marks for one instance |
| `AGC_ResetAllEncounters()` | clear them everywhere, raids included |
| `AGC_ResetAllDungeons()` | clear every dungeon, leaving instances you are saved to alone |
| `AGC_SetLeftOff("Hillsbrad Foothills", 32, 3)` | fake the levelling reminder: zone, level, and how many days ago |
| `AGC_ProgressDump()` | every defeat stored for this character, as `Instance\|Boss` |
| `AGC_PreviewTracker("The Deadmines")` | show the dungeon tracker for that instance outside it; no argument goes back to the real one |
| `AGC_StartTrackerRun()` | start the tracker's run clock for the current or previewed instance without a pull; `AGC_MarkDefeated` then records split times |
| `AGC_Wishlist()` | print the wishlist |
| `AGC_CheckEquipped()` | re-run the equipped-item wishlist sweep |
| `AGC_TextDump()` | every overview widget's box, and each text's font string box against the height its string needs; a `...` line is a box shorter than its string |
| `AGC_ModelDump()` | what the model preset asks for next to what the model reports back |
| `AGC_ModelPoke()` | drive each model camera control in turn, two seconds apart, to find which one the client honours |
| `AGC_NpcPreview(id)` | show an NPC model |
| `AGC_PortraitGuide(encounterID)` | print the retail portrait guide entry for a boss |
| `AGC_NpcDisplays()` | the display id behind each npc id in the open instance, as `HAND_PICKED` lines; or pass npc ids |
| `AGC_PortraitShotsClear()` | empty the portrait studio's Shoot all log, `SavedVariables.PortraitShots` |
| `TestLevelUpToast()`, `TestLevelUpToastAt(level)` | level-up toast |
| `TestBossDefeatedToast()`, `TestBossDefeatedToastCustom(name)` | defeat toast |
| `TestWishlistToast()`, `TestWishlistToastCustom(itemID)` | wishlist toast |

## Commit and pull request attribution

Commits and pull request bodies made by an agent carry **no attribution of any kind**.

So: no `Co-Authored-By:` trailer, no `Claude-Session:` trailer, no session URL, and no
"Generated with Claude Code" line.

Session links are not readable without authentication, so they leak no conversation, but
this repository is public and a session identifier is not something the maintainer has
chosen to publish permanently in git history. The rest is simply noise: there is one
contributor, he knows which commits an agent wrote, and the commit author field already
records it.

## Known, deliberate rough edges

`todo.md` is the running list. Two worth knowing before you "fix" them:

- Era raids carry no instance-level `seasonFilter`, only a `season` boolean, and
  `ShouldIncludeInstance` returns inside the branch that reads it. So nothing excludes
  them from a TBC client and Naxxramas shows on BCC. Left alone because fixing it changes
  what live SoD and TBC players see.
- `data/Raids/era/Onyxias_Lair.lua` is intentionally not registered in `data/Data.xml`;
  its data is wrong. There is a note where its `<Script>` line would go.
