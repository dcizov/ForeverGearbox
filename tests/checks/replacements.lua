-- Pet Food to Auto Need, one section each.

NEWMODS = { ExtrasPetFood = "character", 
  ExtrasReagentCount = "professions", ExtrasLeaveChannel = "chat", ExtrasCastBar = "interface",
  ExtrasFiveSecondRule = "combat", ExtrasInterruptAlert = "combat", ExtrasErrorText = "interface",
  ExtrasAutoNeed = "groups" }
allOk = true
for name, cat in pairs(NEWMODS) do local m = GB.modules[name]
  if not (m and m.category == cat and m.enabled and m.title) then allOk = false; print("  bad: " .. name) end end
check(allOk, "9 new modules registered, categorized, on and titled")
function find(pred) for _, f in ipairs(FRAMES) do if pred(f) then return f end end end

-- Pet Food
overlay = find(function(f) return f._parent == PetFrameHappiness end)
check(overlay and overlay._scripts.OnClick, "pet food: click layer over the happiness icon")
overlay._scripts.OnClick(overlay)
petbar = find(function(f) local b = rawget(f, "buttons"); return b and #b == 12 and b[1]._attr and b[1]._attr.type == "macro" end)
check(petbar and petbar._shown and petbar.buttons[1]._attr.macrotext == "/cast Feed Pet\n/use item:4540"
  and petbar.buttons[2]._attr.macrotext == "/cast Feed Pet\n/use item:117" and not petbar.buttons[3]._shown,
  "pet food: two foods, each once, cast Feed Pet then use the food")
check(petbar.buttons[1]._attr.useOnKeyDown == false, "a food button acts on the release even with cast on key down on")
check(petbar.buttons[1]._template == ns.Flyout.TEMPLATE and petbar.buttons[1]._w == 45 and petbar.opener, "pet food: action-bar-sized buttons, the open border round the happiness icon")
petbar._mouse = true; fire("GLOBAL_MOUSE_DOWN", "LeftButton"); check(petbar._shown, "pet food: a click on the row keeps it open")
petbar._mouse = false; overlay._mouse = false; fire("GLOBAL_MOUSE_DOWN", "LeftButton"); check(not petbar._shown, "pet food: a click elsewhere closes it")
overlay._scripts.OnClick(overlay)
overlay._scripts.OnClick(overlay); check(not petbar._shown, "pet food: click again closes")
COMBAT = true; overlay._scripts.OnClick(overlay); COMBAT = false
check(not petbar._shown and UIErrorsFrame.errors[#UIErrorsFrame.errors] == ns.L.PETFOOD_IN_COMBAT, "pet food: refuses in combat, in red error text")

-- Reagent counts
TT = {}
oldAdd = GB.ItemTooltip.AddInfo
GB.ItemTooltip.AddInfo = function(t, label, text, color, align) TT[#TT+1] = { label, text, color } end
TOOLTIPBY.ExtrasReagentCount(GameTooltip, { id = 44 })
check(TT[1] and TT[1][1] == "Linen Cloth" and TT[1][2] == "7/2" and TT[1][3] == "white", "reagents: have/need, white when enough")
check(TT[2] and TT[2][1] == "You can make 3.", "reagents: how many you can make")
TT = {}; BAGS[2589] = 1; TOOLTIPBY.ExtrasReagentCount(GameTooltip, { id = 44 })
check(TT[1][3] == "red" and #TT == 1, "reagents: red when short, no make line")
TT = {}; TOOLTIPBY.ExtrasReagentCount(GameTooltip, { id = 3030 }); check(#TT == 0, "reagents: nothing on plain items")
GB.ItemTooltip.AddInfo = oldAdd

-- Leave channel
BTN = nil
rootMenu = { CreateDivider = function() end, CreateButton = function(_, text, cb) BTN = { text = text, cb = cb }; return { AddInitializer = function() end } end }
ChatFrameUtil.ShowChatChannelContextMenu(nil, "CHANNEL", 5)
MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu)
check(BTN and BTN.text == "Leave Channel", "leave channel: button in the channel menu")
BTN.cb(); check(LEFT[1] == 5, "leave channel: leaves the clicked channel")
ChatFrameUtil.ShowChatChannelContextMenu(nil, "CHANNEL", 6); BTN.cb()
check(#LEFT == 1, "leave channel: Newcomer Chat can't be left")
BTN = nil; disable(GB.modules.ExtrasLeaveChannel); MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu)
check(BTN == nil, "leave channel: no button while off"); enable(GB.modules.ExtrasLeaveChannel)
-- With the link's chat type read before the menu is built (GetColoredChatName runs first).
ChatFrameUtil.GetColoredChatName = function() return "name" end
disable(GB.modules.ExtrasLeaveChannel); enable(GB.modules.ExtrasLeaveChannel)
BTN = nil; ChatFrameUtil.GetColoredChatName("GUILD", nil); MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu)
check(BTN == nil, "leave channel: no Leave Channel on a Guild or Say menu")
local before = #LEFT
ChatFrameUtil.GetColoredChatName("CHANNEL", "5"); MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu); BTN.cb()
check(#LEFT == before + 1 and LEFT[#LEFT] == 5, "leave channel: knows the channel as the menu is built")

-- Cast bar
cb, bar = GB.modules.ExtrasCastBar, PlayerCastingBarFrame
check(bar._scale == nil and bar.Text._fontObject == "GameFontHighlight" and bar.Text._point[1] == "TOPRIGHT" and bar.Text._point[5] == 3
  and bar.Text._point[4] == -40 and bar.Text._font[2] == 11 and bar.Text._font[3] == "OUTLINE"
  and bar.TextBorder._alpha == 0 and bar.CastTimeText._font[3] == "OUTLINE" and bar.CastTimeText._font[2] <= 10 and bar.CastTimeText._point[1] == "RIGHT", "cast bar: plain look and timer; the size left to Edit Mode")
CHANNEL = { "Volley", "", 1, 10000, 16000 }; fire("UNIT_SPELLCAST_CHANNEL_START", "player")
shown = 0; for _, t in ipairs(bar._children or {}) do if t._shown then shown = shown + 1 end end
check(shown == 5, "cast bar: 5 tick marks for a 6 s Volley (" .. shown .. ")")
CHANNEL = { "Rain of Fire", "", 1, 0, 8000 }; fire("UNIT_SPELLCAST_CHANNEL_START", "player")
shown = 0; for _, t in ipairs(bar._children) do if t._shown then shown = shown + 1 end end
check(shown == 3, "cast bar: 2 s ticks for Rain of Fire (" .. shown .. ")")
CHANNEL = { "Drain Soul", "", 1, 0, 15000 }; fire("UNIT_SPELLCAST_CHANNEL_START", "player")
shown = 0; for _, t in ipairs(bar._children) do if t._shown then shown = shown + 1 end end
check(shown == 4, "cast bar: Drain Soul ticks every 3 s (" .. shown .. ")")
fire("UNIT_SPELLCAST_CHANNEL_STOP", "player"); CHANNEL = nil
shown = 0; for _, t in ipairs(bar._children) do if t._shown then shown = shown + 1 end end
check(shown == 0, "cast bar: ticks gone when the channel stops")
-- Crafts left: GetRemainingRecasts counts the crafts after the one being cast.
RECASTS = 2; C_TradeSkillUI.GetRemainingRecasts = function() return RECASTS end
CASTING = { "Bolt of Linen Cloth", "", 1, now * 1000, now * 1000 + 2000 }; fire("UNIT_SPELLCAST_START", "player")
craftLine = find(function(f) return f._parent == bar and f.text end)
check(craftLine and craftLine._shown and craftLine.text._text == "3 left · 0:06", "cast bar: 3 crafts left, 6 s in all (" .. tostring(craftLine and craftLine.text._text) .. ")")
RECASTS = 1; now = now + 2; CASTING = { "Bolt of Linen Cloth", "", 1, now * 1000, now * 1000 + 2000 }; fire("UNIT_SPELLCAST_START", "player")
check(craftLine.text._text == "2 left · 0:04", "cast bar: counts down with each craft")
RECASTS = 0; now = now + 2; CASTING = { "Bolt of Linen Cloth", "", 1, now * 1000, now * 1000 + 2000 }; fire("UNIT_SPELLCAST_START", "player")
check(craftLine._shown and craftLine.text._text == "1 left · 0:02", "cast bar: the last craft of the series still shown")
now = now + 2; CASTING = { "Bolt of Linen Cloth", "", 1, now * 1000, now * 1000 + 2000 }; fire("UNIT_SPELLCAST_START", "player")
check(not craftLine._shown, "cast bar: a single craft after the series shows nothing")
RECASTS = 4; fire("UNIT_SPELLCAST_START", "player"); fire("UNIT_SPELLCAST_INTERRUPTED", "player")
check(not craftLine._shown, "cast bar: gone when crafting is interrupted")
ns.SetOption(cb, "craftsLeft", false); fire("UNIT_SPELLCAST_START", "player")
check(not craftLine._shown, "cast bar: nothing with Crafts Left off")
ns.SetOption(cb, "craftsLeft", true); fire("UNIT_SPELLCAST_START", "player")
disable(cb)
check(not craftLine._shown, "cast bar: crafts line gone when off")
CASTING = nil; C_TradeSkillUI.GetRemainingRecasts = nil
enable(cb); disable(cb)
disable(cb)
check(bar.Text._font[2] == 12 and bar.Text._point[1] == "TOP" and bar.TextBorder._alpha == 1
  and bar.CastTimeText._font[2] == 16 and bar.CastTimeText._point[1] == "LEFT", "cast bar: everything back when off")
enable(cb)
bar:SetScale(1.2); runTimers() -- Edit Mode's Bar Size
check(math.abs(bar._scale - 1.2) < 1e-9, "cast bar: Edit Mode's size stays")
bar:SetScale(1)

-- Five second rule
POWER = 0; MANABAR = mana; fire("UNIT_DISPLAYPOWER", "player")
fsr = find(function(f) return f._parent == mana end)
check(fsr and fsr._alpha == 1, "five second rule: overlay on the mana bar while mana")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2643)
check(fsr._children[1]._shown, "five second rule: spark after a mana spell")
fsr._children[1]._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 75)
check(not fsr._children[1]._shown, "five second rule: nothing for a free spell")
POWER = 2; fire("UNIT_DISPLAYPOWER", "player"); check(fsr._alpha == 0, "five second rule: hidden off mana")

-- Mana cost preview
mc = GB.modules.GearboxManaCost
check(mc and mc.category == "combat" and option(mc, "hover"), "mana cost: registered with its option")
MANA_NOW, MANA_MAX = 500, 1000
function UnitPower() return MANA_NOW end
function UnitPowerMax() return MANA_MAX end
POWER = 0; enable(mc)
mcFrame = find(function(f) return f._parent == mana and f ~= fsr end)
fire("UNIT_SPELLCAST_START", "player", "g", 2643)
mcFrame = mcFrame or find(function(f) return f._parent == mana and f ~= fsr end)
local shade = mcFrame and mcFrame._children[1]
check(shade and shade._shown and math.abs(shade._w - 100) < 1e-6 and shade._point[4] == 400,
  "mana cost: the 100 mana a cast uses shaded at the end of the fill")
local mcEdge = mcFrame and mcFrame._children[2]
check(mcEdge and mcEdge._shown and shade._vertex[4] == 0.55, "mana cost: the same tint strength and edge line as DoT Kill Prediction")
MANA_NOW = 50; fire("UNIT_POWER_FREQUENT", "player")
check(shade._shown and shade._point[4] == 0 and math.abs(shade._w - 50) < 1e-6 and shade._vertex[2] < 0.5,
  "mana cost: not enough mana turns the whole fill red")
check(not mcEdge._shown, "mana cost: no edge line on the red fill")
fire("UNIT_SPELLCAST_STOP", "player")
check(not shade._shown, "mana cost: gone when the cast ends")
MANA_NOW = 500; Enum.TooltipDataType.Spell = Enum.TooltipDataType.Spell or 1
ns.ManaCost.Spell(GameTooltip, { id = 2643 })
check(shade._shown, "mana cost: a spell tooltip previews it")
ns.ManaCost.Hide(); check(not shade._shown, "mana cost: gone with the tooltip")
ns.ManaCost.Spell(GameTooltip, { id = 75 }); check(not shade._shown, "mana cost: nothing for a free spell")
ns.SetOption(mc, "hover", false); ns.ManaCost.Spell(GameTooltip, { id = 2643 })
check(not shade._shown, "mana cost: no hover preview with the option off")
ns.SetOption(mc, "hover", true)
POWER = 2; fire("UNIT_SPELLCAST_START", "player", "g", 2643); check(not shade._shown, "mana cost: nothing off mana")
POWER = 0; fire("UNIT_SPELLCAST_START", "player", "g", 2643); disable(mc)
check(not shade._shown and not mcFrame._shown, "mana cost: off hides it")

-- Interrupt alert
ia = EDITREG.ExtrasInterruptAlert
check(ia and ia.frame and ia.apply and ia.sample, "interrupt alert: in Edit Mode")
ia.frame._shown = false; CASTING = nil; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 8042); runTimers()
check(not ia.frame._shown, "interrupt alert: Earth Shock on a target that isn't casting is just damage")
CASTING = { "Fireball" } -- the target is casting from here on
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "target", "g2", 999, "Player-6942-009F6795")
t0 = now; runTimers()
check(not ia.frame._shown, "interrupt alert: quiet when the kick interrupted")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "target", "g2", 999, "Player-OTHER")
C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end); runTimers()
check(SHOWN_AT == true, "interrupt alert: shows when the kick stopped nothing (someone else's interrupt doesn't count)")
fire("UNIT_SPELLCAST_SUCCEEDED", "pet", "g", 19244); C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end)
ia.frame._shown = false; runTimers(); check(SHOWN_AT == true, "interrupt alert: felhunter's Spell Lock counts")
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2643); runTimers()
check(not ia.frame._shown, "interrupt alert: other spells ignored")
-- A chosen sound.
iam = GB.modules.ExtrasInterruptAlert
SOUNDKIT = SOUNDKIT or {}; SOUNDKIT.RAID_WARNING = SOUNDKIT.RAID_WARNING or 8959
check(iam.db.playSound == false and iam.db.sound == "warning", "interrupt alert: silent by default, Raid Warning chosen for when it's on")
iam.db.playSound = true; iam.db.sound = "warning"; SOUNDS = {}
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766); C_Timer.After(0.15, function() end); runTimers()
check(SOUNDS[1] == SOUNDKIT.RAID_WARNING, "interrupt alert: plays the chosen sound")
iam.db.playSound = false; SOUNDS = {}
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766); runTimers(); check(#SOUNDS == 0, "interrupt alert: no sound with Sound off")
SOUNDS = {}; ns.SetOption(iam, "sound", "warning"); check(#SOUNDS == 1, "interrupt alert: picking a sound plays it")
-- The old single dropdown: a saved None turns Sound off, a saved sound turns it on; once.
ForeverGearboxDB.imported.InterruptAlertSound = nil; iam.db.sound = "none"; iam.db.playSound = true
disable(iam); enable(iam)
check(iam.db.playSound == false and iam.db.sound == "warning", "interrupt alert: an old None becomes Sound off")
ForeverGearboxDB.imported.InterruptAlertSound = nil; iam.db.sound = "alarm"; iam.db.playSound = false
disable(iam); enable(iam)
check(iam.db.playSound == true and iam.db.sound == "alarm", "interrupt alert: an old chosen sound becomes Sound on")
iam.db.playSound = false; disable(iam); enable(iam)
check(iam.db.playSound == false, "interrupt alert: and only once")
-- Only the target we kicked counts, and a channel that just ends (no one named) isn't an interrupt.
guidOf = UnitGUID; UnitGUID = function(u) if u == "nameplate3" then return "Creature-OTHER" end return guidOf(u) end
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate3", "g3", 999, "Player-6942-009F6795")
C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end); runTimers()
check(SHOWN_AT == true, "interrupt alert: another unit's cast stopping doesn't count as ours")
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_CHANNEL_STOP", "target", "g4", 999, nil)
C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end); runTimers()
check(SHOWN_AT == true, "interrupt alert: a channel ending by itself doesn't count")
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "target", "g5", 999, nil); runTimers()
check(not ia.frame._shown, "interrupt alert: an interrupt that names no one is ours")
UnitGUID = guidOf; ia.frame._shown = false; CASTING = nil

