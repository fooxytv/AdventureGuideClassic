# tools/

## atlasloot_tool.py

Fills and audits boss loot in `data/` against a local AtlasLootClassic checkout.

### Setup

Expects **AllAtlasLoot** as a sibling checkout of this repo:

```
workspaces/home-projects/
  AdventureGuideClassic/     <- this repo
  AllAtlasLoot/              <- https://github.com/hobbs11/AtlasLootClassic (or your fork)
```

Override via `AL_ROOT` / `AG_ROOT` at the top of the script.

### Usage

```bash
python tools/atlasloot_tool.py audit    data/Raids/tbc/Sunwell_Plateau.lua --prefer tbc
python tools/atlasloot_tool.py generate data/Raids/tbc/Sunwell_Plateau.lua --prefer tbc
python tools/atlasloot_tool.py apply    data/Raids/tbc/Sunwell_Plateau.lua --prefer tbc
python tools/atlasloot_tool.py apply    data/Raids/tbc/Sunwell_Plateau.lua --prefer tbc --force
```

- `audit` — report per boss what AtlasLoot has that we don't, and vice versa.
- `generate` — print the loot arrays without touching the file.
- `apply` — write them in. By default only fills bosses whose `loot` is still the
  empty `{}` placeholder, so it can't clobber curated data.
- `--force` — also overwrite non-empty loot blocks. Existing ids survive only if
  they pass the gear filter *and* AtlasLoot lists them in that instance's
  unassigned pool (Trash, Patterns). An id parked on the wrong boss is dropped.

`--prefer` is inferred from the path (`tbc` for `data/**/tbc/**`, else `all`).

