# Developing ForeverGearbox

ForeverGearbox is a standalone QoL addon for WoW Forever (Interface 16001). Every feature is a
module of its own Host (`Core/Host.lua`): its settings are on our pages in Blizzard's Options window,
saved in `ForeverGearboxDB` (and `ForeverGearboxCharDB` for per-character keys). It needs no other
addon; a few only add to it (Auctionator's prices, QuestieDB's NPCs).

`SPEC.md` is the scope (read it before adding anything), `NOTES.md` the requirements (R-numbers)
and change log. This file explains how the code is built and how to work on it.

## Layout

| Path | What it holds |
|------|---------------|
| `ForeverGearbox.toc` | Load order: `Locales/`, `Core/` (with `Core/Integrations/`), `Modules/<category>/`, then `Core/Settings/` |
| `Bindings.xml` | The keys players can set in the game's Keybindings (Trinkets, Buff Reminder). The client loads it by itself: it is not in the `.toc`; a change needs a restart |
| `Locales/enUS.lua`, `deDE.lua` | Every visible text, by key, read as `ns.L.KEY`. English is complete; German overrides it |
| `Core/Core.lua` | The shared namespace `ns`. Its header lists every field files share |
| `Core/Kit.lua` | `ns.Kit`: value checks, error reporting (Call, Report), timers, Coalesce, Debounce, AfterCombat, option helpers, item tooltip lines |
| `Core/Diagnostics.lua` | `ns.Kit` too: `/fgb profile`'s timing (Timed, Perf*) and its report (`ns.Profile`), the Troubleshooting Log (Log*), startup costs |
| `Core/Host.lua` | Modules: `ns.Register`, `module.db`, events and hooks, turning on and off, takeover |
| `Core/Mover.lua` | `Kit.EditMode`: our own boxes in Blizzard's Edit Mode to move and scale a module's frame |
| `Core/ItemMarks.lua` | `Kit.NewItemMarks`: icons on the merchant's item buttons (Stockpile) |
| `Core/Version.lua` | Tells players with ForeverGearbox each other's version; says when a newer one is out, also at the next logins |
| `Core/Flyout.lua` | Shared flyout: a line of small action buttons on Blizzard's flyout strip (drawers, Pet Food, Trinkets menu) |
| `Core/Chat.lua` | What the chat modules share (`ns.Chat`) |
| `Core/Integrations/` | What other addons know, nil without them; only read, except its shopping lists: `Auctionator.lua` (`ns.Auctionator`), `QuestieDB.lua` (`ns.QuestieDB`), `Syndicator.lua` (`ns.Syndicator`, mail and alts), `MapPin.lua` (`ns.MapPin`, the game's pin arrow addons show) |
| `Core/Settings/Settings.lua` | What the settings pages list, worked out from what modules declare (no frames) |
| `Core/Settings/SettingsPages.lua` | Gearbox's pages in Blizzard's Options (Settings API); `/fgb`, `/gearbox` (`/fgb profile` hands over to `ns.Profile`) |
| `Core/Settings/OtherAddons.lua`, `SettingsText.xml` | The Other Addons page (the one place other addons are named); the text row template |
| `Modules/<category>/*.lua` | One module per file, in the folder of its settings page (`module.category`): Character, Chat, Combat, Groups, Interface, Items, Professions. Paired files say how they split the work in their header |
| `Data/` | Generated tables (`tools/gen_*.py`); never edited by hand |
| `tests/` | Offline test suite (see below) |

Files share only what `Core/Core.lua` lists on `ns`. Everything else stays `local` to its file.

Module names (saved-data keys) and their files:

| Module | File |
|--------|------|
| `ExtrasBuffReminder` | `Modules/Character/BuffReminder.lua` |
| `GearboxSoulstone` | `Modules/Character/SoulstoneTimer.lua` |
| `ExtrasPetFood` | `Modules/Character/PetFood.lua` |
| `QuestLevelWatch` | `Modules/Character/QuestLevelWatch.lua` |
| `GearboxSpellRanks` | `Modules/Character/SpellRanks.lua` |
| `GearboxTrinkets` | `Modules/Character/Trinkets.lua` |
| `ChatFade` | `Modules/Chat/ChatFade.lua` |
| `ChatInput` | `Modules/Chat/ChatInput.lua` |
| `ExtrasLeaveChannel` | `Modules/Chat/LeaveChannel.lua` |
| `GearboxDotKill` | `Modules/Combat/DotKill.lua` |
| `GearboxExecute` | `Modules/Combat/ExecuteIcon.lua` |
| `ExtrasFiveSecondRule` | `Modules/Combat/FiveSecondRule.lua` |
| `ExtrasInterruptAlert` | `Modules/Combat/InterruptAlert.lua` |
| `GearboxManaCost` | `Modules/Combat/ManaCost.lua` |
| `ExtrasThreatPlates` | `Modules/Combat/ThreatPlates.lua` |
| `ExtrasAutoNeed` | `Modules/Groups/AutoNeed.lua` |
| `ExtrasInstanceLimit` | `Modules/Groups/InstanceLimit.lua` |
| `GearboxLootMethod` | `Modules/Groups/LootMethod.lua` |
| `GearboxPlayerNotes` | `Modules/Groups/PlayerNotes.lua` |
| `ExtrasButtonBag` | `Modules/Interface/ButtonBag.lua` |
| `ExtrasCastBar` | `Modules/Interface/CastBar.lua` |
| `ExtrasDrawers` | `Modules/Interface/Drawers.lua`, `DrawerEditor.lua`, `DrawerPresets.lua` |
| `ExtrasErrorText` | `Modules/Interface/ErrorText.lua` |
| `GearboxMinimapButton` | `Modules/Interface/MinimapButton.lua` |
| `ExtrasPerformance` | `Modules/Interface/Performance.lua` |
| `GearboxTroubleshoot` | `Modules/Interface/Troubleshoot.lua` |
| `ExtrasAmmoCount` | `Modules/Items/AmmoCount.lua` |
| `ExtrasFastLoot` | `Modules/Items/FastLoot.lua` |
| `ExtrasLootLog` | `Modules/Items/LootFeed.lua` |
| `ExtrasMailbox` | `Modules/Items/Mailbox.lua` |
| `ExtrasStockpile` | `Modules/Items/Stockpile.lua` |
| `GearboxGatherSkill` | `Modules/Professions/GatherSkill.lua` |
| `ExtrasSkillUp` | `Modules/Professions/Leveling.lua` |
| `GearboxProfCooldowns` | `Modules/Professions/ProfCooldowns.lua` |
| `ExtrasReagentCount` | `Modules/Professions/ReagentCount.lua` |

## Modules

- `ns.Register(name, description, defaults)` returns the module, never nil (a bad or reused name
  is an error), so module files don't check it. `enabled` defaults to false unless `defaults` says otherwise. Names are saved
  data keys: never rename one (`ExtrasLootLog` is Loot Feed), or players lose their settings.
  A new module's name starts with `Gearbox`; the `Extras` ones and the few without a prefix are
  older and keep their names (the table above says which file is which).
- Fields: `title`, `category` (the window's group: character, chat, combat, groups, interface,
  items, professions; the file lives in the folder of that name),
  `options`, `actions`, `colorRows`, `notice`, `perCharacter`, and the callbacks `OnEnable`,
  `OnDisable`, `OnOptionChanged(self, key, value)`, `IsAvailable`. Set them while the file loads:
  the settings pages are built at ADDON_LOADED.
- Options: `{ key, name, description }` plus `choices` (a dropdown), `min`/`max`/`step`/`format` (a
  slider; `zero` = the text its 0 shows, such as L.SLIDER_OFF), else a checkbox. `requires = key` nests it under another option; `shown = fn(db)` hides
  it; `advanced = true` lists it (and the options under it) only while the module's own Show Advanced Options is on;
  `editMode = true` also lists it in the module's Edit Mode dialog (a click on its box; Core/Mover.lua)
  for options about the frame's look and layout.
- Actions (buttons): `{ name, button, description, fn }`; `description` may be a function returning the
  tooltip's text, asked each time it shows (Track Quests by Level's count).
