# ForeverGearbox: in-game check

The offline tests prove the logic, not the looks. This list walks every module in the order you
meet them while playing: tick a box when it looks and works right; when it doesn't, send a
screenshot with the box's number (e.g. "C4"). One round at a time is fine.

**Before you start**
- ForeverGearbox shows no warnings about other addons doing the same job: where another addon
  does what a module does, turn one of them off.
- With QuiverCount, MBB or ForeverThreatPlate installed, log in once with both (Ammo Count, Button
  Bag and Threat Plates copy their settings over), then uninstall them.
- Taint log: type `/console taintLog 1`, play, then after a `/reload` look in
  `World of Warcraft/_forever_/Logs/taint.log` for "ForeverGearbox". Send any line that names it.
- After a new file is added a full client restart is needed; otherwise `/reload`.

Already seen and fixed in game (2026-12-11): level size and color on player plates, levels on
creatures' plates, quest plate count and icon, chat button column, copy button, Edit Mode boxes.

---

## A. Login and settings (anywhere)

- [ ] **A0 Profile.** `/fgb profile` says it is timing and what login cost ("loading files … ms",
  the slowest modules). Fight, loot, open the profession window, then `/fgb profile` again: our
  slowest frame and what was in it, frames over 5 ms, then the slowest calls with timers named by
  file and line ("Leveling: timer Leveling.lua:775"). No Lua error; in combat too.
- [ ] **A0b Performance fixes.** Troubleshooting Log on, play an hour with a few fights, `/reload`, read
  the timings: Button Bag's scan timer well under 3 ms, no SPELL_UPDATE_USABLE for Drawer Macros while
  drawers are closed. A drawer open in combat still shows cooldowns starting and unusable spells; one
  whose item runs out loses that button after combat. A minimap button added by turning an addon's
  icon on lands in the bag. In a raid the plates still follow a taunt. Execute Icon (warrior, paladin,
  rogue, ...) still shows without a noticeable delay.
- [ ] **A0c Changes in combat.** With Options open as a fight starts: turn a feature off and on again,
  it is still on afterwards; turn one off, it goes off afterwards. Tick "Keep on Minimap" in the Button
  Bag's menu: the button is back on the minimap after the fight. Drag a button in the drawer editor:
  red text says no. No Lua error or blocked action.
- [ ] **A0d DoT stripes.** Restart the game first (new texture file). DoT a mob: the end of its health, on the plate
  and the target frame, has solid thin white stripes over the bar's own color, a little darker, in a thin white outline (thicker where
  they start) that touches neither the border nor its corners, also easy to see at night beside a half-empty bar's dark end; with Threat Colors the threat color stays easy to tell in the striped part. The stripes stand still while that part shrinks. With several mobs around, DoT one and move the camera and yourself:
  the name on its plate stays as bright and sharp over the stripes as beside them, letters not doubled or shifted, and the stripes fade out before the border at the bottom, in the
  corners and at both ends, and never cover the yellow or the bronze border, on the target's
  larger plate and with full health too, also
  with little DoT damage left at full health. Kill it or change target: no stripes left behind.
