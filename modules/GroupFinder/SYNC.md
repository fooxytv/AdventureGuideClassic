# Syncing from LFGModern

This folder is the addon "Adventure Guide: Group Finder". Most of it is a copy of
LFGModern, which is developed in its own repository and copied in here.

- Upstream: `fooxytv/LFGModern`, branch `main`
- Imported commit: `02e8572a9082cea6e056082e7e91607bde72e0a8`

## Upstream files (copied unchanged; never edit them here)

`LFGModern.toc`, `Main.xml`, `Compat.lua`, `Core.lua`, `SlashCommands.lua`,
`README.md`, `.luacheckrc`, `services/` (`Model.lua`, `Quest.lua`, `Requests.lua`,
`Who.lua`, `Services.xml`), `ui/` (`Frame.lua`, `Category.lua`, `Search.lua`,
`Create.lua`, `Requests.lua`, `Who.lua`, `QuestTracker.lua`, `QuestieTracker.lua`,
`EllesmereTracker.lua`, `UI.xml`),
`ci/tests/model_test.lua`, `ci/tests/ui_smoke_test.lua`.

Not imported: `.github/`, `ci/scripts/`, `docs/`, `.gitattributes`, `.gitignore`.

`LFGModern.toc` and `Main.xml` are kept only so upstream's tests run unmodified.
Neither is shipped.

## Ours

- `AdventureGuideClassic_GroupFinder_Mainline.toc`, `AdventureGuideClassic_GroupFinder_Camelot.toc`
  -- the TOCs the game reads. Their `## IconAtlas:` copies `LFGModern.toc`'s
  (the game's LFG eye); `agc_test.lua` fails if upstream changes it and ours
  is not updated.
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
  the name. What it read is kept on `ns.agc.saw` and printed on the "is off" chat
  line by `agc/Export.lua`.
- `agc/Export.lua` -- `/agcgroup`, and what Adventure Guide calls.
- `ci/tests/agc_test.lua` -- tests for the above.
- `SYNC.md` -- this file.

## Steps

1. Check out the new upstream commit somewhere outside this repository. Read it;
   run nothing in it.
2. See what changed:

   ```sh
   diff -rq --strip-trailing-cr -x .git -x .github -x .gitignore -x .gitattributes -x scripts -x docs <up> modules/GroupFinder
   ```

   "Only in modules/GroupFinder" must list only our files. Anything else there was
   deleted upstream: `git rm` it by name.
3. Copy the upstream list over, then rerun the `diff`; it should list only our files:

   ```sh
   cp <up>/{LFGModern.toc,Main.xml,Compat.lua,Core.lua,SlashCommands.lua,README.md,.luacheckrc} modules/GroupFinder/
   cp -r <up>/services <up>/ui modules/GroupFinder/
   cp <up>/ci/tests/*.lua modules/GroupFinder/ci/tests/
   ```

4. If upstream's `Main.xml`, the header of `LFGModern.toc` (`SavedVariables`,
   `Interface`) or its slash command changed, mirror that in `GroupFinder.xml` and
   our two TOCs. `agc_test.lua` fails when the load lists drift. If upstream adds a
   test file under `ci/tests/`, add a CI step for it.
5. Run the three tests from `modules/GroupFinder` (`lua` in CI, `nvim -l` works
   locally):

   ```sh
   lua ci/tests/model_test.lua
   lua ci/tests/ui_smoke_test.lua
   lua ci/tests/agc_test.lua
   ```

   Commit the files by name as "Sync LFGModern <sha>", updating the commit above in
   the same commit.