-- Error text
check(UIErrorsFrame._font[2] == 22 and UIErrorsFrame._font[3] == "OUTLINE" and UIErrorsFrame._w == 800, "error text: bigger and wider")
disable(GB.modules.ExtrasErrorText)
check(UIErrorsFrame._font[2] == 16 and UIErrorsFrame._w == 512 and UIErrorsFrame._h == 60, "error text: restored when off")

-- Auto need
fire("START_LOOT_ROLL", 1); fire("START_LOOT_ROLL", 2); fire("START_LOOT_ROLL", 3); fire("START_LOOT_ROLL", 1)
check(#ROLLS == 2 and ROLLS[1][1] == 1 and ROLLS[1][2] == 1 and ROLLS[2][1] == 3, "auto need: Need on the pet and the mount, not the cloth, once each")
LOOT[4] = 1973; fire("START_LOOT_ROLL", 4); check(#ROLLS == 3, "auto need: Need on a toy")
CONFIRMED = {}; ConfirmLootRoll = function(id, kind) CONFIRMED[#CONFIRMED + 1] = { id, kind } end
fire("CONFIRM_LOOT_ROLL", 4, 1); fire("CONFIRM_LOOT_ROLL", 2, 1)
check(#CONFIRMED == 0, "auto need: the bind-on-pickup popup is left to the player")
PlayerHasToy = function(id) return id == 1973 end
LOOT[5] = 1973; fire("START_LOOT_ROLL", 5); check(#ROLLS == 3, "auto need: not a toy you already have")
PlayerHasToy = nil
an = GB.modules.ExtrasAutoNeed
LOOT[6] = 8492; GetActiveLootRollIDs = function() return { 6 } end
disable(an); enable(an); runTimers()
check(#ROLLS == 4 and ROLLS[4][1] == 6, "auto need: rolls on a roll already open when it starts")
GetActiveLootRollIDs = nil
