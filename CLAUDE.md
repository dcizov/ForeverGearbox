# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

ForeverGearbox is a standalone QoL addon for **WoW Forever only** (Interface 16001); see `SPEC.md`.
It works without any other addon; others only add to it (Auctionator's prices, QuestieDB's NPCs).
It shows no warnings about features that overlap another addon's: overlaps are reported to the
developer in conversation, not in game (the known ones: `dev/overlaps.md`).
`dev/` is private and ignored by git: the old notes and spec (`dev/NOTES-history.md`,
`dev/SPEC-history.md`) hold older in-game findings worth searching; nothing from there goes into
shared files if it says where an idea came from.

Read before non-trivial work:
- `SPEC.md`: purpose, non-goals and scope. Check a new feature against it before building it.
- `DEVELOPING.md`: layout, how modules work, the module template, the rules modules follow.
- `NOTES.md`: requirements (R1, R2, …) and a dated change log of decisions, in-game findings and
  what has not been verified in game. Add an entry when you change behaviour.
- `Core/Core.lua` header: the complete list of what files share on `ns`.

## Commands

Run from this folder. A git repository (main branch), shared on GitHub.

```bash
luajit tests/run.lua
```

Offline test suite (~1000 checks) on the addon's own Core; nothing else needs to be installed. Last
line is `ALL PASSED` / `SOME FAILED`; exit code 1 on failure.

```bash
find Core Modules Locales tests -name '*.lua' -exec luajit -b {} /dev/null \;
```

Syntax check of every Lua file.

```bash
luacheck . -q
```

Unused variables and names the game doesn't have, in the addon's own files (settings: `.luacheckrc`; optional,
needs luacheck installed). Only a summary line when all is well. A game function used for the first time
goes into its `read_globals`, once checked against Forever.

```bash
luajit tests/run.lua --only leveling,mover
```

Just those check files (file names in `tests/checks/<page>/`, no `.lua`), after `login` and any file they build
on (`NEEDS` in `tests/run.lua`). Check files run in the order listed at the bottom of `tests/run.lua`
and **share global state** (module handles, the fake clock, stub tables, `tests/helpers.lua`); each
sets up what it relies on, so each also runs on its own.

Generated data: `Data/RecipeSources.lua`, `Data/VendorPrices.lua` and `Data/AuctionHouses.lua`
(Profession Leveling), made by `tools/gen_recipe_sources.py` and `tools/gen_vendor_prices.py` from the
client's tables and `tools/gen_auction_houses.py` from the installed QuestieDB; `Data/DotDurations.lua`
(DoT Kill Prediction) by `tools/gen_dot_durations.py`, its textures (`Textures/`) by `tools/gen_dot_stripes.py`; never edit them by hand. The old copy of everything cut on 2026-12-17 is in the game's `Interface/ForeverGearbox_backup_2026-12-17`.

In game: `/reload` picks up Lua edits; a new file in the `.toc` needs a full client restart.

## Architecture

- **Load order** (`ForeverGearbox.toc`): `Locales/` → `Core/` → `Modules/<category>/` →
  `Core/Settings/Settings.lua` → `Core/Settings/SettingsPages.lua` (last, so every module has registered). Module order only matters where one
  file uses another's `ns` field (e.g. Stockpile → StockpileWindow → AmmoCount, BuffReminder → BuffReminderButtons/BuffReminderOwn, Trinkets → TrinketsBar, LootFeedRows → LootFeed → LootHistory, Leveling → LevelingPrices → LevelingRecipes → LevelingPlan → LevelingJob → LevelingTrip/Auction → LevelingText → LevelingRows → LevelingPanel). The test runner
  loads files by parsing the `.toc`, so a file missing from it is missing from the tests too.