Bosses are joined on `encounterID == AtlasLoot npcID`, falling back to name. Where
the guide models an encounter differently from AtlasLoot (Karazhan's Opera Hall,
Black Temple's Reliquary of Souls) the `ALIASES` table maps it across.

### Gear filter

Only real, equippable gear goes into the guide. An item is kept when it is a
tier-set token (AtlasLoot `Token.lua`, `type = 6`) **or** it is a Weapon/Armor
class item of common quality or better with a real inventory slot.

That deliberately excludes greys, Badge of Justice and other currency,
recipes/designs/patterns, quest and attunement items, and fishing junk.

## forever_loot_tool.py

What WoW Forever drops from the original dungeons and raids that the Era data does
not list, and which bosses Forever has that we lack. It writes a report and a JSON
file for an apply step; it never touches `data/`.

```bash
python tools/forever_loot_tool.py run --out <dir>        # fetch what is missing, then report
python tools/forever_loot_tool.py fetch --refresh        # a new build: re-read the build list
python tools/forever_loot_tool.py fetch --refetch-missing  # retry tooltips that named no dropper
python tools/forever_loot_tool.py report --out <dir>     # offline, from the cache only
python tools/test_forever_loot_tool.py                   # tests for the parsing and the diff
```

`report.txt` is for reading: per instance, Forever's boss list against ours, the new
items per boss with drop chance, items of ours whose Forever tooltip names another
dropper, and counts of items with no dropper. `additions.json` is the same per data
file: `additions` (boss name to `{id, name, chance}`), `foreverBosses` (each with its
`encounterID`, `order` and our matching encounter or `null`, plus npc ids, level and
type for the ones we lack), `oursNotInForever` and `suspects`.

Everything downloaded is cached under `tools/.cache/forever_loot/` (gitignored), so a
rerun makes no requests and produces the same output. Point `FOREVER_LOOT_CACHE` at
another directory to keep it elsewhere. Requests go at most three at a time (`--jobs`),
each worker waiting 0.2 s before a request (`--delay`), with retries and backoff;
Wowhead's DNS blips are routine. After 25 failures in a row (`--max-failures`, 0 to
disable) the fetch stops with a message instead of recording thousands; rerun `fetch`
once the site is back, and what was already downloaded is kept. The build used is the
highest version in the build list, and NPC search files are named with a short hash of
the name (an older cache's search files are simply fetched again).

### Where the data comes from

Forever ships no Journal tables, so nothing says "this boss drops this item":

| Source | Gives |
|---|---|
| wago.tools `Item`, `wowf` vs `wow_classic_era` | new gear: Weapon/Armor ids Forever has and Era does not |
| wago.tools `DungeonEncounter` (`wowf`) | each map's boss list, ordered, with encounter ids |
| wago.tools `Achievement`/`CriteriaTree`/`Criteria` | the Forever raids' boss lists and npc ids |
| `nether.wowhead.com/forever/tooltip/item/<id>` | "Dropped by" and "Drop Chance" |
| `www.wowhead.com/forever/search/suggestions-template` | npc ids for a boss name |
| `nether.wowhead.com/forever/tooltip/npc/<id>` | level, type, classification, subtitle |

**A tooltip names only the top dropper.** An item two bosses share is credited to
one of them, and an item Wowhead has not seen drop names nobody. Level-60 and raid
coverage is thin for exactly that reason; `--refetch-missing` is how a later run
picks up what Wowhead has learned since.

**The two Forever raids were also cross-checked by hand against AtlasLoot.** Hyjal
Summit and The Barrow Deeps were compared boss by boss with AtlasLootClassic Continued
(All Forever Loot), file `AtlasLootContinued-Forever_13392.zip`, version 13392 of
2026-12-27, and the gear and tier tokens it lists that no Forever tooltip contradicts
were added. This tool does not read AtlasLoot; rerun that comparison by hand.

**Only normal-difficulty encounters count.** Blackfathom Deeps, Gnomeregan and
Sunken Temple also carry their Season of Discovery raid encounters in the same map
(difficulties 198, 201, 215).

**The Forever raids had no `DungeonEncounter` rows before build 1.60.1.71619.** Until
then Hyjal Summit (map 2981) and The Barrow Deeps (3052) were listed only by their
"Defeat the following encounters in ..." achievements, whose criteria are creature
kills (npc ids) or encounter ids. That fallback remains for a map with no rows. The
rows name some fights differently from the achievements ("Priestess of the Eclipse"
for Anara Chillwind). Our encounters use the rows' names, and `MEMBERS` points the
boss a tooltip or achievement names at the fight. A boss of ours with no
`encounterID` is not seen by the parser at all, so give every encounter its id.

### Matching a dropper to a boss

By name first, normalised. Then, per instance file:

- `MEMBERS` maps the creatures of a multi-NPC fight to the fight: Ring of Law, The
  Seven, Lost Dwarves, Edge of Madness, Silithid Royalty, Twin Emperors, the Four
  Horsemen, Gyth for Rend, and Hyjal's Council of Thorns and Time-Lost Battalion.
- `RENAMES` maps a `DungeonEncounter` name to ours where they are the same encounter
  (`Geilhast` and `Gelihast`, `The Seven` and `Chest of The Seven`).
- A name joined by "and" or "&" is split, so Jarien or Sothos finds "Jarien and
  Sothos" and Forever's separate Weaver finds our "Weaver and Dreamscythe".
- A dropper with three or more new items that still matches nothing is looked up
  by npc id and matched against the ids the achievements and our `npcs` fields
  carry. That is how "Bandalar, Summit Guardian" finds the achievement's "Bandalar"
  and Valdrus Blackthorne finds "The Wild King". The report lists every such match.

Only uncommon and better is proposed, and never an item already listed under that
boss with a tag Forever shows, so applying `additions.json` and rerunning proposes
nothing. An item already listed under a different boss, or under the right boss with
a tag Forever hides, is reported instead of proposed.

The instance list is `INSTANCES`, explicit because `mapID` in the Era files is not
always a map id (Scarlet Monastery says 1004). Forever's own dungeons are indexed only
so that their bosses' drops are recognised; they are curated by hand already.

## gen_tier_tokens.py

Regenerates `data/TierTokens.lua` from AtlasLoot's `Token.lua`:

```bash
python tools/gen_tier_tokens.py
```

Maps each tier-set token to the item every class trades it for. A token has no
appearance of its own, so `TierTokenService` uses this to dress the character in
the piece the token actually grants. The loot entry still shows the token.

Re-run it whenever the AllAtlasLoot checkout is updated.

## gen_creature_models.py

Corrects `npcs` in the encounter data and regenerates `data/CreatureModels.lua`:

```bash
python tools/gen_creature_models.py [--dry-run] [--skip path ...]
python tools/gen_creature_models.py --models-only   # leave npcs alone
```

`--models-only` regenerates the display table and touches no encounter data, which
is what to use when the point is the models: the `npcs` pass rewrites dozens of
lines across the data files and does not belong in a change about something else.

Both outputs join on `encounterID`, the one field in our data that is reliable.
Much of `npcs` was a placeholder (`{2135, 12456, 12314}`) copy-pasted across 156
encounters; where AtlasLoot knows the boss, the real npc ids replace it, and
where it doesn't, the placeholder is cleared rather than left to mislead.

Display ids are keyed by encounter, not by npc, because AtlasLoot lists one
`DisplayIDs` entry per distinct creature while `npcID` also carries the heroic
copies — 68 entries have mismatched counts, so zipping them by index would
attach the wrong model to half the heroic encounters.

Use `--skip` to leave files with uncommitted work alone.

### Where AtlasLoot has no model

AtlasLoot carries no `DisplayIDs` for about a quarter of the encounters we ship, and
those bosses opened the model viewer on an empty frame with nothing to say why — 65
of them, Ghamoo-ra and Mekgineer Thermaplugg among them. They are filled in from
`npc_models.tsv`, the CMaNGOS Classic world database, by three joins:

| Join | Fills |
|---|---|
| `encounterID` as an npc id, **name agreeing** | 24 |
| the encounter's own `npcs` list | 3 |
| the boss's name, when it picks out exactly one creature | 2 |

The first works because **Era encounterIDs are vanilla npc ids** — Ghamoo-ra is
encounter 4887 and npc 4887.

**The name has to agree, and that is not belt and braces.** Only Era numbers its
encounters that way; SoD and Forever use a different scheme that lands in the same
range, so City of Dalaran's Arcane Anomaly is encounter 3298 and npc 3298 is
Gabrielle Chase. Taking the id on trust fills the table with confidently wrong
models — an Adder for Mana Devourer, a goblin called Nogg for Bjork — which is
worse than the empty frame it set out to fix, because nothing about it looks broken.
Twenty-four such collisions are rejected on exactly this check.

Agreement allows one loosening: a paired encounter is named for both creatures but
numbered for one, so "Weaver and Dreamscythe" matches npc 5721, Dreamscythe. Either
half of an `and` counts. Nothing looser, or the collisions come back.

That leaves 15, all invented content with no creature in a Classic database: Demon
Fall Canyon's six, Karazhan Crypts' six, Atrexis the Grave Knight, Alexei the
Beastlord, and Reliquary of Souls, which is two spirits and has no single model at
all. Those need a display id by hand.

New display ids arrive without a measured height and fall back to a neutral camera
distance, so `creature_heights.tsv` is worth regenerating after a run like this.

### creature_heights.tsv

`displayID <TAB> height`, the model height in world units, used to pull the
camera back for large creatures. Heights span roughly 0.9 (Pusillin) to 66
(Supremus), so no single camera framing suits every model.

Computed from the game's own tables, exported by wago.tools:

```
height = (CreatureModelData.GeoBox_5 - CreatureModelData.GeoBox_2)
       *  CreatureModelData.ModelScale
```

`CreatureDisplayInfo.CreatureModelScale` is deliberately **not** applied. It is
what the game multiplies a creature by when spawning it in the world, but the
model frame renders the base model without it, so including it pulled the camera
back by up to 7x on creatures like Hakkar and Supremus. Measured against 78
hand-tuned presets, dropping it improves the fit from 0.699 to 0.595 rms in log
space.

To rebuild after adding encounters, download both tables for a current build and
re-join them on `CreatureDisplayInfo.ModelID`:

```
https://wago.tools/db2/CreatureDisplayInfo/csv?build=<build>
https://wago.tools/db2/CreatureModelData/csv?build=<build>
```

Build ids come from `https://wago.tools/api/builds`. The Era build only covers
Era creatures, so TBC displays need a later Classic build as well; the committed
file was built from `5.5.4.68806` with `1.15.9.68808` filling the gaps. Forever's own
displays come from the `wowf` product, `1.60.1.70862`.

The camera curve itself lives in `services/CreatureModelService.lua`, not here —
tune `BASELINE_HEIGHT` there rather than regenerating this file.

## gen_instance_levels.py

Writes `minLevel` and `levelRange` onto every instance, from AtlasLoot's
`LevelRange`:

```bash
python tools/gen_instance_levels.py            # report the join, write nothing
python tools/gen_instance_levels.py --apply    # write it in
```

56 of 67 instances resolve. The eleven that do not are Forever's own, which
AtlasLoot has never heard of; they ship without a range rather than with a guess.

**Joined on the name, never on an id.** `instanceID` and `mapID` mean opposite
things in the two halves of `data/` — Era files are journal-id/map-id, TBC files
are the reverse, Forever files carry `mapID` alone. Joining on `mapID` matches 27
of 67 and puts three of them on the wrong instance.

Two wrinkles the script handles and the docstring explains at length: AtlasLoot
splits Scarlet Monastery, Dire Maul and Blackrock Spire into wings, and its
current Classic file has replaced Blackfathom Deeps, Gnomeregan and Sunken
Temple with their Season of Discovery *raid* entries. The pre-SoD copy on the
checkout's TBC branch still has the dungeons, so `Dungeons/` reads that one and
`Raids/` reads the newer — which is why Blackfathom Deeps reads 24–32 as a
dungeon and 25–40 as a raid.

## gen_npc_meta.py

Gives the boss portrait tooltip its second line — "Level 19 Humanoid Elite" — by
writing `level`, `creatureType` and `classification` onto each encounter.

```bash
python tools/gen_npc_meta.py extract <classicmangos.sql> <tbcmangos.sql>
python tools/gen_npc_meta.py apply [--force]
python tools/gen_npc_meta.py report
```

`extract` needs the CMaNGOS world dumps; `apply` reads only the checked-in
`tools/npc_meta.tsv`, so a normal run needs neither the 85MB of SQL nor the
network. Re-extract only when encounters are added.

    https://github.com/cmangos/classic-db  (GPL-2.0)
    https://github.com/cmangos/tbc-db      (GPL-2.0)

A creature's level, type and classification are server-side in this era: the
client learns them from the unit in front of it, the journal has no API for
them, and `Creature.db2` ships empty. wago.tools cannot stand in — its Era
`Creature.db2` has one row, and retail's covers 8 of our 361 encounter ids and
carries no level at all.

**The name has to agree before a row is accepted.** Our `encounterID` is an npc
id, but Forever numbers its own bosses in the vanilla range: Witherfang in the
Ruins of Lordaeron is 3353, which in classic-db is Grezz Ragefist, a level 60
Humanoid in Orgrimmar. So a dump is only consulted for the matching folder, the
name must match, and every rejection is printed. That guard found Shirrak the
Dead Watcher carrying 17371 — a Shadowmoon Warlock — instead of 18371.

`ALIASES` carries the encounters the guide models as one fight and the database
as several, naming the combatant whose stats stand for it. Fights whose id
points at an announcer rather than a fighter are left out: Blackrock Depths' Ring
of Law resolves to the herald on the balcony, Karazhan's Opera Hall to Barnes.

## gen_portrait_guides.py

Writes `data/PortraitGuides.lua`: per encounterID, the retail Encounter Journal
portrait of a creature sharing the boss's model, for the studio's guide overlay
and for `make_bossportrait.py auto --guides` (see *Framing like retail*).

```bash
python tools/gen_portrait_guides.py <matches.json>
python tools/gen_portrait_guides.py <matches.json> --out <scratch>/PortraitGuides.lua
```

`matches.json` is the matching run's report (not in the repo), keyed by
encounterID, each boss with its retail candidates. One candidate per boss is
kept, by how its model was matched, best first: `display` (same display id),
`name` (same boss name), `skin` (same model and skin), `model` (same model, or
retail's HD remake of it, after a plain match), `race` (same humanoid race body:
framing only) and `family` (the same kind of creature: a pose guide at best).
An unknown kind refuses rather than guessing its rank. Keys with no encounterID
and bosses with no candidate are skipped.

The portrait's `name` is the listfile's path, which is all lower case, given
back the retail creature's capitals when the two agree once punctuation is
dropped (`ui-ej-boss-skycapn kragg` -> `UI-EJ-BOSS-Skycapn Kragg`, the NAS
spelling); otherwise the listfile's own spelling stands. `--guides` finds the
file in any case either way.

Entries already in the output for encounters the matches do not cover are kept
exactly as written, comment included -- Plunder's guide is a seed, since the
matching skips bosses that already have art. To keep a hand entry for an
encounter the matches do cover, put "override" in its trailing comment
(`-- Bjork, override: frames him better`). Everything else the matches cover is
rewritten, so a second run on the same input changes nothing.

### Guide catalog and the average guide

Two more outputs from the same tool, for bosses the matching found no guide for:

```bash
python tools/gen_portrait_guides.py --catalog <ej-boss.csv> --names <JournalEncounterCreature.csv>
python tools/gen_portrait_guides.py --average <folder of UI-EJ-BOSS-*.blp>
```

`--catalog` writes `data/PortraitGuideCatalog.lua`: every retail journal
portrait, `{ file, name, boss }` sorted by boss, for the studio's guide picker.
`<ej-boss.csv>` is the `id;path` lines of the community listfile under
`interface/encounterjournal/ui-ej-boss-*`; `--names` (retail's
`JournalEncounterCreature` table) gives the creature each file shows, else the
file name does. The default art is left out, and so is everything at or above
`CATALOG_MAX_FILE_ID` (1,000,000) in the generator: ids are allocated in the
order art was added and the clients ship old art. That cut rests on four data
points (607729, 607761 and 607805 load, 5875512 does not), not on any client's
files, so check a picked guide in game.

`--average` reads the catalog, finds each portrait in the folder by name
(BLP or PNG, any case), sizes it to 128x64 as `like_crop` does, averages their
alpha into a coverage map, smooths it and writes `images/PortraitGuideAverage.png`
(512x256, 4x, since the studio draws it about 3.6x): white contour lines of that
map, the studio's fallback guide. A crisp line is where half the portraits reach
(a typical boss), a fainter one where 90% do (what every boss fills), a faint
outer one where 10% do, and a very light fill sits inside the first.
Portraits missing from the folder, or not 2:1, are left out and the count is
printed.

An in-game pick is stored as `PortraitGuidePicks = { [encounterID] = fileID }`
in the SavedVariables file. `make_bossportrait.py auto --guides DIR` reads it,
looks the file id up in the catalog (`--catalog-file` to read another), and
uses that portrait instead of the generated guide for the boss, trusted for the
`like` candidate. A pick whose portrait is not in DIR, or whose id is not in the
catalog, is noted in the row title on the sheet and the run carries on.

## item_meta.tsv

The filter reads item quality/class/slot from `tools/item_meta.tsv`:

```
itemID <TAB> quality <TAB> classID <TAB> equipSlot <TAB> name
```

`classID` is `-1` when the item has no subclass line (trinkets, rings, cloaks);
`equipSlot` is empty for anything not equippable. Sourced from
`https://nether.wowhead.com/tbc/tooltip/item/<id>` — note `www.wowhead.com`
returns 403 to scripted requests, so use the `nether` host.
It's committed so the tool runs offline and gives reproducible results. To add
ids, append rows; anything missing from the file is treated as not-gear and
dropped, so regenerate before adding a new instance.

## blp2png.py

Converts Blizzard BLP textures to PNG.

The client reads PNG, so this is not needed to *ship* art -- it is needed to *look* at
it. Picking tex coords for an `Atlas.lua` entry means knowing where a piece sits on its
sheet, which cannot be done without seeing the pixels.

```sh
python tools/blp2png.py path/to/sheet.blp -o images/      # convert one
python tools/blp2png.py <art-dir> -r --info               # report size and format only
```

`--info` writes nothing and is usually all that is wanted when deciding whether a
texture is worth shipping at all -- a path reference to art the client already has
costs nothing, and only retail-only pieces need to land in `images/`. It reads only
the 148-byte header, so a sweep over a directory decodes nothing: the pure-Python
DXT decode is about half a second for a 512x512, which adds up over an art folder.
A file whose header is sound but whose pixel data is truncated still reports what it
is, rather than failing.

Handles BLP2 in its three encodings: palettised, DXT1/3/5, and raw BGRA. DXT1 and DXT5
are verified against real files; palettised and BGRA are implemented from the format
and have not had a sample to test against. BLP1 is reported rather than guessed at.

Needs Pillow (`pip install pillow`); no other dependency.

## make_lorebg.py

Builds an instance's lore background -- the picture behind the overview text.

Forever publishes no journal, so its dungeons ship no `UI-EJ-LOREBG-*` art and the
overview falls back to a flat dark panel. Making one by hand in Photoshop is slow and
hard to repeat; it is also unnecessary, because a lore background is a recipe rather
than a composition.

```sh
python tools/make_lorebg.py build <source> CityOfDalaran
python tools/make_lorebg.py build <source> CityOfDalaran --zoom 1.3 --pan-y 0.3
```

`build` writes `images/UIEJLoreBG<Name>.png` and prints the `splash` line to paste
into the instance's data file. The source may be PNG, JPEG or BLP; `--zoom` and
`--pan-x/--pan-y` choose the crop when the default centre is wrong.

Forever's own loading screens are the best sources and are already the right subject:
they live in the client under `Interface/GLUES/LOADINGSCREENS/Camelot160/Main/`, as
2992x1684 painted art. The flat grey bands they are padded with are detected and
trimmed, so the source can be passed as it comes.

### The frame

`lorebg_mask.png` and `lorebg_frame.png` beside the script are the template, measured
from the 179 retail lore backgrounds rather than guessed:

- The canvas is 512x512 and the picture occupies exactly (4, 4)-(394, 340).
- The torn edge is an alpha mask, identical in 99.4% of pixels across all of them.
- The frame is an overlay, which is why `splash` art cannot simply be a screenshot.
  Pixels near the edge barely vary between instances -- a luminance spread of about
  17 six pixels in, against 100 forty pixels in -- so frame and picture separate on
  that spread.

`python tools/make_lorebg.py frame <dir-of-retail-lore-art>` rebuilds both from a
folder of `UI-EJ-LOREBG-*` art. That has been run; it is here so the two templates
are reproducible rather than mystery binaries, and needs running again only if they
are lost.

## make_bossportrait.py

Builds a boss portrait -- the cut-out of the model on the encounter button.

```sh
python tools/make_bossportrait.py worklist              # who still needs one
python tools/make_bossportrait.py worklist --names      # the filenames to shoot
python tools/make_bossportrait.py batch shots/ --wire   # do the lot
python tools/make_bossportrait.py build shot.png LynTheIgnored
python tools/make_bossportrait.py build shot.png LynTheIgnored --tolerance 40 --erode 2
python tools/make_bossportrait.py check images/UIEJBossLynTheIgnored.png --key 242,0,242
python tools/make_bossportrait.py check --all           # every portrait, one line each
python tools/make_bossportrait.py auto shots/ AdventureGuideClassic.lua   # contact sheet
python tools/make_bossportrait.py auto shots/ AdventureGuideClassic.lua --wire
```

`check` measures the three things that go wrong without looking wrong: backdrop
left in the picture, a creature too thin to read, and art sitting behind the boss
name. It also tests the portrait against the standard below and exits 1 if it
misses, with a `[fail]` line per rule naming the measured value and the allowed
range. Run it on anything built from a screenshot.

### The standard, from UI-EJ-TEMPLATE.psd

The template is the maintainer's Photoshop file (kept on the NAS at
`//192.168.1.166/Public/portraits`). It is a 128x64 canvas with **no guides**; what
it holds is one layer per portrait placed by hand -- 60 of them, each a model
exported from the game with its background removed, then sized and positioned on
the canvas. 53 of the shipped PNGs match a layer pixel for pixel. So the standard
is how those layers sit on the canvas, not a rule anyone wrote down.

