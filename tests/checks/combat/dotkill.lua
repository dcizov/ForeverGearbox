-- DoT Kill Prediction: damage over time read from descriptions by the numbers, the damage left
-- shaded on the target's health bar and compared with its (secret) health, the ratio learned.
local dk = GB.modules.GearboxDotKill
local DK = ns.Test.DotKill
check(dk and dk.category == "combat" and dk.enabled and dk.perCharacter.ratios, "dotkill: registered, on, ratios per character")
local pressed, why = pcall(dk.actions[1].fn)
check(pressed, "dotkill: the Test button on its page runs" .. (pressed and "" or (": " .. tostring(why))))

-- Descriptions, as the client renders them.
local P = DK.Parse
check(P("Corrupts the target, causing 40 Shadow damage over 12 sec.", 12) == 40, "dotkill: Corruption's damage")
local dot, direct = P("Burns the enemy for 11 Fire damage and then an additional 20 Fire damage over 15 sec.", 15)
check(dot == 20 and direct == 11, "dotkill: Immolate's damage over time and initial hit")
check(P("The enemy target is swarmed by insects, decreasing their chance to hit with attacks by 2% and causing 66 Nature damage over 12 sec.", 12) == 66
  and select(2, P("... by 2% and causing 66 Nature damage over 12 sec.", 12)) == 0, "dotkill: percentages aren't damage")
check(P("Transfers 15 health from the target to the caster every 3 sec.  Lasts 30 sec.", 30, 18265) == 150, "dotkill: Siphon Life by its ticks")
check(P("Verursacht 1.020 Schattenschaden über 18 Sek.", 18) == 1020, "dotkill: another language, by the numbers")
check(P("Strikes at an enemy.", 10) == nil and P(nil, 10) == nil, "dotkill: no damage, nothing")

-- A target with Corruption (40 over 12 s), 6 s left, and Immolate (20 over 15 s), 15 s left.
local DESC = { [172] = "Corrupts the target, causing 40 Shadow damage over 12 sec.",
  [348] = "Burns the enemy for 11 Fire damage and then an additional 20 Fire damage over 15 sec." }
SPELLNAMES[172], SPELLNAMES[348] = "Corruption", "Immolate"
local oldDesc, oldAuras = C_Spell.GetSpellDescription, C_UnitAuras.GetUnitAuras
C_Spell.GetSpellDescription = function(id) return DESC[id] end
local TAURAS = {}
C_UnitAuras.GetUnitAuras = function(unit) if unit == "target" then return TAURAS end return {} end
local healthBar = mock(); healthBar._shown = true; healthBar._level = 4
healthBar:GetStatusBarTexture()._atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Status"
TargetFrame = mock(); TargetFrame._shown = true
local targetMask = mock(); targetMask._atlas = "Health-Mask"
TargetFrame.TargetFrameContent = { TargetFrameContentMain = { HealthBarsContainer = { HealthBar = healthBar, HealthBarMask = targetMask } } }
local oldHealth, oldAttack = UnitHealth, UnitCanAttack
local HEALTH = 50
function UnitHealth() return HEALTH end
function UnitCanAttack() return true end
local oldGUID = UnitGUID
function UnitGUID(u) if u == "target" then return "Creature-1" end return oldGUID(u) end

TAURAS[1] = { spellId = 172, auraInstanceID = 11, duration = 12, expirationTime = now + 6 }
TAURAS[2] = { spellId = 348, auraInstanceID = 12, duration = 15, expirationTime = now + 15 }
fire("PLAYER_TARGET_CHANGED")
check(math.abs(DK.Left() - 40) < 1e-6, "dotkill: half of Corruption and all of Immolate's ticks left (" .. DK.Left() .. ")")
local d = DK.Displays.frame
check(d and d.holder._shown and d.shade._max == 50 and math.abs(d.shade._value - 40) < 1e-6 and d.skullBar._max == 50,
  "dotkill: shaded on the target frame against its health")
local secret = {}; SECRET[secret] = true
HEALTH = secret; fire("UNIT_HEALTH", "target")
check(d.shade._max == secret and d.holder._shown, "dotkill: secret health only handed to the bars")
HEALTH = 30

-- Corruption ends early (the mob was dispelled, or died): its share that ran counts.
local start = now
now = now + 3; table.remove(TAURAS, 1); fire("UNIT_AURA", "target")
check(math.abs(DK.Left() - 20 * 12 / 15) < 1e-6, "dotkill: a gone aura stops counting")
now = now + 12; TAURAS = {}; fire("UNIT_AURA", "target")
check(not d.holder._shown, "dotkill: nothing left, nothing shown")

-- After the fight the meter says 60 for Corruption (estimated 40 x 9/12 = 30): ratio 2.
Enum.DamageMeterSessionType = { Current = 1 }; Enum.DamageMeterType = { DamageDone = 0 }
local oldMeter = C_DamageMeter.GetCombatSessionSourceFromType
C_DamageMeter.GetCombatSessionSourceFromType = function()
  return { combatSpells = { { spellID = 172, totalAmount = 60 }, { spellID = 348, totalAmount = 31 } } }
end
fire("PLAYER_REGEN_ENABLED")
check(dk.db.ratios.Corruption and math.abs(dk.db.ratios.Corruption.ratio - 2) < 1e-6, "dotkill: the meter teaches Corruption's ratio")
check(dk.db.ratios.Immolate and math.abs(dk.db.ratios.Immolate.ratio - 1) < 1e-6, "dotkill: Immolate's (ticks and hit, 31)")

