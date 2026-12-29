-- Buff Reminder: weapon buffs, Well Fed, Paladin auras and Hunter aspects as a row of secure icon buttons.
br = GB.modules.ExtrasBuffReminder
check(br and br.category == "character" and br.enabled, "buff reminder: registered under Character and on")
check(EDITREG.ExtrasBuffReminder and EDITREG.ExtrasBuffReminder.frame, "buff reminder: in Edit Mode")
holderDriver = nil
for _, d in ipairs(DRIVERS) do if d.state == "visibility" and d.rule == "[combat] hide; show" then holderDriver = d.f end end
check(holderDriver ~= nil and not (holderDriver.IsProtected and select(1, EDITREG.ExtrasBuffReminder.frame:IsProtected()) == true),
  "buff reminder: the game hides the rows in combat; Edit Mode moves a plain frame")

function brRows()
  local list = {}
  for _, f in ipairs(FRAMES) do
    if f._parent == holderDriver and f._shown and rawget(f, "face") then list[#list + 1] = f end
  end
  table.sort(list, function(a, b) return (a._point and a._point[4] or 0) < (b._point and b._point[4] or 0) end)
  return list
end
function brRefresh() fire("BAG_UPDATE_DELAYED"); runTimers() end
br.db.pet, br.db.group = "never", "never" -- each has its own checks below

-- A Hunter with a sword, no weapon buff, no aspect, out of an instance.
WEAPONS = { [16] = 2491 } -- a one-handed sword
ITEMCLASS[2491] = { 2, 7 }; ITEMCLASS[3239] = { 0, 8 }; ITEMCLASS[2862] = { 0, 8 }; ITEMCLASS[2871] = { 0, 8 }
function GetInventoryItemID(_, slot) if slot == 0 then return AMMO end return WEAPONS[slot] end
SPELLNAMES[13165] = "Aspect of the Hawk"; SPELLNAMES[19705] = "Well Fed"; SPELLNAMES[433] = "Food"
SPELLNAMES[465] = "Devotion Aura"
KNOWN[13165] = true
INSTANCE = { false, "none", 0 }
BAGS[3239] = 3 -- a weightstone: blunt only, not for a sword
brRefresh()
rows = brRows()
check(#rows == 1 and rows[1].row.key == "aspect" and rows[1]._attr.type == "spell" and rows[1]._attr.spell == "Aspect of the Hawk",
  "buff reminder: a Hunter without an aspect gets Aspect of the Hawk to click; no weightstone for a sword")
check(rows[1].row.label == "Aspect" and rows[1]._point[4] == 0, "buff reminder: the icon knows what it's for, one alone in the middle")
BAGS[2862], BAGS[2871] = 2, 1 -- rough and heavy sharpening stones
C_Item.GetItemInfo = (function(old) return function(id) if id == 2871 then return "Heavy Sharpening Stone", nil, 1, 25 end
  if id == 2862 then return "Rough Sharpening Stone", nil, 1, 5 end return old(id) end end)(C_Item.GetItemInfo)
brRefresh(); rows = brRows()
check(#rows == 2 and rows[1].row.key == "weapon16" and rows[2].row.key == "aspect"
  and rows[1]._point[4] == -rows[2]._point[4] and rows[1]._point[4] < 0
  and rows[1]._attr.type == "item" and rows[1]._attr.item == "item:2871"
  and rows[1]._attr["target-slot"] == 16, "buff reminder: the best sharpening stone you carry, put on the main hand by a click")
check(rows[1]._attr["*type2"] == "", "buff reminder: a right click does nothing secure")
rows[1]._scripts.PostClick(rows[1], "LeftButton"); check(br.db.lastMain == 2871, "buff reminder: remembers what went on the main hand")
br.db.lastMain = 2862; brRefresh(); rows = brRows()
check(rows[1]._attr.item == "item:2862", "buff reminder: what you put on last comes first")
do -- every kind of weapon, by its number in Enum.ItemWeaponSubclass: what goes on it
  local sharp, blunt, wrong = "item:2862", "item:3239", {}
  local fits = { [0] = sharp, [1] = sharp, [6] = sharp, [7] = sharp, [8] = sharp, [15] = sharp, [4] = blunt, [5] = blunt, [10] = blunt, [13] = blunt }
  for kind = 0, 20 do
    ITEMCLASS[2491] = { 2, kind }; brRefresh()
    local first = brRows()[1]
    if (first.row.key == "weapon16" and first._attr.item or nil) ~= fits[kind] then wrong[#wrong + 1] = kind end
  end
  check(#wrong == 0, "buff reminder: sharpening stones on blades, weightstones on blunt and fist weapons, nothing on ranged ones " .. table.concat(wrong, ","))
  -- An oil goes on any melee weapon, a fist weapon (13) too, but never on a ranged one.
  BAGS[20744] = 1; wrong = {}
  for kind, oiled in pairs({ [13] = true, [2] = false, [3] = false, [16] = false, [18] = false, [19] = false, [20] = false }) do
    ITEMCLASS[2491] = { 2, kind }; brRefresh()
    if (brRows()[1].row.key == "weapon16") ~= oiled then wrong[#wrong + 1] = kind end
  end
  check(#wrong == 0, "buff reminder: no oil for bows, guns, thrown weapons, crossbows, wands and fishing poles " .. table.concat(wrong, ","))
  BAGS[20744] = nil
  -- Elemental and Consecrated Sharpening Stones go on every melee weapon, blunt ones too.
  local stones = { BAGS[2862], BAGS[2871], BAGS[3239] }
  BAGS[2862], BAGS[2871], BAGS[3239] = nil, nil, nil; wrong = {}
  for _, id in ipairs({ 18262, 23122 }) do
    BAGS[id] = 1
    for kind, takes in pairs({ [0] = true, [4] = true, [5] = true, [7] = true, [10] = true, [13] = true, [15] = true, [2] = false, [19] = false, [20] = false }) do
      ITEMCLASS[2491] = { 2, kind }; brRefresh()
      local first = brRows()[1]
      if (first.row.key == "weapon16" and first._attr.item == "item:" .. id) ~= takes then wrong[#wrong + 1] = id .. "/" .. kind end
    end
    BAGS[id] = nil
  end
  check(#wrong == 0, "buff reminder: elemental and consecrated stones on every melee weapon, no ranged one " .. table.concat(wrong, ","))
  -- A Mage's Scrolls of Imbue: each on its own kind of weapon, and only for a Mage.
  local class = UnitClass
  local scrolls = { [10] = { 274947, 277485, 277486, 277487, 277494, 277495, 277496, 277497, 277500, 277501, 277502, 277503 },
    [15] = { 275067, 277488, 277498 }, [7] = { 277489 } }
  local function offered(id)
    brRefresh()
    local first = brRows()[1]
    return first ~= nil and first.row.key == "weapon16" and first._attr.item == "item:" .. id and first._attr["target-slot"] == 16
  end
  UnitClass = function() return "Mage", "MAGE" end; disable(br); enable(br); wrong = {}
  for goes, ids in pairs(scrolls) do
    for _, id in ipairs(ids) do
      BAGS[id] = 1
      for _, kind in ipairs({ 4, 7, 8, 10, 13, 15, 19 }) do
        ITEMCLASS[2491] = { 2, kind }
        if offered(id) ~= (kind == goes) then wrong[#wrong + 1] = id .. "/" .. kind end
      end
      BAGS[id] = nil
    end
  end
  check(#wrong == 0, "buff reminder: a Mage's imbue scroll on the kind of weapon it is for " .. table.concat(wrong, ","))
  ITEMCLASS[2491] = { 2, 10 }; BAGS[277485] = 1
  UnitClass = function() return "Priest", "PRIEST" end; disable(br); enable(br)
  check(not offered(277485), "buff reminder: no imbue scroll for another class")
  BAGS[277485] = nil
  -- A Druid's Omen of Clarity is passive on Forever: nothing to cast, so no reminder.
  UnitClass = function() return "Druid", "DRUID" end; disable(br); enable(br)
  local known = { KNOWN[16864], KNOWN[1126] }
  KNOWN[16864], KNOWN[1126] = true, true; SPELLNAMES[16864], SPELLNAMES[1126] = "Omen of Clarity", "Mark of the Wild"; brRefresh()
  check(#brRows() == 1 and brRows()[1]._attr.spell == "Mark of the Wild", "buff reminder: a Druid is reminded of the Mark, not of Omen of Clarity")
  KNOWN[16864], KNOWN[1126] = known[1], known[2]
  UnitClass = class; disable(br); enable(br)
  BAGS[2862], BAGS[2871], BAGS[3239] = stones[1], stones[2], stones[3]
  ITEMCLASS[2491] = { 2, 7 }; brRefresh()
end
WEAPONBUFF[16] = 30 * 60 * 1000; brRefresh(); rows = brRows()
check(#rows == 1 and rows[1].row.key == "aspect", "buff reminder: a weapon with half an hour left is fine")
WEAPONBUFF[16] = true; brRefresh(); rows = brRows()
check(#rows == 1 and rows[1].row.key == "aspect", "buff reminder: a weapon enchant without an end is fine")
WEAPONBUFF[16] = 2 * 60 * 1000; brRefresh(); rows = brRows()
check(#rows == 2 and rows[1].row.label == "Main Hand" and rows[1].face.left._text == "2m"
  and rows[1].row.title == "Main Hand: 2 min left", "buff reminder: the minutes left in the corner of a weapon running out")
check(rows[1]._w == 45, "buffs: icons the size of the action bars' buttons")
check(EDITREG.ExtrasBuffReminder.frame._w == 3 * 45 + 2 * 3, "buff reminder: the box is as wide as three action buttons with a gap of 3")
check(rows[1]._w == rows[2]._w and rows[1]._w == rows[1]._h
  and EDITREG.ExtrasBuffReminder.frame._w > 2 * rows[1]._w,
  "buff reminder: every button one size; the Edit Mode box holds three")
local boxW = EDITREG.ExtrasBuffReminder.frame._w
WEAPONBUFF[16] = nil
AURAS = { { name = "Aspect of the Hawk", sourceUnit = "player" } }; fire("UNIT_AURA", "player"); runTimers(); rows = brRows()
check(#rows == 1 and rows[1].row.key == "weapon16" and EDITREG.ExtrasBuffReminder.frame._w == boxW,
  "buff reminder: an aspect on, no aspect button; the box keeps its size")
rows[1]._scripts.PostClick(rows[1], "RightButton", true); rows = brRows()
check(#rows == 1, "buff reminder: the press of a right click does nothing yet")
rows[1]._scripts.PostClick(rows[1], "RightButton", false); rows = brRows()
check(#rows == 0, "buff reminder: a right click hides a row")
now = now + 11 * 60; brRefresh(); rows = brRows()
check(#rows == 1, "buff reminder: and it's back after Dismiss For")
-- Well Fed: only in dungeons and raids by default.
br.db.weapons = "never"; brRefresh(); check(#brRows() == 0, "buff reminder: weapons can be left out")
INSTANCE = { true, "party", 36 }; brRefresh(); rows = brRows()
check(#rows == 1 and rows[1].row.key == "food" and rows[1]._attr.type == nil, "buff reminder: Well Fed in a dungeon, nothing to click")
AURAS[2] = { name = "Food", sourceUnit = "player" }; brRefresh()
check(#brRows() == 0, "buff reminder: not while eating")
AURAS = {}; INSTANCE = { false, "none", 0 }; br.db.weapons = "always"
-- In combat nothing changes the secure rows.
COMBAT = true; local before = #brRows(); BAGS[2862], BAGS[2871] = 0, 0; brRefresh()
check(#brRows() == before, "buff reminder: rows untouched in combat"); COMBAT = false; fire("PLAYER_REGEN_ENABLED"); runTimers()
-- Edit Mode shows three samples and no live rows.
EDITREG.ExtrasBuffReminder.sample(true); runTimers()
samplesShown = 0
for _, f in ipairs(FRAMES) do if f._parent == EDITREG.ExtrasBuffReminder.frame and f._shown and rawget(f, "face") then samplesShown = samplesShown + 1 end end
check(samplesShown == 3 and #brRows() == 0, "buff reminder: Edit Mode shows three samples filling its box")
EDITREG.ExtrasBuffReminder.sample(false); runTimers()
disable(br); check(#brRows() == 0, "buff reminder: off, no rows"); enable(br); runTimers()
-- A Paladin: another Paladin's aura on you isn't yours.
UnitClass = function() return "Paladin", "PALADIN" end; KNOWN[465] = true; disable(br); enable(br); runTimers()
AURAS = { { name = "Devotion Aura", sourceUnit = "party1" } }; brRefresh(); rows = brRows()
check(#rows == 1 and rows[1].row.key == "aura" and rows[1]._attr.spell == "Devotion Aura", "buff reminder: a Paladin runs an aura of their own")
AURAS = { { name = "Devotion Aura", sourceUnit = "player" } }; brRefresh()
check(#brRows() == 0, "buff reminder: their own aura counts")
UnitClass = function() return "Hunter", "HUNTER" end; AURAS = {}; disable(br); enable(br)
-- Where Edit Mode put it, at any scale: the box and the button share the same center.
do
  local anchorF = EDITREG.ExtrasBuffReminder.frame
  br.db.scale, br.db.x, br.db.y = 50, 100, -40; br.OnOptionChanged(br, "scale"); EDITREG.ExtrasBuffReminder.apply()
  check(anchorF._point[4] == 200 and anchorF._point[5] == -80 and holderDriver._point[4] == 200 and holderDriver._point[5] == -80,
    "buff reminder: the button sits where its Edit Mode box is, at half size too")
  local holderF = find(function(f) return f._template == "SecureHandlerStateTemplate" end)
  COMBAT = true; br.db.scale = 150; EDITREG.ExtrasBuffReminder.apply()
  check(holderF._scale == 0.5, "buff reminder: resized in combat, the buttons wait")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
  check(holderF._scale == 1.5 and anchorF._scale == 1.5, "buff reminder: and take the new size after it")
  br.db.scale, br.db.x, br.db.y = 100, 0, -180; EDITREG.ExtrasBuffReminder.apply()
end

-- A Hunter's aspect that doesn't fit: before a pull, Pack in a dungeon, a warning as a fight starts.
do
  local saved = { weapons = br.db.weapons, food = br.db.food, UnitExists = UnitExists, UnitCanAttack = UnitCanAttack,
    IsResting = IsResting, CheckInteractDistance = CheckInteractDistance }
  br.db.weapons, br.db.food = "never", "never"
  SPELLNAMES[5118] = "Aspect of the Cheetah"; SPELLNAMES[13159] = "Aspect of the Pack"; SPELLNAMES[13163] = "Aspect of the Monkey"
  KNOWN[5118], KNOWN[13159], KNOWN[13163] = true, true, true
  local target = false
  UnitExists = function(u) if u == "target" then return target end return saved.UnitExists(u) end
  UnitCanAttack = function(a, u) if u == "target" then return target end return saved.UnitCanAttack(a, u) end
  local resting, close = false, false
  IsResting = function() return resting end
  CheckInteractDistance = function() return close end
  local warned, sounds = nil, 0
  local oldErr = UIErrorsFrame.AddMessage; UIErrorsFrame.AddMessage = function(_, text) warned = text end
  SOUNDKIT = SOUNDKIT or {}; SOUNDKIT.ALARM_CLOCK_WARNING_3 = 12889; local oldPlay = PlaySound
  PlaySound = function() sounds = sounds + 1 end
  local function only() local r = brRows(); return #r == 1 and r[1].row or nil, #r end

  AURAS = { { name = "Aspect of the Cheetah", sourceUnit = "player" } }; brRefresh()
  local _, n = only(); check(n == 0, "aspect: Cheetah with nothing targeted, no row")
  target = true; fire("PLAYER_TARGET_CHANGED"); runTimers()
  local row = only()
  check(row and row.key == "aspectPull" and row.title == "Aspect of the Cheetah is on" and brRows()[1]._attr.spell == "Aspect of the Hawk"
    and brRows()[1].face.border._shown,
    "aspect: an enemy targeted with Cheetah on offers Hawk")
  close = true; brRefresh(); row = only()
  check(row and brRows()[1]._attr.spell == "Aspect of the Monkey", "aspect: in melee range it offers Monkey")
  close = false

  COMBAT = true; fire("PLAYER_REGEN_DISABLED")
  check(warned == "Aspect of the Cheetah is on!" and sounds == 1, "aspect: warned with a sound as a fight starts with Cheetah on")
  -- Switching in combat: the cast is known even though auras aren't.
  warned = nil; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13165); COMBAT = false
  fire("PLAYER_REGEN_DISABLED"); check(warned == nil, "aspect: no warning after switching to Hawk")
  AURAS = { { name = "Aspect of the Pack", sourceUnit = "party1" } }; target = false; brRefresh()
  warned = nil; fire("PLAYER_REGEN_DISABLED"); check(warned == nil, "aspect: another hunter's Pack isn't yours to warn about")

  AURAS = { { name = "Aspect of the Pack", sourceUnit = "player" } }
  INSTANCE = { true, "party", 0 }; brRefresh(); row = only()
  check(row and row.key == "aspectDungeon" and brRows()[1]._attr.spell == "Aspect of the Hawk", "aspect: Pack in a dungeon offers Hawk")
  INSTANCE = { false, "none", 0 }; brRefresh(); _, n = only(); check(n == 0, "aspect: Pack in the open world with nothing targeted, no row")

  fire("READY_CHECK", "x", 30); brRefresh(); row = only()
  check(not row or row.key ~= "aspectDungeon", "aspect: a ready check outside is no dungeon"); now = now + 60

  -- Another Hunter's aspect isn't yours; Viper and Falcon are aspects too.
  SPELLNAMES[20043], SPELLNAMES[415423], SPELLNAMES[469145] = "Aspect of the Wild", "Aspect of the Viper", "Aspect of the Falcon"
  AURAS = { { name = "Aspect of the Wild", sourceUnit = "party1" } }; brRefresh(); row = only()
  check(row and row.key == "aspect" and brRows()[1]._attr.unit == "player", "aspect: another Hunter's Wild leaves you without one")
  for _, name in ipairs({ "Aspect of the Viper", "Aspect of the Falcon" }) do
    AURAS = { { name = name, sourceUnit = "player" } }; brRefresh(); _, n = only()
    check(n == 0, "aspect: " .. name .. " counts as one")
  end

  AURAS = { { name = "Aspect of the Hawk", sourceUnit = "player" } }; brRefresh()
  _, n = only(); check(n == 0, "aspect: Hawk on, alone in the open world, no row")

  local options = 0
  for _, o in ipairs(br.options) do if o.key:find("^aspect") and o.shown and o.shown() then options = options + 1 end end
  check(options == 1, "aspect: one Aspect Reminders switch, for hunters")
  br.db.aspects = false; target = true; AURAS = { { name = "Aspect of the Cheetah", sourceUnit = "player" } }; brRefresh()
  local _, n = only(); check(n == 0, "aspect: Aspect Reminders off, no aspect row")
  br.db.aspects = true; target = false; AURAS = {}; brRefresh()
  UnitExists, UnitCanAttack, IsResting, CheckInteractDistance = saved.UnitExists, saved.UnitCanAttack, saved.IsResting, saved.CheckInteractDistance
  fire("PLAYER_REGEN_ENABLED")
  PlaySound = oldPlay; UIErrorsFrame.AddMessage = oldErr; br.db.weapons, br.db.food = saved.weapons, saved.food; AURAS = {}; brRefresh()
end

-- Class buffs running out, a pet, buffs for the group, a ready check.
do
  -- Only the timers due within a moment: runTimers would jump the clock past what is tested.
  local function soon(within)
    local stop = now + (within or 0.3)
    for _ = 1, 100 do
      table.sort(timers, function(a, b) return a.t < b.t end)
      local x = timers[1]
      if not x or x.t > stop then break end
      table.remove(timers, 1); now = math.max(now, x.t); if not x.cancelled then x.fn() end
    end
  end
  local function look() fire("BAG_UPDATE_DELAYED"); soon() end
  local saved = { weapons = br.db.weapons, food = br.db.food, UnitExists = UnitExists, UnitIsDead = UnitIsDead,
    aura = C_UnitAuras.GetAuraDataByIndex, UnitIsVisible = UnitIsVisible, range = C_Spell.IsSpellInRange,
    UnitClass = UnitClass, ingroup = INGROUP, power = UnitPowerType }
  br.db.weapons, br.db.food = "never", "never"
  SPELLNAMES[19506] = "Trueshot Aura"; KNOWN[19506] = true
  AURAS = { { name = "Aspect of the Hawk", sourceUnit = "player" },
    { name = "Trueshot Aura", sourceUnit = "player", expirationTime = now + 20 * 60, duration = 1800 } }
  look(); check(#brRows() == 0, "class buffs: Trueshot Aura with 20 minutes left is fine")
  AURAS[2].expirationTime = now + 100; look(); local rows = brRows()
  check(#rows == 1 and rows[1].row.key == "trueshot" and rows[1].face.left._text == "2m" and rows[1].row.sweep
    and rows[1].row.sweep[2] == 1800 and rows[1]._attr.spell == "Trueshot Aura",
    "class buffs: one running out shows with its minutes and a clock sweep")
  AURAS = { { name = "Aspect of the Hawk", sourceUnit = "player" } }; KNOWN[19506] = nil

  -- A Hunter's pet: Call Pet while it's away, Revive Pet once it was seen dead.
  SPELLNAMES[883], SPELLNAMES[982] = "Call Pet", "Revive Pet"
  local pet, dead = false, false
  UnitExists = function(u) if u == "pet" then return pet end return saved.UnitExists(u) end
  UnitIsDead = function(u) return u == "pet" and dead end
  br.db.pet = "always"; look(); rows = brRows()
  check(#rows == 1 and rows[1].row.key == "pet" and rows[1]._attr.spell == "Call Pet", "pet: none out, Call Pet")
  pet = true; look(); check(#brRows() == 0, "pet: out and alive, nothing")
  dead = true; look(); pet, dead = false, false; look(); rows = brRows()
  check(#rows == 1 and rows[1]._attr.spell == "Revive Pet" and rows[1].row.label == ns.L.BUFFREM_REVIVE,
    "pet: seen dead, then gone: Revive Pet")
  pet = true; look(); pet = false; look(); rows = brRows()
  check(#rows == 1 and rows[1]._attr.spell == "Call Pet", "pet: once back alive, Call Pet again")
  -- Died out of combat with nothing else going on: the health event alone brings the row.
  pet = true; look(); dead = true; fire("UNIT_HEALTH", "pet"); soon(); rows = brRows()
  check(#rows == 1 and rows[1]._attr.spell == "Revive Pet", "pet: dying out of combat shows Revive Pet at once")
  -- Seen dead on its event in combat, the body gone before the fight ends.
  dead = false; look(); check(br.db.petDead == false, "pet: alive again")
  local lockdown = InCombatLockdown
  InCombatLockdown = function() return true end
  dead = true; fire("UNIT_FLAGS", "pet"); pet, dead = false, false; fire("UNIT_PET", "player"); soon()
  InCombatLockdown = lockdown; look(); rows = brRows()
  check(#rows == 1 and rows[1]._attr.spell == "Revive Pet", "pet: died in combat, body gone: Revive Pet")
  check(ForeverGearboxCharDB.modules.ExtrasBuffReminder.petDead == true, "pet: its death is saved per character, for a /reload")
  -- An answer that can't be read changes nothing.
  local isDead = UnitIsDead
  pet = true; local secret = {}; SECRET[secret] = true; UnitIsDead = function() return secret end; look()
  check(#brRows() == 0 and br.db.petDead == true, "pet: can't tell whether it's dead: no reminder, and nothing forgotten")
  UnitIsDead = isDead; SECRET[secret] = nil; pet, dead = false, false
  -- Died unseen: Call Pet is refused, and the game's words say what to offer.
  PETTAME_DEAD, PETTAME_NOTDEAD = "Your pet is dead. Use Revive Pet", "Your pet is not dead"
  PETTAME_NOPETAVAILABLE = "You do not have a pet to summon"
  br.db.petDead = false; look(); rows = brRows()
  check(rows[1]._attr.spell == "Call Pet", "pet: not known dead: Call Pet")
  fire("UI_ERROR_MESSAGE", 1, "Not enough mana"); soon()
  check(brRows()[1]._attr.spell == "Call Pet", "pet: another error changes nothing")
  fire("UI_ERROR_MESSAGE", 1, PETTAME_DEAD); soon(); rows = brRows()
  check(#rows == 1 and rows[1]._attr.spell == "Revive Pet", "pet: Call Pet refused, it is dead: Revive Pet")
  fire("UI_ERROR_MESSAGE", 1, PETTAME_NOTDEAD); soon()
  check(brRows()[1]._attr.spell == "Call Pet", "pet: Revive Pet refused, it isn't dead: Call Pet")
  fire("UI_ERROR_MESSAGE", 1, PETTAME_NOPETAVAILABLE); soon()
  check(#brRows() == 0, "pet: none to call: no reminder")
  pet = true; look(); pet = false; look()
  check(#brRows() == 1, "pet: one tamed since: Call Pet again")

  -- Growl on autocast: off with a click in a dungeon group, back on with one outside.
  local savedGrowl = { inst = INSTANCE, auto = C_Spell.GetSpellAutoCast, bar = GetPetActionInfo, pet = br.db.pet }
  br.db.pet = "never"; pet, dead = true, false
  SPELLNAMES[2649], SPELLNAMES[14916] = "Growl", "Growl"
  local growl = false
  C_Spell.GetSpellAutoCast = function(name) if name == "Growl" and growl ~= nil then return true, growl end end
  GetPetActionInfo = function() end
  local function flip(on) growl = on; fire("PET_BAR_UPDATE"); soon() end
  INSTANCE, INGROUP = { false, "none", 0 }, false
  flip(false); check(#brRows() == 0, "growl: off outside, never on in a dungeon: nothing")
  flip(true); check(#brRows() == 0, "growl: on outside is right")
  INGROUP = true; fire("READY_CHECK", "Leader", 30); soon()
  local shown = false
  for _, r in ipairs(brRows()) do shown = shown or r.row.key == "growl" end
  check(not shown and br.db.growlBack == false, "growl: a ready check outside is no dungeon")
  fire("READY_CHECK_FINISHED"); soon(); INGROUP = false
  INSTANCE = { true, "party", 36 }; look(); check(#brRows() == 0, "growl: alone in a dungeon the pet may tank")
  INGROUP = true; look(); rows = brRows()
  check(#rows == 1 and rows[1].row.key == "growl" and rows[1]._attr.type == "macro"
    and rows[1]._attr.macrotext == "/petautocastoff Growl",
    "growl: on in a dungeon group: a click turns it off")
  flip(false); check(#brRows() == 0, "growl: off in the dungeon: gone")
  INSTANCE, INGROUP = { false, "none", 0 }, false; look(); rows = brRows()
  check(#rows == 1 and rows[1]._attr.macrotext == "/petautocaston Growl", "growl: outside again: a click turns it back on")
  pet = false; look(); check(#brRows() == 0, "growl: no pet out, nothing")
  pet = true; flip(true); flip(false)
  check(#brRows() == 0, "growl: turned back on, then off by hand outside: nothing")
  growl = nil; INSTANCE, INGROUP = { true, "raid", 409 }, true; look()
  check(#brRows() == 0, "growl: the game doesn't say: nothing")
  GetPetActionInfo = function(i) if i == 4 then return "Growl", 1, false, false, true, true, 14916 end end
  look(); check(#brRows() == 1, "growl: read from the pet bar, any rank")
  br.db.growl = false; look(); check(#brRows() == 0, "growl: can be turned off")
  br.db.growl, br.db.growlBack, br.db.pet = true, false, savedGrowl.pet
  INSTANCE, INGROUP, pet = savedGrowl.inst, saved.ingroup, false
  C_Spell.GetSpellAutoCast, GetPetActionInfo = savedGrowl.auto, savedGrowl.bar

  -- A Warlock's demon: one the bags have a Soul Shard for, none after Demonic Sacrifice.
  UnitClass = function(u) if u == nil or u == "player" then return "Warlock", "WARLOCK" end return saved.UnitClass(u) end
  disable(br); enable(br); br.db.class = "never"
  local lastDemon, playerAura, shards = br.db.lastDemon, C_UnitAuras.GetPlayerAuraBySpellID, BAGS[6265]
  SPELLNAMES[688], SPELLNAMES[697] = "Summon Imp", "Summon Voidwalker"; KNOWN[688], KNOWN[697] = true, true
  br.db.lastDemon = 697; BAGS[6265] = 1; look()
  check(brRows()[1]._attr.spell == "Summon Voidwalker", "demon: the last one, with a Soul Shard")
  BAGS[6265] = nil; look()
  check(brRows()[1]._attr.spell == "Summon Imp", "demon: no Soul Shard: the Imp, which needs none")
  C_UnitAuras.GetPlayerAuraBySpellID = function(id) if id == 18789 then return {} end end; look()
  check(#brRows() == 0, "demon: sacrificed for its buff: no reminder")
  BAGS[6265] = 1; look()
  check(#brRows() == 0, "demon: nor of another demon with a Soul Shard, which would end the buff")
  -- With Demonic Pact another demon may come, never the sacrificed one (that would end the buff).
  local pactKnown, wrong = KNOWN[425464], {}
  SPELLNAMES[712], SPELLNAMES[713], SPELLNAMES[691] = "Summon Succubus", "Summon Incubus", "Summon Felhunter"
  local demons, buff = { 688, 697, 712, 713, 691 }, nil
  for _, id in ipairs(demons) do KNOWN[id] = true end
  KNOWN[425464], BAGS[6265] = true, 1
  C_UnitAuras.GetPlayerAuraBySpellID = function(id) if id == buff then return {} end end
  for aura, gone in pairs({ [18789] = { [688] = true }, [18792] = { [697] = true }, [18791] = { [712] = true, [713] = true }, [18790] = { [691] = true } }) do
    buff = aura
    for _, last in ipairs(demons) do
      br.db.lastDemon = last; look()
      local spell = brRows()[1] and brRows()[1]._attr.spell
      local want = SPELLNAMES[not gone[last] and last or gone[688] and 697 or 688]
      if spell ~= want then wrong[#wrong + 1] = aura .. "/" .. last .. "=" .. tostring(spell) end
    end
  end
  check(#wrong == 0, "demon: with Demonic Pact the last one, or another when that was sacrificed " .. table.concat(wrong, ","))
  BAGS[6265], buff = nil, 18789; look()
  check(#brRows() == 0, "demon: the Imp sacrificed and no Soul Shard: nothing to summon")
  buff = 18792; look()
  check(brRows()[1] and brRows()[1]._attr.spell == "Summon Imp", "demon: the Voidwalker sacrificed and no Soul Shard: the Imp")
  KNOWN[425464] = pactKnown
  for _, id in ipairs(demons) do KNOWN[id] = nil end
  C_UnitAuras.GetPlayerAuraBySpellID, br.db.lastDemon, BAGS[6265] = playerAura, lastDemon, shards
  KNOWN[688], KNOWN[697] = nil, nil
  UnitClass = saved.UnitClass; disable(br); enable(br); br.db.class = "always"

  -- On a taxi nothing can be clicked: gone at takeoff, back on landing.
  local taxi = UnitOnTaxi
  look(); check(#brRows() == 1, "taxi: a reminder before takeoff")
  UnitOnTaxi = function() return true end; fire("PLAYER_CONTROL_LOST"); soon()
  check(#brRows() == 0, "taxi: gone at takeoff")
  UnitOnTaxi = taxi; fire("PLAYER_CONTROL_GAINED"); soon(); check(#brRows() == 1, "taxi: back on landing")
  br.db.pet = "never"; look()
  UnitExists, UnitIsDead = saved.UnitExists, saved.UnitIsDead

  -- A Priest in a party: Fortitude for those who lack it, alive and in range, on the first of them.
  UnitClass = function(u) if u == nil or u == "player" then return "Priest", "PRIEST" end return saved.UnitClass(u) end
  disable(br); enable(br); runTimers(); br.db.weapons, br.db.food, br.db.class = "never", "never", "never"
  SPELLNAMES[1243], SPELLNAMES[21562] = "Power Word: Fortitude", "Prayer of Fortitude"; KNOWN[1243] = true
  INGROUP = true
  local auras = { party1 = {}, party2 = { { name = "Prayer of Fortitude", sourceUnit = "party3" } }, party3 = {} }
  local far = { party3 = true }
  UnitExists = function(u) if auras[u] then return true end return saved.UnitExists(u) end
  UnitIsVisible = function() return true end
  C_Spell.IsSpellInRange = function(_, u) return not far[u] end
  C_UnitAuras.GetAuraDataByIndex = function(u, i) return (auras[u] or AURAS)[i] end
  br.db.group = "always"; look(); rows = brRows()
  check(#rows == 1 and rows[1].row.key == "groupFortitude" and rows[1]._attr.unit == "party1"
    and rows[1]._attr.spell == "Power Word: Fortitude" and rows[1].face.left._text == "",
    "group buffs: Fortitude on the one who lacks it; Prayer of Fortitude counts, out of range doesn't")
  far.party3 = nil; soon(5.2); rows = brRows()
  check(#rows == 1 and rows[1].face.left._text == 2,
    "group buffs: one coming into range is seen within 5 s, with no event; how many lack it, in the corner")
  auras.party1[1] = { name = "Power Word: Fortitude", sourceUnit = "party2" }
  auras.party3[1] = { name = "Power Word: Fortitude", sourceUnit = "player" }
  look(); check(#brRows() == 0, "group buffs: everyone has it, nothing")
  do -- Divine Spirit: only for those with mana; a power that can't be read counts as none
    local powerType, secret = UnitPowerType, {}
    SECRET[secret] = true; SPELLNAMES[14752] = "Divine Spirit"; KNOWN[14752] = true
    UnitPowerType = function(u) return ({ party1 = 1, party2 = 0, party3 = secret })[u] end
    look(); rows = brRows()
    check(#rows == 1 and rows[1].row.key == "groupSpirit" and rows[1]._attr.unit == "party2" and rows[1].row.count == 1,
      "group buffs: Divine Spirit only for those who use mana")
    UnitPowerType, SECRET[secret], KNOWN[14752] = powerType, nil, nil
  end
  do -- a member whose auras can't be read isn't said to lack anything
    local get = C_UnitAuras.GetAuraDataByIndex
    C_UnitAuras.GetAuraDataByIndex = function(u, i) if auras[u] then error("no access") end return get(u, i) end
    look(); check(#brRows() == 0, "group buffs: auras that can't be read: no reminder")
    C_UnitAuras.GetAuraDataByIndex = get
  end
  br.db.group = "never"; look(); check(#brRows() == 0, "group buffs: can be left out")

  -- A ready check: everything missing shows and pulses, dismissed and Dungeons-only ones too.
  auras.party1 = {}; br.db.group = "instance"; look(); check(#brRows() == 0, "ready check: none before it")
  fire("READY_CHECK", "Leader", 30); soon(); rows = brRows()
  check(#rows == 1 and rows[1].row.pulse == true, "ready check: a Dungeons-only reminder shows, pulsing")
  now = now + 31; soon(); check(#brRows() == 0, "ready check: gone once it ends")
  fire("READY_CHECK", "Leader", 30); fire("READY_CHECK_FINISHED"); soon()
  check(#brRows() == 0, "ready check: gone when it finishes early")

  br.db.group, br.db.class = "never", "always"
  UnitClass, UnitExists, UnitIsVisible, C_Spell.IsSpellInRange = saved.UnitClass, saved.UnitExists, saved.UnitIsVisible, saved.range
  C_UnitAuras.GetAuraDataByIndex, INGROUP = saved.aura, saved.ingroup
  br.db.weapons, br.db.food = saved.weapons, saved.food; AURAS = {}
  disable(br); enable(br); runTimers()
end


-- Leveling: experience food and the Cozy Sleeping Bag.
do
  local saved = { level = UnitLevel, aura = C_UnitAuras.GetPlayerAuraBySpellID, cd = C_Item.GetItemCooldown,
    weapons = br.db.weapons, class = br.db.class, food = br.db.food }
  local level, xpAura, bagCD = 30, nil, { 0, 0, true }
  UnitLevel = function(u) if u == "player" then return level end return saved.level(u) end
  C_UnitAuras.GetPlayerAuraBySpellID = function(id) if id == xpAura then return { spellId = id } end end
  C_Item.GetItemCooldown = function(id) if id == 211527 then return bagCD[1], bagCD[2], bagCD[3] end return 0, 0, true end
  br.db.weapons, br.db.class, br.db.food = "never", "never", "instance"
  INSTANCE = { false, "none", 0 }; AURAS = {}
  SPELLNAMES[429959] = "Well-Rested"
  local function keys() local t = {} for _, r in ipairs(brRows()) do t[#t + 1] = r.row.key end return table.concat(t, ",") end
  brRefresh()
  check(keys() == "", "leveling: outdoors with no experience food or bag, nothing (Well Fed is for dungeons)")
  BAGS[2680] = 4; brRefresh(); local rows = brRows()
  check(rows[1] and rows[1].row.last == true, "leveling: food comes last for the key")
  check(keys() == "food" and rows[1].row.item == 2680 and rows[1]._attr.type == "item" and rows[1]._attr["target-slot"] == nil,
    "leveling: carrying experience food, it shows outdoors too; a click eats it")
  do -- the food in the bags is looked up again only when the bags change
    local asked, count = 0, C_Item.GetItemCount
    C_Item.GetItemCount = function(...) asked = asked + 1; return count(...) end
    fire("PLAYER_TARGET_CHANGED"); runTimers()
    local quiet = asked
    brRefresh()
    C_Item.GetItemCount = count
    check(quiet < 5 and asked > 50 and keys() == "food", "leveling: experience food counted again only after the bags change (" .. quiet .. ", then " .. asked .. ")")
  end
  AURAS = { { name = "Well Fed", sourceUnit = "player" } }; brRefresh(); rows = brRows()
  check(keys() == "food" and rows[1].row.title == ns.L.BUFFREM_NO_XP, "leveling: Well Fed without the experience bonus still shows")
  xpAura = 1248420; brRefresh()
  check(keys() == "", "leveling: Well Fed from experience food is fine")
  xpAura = nil; br.db.xpFood = false; brRefresh()
  check(keys() == "", "leveling: Experience Food off, plain Well Fed is fine")
  br.db.xpFood = true
  level = 60; brRefresh()
  check(keys() == "", "leveling: at the level cap, plain Well Fed is fine")
  level = 30; AURAS = { { name = "Well Fed", sourceUnit = "player" } }; xpAura = 1248420
  BAGS[211527] = 1; brRefresh(); rows = brRows()
  check(rows[1] and rows[1].row.clickOnly == true, "leveling: the sleeping bag is left to a click, not the key")
  check(keys() == "sleep" and rows[1].row.item == 211527 and rows[1].row.hint == ns.L.BUFFREM_SLEEP_HINT,
    "sleeping bag: no Well-Rested, the bag ready: a click unrolls it, the tooltip says to rest inside")
  local start = now
  AURAS[2] = { name = "Well-Rested", sourceUnit = "player", expirationTime = now + 3600, duration = 7200 }
  fire("UNIT_AURA", "player"); runUntil(start + 3600 - 3 * 60 - 1); local early = keys()
  runUntil(start + 3600 - 3 * 60 + 1); rows = brRows()
  check(early == "" and keys() == "sleep" and rows[1].row.left == 3,
    "sleeping bag: Well-Rested with an hour left is fine until Running Out before its end, then it shows with its minutes")
  -- Its minutes count down by themselves: no event says that another one is over.
  local ends, wrong = AURAS[2].expirationTime, nil
  for _, left in ipairs({ 130, 119, 70, 59, 47 }) do
    runUntil(ends - left); rows = brRows()
    if rows[1].row.left ~= math.ceil(left / 60) then wrong = wrong or (left .. " s left shows " .. tostring(rows[1].row.left) .. "m") end
  end
  check(not wrong, "sleeping bag: its minutes keep counting down (" .. tostring(wrong) .. ")")
  bagCD = { GetTime() - 60, 3600, true }; brRefresh()
  check(keys() == "", "sleeping bag: not while the bag is cooling down")
  bagCD = { 0, 0, true }; INSTANCE = { true, "party", 36 }; br.db.food = "never"; brRefresh()
  check(keys() == "", "sleeping bag: not in a dungeon")
  INSTANCE = { false, "none", 0 }; br.db.sleepingBag = false; brRefresh()
  check(keys() == "", "sleeping bag: can be turned off")
  br.db.sleepingBag = true; BAGS[211527] = nil; BAGS[2680] = nil; AURAS = {}
  UnitLevel, C_UnitAuras.GetPlayerAuraBySpellID, C_Item.GetItemCooldown = saved.level, saved.aura, saved.cd
  br.db.weapons, br.db.class, br.db.food = saved.weapons, saved.class, saved.food
  brRefresh()
end
-- Camp Benefits: your own camp step by step, only when the next step can be taken.
do
  local saved = { cd = C_Item.GetItemCooldown, usable = C_Item.IsUsableItem, power = UnitPowerMax, resting = IsResting,
    weapons = br.db.weapons, class = br.db.class, food = br.db.food, xp = br.db.xpFood, inst = INSTANCE }
  local cds, resting, mana = {}, false, 0
  C_Item.GetItemCooldown = function(id) local c = cds[id]; if c then return c[1], c[2], true end return 0, 0, true end
  IsResting = function() return resting end
  UnitPowerMax = function() return mana end
  br.db.weapons, br.db.class, br.db.food, br.db.xpFood = "never", "never", "never", false
  INSTANCE, AURAS = { false, "none", 0 }, {}
  SPELLNAMES[1229741], SPELLNAMES[1229739], SPELLNAMES[1283391] = "Camp Benefits", "Welcoming Campfire", "Campfire Nearby"
  -- Only what is due now: runTimers would run the clock on past the object's 15 minutes.
  local function look()
    fire("BAG_UPDATE_DELAYED")
    local stop = now + 0.3
    for _ = 1, 100 do
      table.sort(timers, function(a, b) return a.t < b.t end)
      local x = timers[1]
      if not x or x.t > stop then break end
      table.remove(timers, 1); now = math.max(now, x.t); if not x.cancelled then x.fn() end
    end
  end
  local function only() look(); local r = brRows(); return #r == 1 and r[1] or nil, #r end
  local function none() look(); return #brRows() == 0 end
  check(none(), "camp: nothing carried, nothing")
  BAGS[279981] = 2; check(none(), "camp: a kit without an object gives nothing: no reminder")
  BAGS[279978] = 1; check(none(), "camp: a tent gives no stats")
  BAGS[279956] = 1; check(none(), "camp: a Mana Well is no use without mana")
  mana = 1000; local row = only()
  check(row and row.row.item == 279981, "camp: with mana it is")
  mana, BAGS[279956] = 0, nil
  BAGS[279979] = 1; row = only()
  check(row and row.row.clickOnly == true, "camp: left to a click, not the key")
  check(row and row.row.key == "camp" and row._attr.type == "item" and row._attr.item == "item:279981",
    "camp: kit and chair carried: the campfire first")
  resting = true; check(none(), "camp: not in an inn or city"); resting = false
  INSTANCE = { true, "party", 36 }; check(none(), "camp: not in a dungeon"); INSTANCE = { false, "none", 0 }
  cds[279979] = { now - 60, 3600 }; check(none(), "camp: not while the object cools down"); cds[279979] = nil
  cds[279981] = { now - 60, 300 }; check(none(), "camp: nor while the kit does")
  AURAS = { { name = "Campfire Nearby", sourceUnit = "player" } }; row = only()
  check(row and row._attr.item == "item:279979", "camp: by a fire, the object, whatever the kit's cooldown")
  C_Item.IsUsableItem = function(id) return id ~= 279979 end
  check(none(), "camp: an object you can't use isn't offered"); C_Item.IsUsableItem = saved.usable
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1307229); BAGS[279979] = nil; row = only()
  check(row and row._attr.type == "macro" and row._attr.macrotext == "/sit", "camp: the object placed: sit down")
  AURAS[2] = { name = "Welcoming Campfire", sourceUnit = "player", expirationTime = now + 60, duration = 60 }
  check(none(), "camp: sitting by the fire: gone")
  AURAS[2] = { name = "Camp Benefits", sourceUnit = "player", expirationTime = now + 3600, duration = 3600 }
  check(none(), "camp: Camp Benefits on")
  AURAS[2].expirationTime = now + 100; row = only()
  check(row and row.row.left == 2 and row.face.left._text == "2m", "camp: running out, with its minutes")
  AURAS[2] = nil; now = now + 16 * 60
  check(none(), "camp: a fire nearby and no object of yours: nothing")
  BAGS[279979], AURAS, cds = 1, {}, {}; br.db.camp = false
  check(none(), "camp: can be turned off")
  br.db.camp = true; AURAS = {}; BAGS[279979], BAGS[279978], BAGS[279981] = nil, nil, nil
  C_Item.GetItemCooldown, UnitPowerMax, IsResting, INSTANCE = saved.cd, saved.power, saved.resting, saved.inst
  br.db.weapons, br.db.class, br.db.food, br.db.xpFood = saved.weapons, saved.class, saved.food, saved.xp
  brRefresh()
end
-- A Warlock's stones: made while there is a Soul Shard; a Soulstone that is ready goes on someone.
do
  local saved = { class = UnitClass, cd = C_Item.GetItemCooldown, weapons = br.db.weapons, buffs = br.db.class, food = br.db.food,
    xp = br.db.xpFood, camp = br.db.camp, main = br.db.lastMain, inst = INSTANCE, buff = WEAPONBUFF[16], group = INGROUP }
  local bags = {}; for _, id in ipairs({ 2862, 2871, 3239, 20744 }) do bags[id], BAGS[id] = BAGS[id], nil end
  local cd
  C_Item.GetItemCooldown = function(id) if cd and id == 5232 and now < cd[1] + cd[2] then return cd[1], cd[2], true end return 0, 0, true end
  UnitClass = function(u) if u == nil or u == "player" then return "Warlock", "WARLOCK" end return saved.class(u) end
  local NAMES = { [6201] = "Create Healthstone", [6202] = "Create Healthstone", [693] = "Create Soulstone",
    [2362] = "Create Spellstone", [6366] = "Create Firestone" }
  for id, name in pairs(NAMES) do SPELLNAMES[id], KNOWN[id] = name, true end
  br.db.weapons, br.db.class, br.db.food, br.db.xpFood, br.db.camp = "never", "never", "never", false, false
  INSTANCE, INGROUP, AURAS, WEAPONBUFF[16] = { false, "none", 0 }, true, {}, nil
  disable(br); enable(br)
  local function look()
    fire("BAG_UPDATE_DELAYED")
    local stop = now + 0.3
    for _ = 1, 100 do
      table.sort(timers, function(a, b) return a.t < b.t end)
      local x = timers[1]
      if not x or x.t > stop then break end
      table.remove(timers, 1); now = math.max(now, x.t); if not x.cancelled then x.fn() end
    end
    local r, k = brRows(), {}
    for i, b in ipairs(r) do k[i] = b.row.key end
    return table.concat(k, ","), r
  end
  check(option(br, "stones") ~= nil and option(br, "stones").shown() and br.db.stones == "group", "stones: a setting for Warlocks, in a group by default")
  check(look() == "", "stones: no Soul Shard, nothing")
  BAGS[6265] = 2
  local keys, r = look()
  check(not r[1].row.clickOnly and not r[2].row.clickOnly, "stones: making one is for the key too")
  check(keys == "healthstone,soulstone" and r[1]._attr.type == "spell" and r[1]._attr.spell == "Create Healthstone"
    and r[1].row.spell == 6202 and r[2]._attr.spell == "Create Soulstone", "stones: a shard, neither stone carried: make both, the best rank known")
  INGROUP = false; check(look() == "", "stones: not alone by default")
  br.db.stones = "always"; check(look() == "healthstone,soulstone", "stones: alone too when set to Always"); br.db.stones = "group"; INGROUP = true
  BAGS[19007] = 1; check(look() == "soulstone", "stones: any Healthstone counts, a better one from a talent too")
  BAGS[5232], BAGS[6265] = 1, nil; keys, r = look()
  check(r[1].row.clickOnly == true, "stones: using a Soulstone is left to a click, not the key")
  check(keys == "soulstone" and r[1]._attr.type == "macro" and r[1]._attr.macrotext == "/use [@target,raid,nodead][@player] item:5232"
    and r[1].row.item == 5232, "stones: a ready Soulstone goes on the group member you target, else on you")
  cd = { now, 1800 }; check(look() == "", "stones: not while the Soulstone cools down")
  local start = now; runUntil(start + 1795); local early = #brRows(); runUntil(start + 1801)
  check(early == 0 and #brRows() == 1, "stones: back once the cooldown is over, with no event")
  BAGS[5232], BAGS[6265] = nil, 1; cd = { now, 1800 }
  check(look() == "", "stones: used, and no new one is asked for while it cools down"); cd = { now, 1800 }
  -- The weapon stone.
  br.db.weapons = "always"; keys, r = look()
  check(keys == "weapon16" and r[1]._attr.spell == "Create Spellstone" and r[1].row.hint == ns.L.BUFFREM_STONE_WEAPON,
    "stones: a bare weapon: make a Spellstone")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 6366); keys, r = look()
  check(r[1]._attr.spell == "Create Firestone", "stones: the kind made last comes first")
  br.db.stones = "never"; check(look() == "", "stones: Never makes none for the weapon either")
  BAGS[1254] = 1; keys, r = look()
  check(keys == "weapon16" and r[1]._attr.type == "item" and r[1]._attr.item == "item:1254" and r[1]._attr["target-slot"] == 16,
    "stones: one carried goes on the main hand")
  WEAPONS[17] = 2491; keys = look(); WEAPONS[17] = nil
  check(keys == "weapon16", "stones: and never on the off hand")
  WEAPONBUFF[16] = 90 * 60 * 1000; check(look() == "", "stones: nothing once it is on"); WEAPONBUFF[16] = saved.buff
  for id in pairs(NAMES) do KNOWN[id] = nil end
  BAGS[1254], BAGS[19007], BAGS[6265] = nil, nil, nil
  for id, n in pairs(bags) do BAGS[id] = n end
  UnitClass, C_Item.GetItemCooldown, INSTANCE, INGROUP = saved.class, saved.cd, saved.inst, saved.group
  br.db.weapons, br.db.class, br.db.food, br.db.xpFood, br.db.camp = saved.weapons, saved.buffs, saved.food, saved.xp, saved.camp
  br.db.stones, br.db.lastStone, br.db.lastMain = "group", 0, saved.main
  disable(br); enable(br); brRefresh()
end
-- Auras hidden from addons (C_Secrets.ShouldAurasBeSecret): not read at all, nothing shown.
do
  local read, getAura, secrets = 0, C_UnitAuras.GetAuraDataByIndex, C_Secrets
  C_UnitAuras.GetAuraDataByIndex = function(...) read = read + 1; return getAura(...) end
  C_Secrets = { ShouldAurasBeSecret = function() return true end }
  brRefresh()
  local shown = 0; for _, r in ipairs(brRows()) do if r._shown then shown = shown + 1 end end
  check(read == 0 and shown == 0, "buff reminder: no aura reads and no rows while the game hides auras (" .. read .. " reads)")
  C_Secrets = secrets; C_UnitAuras.GetAuraDataByIndex = getAura
  brRefresh()
end