Measured the way `check` measures a PNG: pixels with alpha above 128, after the
drop shadow every shipped portrait carries. Each limit is the template's own
extreme across all 60 layers, so every placed portrait passes and nothing tighter
is asked.

| Rule | Measures | Allowed | Template range (60 layers) |
|---|---|---|---|
| top | top row of the creature | <= 19 | 0-19, median 6; 16 layers run off the top |
| bottom | bottom row | >= 62 | 64 on every layer: always a bust cut off by the edge; 2 short allowed because portraits cut from retail art stop a pixel or two above it |
| width | creature width | >= 58 | 58-128, median 88 |
| left margin | empty columns on the left | <= 25 | 0-25 |
| centre | centre of the creature's box, x | 42-67 | 42.5-66.5, median 57 |
| coverage | % of the 128x64 canvas that is creature | >= 23 | 23.4-62.1, median 37.7; the low end is the two goblins |
| name | % of the strip behind the boss name (x 109 on) that is creature | <= 15 | not a template extreme: the most any shipped template, retail or hand-placed portrait fills is 10.3 (Plunder's fist), and the side-on raptors sent back as too big filled 22-57 |
| flat top (warning only) | longest straight run on the top row, when that row is below y 0 | <= 16 | 1-16 |

What the template is telling the artist: frame the head and shoulders, not the
body. Crown in the top third, chest running off the bottom edge, at least half the
canvas wide, and sitting left of the middle because the boss name is drawn over
the right-hand side. A horn or an elbow under the name is the template's own
habit and only draws the `[warn]` about the name strip; a head there fails `name`.

Two failures it cannot measure. A head cut off at the neck still has a top row
and a width; Unstable Sentinel fails only because what is left sits one row too
low. A pale fringe from a white backdrop cannot be told apart from light hair by
pixel colour -- the template's blonde layers have more light edge pixels than
Arcane Anomaly's fringe -- so that one still needs eyes.

`flat top` is the weakest rule: a long straight edge on the top row is what a cut
looks like, but horizontal arms or a throne back measure the same way. So it is
printed as a `[warn]` and never fails a portrait or the exit code; look at the art.

`width` and `left margin` stand in for zoom, which a finished PNG cannot show
directly: a waist-up figure framed too far out (Atrexis, Lyn, Shade) is narrow and
sits right. They do not separate that from a slim figure framed correctly --
Katerina the Cleaner head and shoulders is 53 across. So for a bust `auto` sized on
the head (below), whose zoom is the template's by construction, they are warnings
rather than failures; `check` still fails them.

### Shooting one yourself, start to finish

Read this before taking a single screenshot. Everything in it was learned by
getting it wrong first, and none of the failures announce themselves -- a
portrait that is wrong still looks like a portrait.

**1. Open the studio.** `/agc portraits`, in game. Pick the boss from the two
dropdowns. A display id is filled in where the addon knows one; where it does
not, the boss is marked `no model` in red and you need the id before anything
else can happen. Type it in the box.

**2. Pick a backdrop the creature cannot contain.** The `Magenta` / `Green`
button. Magenta suits almost everything -- but it is high red and blue against
low green, and so is a nerubian spider, so magenta read Creeping Malison's legs
as backdrop and no tolerance fixed it. A purple, pink or red creature wants
green. A felguard or anything lime wants magenta.

**3. Frame it.** Zoom, Turn, Lift, Left and Right; the wheel zooms; Shift takes
bigger steps. Fill the white guide box with the creature, crown on the gold
line, **and keep the feet out of shot** -- see the two sections below, which are
the ones that actually decide whether a shot works.

**4. Shoot.** The panel and the guide hide themselves, and the chat line names
the boss and prints the flags that shot wants:

```
[AGC] shooting Creeping Malison (Karazhan Crypts)  --crop 1596,813,648,309 --height 55
```

Screenshots land in the client's `Screenshots` folder as lossless TGA; the studio
sets that while it is open and puts your setting back when it closes.

**5. Build, with the flags from that line.**

```sh
python tools/make_bossportrait.py build "<shot>.tga" CreepingMalison --crop 1596,813,648,309
```

The name takes no spaces and no prefix. Watch the `cleared N% as background`
line: 40-85% is normal, and it says so itself if it is below 2% or above 97%.

**6. Check it, before believing it.**

```sh
python tools/make_bossportrait.py check images/UIEJBossCreepingMalison.png --key 242,0,242
```

This is not optional politeness. A creature covering the plate's top-left corner
once inverted the key completely -- the model removed, the magenta kept -- and
the result **scored better on coverage than the real thing**, because the
backdrop counted as creature. It took a colour check to notice.

**7. Wire and commit.** The build prints the `portrait = I.UIEJBoss<Name>,` line
for the encounter in `data/`, unless `batch --wire` has already done it. Commit
the PNG and the data line together.

### Four rules that cost a day each to learn

**Pass `--crop`, always.** Everything after it crops to the outline of whatever
is not backdrop, so without it a shot framed perfectly inside the guide box is
still cut to the whole creature. Same plate: 18% solid cropped to the creature,
36% cropped to the box.

**Panning the model does not move the portrait.** The tool crops to the outline
and recentres it at x 59, so where the creature stood in the shot makes no
difference at all to where it lands. To move one, make it narrower with
`--height` and *then* move it with `--centre-x`.

**Density is a check, not a goal.** A close-up of a spider's legs measured 51%,
better than anything else shipped, and read as nothing at all. Use the number to
catch a portrait that is too thin, never to choose between two that both read.

**Measure before theorising.** Twice the obvious explanation was wrong and a
histogram gave the real one in a minute: Dark Rider's halo looked unkeyable and
turned out to have a clean valley at tolerance 90, and `--box-alpha` was built
on a theory about bounding boxes that the numbers flatly refused, then reverted.

### The whole job, three steps

1. `worklist --names` prints one filename per boss still on the placeholder id,
   or with no `portrait` line at all. `--wire` below can only repoint an existing
   line, so give one of those a `portrait = 521744,` line first.
2. Shoot those models, saving each under the name it printed. Capitalisation,
   spaces, underscores and apostrophes are all ignored when matching, so
   `lyn_the_ignored.png` finds Lyn the Ignored.
3. `batch shots/ --wire` builds every one into `images/` **and** repoints that
   encounter's `portrait` in `data/`.

`--wire` edits one line per boss and nothing else, preserving the file's line
endings; `--dry-run` shows what it would do first. Files matching no boss on the
placeholder are listed rather than guessed at, so a typo is reported instead of
landing on the wrong encounter.

It writes `images/UIEJBoss<Name>.png` and prints the `portrait` line. The source may
be PNG, JPEG or BLP; art that is already a 128x64 cut-out is taken as it stands, so
retail's own `UI-EJ-BOSS-*` files can be used directly.

### Automatic portraits

The studio's "Shoot all" photographs every boss in an instance twice, once on
magenta and once on green, and logs each shot to `SavedVariables.PortraitShots`.
`auto` turns that folder of anonymous screenshots into portraits, in six steps:

1. **Shoot** in the studio, then `/reload` or log out so the log reaches disk.
   Most models settle facing the right way on their own. One that does not is
   turned once with Turn in the studio, which saves that turn for its model; Shoot
   all then uses the saved turn of each model Turn was pressed on, and leaves the
   rest at their own resting turn -- Zoom or Lift alone saves a pose but not a
   turn. Zoom, lift and pan are fixed.
   Shoot all walks the selected instance's bosses in the browser's current list,
   so with the "Missing only" box ticked it shoots only the bosses still needing
   art (on the placeholder, or with no portrait at all). "Shoot missing" shoots
   just those whichever way the box is set.
2. **Sheet:** `python tools/make_bossportrait.py auto <Screenshots> <SavedVariables>/AdventureGuideClassic.lua`
   pairs each screenshot with its boss by the log, mattes the creature from the
   two plates, cuts three busts (tight, medium, loose) and writes everything to
   `<Screenshots>/agc-auto` (or `--work DIR`).
3. **Look** at `sheet.png`: one row per boss, the three candidates at 3x, the pick
   outlined in gold. A candidate that misses the standard has the rules it failed
   in red and any warning (a flat top) in amber below, and the row title says how
   the matte was made, whether the creature runs off the shot, whether the studio's
   model frame clipped it (a long straight edge along its top or sides), and
   whether the boss needs the studio.
4. **Change** anything you disagree with and look again:
   `auto ... --pick "Overseer Wrex=loose" --pick "The Questioner=none"`. This
   redraws the sheet and wires nothing.
5. **Wire:** `auto <Screenshots> <SavedVariables> --wire` copies the picks into
   `images/` and repoints each `portrait` in `data/`.
6. **Clear the log** once the dungeon is wired: `/run AGC_PortraitShotsClear()`.
   Otherwise the next `auto` processes the old sessions again while their
   screenshots are still in the folder. A boss you have already wired is left
   alone (see *Accepted picks* below), but the sheet is cluttered with it.

If the log has shots but none pairs with a screenshot, `auto` stops and prints
the newest stamps from each side rather than drawing an empty sheet: usually the
wrong Screenshots folder, or a SavedVariables file copied before the `/reload`.

**How the busts are framed.** The template frames head and shoulders: on its 42
humanoid layers the head, crown to chin, takes 20-36 of the 64 rows -- quartiles
24 and 30, median 26.5 -- with the chin at about row 34. Medium is sized to the
median head, tight to the upper quartile and loose to the lower. The chin cannot be
found on a shot's silhouette (shoulder armour rises level with the jaw, so the
narrowest row under the crown is the brow), so the head is taken as 0.135 of the
creature's height from its crown: 0.130, 0.135 and 0.146 on Katerina the Cleaner,
The Questioner and Overseer Wrex. That applies to anything taller than it is wide.
It overstates a short, broad creature's head, so such a bust is then made taller,
and so smaller, until it is no wider than 85 of the 128 columns (96 tight, 77
loose): the template's layers are 57-128 wide, median 85, and Blizzard's Blackrock
Depths male dwarves (Angerforge, Hurley, Thaurissan, Fineous) are 81-85 wide with
heads of 17-22 rows. Wrex's shoulders filled all 128 and his head took 33 rows to
The Questioner's 28; a cap of 100 still left him 103 wide with a head of about 26,
a size larger than those dwarves. At 85 he is 86 wide, head about 19-22 rows. The
Questioner (84 wide, so 85 is the lowest cap that leaves him alone) and Katerina
(53) are untouched. A creature wider than tall -- a beast side on, a spider, a dragonhawk with its
wings out -- has no head to size by, and is sized by its width where the bottom
edge cuts it instead (quartiles 63, 73 and 85 of the template's bottom-row widths).
The crown sits at row 6 and the middle at x 57 either way.

A wide creature's bust is then held to the same 85 (96, 77) as an upright one's,
by the same means: taller, and so smaller, until it fits. Sized on the bottom row
alone, the Shaper's Terrace raptors' head, neck and tail filled 122-128 columns and
their heads sat under the boss name. For a creature side on, the tail is left out
of that width and of the centring, and runs off the edge behind the bust: Cinder is
102 across with nothing past x 102, where it was 128. Nothing looks for the head.
A tail is a run of columns at one end of what the frame shows that are thin (under
a quarter of the frame's height), clear of the bottom edge and in one piece, and
longer than whatever trails at the other end by 15% of what is shown; the head is
taken to be at the other end. So it goes wrong for a creature that is thin for a
long way *in front* and bulky behind -- a long neck or snout held level, a spear
carried forwards -- whose front is then what runs off the frame; pick `loose` or
shoot it by hand. A spider is not misread, because its legs cross each column more
than once, and a creature facing the camera is capped whole (Twilight Commander
Zarmok, 105 to 87). Where nothing short of the whole creature fits -- a robe's hem,
a spider's legs -- the bust is left as it was, since all three variants would
otherwise be the same picture.

The pick is medium if it meets the standard, else tight, else loose, else none --
a boss with no pick is left alone and needs the studio. A boss whose current
portrait already meets the standard is skipped, unless you named it in `--pick`.

**Accepted picks.** `--wire` records every boss it wires in
`tools/portrait_picks.json` (commit it with the art): art key, encounterID, the
variant, whether it was forced with `--pick` or framed on the head, and the hash
of the file it wrote. A recorded portrait counts as passing even where it misses
the standard -- a later `auto` skips it rather than replacing your choice, and
`check` reports it as `accepted (forced)` or `accepted (head-framed)` instead of
FAIL, exiting 0. A head-framed record covers only width and left margin, the two
rules `auto` relaxes for it. The hash ties a record to that exact file, so a
portrait changed since is judged afresh.

Two shot bosses whose names give the same art key (one name in two instances)
would both be wired to `UIEJBoss<Key>.png`, so `auto` refuses that run.

`--wire` shoots, keys and crops nothing. It wires exactly what the latest sheet
showed, and refuses if any candidate file has changed since (each is hashed in
`manifest.json`), so nothing reaches `images/` that you have not seen. It cannot
be combined with `--pick`: change a pick, look at the new sheet, then wire.

### Framing like retail

Forever mostly reuses creature models retail already drew a journal portrait of
-- Plunder is retail's Ancient Stone Keeper -- and that 128x64 BLP is the framing
to copy. Two ways in:

```sh
# one shot, framed like a retail portrait of the same model (BLP or PNG)
python tools/make_bossportrait.py build shot.png Plunder --like "UI-EJ-BOSS-Ancient Stone Keeper.blp"

# a Shoot-all run: each boss with a guide also gets a "like" candidate
python tools/make_bossportrait.py auto <Screenshots> <SavedVariables> --guides <folder of UI-EJ-BOSS-*.blp>
```

Fetch the BLPs from the NAS copy of retail's art, `BlizzardInterfaceArt\Interface\EncounterJournal`.
`--guides` looks each boss's encounterID up in `data/PortraitGuides.lua` (or
`--guides-file`) and the portrait by its `name` in the folder, in any case, as
`.blp` or `.png`. With no data file, no entry or no image, the boss gets the usual
three and the row title says which guide was missing. With one, the sheet gains a
fourth candidate labelled `like <retail boss>` and, beside it, the retail portrait
itself labelled with how the model was matched. `like` is tried first when picking
if the guide is the same creature or name (`display`, `skin`, `model`, `name`);
for a `race` or `family` guide it is tried last, after the usual three. Either
way it can be named in `--pick`. A guide of another size is scaled to 128x64
first; one that is not 2:1 is refused.

**How the framing is matched.** The guide is measured as it ships (no shadow):
the crown (the first row wide enough to be a head, as `auto` finds it), the
centre of mass across, the fill, and whether the bottom edge cuts the creature
(within two rows of it) or it stands clear. The crown always lands on the guide's
crown row and the creature's centre of mass on the guide's. What the guide cannot
say is how much of the creature its crown-to-edge rows are, so the scale is
searched: every crop from the one cutting at the feet down to a tenth of that,
keeping the one whose silhouette overlaps the guide's most, among those that draw
the creature no wider than the guide (two columns' slack). A guide that stands
clear of the edge needs no search: crown to feet takes its crown-to-bottom rows.

**The trade-off.** For the same model in the same pose that is retail's framing
to the row. When proportions differ -- another pose, a remade model, a bigger
weapon -- crown and centre still match but no scale matches everywhere, and the
width rule decides. Overlap alone was fooled by pose: Plunder holds his arms out
where the Keeper's hang, and the best overlap was a crop of his face with the arms
spanning the frame like the Keeper's shoulders. Held to retail's width, he comes
out as wide as the Keeper and cut at the waist like it, but his body reads
smaller, since the arms take the width the Keeper's torso does. A shot posed like
the guide closes that gap; the studio's guide overlay is for lining that up.

### The drop shadow

Every portrait gets one, because every one of the 64 made by hand already had one
and a new portrait without it reads as pasted on rather than placed. `--no-shadow`
opts out.

The numbers were recovered rather than guessed: modelling each shipped portrait as
`opacity * blur(shift(silhouette))` and fitting the four parameters gives the same
answer on all of them, and applying it to a cut-out with no shadow reproduces that
fit exactly.

| | |
|---|---|
| Offset | 4 right, 0 down |
| Blur | Gaussian, radius 3 |
| Opacity | full |
| Colour | black |

Two things to know. It is applied to the finished 128x64 canvas, blurred on a
padded copy so a model touching an edge does not have its shadow eaten there. And
**it doubles if the source already has one**, which nothing can detect — a shadow
is indistinguishable from dark pixels belonging to the creature — so rebuild from
the original shot, never from `images/`.

Retail's own art carries a soft halo of its own, symmetrical rather than offset.
The shadow still goes on, since that halo is not a drop shadow and the result sits
with ours, but it lands a little heavier than on a clean cut-out.

The format, measured from the 59 shipped and confirmed against retail's (also
128x64): the model stands on the bottom edge, fills about 60 of the 64 points of
height and 96 of the 128 across, and centres at x 59 rather than 64.

### Shooting the model

What the script cannot do is produce the model. That still comes from the game,
through the addon's own viewer -- `/run AGC_NpcPreview(id)`.

**Shoot it against a flat colour the model does not contain.** Magenta or green, for
the same reason film uses them. The backdrop is removed by flooding in from the
edges, so a creature sharing the backdrop's colour somewhere in its middle will not
be punched through. The edges are the hard part: an edge pixel is a genuine blend of
model and backdrop, and recovering those is what decides whether the result looks
cut out or looks like it has a coloured rim.

That recovery is a colour-difference key rather than a distance test, because
distance does not work -- half a dark model mixed into magenta still lands far from
magenta, so it reads as pure model and keeps its rim. What shrinks in proportion as
model mixes in is the backdrop's shape: magenta is high red and blue against low
green. That is what is measured. If a rim survives anyway, raise `--erode`.

### Frame the upper body, not the creature

The single thing that decides whether a shot works, and the one that is least
obvious: **shoot the head and upper ribcage, not the whole model.**

A portrait is 128x64 and the tool scales the creature to 61 points tall whatever it
was shot at, so a full-body shot spends that height on legs and thin air. Marrowgar
is the clearest case -- a cage of bone with gaps -- and the numbers are stark. What
counts is how much of its own bounding box a portrait fills with solid pixels:

| | fills |
|---|---|
| the hand-made portraits | 34-55% |
| retail's own | 34-37% |
| full-body shots of the same model | 9-26% |
| the same four shots, cropped to the guide box | 30-38% |

Below about 25% a creature stops reading as itself and becomes scattered specks.
Retail frames the same model the same way, which is worth noticing before deciding
their art is simply better drawn.

**Pass `--height` when the studio prints one.** The tool scales whatever it is
handed to a fixed 61 points, which throws size away: a kobold and an ogre come out
level, and which of two undead looks bigger is decided by how much air happened to
surround them in the shot. The studio draws a gold **crown line** across the guide
box at the height the creature's own measured model height asks for, and prints the
matching `--height` beside the shot. Shoot with the crown on the line and two
creatures the game says are the same size come out the same size, with no race
table anywhere. A creature with no measured height gets no line and no flag.

**Pass `--crop`.** The white guide box in the studio was advice and nothing more
until the two halves were joined: the tool crops to the outline of everything that
is not backdrop, so a shot framed perfectly inside the box was still cut to the
whole creature, legs and all. The studio now prints the box as a pixel rectangle
beside each shot -- `--crop 1596,813,648,309` -- and that rectangle is the framing.
The four Harbinger plates measure 15-25% of their box cropped to the creature and
30-38% cropped to the guide; they are the same four shots.

Cropping above the feet also loses the **ground glow**, which is the other thing
that ruins a shot. A model standing in its own light pools that light on the floor,
and the glow is additive -- it takes the backdrop's colour and keys as creature. On
a green plate it arrives as a lime mass across the bottom third. No tolerance
removes it, because the pixels genuinely are part model and part backdrop; keeping
the feet out of frame is the only thing that works.

One tolerance note. Fire and magenta share red and blue, so a burning model keyed at
the default 48 keeps magenta inside the flames. Harbinger of Sin needed 75.

## make_dungeonbutton.py

Builds an instance's two smaller pictures: the tile in the instance list, and the
round portrait on the overview header.

```sh
python tools/make_dungeonbutton.py build <source> CityOfDalaran
python tools/make_dungeonbutton.py build <source> CityOfDalaran --pan-x 0.5
python tools/make_dungeonbutton.py check <source> TheHallOfThanes
```

`build` writes `images/UIEJDungeonButton<Name>.png` and
`images/UIEJDungeonPortrait<Name>.png` and prints the `thumbnail` and `icon` lines to
paste in. Same sources as `make_lorebg.py`, and the same grey bands are trimmed.

An instance with no `thumbnail` gets a plain dark tile rather than a broken one, so a
missing picture is easy to miss: City of Dalaran shipped without either of these for
three weeks because nothing says anything is wrong.

### The recipe

Recovered from the five tiles that already shipped, by correlating each against its
loading screen **on luminance**. The paintings are each a single hue, so a colour
difference finds nothing and reports art as unrelated when it is a crop of exactly
that picture -- which is what it did at first.

- Everything is cut from the painted band, never the padded file.
- The tile is the **left** of the band, at the tile's aspect, full band height. Left
  rather than centre because these paintings put their subject left of centre, and
  all five that shipped are anchored there. `--pan-x` overrides it.
- The picture occupies (3, 3)-(172, 88) of a 256x128 canvas and is transparent
  outside that. The margin is not decoration: the button draws a frame over the art,
  and art without a margin runs under it.
- The portrait is the centre square of that same crop, at 128x128.

`check` rebuilds art that already ships and scores it against what is there, then puts
the original back. That is how the recipe above was confirmed -- 0.96 on Excavation
Site: Wetlands. The other two score lower because each was hand-nudged by a few
percent of zoom, not because the crop is wrong.

The portrait is masked round at runtime, so it must not also carry tex coords -- the
client errors rather than ignoring one. See commit 642716a, "Crop the art, not the
quad", which is what the tool's own docstring cites.