- [ ] **A1 Settings in Blizzard's Options.** `/fgb` opens Esc > Options at ForeverGearbox. Under it: Character, Chat, Combat, Dungeons & Groups, Interface, Items,
  Professions. The ForeverGearbox page itself: a title, a line of intro and the chat
  commands; Other Addons is the last page, with Auctionator, QuestieDB and Syndicator. On a page each module is a header (hover: description),
  "Enabled" (hover: description and any notice), then its options, indented,
  listed only while the module is on. Try a checkbox, a dropdown (Ammo Count: Buy Up To, greyed while buying
  is off) and a slider (FPS and Latency: FPS warning). Show Advanced Options stands under a feature's
  other options, only in features that have some, and shows that feature's alone: e.g. FPS and
  Latency's Update Every and (under its own) Threat Plates' color rows. Blizzard's search finds modules
  by title (each module's checkbox is just "Enabled") and by option name, on or off, with the header
  above each hit. Loot Feed, Ammo Count and Stockpile have subheadings. Change an option: Reset
  Options appears last in the module; Reset, then Undo Reset takes its place and brings it back.
  Trinkets says "New Options" until its description was in view, then not after the next /reload. A slider where 0 turns
  something off reads "Off" (Loot Feed: Warn at Free Bag Slots), "No Limit" (Stockpile: Spending
  Limit), "One Row" (Button Bag). Defaults resets the page. In combat
  `/fgb` says it opens after combat; a change made in combat (Options opened before) says it waits
  and applies when combat ends. Look for: German text cut off, the slider value text.
- [ ] **A1b Chat lines and texts.** Lines start "Gearbox <module>:"; commands gold, items clickable
  links, characters in class color. Log in and start a fight within a few seconds: login lines come 3 s
  after it. No "|4" anywhere: Profession Leveling's price age slider at 1 ("1 day") and 2 ("2 days"),
  low ammo warning, Loot History's summary.
- [ ] **A1c Review fixes.** Shift-click a material in Profession Leveling with the chat box open: it is
  linked. Ammo Count's "how much more fits" matches the free quiver slots.
- [ ] **A2 Notices.** With the game's own health-bar threat color on (Options > Nameplates), Threat
  Plates says so in a colored line.
- [ ] **A5 FPS and Latency.** The text shows "60 fps 42 ms" with colored numbers, no box behind it
  (Background is off by default); no tooltip of its own (the Game Menu button's lists latency,
  bandwidth and addon memory) and no click action.
- [ ] **A6 Five Second Rule.** A mana user sees a spark run across the mana bar for 5 s after a
  spell.
- [ ] **A8 Button Bag.** Other addons' minimap buttons are in one bag button; clicking fans them
  out; they fold away after the mouse leaves. Detach from Minimap: the bag button leaves the
  minimap and gets a box in Edit Mode (drag, arrow keys, right-click scale); back on, it sits on
  the minimap edge again and is dragged around it.

## B. Chat (anywhere)

- [ ] **B8 Fade Chat / Hide Chat Input.** Lines fade after ~5 s and come back on
  mouse-over or scroll. With the game's IM chat style (Options > Social > Chat Style) the input
  box shows only while typing or with the mouse over the chat; with Classic, Hide Chat Input
  leaves the box to the game (which hides it) and shows a notice.
- [ ] **B11 Leave Channel.** Right-click a channel name in chat: "Leave Channel" in the menu.

## C. Out in the world

- [ ] **C7 DoT Kill Prediction.** On a warlock, Corruption and Immolate on a mob: the end of the
  target frame's and the nameplate's health bar turns dark for the damage still to come, shrinking
  as they tick; a skull left of each bar once the DoTs will finish it. After a few fights the dark
  part matches better (learned from the damage meter).
- [ ] **C7b DoT Kill Prediction, casts that fail.** In a fight, cast a DoT on a mob some levels above you until one is
  resisted or misses: its stripes go away at once (a Serpent Sting's when the arrow arrives). Recast a DoT that is still running: if the recast is
  resisted, the old one's stripes stay. A DoT that lands stays, also with a pet or group members fighting beside you.
- [ ] **C7c DoT Kill Prediction, immune mobs.** Sting an immune mob (Toxic Horror): stripes and skull go after about 4.5 s.
  Sting the next Toxic Horror: nothing shows at all. On ordinary mobs the stripes must stay until the sting ends.
- [ ] **C7d DoT Kill Prediction, opening shot.** Open a fight with Serpent Sting: the stripes show at once and stay.
- [ ] **C7e DoT Kill Prediction, several mobs.** Sting two mobs and switch between them: each shows its own stripes, shorter by the
  time that passed. The same in a dungeon with enemy nameplates on, and no error in BugSack there.
- [ ] **C6 Threat Plates.** In a fight the bar shows your threat. Options > AddOns > ForeverGearbox > Combat,
  with Show Advanced Options on: under Enabled, nine color rows ("Tank: Aggro on you", ...) with a swatch each; a
  click opens the game's color picker and the plates change live, Cancel puts it back. Changing
  Starting Colors updates the swatches; the page's Defaults puts them all back. `/threatplates`
  opens this page (its color/reset/status words are gone). No separate Threat Colors window.
  As a hunter, send the pet at a mob and don't shoot: blue, also when the mob is on the second pet (the guardian). Take
  it over: red. In a dungeon the mob names stay readable on the colored bars.
- [ ] **C9 Loot Feed** (SpeedyAutoLoot's and RPGLootFeed's folders gone or disabled). Looting shows
  rows near the center: items, money, XP, reputation; repeats merge ("x7"). No loot, money or
  currency lines of yours in chat (Hide Loot in Chat); rolls and others' loot ("Ann receives
  loot") still show in chat, never in the feed. Junk shows like other loot: no coin on it, no
  junk summary row. Settings: 8 options, more with Show Advanced
  Options (Icon Style is Item Buttons or None; rows let the mouse through in combat). Fade Toward
  on Automatic: with the feed on the left half (Edit Mode) rows have the icon on the right and fade
  and slide out to the left, card art mirrored; drag it to the right half and they turn round.
  Right and Left force a side. Compact Lines: short single lines, "17x" (what you have) at the far
  end, "+250" on reputation.
  Lowest Quality on Uncommon with Hide Loot in Chat on: grey and white loot shows in chat instead.
  Taking gold out of a bank gives no row. A level-up shows a believable amount of experience, and
  so does the next kill.
- [ ] **C10 Instant Loot.** Corpses empty without the loot window flashing; a big loot empties
  slot by slot from the bottom (fast, not all at once). With full bags the window shows with what's
  left, the sound plays once. Fishing still plays the reel-in sound. Bind-on-pickup: the window
  shows and you confirm yourself.
- [ ] **C10b Instant Loot, reagent bag.** Other bags full, a free slot in the reagent bag: cloth or raw meat is looted,
  anything else stays in the window with the sound.
- [ ] **C11 Loot History.** `/loothistory` (`/loot` is the game's own loot rolls window again) opens Loot History, a portrait window like Stockpile's and the
  vendor's, with Latest (newest first, with times) and By Item (added up) as tabs at the bottom;
  the line under the title shows gold, XP and items; Clear sits bottom right. Hover a row: tooltip; Shift-click
  links it in chat; Escape closes; Clear empties it. Also the Open button in Loot Feed's settings.
  With Items off in Loot Feed, By Item still fills up. Two green items with the same name but another
  suffix ("of the Bear", "of the Owl") are two lines, here and in the feed.
  It opens in combat too, with the character window's open/close sound; bags open later go over it.
- [ ] **C12 Bigger Error Text / Interrupt Alert.** An error shows once, larger, even when it
  repeats (no stack of copies), and three error lines never reach a raid warning below them; a
  missed interrupt shows the red alert below the raid-warning area, its sound following your
  sound-effects volume (muted with effects off).
- [ ] **C13 Cast Bar.** Plain Look hides the name box and shows the spell name just above the bar,
  centered, in the game's small cast bar font; Outlined Timer keeps the timer's size.
  Crafts Left: craft several in a row with the profession window open: only the time ("0:36 left")
  above the bar; close the window mid-craft: "12 left · 0:36"; open it again: only the time.
- [ ] **C15 Buff Reminder.** Every missing self-buff shows as an icon button in a row (weapon
  oil, food, aspect), in the action bars' frame art, no words under them; one alone sits in the
  box's middle. A weapon running out shows its minutes in the
  corner ("2m"); an aspect mistake has a red border. Hover: what it's for and what a click puts on;
  left-click applies it, right-click hides only that one. In Edit Mode the box shows three samples,
  and after moving and scaling it (also at 50 %) the buttons sit exactly there.
  Per class: Mage Intellect and armor, Priest Fortitude/Inner Fire, Druid Mark (never Omen of Clarity), Warlock
  armor, Shaman Lightning Shield, Paladin Blessing, Hunter Trueshot: missing, and again under 3 min
  with "3m" and a clock sweep; a click casts the best rank. Hunter: pet dismissed shows Call Pet;
  pet dead shows "Revive" (Revive Pet), also once the body is gone and after a
  /reload; if Call Pet is ever refused because it's dead, the button turns into Revive Pet. Warlock: no
  demon shows the last one summoned, the Imp without a Soul Shard, nothing after Demonic Sacrifice
  (with the talent Demonic Pact: another demon, never the sacrificed one). Mage: an imbue scroll in the bags goes on
  its kind of weapon. Fist weapons take weightstones; an Elemental Sharpening Stone goes on a mace or staff too.
  Taxi: no reminders in flight.
  Hunter in a dungeon group with Growl on autocast: a red-bordered Growl icon; a click stops the autocast and
  the icon goes. Outside again: an icon to turn it back on. Alone in a dungeon: nothing.
  Camp: outdoors with a campfire kit and a stat object (such as a Camp Chair): an icon places the fire, then the
  object, then sits you down; gone while sitting and with Camp Benefits on. At a fire that isn't yours,
  carrying no object: nothing. Priest/Mage/Druid in a party: a member without your buff, in range, gets an
  icon ("2" when two lack it) that casts on them; out of range or dead ones don't count. A ready
  check shows everything missing, pulsing, also Dungeons-only and right-clicked ones; gone when
  it ends.
  A pull with Cheetah or Pack on shows red error text with a short alarm, not a raid warning. A
  hunter has one Aspect Reminders switch (no separate Pull/Dungeon/Warn/Travel options).
- [ ] **C15c Buff Reminder's key** (after a full restart). Options > Keybindings > ForeverGearbox: set "Buff Reminder: Do
  the Next One". Its name shows on one icon; each press does that one and moves on, food last. Pressed twice quickly it
  eats once; pressed while eating, nothing. In combat: nothing, also right as the fight starts. With nothing
  missing: nothing. Camp, sleeping bag and a ready Soulstone still need a click.
- [ ] **C15e Elixirs and flasks.** Set Elixirs and Flasks to Always, carry two of one elixir and drink one: no icon. Click the
  buff off: the icon shows, a click (or the key) drinks the second, and it goes. One never drunk: no icon. Drink a
  stronger one of the same kind: no icon for the weaker. Set it back to dungeons: no icon outdoors.
- [ ] **C15f Your own reminders.** Buff Reminder page > Your Own Reminders > Choose. Close Options: the window stays (else open it
  again). Drag a spell and an item in: icons show while their buffs are missing, a click fixes each. Right-click a
  slot: gone. Food: refused with red text. A healing potion while hurt: after the click it is taken out, with a chat line.
  Hunter: pick an aspect, turn aspects off: one icon, casting your pick.
- [ ] **C15g Stealth.** Rogue, Druid or Night Elf: with an icon showing, go into Stealth, Prowl or Shadowmeld: it goes, and
  the key does nothing; it is back afterwards. A Rogue's missing poison stays, and putting it on keeps Stealth.
- [ ] **C15h Dead group members.** Priest, Paladin, Shaman or Druid, after a fight: a dead member in range gets an icon ("2" for
  two); a click or the key casts on them. Gone while someone raises them, after yours for a minute, and once they
  release. Out of range: comes within 5 s of walking up (if it shows from afar too, the game doesn't tell the range of
  the dead: say so). Clicking just as they stand up casts nothing.
- [ ] **C15i Debuffs to remove.** Priest, Paladin, Shaman, Druid or Mage, out of combat: a poison, disease, curse or magic
  effect you can remove, on you or a party member: an icon with its name; a click or the key removes it and it goes. One
  you can't remove: nothing.
- [ ] **C15l Mana gem.** Mage, in a group, no mana gem in the bags: an icon that conjures the best one you know, gone once you
  carry it. Use the gem in a fight: the icon is back after it.
- [ ] **C15m Oath of Light.** Paladin, in a group: with a tank by role, or a member targeted, an icon that names them; a click casts
  it and the icon goes. Target someone else: it stays away. The one with your Oath goes far away: no icon.
- [ ] **C15d PvP flags.** Priest, Mage or Druid, outdoors, not flagged: no group buff icon for a flagged member; it comes
  once you are flagged too, or in a dungeon.
- [ ] **C15b Warlock Stones.** On a Warlock in a group with a Soul Shard: icons to make a Healthstone and a
  Soulstone, gone once carried. A ready Soulstone's icon uses it on a targeted group member, else on you, and is
  away for its 30 minutes. A bare weapon: make a Spellstone or Firestone, click again to apply it, then no icon.
- [ ] **C15b Leveling reminders** (below level 60). With Nutritious food in your bags and not
  Well Fed, outdoors: the food icon shows; a click eats it. Well Fed from plain food (no
  experience bonus): it shows too; from Nutritious food: nothing. With the Cozy Sleeping Bag and no
  Well-Rested: its icon; a click unrolls it, the tooltip says to rest inside a minute; once
  Well-Rested, gone; again near its end; not while the bag cools down or in a dungeon.
- [ ] **C15j Track Quests by Level.** Log in with a quest far above your level tracked: it leaves the tracker within a
  moment. Character page, mouse on Track Again: "Untracked now: N" and the quests' names; click it, look again: none.
- [ ] **C15k Hunter aspects, weapon enchants.** Viper or Falcon up: no aspect icon. A temporary weapon enchant on, then
  run out: its icon goes and comes back.
- [ ] **C16 Drawer Macros.** A `#drawer` macro opens its flyout at the cursor: one line of
  action-bar-sized buttons in the same frame as your action bars, dividers between the buttons,
  framed on every side (nothing cut off at either end).
- [ ] **C16b Ready-made drawers.** Drawer Macros settings: Pick Up at Ready-Made: Aspects (your class's
  drawers) puts a new character macro on the cursor. Drop it on an action bar, use it: only spells you
  know. Pick Up again: no second macro. Rogue: a poison from the drawer, then a click on the weapon.
  Mouse on a spell with several ranks: the tooltip is your highest rank's; too little mana for it: dimmed.
- [ ] **C17 Trinkets.** Turn it on (Character page). A bar with your two trinkets: a click uses
  one (also in combat), the cooldown sweeps. Right-click a slot: a menu of your bag trinkets and the
  other slot's, as one upward column of action-bar-sized buttons in the action bars' frame (framed on
  every side, dividers between), above the slot with the bar near the bottom of the screen (below it near the top, sideways in
  between): no arrow on the slots; the slot gets a dark
  border while its menu is open; a click equips. In combat (or mid-cast) a pick shows the slot checked (yellow frame) and
  goes on when combat (the cast) ends. Alt-click two Use trinkets into slot 1's menu (numbers
  1, 2 in their corners); use the worn one: once its buff is gone, the next ready one goes on.
  Drag the bar's box in Edit Mode: the bar moves with it, not only on letting go. No "action blocked" in the taint log.
  Mount with Carrot on a Stick in your bags: it goes on, your trinket comes back when you get off
  (also after a fight). In Stratholme or Scholomance your Argent Dawn trinket goes on in Trinket 2.
  With a rotation list, put on a listed trinket that is not the best ready one: it stays (the slot's tooltip
  says it is your pick) until you use it or a better one gets ready. A trinket the rotation puts on stays on.
  Holding the Night Watchman's Torch: nothing swaps by itself. The bar has no box behind it.
  Queue: in combat (or during a cast) pick a trinket, then click it in the menu again: it stays off. Pick one for slot 1, then the
  same for slot 2: only slot 2 gets it. Out of combat pick slot 2's trinket for slot 1 and at once another for slot 2: both go on.
  Keys (after a full restart): Options > Keybindings has a ForeverGearbox section with Use Trinket 1 and 2; a set key
  shows on the bar's button and uses that trinket, also in combat, once per press, with "cast on key down" on and off.
  Use a trinket and keep it on: its button pulses when it is ready again (with Play a Sound on, one ping). Putting one on: no pulse.
- [ ] **C18 Best Spell Rank.** Turn it on, then learn a new rank at a trainer: the buttons with the
  old rank get the new one and chat says so. Put the old rank back on a bar, `/reload`: it stays.

## D. In town

- [ ] **D3 Reagent Counts.** A recipe item's tooltip lists its reagents as have/need.
- [ ] **D5 Stockpile.** At a vendor: a gold square tab with the bag icon on the vendor window's
  right edge (with Keep or Toss: its Make Room tab beside it, not on top). The tab opens the list
  docked beside the vendor window, same width and height, tab shown selected; again closes it.
  With Make Room open, Stockpile stands to its right. Add arrows with a target: the add box and
  Add button fill the strip under the title without touching the portrait; rows show the name and
  -/box/+/X on one line, "Have N" under it at full width; Copy From (only once another character
  has a list) and Buy Now sit in a button bar as tall as Make Room's, with room around them, the bottom edges level with Make Room's; the cost (only when something here is on
  the list) sits left of Buy Now. The add box says "Item name or ID" on one line; hover explains
  shift-click and dragging. It buys up to the target and
  says what it spent. No bottom "Stockpile" tab and no cog any more. Greyed Buy Now: hover says
  why (no vendor open, or nothing from the list sold here).
- [ ] **D4a Player Notes.** Right-click a player of your side: Add Note. Save, point at them: the note is in the
  tooltip. They join your group: a chat line. An empty note removes it. No "action blocked" after using the
  menu's own entries (Set Focus, Invite, Trade).
- [ ] **D4b Defensive Stance (Warrior).** In a dungeon group with the tank role, in Battle Stance: a red-bordered icon;
  a click changes stance and it goes.
- [ ] **D4c Soulstone Timer (Warlock).** Put a Soulstone on someone: icon, name, 30 minutes; stays in combat and after
  /reload; gone when it is used.
- [ ] **D5a Class Reagents.** Not on a Warrior or Hunter: Stockpile settings, Class Reagents: Add puts the
  reagents of spells you know on the list; the next merchant with them restocks. Again: says the list has them.
  Copy From in the list offers them too while some are missing.
- [ ] **D5b Ammo Count with Stockpile.** At an ammo vendor with buying on, the quiver fills through
  Stockpile (its spend limit and chat summary); with Stockpile off it still fills, on its own.
- [ ] **D5c Refill.** Ammo Count at a vendor: the chat line's number is what came into the bags. Close the merchant while
  it still buys: what was bought is still reported. The Stockpile list stays where you scrolled it.
- [ ] **D5d Buyback.** With the merchant's marks showing, open the Buyback tab: no marks there; back: they are there.
- [ ] **D6 Mailbox.** A Take Gold button (like Open All) at the right above the letters takes
  only gold; the waiting gold shows left of it.
- [ ] **D7 Profession Leveling panel.** The panel's list starts level with the craft window's
  recipe list. The header is one row, centred: the "To 300 · Cheapest" menu, uncut, and at the
  right, in small type on one line, "Spend 196g  After selling 24g", whole (no "..."), also in
  German, the menu's text whole too, labels gold (After selling green "+82s" when selling
  makes a profit; only the spend, unlabelled, when nothing is sold back). Cheapest's After selling
  is never above Fastest's for the same target. Hover: the parts and how old the prices are. The Later bar reads "133 crafts", and "· 1 skipped" after it while recipes
  are skipped, folded or not (on Next's bar when nothing comes later).
  Right-click a craft step: a menu with "Skip This Recipe"; pick it and "· 1 skipped" shows on the
  Later bar; click that (not the bar) for the list, untick to use the recipe again (it goes once none is
  skipped). Under Next, a bought material shows only "19/266"; made ones "make 3", had ones
  "have all". Fold Shopping Trip: its stop count shows; unfold: gone. Plan Again reads
  "Planning..." while it plans, and is lit when planning again saves (hover says how much).
  With Auctionator, Shopping List lists auction items only; with nothing bought there it is
  greyed and its tooltip says why.
- [ ] **D7b Profession Leveling routes.** Pick the target again once per character (it is no longer shared); an
  alt has its own. No transmute and no Mooncloth among the steps. Leatherworking and Blacksmithing: no plan of a
  specialization you don't have. Enchanting: enchants not learned yet appear, with their materials.
- [ ] **D7d Cooldown ready.** Alchemist who can transmute (or Tailor with Mooncloth): with it ready, "Transmute: ready."
  on top of the panel, also at 300; use it: gone after about a second, and the recipe's page counts down.
- [ ] **D7e Small stock.** Visit a merchant with a small stock of a material, then hover that material in the panel:
  "Small stock at your last visit", the merchant, how many are left and the price.
- [ ] **D7f Two-stage materials.** A route whose material is made from another made one (bolts for a lining): both
  "make" steps are listed, the first stage first, and the shopping list covers both.
- [ ] **D7g Trip.** Follow the trip to the auction house, buy, then empty the mailbox: the pin moves on when the mailbox
  closes. A class trainer's window doesn't move it past the profession trainer.
- [ ] **D7h Right after login.** Before opening any profession, open a merchant that sells what a route needs: Stockpile
  still wants it. Profession Cooldowns says each "ready" once.
- [ ] **D7c Leveling merchants.** Open a merchant with a small stock of a material (a number on its icon): the
  route doesn't send you there for it. On a character of the other side: no stop at the first one's merchants.

## E. Dungeons and groups

- [ ] **E2 Instance Limit.** Entering a dungeon reports the hour's count in chat. On its page (Dungeons
  & Groups) only Enabled, Chat Messages and the List in Chat button show; the three numbers need
  Show Advanced Options. Turned away by the game: if only another character had filled the dungeon,
  chat says entries count for all characters together, and Count Entries says so too.
- [ ] **E3 Auto Need.** A collectible pet or mount gets Need.

## F. Edit Mode

- [ ] **F1** Open Edit Mode: Gearbox's frames (FPS box, Ammo warning, Cast Bar,
  Buff Reminder, ...) have the same blue boxes as Blizzard's, behind the Edit Mode window; the name
  shows on hover; a click turns the box gold; dragging moves the frame; the arrow keys then nudge it
  1 px (10 with Shift) and other keys still work; right-click gives scale (50, 75, 100, 125, 150,
  200 %) and reset. A click also opens a dialog beside the box, like Blizzard's: the name, Scale,
  a few of its options (Loot Feed: Lines, Fade Toward, Grow Upward; FPS and Latency: Vertical;
  Button Bag: direction, per line, button size; Ammo: Warn Below; Interrupt Alert: sound) and Reset
  Position and Scale; the close button or Escape closes it.