- **Host** (`Core/Host.lua`): `ns.Register(id, desc, defaults)` makes a module; `module.db` is a
  proxy: writes are strict (only keys in `defaults`, the default's type), reading an unknown key gives nil. Set `options`, `notice`, `actions`, `colorRows`
  while the file loads. Register events/hooks in `OnEnable` via
  `module:On/OnUnit/Hook/HookScript/OnItemInfo`; Host drops them, Kit timers and Kit leftovers on
  disable, and `OnDisable` must restore everything else the module changed. Modules start at
  PLAYER_LOGIN; on/off goes through `ns.SetEnabled`, option changes through `ns.SetOption`.
- **Kit** (`Core/Kit.lua`, `Diagnostics.lua`, `Mover.lua`, `ItemMarks.lua`): shared helpers modules use as `ns.Kit`
  (timers, Coalesce, AfterCombat, Edit Mode boxes, merchant marks).
- **Other addons' data**: `ns.Auctionator` (Core/Integrations/Auctionator.lua: auction and merchant prices, shopping lists),
  `ns.QuestieDB` (merchants and NPC spots), `ns.Syndicator` (counts in the mail and on alts), `ns.MapPin` (the game's pin, which arrow addons show). They only read,
  except `Auctionator.SendList` (writes a shopping list) and `MapPin.Set` (sets the game's pin); the addon readers answer nil without their addon; any module may use them.
- **Module IDs are saved-data keys**: never rename one (e.g. Loot Feed is still `ExtrasLootLog`), or
  players lose their settings.
- **Saved data**: `ForeverGearboxDB.modules[id]` (settings), `ForeverGearboxCharDB.modules[id]`
  (`perCharacter` keys); the rest of `ForeverGearboxDB` (`ns.DB()`) is non-setting state (imports
  done, Button Bag order, …).
- **Settings UI**: Blizzard's own Options window (Esc > Options > AddOns > ForeverGearbox), built
  from module declarations with Blizzard's Settings API. `Core/Settings/Settings.lua` is the model (groups by
  `category`, rows, shown/usable rules; no frames), `Core/Settings/SettingsPages.lua` registers a page per
  group under a first canvas page of ours (intro, Other Addons): proxy settings through the model, options under what they require,
  listed only while the module is on, advanced ones behind the module's own Show Advanced Options, changes in combat applied
  after it. `section` = a subheading (8 options or more); `added = "<version>"` = marked New until seen. `/fgb`, `/gearbox`.
- **Waiting for other addons**: a module that would clash with an installed addon doing the same job
  (see the `.toc`'s OptionalDeps) uses `ns.Replaces` (stay idle while that addon is loaded, show a
  notice) and `ns.ImportOnce` (take over its settings once per account).
- **No credits**: code, comments, texts and docs never say a feature, layout or idea came from
  another addon.
- **Other addons are named in one place**: the Other Addons page (`Core/Settings/OtherAddons.lua`). Nowhere
  else in visible text. A notice about another addon exists only when the module waits for it (a
  replaced addon); plain "X does this too" warnings are never shown in game: tell the developer in
  conversation instead. Such a notice carries `addon` (folder) and `waits`; the module's
  page then shows a "Leave This to <addon>" checkbox while that notice applies (the player decides who
  does the job; `ns.LeftTo`, saved in `ForeverGearboxDB.leaveTo`, default =
  `waits`). `choice = false` keeps a mere note. A setting that needs another addon gets `shown` so it is
  listed only while that addon is installed.
- **Texts**: every visible string is a key in `Locales/enUS.lua` read as `ns.L.KEY`; `deDE.lua`
  overrides it. The tests check every enUS key exists in deDE.
- **Tests**: `tests/stubs/game.lua` fakes the WoW API as globals and covers only what checks need;
  extend it when a module calls something new. `tests/stubs/host.lua` fakes the Settings API and
  records what modules hand the Kit. Helpers available to checks:
  `check`, `fire` (module events), `gameEvent` (raw frame OnEvent), `runTimers`,
  `enable`/`disable`, `option(m, key)`. Tests prove logic, not looks. A protected frame changed in
  combat fails the check file (`BLOCKED`); game functions a file replaced are put back after it.
- **Blizzard source**: UI facts in comments refer to Gethe/wow-ui-source on the Forever branch;
  check frame names, templates and event payloads there, and API signatures/secrecy in the target
  client's generated docs (the `wow-addon-dev` skills).

## Taint safety (always applies)

Taint gets the addon named in the client's error and disabled first. In all Lua/XML here:

- Never automate a decision the security model reserves for the player.
- Never write to anything Blizzard owns (frames, tables, globals, mixins). Keep state in our own tables.
- Never replace a Blizzard function or method. Use `hooksecurefunc` / `HookScript`.
- Avoid calling Blizzard Lua that stores state; prefer `C_*` APIs and our own code.
- Guard every `Show`, `Hide`, `SetPoint`, `SetSize`, `SetParent` and `SetAttribute` on a frame that is or may be protected with `InCombatLockdown()`; queue changes until `PLAYER_REGEN_ENABLED`.
- Check `IsForbidden()` before touching a tooltip or any frame we do not own.
- No `COMBAT_LOG_EVENT` / `COMBAT_LOG_EVENT_UNFILTERED`.
- Never guess an API signature or its secrecy: check the target client's generated documentation.
- Test under restrictions (combat, instances, taint log) before shipping.

Full rules and review checklist: the `wow-addon-taint-safety` skill.
