# ForeverGearbox

## Purpose

Small quality-of-life features for WoW Forever, each its own module that can be turned on or off,
with settings in Blizzard's Options window. It works on its own; a few other addons, when
installed, only add to it (Auctionator's prices, QuestieDB's merchants and NPC spots, Syndicator's
counts on alts and in the mail).

## Non-goals

- No features that need another addon to work at all.
- No warnings about other addons' overlapping features in game. A module only waits (with a short
  notice) where running beside another addon would break things, such as two addons looting the
  same slots.
- No code, data or art from other addons; no mention of where an idea came from.
- No combat log use, no automated decisions the game reserves for the player.

## Target client

- WoW Forever only (Interface 16001).

## Modules

| Group             | Module                                                                            | What it does                                                                                                                                                                                                                                                |
| ----------------- | --------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Character         | Buff Reminder                                                                     | Clickable icons for missing or running-out weapon buffs, Well Fed, your class buffs and pet, a pet's Growl left on in a dungeon group, Defensive Stance for a tanking Warrior, a Warlock's stones, a Mage's mana gem, a Paladin's Oath of Light, buffs your group lacks from you, and after a fight the dead you can resurrect and debuffs you can remove; all of them during a ready check. Camp Benefits, step by step, when you carry what a camp takes. While leveling: experience food and the Cozy Sleeping Bag. Your own picks of spells and items. |
| Character         | Trinkets                                                                          | Your two trinkets on a bar: use, swap from a menu (queued in combat), a priority rotation that puts on the next ready one, a key per slot, an alert when a used one is ready again; mount trinkets while mounted, the Argent Dawn trinket where Scourgestones drop.                                                  |
| Character         | Soulstone Timer | Who has your Soulstone and how long it lasts (Warlock). |
| Character         | Best Spell Rank, Track Quests by Level, Pet Food                                  | A newly learned higher rank replaces the lower one on your action bars; quests far above or below your level untracked until they fit; feed the pet from its happiness icon.                                                                                |
| Chat              | Leave Channel, Fade Chat, Hide Chat Input                                         | Channel menu entry; fading lines; in the IM chat style, the input box only while typing or pointing at the chat.                                                                                                                                            |
| Combat            | Threat Plates, Execute Icon, DoT Kill Prediction, Interrupt Alert                 | Enemy nameplates colored by your threat; your finishing blow's icon while its hit would kill the target; the damage your DoTs will still do shaded on the target's health bar, a skull when it's enough; a warning when an interrupt hits nothing.          |
| Combat            | Mana Cost Preview, Five Second Rule                                               | The mana a spell under the mouse will use shaded on the mana bar (the game shows a cast's own); mana regeneration timer on the mana bar.                                                                                                                    |
| Dungeons & Groups | Instance Limit, Loot Method Warning, Auto Need                                    | Dungeon entries against the hourly limit; a red chat line when a group someone else leads uses free-for-all or master loot; Need on pets, mounts and toys you don't have yet.                                                                               |
| Dungeons & Groups | Player Notes | A note on players of your side, in their tooltip and when they join your group, with the game's own notes on friends and recent allies. |
| Interface         | Cast Bar, Bigger Error Text, FPS and Latency, Troubleshooting Log, Minimap Button | Simpler cast bar with ticks and the crafts left in a series; larger errors; framerate and latency; a minimap button (settings, Loot History); an opt-in log of what modules guessed, how it turned out and what they cost, kept only in the saved settings. |
| Interface         | Drawer Macros, Button Bag                                                         | Macros starting with `#drawer` open a bar of buttons at the cursor, ready-made ones for each class; minimap addon buttons in one bag.                                                                                                                                                       |
| Items             | Stockpile                                                                         | Keeps reagents (your class's in one click), food and ammo stocked at merchants; a shopping list for the auction house.                                                                                                                                                                  |
| Items             | Loot Feed, Instant Loot                                                           | What you loot in a short list on screen, with a session history (`/loothistory`); everything looted at once, without waiting for the loot window.                                                                                                                  |
| Items             | Ammo Count                                                                        | Ammo count on the quiver button, a warning when low; refills through Stockpile.                                                                                                                                                                             |
| Items             | Mailbox                                                                           | All the gold from your mail in one click.                                                                                                                                                                                                                   |
| Professions       | Profession Leveling                                                               | The cheapest or fastest route to a skill, and a trip to the trainer, merchants and auction house with the map pin moved stop by stop.                                                                                                                       |
| Professions       | Reagent Counts, Gathering Skill, Profession Cooldowns                             | How many of each reagent you have, in recipe tooltips; the Herbalism or Mining a node needs, under its name; a chat line when a transmute, Mooncloth or the Salt Shaker is ready again, on any of your characters (`/cooldowns`).                           |

## Trinket rotation options

- The existing ordered rotation remains the default. An optional priority mode assigns each listed
  trinket a priority per slot (1 highest, 5 lowest; new entries start at 1). Equal priorities keep
  the ready trinket already worn; a ready higher-priority one replaces it, after any detected
  active effect ends. A trinket with at most 30 seconds remaining counts as ready.
- An optional delay, initially zero, holds only rotation for the chosen time after combat ends.
  Re-entering combat restarts the wait after the next combat; manual picks and place swaps are not
  delayed. No delay is inferred from combat that ended before login or reload.
- A separate optional 0–60 second after-use delay, initially zero, holds rotation of the used
  slot. A readable cooldown longer than the 30-second equip cooldown is an imperfect use signal;
  shared cooldowns can cause a false wait and shorter uses can be missed. The delay and combat
  wait both apply; manual choices and place swaps do not wait.
- Detect the use spell's player aura and, around a plausible use, matching short player buffs and
  active totems near its cooldown start. Time-based matches are guesses and can be unrelated;
  some trinket effects are undetectable. Bound the heuristic wait and handle unreadable effect
  data without treating it as proof the effect ended. Never claim these checks protect all effects.
- The worn trinket's tooltip explains an active rotation wait, including combat, either delay,
  a detected effect or unavailable effect information. Text uses both locale catalogs. Tooltip
  status is passive: no new controls, focus stops or binding changes; controller-cursor access
  and real-client visibility remain unverified.
- Keep both slots' existing lists and settings. In priority mode, right-click a listed flyout
  entry to cycle its displayed priority; the worn trinket is also offered for list editing. The
  existing Alt-click list and Ctrl-click mount actions stay. Settings and hints
  use the English and German catalogs. No protected operations in combat; preserve torch safety.
- Controller acceptance: settings use the native menu; the flyout's pointer actions and priority
  indicator must be reachable and understandable using a controller cursor if supported. Native
  directional focus and controller-cursor operation on Forever remain unverified and require an
  in-game test; do not alter bindings or claim controller support from mouse-only testing.

## UI outline

- **Settings:** Blizzard's Options window (Esc > Options > AddOns > ForeverGearbox, `/fgb`). A short
  first page (what it is, what all characters share, chat commands), a page per group, and an Other Addons page last.
  Each module: a header, a one-line description, Enable and, while it is on, its options
  (advanced ones behind each feature's Show Advanced Options; subheadings where there are many) and Reset Options.
  New modules and options are marked until seen.
- **Placement:** our own frames are placed in Blizzard's Edit Mode; Blizzard's frames are never
  moved.
- **Windows:** Blizzard's templates, fonts and art, so each part reads as part of the game.

## Taint / combat notes

- Settings: only Blizzard's Settings API; changes made in combat apply after it.
- Edit Mode: hooks on Edit Mode opening and closing; overlays are our own frames.
- Tooltips: `TooltipDataProcessor.AddTooltipPostCall`, checking `IsForbidden()` first.
- Marks on merchant and bag buttons: our own textures in our own frames.
- Protected frames are shown, hidden and moved only out of combat.

## Later (only if asked)

- Named profiles.
- Publishing on CurseForge, more languages.