- [ ] **F2 One selection.** With one of ours gold, click one of Blizzard's frames, then another
  addon's Edit Mode box: each time ours turns blue and its dialog closes, so only one dialog shows.
  A click on the empty world keeps ours picked.
- [ ] **F4 Dimmed boxes.** With another addon dimming Blizzard's Edit Mode boxes (or hiding
  them), ours dim or hide the same within a moment; they still pick and drag.
- [ ] **F5 Buff Reminder size.** Its Edit Mode box keeps one size (three buttons) whatever shows;
  the buttons are all one size. Over an action bar with Icon Padding 3 it is as wide as three of its buttons.
- [ ] **F6 Scale and hidden boxes.** With one of ours picked, right-click it and choose 150 %: the dialog's Scale follows.
  Click an action bar and start Quick Keybind Mode from its dialog: Blizzard's boxes and ours go, and come back together.
- [ ] **F3 Both places.** Changing Lines in Loot Feed's Edit Mode dialog shows the new value on its
  settings page, and the other way round.

## G. Class specific

- [ ] **G2b Pet Food, reagent bag (hunter).** With raw meat in the reagent bag and a pet that eats meat: the row
  offers it, and a click feeds it.
- [ ] **G2 Pet Food (hunter).** Clicking the pet's happiness icon opens a row to its right (pet
  frame on the left half of the screen; to its left on the right half; up or down near the bottom
  or top) in the action bars' frame (framed on every side; a dark border round the icon while open), foods in
  action-bar-sized buttons; clicking one feeds. Escape or a click anywhere else closes the row. In combat, or
  without food, a click shows red error text.

