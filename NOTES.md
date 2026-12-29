# ForeverGearbox: requirements and change log

Target: WoW Forever only (Interface 16001). See `SPEC.md` for scope. This log starts with version
0.2.0; nothing in 0.2.0 has been checked in game as a whole yet (`TESTING.md` is the checklist).

## Requirements

| ID  | Requirement                                                                                                                                                          | Where                                                              |
| --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| R1  | Works with no other addon installed; Auctionator, QuestieDB, Questie and Syndicator only add to it                                                                   | Core/Integrations/Auctionator.lua, Core/Integrations/QuestieDB.lua |
| R2  | Each feature is a module that can be turned on and off without a reload; settings saved per account (some per character)                                             | Core/Host.lua                                                      |
| R3  | Settings in Blizzard's Options window: first page, a page per group, Other Addons page last                                                                          | Core/Settings/Settings.lua, Core/Settings/SettingsPages.lua        |
| R4  | Every visible text in `Locales/`, English complete, German translated (Ihr/Euch)                                                                                     | Locales/                                                           |
| R5  | No warnings in game about another addon's overlapping feature; a module waits only where both running would break things, and the player can choose who does the job | ns.Replaces, ns.LeftTo                                             |
| R6  | No code, data or art from other addons, and no mention of where an idea came from                                                                                    | everywhere                                                         |
| R7  | Taint-safe: no writes to Blizzard frames or tables, protected frames changed only out of combat, no combat log                                                       | everywhere                                                         |
| R8  | Players with the addon tell each other when a newer version is out (guild, group, whispers), once per session                                                        | Core/Version.lua                                                   |
| R9  | Profession Leveling plans the cheapest or fastest route to a skill and a trip to trainer, merchants and auction house with the map pin moved stop by stop            | Modules/Professions/                                               |
| R10 | Stockpile buys exactly what is missing at merchants within a spending limit; Ammo Count refills through it                                                           | Modules/Items/Stockpile\*.lua, AmmoCount.lua                       |
| R11 | Instant Loot takes only what fits and leaves group-roll items; Loot Feed shows loot, money, currency, reputation, experience and skill-ups with a session history    | Modules/Items/FastLoot.lua, Modules/Items/LootFeed\*.lua           |
| R12 | Our frames are placed in Edit Mode; positions saved in our own data                                                                                                  | Core/Mover.lua                                                     |
| R13 | Trinkets: use from a bar, swap from a menu (queued while the game refuses), a per-slot priority rotation out of combat, a key per slot, an alert when a used one is ready | Modules/Character/Trinkets.lua, TrinketsBar.lua                    |
| R14 | Best Spell Rank: a newly learned higher rank replaces lower ranks on the action bars, out of combat; ranks kept on purpose stay                                      | Modules/Character/SpellRanks.lua                                   |

## Change log

### 2026-12-29: DoT Kill Prediction: the opening shot, ticks on time, DoTs per mob
With checks; not verified in game.
- **Opening shot**: a sting cast out of combat lands in combat, where its aura can't be read, so it was never tracked (all 80
  DoTs in the player's log were cast in combat). Every cast is timed at once now; a readable aura takes over, and a cast
  without one after it must have landed goes.
- **Ticks**: only a hit of the DoT's school when a tick is due proves it (0.2 s early to the longest flight and 0.5 s late, every
  period; also in the rhythm of an unproven cast it replaced). For an arrow that window is still over half of a period, so
  a pet's hit of the same school can pass now and then.
- **No proof needed first**: a missing first tick counts from the first cast on (the `ticks` list of the entry below is gone).
- **Per mob**: switching targets puts a mob's DoTs aside until you come back or combat ends, by GUID, or by nameplate where the
  GUID is hidden. A cast belongs to the mob targeted when it was sent. Still kept out of learning.
- **Bug**: hidden GUIDs were compared ("attempt to compare a secret string value", 338 times in the player's error log). No GUID
  is compared now unless it can be read.

### 2026-12-29: Threat Plates: mobs on your guardian, on an insecure tank, and covered names
With checks; not verified in game. The player's log shows the colors at work in the fights before (threat 3 red, 0 blue).
- A mob in a fight stayed Blizzard's red before your first hit when it was on a guardian of yours (a second hunter pet, no
  unit token) or on a pet or member with aggro but not the most threat (status 2). Now the mob's target is asked with
  UnitIsOwnerOrControllerOfUnit, and 2 counts as having it. Likely the "sometimes stays red" of 2026-12-19; `/threatplates why`
  tells if it happens again. A tank sees such a mob on another tank in the off-tank color.
- Where the game hides threat, the four layers lay over the mob's name and health numbers. They are drawn again above, with
  the code DoT Kill Prediction had for it, now Kit.PlateTexts / CopyTexts / UpdateTexts. There the layers can still cover
  that module's stripes; hidden threat hasn't been seen in a log yet.
- A damage dealer's "on you" red is the same red Blizzard gives any hostile mob: alone, only blue on a pet's mob stands out.

### 2026-12-29: DoT Kill Prediction: immune mobs, and channels counted twice
With checks; not verified in game.
- Seen in game: a Serpent Sting on a Toxic Horror (immune) kept its stripes and skull. No fitting UNIT_COMBAT outcome came in the
  time a cast is waited for, so that alone doesn't tell an immunity.
- A timed DoT must now tick: without a hit of its school by its first tick (ns.DotTicks, from SpellEffect, plus the longest
  flight and 0.5 s) it is taken out. A reported IMMUNE to its ticks does the same. The kind of mob is remembered per character
  (`immune`, NPC ID and spell name): there the spell shows only once it has ticked, which also clears the mark.
- Only for spells whose ticks the game has been seen to report (`ticks`, per character): a hit of its school when a tick was due.
  Until a spell has ticked once like that, a silent immunity still counts.
- Known limit: another player's or a pet's hit of the same school can pass for a tick. The log counts `castsNeverTicked`.
- A channel's own cast event was timed as a second DoT in combat, so Drain Life and Mind Flay counted twice.

### 2026-12-29: Buff Reminder: a Mage's mana gem, a Paladin's Oath of Light
With checks; not verified in game. Spells, gems and the Oath from the client's tables (build 1.60.1.71542).
- **Mana Gem** (`gem`, in a group by default): none of the four carried, a click conjures the best one known (each rank has a
  name of its own; you can carry one of each).
- **Oath of Light** (`oath`, on): 1328548, any ally, an hour, one at a time. In a group while nobody has yours: on the member you
  target, else a tank by role, else no icon. Never offered elsewhere while someone has it; under the "soon" minutes it is
  renewed on them. Who had it last is kept per character (`oathOn`, `oathUntil`), since a member out of sight can't be read.
- To see in game: whether a member far away in the same zone can still be read, and that another Paladin's Oath names its caster.

### 2026-12-29: DoT Kill Prediction: a DoT that didn't land no longer counts
With checks; not verified in game.
- In combat auras are hidden and a DoT is timed from its cast, so a resisted, missed or immune one was shown in full and the
  skull came too early. UNIT_COMBAT on the target names the outcome and its school (Forever's docs: only `amount` is
  secret). The first outcome that fits the cast's school within 0.4 s takes the DoT out; a bolt or arrow is waited for as long as it
  can fly 41 yards. After an initial hit only IMMUNE still does. The DoT a failed recast had replaced runs on, and
  the failed cast stays out of the learning.
- Data/DotDurations.lua also has ns.DotSchools and ns.DotSpeeds, from SpellMisc of the same build; the durations are unchanged.
- Known limits: the event doesn't say whose outcome it was, so a white swing in the same instant can be taken for a bleed's; an
  immune mob the game reports nothing about still counts. The Troubleshooting Log counts `castsAvoided`.

### 2026-12-29: Bug fixes across the addon (from a review of every module)
All with checks; not verified in game.
- **Buff Reminder**: known spells through C_SpellBook.IsSpellKnown only. The aspect group counts your own aspects only
  and knows Viper and Falcon; class rows look at you, not at a group member; the Pack-in-dungeon icon asks for a party
  or raid dungeon; weapon enchants from C_PaperDollInfo.GetTemporaryEnchantmentInfo (GetWeaponEnchantInfo is only
  a deprecation fallback), one without an end counts as lasting.
- **Best Spell Rank** looks at all 180 action slots. **Track Quests by Level** knows who tracked a quest by when it
  came onto the list.
- **Ammo Count / Stockpile**: a refill buys the count asked for, never past a small stock; "Bought N" says what
  arrived; a lot under way when the merchant closes is still counted; whole bundles stay whole under the gold and
  spending limits; opening a merchant again at once retries. The Every Shot sound plays only when the count drops.
- **Stockpile, Loot History**: lists keep their scroll position. **Instant Loot**: a stack with room counts as room, a
  unique item you have doesn't stop the rest. **Mailbox**: the full-bags note comes only when Open All was running.
- **Profession Leveling, plan**: a material made out of another made one is counted in full and made in the right
  order (its first stage was missing or too small); two that turn into each other are never both made. A recipe read
  overtaken by a change is not kept; each route remembers its own bag counts, so switching back plans again when they
  moved; the comparison row no longer hangs on "Comparing"; a new rank of Working Overtime plans again.
- **Profession Leveling, prices**: without an Auctionator price, the cheapest listing found counts. A merchant price is
  not used when the only merchants known are the other side's or have a small stock (SkillUp.OutOfReach). "Only N listed" is
  not said when more than the 40 kept were listed.
- **Profession Leveling, trip**: a recipe or rank already learned counts as got; the pin also moves on when the mailbox
  closes; only a trainer of the profession counts; the mailbox stop waits for what the bank holds too.
