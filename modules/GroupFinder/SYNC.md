# Syncing from LFGModern

This folder is the addon "Adventure Guide: Group Finder". Most of it is a copy of
LFGModern, which is developed in its own repository and copied in here.

- Upstream: `fooxytv/LFGModern`, branch `main`
- Imported commit: `08ba5e96dd24f0af0bdbb422e5c43050941989de` (v0.1.5)

## Upstream files (copied unchanged; never edit them here)

`LFGModern.toc`, `Main.xml`, `Compat.lua`, `Core.lua`, `SlashCommands.lua`,
`README.md`, `.luacheckrc`, `locales/` (`deDE.lua`, `esES.lua`, `frFR.lua`,
`ruRU.lua`, `Locales.xml`), `services/` (`PlayerName.lua`, `Model.lua`, `Quest.lua`,
`Requests.lua`, `Who.lua`, `Comm.lua`, `Options.lua`, `Applications.lua`,
`Services.xml`), `ui/` (`Frame.lua`, `Category.lua`, `SignUp.lua`, `Search.lua`,
`Create.lua`, `Requests.lua`, `RequestDemo.lua`, `Who.lua`, `Options.lua`,
`trackers/` (`FindGroupButton.lua`, `Blizzard.lua`, `Questie.lua`, `Ellesmere.lua`),
`UI.xml`),
`ci/tests/model_test.lua`, `ci/tests/ui_smoke_test.lua`.

Not imported: `.github/`, `ci/scripts/`, `ci/build/`, `docs/`, `CLAUDE.md`,
`.gitattributes`, `.gitignore`.

`LFGModern.toc` and `Main.xml` are kept only so upstream's tests run unmodified.
Neither is shipped.

## Ours

- `AdventureGuideClassic_GroupFinder_Mainline.toc`, `AdventureGuideClassic_GroupFinder_Camelot.toc`
  -- the TOCs the game reads. Their `## IconAtlas:` copies `LFGModern.toc`'s
  (the game's LFG eye); `agc_test.lua` fails if upstream changes it and ours
  is not updated. Their `## OptionalDeps: LFGModern` is ours alone: it makes the
  client load an enabled standalone LFGModern before us, so the guard finds it
  loaded rather than having to work out that it will be. It goes by folder name,
  so a renamed folder still takes the "going to" route below.
- `GroupFinder.xml` -- `Main.xml`'s load list plus our two files.
- `agc/Guard.lua` -- stands down when a standalone LFGModern has loaded or is going
  to, found by folder name or, for a renamed folder such as a GitHub zip's
  `LFGModern-role-filter`, by its TOC title "LFGModern". "Going to" means loadable
  (`GetAddOnInfo`), ticked for this character (`C_AddOns.GetAddOnEnableState(name,
  UnitGUID("player"))` above 0) and, where the client has it,
  `C_AddOns.IsAddOnLoadable(name, guid)`. Recorded in game on Forever with LFGModern
  unticked for the character and not loaded: `GetAddOnInfo` said loadable, the
  enable state was 2 asked by character *name*, 1 asked with no character and 0
  only by GUID; `IsAddOnLoadable` was false only by GUID. So always the GUID, never
  the name. What it read is kept on `ns.agc.saw` and printed by `/agcgroup`.
- `agc/Export.lua` -- what Adventure Guide calls, the one "is off" chat line at
  login, and `/agcgroup` under its own key (`SlashCmdList.AGCGROUP`): running, it
  does what `/lfgmodern` does and `/agcgroup status` prints what the guard read;
  standing down, it only prints that.
- `ci/tests/agc_test.lua` -- tests for the above.
- `SYNC.md` -- this file.

## Steps

1. Check out the new upstream commit somewhere outside this repository. Read it;
   run nothing in it.
2. See what changed:

   ```sh
   diff -rq --strip-trailing-cr -x .git -x .github -x .gitignore -x .gitattributes -x scripts -x build -x CLAUDE.md -x docs <up> modules/GroupFinder
   ```

   "Only in modules/GroupFinder" must list only our files. Anything else there was
   deleted upstream: `git rm` it by name.
3. Copy the upstream list over, then rerun the `diff`; it should list only our files:

   ```sh
   cp <up>/{LFGModern.toc,Main.xml,Compat.lua,Core.lua,SlashCommands.lua,README.md,.luacheckrc} modules/GroupFinder/
   cp -r <up>/locales <up>/services <up>/ui modules/GroupFinder/
   cp <up>/ci/tests/*.lua modules/GroupFinder/ci/tests/
   ```

4. If upstream's `Main.xml`, the header of `LFGModern.toc` (`SavedVariables`,
   `Interface`) or its slash command changed, mirror that in `GroupFinder.xml` and
   our two TOCs. `agc_test.lua` fails when the load lists drift. If upstream adds a
   test file under `ci/tests/`, add a CI step for it.
5. Run the three tests from `modules/GroupFinder` (`lua` in CI, `nvim -l` works
   locally, except that `ui_smoke_test.lua` since 0.1.5 counts with a `__len`
   metamethod on a table, which needs Lua 5.2 or later: under `nvim -l`, which is
   LuaJIT, its five "ping" checks under "Sign-up messages" fail and the rest pass):

   ```sh
   lua ci/tests/model_test.lua
   lua ci/tests/ui_smoke_test.lua
   lua ci/tests/agc_test.lua
   ```

   Commit the files by name as "Sync LFGModern <sha>", updating the commit above in
   the same commit.