## Minimap Button and Loot History
1. A gear button on the minimap edge. Hover: three hints. Left-click: the settings. Right-click:
   Loot History. Drag it around the edge; `/reload`: it stays there. With Button Bag on it goes
   into the bag like other buttons.
2. Loot something: hover a loot feed row (out of combat): "Click for your Loot History"; click it:
   the window opens. Right-click still dismisses the row; in combat the rows let clicks through.

## Troubleshooting Log
1. Interface page, turn on Troubleshooting Log. Play a few fights with your class's DoTs and
   finisher, cast some mana spells, change targets in combat; `/reload`.
2. `ForeverGearboxDB.troubleshoot["Name-Realm"]` in the account's saved file (one per character
   played with it on; another class adds its own): per module its lists (DoT
   Kill Prediction dots and outcomes, Execute Icon and Mana Cost Preview casts, Threat Plates
   targets, learned entries) and counts; `timing` with each module's calls and longest call.
3. Turn it off: the entry is gone after the next `/reload`. Log in with it off: nothing written.

## Performance (once, idle in a city and once in combat)

```
/run local M,n=Enum.AddOnProfilerMetric,"ForeverGearbox" for _,k in ipairs({"RecentAverageTime","SessionAverageTime","PeakTime","CountTimeOver5Ms"}) do print(k,C_AddOnProfiler.GetAddOnMetric(n,M[k])) end
```

A stutter, whoever causes it: with the Troubleshooting Log on, do what stutters, `/reload`, and read `stalls` and
`counts` of `GearboxTroubleshoot` in the saved file. Or by hand: the addons with the most frames over 50 ms since the game started. Run it,
do what stutters, run it again: whose number went up?

```
/run for _,r in ipairs(C_AddOnProfiler.GetTopKAddOnsForMetric(Enum.AddOnProfilerMetric.CountTimeOver50Ms,8)) do print(r.addOnName,r.metricValue) end
```

```
/run UpdateAddOnMemoryUsage() print(format("%.1f MB", GetAddOnMemoryUsage("ForeverGearbox")/1000))
```
Run the memory line twice, a minute apart.