- **What a route wants (Stockpile)**: a dropped profession wants nothing. The skill comes from GetProfessions until the
  profession window was opened (GetProfessionInfoBySkillLineID can answer 0 before, as Blizzard's book expects).
- **Profession Cooldowns**: "ready" is said once though the time left reads a second off; a dropped profession's
  cooldowns go, but only when the game names other professions.
- **Drawer Macros**: an open drawer is redrawn when it was built again; a macro left to the other drawer addon keeps
  that addon's click. **Instance Limit**: going in resumes only your own last entry, not another character's.
- **FPS and Latency, Execute Icon**: turned off with Edit Mode open they stay off.
- **Core**: merchant marks go on the buyback tab (it has an update function of its own); Defaults sets colors after the options; a scale
  picked in the right-click menu shows on the open Edit Mode dialog; our boxes go and come back with Blizzard's
  (HideSystemSelections/ShowSystemSelections, post-hooked).
- Suspected but not confirmed, left alone: Pet Food (the food is eaten), DoT Kill Prediction (secret GUID), Drawer
  Macros (a "?" macro icon freezing), Cast Bar (text left-aligned), Crafts Left vanishing, Execute Icon (ratio too
  high), Gather Skill (numbered placeholders), Edit Mode (click on a forbidden frame).

### 2026-12-29: Drawer Macros: the rank a button casts, and the known check
- A button casts by name, so the highest rank, but its tooltip, mana check and cooldown were those of the ID in the
  macro (rank 1 in the ready-made drawers). They are the highest known rank's now (Kit.SpellbookRanks); a rank whose
  text the client hasn't loaded is asked for, and the drawers are built again when it comes.
- Whether a spell is known no longer asks IsPlayerSpell, which exists only with the client's loadDeprecationFallbacks
  on and only calls C_SpellBook.IsSpellKnown itself. (Buff Reminder and Stockpile: the same day, below.)
- Not verified in game.

### 2026-12-28: Track Quests by Level: late levels, what is untracked
- A quest whose level the client didn't know at the login pass stayed tracked until the next level-up or loading
  screen, and one tracked by hand then could be untracked later. Both are decided once the level is known
  (QUEST_LOG_UPDATE, QUEST_DATA_LOAD_RESULT).
- Track Again's tooltip says how many quests are untracked now and names up to ten. Not on the button itself: an open
  page doesn't redraw a button's label, so it would be wrong after the click.
- Not verified in game.

### 2026-12-28: Buff Reminder: as wide as the action bar
- Seen in game: the row and its Edit Mode box were a little wider than three action buttons below them. The gap
  between icons is 3 now (was 4), as on the bars it was placed over; the icons were the right size (45).

### 2026-12-28: Buff Reminder: range not told, and a look at the click
- Dead members and debuffs showed only when the game said "in range". It may give no answer for the dead (nil), and then
  the icon would never have come. Only a clear "out of range" leaves somebody out now.
- What is cast on somebody (the dead, a debuff, a group buff) is looked at again as you click or press the key: no longer
  needed, or another person in that place of the group, and the click does nothing; the icon is right a moment later.
- Not verified in game.

### 2026-12-28: Buff Reminder: Stealth, the dead, debuffs to remove
- In Stealth, Prowl or Shadowmeld the icons and the key still offered casts that would have ended it. Nothing shows
  there now but a Rogue's poisons (IsStealthed, UPDATE_STEALTH).
- Dead Group Members (Priest, Paladin, Shaman, Druid; on by default): an icon and the key for a dead member in range, the
  whole raid's too. Not for one who released, is being raised, or has a minute to answer yours. A Druid's is Revive
  (437138), not Rebirth.
- Debuffs to Remove (those four and Mage; Always by default): one icon per cure that you, your party or subgroup need,
  the best spell for each kind (SpellEffect 38, build 1.60.1.71619); not while an Abolish is already on them.
- Both come before buffs on the key, and only out of combat, as debuffs are hidden from addons in it. The game's group
  frames can show both too: ours adds the click and the key.
- A right-click hides one person's icon, not the next one's.
- Not verified in game: all of it. To look at first: whether IsSpellInRange answers for a dead member, whether the
  click works on one, whether IsStealthed is true in Shadowmeld, and whether a poison really keeps Stealth.

### 2026-12-28: Instant Loot: the reagent bag
- With the other bags full, a material was left in the loot though the reagent bag had a free slot. It counts as
  room now, for materials only (GetItemInfo's isCraftingReagent). Not verified in game.

### 2026-12-28: Pet Food: the reagent bag
- The row left out food in the reagent bag, as "food can't go there"; raw meat and raw fish do. It looks through
  that bag too now. Not verified in game.

### 2026-12-28: Profession Leveling: what is ready, small stocks, trainers' specializations
- The panel says "Transmute: ready." (Mooncloth, Salt Shaker) on top, also at 300. Checked for overlap: the game's
  Cooldown Manager has none of these spells in its set (CooldownSetSpell, build 1.60.1.71619) and its settings can't
  add one; the recipe's own page counts a running one down, so only "ready" is shown. Off with Profession Cooldowns.
- A material's tooltip names up to two merchants that had a small stock at your last visit, with how many and the
  price. The route still doesn't count on them.
- A trainer's recipe for a specialization you don't have is no step, once you have seen that trainer's list
  (GetTrainerServiceAbilityReq). Not shown anywhere, as the trainer's window and a recipe addon in use say it.
- Profession Cooldowns called a running cooldown ready when the game wouldn't tell (restricted); it keeps the saved time.
- Not verified in game: all of it.

### 2026-12-28: Profession Leveling: nine wrong routes
- Recipes with a cooldown of an hour or more (transmutes, Mooncloth) were planned as if they could be made one after
  another. They are no step now, and no way to make a material either.
- Enchants not learned yet were left out, as they make no item: 180 of Enchanting's recipes. They count now.
- Plans that ask for a specialization (115: Dragonscale, Armorsmith, ...) count only while you have it. What a
  trainer asks of a specialization is server data and still not known.
- Both come from new tables in `Data/RecipeSources.lua` (`ns.RecipeCooldowns`, `ns.RecipeSpecs`), made by the same
  tool, run again for build 1.60.1.71619; that also gave six recipes at 300 their teaching item.
- The shopping list took what a later step makes off an earlier step's needs, and left out of the sales what
  comes out after its last use. Both go by the order of the steps now.
- A merchant with a small stock or one that takes another currency counted as an endless source for gold.
- Merchants, trainers and auctioneers met are kept for all characters; a character of the other side was sent to
  them. Each place now holds the sides that met it (`sides`); older ones go by QuestieDB's data, else still count.
- The target, the kept route and the route's wants (Stockpile, the price check) were shared by all characters.
  They are per character now; the shared ones are not taken over, so a target has to be picked again.
- A search that finds nothing listed now outweighs the last scan's price for an hour.
- A kept route with a material that has no price any more gives way to one that can be bought.
- Not verified in game: all of it. To look at first: C_SpellBook.IsSpellKnown for a specialization, numAvailable at a merchant,
  and whether the client gives the materials of an enchant you haven't learned.

### 2026-12-28: Loot Feed: eight bugs
- `/loot` is the game's own command, for its loot rolls window (in German too), and with two owners chance decided
  which window opened. Loot History now opens with `/loothistory` only.
- Two items with one ID and different suffixes ("of the Bear", "of the Owl") were added up under the first one's
  name, in the feed and in By Item. The name is now part of the key.
- By Item and the item count forgot what came before the last 500 entries. They keep their own sums now; Latest
  still lists the last 500.
- With Items off, Loot History got no items, though it had money and experience with theirs off.
- Hide Loot in Chat also hid items below Lowest Quality and lost currency, so they showed nowhere. Those lines stay
  in chat now; a share of money with a bonus leaves chat like any other.
- Gold taken out of the bank, account bank or guild bank counted as loot. The kind of NPC is asked for
  (`C_PlayerInteractionManager`), as bag addons replace the bank's window.
- The game's internal currencies (talent resets, renown ranks) got a row: no description or [DNT] in the client's
  tables (build 1.60.1.71619).
- Experience: a level-up is read from the experience itself. If UnitLevel still gave the old level in
  PLAYER_XP_UPDATE, that gain was lost and the next one far too large. Whether Forever does that isn't known.
- Not verified in game: all eight.

### 2026-12-28: Trinkets: four swap bugs
- A queued trinket couldn't be taken back: clicking it again in the menu now does, and its tooltip says so.
- The same trinket could be queued for both slots and was then swapped twice; now the last slot picked gets it.
- A pick made while an earlier swap was still landing (two quick clicks, or two queued picks of which one comes from
  the other slot) was sent at once, refused by the game and forgotten. It now waits for the swap (`landing`), and the
  places and the rotation wait for it.
- `C_Item.GetItemSpell` answers nothing for an item the game hasn't loaded yet, which read as "no Use": just after
  login the rotation could swap a ready Use trinket away. Such a trinket now counts as unknown, looked at again in 1 s.
- Not verified in game: how long the game keeps a slot locked, and the login case (from the API docs, not seen).

### 2026-12-28: Buff Reminder: your own reminders
- Up to 8 spells or items per character, dropped on a small window (Your Own Reminders > Choose on its settings page;
  `BuffReminderOwn.lua`). One shows while its buff is missing and it can be used now (known or carried, no cooldown);
  no "where" setting on purpose. The key does them too.
- Refused: passive spells, spells for enemies, food and drink, what must be worn, items without a use.
- Clicked with no buff 3 s after the cast: taken out, with a chat line. Only after a click on its icon or the key, which cast on
  you; not judged in combat.
- Picking one of a kind the class reminder asks for (an aspect, a Blessing) makes that one icon cast the pick.
- Not verified in game: whether the spellbook and bags open while the Options window is up (else close Options first;
  the window should stay), and dragging from them.

### 2026-12-28: Buff Reminder: elixirs and flasks
- An elixir or flask you drank in the last 4 hours shows again once its buff is gone or under the Running Out
  minutes, while another is in the bags (Elixirs and Flasks setting: in dungeons and raids by default). One never drunk
  is never asked for. Remembered per character. The key drinks it too.
- Of flasks only the last one; an elixir whose buff goes just as you drink another was replaced and is forgotten. Lost by
  dying, it is asked for. Swapped in combat it can't be told (auras aren't readable): right-click it away.
- Matched by spell ID, not name: many of the buffs are only called "Agility" or "Armor". 69 items from the client
  tables (build 1.60.1.71619); left out: water breathing, detection, sizes, the Endless elixirs (level 1, probably from the beta only).
- Not verified in game: that the buff has its item's spell ID, and which elixirs replace each other.

### 2026-12-28: Buff Reminder: one key, PvP flags
- A key (`Bindings.xml`: ForeverGearboxBuffKey; Options > Keybindings > ForeverGearbox) does what the most pressing
  icon does: a mistake (red border) first, then the icons' order, food last. Its name shows on that icon.
- Nothing in combat (cleared as the fight starts), while eating, drinking, by a campfire or in the sleeping bag, and
  for 2 s after it used an item, so a second press doesn't use up another.
- Left to a click on purpose: camp and sleeping bag (they need a good spot), using a Soulstone (the right target).
- Buffs for Your Group: outdoors a member flagged for PvP is left out while you aren't flagged. No setting for it.
- Not verified in game: both. To look at first: eating with the key pressed twice, the key in the first moment of a
  fight. A new key needs a full game restart.

### 2026-12-28: Buff Reminder: four fixes
- Druid: no reminder of Omen of Clarity; it is passive on Forever (SpellMisc), so there was nothing to cast.
- Weightstones are also offered for fist weapons; Elemental and Consecrated Sharpening Stones for every melee
  weapon, not only blades (SpellEquippedItems).
- Mage: the 16 Scrolls of Imbue are offered for the main hand, each for its kind of weapon (staff, dagger or one-handed sword).
- Warlock: with the talent Demonic Pact a missing demon is reminded of after Demonic Sacrifice too, but never
  the sacrificed one, whose summoning ends the buff. Without the talent nothing shows, as before.
- From the client tables (build 1.60.1.71619). Not verified in game: all four; above all whether IsPlayerSpell knows
  the talent (if not, it stays as before), and a scroll going onto the weapon with one click.

### 2026-12-28: Defensive Stance reminder, Soulstone Timer, Player Notes
- Buff Reminder: a Warrior tanking a dungeon or raid group in another stance gets a Defensive Stance icon. Tank: the
  tank role, or a shield while no role is set.
- Soulstone Timer (new, Warlock): an icon with whose Soulstone it is and the time left, in combat too. The time is
  the cast's (30 minutes); out of combat the holder's auras correct it, or end it when the stone is gone.
- Player Notes (new): a note on a player of your side from their right-click menu, in their tooltip and in chat when
  they join. The game's notes on friends and recent allies show there too, as the game keeps them to its lists.
  Notes on the other side are left out on purpose.
- Not verified in game: all three. To look at first: the stance form number (18) on Forever, the target name
  UNIT_SPELLCAST_SENT gives for a Soulstone, the unit menus' names, taint from the menu entry.

### 2026-12-28: Stockpile: Class Reagents
- The Stockpile settings (Class Reagents: Add) and the list's Copy From menu put the reagents of the spells you know
  on the list: runes, candles, Ankhs, seeds, powders, symbols. Nothing is added without a click; an amount already
  set stays. Copy From therefore also shows without another character's list, while a reagent is missing.
- Only the highest known rank's reagent counts (Rebirth, Gift of the Wild, Prayer of Fortitude). Not in it: poison
  ingredients (which ones is the player's choice) and Soul Shards (no merchant sells them). Warrior and Hunter have none.
- A higher rank learned later adds its reagent on the next click; the old one stays listed until removed.
- Items and spells from the client tables (build 1.60.1). Not verified in game.

### 2026-12-28: Drawer Macros: ready-made drawers for every class
- The Drawer Macros settings list the class's own ready-made drawers (`Modules/Interface/DrawerPresets.lua`): stances
  and shouts, auras, blessings, aspects, traps, poisons (two), buffs, totems by element, weapon imbues,
  portals (your side's), demons, stones, forms. Pick Up makes the character macro and puts it on the
  cursor; with the macro there already it only picks it up. Refused with nothing of it known or carried, or without
  room for a macro.
- All of the list's spells go into the macro; Hide What You Can't Use hides the unlearned ones, so a spell
  learned later shows up by itself.
- Every drawer: a spell given by its rank 1 now also counts as known by its name in the spellbook, in case the
  client drops rank 1 for a higher rank.
- Spells and items checked against the client tables (build 1.60.1). Not verified in game: the macro staying on the
  cursor while the settings window is open, poisons used from a drawer, any class but Hunter.

### 2026-12-27: luacheck settings, its notes cleared, one way to place a secure bar
- `.luacheckrc` (new) lists the game's names the addon reads, so `luacheck . -q` reports any other: a typo, or a
  function not yet checked against Forever. The 22 notes it had are cleared (unused variables, reused names,
  branches holding only a comment); nothing acts differently.
- `Kit.EditMode.PlaceWithSecure(anchor, secure, db)` places a plain Edit Mode box and the secure frame it stands
  for; Trinkets' bar and Buff Reminder's buttons each had their own copy.
- Not verified in game: dragging and scaling those two in Edit Mode.

### 2026-12-27: Buff Reminder: a Warlock's stones
- New setting Warlock Stones (`stones`, "In a Group or Instance" by default, as each stone costs a Soul Shard):
  with a shard, make a Healthstone when none is carried, and a Soulstone when none is carried or cooling down.
- A carried Soulstone that is ready: a click uses it on the group member you target, else on you
  (`/use [@target,raid,nodead][@player] item:ID`). Its cooldown (30 min) is as long as the stored soul, so a
  ready one means nobody has yours. Another Warlock's Soulstone on the target isn't looked at.
- Weapon stones: on Forever, Spellstone and Firestone imbue the weapon for 2 hours (client tables, build
  1.60.1.71619: SpellItemEnchantment 1803-1825, 8059-8061, spell effect 360 like a Shaman's imbues). One in
  the bags is offered by Weapon Oils and Poisons; making one goes by both settings, the kind made last first.
- No enabled addon does this.
- Not verified in game: that the stone's imbue shows in GetWeaponEnchantInfo (else the icon would stay),
  that the Soulstone's cooldown is answered while none is carried, and the macro's target.

### 2026-12-27: Interrupt Alert: Short Buzz can be heard
- It named `IG_PLAYER_INVITE_DECLINE`, which Forever's SOUNDKIT doesn't have, so it was silent. It now plays
  the game's error sound (`sound/interface/error.ogg`), sound kit 47355; that kit and its file are in
  Forever's SoundKit tables (build 1.60.1.71619). Settings stay as they are (the saved choice is still `error`).
- Not verified in game: how it sounds in a fight, and whether it is loud enough.

### 2026-12-27: Buff Reminder: only Forever's own paths
- Same rule as for the other modules (below): no asking whether the game's functions exist, no
  classic button frame for a client without the action bar atlases, unit queries called without
  pcall, item classes and weapon kinds from `Enum`. The names were checked against the Forever UI source (71619).
- Kept: the secret-value checks; `C_Secrets.ShouldAurasBeSecret` before any aura is read, and pcall around
  those reads (they raise an error where auras are restricted); the pet messages by name, since the UI
  source doesn't show which of them Forever has.
- Not verified in game. Nothing should look or work differently.

### 2026-12-27: Small fixes in single modules
- Loot Feed hands its history to its rows (`Rows.New(module, history)`): LootFeedRows no longer reads
  `ns.LootHistory`, which a later file makes.
- Modules that wait for another addon do it one way, described at `ns.Replaces`. Track Quests by Level
  still asks `replaced.On()` before each pass, because BetterTracker's setting changes without a
  /reload; `Running()` alone would miss that.
- Drawer Macros' editor starts and stops with the module: nothing is built or hooked in the macro
  window while it is off. Turning it off with the macro window open now hides the strip at once.
- Troubleshooting Log: the conversions for the first build's logs are gone. A log under the first
  name alone is still taken over by its character.
- What only the checks use moved to `ns.Test` (ChatInput, SpellRanks, Trinkets' buttons); unused ones
  deleted; the QuestieDB reader's caches are private to its file. Profession Cooldowns: `SAY` is `say`.
- Not verified in game: the drawer editor (macro window opened first with the module on, then off and
  on again), a click on a loot row.

### 2026-12-27: Only Forever's own paths (Buff Reminder: see above)
- Game functions, constants and frames that Forever always has are called directly: no `X and X()`,
  no `NUM_BAG_SLOTS or 4`, no `IsAvailable` that only asks whether the game is there. Checked against
  the Forever branch of Blizzard's UI source (1.60.1, build 71619) and its generated documentation.
- Second paths for other clients are gone: the spark, tick line and Edit Mode tint drawn without the
  atlas; the roll frames read without GetActiveLootRollIDs; the hand-made map point; the
  spell-ID-first cursor; the list rebuilt without its scroll position.
- Chat goes through `ChatFrameUtil` only. `ChatEdit_InsertLink`, `ChatFrame_AddMessageEventFilter` and
  `NUM_CHAT_WINDOWS` exist only while the `loadDeprecationFallbacks` CVar is on. An addon that still
  calls the old `ChatEdit_InsertLink` therefore no longer fills Stockpile's add box.
- Kept on purpose: combat, forbidden and secret-value checks; pcall around the aura lookups (they
  refuse restricted auras); windows loaded on demand (the macro window); global strings the UI source
  doesn't show; other addons' tables; and the hex color in item links, which Forever's loot messages
  still carry now and then (seen in saved chat, next to `|cnIQ`).
- The fake game has all these names now. A check catches new guards on `C_` namespaces (Trinkets no
  longer excepted); for the rest it is a rule in `DEVELOPING.md`.
- Found, fixed since (see above): Interrupt Alert's "Short Buzz" names a sound (`IG_PLAYER_INVITE_DECLINE`) that
  Forever's SOUNDKIT doesn't have, so that choice is silent.
- Not verified in game. Nothing should look or work differently.

### 2026-12-27: Profession Leveling: how its files share texts and prices

- All the panel's texts are on `ns.LevelingText`; the money and material figures moved there from `LevelingPanel.lua`.
- `AuctionPrice`, `Price`, `ListingCost` and `Cost` answer in one order: amount, source, seenAt, listed.
- What the files tell each other on `ns.SkillUp` (`route`, `readFailed`, `infoMissing`, ...) is listed in `Leveling.lua`.
- Syndicator is read in `Core/Integrations/Syndicator.lua` (`ns.Syndicator`; a full client restart loads it).
- The Skip menu on a step now belongs to the panel, so it closes with it. Before, it was handed a `panel` its file
  never had, and the game used the whole screen instead. The rest should look and act as before.
- Not verified in game: the panel's figures and tooltips, the Skip menu, mail and alt counts.

### 2026-12-27: Trinkets: the bar and menu in their own file

- `TrinketsBar.lua` (new; a full client restart loads it) draws the bar, the menu, the keys' buttons and the ready
  pulse. `Trinkets.lua` decides: lists, rotation, places, the queue. They meet in `ns.Trinkets` and its `Bar`.
- The check for a running effect is three small ones (the spell's aura, a recent buff, a recent totem).
- Nothing should look or act differently. Not verified in game: the bar, the menu (also opened in combat), the keys,
  dragging it in Edit Mode, the pulse.

### 2026-12-27: Tests: protected frames in combat, replaced functions put back

- The fake game refuses changes to protected frames in combat (the methods Forever's generated docs mark
  IsProtectedFunction, and SetAttribute), notes each in `BLOCKED`, and the runner fails the check file.
  Protected: made from a secure template, or holding or anchoring one that is.
- PLAYER_REGEN_DISABLED now comes before the lockdown, as in game: InCombatLockdown() is false in its handlers.
- After each check file the game functions it replaced are put back; hooks made meanwhile stay.
- Found by it and fixed: Loot Feed redrew its rows on PLAYER_REGEN_DISABLED, when InCombatLockdown() is still
  false, so rows on screen when combat started kept taking the mouse until the next redraw. It now goes by the
  event itself. Not verified in game.

### 2026-12-27: Core notes match the code; merchant marks only

- `Kit.NewItemMarks(module, test, texture)` marks the merchant's items only. Its bag windows, looks per item,
  corners and drawing callbacks had no user (Stockpile's check mark is the only one). It looks and works as before.
- Corrected notes: which flyouts must stay closed in combat (secure ones; the Trinkets menu may open), what
  `ns.Auctionator` and `ns.MapPin` write, the fields Host and Kit share, Kit.BlendRatio's arguments.
- Questie is in the `.toc`'s OptionalDeps, for the trainers read from it (a full client restart applies it).
- Not verified in game: the check mark at a merchant, on a second page and on the buyback tab.

### 2026-12-27: Buff Reminder: Camp Benefits

- Asked for, if the buff suits a reminder. How it works (client tables, build 1.60.1.71542; public guides): a campfire
  kit (Cooking; 5 min cooldown) makes a fire. By it (aura Campfire Nearby 1283391) each player adds one camp object
  (one shared 1 h cooldown; stands 15 min). A minute sitting there (Welcoming Campfire 1229739, broken by moving)
  gives Camp Benefits (1229741) for an hour: the objects' stats. A bare fire gives nothing.
- So it shows only a step you can take: kit and object carried and ready -> place the fire; by a fire -> place the
  object; yours placed in the last 15 min -> `/sit`. Outdoors, not in inns or cities. Setting Camp Benefits, on.
- Left out: other players' camps (nothing tells whether the fire has objects), tents (rested experience only), bots,
  workbenches and Cooking's objects (no stats); Mana Well, Incense Candle and Faction Banner kinds without mana.
- The kits' spells take a ground target (SpellTargetRestrictions 64), the objects' don't: the click on a kit probably
  gives the placing circle and needs a second click on the ground.
- Not verified in game: the whole chain; that Campfire Nearby is readable as a buff; that placing works from the
  button; whether camps are refused in some places.

### 2026-12-27: Buff Reminder: Growl in dungeon groups

- Asked for. Hunter, setting Growl in Dungeons (on): with a group in a dungeon or raid and the pet's Growl on
  autocast, an icon with a red border; a click runs `/petautocastoff Growl`. Outside any instance again, an icon to
  turn it back on (`/petautocaston`), only if it was seen on in there (`growlBack`, per character).
- Autocast is read with C_Spell.GetSpellAutoCast, else from the pet bar (GetPetActionInfo). Checked again on
  PET_BAR_UPDATE. Not shown in combat (no Buff Reminder icon is) nor alone in a dungeon.
- Blizzard's pet bar shows autocast but never says it's wrong; no other addon in use reminds of it.
- Not verified in game: that both slash commands work from the button and that the icon goes after the click.

### 2026-12-27: Trinkets: a key per slot, and an alert when a used trinket is ready
- Keys: `Bindings.xml` (new; the client loads it by itself, a restart is needed once) lists "Use Trinket 1"
  and "Use Trinket 2" in a ForeverGearbox section of the game's Keybindings. Each clicks a hidden secure
  button of its own, not the bar's: the bar's buttons act on the mouse's release only, while a key follows
  the player's "cast on key down" setting (SecureActionButton_OnClick decides). The key shows on the
  bar's button as on the action bars. With the module off the keys do nothing (after combat).
- Ready Alert (`ready`, on by default) and its sound (`readySound`, off; MAP_PING): the button pulses three
  times with the action button template's own highlight when a trinket that was used is ready again in its
  slot. Used = seen worn with a cooldown over 30 s, so the 30 s of putting one on never count. One that
  got ready in the bags gives no alert; one put back on for its last 30 s does. A shared cooldown over 30 s
  would count as a use of the other trinket too.
- Overlap: the game's Cooldown Manager can alert for worn trinkets too, but only for those the player
  adds there, on its own icons.
- Not verified in game: the section and names on the Keybindings page, a key press in combat, how the
  pulse looks, whether the ping is heard well.

### 2026-12-27: Buff Reminder: a dead pet gets Revive Pet, and other wrong reminders

- Seen in game: Call Pet was offered for a dead pet; the click did nothing. A death was known only if UnitIsDead
  said so while the body was there, and a /reload forgot it.
- The death is saved per character (`petDead`), and looked at on UNIT_PET, UNIT_HEALTH and UNIT_FLAGS at once,
  also in combat. A pet dying out of combat shows right away. An unreadable answer no longer counts as alive.
- Died unseen: the game's refusal corrects the button (UI_ERROR_MESSAGE; GlobalStrings of build 1.60.1.71542):
  PETTAME_DEAD -> Revive Pet, PETTAME_NOTDEAD -> Call Pet, PETTAME_NOPETAVAILABLE -> nothing until a pet is seen.
- Warlock: demons other than the Imp cost a Soul Shard (SpellReagents), so without one the Imp is offered; nothing
  while a Demonic Sacrifice buff is on; Incubus (713) is remembered as a last demon.
- Auras that fail to read no longer count as missing, yours or a group member's.
- Reminders go at taxi takeoff, on entering a vehicle and on death, and come back after.
- Seen in game: the sleeping bag's icon said 2m with 47 s left on Well-Rested. Once an icon showed, nothing looked
  again as its minutes ran down (weapon and class buffs too). Now it is redrawn when the number changes.
- Not verified in game: that Call Pet's refusal arrives with that text, and the rest above.

### 2026-12-26: DoT Kill Prediction's stripes solid, with an outline

- Asked for: easier to spot. Stripes are solid white now, and a thin white outline goes round the part, thicker
  where the DoT damage starts, so a small part shows too and is closed off from the bar's empty end. The bar
  keeps its color: no color per DoT, and nothing moves.
- Nameplate: the part lies two of the plate's units inside the bar instead of one, so the outline's corners fit
  in the bar's cut corners. The outline isn't masked there; our mask's dark rim would fade it to half.
  Target frame: Blizzard's mask cuts it. Widths are whole physical pixels on both.
- Previewed on a real screenshot of the plate, on five threat colors; not verified in game (`TESTING.md` A0d).

### 2026-12-26: DoT Kill Prediction's stripes light instead of dark

- Seen in game: hard to see on a dark background. Black stripes were lost beside the dark, empty end of the
  bar, and when the DoTs take only a little health not even one whole stripe fitted.
- Now thin white stripes, twice as many, on the bar's own color a little darkened. Chosen from four
  previews on every threat color. They stand out least on the light gray of tapped mobs. A check compares them
  with an empty bar's color. Not verified in game.

### 2026-12-26: Trinkets: your own pick stays; no swapping back and forth

- Reported: priority and rotation swaps seem wrong, no exact symptom. Two faults, both reproduced offline with
  a list of one Use trinket cooling down, one ready and two without a Use.
- A listed trinket the player put on was swapped back at the next look when a better one was ready, and one
  without a Use always is. In priority mode this also hit a ready Use trinket. Now a pick (menu, queued or
  character window) stays until used, or until a listed trinket that was not ready at the pick gets ready and
  outranks it. Changing the slot's list or priorities, turning Rotation or priorities on or off, or a /reload
  ends that. The slot's tooltip says so.
- A cooldown that starts a moment ahead of the client's clock read as more than 30 s, so a trinket just put on
  passed for used and was swapped off again, over and over. `remaining` never exceeds the cooldown's length now.
- Checks for both, in both modes, fail on the code before. Not verified in game: that the clock slips like
  this on Forever, and that the report is gone.

### 2026-12-25: The log names the addon behind a stall

- Reported: stutters after login, on accepting quests and on looting. The Troubleshooting Log (warlock, 954 s)
  clears us: 1 frame over 5 ms, on looting at most 1.3 ms in one call. Over ten other installed addons react
  to loot, so it is measured instead of guessed.
- Troubleshooting Log: a frame of 50 ms or more is noted with its busiest addons (`C_AddOnProfiler`, LastTime),
  the game's own time and what had just happened (loot, bags, quests, loading screen ...). Seen in game: LastTime read in
  OnUpdate is the frame `elapsed` measures (`game` equals `ms` in every entry of the first log).
- First log (2,124 s, 396 stalls): one other addon was behind 314 of them, 21.8 s in all, recomputing its gear
  advice in steps of 40 to 250 ms after each gear change in the bags or worn, quest or zone change. A trinket
  swapped on mounting (Trinkets) counts as such a change, so mounting stuttered too. Nothing of ours in it.
- Fixed, seen in game (11 errors): DoT Kill Prediction compared a nameplate's `GetReverseFill`, which can be
  secret though its documentation doesn't say so, and left the stripes half set up on that bar.

### 2026-12-25: DoT Kill Prediction's stripes in the bar's own color

- Green stripes mixed two messages: Threat Colors gives color a meaning (green is "all is well" in one
  palette), and green over darkened health hid the threat color on the very mobs about to die. Chosen from
  four previews: black stripes and a little white between them, so the health keeps its color, also one the
  player picked, and a white line where the DoT damage starts. Nameplate and target frame alike.
- The white is 10 %, not the preview's 22 %: there the blue for "you have aggro" looked nearer to the blue
  for "another tank has it" (a check now compares them).
- Calmer than green; the skull stays the signal for the kill. Not verified in game (`TESTING.md` A0d).

### 2026-12-25: DoT Kill Prediction's stripes keep the bar's shape

- Seen in game: on a nameplate the stripes ran into the border at the bottom and the corners. They were a
  plain rectangle; the health texture (`UI-HUD-CoolDownManager-Bar`, its 2x art read) has cut corners, a rim
  that darkens over five pixels and an empty last row, and Blizzard's selection border lies over it. Threat
  Colors recolors that texture, so it always fits.
- Now a mask cuts stripes, gaps and line. Target frame: the atlas of Blizzard's `HealthBarMask`, which its
  own overlays use, read at every update (small mobs have another). Nameplate: Blizzard has no mask there, so
  ours, `Textures/DotShape.tga`. Not the health texture in green: its left end is under half as bright, and
  the stripes would fade there. The inset of a plate unit stays.
- Previewed on the real art; not verified in game (`TESTING.md` A0d). A new file: full restart.

### 2026-12-25: DoT Kill Prediction shows stripes

- Seen in game: the pink tint couldn't be told from the bar colors either. Asked for: stripes. Now green
  diagonal stripes over the darkened health, with a line where the DoT damage starts, on the nameplate
  and the target frame. The pattern has a bright and a dark part, so one of them stands out on any bar
  color, a green one too. Replaces the tint and the Absorb-Edge shadow.
- The stripes are one 16 x 16 tile of our own, repeated over the whole bar and cut to the part, so they
  don't move or stretch. A new file: the game shows it only after a full restart.
- Seen in game on a nameplate, all of the health striped: stripes clear, name readable over them, bronze
  and yellow border free, skull shown. Not yet seen: the target frame, a partly striped bar and a bar at
  full health (`TESTING.md` A0d).

### 2026-12-25: DoT Kill Prediction's tint is pink

- Seen in game: the purple tint was hard to tell from Threat Colors' blue (8080FF) beside it. Compared by
  CIE Lab distance, laid at 80 % over each threat color of both palettes: purple came as close as 15,
  pink (1, 0, 0.78) stays 53 away. Only near-black scored higher, and looks like missing health. Colors
  a player picks for Threat Colors aren't considered. Not verified in game (`TESTING.md` A0d).

### 2026-12-25: DoT Kill Prediction stays inside the nameplate

- Seen in game: the tint lay over the nameplate's name and border. Its level was read from the bar once,
  but the game restacks nameplates all the time (inferred): once the plate went lower the tint was
  above everything on it.
- First fix, seen in game: no tint at all, only the skull. It had made the tint a child of the health bar
  with SetUsingParentLevel. Why that hides it isn't known; don't use it here.
- Second fix, seen in game: the tint is back and inside the frame, but still dims the part of the name
  it covers, although its level and strata are now read from the bar at every update (0.1 s). So equal
  levels don't put Blizzard's OVERLAY texts above our frame.
- Now the name (and the bar's health numbers) are drawn once more above the tint, cut off to the tint's own
  area, so nothing is drawn twice elsewhere. Text, color, font, height and scale come from Blizzard's;
  a secret text is only passed on. The tint's shadow is cut off where the health ends (it is 8 px wide,
  wider than a small tint). Seen in game: name readable.
- Seen in the same screenshot, pixel by pixel: the tint was one pixel taller than the visible bar at the
  top and at the bottom and covered the inner lines of the bronze border. On a nameplate it now keeps one
  unit of the plate inside the fill, in whole pixels, at least one. Not verified in game (`TESTING.md` A0d).

### 2026-12-25: Buff Reminder icons as large as the action bars'

- 45 px instead of 40, the size its frame art is made for. Size 100% now matches the action bars at 100%.
  Not verified in game.

### 2026-12-25: Show Advanced Options per feature

- One switch at the top of every settings page did nothing on some pages, and nobody could tell which
  features it was about. Now each of the nine features with advanced options has its own, under its
  other options and before Reset, listed while the feature is on; the shared one is gone. Saved
  account-wide per feature (ForeverGearboxDB.advanced[module]); the old switch, if on, is kept for all
  nine. Not verified in game.

### 2026-12-25: Changes made in combat

- Settings: changed and changed back in one fight, a setting still changed after it. Blizzard's
  SettingMixin:ApplyValue skips a value equal to the one the setting reads, and ours still read the
  old one. A waiting setting now reads as what was picked, and the last pick of a fight counts. Waiting
  changes are still lost on a `/reload` in combat.
- Button Bag: "Keep on Minimap" ticked in combat gives the button back after it.
- Drawer Macros editor: dragging, dropping or right-clicking in combat says it can't be done.
- Buff Reminder: a size picked in combat reaches the buttons after it, not only the Edit Mode box.
- Not verified in game: all of it (`TESTING.md` A0c).

### 2026-12-25: Performance, from the Troubleshooting Log

- Seen in game (hunter, 6,242 s): 4.0 s of our work in all (0.06%), 6 frames over 5 ms, the worst
  9.7 ms, from the Button Bag's look through the minimap's children (about 3 ms, every 30 s and after
  every fight). Startup 89 ms.
- Button Bag: a child that can never be collected (not a Button, nameless, Blizzard's own) is asked
  once. After combat it looks only when the number of children changed or a button was unticked in
  the menu during the fight.
- Threat Colors: the group member found tanking a mob is asked first next time. In a 40-player raid
  each repaint of a plate asked up to all 80 units; now one while the tank stays the same. A mob
  nobody holds still asks everyone.
- Drawer Macros: cooldown and usability events are listened for only while a drawer is open (74,000
  calls in that session). A bag change rebuilds the drawers only when an item of theirs came or ran
  out.
- Profession Cooldowns: nothing is read during a fight, once after it.
- Execute Icon: a burst of health, power and usability changes updates it once (0.05 s), and the
  spell's description is only parsed again when its text or the combo points changed.
- Not verified in game: all of it (`TESTING.md` A0b).

### 2026-12-25: Crafts Left without the count while the profession window is open

- Cast Bar's Crafts Left shows only the time ("0:36 left") while the profession window is open, since
  the window shows how many are left. Closed, it stays "12 left · 0:36". It follows the window within
  0.2 s, also in the middle of a craft.
- Not verified in game (`TESTING.md` C13).

### 2026-12-25: Loot Feed without Quest Objectives

- The Quest Objectives option (off by default) is gone: the game already prints the same messages at
  the top of the screen. Quest items still show as loot. A saved value of the option is ignored.
- Not verified in game.

### 2026-12-25: Review before new features

- Ammo Count asked for the stack size through a function Forever's docs don't have, so it always took
  200; now `C_Item.GetItemMaxStackSizeByID`.
- Loot Feed and Instant Loot, waiting for another addon: changing one of their options still hid loot
  lines from chat, or turned the game's Auto Loot on. Now nothing changes while they wait.
- Profession Leveling's Shopping List says so when the list couldn't be made; Stockpile's no longer
  says "search" for a list.
- The addon compartment entry opens the settings while Stockpile is off; it said "is off" before.
- Shift-click on a material links it through `ChatFrameUtil.InsertLink` where the client has it.
- `Kit.Call` reports an error with the stack of the line that failed, not of the call around it.
- The welcome line and the first settings page said to turn on what you want; most features are on
  already, so they now say on or off.
- Cleanup: one reader for a trinket's effect, Profession Leveling uses the Kit's auction house
  helpers, an unused saved default (`tripWorth`) gone, wrong or outdated comments fixed, functions only
  the checks use moved to `ns.Test`. The Check Prices queue has checks.
- Not verified in game: ammo room with stacks other than 200, and the material link.

### 2026-12-25: Chat lines and wording

- Chat: every line starts with the addon ("Gearbox Trinkets:"); commands are gold, items are links,
  characters have their class color (Profession Cooldowns saves the class at login, so other
  characters turn from gold to it once they log in), other names are gold.
- The update notices, welcome line, Profession Cooldowns, Instance Limit and quest tracking lines wait
  while the player is in combat or on a loading screen, and 3 s after (`Kit.WhenQuiet`). Lost if the
  player logs out first; Profession Cooldowns' login summary still lists what is ready.
- Wording: counted words have a singular (`|4`), one short form for each unit, sliders for seconds and
  minutes show them, one sentence for "this module is off", list commas, and the 12 longest descriptions cut.
  The rules are in `DEVELOPING.md`, "Texts"; the tests check plurals and units.
- Not verified in game: that `|4` picks the form in the settings' slider values and the red error
  text, that LOADING_SCREEN_DISABLED fires as expected, and how the colors look.

### 2026-12-25: Version messages reworked; the rotation says only what it put on

- Version messages: text from other players was shown in chat as it came, so anyone could put words
  (colors and links too) in the update notice. Now only a plain version number counts, at most one
  major version ahead. A believable but made-up number still passes: there is nothing to check it with.
- A newer version is remembered for 14 days after it was last heard and said at login until it is
  installed. The line says what to do. After an update one line says so, and that new options are
  marked when there are any (`lastVersion`; a copy from before it counts from `newSince`).
- An older copy is answered on the channel it spoke on, after 1 to 5 s, unless someone else said the
  same meanwhile; before, every newer copy whispered it. Someone who joins the group within a minute
  of our last message is told when that minute is over; before, not at all. A battleground group is
  told on INSTANCE_CHAT. A message the game refuses for now is tried again, 5 times at most.
- A whisper's sender is secret while chat is locked (SecretInChatMessagingLockdown): those are left
  alone. A player with your first name and another surname no longer counts as you.
- Trinkets: the rotation said "Put on ..." when it asked for a swap, also when the game refused it,
  and asked again at every look. Now it waits for a swap on its way, says it once the trinket is
  worn, and after 3 refused tries leaves that trinket out for a minute (the next on the list goes on).
- Each has offline checks. Not verified in game: the answers between two copies, INSTANCE_CHAT in a
  battleground (the category constant isn't in the generated docs, so it is checked for), whispers
  while chat is locked, and how a refused swap behaves.

### 2026-12-25: Settings: search, shorter pages, reset, new marks

- Search: Blizzard's settings search reads only names (search tags), a header has none, and each
  module's checkbox is just "Enabled", so a module couldn't be found by its name and a hit didn't say
  whose it was. The header and Enable now carry the module's title and its option, button and color
  names as search tags, so both are listed with a hit.
- A module that is off lists only its header, description and Enabled (Model.RowShown); its options,
  buttons and colors come back when it is turned on. This also ends options two levels down staying
  bright after their module was turned off. After a change made in combat the page is read again once
  it is applied (`NotifyUpdate`).
- Subheadings: an option's `section` is drawn in modules with 8 options or more (Loot Feed, Ammo
  Count, Stockpile); options and buttons without one come first, then each section together.
- Reset Options: a module's last row while an option or color isn't at its default. On/off, who does
  the job, lists and places on screen stay. It doesn't ask first (that would write to Blizzard's table
  of popups); Undo Reset takes its place until an option changes again or the UI reloads.
- New marks: `added = "<version>"` on a module or option puts "New" after its name, or "New Options"
  after the module's, until its description was in view once (`newSeen`, from the next login on). A
  first install marks nothing (`newSince`). It is part of the name, as Blizzard's own label follows
  Blizzard's list. Tagged now: Trinkets' three rotation options, 0.5.0.
- The first page says the settings are shared by all characters and which lists are not.
- Checked in Blizzard's UI source (forever branch): the search, what redraws a page, and that
  Settings.OpenToCategory goes through C_SettingsUtil.OpenSettingsPanel, which opens the window from
  the game's own event.
- Not verified in game: how search results, subheadings, "New" and the Reset row look, the page
  redrawing as Reset and Undo swap, German text widths, and any taint.

### 2026-12-25: Trinkets, Best Spell Rank and surnames: cases that went wrong

- Trinkets, the trinket a mount or Argent Dawn trinket replaced: it was forgotten as soon as the
  swap back was asked for, or when it wasn't in the bags at that moment, so a refused swap (stunned)
  or bags not shown yet around a loading screen left the mount trinket on. Now it stays in `saved`
  until seen in its slot: asked for up to 6 times per ride or visit, looked for up to 30 s.
- Trinkets: Feign Death no longer counts as dead (`UnitIsFeignDeath`); a flight is not riding
  (`UnitOnTaxi`), so no mount trinket goes on for it.
- Trinkets: automatic swaps leave out a trinket that would bind when equipped (`C_Item.IsBound`, the
  item's bind type), and one the game asked about (EQUIP_BIND_CONFIRM and its TRADEABLE and
  REFUNDABLE kin) until it was worn once. Before, every look asked again. The player's own click
  still puts it on; the menu's tooltip says so.
- Best Spell Rank: a spell whose rank text isn't loaded keeps its previous reading until
  SPELL_DATA_LOAD_RESULT. Read too early, a rank 1 passed for the best rank, and buttons kept on
  it on purpose were then replaced.
- Surnames: UnitName's second value on Forever is the surname; new `Kit.FullName(unit)` joins the two
  with the game's own separator. Instance Limit's entries and the Troubleshooting Log are kept by
  full name (old entries move over; an old log only to a character of its class and race), Loot
  Method Warning compares units instead of names, and Profession Cooldowns and Stockpile show the
  surname. Another character's name gains its surname when it next logs in.
- Each has offline checks, which fail on the code before. Not verified in game: that the game shows
  bags late or refuses swaps as assumed, swapping during Feign Death, which question loot that can
  still be traded brings up, and late rank texts.

### 2026-12-24: Trinkets mount swap no longer gives up on a swap still landing

- Reported in game: the mount trinket sometimes did not go on when mounting, until a normal
  trinket was put on by hand first. Likely cause, from the code: a swap still on its way (the
  rotation's, or the mount trinket itself) showed a third trinket in the slot for a moment; the
  mount swap took that for the player's choice and let go, so on dismounting nothing came back
  and the mount trinket stayed on foot. Getting off before the mount trinket landed did the same.
- Now the mount and Argent Dawn swaps wait while a swap in the slot is on its way (the item
  locked, `C_Item.IsLocked`, or the trinket asked for not shown yet, up to 2 s). A trinket the
  addon put on in the last 10 s is not the player's choice: it becomes the one that comes back.
  Picks from the menu still count as the player's.
- Checks recreate both races with swaps that land late. Not verified in game: whether the slot
  is locked during a swap on Forever, and that the report is gone.

### 2026-12-24: Profession Leveling counts your bank and mail before buying

- What waits in your own mail (Syndicator's counts, while Mail and Alts is on; a reagent's
  alternatives too) now counts as owned when the route is planned: it is neither priced nor bought,
  so the cost header and the Cheapest/Fastest choice no longer charge for it. A shopping row now has
  `mail` (to take from the mail) beside `missing` (to buy or make).
- The trip splits a material: the mailbox (first stop) for what the mail holds, the merchant or
  auction house for the rest only. Before, the mailbox was a stop only when the mail held all of
  it, and otherwise the whole amount was bought. The Auctionator list, Stockpile's route wants and
  the price check leave mailed amounts out.
- Found in game: `ReagentsFromBankAllowed()` is false on Forever, so crafting (and Blizzard's
  crafting count, which `SkillUp.Have` uses) leaves the bank out. `SkillUp.InBank` now counts what
  the bank holds beyond that (`C_Item.GetItemCount` with the bank), and the planner treats it like
  the mail: owned and not priced, taken first (bank, then mail, then bought). A shopping row has
  `bank` too; the trip starts with a bank stop (no pin: any banker), and the panel's "in bank" line
  under a material shows again (it relied on crafting counting the bank, so it was always empty).
  Stockpile's route wants and the Auctionator list leave banked amounts out.
- Not verified in game, including whether `GetItemCount` knows the bank away from a banker (if
  not, the bank counts as empty and the old behaviour remains).

### 2026-12-24: Code layout and fixes from a code-quality pass

- Module files now sit in the folder of their settings page (`Modules/<Category>/`: Character,
  Chat, Combat, Groups, Interface, Items, Professions); `Modules/Automation`, `Map` and `Units` are
  gone. Core is grouped by role: `Core/Integrations/` (Auctionator, QuestieDB, MapPin) and
  `Core/Settings/` (the model, the pages, Other Addons). A check keeps each module in its
  category's folder. Module names (saved data) are unchanged. New `.toc` paths: the client needs a
  full restart, not a `/reload`.
- New files: `Core/Diagnostics.lua` (timing and the Troubleshooting Log, out of Kit.lua),
  `Modules/Character/BuffReminderButtons.lua` (Buff Reminder's buttons and events; what is missing
  stays in BuffReminder.lua behind `ns.BuffReminder`), `Modules/Professions/LevelingText.lua` and
  `LevelingRows.lua` (the panel's texts, tooltips and clicks, and its row drawing, out of
  LevelingPanel.lua), and `LevelingPrices.lua`, `LevelingRecipes.lua` and `LevelingJob.lua` (prices;
  reading recipes, levels and ranks; the route job and the module's events, out of Leveling.lua). PetPet dropped from OptionalDeps (nothing used it).
- Fixed: DoT Kill Prediction's Test button on its settings page called a table that had moved and
  errored; it runs again, with a check that presses it.
- Fixed: Stockpile's "Mark List Items at Merchants" option did nothing (the marks showed even when
  it was off); now off hides them at once. Not verified in game.
- Fixed: Troubleshooting deleted its saved log at login after a `/reload` in combat even when it
  was on (it asked whether the module had started, which waits for combat to end); it now asks
  the saved choice.
- Fixed: Profession Leveling under Cheapest could cost a material at its auction listings when a
  merchant sold it for less (the scan's price looked cheaper than the merchant's, the listings
  showed it was not); the cheaper merchant now wins. Fastest still takes the nearer auction house.
- Fixed: while `/fgb profile` timed things, a timed call handed back at most three values.
- Threat Plates renames the old "ftp" palette once when it turns on, instead of on every color.
- Errors in settings-page buttons, settings rules, Other Addons rules, notices and Auctionator
  price listeners all go through Kit (`Kit.Call`, `Kit.CallOnce`: once per rule); a failing notice
  rule is now reported instead of swallowed. Delayed calls in modules use Kit timers (new
  `Kit.After` for several at once), so none runs after its module turned off.
- BetterTracker is in OptionalDeps (Quest Level Watch waits for it); a check keeps every addon a
  module waits for there, and another keeps the Core.lua `ns` list complete.
- A failing `shown`/`usable` rule on a settings row, or on an Other Addons row, is now reported once
  (Blizzard's error handler) instead of being swallowed.
- Profession Leveling: the files after Leveling.lua fill in functions it starts as no-ops, so it no
  longer asks whether each one is there; behaviour unchanged.
- Forever-only calls: game APIs listed in Forever 1.60.1.70862's generated docs are called
  directly, with no check that they exist (pcalls that catch restricted or failing calls stay).
  Templates found in that build's UI source (slider, dropdown, dialog border, reset button, input
  box, side tab, ItemButton, tooltip box, panel) are created directly, without a plain fallback.
  Dot Kill reads the target's debuffs with C_UnitAuras.GetUnitAuras alone. `C_PetJournal`'s
  item lookup is not in those docs and keeps its check. Checks keep new code from probing again.
- Fields that only the checks read moved to `ns.Test`; unused ones were removed. A check keeps every
  field on a shared table read by the addon itself.
- Tests: `luajit tests/run.lua --only name,...`; every check file runs on its own; new checks for
  the trip and auction helpers, Edit Mode nudging and the panel's rows. Not verified in game: the
  moved and split files load in game, and the templated frames look as before (verified offline
  only).

### 2026-12-21: Trinket effect waits and status

- Added a separate 0–60 second after-use rotation delay, initially zero. A readable item cooldown
  longer than 30 seconds estimates use time, so shared cooldowns can cause a false wait and short
  uses can be missed. The existing post-combat delay remains independent; manual picks and place
  swaps bypass both. Repeated events no longer postpone an already scheduled rotation recheck.
- Rotation also watches for a short player buff or totem starting near the estimated use, with a
  1.5 second grace and a 180 second limit on time-based guesses or unreadable effect information.
  An exact spell-ID aura is still held while present. Guesses can match unrelated effects, miss
  actual effects, or stop holding long effects at the limit. The player's aura lookup may silently
  return nothing for a restricted aura; nil is not proof of absence. Manual and place swaps can
  still end an effect. Tooltips explain combat, delay, effect and inaccessible-data waits.
- Forever API declarations checked against Gethe/wow-ui-source forever commit d3c9f5a2632e742b0314bd01ac547abf30d4b8f5
  (1.60.1.71542); API access, timing and event delivery still need real-client confirmation.
  Manual in-game testing was chosen for this work. Tooltip appearance, German wording, controller
  cursor, directional focus, combat/taint and performance are unverified. Offline checks pass.

### 2026-12-21: Distinguishable trinket numbers

- The trinket menu now prefixes rotation-order numbers with R and priority numbers with P
  (V for German Vorrang); hovering a listed item names its number. The same list and controls
  remain, with only the active mode's number shown. The markers are passive and add no focus
  stops; controller-cursor access, directional navigation, and readability in both languages
  still need checking in Forever. The player chose a manual in-game check; not yet seen in game.

### 2026-12-21: Optional trinket priorities and rotation delay

- The existing rotation remains the default. An optional mode assigns priority 1–5 per trinket
  and slot: a ready higher priority replaces a lower one after a detected effect ends; equal
  priorities keep a ready worn trinket. A listed flyout entry's right click cycles its priority;
  the worn trinket is listed too. Existing rotation lists stay intact, and new priorities start at 1.
- An optional 0–60 second delay after combat affects rotation only, not place swaps or manual
  choices. The wait restarts after another fight; the default is 0. Existing torch and combat
  safeguards stay. Offline checks pass.
- Seen in game: after Chained Essence of Eranikus was used, the rotation equipped Jewel of the
  Guard Captain; the player reports this happened only after the poison cloud disappeared. This
  observation does not establish how the effect was detected. Returning to higher priority and
  the post-combat delay still need separate in-game tests.
- Controller: native settings are retained; flyout pointer actions and controller-cursor access
  need in-game checking. Directional navigation has not been verified. English and German text
  added; neither localized layout nor the German wording has been reviewed in game.

### 2026-12-21: Trinkets and the Night Watchman's Torch

- Seen in game: swapping a trinket removes the torch and its buff. The torch is a visual effect,
  not a weapon: the main hand still reports J'Alai Flayer (279887), which was wrongly recorded as
  the torch and blocked automatic swaps even with no torch active. Its buff is spell 1309410.
- Automatic swaps now wait while that buff is active or cannot be checked; manual picks still work.
  UNIT_AURA triggers another check when the buff ends. The player reports the change seems to work
  in game; torch protection and swapping after the buff ends have not been separately confirmed.

### 2026-12-19: Profession Leveling tab switching, from the log

- Seen in game (Troubleshooting Log, 348 s, 17 profession tab switches): planning 249 slices,
  924 ms in all, slices up to 32 ms (35 over 5 ms) against the 3 ms budget; the debounced re-plan
  timer up to 13 ms (its first slice runs in it). Switching still felt slow: the kept route was
  shown only when the re-plan started, and the re-plan waits 0.3 s, up to 1.5 s while the
  window's list updates keep coming during a switch.
- Now the kept route shows as soon as anything asks for a re-plan (before the wait).
- The log now notes each slice over 8 ms (`slowSlices`: ms, the step it started in and the one it
  ended in: read, plan:choose, plan:value, kept:..., compare:...), to find the stretch with no
  pause. Not seen in game yet.
- Its first run (22 s): 3 slices over 8 ms, two of them up to 20.6 ms from the read's end into
  the first planning round (read -> plan:choose). That round prices every reagent for the first
  time, and in Fastest finds each one's nearest merchant, pausing only once per recipe. Now a
  pause point after each first price and merchant lookup, and one before planning starts. Not
  seen in game yet.
- Its next run (26 s): planning slices peak 7.6 ms (was 20-32). Still, every tab switch planned
  again behind the kept route. Now a kept route remembers a change count (raised by everything a
  route rests on: SkillUp.Forget on prices, bags, recipes learned, item and spell info; skipped
  recipes; Plan Again; settings) and is used as it is, with nothing planned, while that count, the
  skill and the target are unchanged. A plan still running for the tab you left is dropped, and a
  finished one for a profession no longer shown is kept for its tab but not put on screen. Slices
  are timed by GetTimePreciseSec (debugprofilestop only as a fallback: any addon can reset it).
  Not seen in game yet.

### 2026-12-19: FPS and Latency drops its tooltip; DoT tint under the bar's border

- FPS and Latency: checked in the Forever source (Blizzard_PerformanceBar, PerformanceBar.lua
  MainMenuBarPerformanceBarFrame_OnEnter, used by the Game Menu micro button): its tooltip lists
  home and world latency, framerate, bandwidth and the addons using the most memory, the same as
  ours. Our hover tooltip, its memory reading and its "Tooltip" option went (saved value left
  unused); the always-visible numbers stay (what the game lacks). Not seen in game yet.
- DoT Kill Prediction, seen in game: the tint darkened the nameplate's lower border and the name
  on it was harder to read. The tint's frame sat 5 levels above the health bar, over its border
  and the name. Now at the bar's own level (holder and tint), as Blizzard keeps its prediction
  parts inside the bar; the skull keeps its own HIGH strata. Not seen in game yet.

### 2026-12-19: Hide Chat Input only adds to the IM chat style

- An audit of every module against Blizzard's Forever UI (private, dev/blizzard-overlaps.md) found
  Hide Chat Input's notice backwards. Checked in the source (Blizzard_ChatFrameBase/Shared/
  ChatFrameEditBox.lua, ClearChat and Deactivate): the Classic chat style hides the box while you
  aren't typing; IM keeps it shown at 35 %. The notice said IM already hid it, and showed in IM.
- Gearbox adds to what the game does and never repeats it: the "While Typing" mode was the Classic
  style, so it went, with the "Show the Box" option (its saved value is left unused). The module
  now acts only in the IM style (fades the box out; back while typing or with the mouse over the
  chat, Hide Delay after), follows a style change (CVAR_UPDATE chatStyle), and under Classic leaves
  the box to the game with a notice that says so. Not seen in game yet.

### 2026-12-19: DoT Kill Prediction and Mana Cost Preview take Blizzard's own look

- Asked in game: the flat purple block with a white line didn't blend in. Checked in the Forever
  UI source (unit frames, nameplates, raid frames): Blizzard draws health that will go (heal
  absorb) with Interface\RaidFrame\Absorb-Fill and an Absorb-Edge shadow at each end (8 px, the
  right one mirrored), and the player frame's mana cost prediction with the mana bar's status
  atlas (UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Status) in POWERBAR_PREDICTION_COLOR_MANA
  (set at run time; 0, 0.447, 1 as the class nameplate bar's fallback), no edge. Neither has a
  white line.
- DoT tint: Absorb-Fill tiled (REPEAT, horiz/vert tile) in the reverse-filled StatusBar, purple at
  75 %, Absorb-Edge (8 px, mirrored on a reversed bar) where the damage starts. Still a StatusBar
  on secret health: nothing measured.
- Mana Cost Preview: that atlas and colour, no edge; red at 80 % over the whole fill when the mana
  isn't enough. A plain fill if the atlas is missing.
- Seen in game: Absorb-Fill is dark red of its own; tinted purple it turned the nameplate bar
  maroon and hid the health colour. Now the tint draws the health bar's own texture again (read
  from its fill: GetAtlas, else GetTexture; UI-StatusBar if neither), purple at 80 %, as Blizzard
  draws heal prediction on the target frame; the Absorb-Edge shadow stays. Not seen in game yet.
- Blizzard's own player frame already shows a cast's mana cost (ManaCostPredictionBar, from
  UNIT_SPELLCAST_START). Decided: Gearbox adds to what the game does and never repeats it, so
  Mana Cost Preview no longer previews a cast; it previews only a spell under the mouse (action
  bars, spellbook), before you cast it. Its option "Spells Under the Mouse" went (it was now the
  whole module); a saved value of it is left unused. Casts are still noted in the
  Troubleshooting Log (predicted cost against what was taken), which checks the hover figure.

### 2026-12-19: Trinkets after a dismount in combat

- Seen in game: knocked off the mount by an attack, the Carrot stayed on through the fight (the
  game allows no trinket swap in combat) and the player's own trinket went back on once it ended.

### 2026-12-19: Profession Leveling hitch when the window opens

- Seen in game (hunter, level 50, Troubleshooting Log over 87 s): the addon profiler showed a
  40.8 ms peak and 22 frames over 5 ms on opening the profession window. Our own timings: route
  job 84 slices, 366 ms in all (about twice as before, since both modes are planned), slices up
  to 11 ms against a 4 ms budget, 8 of them slow; the panel's redraw 14.6 ms once (its first
  draw). The rest of the 40.8 ms is work our profile doesn't time (Blizzard's profiler counts all
  of the addon).
- Changed: the route shows as soon as it is planned; the other mode's plan (for the comparison
  row) follows in later slices. The planner's costing (shopping list, valuing a route) now pauses
  too, so a slice ends near its budget; budget 3 ms. Not seen in game yet.
- Seen in game after that: the comparison row kept coming back with new figures; 197 ms peak, 47
  frames over 5 ms; the log had 454 planning slices (1.4 s) and 28 panel redraws in 62 s. Cause:
  an item the plan read before the client had it set one flag, and then any item info arriving
  (other addons, tooltips) threw the recipe read away and planned again, which set the flag again
  while any item was still missing. The comparison plan reads more items, so it kept going. Now
  the plan keeps the IDs it asked for and plans again only when one of those loads
  (GET_ITEM_INFO_RECEIVED itemID, success); one that fails to load is dropped. Not seen in game yet.

### 2026-12-19: Profession Leveling's cost wording

- Seen in game: Cheapest "Spend 193g, After selling 18g" beside Fastest "Spend 185g, After
  selling 67g" was confusing: Cheapest paid more and the money back read as "-174g". Figures
  unchanged; header now "Up front" / "In the end"; tooltip "What the route costs", "Paid up
  front", "Merchants pay you back +174g" (green), "In the end", and a note that Cheapest plans
  for the least gold in the end, so it can pay more up front than Fastest.
- Header on two lines (each its own FontString: one string with a line break shows only its
  first): "Up front 193g" above (gold label), "In the end 18g" below in small type (tan label,
  figure green when it earns); one figure, unlabelled, stays centred in the row. The hover area
  covers both.
  Seen in game: both lines drawn on top of each other, because each line's left anchor (on the
  menu) also set its height, at the row's middle; both anchors now carry the same offset.
- Cheapest and Fastest compared: the route job also plans the other mode (fresh, never a kept
  plan; planning takes about twice as long, still sliced), and each result keeps its stops
  (merchants it buys from plus recipes it learns, as the planner scores them). A row above Next
  says what the other plan would change ("Fastest: 2 fewer crafts, 3 fewer stops, 49g more in the
  end. Click to switch."; on Fastest the gold leads); "plans the same route" when nothing differs;
  nothing while a material has no price. Crafts alone would undersell Fastest: in game it saved 2
  of 76 crafts for 49g, so its gain is mostly stops. Not seen in game yet.
  Seen in game: the row blinked out on each re-plan (bags, prices) until the other plan was made,
  and the sentence took two lines. Now the last comparison stays until the new one is in, and the
  row is one short line, "Fastest: -127 crafts · -2 stops · +15s 86c"; its tooltip has the
  sentence, what a stop is, and "Click to switch".
  Seen in game: the list still jumped when the row first came in (no earlier comparison to keep).
  Now its place is held meanwhile ("Comparing with Fastest...").
  The row is now plain text, no click and no highlight: a click dropped the kept plan and planned
  everything again from an information line; the tooltip says to switch in the menu above.
- Switching profession tabs read the recipes again and planned both modes from nothing (slow
  since the 3 ms budget). Now each profession's last recipe read and route are kept (one per
  profession, by ListKey): switching back shows its route at once and plans again behind it,
  without reading the recipes. Setting changes and turning the module off drop them; new prices
  drop the reads. Not seen in game yet.

### 2026-12-19: ForeverGearbox 0.4.0

- Released: everything since 0.3.0 (2026-12-18). Needs a full game restart (new files: DoT Kill
  Prediction, its durations, Troubleshooting Log, Minimap Button, Execute Icon, Gathering Skill,
  Profession Cooldowns, Loot Method Warning, Mana Cost Preview).

### 2026-12-19: First Troubleshooting Log (warlock, level 8, 752 s): what it showed

- Profiler (in game): RecentAverageTime 0.0026 ms in Undercity and 0.0023 in a fight; PeakTime
  13.9 ms. The log's worst frame: Profession Leveling's panel refresh timer (LevelingPanel.lua
  1198, 10.9 ms) and its step timer (Leveling.lua 841, 7 ms), with the profession window open.
  Everything else under 2.6 ms peak; DoT Kill Prediction 0.85 ms at most per cast.
- DoT Kill Prediction: 16 DoTs, all timed from casts (auras hidden 30 of 30 reads in combat);
  hit amounts secret 66 of 66. Most DoT damage shown per mob 34-47 (Corruption 40, Immolate's
  ticks 26) against level 6-8 mobs of far more health: the skull had nothing to show. It shows
  only once the mob is down to what the DoTs still do.
- All 5 outcomes were "switched": a mob that died after its DoTs ran out was never noticed (the
  death check sat after "nothing left: return"), so targeting the next one logged "switched", and
  DoTs still timed on a dead mob were kept out of learning as if lost from sight. The death check
  now comes first (UnitIsDead is never secret).
- The log's key was "Corvin-": GetRealmName is empty here. Now the name alone; the old key is
  carried over.
- Threat Plates: 7 targets, threat 3 (dpsAggro), as expected solo.

### 2026-12-19: Review of DoT Kill Prediction, Troubleshooting Log, Minimap Button

- DoT Kill Prediction: a recast while auras are hidden (in combat) added a second entry beside the
  one read from its aura before combat, so the tint and skull counted that DoT twice (skull too
  early). A recast now replaces every entry of that spell. Out of combat a channel's own aura
  (Drain Life) was counted on top of the channel: skipped now.
- The skull window's HIGH strata was set at creation, then the holder's SetFrameStrata in attach
  (which its children take on) put it back under the target frame's art: set after it now.
- UNIT_SPELLCAST_SENT names were kept per cast GUID and never dropped for casts that didn't land:
  only the last one is kept. The update loop no longer makes two tables per tick (10 Hz).
- Kit.Timed built its "module: what" label per call while timing; the Troubleshooting Log keeps
  timing on all session, so labels are made once per pair now.
- Texts said "shade" and "beside" for the nameplate: now the purple tint, where the skull sits,
  and how to read it (the purple reaching the start of the bar means the DoTs kill alone).
- Looked at, left as is: Minimap Button (own frame on Minimap, nothing protected); loot feed rows
  take the mouse out of combat for the Loot History click (click-through in combat stays); the log
  calls in Execute Icon, Mana Cost Preview (cast-time spells only: instant casts fire no START),
  Threat Plates, Instance Limit and Gathering Skill run only while the log is on.

### 2026-12-19: Minimap Button; Loot History from the loot feed

- New module GearboxMinimapButton (Interface, on by default; new file: full client restart): a
  gear button on the minimap edge, dragged around it (angle); left-click the settings, right-click
  Loot History. Named ForeverGearboxMinimapButton, so Button Bag collects it. The addon
  compartment entry stays as it was (Stockpile's window takes it over while Stockpile is on).
- Loot Feed rows: left-click opens Loot History, the tooltip says so; rows now take the mouse out
  of combat even without a link or dismiss (still click-through in combat).

### 2026-12-19: Every chat command also has a button

- Already had one: /stockpile (Stockpile), /loot (Loot Feed: Loot History, Open), /instances
  (Instance Limit: List), /cooldowns (Profession Cooldowns: List).
- Added: DoT Kill Prediction "Show the Skull: Test" (/dotkill test), Threat Plates "Why This
  Color: Explain" (/threatplates why), Troubleshooting Log "Profile: Start / Report" (/fgb profile,
  now ns.Profile).
- The first page's Chat Commands list had 5 of 8: /cooldowns, /dotkill test and /fgb profile
  added; /threatplates mentions "why".

### 2026-12-19: Troubleshooting Log, for the whole addon

- New module GearboxTroubleshoot (Interface page, off by default; new file: full client restart).
  On: ForeverGearboxDB.troubleshoot["Name-Realm"], one log per character (own characters only),
  carried on across /reload and logins (entries carry a session number; class, race and level
  refreshed at each), so playing several classes leaves a log for each; the /fgb profile timing runs and is saved at logout or /reload (each module's calls,
  total, longest, calls over 5 ms; startup). Off, or off at login: nothing noted, log deleted,
  the profile stopped if the log started it. /fgb profile still works beside it.
- Kit.Log(module, list, entry) (last 80, stamped with time and combat) and Kit.LogCount; no-ops
  while off. What modules note:
  - DoT Kill Prediction (replaces its own `record` option): DoTs tracked with their estimate;
    each fight's outcome (mob name, never a player's; the most DoT damage left shown; died,
    survived or switched); learned ratios; aura reads and hit amounts counted readable/hidden.
  - Execute Icon: each finisher cast, its estimate, whether the target was dead 0.5 s later;
    learned ratios.
- Found in game (the saved error log, session at 12:17): the first recorder measured the skull bar
  (GetRight on its fill) to log "lethal": "Can't measure restricted regions ... Lua Taint:
  ForeverGearbox", 600 times, the game's "too many errors in your UI" message. A region laid out
  from secret values can't be measured by addons. The error also cut show() short before it set
  the bars, so with the recorder on the skull never drew. No skull or icon state is logged now;
  a check makes measuring raise and expects the bars drawn.
  - Mana Cost Preview: each finished cast's predicted cost and the mana it took 0.2 s after.
  - Threat Plates: on each target change in combat, the /threatplates why inputs ("secret" where
    hidden) and the state chosen.
  - Instance Limit: the scope it learned. Gathering Skill: each node it learned.
- Left out: Lua errors (the game passes ours to its error handler, which error addons collect).

### 2026-12-19: DoT Kill Prediction for every class

- Data/DotDurations.lua kept heals over time (Renew, Rejuvenation, Riptide), mana drains (Drain
  Mana, Viper Sting) and Hellfire, which the module would have counted as damage: the generator
  now also reads SpellEffect and keeps only an aura on the enemy target (ImplicitTarget 6) that
  deals periodic damage or drains health (EffectAura 3 or 53). 268 -> 186 spells: warlock, priest,
  druid, hunter, mage, rogue, warrior, shaman, paladin (Holy Fire) DoTs.
- Only an enemy target is tracked (UnitCanAttack: never secret): a friendly one got the tint from
  a heal over time. With no target, a cast no longer counts (nil == nil before).
- The recorder is in the module, so it works for any class that has it on. Not checked in game
  except on a warlock: Arcane Missiles (its damage is a triggered spell) and finishers whose length
  depends on combo points (Rupture) aren't in the data; projectile DoTs (Serpent Sting) start a
  little after the cast.

### 2026-12-19: Mana Cost Preview looks like DoT Kill Prediction

- Same shape for "the part of the bar that is about to go": a 55 % tint with a 2 px white edge
  where it starts; a colour each (mana pale blue-white, DoTs purple). Was white at 35 %, no edge.
  Not enough mana: still red over the whole fill, no edge.

### 2026-12-19: DoT Kill Prediction recorder is the player's choice

- Option Record for Troubleshooting (advanced, off by default). Off, or off at login: nothing is
  recorded and ForeverGearboxDB.dotProbe is deleted. Kept as a feature, not temporary.

### 2026-12-19: DoT Kill Prediction: recorder results; skull layering, /dotkill test

- Recorder, warlock, 10 DoTs over a few fights: UNIT_COMBAT hit amounts secret 50 of 50 (as the
  docs say: confirming DoTs by their ticks is off); auras hidden 23 of 23 reads in combat, readable
  9 of 9 out of it (all DoTs were timed from casts, as built for). Learned: Corruption 0.833
  (weight 6), Immolate 0.981 (weight 2).
- Seen in game: the tint shows (on a nameplate addon's plates too); the skull never showed. Unknown whether
  the DoTs ever reached lethal. The skull window is now strata HIGH (a kill icon there can end up
  hidden under Blizzard's target frame art), the recorder counts each update's skull state from
  layout (fill's right edge at the window's: lethal; or unreadable), and /dotkill test shows the
  skull in full on the target for 5 s to check where it sits.

### 2026-12-19: DoT Kill Prediction recorder (temporary)

- ForeverGearboxDB.dotProbe, fresh each session, nothing shown in game: aura reads allowed or
  hidden (in and out of combat), UNIT_COMBAT hits on the target while DoTs are tracked (action,
  flag, school, amount or "secret"; a secret is never stored), and each DoT tracked (name; aura,
  cast or channel; start; duration). Last 80 of each. To read after a /reload: whether hit amounts
  are readable on Forever (docs: SecretValue) before confirming DoTs by their first tick. Remove it
  once that is known.

### 2026-12-19: DoT Kill Prediction made easier to read and harder to fool; Cast Bar name left

- Seen in game (warlock, a nameplate addon's plates): it works, but the black shade was hard to see on the
  red bar and the skull was small, left of the plate over Questie's quest icon. Now: light purple
  tint (0.78, 0.45, 1, 0.55) with a 2 px white edge where the DoT damage starts; skull 26 px beside
  the target frame (left), 22 px above the right end of a nameplate; Skull Size (advanced, 60-200 %).
- Findings: enemy auras are secret in
  combat and reading them raises (our timing from casts is the in-combat path);
  casts go to the mob UNIT_SPELLCAST_SENT names, not always the target (focus/mouseover macros,
  the game's Mouseover Cast), so a cast whose sent name isn't the target's is left out; damage
  channels (Drain Life, Drain Soul, Mind Flay) count while channelled, by UnitChannelInfo's times;
  reversed health bars get the tint from their other end; the update loop's frame hides while
  nothing is tracked (no OnUpdate cost when idle).
- Left out for now (ideas there, more work): confirming a DoT by its first tick (UNIT_COMBAT;
  documented as a secret amount here), immunity per creature type, Bane of
  Agony's back-loaded ticks, stacking DoTs, debuffs that raise DoT damage, party DoTs, drawing on
  a nameplate addon's own bars (there the nameplate part may not show; the target frame does).
- Cast Bar: the simplified name is left-aligned (starts where the fill starts, never runs into the
  timer; TIMER_ROOM 40 px kept free) at 11 px, outlined, for reading over the bright fill.

### 2026-12-19: DoT Kill Prediction (new module, Combat); Cast Bar name larger

- `GearboxDotKill`, on, every class: the damage your DoTs on the target will still do, shaded
  (black 55 %) on the end of the target frame's and the target nameplate's health fill, and a
  skull left of the bar while it is at least the target's health. Options: target frame, plates.
- DoTs: any HARMFUL|PLAYER aura on the target whose description has a number equal to the aura's
  duration: the number before it is the damage over time, one more before it an initial hit;
  percentages skipped. Language-neutral; Siphon Life per tick (every 3 s). Forever renames Curse
  of Agony to Bane of Agony (back-loaded: the linear estimate errs low).
- Health secret: reverse-filled StatusBar over the health fill (max = health, value = damage
  left) and Execute Icon's clipped skull bar. Ours, anchored to Blizzard's bars; nothing set on
  theirs; IsForbidden checked.
- Learning: Kit.MeterTotals (moved from Execute Icon with Kit.BlendRatio) after combat, per spell
  name, per character: each aura's share that ran while watched, plus its initial hit; an aura lost
  from sight before it ended (target changed) keeps its spell out of that fight.
- Auras restricted (C_Secrets.ShouldAurasBeSecret; a read then raises and names us, as Buff
  Reminder found; enemy auras are expected hidden in combat): nothing is read. A DoT cast then is
  timed from the cast at the current target, its duration from Data/DotDurations.lua (generated by
  tools/gen_dot_durations.py from SkillLineAbility, Spell, SpellMisc, SpellDuration: 268 player
  spells whose description has "$o.. over $d" or "every $t.. $d"), else the one its aura showed
  before (module.db.durations). The target dying ends them (what ran counts toward learning).
- Cast Bar: the simplified spell name is GameFontHighlight (12) instead of
  SystemFont_Shadow_Small; the timer inside stays at most 10.
- Not verified in game: aura fields readable in combat on Forever, descriptions rendering the
  duration as a plain number ("12 sec"), the shade lining up with the target frame's fill, the
  plate's healthBar field, the skull texture path.

### 2026-12-19: Settings regrouped and trimmed

- Groups are now Character, Chat, Combat, Dungeons & Groups (`groups`), Interface, Items,
  Professions (was 10, three with one or two modules). Moved: Threat Plates, Execute Icon,
  Interrupt Alert, Mana Cost Preview, Five Second Rule -> Combat; Instance Limit, Loot Method
  Warning, Auto Need -> Dungeons & Groups; Pet Food, Track Quests by Level -> Character; Button
  Bag -> Interface; Instant Loot -> Items. Only `category` changed: module IDs and settings stay;
  files stay in their folders (a folder no longer names the group).
- On by default now: Mana Cost Preview, Five Second Rule, Pet Food, Execute Icon. IsAvailable
  keeps each idle for other classes; a player who turned one off keeps it off (only unset
  settings follow the default). Ammo Count stays off (no class gate), Best Spell Rank and Trinkets
  too (they change bars or put one on screen).
- Instance Limit: cap, window and scope are advanced. The scope is learned: turned away while some
  dungeon is full for the account but none for this character alone -> account; a new copy
  entered while the account had already filled that dungeon -> character; said once in chat.
  Both assume the cap setting is right. A List in Chat button (= /instances) on its page.
- Profession Cooldowns: /cooldowns and a List in Chat button: every known cooldown, ready or the
  time left.
- Advanced now: Ammo Count's colors, which sound, when to play it, show space, buy-to, amount and
  chat; Buff Reminder's Running Out and Dismiss For. Righteous Fury's checkbox shows for paladins
  only.
- Not verified in game: the pages as they now look.

### 2026-12-19: Loot Method Warning (new module, Items)

- `GearboxLootMethod`, on: a red chat line (and the raid warning sound, option `sound`) when a
  group someone else leads uses free-for-all, or master loot by someone else (option `master`).
  Once per method; again after the method changed, a new group, or a /reload in the group.
- Never while you lead: you chose it (this also keeps groups another addon forms for you, with
  free-for-all set while you lead, quiet).
- C_PartyInfo.GetLootMethod (method, partyID, raidID; Enum.LootMethod Freeforall 0,
  Masterlooter 2); events GROUP_JOINED, GROUP_ROSTER_UPDATE, PARTY_LOOT_METHOD_CHANGED coalesced
  0.5 s, GROUP_LEFT.
- Not verified in game: that the method is readable right after joining (a later roster update
  covers it otherwise). New file in the .toc: full client restart.

### 2026-12-19: Profession Cooldowns (new module, Professions)

- `GearboxProfCooldowns`, on: at login one chat line with every tracked cooldown ready now (this
  character and, option `others`, the others of the account); while playing, a line (and the ready
  check sound, option `sound`) the moment one comes ready. Each ready cooldown is said once per
  session start, then again at every login until used: that's the reminder.
- Tracked, from Forever's SpellCooldowns/SpellCategories (build 1.60.1.71542): transmutes sharing
  category 310 (Arcanite and Forever's Legionite 47 h, elementals 23 h, Refined Scale of Onyxia),
  Mooncloth 95 h, Salt Shaker (item 15846) 71 h. Iron to Gold and Mithril to Truesilver (1 h, own
  cooldown) are left out.
- A character counts once its cooldown is seen running or IsSpellKnown says so (recipes may not
  count as known: then the first use teaches it). Saved as server time in module.db.chars by GUID;
  a secret (SecretWhenCooldownsRestricted) or missing answer keeps what was saved. The Salt Shaker
  is read only while in the bags.
- Not verified in game: whether IsSpellKnown is true for recipes on Forever, that the cooldown is
  already readable 5 s after login, and that the shared transmute cooldown shows on every
  transmute ID. New file in the .toc: full client restart.

### 2026-12-19: Gathering Skill (new module, Professions)

- `GearboxGatherSkill`, on: under a herb's or vein's name in the world tooltip, "Herbalism 150
  (yours: 132)", colored red below the level, then orange, yellow (+25), green (+50), gray
  (+100); gray without the profession. Tooltips through TooltipPostCall for
  Enum.TooltipDataType.Object; skill from GetProfessionInfoBySkillLineID (182, 186) plus
  skillModifier.
- No client table links node names to skill: the nodes are the server's, and the Lock table has
  levels without names. So: Classic's nodes by English name, each level checked to be one of
  Forever's herbalism/mining lock levels (Lock, build 1.60.1.71542); Forever's own levels (herbs
  25, 75, 130, 140, 215; mining 25, 50, 100, 300, 310) are learned from the game's refusal
  ("Requires Herbalism 215", ERR_USE_LOCKED_WITH_SPELL_KNOWN_SI read at runtime, English fallback)
  within 10 s of that object's tooltip, kept account-wide in ForeverGearboxDB.gatherSkills.
  Other client languages: learned nodes only.
- Not verified in game: that world-object tooltips come as TooltipDataType.Object with the name on
  line 1, that the game doesn't already add a skill line of its own, and the refusal's wording.
  New file in the .toc: full client restart.

### 2026-12-19: Execute Icon (new module, Interface)

- `GearboxExecute`, off by default (class specific): the finishing blow's icon (Execute, Hammer of
  Wrath, Shadowburn, Shadow Word: Death, Ferocious Bite, Eviscerate) while its hit would kill the
  target. Placed in Edit Mode (default just above the character). Hunters and shamans have none.
- Health is secret (UnitHealth SecretReturns), so a StatusBar compares: max = health, value = the
  hit, the bar 1000 icons long in a frame one icon wide that clips it; the icon rides the fill's
  end and is inside only when hit >= health.
- Hit: the low end of the best known rank's description (range, finisher row for the combo points,
  else first number; extra rage/energy x "each extra point of ... into N" where readable), times a
  ratio learned after each fight from C_DamageMeter (Current session, DamageDone, the player), crits
  taken out with the crit chance; kept per character. Until learned: 1 for spells, 0.65 for melee
  (armor unknown; a guess). UNIT_COMBAT's amount is secret on Forever, hence the meter.
- Best rank by name from the spellbook: Best Spell Rank's reading moved to `Kit.SpellbookRanks`.
- IDs (any rank, for the name) checked in Forever's SpellName table, build 1.60.1.71542; Shadow
  Word: Death is 401955 there (plus Forever's own 13095xx-13096xx ranks).
- Not verified in game: the clipping trick, the meter's Current session right after combat (retried
  6 x 0.5 s), whether the meter's total includes overkill (counted as not: errs low), Forever's
  description wording for each spell (English patterns for the extra-power part only), and
  IsSpellUsable's answer in combat. New file in the .toc: full client restart.
- tests/run.lua's "every module started at login" leaves out modules not available to the test's
  hunter.

### 2026-12-19: /threatplates why

- Seen in game again: a mob on the hunter's pet mostly turns blue now, but sometimes stays red.
  Cause not known yet. `/threatplates why` (with that mob targeted) prints what the color was
  worked out from: your threat, its combat flag, your pet's threat, whether it targets your pet
  (each as a value, nil or "hidden"), the role and the color chosen. Run it the next time it
  happens; the hidden input tells which fallback is missing.

### 2026-12-19: Mana Cost Preview (new module, Units)

- `GearboxManaCost`, off by default like Five Second Rule (mana classes only). Shades on the
  player frame's mana bar the part a spell will use: while it is cast, and (option Spells Under
  the Mouse, on) while a spell's tooltip is shown on GameTooltip (action bars, spellbook). Red
  over the whole fill when the mana isn't enough. Flat mana costs only; channels pay as they
  start, so they aren't previewed.
- Our own overlay on PlayerFrame_GetManaBar(), one level below Five Second Rule's spark; the bar
  itself is never touched. UnitPower can be secret (SecretWhenUnitPowerRestricted): then nothing
  is drawn. Spell tooltips through Host's TooltipPostCall (Enum.TooltipDataType.Spell); GameTooltip's
  OnHide ends the hover preview.
- New file in the .toc: needs a full client restart. Not verified in game.

### 2026-12-19: Cast Bar: Crafts Left

- New option Crafts Left (on by default): while crafting several in a row, "12 left · 0:36"
  above the cast bar (above the spell name with Simple Style), counting down each craft. Our own
  frame, a child of the bar, so it hides with it between crafts.
- Count: C_TradeSkillUI.GetRemainingRecasts() + 1, as Blizzard's crafting page reads it (forever
  branch, Blizzard_ProfessionsCrafting.lua). Time: the rest of this cast plus that many casts of
  the same length. The last craft of a series still shows "1 left"; a single craft shows nothing.
  Interrupted, failed or UPDATE_TRADESKILL_CAST_STOPPED ends it.
- Not verified in game: whether GetRemainingRecasts already excludes the current craft at
  UNIT_SPELLCAST_START (if the count reads one too high in game, drop the + 1).

### 2026-12-19: Threat Plates: a mob on your pet is blue before your first hit

- Seen in game: a mob fighting the hunter's pet kept Blizzard's red until the player attacked it.
  Before your first hit you aren't on its threat list, and the pet's threat situation was not
  recognised (nil or secret), so nobody counted as holding it. Now a group member or pet whose
  threat can't be read counts as holding the mob when the mob is targeting it (`<plate>target`,
  where readable). Not verified in game yet.

### 2026-12-19: Profession Leveling: fewer buttons, names kept; Cast Bar timer fits the bar

- Seen in game: "Auctioneer Tricket (auction house)" beside the auction house icon. A stop now
  reads as its place's name; the icon says what kind of place (trainer stops too). The map pin's
  own title keeps the kind, since a pin has no icon to say it.
- The footer had three buttons. Start Trip is now a link on the Shopping Trip bar (shown while a
  stop is left). Plan Again is in the target menu ("Plan Again (saves 12g)") while the plan is
  kept, and a green line on top of the list says what planning again saves (click: plans again).
  The footer keeps Check Prices and Shopping List, each as wide as its longest label, and is gone
  when neither applies: the list then reaches the bottom.
- Item names the panel showed are kept (ExtrasSkillUp itemNames, reset when the client language
  changes), so an item the client has not loaded this session shows its name, not "Retrieving item
  information". Names are already all requested at once when the list is built.
- Seen in game: the Cast Bar timer inside the bar kept the stock large font (16), taller than the
  11 px bar, and spilled over it. Inside, it is now at most 10, the name's size.
- Not verified in game.

### 2026-12-19: Mailbox: Take Gold inside the header band, only with gold

- Seen in game: Take Gold sat across the parchment's top edge. It hung 4 px above MailItem1, so
  its 22 px reached past the band (which ends 62 px down, where InboxFrameBg starts). Now anchored
  to InboxFrame, centered in the band on InboxTooMuchMail's line (41 px down), right edge on the
  letters'.
- Take Gold shows only while a letter has gold to take (greyed while taking it); greyed with
  nothing to take, it looked broken. Not verified in game.

### 2026-12-19: One look across modules

- "Can't do that now" answers to a click or command are the game's red error text everywhere
  (ns.Refuse): Stockpile's reasons, Profession Leveling's pins and trip, the Drawer Macros editor,
  /instances while off. Chat keeps results and unasked notes.
- The /loot window reopens where it was dragged (Loot Feed's historyWindow), as Stockpile's does.
- Seconds read "5 sec" on every slider, from shared, translated L.SECONDS / L.SECONDS_TENTHS (the
  chat modules had a hard-coded "5 s").
- Kit.Colors: one red, green, gold, white, orange and grays, the game's own font colors where it
  has one. Replaces three reds, three grays and three greens across modules.
- Sounds: a "Sound" checkbox with "Which Sound" under it in Ammo Count, Instant Loot and Interrupt
  Alert (was one dropdown with None); picking a sound plays it in all three. Interrupt Alert's
  saved choice is converted once (ImportOnce "InterruptAlertSound").
- Ammo Count has Chat Messages for its "bought" line; its Text Size slider shows its value as
  the others do. ns.Title (returned its argument) is gone.
- Not verified in game.

### 2026-12-19: Loot Feed's "You have" count follows the bags

- Seen in game: "0x Superior Mana Potion" right after looting one. The count was read once, when
  the loot line came, which can be before the bags count the item. Item rows are now drawn again
  on BAG_UPDATE_DELAYED, and a count of 0 (used up or sold since) shows nothing. Not verified in game.

### 2026-12-19: Trinkets keeps a worn mount trinket's slot; small cleanups

- Trinkets: a mount trinket already worn keeps its slot when mounting. Before, the Carrot worn in
  slot 1 with the Desert Rose in the bags made the Rose go into slot 1 (bagging the Carrot), the
  Carrot then into slot 2, and getting off left the Rose on.
- Drawer Macros makes a drawer's secure buttons as it needs them, not all 16 per drawer at login.
- Stockpile's shopping list looks each name up once, and sorts unnamed (not loaded) items by ID so
  the order, and with it Shop's next search, stays the same from click to click.
- Dead code gone: Core/Chat.lua's line rewriting and button column (their modules were cut on
  2026-12-17), Flyout's rotate, Leveling panel's recipeIcon, RED and RefreshPanel, Threat Plates'
  Painted, Settings' GroupName, ns.ShowAdvanced, ns.ADDON, the SKILLUP_STEP_SUB text.
- Not verified in game.

### 2026-12-19: Hide Chat Input in whisper windows; Quest Tracker leftovers gone

- Hide Chat Input hooked typing focus only on the boxes there when it turned on. A whisper window
  opened later (or reused) now gets its box watched and faded through Chat.OnNewFrame, so with the
  IM chat style its box no longer stays invisible while you type until the mouse passes the chat.
- Track Quests by Level: the quest hand-off with Gearbox's own Quest Tracker (ns.QuestWatch:
  added, Track, LevelTakes, ZoneTakes) went; that module was cut on 2026-12-17 and nothing set or
  called any of it. No behaviour change.
- Not verified in game.

### 2026-12-19: Hooks no longer pile up; Instant Loot takes money first

- Host: a hook was remembered by its function, so a module passing a new function from each
  OnEnable (Trinkets' Escape hook, Cast Bar's two, Leave Channel's two, Track Quests by Level's
  world map one) added another permanent copy on every off/on, and every copy ran. Hooks are now
  one per module and target; hooking again replaces the module's function.
- Instant Loot: money and currency are asked for first, then items last to first. Before, coins
  (usually slot 1) came last, so full bags stopping the items left them in the window.
- Reviewed Instant Loot, Drawer Macros and the Core files; nothing else found. Not verified in game.

### 2026-12-19: Profession Leveling: turning it off ends the trip

- Turning the module off while following a shopping trip left the map pin kept: Core/Integrations/MapPin.lua
  tracked it again after loading screens and put it back once if cleared, and turning the module
  on again picked the old trip back up. OnDisable now stops following; the pin stays on the map as
  a plain pin.
- Reviewed Stockpile, its window, the auction house checks and the leveling panel; nothing else
  found. Not verified in game.

### 2026-12-19: Hard-coded IDs checked against the client's tables

- Checked every hard-coded spell and item ID in Buff Reminder and Trinkets against wago.tools'
  SpellName, Item and ItemSparse for build 1.60.1.71542.
- Spells: all there with the expected names, except Blessing of Salvation, Light and Sanctuary and
  their Greater versions (1038, 19977, 20911, 25895, 25890, 25899): no spell of those names exists
  for players in Forever's table. Removed from Buff Reminder's Blessing list (Might, Wisdom, Kings
  and their Greater versions remain).
- Items: Carrot on a Stick, The Desert Rose, the Commission, Seal of the Dawn (13209), Rune of the
  Dawn (19812) are all in the Item table as trinkets, and the Night Watchman's Torch (279887) as a
  one-hand weapon. The earlier note that the Seal and Rune are not in the client's table was wrong:
  ItemSparse (names) lacks them, as it lacks the Carrot and many others.
- Not verified in game.

### 2026-12-19: Buff Reminder group timing; Threat Plates in raids

- Buff Reminder: the re-check timer never ran sooner than 15 s, so group members coming into range
  were seen up to 15 s late instead of within 5 s. The 15 s minimum now applies only to buffs
  running down (weapon, class buffs, sleeping bag); the timer's own minimum is 1 s.
- Threat Plates: UNIT_TARGET of group members repainted every plate (up to 20 times a second in a
  raid, each plate looking through the whole raid for its tank). Now only a nameplate unit's
  UNIT_TARGET counts. A group member's threat events repaint all plates at most every 0.2 s
  (the player's own target and combat changes still at 0.05 s).
- Threat Plates: Blizzard's last color per plate is kept in one reused table instead of a new one
  on each recolor, and the tapped check makes no table.
- Loot Feed: the 10 Hz expiry check (OnUpdate) runs only while rows show; it ran all the time.
- Not verified in game: compare `/fgb profile` in a group fight before and after.

### 2026-12-19: Trinkets and Best Spell Rank fixes

- Trinkets: a pick queued while the cursor held something (or during a cast, targeting, or dead)
  waited for an unrelated event to go on: nothing tells us the cursor is free. Now it looks again
  after 1 s while something out of combat is in the way; PLAYER_ALIVE and PLAYER_UNGHOST also wake it.
- Trinkets: if the trinket a place (mount, Argent Dawn) replaced was moved to the other slot
  meanwhile, getting off equipped it back into its old slot, which swapped the Carrot across and
  left it on. Now it comes back only from the bags; moved, it stays where the player put it.
- Trinkets: the menu left UISpecialFrames (a table the game's Escape handling reads, and this
  menu opens in combat). Escape closes it through a hook on CloseSpecialWindows. If the menu was
  the only thing open, the same Escape also opens the game menu.
- Best Spell Rank: a new rank replaces only buttons holding the previous best rank; a lower rank
  kept on purpose (rank 1 for its cost) stays when the next rank is learned too. It used to be
  replaced as well.
- Not verified in game.

### 2026-12-18: First profile's findings

- The player's first /fgb profile (201 s, a group, a fight, looting): our slowest frame 7.5 ms,
  4 frames over 5 ms; login 43 ms for Drawer Macros, 36 ms loading files. The 232 ms peak didn't
  come back (the profession window wasn't opened).
- Button Bag: its 3-second look at every minimap child (map pins included) took up to 5.2 ms. It
  now looks only when the number of children changed, and in full every 30 s.
- Buff Reminder: each refresh asked for the count of ~120 experience foods (~1 ms). The answer is
  now kept until BAG_UPDATE_DELAYED or PLAYER_LEVEL_UP.

### 2026-12-18: /fgb profile

- The player's profiler readings: 0.045 ms a frame on average (fine), but a 232 ms peak and 1,740
  frames over 5 ms, which averages can't place. The old timing ("/gearbox perf", behind a debug
  switch) becomes /fgb profile for everyone, and now also reports our slowest frame and what was in
  it, how many frames we kept over 5 ms, calls over 5 ms per key, and timers by the file and line
  that made them (debugstack, read once at load). What starting up cost (loading our files, each
  module's OnEnable) is noted at every login and /reload and shown with it.
- Still not timed: our frames' own scripts (OnClick, OnUpdate, OnShow), Kit.AfterCombat callbacks
  and direct C_Timer calls.

### 2026-12-18: Profession Leveling tab icon and header width

- The side tab's icon is a closed book (INV_Misc_Book_09), the player's pick, instead of the map
  (disliked) and then a scroll (didn't fit). The header menu is 170 px wide (was 210) so "Spend … After selling …" fits beside it
  on one small line. Not verified in game: the fit, above all with silver amounts or in German.

### 2026-12-18: Taint audit ("Interface action failed because of an AddOn")

Seen in game in combat. BugGrabber's saved errors naming us (newest 2026-12-17) and a read of all
code against the taint rules found four places where our code ran Blizzard's own Lua or wrote its
state, and one aura read that raises:

- Edit Mode: picking one of our boxes called EditModeManagerFrame:ClearSelectedSystem, so Edit
  Mode ran tainted; the Cooldown Manager then failed on secret values "while execution tainted by
  ForeverGearbox" (431 times). Removed: Blizzard's selection is left as it is.
- Profession Leveling: clicking a craft step filled in the craft page's amount box (SetValue on
  CreateMultipleInputBox), making it ours; Create can then be blocked. Removed.
- Drawer editor: wrote MacroFrameText and called MacroFrame:SaveMacro. Now EditMacro on the
  selected macro; the window reloads its own text on UPDATE_MACROS.
- Fast Loot: turning on the game's Auto Loot (a CVar) now waits for combat to end.
- Buff Reminder: GetAuraDataByIndex raises from addon code while auras are restricted
  ("RequiresUnitAuraAccess", FailureMode Error); logged 10 times. Every aura read now checks
  C_Secrets.ShouldAurasBeSecret first (and is pcall'd); nothing shows while auras are hidden.
- Left as they are: opening our settings (Settings.OpenToCategory) taints Blizzard's settings
  window, which then trips over IsUserOAuthed on the Social page; several other addons log the
  same. Adding our frames to UISpecialFrames (Escape closes them) is the usual, accepted way.
- Checked and fine: every protected call (equip, PlaceAction, EditMacro, secure attributes, moving
  frames with secure buttons) is combat-guarded; no combat log; tooltips check IsForbidden.
- Not verified in game: whether the message seen came from one of these; the taint log would say.

### 2026-12-18: Flyout direction, tooltip block, both leveling figures

- Pet Food and the Trinkets menu opened upward always, so Pet Food covered the player frame.
  Flyout.DirectionFor picks the way by where the opener sits: up from the bottom third of the
  screen, down from the top third, sideways toward the middle between (Pet Food: to the right).
- Our item tooltip lines (Stockpile, Reagent Count) start after an empty line, so they read as
  their own block and not as part of the game's or another addon's lines. In the player's
  screenshot no line was ours: Sell Price/Disenchant, DE value and Inventory come from other
  addons.
- Profession Leveling header: "Spend 196g After selling 24g", both labelled, on the player's
  request (replaces the single after-selling figure of earlier today).
- Drawers confirmed working in game (Traps & CC opened; FGBDrawer6, the root and the frame atlas
  exist).

### 2026-12-18: #drawer macros work while drawers are left to Plumber

- Plumber reads only #plumber:drawer macros. Left to Plumber, Drawer Macros used to go idle, so a
  #drawer macro (the syntax our editor writes) did nothing at all. Now it keeps running #drawer
  macros, leaves only #plumber:drawer ones to Plumber, and takes its /click out of those. Turning
  the module off takes its /click out of both kinds.
- The editor under the macro window shows for #drawer macros whatever is left to Plumber.

### 2026-12-18: Profession Leveling header leads with the cost after selling

- Cheapest is chosen by what the route costs once what it makes is sold to merchants, but the
  header showed what you spend up front first, so Cheapest could read dearer than Fastest (196g
  spent, 24g after selling, against 158g and 32g). The header now shows one figure, the cost after
  selling ("24g", or green "+82s" when it earns); the tooltip lists materials, training, what you
  spend up front, what merchants pay back, and that figure. Where nothing is sold back, or a price
  is missing, the figure is what you spend, as before.
- The cost model is unchanged: merchant sales count against each craft's materials, never below
  5% of them.

### 2026-12-18: Flyouts in the action bars' frame

- The spell flyout's strip looked cut off on one side in Forever: its art there (Forever draws
  several action bar atlases from "-c60" variants, the flyout's middle among them) has a border on
  one side only. Drawers, Pet Food and the Trinkets menu now sit in the frame of the game's own
  action bars instead: MainActionBar's BorderArt ("UI-HUD-ActionBar-Frame", nine-sliced, 6 px left
  and above the buttons, 4 right, 5 below) and its dividers between buttons
  ("ui-hud-actionbar-frame-divider" three-slices, centred on the gap), buttons 2 px apart (the
  bars' default padding). An atlas missing under its plain name is looked up with "-c60".
- Flyouts sit 1 px off the button they open from (no overlap: the frame would cover it); that
  button keeps the open border while its flyout is open. The flyout arrow on the Trinkets slots is
  gone: the menu opens on a right-click, and the arrow stayed on the slots all the time, reading as
  "click here"; Pet Food and drawers never had one.
- Not verified in game: the frame and dividers, above all in columns (Pet Food, Trinkets menu).

### 2026-12-18: Flyouts at full size, opened like the game's; leveling reminders

- Drawers, Pet Food and the Trinkets menu use action-bar-sized (45 px) buttons again on the strip:
  the small 30 px ones (the spell flyout's size) were too small for the player.
- The button a flyout opens from shows what an action button with a flyout shows
  (FlyoutButtonTemplate, which ActionButtonTemplate inherits): the flyout arrow on its top,
  turned round while open, and while open the FlyoutBorderShadow border that the strip's flat end
  tucks into. The Trinkets slots have both; Pet Food draws the border alone round the happiness icon
  (Blizzard's, so in a frame of ours anchored to it), and its row now overlaps the icon by 3 px
  (popupOffset) instead of sitting 2 px above it. Drawers open at the cursor, from no button.
- Buff Reminder, while leveling (below GetMaxPlayerLevel, experience not turned off):
  - Experience Food (on): Well Fed from food without the kill experience bonus counts as missing.
    Outdoors, where the Well Fed setting doesn't apply, it shows only when such food is in the
    bags; a click eats it (the highest item level one). The foods and their Well Fed auras come
    from the client tables (ItemEffect, SpellEffect, Spell of build 1.60.1.71542): Nutritious Food
    and Drink, whose Well Fed aura also raises experience from kills.
  - Sleeping Bag (on): Well-Rested (429959) missing or under Running Out, the Cozy Sleeping Bag
    (211527) in the bags and off cooldown, outside instances: a click unrolls it; the tooltip says
    to rest inside for a minute.
- Not verified in game: the arrow and border, whether the Well Fed experience auras are readable
  with C_UnitAuras.GetPlayerAuraBySpellID, the bag's cooldown read with C_Item.GetItemCooldown.

### 2026-12-18: Native look: flyouts, bare trinket bar, fewer looks

- Flyouts (Core/Flyout.lua) are Blizzard's spell flyout now: one line of small (30 px) action
  buttons on the flyout strip's atlases (FlyoutPopupTemplate: End, Start and a tiled middle,
  rotated per direction, 4 px apart, 9 px at the ends), not a grid on a tooltip box.
  Drawers run left to right above the cursor (Buttons per Row is gone); Pet Food opens upward
  from the happiness icon; the Trinkets menu opens upward from its slot, overlapping it by 3 px
  as the game's flyout buttons do (Menu Columns is gone). A client without the atlases shows the
  buttons bare. The drawer editor under the macro window uses the macro window's own text-box
  backdrop.
- Trinkets: the bar is two bare 45 px buttons 2 px apart, as the action bars; the Background
  option (added earlier the same day) is gone. A queued pick shows as the slot's checked state,
  as an action waiting to go off, not a gold mark. The bar follows its Edit Mode box while it is
  dragged (before, it jumped there when the drag ended).
- Buff Reminder: no word under the icons; the tooltip says what each is for. The row is 44 px a
  button.
- Mailbox: Take Gold is a text button (Open All's template) at the right of the band above the
  letters, the waiting gold left of it, instead of a coin icon next to Open All.
- Ammo Count's warning uses the game's error font (ErrorFont); Interrupt Alert uses
  GameFontNormalHugeOutline only (no hand-made outline).
- FPS and Latency: Background is off by default (plain text, as the game's own framerate).
- Loot Feed: the Dark Card and Fading Band styles are gone; a saved one reads as Loot Window.
- Not verified in game: the strip art and rotation in Forever, the menu's overlap with its slot,
  the follow while dragging, the Take Gold button's fit above the letters.

### 2026-12-18: Trinkets: mount and Argent Dawn trinkets, the torch, Background

- Mount Trinkets (on): mounted, each slot's mount trinket goes on and the one it replaced comes
  back on getting off (after combat if need be). Carrot on a Stick (11122) goes in slot 2, The
  Desert Rose (274648, IDs from Forever's dungeon data) in slot 1; Ctrl-click in a slot's menu
  picks another ("M" in its corner). Also in Battlegrounds (on). A hand swap while mounted is kept.
- Argent Dawn Trinket (Stratholme and Scholomance by default; also the Plaguelands, or never):
  Rune of the Dawn for Mages, Warlocks and Priests, else the Seal, else the Commission, in the
  chosen slot (Trinket 2); the old one comes back on leaving. Instance IDs 289/329 and uiMapIDs
  1422/1423 are Classic's; Seal 13209 and Rune 19812 are Classic's IDs, not in the client table.
- What a place replaced is saved per character, so a /reload while mounted still knows.
- Night Watchman's Torch held: no automatic swaps (gear changes put it out); picks still go on.
  Recognised by its item ID, 279887 (read in game: `GetInventoryItemID` on the main hand).
- Background (on, also in Edit Mode): the dark box behind the bar; off leaves the buttons bare.
- Not verified in game.

### 2026-12-18: Trinkets and Best Spell Rank

- Trinkets (`GearboxTrinkets`, off by default): a bar of the two worn trinkets (secure item
  buttons, left click uses), right click or hover opens a menu of bag trinkets and the other
  slot's (plain buttons, so it opens in combat). A choice made in combat, while casting, targeting
  or holding the cursor is queued and equipped once nothing is in the way. Rotation lists per slot
  and per character (Alt-click in the menu): a spent Use trinket (over 30 s left, its aura gone)
  gives way to the first ready list trinket (30 s or less counts as ready); a list trinket without
  a Use is a filler that gives way to a ready one above it; one put on by hand that isn't listed
  stays until used. A timer rechecks when the next one gets ready. Edit Mode moves a plain anchor;
  the secure bar takes the same numbers out of combat (as Buff Reminder).
- Best Spell Rank (`GearboxSpellRanks`, off by default): reads the spellbook into name -> best
  rank; when a name's best rank goes up (LEARNED_SPELL_IN_SKILL_LINE, SPELLS_CHANGED,
  PLAYER_LEVEL_UP), slots 1-120 with a lower rank get the new one (C_Spell.PickupSpell, PlaceAction,
  ClearCursor), after combat if needed, not while the cursor holds something. The first reading
  after turning on is only remembered, so lower ranks kept on purpose stay across logins.
- Not in the generated docs, used guarded: GetInventoryItemID, GetActionInfo, PlaceAction,
  ClearCursor. C_Item.EquipItemByName, C_Item.GetItemCooldown, C_Spell.PickupSpell,
  C_UnitAuras.GetPlayerAuraBySpellID are.
- Not verified in game: PlaceAction from an event handler, EquipItemByName from the rotation and
  the queue, the aura wait, the menu's look, whether the spellbook lists lower ranks.

### 2026-12-18: Fresh notes and spec

- The old notes and spec moved to `dev/`, which git ignores; this file and `SPEC.md` start over.
- Removed every comment, test name and doc line saying a feature, layout or idea came from another
  addon. Names of other addons remain only where the code reads them (their saved settings to copy
  once, whether they are loaded) and on the Other Addons page.
- Removed the last plain warnings about other addons (Stockpile's "another addon buys at merchants
  too", Loot Feed's "another loot window is on"); notices that say why a module waits stay.
- Not verified in game.

### 2026-12-18: Edit Mode: one selection; look settings only in Edit Mode

- A click outside our Edit Mode box, our dialog, an open menu or the Edit Mode window lets go of
  ours (GLOBAL_MOUSE_DOWN while Edit Mode is open, GetMouseFoci for what was clicked). Other addons'
  Edit Mode boxes keep their own selection, which Blizzard's SelectSystem hook never heard of, so
  ours stayed gold and two dialogs showed. A click on the empty world keeps it, as Blizzard's does.
- Every option stays on its settings page. The Edit Mode dialog also lists only how a frame is
  arranged, as Blizzard's own Edit Mode settings: Loot Feed's Lines, Fade Toward and Grow Upward,
  FPS and Latency's Vertical (plus Button Bag's layout, Ammo's Warn Below and Interrupt Alert's
  sound, as before). Style and content (Line Style, Compact Lines, Font Size, Background, what FPS
  shows) left the dialog. An Edit-Mode-only kind of option was tried the same day and dropped:
  players look for a feature's settings on its settings page.
- Not verified in game.

### 2026-12-18: Edit Mode boxes follow Blizzard's brightness; Buff Reminder one width

- Our Edit Mode boxes copy the alpha of a shown Blizzard box's pieces (a system frame's
  `Selection`, read only) every 0.25 s while Edit Mode is open, so an addon that dims or hides
  Blizzard's boxes does the same to ours, without our reading that addon.
- Buff Reminder is 210 wide whatever it says (title and text end in "..." when long; the tooltip
  has them whole). Its width used to follow the text, centered on its spot, so both edges moved
  and it was hard to line up.
- Not verified in game.

### 2026-12-18: Profession Leveling header: total back on line 2

- Line 1: the target and mode menu, now 210 wide so "To 225 · Cheapest" isn't cut; "Planning..." or
  "Plan Again saves ..." at its right. Line 2: "206 to 225 · 19 crafts · 79s 99c profit", and at its
  right "15g to spend" (was "Spend 15g" on line 1). The header band is 8 px taller, so line 2 no
  longer sits on the list's top edge.
- Not verified in game.

### 2026-12-18: Profession Leveling panel review: five changes

- Right-click on a craft or learn step opens a menu, "Skip This Recipe", instead of skipping at
  once. Skipped recipes: a "2 skipped" link at the header's top right (only while any are), whose
  menu lists them as checkboxes; they left the target menu. The stuck note points at the link.
- "Planning..." and "Plan Again saves ..." left the header: Plan Again reads "Planning..." while
  it plans and is lit (LockHighlight) when planning again would spend less; its tooltip says how
  much. Plan Again still shows only while a plan is kept.
- Under Next, a bought material shows only have/need: the Shopping Trip says where and for how much,
  and the material's tooltip does too while the trip is folded. "make 3" and "have all" stay.
- Shopping Trip's stop count shows only while the section is folded (to say what it holds).
  Folding stays on both sections: Later and the trip can get long.
- Shopping List: auction house items only; the right-click toggle for merchant items and the
  `sendVendor` setting are gone (an old saved value is ignored). With nothing bought at the
  auction house the button is greyed and its tooltip says why (SetMotionScriptsWhileDisabled).
- Not verified in game; the panel's frames aren't covered by the checks (logic only).

### 2026-12-18: Profession Leveling header as tall as the craft window's

- The header band is 52 under the title bar, so the list starts 72 below the top like the craft
  window's recipe list (Blizzard_ProfessionsCrafting.xml), and both lists start level.
- Line 1: the target menu and "192g to spend". Line 2: "206 to 300 · 135 crafts", then
  "· 2 skipped" (the link) while recipes are skipped, and "31g after selling" at the right (its
  tooltip explains it). The left part is cut short before it meets the right one.
- Not verified in game.

### 2026-12-18: Profession Leveling header in one row

- The header holds one row in the middle of the band, like the craft window's rank bar: the target
  menu, then what you spend ("192g", white, as the list shows money) and where you end up after
  selling, by colour only ("-31g" red, "+82s" green). The tooltip names both. "to spend", "profit"
  and "after selling" left the header.
- "206 to 300" is gone: the craft window's rank bar and the menu say it. The plan's crafts and the
  skipped link moved to the Later bar ("133 crafts · 2 skipped", Later's crafts; the bar shows them
  folded too), to Next's bar when nothing comes later. A stuck note with skipped recipes opens
  their list on click.
- Not verified in game.

### 2026-12-18: Buff Reminder as a row of icons

- Each missing self-buff is its own icon button (40, in the action bars' frame atlases, the classic
  Quickslot frame without them), in a row centred on the Edit Mode box: a short word under it,
  the minutes left in the corner of a weapon running out, a red border on an aspect mistake.
  Replaces the one text box with "Also missing:" in its tooltip; right-click hides that one only.
- The Edit Mode box is three buttons wide and never changes size; it shows three samples.
- Drawn on our own secure buttons, not ActionButtonTemplate: its mixin acts as an action slot.
- Not verified in game.

### 2026-12-18: Instant Loot: the loot window no longer flashes

- Two causes. The loot window's open fade (ShowAnim, 0.1 s, setToFinalAlpha) set its alpha back
  to 1 when it ended, undoing our 0 for the rest of a slow loot: the fade is now stopped while the
  window is to stay invisible, and alpha 0 put back if it ends anyway (HookScript OnPlay and
  OnFinished on LootFrame.ShowAnim). And the leftover check 0.6 s in counted slots already asked
  for but not yet cleared by the server: those now get up to 3 s before the window comes back;
  slots not asked for (a roll, no room) still bring it back at 0.6 s.
- Not verified in game (watch a slow loot, fishing, and a full-bags loot).

### 2026-12-18: Buff Reminder: every class, running out, pets, group buffs, ready checks

- Class buffs for every class with one (Warriors and Rogues have none to keep up): Mage Arcane
  Intellect and armor, Priest Fortitude, Inner Fire, Divine Spirit, Druid Mark of the Wild and Omen
  of Clarity, Warlock armor, Shaman Lightning Shield, Paladin Blessing (anyone's counts, Greater
  ones too), Hunter Trueshot Aura, beside the aura, Righteous Fury and aspect. A group version
  (Prayer of Fortitude, Arcane Brilliance, …) counts. Buffs that run out show again under the
  Running Out minutes, with the minutes in the corner and a clock sweep (CooldownFrameTemplate).
- Pet (Hunter, Warlock; setting Pet): Call Pet; Revive Pet once the pet was seen dead (UnitIsDead
  on refresh and UNIT_HEALTH), since nothing says a pet is dead once its body is gone; a Warlock's
  last demon. Buffs for Your Group (Priest, Mage, Druid; default In a Group): party members (a
  raid: your subgroup) lacking it or running out, connected, visible, alive, mana users for
  Intellect and Spirit, in range (C_Spell.IsSpellInRange); one icon per buff casting on the first
  (the button's unit attribute), the count in the corner; looked at again every 5 s while it
  applies, as range changes with no event.
- Ready check (READY_CHECK, its seconds; READY_CHECK_FINISHED): everything not set to Never shows,
  dismissed ones too, and the icons pulse.
- Spell IDs are Classic's rank 1 (Mage Armor 6117, Blessings and their Greater versions 2578x-2589x,
  Call Pet 883, Revive Pet 982, demons 688/697/712/691); not checked against the client's table.
- Not verified in game.

### 2026-12-18: Loot Feed only shows what you gain

- Party Loot is gone: the feed shows only what you gain. Others' loot stays in chat, also with
  Hide Loot in Chat on, which now moves your own loot, money and currency lines from chat to the
  feed and deletes nothing the feed doesn't show (others' loot, rolls). In a group, chat is where
  you see who got what. The old setting's saved value is ignored.
- Junk Summary (a row with how many slots junk fills and what it sells for) and Coin on Junk are
  gone: junk is a junk addon's job (Keep or Toss). Junk items still show as loot.
- Not verified in game.
