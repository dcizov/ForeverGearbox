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

- [ ] **A1 Settings in Blizzard's Options.** `/fgb` opens Esc > Options at ForeverGearbox (Show
  Advanced Options). Under it: Automation, Character, Chat, Interface, Items, Map, Nameplates,
  Professions, Quests, Units. The ForeverGearbox page itself: a title, a line of intro and the chat
  commands; Other Addons is the last page, with Auctionator, QuestieDB and Syndicator. On a page each module is a header (hover: description),
  "Enabled" (hover: description and any notice), then its options, indented and greyed
  while the module is off. Try a checkbox, a dropdown (Ammo Count: Buy Up To, greyed while buying
  is off) and a slider (FPS and Latency: FPS warning). Show Advanced Options shows e.g. FPS and
  Latency's Update Every and Threat Plates' color rows. Blizzard's search finds module headers
  (each module's checkbox is now just "Enabled") and option names. A slider where 0 turns
  something off reads "Off" (Loot Feed: Warn at Free Bag Slots), "No Limit" (Stockpile: Spending
  Limit), "One Row" (Button Bag). Defaults resets the page. In combat
  `/fgb` says it opens after combat; a change made in combat (Options opened before) says it waits
  and applies when combat ends. Look for: German text cut off, the slider value text.
- [ ] **A2 Notices.** With the game's own health-bar threat color on (Options > Nameplates), Threat
  Plates says so in a colored line.
- [ ] **A5 FPS and Latency.** The box shows "60 fps 42 ms" with colored numbers; hover lists
  latency, bandwidth and addon memory (no click action any more).
- [ ] **A6 Five Second Rule.** A mana user sees a spark run across the mana bar for 5 s after a
  spell.
- [ ] **A8 Button Bag.** Other addons' minimap buttons are in one bag button; clicking fans them
  out; they fold away after the mouse leaves. Detach from Minimap: the bag button leaves the
  minimap and gets a box in Edit Mode (drag, arrow keys, right-click scale); back on, it sits on
  the minimap edge again and is dragged around it.

## B. Chat (anywhere)

- [ ] **B8 Fade Chat / Hide Chat Input.** Lines fade after ~5 s and come back on
  mouse-over or scroll; the input box shows only while typing or with the mouse over the chat.
  With the game's IM chat style (Options > Social), Hide Chat Input shows a notice.
- [ ] **B11 Leave Channel.** Right-click a channel name in chat: "Leave Channel" in the menu.

## C. Out in the world

- [ ] **C6 Threat Plates.** In a fight the bar shows your threat. Options > AddOns > ForeverGearbox > Nameplates,
  with Show Advanced Options on: under Enabled, nine color rows ("Tank: Aggro on you", ...) with a swatch each; a
  click opens the game's color picker and the plates change live, Cancel puts it back. Changing
  Starting Colors updates the swatches; the page's Defaults puts them all back. `/threatplates`
  opens this page (its color/reset/status words are gone). No separate Threat Colors window.
- [ ] **C9 Loot Feed** (SpeedyAutoLoot's and RPGLootFeed's folders gone or disabled). Looting shows
  rows near the center: items, money, XP, reputation; repeats merge ("x7"). No loot, money or
  currency lines in chat (Hide Loot in Chat); rolls still show. In a group, others' green and
  better loot shows dimmer with their name under it. Settings: 9 options, more with Show Advanced
  Options (Icon Style is Item Buttons or None; rows let the mouse through in combat). Fade Toward
  on Automatic: with the feed on the left half (Edit Mode) rows have the icon on the right and fade
  and slide out to the left, card art mirrored; drag it to the right half and they turn round.
  Right and Left force a side. Compact Lines: short single lines, "17x" (what you have) at the far
  end, "+250" on reputation.
- [ ] **C10 Instant Loot.** Corpses empty without the loot window flashing; a big loot empties
  slot by slot from the bottom (fast, not all at once). With full bags the window shows with what's
  left, the sound plays once. Fishing still plays the reel-in sound. Bind-on-pickup: the window
  shows and you confirm yourself.
- [ ] **C11 Loot History.** `/loot` opens Loot History, a portrait window like Stockpile's and the
  vendor's, with Latest (newest first, with times) and By Item (added up) as tabs at the bottom;
  the line under the title shows gold, XP and items; Clear sits bottom right. Hover a row: tooltip; Shift-click
  links it in chat; Escape closes; Clear empties it. Also the Open button in Loot Feed's settings.
  It opens in combat too, with the character window's open/close sound; bags open later go over it.
- [ ] **C12 Bigger Error Text / Interrupt Alert.** An error shows once, larger, even when it
  repeats (no stack of copies), and three error lines never reach a raid warning below them; a
  missed interrupt shows the red alert below the raid-warning area, its sound following your
  sound-effects volume (muted with effects off).
- [ ] **C13 Cast Bar.** Plain Look hides the name box and shows the spell name just above the bar,
  centered, in the game's small cast bar font; Outlined Timer keeps the timer's size.
- [ ] **C15 Buff Reminder.** One button shows the most
  pressing missing self-buff (weapon oil, food, aspect); its tooltip lists the others ("Also
  missing:"); fix it or right-click it and the next one shows. In Edit Mode its box is the
  button's size, and after moving and scaling it (also at 50 %) the button sits exactly there.
  A pull with Cheetah or Pack on shows red error text with a short alarm, not a raid warning. A
  hunter has one Aspect Reminders switch (no separate Pull/Dungeon/Warn/Travel options).
- [ ] **C16 Drawer Macros.** A `#drawer` macro opens its flyout at the cursor.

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
- [ ] **D5b Ammo Count with Stockpile.** At an ammo vendor with buying on, the quiver fills through
  Stockpile (its spend limit and chat summary); with Stockpile off it still fills, on its own.
- [ ] **D6 Mailbox.** The coin button next to Open All takes only gold.

## E. Dungeons and groups

- [ ] **E2 Instance Limit.** Entering a dungeon reports the hour's count in chat.
- [ ] **E3 Auto Need.** A collectible pet or mount gets Need.

## F. Edit Mode

- [ ] **F1** Open Edit Mode: Gearbox's frames (FPS box, Ammo warning, Cast Bar,
  Buff Reminder, ...) have the same blue boxes as Blizzard's, behind the Edit Mode window; the name
  shows on hover; a click turns the box gold; dragging moves the frame; the arrow keys then nudge it
  1 px (10 with Shift) and other keys still work; right-click gives scale (50, 75, 100, 125, 150,
  200 %) and reset. A click also opens a dialog beside the box, like Blizzard's: the name, Scale,
  the frame's look options (Loot Feed: Row Style, Compact Lines, Fade Toward, Lines, Font Size,
  Background, Grow Upward; FPS: what it shows, Vertical, Background, Mouseover; Button Bag:
  direction, per line, button size; Ammo: Warn Below; Interrupt Alert: sound) and Reset Position
  and Scale; the close button or a click elsewhere closes it. Changes show on the settings pages too. Clicking one of Blizzard's frames un-gold ours.

## G. Class specific

- [ ] **G2 Pet Food (hunter).** Clicking the pet's happiness icon offers foods in small (30 px)
  buttons; clicking one feeds. Escape or a click anywhere else closes the row. In combat, or
  without food, a click shows red error text.

## Performance (once, idle in a city and once in combat)

```
/run local M,n=Enum.AddOnProfilerMetric,"ForeverGearbox" for _,k in ipairs({"RecentAverageTime","SessionAverageTime","PeakTime","CountTimeOver5Ms"}) do print(k,C_AddOnProfiler.GetAddOnMetric(n,M[k])) end
```

```
/run UpdateAddOnMemoryUsage() print(format("%.1f MB", GetAddOnMemoryUsage("ForeverGearbox")/1000))
```
Run the memory line twice, a minute apart.