- Color rows: `colorRows = { { key, name, default, get, set }, ... }` with colors as "RRGGBB";
  each becomes Blizzard's color swatch row under Enable (Threat Plates has the example).
  Mark as advanced what most players never change: exact sizes, sides, per-alert tuning. A module's
  options are listed only while the module is on. `section = <text>` puts an option under that
  subheading in a module with 8 options or more, after the rows without one.
- New: give a new module (`module.added`) or option (`added`) the version it will come out in, e.g.
  `added = "0.5.0"`; it is marked "New" until the player has seen it. Old tags can go after a while.
- Reset Options and Undo Reset are added to every module with options or colors; nothing to declare.
- `module.db` holds the settings, reading the default for anything unsaved. Writing accepts only
  keys named in `defaults`, with each value of the default's type, so a typo errors at once;
  reading a key that is not a default gives nil (module:Print asks for `chat` that way).
- `module:On(event, fn)`, `OnUnit(event, units, fn)`, `Hook(...)`, `HookScript(frame, script, fn)`,
  `OnItemInfo(fn)`: handlers run only while the module is on. Register them in `OnEnable`; Host
  drops them when it turns off. `module:Print(text)` follows the module's Chat Messages option.
- Make Kit timers and item marks while the file loads, not in `OnEnable`.
- Call what Forever always has directly (no `X and X()`, no number standing in for an `Enum`); a name
  the tests lack goes into `tests/stubs/game.lua`. Ask first only for what may really be missing:
  windows loaded on demand, another addon's tables, a global string the UI source doesn't show.
- A module is on when the player wants it, its job isn't left to another addon (`ns.TakenOver`), and
  `IsAvailable` doesn't say false. Host marks it off before calling `OnDisable`.

## Adding a module