-- With the ratio: 40 x 2 > 50 health -> the bar is full, the skull shows.
TAURAS = { { spellId = 172, auraInstanceID = 21, duration = 12, expirationTime = now + 12 } }
HEALTH = 50; fire("UNIT_AURA", "target")
check(math.abs(d.skullBar._value - 80) < 1e-6 and d.skullBar._value >= d.skullBar._max, "dotkill: learned ratio used; enough to kill")
-- A target switch with the DoT still running keeps that spell out of the fight's learning.
function UnitGUID(u) if u == "target" then return "Creature-2" end return oldGUID(u) end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
check(not d.holder._shown, "dotkill: a new target without DoTs shows nothing")
fire("PLAYER_REGEN_ENABLED")
check(dk.db.ratios.Corruption.weight == 1, "dotkill: a DoT lost from sight teaches nothing")

-- Auras restricted (reading would raise): nothing read, a cast is timed from the duration seen before.
local oldSecrets = C_Secrets
C_Secrets = { ShouldAurasBeSecret = function() return true end }
C_UnitAuras.GetUnitAuras = function() error("RequiresUnitAuraAccess") end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
dk.db.durations = {} -- nothing seen before: the game's tables give 12 s
check(ns.DotDurations and ns.DotDurations[172] == 12 and ns.DotDurations[348] == 15, "dotkill: durations from the game's tables")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c1", 172)
check(math.abs(DK.Left() - 40 * 2) < 1e-6 and d.holder._shown, "dotkill: auras restricted: timed from the cast, no aura read")
now = now + 3; fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32) -- its first tick
now = now + 3; fire("UNIT_AURA", "target")
check(math.abs(DK.Left() - 40) < 1e-6, "dotkill: counts down without reading the aura")
-- A cast at another mob (a [@focus] or mouseover macro) doesn't count on the target.
local oldName = UnitName
function UnitName(u) if u == "target" then return "Rotting Dead" end return oldName(u) end
fire("UNIT_SPELLCAST_SENT", "player", "Ravaged Corpse", "c2", 348)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c2", 348)
check(math.abs(DK.Left() - 40) < 1e-6, "dotkill: a cast sent to another mob isn't counted on the target")
fire("UNIT_SPELLCAST_SENT", "player", "Rotting Dead", "c3", 348)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c3", 348)
check(math.abs(DK.Left() - 60) < 1e-6, "dotkill: one sent to the target is")
UnitName = oldName
check(d.shade._level == healthBar._level and d.holder._level == healthBar._level,
  "dotkill: the tint at the health bar's own level, under its border and name")
check(d.shade._reverse == true and d.shade._sbt == "Interface\\Buttons\\WHITE8X8", "dotkill: that health marked")
do
  local start, finish, top, bottom = unpack(d.outline)
  local px = 768 / 1440 -- a physical pixel; the bar's unit is two here
  check(math.abs(start._w - 4 * px) < 1e-6 and math.abs(finish._w - 2 * px) < 1e-6 and top._h == finish._w and bottom._h == finish._w,
    "dotkill: a thin outline in whole pixels, thicker where the damage starts")
  local tint, solid = d.shade:GetStatusBarTexture(), d.stripes._vertex[4] == 1
  for i, side in ipairs(d.outline) do
    solid = solid and side._solid[1] == 1 and side._solid[2] == 1 and side._solid[3] == 1 and side._solid[4] == 1
      and side._point[2] == tint and side._point[1] == side._point[3]
      and side._point[1] == ({ "BOTTOMLEFT", "BOTTOMRIGHT", "TOPRIGHT", "BOTTOMRIGHT" })[i] and side._mask == d.mask
  end
  check(solid, "dotkill: stripes and outline solid white, the outline on all four sides, in the target frame's shape")
end
-- All of it is cut to the bar's shape: on the target frame by Blizzard's own mask, which small mobs change.
check(d.shade:GetStatusBarTexture()._mask == d.mask and d.stripes._mask == d.mask,
  "dotkill: stripes and gaps cut to the bar's shape")
check(d.mask._atlas == "Health-Mask" and d.mask._allPoints == targetMask, "dotkill: the target frame's own shape")
targetMask._atlas = "MinusMob-Mask"; fire("UNIT_AURA", "target")
check(d.mask._atlas == "MinusMob-Mask", "dotkill: and a small mob's")
check(d.stripes._horizTile and d.stripes._vertTile and d.stripes._wrap == "REPEAT" and d.stripes._allPoints == d.bar
  and d.stripeFrame._clips and d.stripeFrame._allPoints == d.shade:GetStatusBarTexture() and d.stripeFrame._level > d.shade._level,
  "dotkill: stripes laid over the whole bar, cut to the health the DoTs will take")
for _, texture in ipairs({ d.stripes._texture, d.mask._texture }) do
  local file = io.open((texture:gsub("Interface\\AddOns\\ForeverGearbox\\", ""):gsub("\\", "/")) .. ".tga", "rb")
  check(file, "dotkill: the texture is in the addon: " .. texture)
  if file then file:close() end