1. Read `SPEC.md`: is it in scope? Then create `Modules/<Category>/MyThing.lua` (the folder of its `category`), starting from a small
   module such as `Modules/Interface/ErrorText.lua`:

   ```lua
   -- My Thing: one or two lines on what it does, which frames/events it touches, and its settings.
   local _, ns = ...
   local L = ns.L

   local module = ns.Register("GearboxMyThing", L.MYTHING_DESC, { enabled = true, size = 12 })

   module.title = L.MYTHING_TITLE
   module.category = "interface"

   module.options = {
       { key = "size", name = L.MYTHING_SIZE, min = 8, max = 32, step = 1 },
   }

   module.OnEnable = function(self)
       self:On("PLAYER_TARGET_CHANGED", function() --[[ ... ]] end)
   end

   module.OnDisable = function(self)
       -- Put back anything the module changed.
   end
   ```

2. Add the file to `ForeverGearbox.toc` under its group (before `Core/Settings/Settings.lua`).
3. Add every text key to `Locales/enUS.lua` and `Locales/deDE.lua` (the tests check both have it).
4. Add checks to a file in `tests/checks/<page>/` (the module's settings page; `core/` for Core), or make a new one and list it in `tests/run.lua`.
5. Run the tests, then try it in game. `/reload` picks up Lua changes. A new file needs a full
   restart of the client.

Rules the existing modules follow:

- Never replace Blizzard functions or write to Blizzard's frames and tables. Hook them, and keep
  state and overlays in frames of our own.
- Don't touch protected frames or attributes in combat. Check `InCombatLockdown()` and wait for
  `PLAYER_REGEN_ENABLED` (`Kit.AfterCombat`).
- `OnDisable` puts back everything the module changed.
- A module that guesses what the game hides (a kill, a cost, a threat state, something learned)
  notes the guess and how it turned out with `Kit.Log(module, list, entry)` or
  `Kit.LogCount(module, key)`: they do nothing unless the player turned on the Troubleshooting
  Log. Plain values only, never a secret value and never another player's name or chat; list what
  it notes in the file's header.
- When a module replaces another addon, use `ns.Replaces` so it stays idle while that addon is
  loaded, and `ns.ImportOnce` to take over its settings once.
- Don't add warnings about another addon's feature that merely overlaps ours; report overlaps to
  the developer instead. A notice about another addon only explains why a module waits for it.

## Texts

How texts are written, in `Locales/enUS.lua` and `Locales/deDE.lua`. The tests check plurals and units.

- Counts: a counted word has both forms, `%d |4item:items;` (the game picks by the number before
  it). German needs it wherever English has it.
- Units after a number: `sec`, `min`, `hr`, `ms`, `yd` and `|4day:days;`; German `Sek.`, `Min.`,
  `Std.`, `ms`, `m` and `|4Tag:Tage;`. Only a number on a small icon is shorter (`5m`). In a sentence without
  a number, write the word out ("how many seconds"). A slider with a unit shows it: `format = L.SECONDS`,
  `L.SECONDS_TENTHS` or `L.MINUTES`.
- English lists have a comma before the last "and" or "or" ("food, reagents, and ammo"); German ones don't.
- A description says what the option does, in one or two sentences, up to about 165 characters in
  English. It starts with a verb and leaves out how it works inside.
- When a module is off, its commands answer with `ns.RefuseOff(module)`, always the same sentence.
- A message says what happened, then what to do, if anything. Talk to the player as "you"; German uses Ihr/Euch.

Chat lines:

- Print through `ns.Say(module, text)` (an answer to the player) or `module:Print(text)` (unasked;
  follows Chat Messages), never `AddMessage`: they put "Gearbox <module>:" first and color `/commands`.
- Unasked lines that can wait go through `Kit.WhenQuiet(module, fn)`: not in combat or on a loading screen.
- Names stand out: `Kit.ItemText(itemID)` for items (a link), `Kit.ClassText(name, class)` for
  characters, `Kit.Gold(name)` for spells, places and NPCs.

## Tests

The tests run outside the game with LuaJIT, on the addon's own Core. Nothing else needs to be
installed.

```bash
luajit tests/run.lua
```

- `tests/stubs/game.lua` fakes the WoW API: frames, events, items, units. It only covers what the
  checks need, so extend it when a new module calls something it lacks.
- `tests/stubs/host.lua` fakes the Settings API and records what modules
  hand the Kit (Edit Mode frames, item marks, map layers, tooltip functions) for the checks.
- `tests/helpers.lua` holds what the check files share (`option`, `noticeShown`, `runUntil`, `deepcopy`).
- In combat (`COMBAT = true`) secure frames, and frames that hold or anchor one, refuse changes as in game;
  any such attempt fails the check file and names the line.
- Game functions a check file replaces are put back after it; other state (settings, bags, the clock) carries over.
- `tests/checks/<page>/*.lua` hold the checks, by settings page (`core/` for Core). Each line prints
  PASS or FAIL. The last line says `ALL PASSED` or `SOME FAILED`, and the exit code is 1 on failure.
  `luajit tests/run.lua --only name,name` runs just those files (after `login`); each runs on its own.

The tests prove logic, not looks. Anything visual, such as anchors, art and fonts, still needs a
look in game.

## Game sources

UI facts in comments refer to Blizzard's interface code for WoW Forever. Browse it in
Gethe/wow-ui-source, on the branch for the Forever client, when you need to check a frame name,
template or event payload.