end
-- On every threat color of both palettes the stripes stand out from their gaps, and the gaps still look like
-- that threat color, not another: CIE Lab distance.
do
  local function lab(c)
    local l = {}
    for i = 1, 3 do l[i] = c[i] <= 0.04045 and c[i] / 12.92 or ((c[i] + 0.055) / 1.055) ^ 2.4 end
    local function f(t) return t > 0.008856 and t ^ (1 / 3) or 7.787 * t + 16 / 116 end
    local x = f((0.4124 * l[1] + 0.3576 * l[2] + 0.1805 * l[3]) / 0.9505)
    local y = f(0.2126 * l[1] + 0.7152 * l[2] + 0.0722 * l[3])
    local z = f((0.0193 * l[1] + 0.1192 * l[2] + 0.9505 * l[3]) / 1.089)
    return { 116 * y - 16, 500 * (x - y), 200 * (y - z) }
  end
  local function apart(a, b)
    a, b = lab(a), lab(b)
    return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
  end
  local threat, gap, stripe, colors = ns.Module("ExtrasThreatPlates"), d.shade._sbColor, d.stripes._vertex, {}
  local palette, own = threat.db.palette, threat.db.colors
  threat.db.colors = {}
  for _, name in ipairs({ "blue", "traffic" }) do
    threat.db.palette = name
    for _, state in ipairs({ "tankSecure", "tankInsecure", "tankPulling", "tankOfftank", "tankNoaggro", "dpsAggro",
      "dpsHigh", "dpsNoaggro", "tapped" }) do
      colors[#colors + 1] = { ns.Test.ThreatPlates.Color(state) }
    end
  end
  threat.db.palette, threat.db.colors = palette, own
  local empty = { 0.05, 0.04, 0.11 } -- a bar's missing health at night, read off a screenshot
  local closest, seen, told = math.huge, math.huge, true
  for _, bar in ipairs(colors) do
    local between, on = {}, {}
    for i = 1, 3 do
      between[i] = gap[4] * gap[i] + (1 - gap[4]) * bar[i]
      on[i] = stripe[4] * stripe[i] + (1 - stripe[4]) * between[i]
    end
    closest, seen = math.min(closest, apart(on, between)), math.min(seen, apart(on, empty))
    for _, other in ipairs(colors) do told = told and apart(between, bar) <= apart(between, other) end
  end
  check(#colors == 18 and closest > 25, "dotkill: the stripes stand out on every threat color (" .. math.floor(closest) .. ")")
  check(seen > 85, "dotkill: and beside the bar's dark, empty end (" .. math.floor(seen) .. ")")
  check(told, "dotkill: and leave it readable")
end
-- On a nameplate: at the bar's level whatever the game does to it, below the name and border.
do
  local oldPlate = C_NamePlate.GetNamePlateForUnit
  local plateBar, other = mock(), mock(); plateBar._shown, other._shown, plateBar._level = true, true, 9
  local plateName, on = mock(), plateBar
  plateName._shown, plateName._text, plateName._effectiveScale = true, "Rotting Dead", 1.5
  local percent = mock(); percent._shown, percent._text = true, "80%"
  for _, b in ipairs({ plateBar, other }) do b.Text, b.LeftText, b.RightText = false, percent, false end
  C_NamePlate.GetNamePlateForUnit = function(u) if u == "target" and on then return { UnitFrame = { healthBar = on, name = plateName } } end end
  fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
  local p = DK.Displays.plate
  check(p and p.holder._shown and p.shade._parent == p.holder and p.shade._level == 9 and p.stripeFrame._level == 10,
    "dotkill: a nameplate's tint at its bar's level")
  plateBar._level = 4; fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  check(p.shade._level == 4 and p.stripeFrame._level == 5 and p.window._strata == "HIGH",
    "dotkill: the game restacks the plate: the tint goes along, the skull stays on top")
  local tint = p.shade:GetStatusBarTexture()
  local function insetPixels() return p.shade._point[5] * 1440 / 768, p.shade._point[4] == -p.shade._point[5] end
  local pixels, even = insetPixels()
  check(p.shade._point[2] == plateBar:GetStatusBarTexture() and math.abs(pixels - 4) < 1e-6 and even,
    "dotkill: a nameplate's tint keeps inside the border, by whole pixels")
  check(p.mask._texture:find("DotShape", 1, true) and not p.mask._atlas and p.mask._point[2] == plateBar
    and math.abs(p.mask._point[5] * 2 - p.shade._point[5]) < 1e-6, "dotkill: a nameplate's shape laid over its whole bar, a unit inside")
  -- Two units in from the edges, the outline's corners lie in the bar's corners, cut with a radius of 5.
  check(math.sqrt(2 * (5 - p.shade._point[5] * 1440 / 768 / 2) ^ 2) < 5, "dotkill: the outline's corners stay in the bar's cut corners")
  local masked = false
  for _, side in ipairs(p.outline) do masked = masked or side._mask ~= nil end
  check(#p.outline == 4 and not masked, "dotkill: a nameplate's outline isn't faded by our mask")
  plateBar._effectiveScale = 0.3; fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  check(math.abs(insetPixels() - 2) < 1e-6 and math.abs(p.outline[2]._w * 1440 / 768 - 1) < 1e-6, "dotkill: by two pixels, outlined by one, at least on a small plate")
  plateBar._effectiveScale = nil
  check(d.shade._point[4] == 0 and d.shade._point[5] == 0, "dotkill: the target frame's tint covers its whole fill")
  -- The tint lies over the name: it's drawn again above the tint, and only there.
  local copy = p.texts[1]
  check(copy and copy._shown and copy._text == "Rotting Dead" and copy._allPoints == plateName and p.textFrame._scale == 1.5,
    "dotkill: the name again, same place and size")
  check(p.texts[3]._shown and p.texts[3]._text == "80%" and not p.texts[2], "dotkill: and the health numbers on the bar")
  check(p.textClip._clips and p.textClip._allPoints == tint and p.textFrame._parent == p.textClip
    and p.textClip._level > p.stripeFrame._level, "dotkill: above the tint, and only where the tint is")
  local hidden, oldSecret = {}, issecretvalue
  -- The game hides which way a bar drains: the display is still set up whole, the usual way round.
  issecretvalue = function(v) return v == hidden or (oldSecret and oldSecret(v)) or false end
  on = other; other.GetReverseFill = function() return hidden end
  fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  check(p.bar == other and p.shade._reverse == true and p.outline[1]._point[2] == p.shade:GetStatusBarTexture() and p.stripes._allPoints == other,
    "dotkill: a hidden drain direction counts as the usual one")
  on = plateBar; fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  issecretvalue = function(v) return v == hidden or (oldSecret and oldSecret(v)) or false end
  plateName._text = hidden; fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  check(copy._text == hidden and copy._shown, "dotkill: a hidden name is only passed on")
  plateName._effectiveScale = hidden; fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  check(not p.textClip._shown and p.holder._shown, "dotkill: no scale to read, no copy, the tint stays")
  issecretvalue, plateName._effectiveScale, plateName._text = oldSecret, 1, "Rotting Dead"
  plateName._shown = false; fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
  check(p.textClip._shown and not copy._shown, "dotkill: a name the game hides isn't drawn")
  check(not d.textClip._shown, "dotkill: no copies on the target frame")
  on, other._level = other, 7; fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
  check(p.bar == other and p.shade._level == 7 and p.holder._shown, "dotkill: it moves to the target's new plate")
  on = nil; fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
  check(not p.holder._shown, "dotkill: no plate, no tint left on the old one")
  C_NamePlate.GetNamePlateForUnit = oldPlate
end
local oldDead = UnitIsDead
function UnitIsDead() return true end
fire("UNIT_HEALTH", "target")
check(not d.holder._shown and DK.Left() == 0, "dotkill: the target died: nothing left")
UnitIsDead = oldDead
C_Secrets = oldSecrets
C_UnitAuras.GetUnitAuras = function(unit) if unit == "target" then return TAURAS end return {} end

-- A channel (Mind Flay 30 over 3 s, base): counted while channelled, by its own times.
SPELLNAMES[15407] = "Mind Flay"; DESC[15407] = "Assault the target's mind with Shadow energy, causing 30 Shadow damage over 3 sec  and slowing their movement speed by 50%."
local oldChannel = UnitChannelInfo
local CH = { "Mind Flay", "", 1, now * 1000, (now + 3) * 1000, false, false, 15407 }
function UnitChannelInfo() return unpack(CH) end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_CHANNEL_START", "player")
check(math.abs(DK.Left() - 30) < 1e-6, "dotkill: a damage channel counts (" .. DK.Left() .. ")")
now = now + 1; CH[5] = (now + 3) * 1000; fire("UNIT_SPELLCAST_CHANNEL_UPDATE", "player")
check(math.abs(DK.Left() - 30 * 3 / 4) < 1e-6, "dotkill: pushback stretches it, the total stays")
fire("UNIT_SPELLCAST_CHANNEL_STOP", "player")
check(DK.Left() == 0 and not d.holder._shown, "dotkill: stopping the channel ends it")
UnitChannelInfo = oldChannel

-- Troubleshooting Log: nothing while off; on, aura access and hits counted, DoTs and outcomes listed.
local tm = GB.modules.GearboxTroubleshoot
check(tm and not tm.enabled and not ns.Kit.Logging() and ForeverGearboxDB.troubleshoot == nil,
  "troubleshoot: off by default, nothing kept")
fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32)
check(ForeverGearboxDB.troubleshoot == nil, "troubleshoot: nothing noted while off")
enable(tm)
local TL = ns.Test.Diagnostics.LogData()
check(TL and TL.modules and TL.class and ns.Kit.PerfOn(), "troubleshoot: on, a fresh log with the profile running")
TAURAS = { { spellId = 172, auraInstanceID = 40, duration = 12, expirationTime = now + 12 } }
fire("UNIT_AURA", "target")
local keepSecrets = C_Secrets
C_Secrets = { ShouldAurasBeSecret = function() return true end }
COMBAT = true; fire("UNIT_AURA", "target"); COMBAT = false
C_Secrets = keepSecrets
fire("UNIT_SPELLCAST_SENT", "player", "", "c9", 348)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c9", 348)
local DL = TL.modules.GearboxDotKill
check(DL and DL.counts.aurasReadable > 0 and DL.counts.aurasHiddenInCombat > 0 and #DL.dots > 0 and DL.dots[1].estimate
  and DL.dots[1].t and DL.dots[1].combat ~= nil, "troubleshoot: DoT Kill Prediction counts aura access and lists its DoTs")
local hidden = {}; SECRET[hidden] = true
fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32)
fire("UNIT_COMBAT", "target", "WOUND", "", hidden, 32)
check(DL.counts.hitsReadable == 1 and DL.counts.hitsSecret == 1, "troubleshoot: hits counted readable or secret, no amount kept")
local oldDead2 = UnitIsDead
function UnitIsDead(u) return u == "target" end
fire("UNIT_HEALTH", "target")
UnitIsDead = oldDead2
local oc = DL.outcomes and DL.outcomes[#DL.outcomes]
check(oc and oc.how == "died" and type(oc.mob) == "string", "troubleshoot: a fight's outcome noted (" .. tostring(oc and oc.how) .. ")")

-- /dotkill test: the skull in full on the target for a few seconds, whatever is tracked.
local oldExists = UnitExists
function UnitExists(u) if u == "target" then return true end return oldExists(u) end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
SlashCmdList.FGBDOTKILL("test")
check(d.holder._shown and d.skullBar._value == 1 and d.skullBar._max == 1 and log[#log]:find("5 sec", 1, true),
  "dotkill: /dotkill test shows the skull")
fire("UNIT_HEALTH", "target")
check(d.holder._shown, "dotkill: the test isn't cleared by the next update")
UnitExists = oldExists
runTimers()
check(not d.holder._shown, "dotkill: and goes after its seconds")
-- The skull bar is laid out from secret health: the game blocks measuring it, so nothing may.
local fill = d.skullBar:GetStatusBarTexture()
local function blocked() error("Can't measure restricted regions") end
fill.GetRight, d.window.GetRight = blocked, blocked
TAURAS = { { spellId = 172, auraInstanceID = 50, duration = 12, expirationTime = now + 12 } }
fire("PLAYER_TARGET_CHANGED")
HEALTH = 30; fire("UNIT_HEALTH", "target")
check(d.holder._shown and d.skullBar._max == 30, "troubleshoot: with the log on, the skull bar is drawn and never measured")
fill.GetRight, d.window.GetRight = nil, nil
check(type(oc.mostLeft) == "number" and oc.skull == nil, "troubleshoot: an outcome keeps the most DoT damage shown, no skull guess")
fire("PLAYER_LOGOUT")
check(TL.timing and TL.timing.list and TL.timing.seconds, "troubleshoot: timings saved at logout")
disable(tm)
fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32)
check(ForeverGearboxDB.troubleshoot == nil and not ns.Kit.Logging() and not ns.Kit.PerfOn(),
  "troubleshoot: turned off, it stops, the profile stops and the log is deleted")

-- Every class: only an enemy, and only damage over time.
check(ns.DotDurations[589] and ns.DotDurations[1978] and ns.DotDurations[8921] and ns.DotDurations[772]
  and not ns.DotDurations[139] and not ns.DotDurations[774] and not ns.DotDurations[3034] and not ns.DotDurations[1949],
  "dotkill: durations for every class's DoTs (Pain, Serpent Sting, Moonfire, Rend), none for heals, mana drains or Hellfire")
function UnitCanAttack() return false end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_SENT", "player", "", "f1", 172)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "f1", 172)
check(DK.Left() == 0 and not d.holder._shown, "dotkill: nothing on a friendly target")
function UnitCanAttack() return true end
fire("PLAYER_TARGET_CHANGED")

-- Review fixes: a recast while auras are hidden replaces the running DoT (not added twice); an aura
-- that is the channel isn't counted again; the skull stays above the target frame's art.
local keepS = C_Secrets
TAURAS = { { spellId = 172, auraInstanceID = 60, duration = 12, expirationTime = now + 12 } }
fire("PLAYER_TARGET_CHANGED")
local before = DK.Left()
C_Secrets = { ShouldAurasBeSecret = function() return true end }
fire("UNIT_SPELLCAST_SENT", "player", "", "r1", 172)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "r1", 172)
check(math.abs(DK.Left() - before) < 1e-6, "dotkill: a recast in combat replaces the running DoT, not doubles it (" .. DK.Left() .. ")")
C_Secrets = keepS
check(d.window._strata == "HIGH", "dotkill: the skull window is set HIGH when placed, after the holder")
local keepCh = UnitChannelInfo
function UnitChannelInfo() return "Mind Flay", "", 1, now * 1000, (now + 3) * 1000, false, false, 15407 end
now = now + 60; TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_CHANNEL_START", "player")
TAURAS = { { spellId = 15407, auraInstanceID = 61, duration = 3, expirationTime = now + 3 } }
fire("UNIT_AURA", "target")
check(math.abs(DK.Left() - 30) < 1e-6, "dotkill: a channel's own aura isn't counted on top of it (" .. DK.Left() .. ")")
fire("UNIT_SPELLCAST_CHANNEL_STOP", "player")
UnitChannelInfo = keepCh

-- A cast that missed, was resisted or met an immune mob is taken out again (auras hidden, in combat).
do
  local n = 0
  DESC[772], SPELLNAMES[772] = "Wounds the target causing them to bleed for 15 damage over 9 sec.", "Rend"
  DESC[1978], SPELLNAMES[1978] = "Stings the target, causing 20 Nature damage over 15 sec.", "Serpent Sting"
  dk.db.ratios = {}
  C_Secrets = { ShouldAurasBeSecret = function() return true end }
  local function cast(id) n = n + 1; fire("UNIT_SPELLCAST_SENT", "player", "", "m" .. n, id); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "m" .. n, id) end
  local function combat(action, school) fire("UNIT_COMBAT", "target", action, "", hidden, school) end
  local function fresh() now = now + 60; TAURAS = {}; fire("PLAYER_TARGET_CHANGED") end
  local function left(v) return math.abs(DK.Left() - v) < 1e-6 end

  for _, action in ipairs({ "RESIST", "IMMUNE", "MISS", "EVADE", "REFLECT" }) do
    fresh(); cast(172); local before = DK.Left(); combat(action, 32)
    check(math.abs(before - 40) < 1e-6 and left(0) and not d.holder._shown, "dotkill: Corruption, then " .. action .. ": not counted")
  end
  fresh(); cast(172); combat("RESIST", 0)
  check(left(0), "dotkill: nor when the game gives no school")
  fresh(); combat("RESIST", 32); cast(172)
  check(left(0), "dotkill: nor when the outcome comes just before the cast's event")
  fresh(); combat("RESIST", 32); now = now + 1; cast(172)
  check(left(40), "dotkill: a resist a second before is another cast's")
  fresh(); cast(172); combat("RESIST", 4); combat("DODGE", 1); combat("MISS", 1); combat("DODGE", 0)
  check(left(40), "dotkill: a pet's resisted Firebolt or missed swing is not Corruption's")
  now = now + 1; combat("RESIST", 32)
  check(left(40 * 11 / 12), "dotkill: nor is a resist a second later")
  fresh(); cast(172); combat("WOUND", 32); combat("RESIST", 32)
  check(left(0), "dotkill: a tick beside it doesn't say Corruption landed")

  -- An initial hit says the cast landed; only an immunity can still stop the rest.
  fresh(); cast(348); combat("WOUND", 4); combat("RESIST", 4)
  check(left(20), "dotkill: Immolate hit, a later resist is another's")
  combat("IMMUNE", 4)
  check(left(0), "dotkill: but its burning can still meet an immune mob")

  -- Bleeds: swings' outcomes count, the first one decides.
  for _, action in ipairs({ "DODGE", "PARRY", "MISS" }) do
    fresh(); cast(772); combat(action, 1)
    check(left(0), "dotkill: Rend, then " .. action .. ": not counted")
  end
  fresh(); cast(772); combat("WOUND", 1); combat("MISS", 1)
  check(left(15), "dotkill: Rend landed, the next swing's miss isn't its")

  -- An arrow or bolt is waited for.
  fresh(); cast(1978); now = now + 1.2; combat("MISS", 8)
  check(left(0), "dotkill: Serpent Sting misses once the arrow arrives")
  fresh(); cast(1978); now = now + 2; combat("MISS", 8)
  check(left(20 * 13 / 15), "dotkill: not longer than it can fly")
  fresh(); cast(1978); now = now + 0.2; cast(172); combat("RESIST", 32)
  check(left(20 * 14.8 / 15), "dotkill: two casts out, the outcome goes to the one it fits")

  -- A failed recast leaves the running DoT alone, and teaches nothing.
  fresh(); fire("PLAYER_REGEN_ENABLED"); dk.db.ratios = {} -- a new fight
  cast(172); now = now + 6; cast(172); combat("RESIST", 32)
  check(left(20), "dotkill: a resisted recast leaves the running Corruption (" .. DK.Left() .. ")")
  now = now + 3
  C_DamageMeter.GetCombatSessionSourceFromType = function() return { combatSpells = { { spellID = 172, totalAmount = 30 } } } end
  fire("PLAYER_REGEN_ENABLED")
  check(dk.db.ratios.Corruption and math.abs(dk.db.ratios.Corruption.ratio - 1) < 1e-6 and dk.db.ratios.Corruption.weight == 1,
    "dotkill: and the fight is learned from as one Corruption that ran 9 s")
  dk.db.ratios = {}

  -- An immune mob the game says nothing about: the DoT never ticks.
  local keepGUID, kind = UnitGUID, 7132
  function UnitGUID(u) if u == "target" then return "Creature-0-93-1-7-" .. kind .. "-0000ABCD" end return keepGUID(u) end
  local function wait(s) now = now + s; fire("UNIT_HEALTH", "target") end
  dk.db.immune = {}
  kind = 1; fresh(); cast(1978); wait(3.8); combat("WOUND", 8); wait(4)
  check(left(20 * 7.2 / 15), "dotkill: a Serpent Sting that ticks stays")
  kind = 7132; fresh(); cast(1978); wait(4.4)
  check(DK.Left() > 0, "dotkill: a far Serpent Sting's first tick is waited for")
  combat("WOUND", 1); wait(0.2)
  check(left(0) and not d.holder._shown, "dotkill: no tick by then: the mob is immune, stripes and skull gone")
  check(dk.db.immune[7132] and dk.db.immune[7132]["Serpent Sting"], "dotkill: and its kind is remembered")
  fresh(); cast(1978)
  check(left(0) and not d.holder._shown, "dotkill: the next one of that kind shows nothing at all")
  wait(5); check(left(0), "dotkill: nor later")
  kind = 2; fresh(); cast(1978); check(left(20), "dotkill: another kind of mob counts as before")
  kind = 7132; fresh(); cast(1978); wait(3.5); combat("WOUND", 8)
  check(left(20 * 11.5 / 15) and dk.db.immune[7132] == nil, "dotkill: a tick after all clears the mark")
  -- Recasts: on a mob it ticks on there is nothing to wait for; an immune one stays immune.
  cast(1978); wait(6); check(left(20 * 9 / 15), "dotkill: a recast on a mob it ticked on needs no new proof")
  fresh(); cast(1978); wait(1.5); cast(1978); wait(4.6)
  check(left(0), "dotkill: a second sting on an immune mob goes too, and the first doesn't come back")
  fire("PLAYER_REGEN_ENABLED"); dk.db.immune = {}
  -- A resisted recast before the first tick: the first one still has to tick.
  dk.db.ratios = {}
  fresh(); cast(172); now = now + 1; cast(172); combat("RESIST", 32)
  check(left(40 * 11 / 12), "dotkill: a resisted recast gives the unproven one back")
  wait(3.4); check(DK.Left() > 0, "dotkill: which gets time for its next tick")
  wait(0.2); check(left(0), "dotkill: and goes without one")
  -- "Immune" to its ticks, long after the cast.
  dk.db.immune = {}
  fresh(); cast(1978); wait(3); combat("IMMUNE", 0); combat("IMMUNE", 1)
  check(DK.Left() > 0, "dotkill: an immunity of another or no school isn't the sting's")
  combat("IMMUNE", 8)
  check(left(0) and dk.db.immune[7132], "dotkill: the mob is immune to the ticks: gone and remembered")
  dk.db.immune = {}
  fresh(); cast(172); combat("IMMUNE", 32)
  check(dk.db.immune[7132] and dk.db.immune[7132].Corruption, "dotkill: a reported immunity is remembered too")
  dk.db.immune = {}
  fresh(); cast(172); combat("RESIST", 32); check(next(dk.db.immune) == nil, "dotkill: a resist is no immunity")
  -- An initial hit is no tick.
  fresh(); cast(348); combat("WOUND", 4); wait(3.6)
  check(left(0), "dotkill: Immolate's initial hit doesn't stand for its first tick")
  -- A never-ticked cast teaches nothing, and a hidden GUID only costs the memory.
  dk.db.immune, dk.db.ratios = {}, {}
  C_DamageMeter.GetCombatSessionSourceFromType = function() return { combatSpells = { { spellID = 172, totalAmount = 30 } } } end
  fresh(); fire("PLAYER_REGEN_ENABLED")
  cast(172); wait(1); cast(172); wait(3.6); fire("PLAYER_REGEN_ENABLED")
  check(dk.db.ratios.Corruption == nil, "dotkill: a DoT that never ticked isn't learned from")
  kind = "x"; fresh(); cast(172); wait(3.6)
  check(left(0), "dotkill: an unknown kind of mob: the missing tick still takes it out")
  kind = 3; dk.db.immune = {}

  -- Only a hit when a tick is due is a tick: a pet's Nature damage in between is not.
  fresh(); cast(1978); combat("WOUND", 8); now = now + 2.5; combat("WOUND", 8); wait(2.1)
  check(left(0) and dk.db.immune[3], "dotkill: hits before a tick can come don't stand for one")
  dk.db.immune = {}
  fresh(); cast(172); wait(3); combat("WOUND", 32); wait(3)
  check(left(20), "dotkill: a tick on time does")
  -- A second cast before the first tick: the DoT may tick on in the first one's rhythm.
  fresh(); cast(172); wait(1.5); cast(172); wait(1.5); combat("WOUND", 32); wait(3)
  check(left(40 * 7.5 / 12), "dotkill: a tick in the first cast's rhythm counts after a recast")
  fresh(); cast(348); wait(2.9); cast(348); combat("WOUND", 4); wait(3.6)
  check(left(0), "dotkill: a recast's initial hit is no tick of the first one")
  dk.db.immune = {}

  -- The opening shot: cast while auras can be read, landing in combat where they can't.
  local hiddenAuras, shownAuras = C_Secrets, { ShouldAurasBeSecret = function() return false end }
  fresh(); C_Secrets = shownAuras; cast(1978)
  check(left(20), "dotkill: the opening shot counts from the cast")
  C_Secrets = hiddenAuras; wait(0.8); fire("UNIT_AURA", "target")
  check(left(20 * 14.2 / 15), "dotkill: and goes on once auras are hidden")
  -- Where auras stay readable the aura takes over, and a cast without one goes.
  fresh(); C_Secrets = shownAuras; cast(1978); now = now + 1
  TAURAS = { { spellId = 1978, auraInstanceID = 70, duration = 15, expirationTime = now + 15 } }; fire("UNIT_AURA", "target")
  check(left(20), "dotkill: its aura takes over, counted once")
  now = now + 5; cast(1978); fire("UNIT_AURA", "target")
  check(left(20), "dotkill: a recast in the air isn't undone by the old aura")
  now = now + 1; TAURAS[1].expirationTime = now + 15; fire("UNIT_AURA", "target")
  check(left(20), "dotkill: nor counted beside the renewed one")
  fresh(); cast(1978); now = now + 1; fire("UNIT_AURA", "target")
  check(left(20 * 14 / 15), "dotkill: no aura while the arrow flies")
  now = now + 1; fire("UNIT_AURA", "target")
  check(left(0), "dotkill: none after it must have landed: it did nothing")
  C_Secrets = hiddenAuras

  -- Switching targets: each mob keeps its own DoTs.
  local mob = "A"
  function UnitGUID(u) if u == "target" then return mob and "Creature-0-93-1-7-3-0000000" .. mob end return keepGUID(u) end
  local function to(m) mob = m; fire("PLAYER_TARGET_CHANGED") end
  now = now + 60; to("A"); cast(172); wait(3); combat("WOUND", 32)
  to("B"); check(left(0) and not d.holder._shown, "dotkill: another mob shows none of the first one's DoTs")
  cast(348); wait(3)
  to("A"); check(left(20) and d.holder._shown, "dotkill: back on the first, what is left of its Corruption (" .. DK.Left() .. ")")
  to("B"); check(left(20 * 12 / 15), "dotkill: and the second kept its Immolate")
  wait(3); check(DK.Left() > 0, "dotkill: whose ticks nobody saw: it gets time for the next")
  wait(0.6); check(left(0), "dotkill: and goes without one")
  to("A"); wait(6); to("B"); to("A"); check(left(0), "dotkill: a DoT that ran out while you were away is gone")
  dk.db.immune = {}
  -- A cast finished after the switch belongs to the mob it was sent at.
  now = now + 60; to("A"); fire("UNIT_SPELLCAST_SENT", "player", "", "sw1", 348); to("B")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "sw1", 348)
  check(left(0), "dotkill: a cast sent at the first mob isn't counted on the second")
  to("A"); check(left(20), "dotkill: but on the first")
  -- The fight is over: the others are dead or gone.
  to("B"); fire("PLAYER_REGEN_ENABLED"); to("A"); check(left(0), "dotkill: nothing is kept past the fight")
  -- No target in between.
  now = now + 60; to("A"); cast(172); UnitCanAttack = function() return false end; to(nil)
  check(left(0) and not d.holder._shown, "dotkill: no target, nothing shown")
  UnitCanAttack = function() return true end; to("A"); check(left(40), "dotkill: the DoTs are there when you pick it again")
  -- Hidden GUIDs (dungeons): never compared; a mob is told by its nameplate, while it has one.
  local secretGUID = {}; SECRET[secretGUID] = true
  local keepPlate, token = C_NamePlate.GetNamePlateForUnit, "nameplate4"
  function UnitGUID(u) if u == "target" then return secretGUID end return keepGUID(u) end
  C_NamePlate.GetNamePlateForUnit = function(u) if u == "target" and token then return { UnitFrame = { unit = token } } end end
  now = now + 60; fire("PLAYER_TARGET_CHANGED"); cast(172)
  check(left(40), "dotkill: a hidden GUID: DoTs count")
  token = "nameplate5"; fire("PLAYER_TARGET_CHANGED"); check(left(0), "dotkill: another plate is another mob")
  token = "nameplate4"; fire("PLAYER_TARGET_CHANGED"); check(left(40), "dotkill: back on the first plate")
  token = "nameplate5"; fire("PLAYER_TARGET_CHANGED"); fire("NAME_PLATE_UNIT_REMOVED", "nameplate4")
  token = "nameplate4"; fire("PLAYER_TARGET_CHANGED"); check(left(0), "dotkill: a plate given to another mob has none of its DoTs")
  token = nil; fire("PLAYER_TARGET_CHANGED"); cast(172); check(left(40), "dotkill: without a plate the target's DoTs still count")
  fire("PLAYER_TARGET_CHANGED"); check(left(0), "dotkill: but aren't kept")
  C_NamePlate.GetNamePlateForUnit = keepPlate
  UnitGUID = keepGUID
  fire("PLAYER_REGEN_ENABLED")
  dk.db.immune, dk.db.ratios = {}, {}

  -- A channel has a cast event too, before or after its own: counted once.
  local keepInfo = UnitChannelInfo
  function UnitChannelInfo() return "Mind Flay", "", 1, now * 1000, (now + 3) * 1000, false, false, 15407 end
  fresh(); fire("UNIT_SPELLCAST_CHANNEL_START", "player"); cast(15407)
  check(left(30), "dotkill: a channel in combat counts once (" .. DK.Left() .. ")")
  fresh(); cast(15407); fire("UNIT_SPELLCAST_CHANNEL_START", "player")
  check(left(30), "dotkill: also when its cast event comes first (" .. DK.Left() .. ")")
  UnitChannelInfo = keepInfo
  fire("UNIT_SPELLCAST_CHANNEL_STOP", "player")
  check(left(0), "dotkill: and ends with the channel")

  -- Another target meanwhile: the outcome is no longer this cast's.
  fresh(); cast(172)
  local wasGUID = UnitGUID
  function UnitGUID(u) if u == "target" then return "Creature-9" end return wasGUID(u) end
  fire("PLAYER_TARGET_CHANGED"); cast(348); combat("RESIST", 32); UnitGUID = wasGUID
  check(left(20), "dotkill: a new target forgets the casts on the old one")
  C_Secrets = keepS
  for id, seconds in pairs(ns.DotDurations) do
    if not (seconds and ns.DotSchools[id]) then check(false, "dotkill: a school for every DoT (" .. id .. ")") end
  end
  check(ns.DotTicks[1978] == 3 and ns.DotTicks[172] == 3, "dotkill: time between ticks from the game's tables")
  check(ns.DotSchools[172] == 32 and ns.DotSchools[772] == 1 and ns.DotSpeeds[1978] == 40 and not ns.DotSpeeds[172],
    "dotkill: schools and flight speeds from the game's tables")
end

-- A mob that dies after its DoTs ran out is "died", not "switched" when the next one is targeted.
enable(tm)
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_SENT", "player", "", "d1", 172)
C_Secrets = { ShouldAurasBeSecret = function() return true end }
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "d1", 172)
C_Secrets = keepS
now = now + 13; runTimers(); fire("UNIT_AURA", "target") -- Corruption's 12 s are over
local keepDead = UnitIsDead
function UnitIsDead(u) return u == "target" end
fire("UNIT_HEALTH", "target")
UnitIsDead = keepDead
local outs = ns.Test.Diagnostics.LogData().modules.GearboxDotKill.outcomes
check(outs[#outs].how == "died", "dotkill: a death after the DoTs ran out still counts as died (" .. tostring(outs[#outs].how) .. ")")
fire("PLAYER_TARGET_CHANGED")
check(outs[#outs].how == "died", "dotkill: and targeting the next mob adds no 'switched'")
disable(tm)

-- Turned off for the target frame: only plates (none here).
ns.SetOption(dk, "targetFrame", false)
function UnitGUID(u) if u == "target" then return "Creature-1" end return oldGUID(u) end
TAURAS = { { spellId = 172, auraInstanceID = 31, duration = 12, expirationTime = now + 12 } }
fire("PLAYER_TARGET_CHANGED")
check(not d.holder._shown, "dotkill: target frame option off")
ns.SetOption(dk, "targetFrame", true)

disable(dk)
dk.db.ratios = {}; dk.db.durations = {}; dk.db.immune = {}
C_Spell.GetSpellDescription, C_UnitAuras.GetUnitAuras = oldDesc, oldAuras
UnitHealth, UnitCanAttack, UnitGUID = oldHealth, oldAttack, oldGUID
C_DamageMeter.GetCombatSessionSourceFromType = oldMeter
TargetFrame = nil
