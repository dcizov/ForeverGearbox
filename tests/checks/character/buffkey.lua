-- Buff Reminder's key (one key does what the most pressing icon does) and PvP flags among group buffs.
local br = GB.modules.ExtrasBuffReminder
local Needs = ns.BuffReminder
local BINDING = "CLICK ForeverGearboxBuffKey:LeftButton"
local key = _G.ForeverGearboxBuffKey
check(key and not key._shown and _G["BINDING_NAME_" .. BINDING] == ns.L.BUFFREM_KEY, "buff key: a hidden button with a name on the Keybindings page")

local saved = { class = UnitClass, wanted = Needs.Wanted, cvar = C_CVar.GetCVarBool, main = br.db.lastMain, inst = INSTANCE }
local list, seated = {}, false
Needs.Wanted = function() return list, math.huge, seated end
local function soon(seconds) runUntil(now + seconds) end -- runTimers would run the rest's end too
local function look() fire("BAG_UPDATE_DELAYED"); soon(0.3) end
local function does() -- what the key would do
  local a = key._attr
  return a.type and (a.macrotext or a.item or a.spell) or nil
end
local function press(onDown) -- the game acts on the press or the release, PostClick runs for both
  C_CVar.GetCVarBool = function(name) if name == "ActionButtonUseKeyDown" then return onDown end return saved.cvar(name) end
  key._scripts.PostClick(key, "LeftButton", true); local pressed = does()
  key._scripts.PostClick(key, "LeftButton", false)
  return pressed
end
SPELLNAMES[13165], SPELLNAMES[883] = "Aspect of the Hawk", "Call Pet"
local weapon = { key = "weapon16", slot = 16, item = 2862 }
local food = { key = "food", last = true, item = 2680 }
local aspect = { key = "aspect", spell = 13165 }
local mistake = { key = "aspectPull", spell = 883, warn = true }
local group = { key = "groupFortitude", spell = 13165, unit = "party1" }

look(); check(does() == nil, "buff key: nothing missing, nothing to do")
list = { food, weapon, aspect, mistake }; look()
check(does() == "Call Pet", "buff key: a mistake with a red border first")
list = { food, weapon, aspect }; look()
check(does() == "item:2862" and key._attr["target-slot"] == 16, "buff key: then in the icons' order, onto the weapon")
list = { food, aspect }; look(); check(does() == "Aspect of the Hawk", "buff key: food waits for what would interrupt the meal")
list = { food }; look(); check(does() == "item:2680", "buff key: food last")
list = { { key = "food", last = true } }; look(); check(does() == nil, "buff key: nothing to eat in the bags")
list = { group }; look(); check(does() == "Aspect of the Hawk" and key._attr.unit == "party1", "buff key: a group member's buff on them")
list = { { key = "growl", spell = 883, macro = "/petautocastoff Growl" } }; look()
check(does() == "/petautocastoff Growl" and key._attr.type == "macro", "buff key: an icon's macro line")
list = { { key = "camp", item = 1, clickOnly = true }, { key = "sleep", item = 2, clickOnly = true } }; look()
check(does() == nil, "buff key: what needs a good spot is left to a click")

list = { aspect }; seated = true; look(); check(does() == nil, "buff key: nothing while eating, drinking or resting")
seated = false; look(); check(does() == "Aspect of the Hawk", "buff key: and back once done")

-- A second press doesn't use up a second item; the key is back a moment later, with no event.
for _, onDown in ipairs({ true, false }) do
  local how = onDown and " (acting on the press)" or " (acting on the release)"
  list = { weapon }; br.db.lastMain = 0; look()
  local between = press(onDown)
  check((between == nil) == onDown and does() == nil, "buff key: rests after an item, never before it was used" .. how)
  check(br.db.lastMain == 2862, "buff key: remembers what went on the weapon" .. how)
  soon(1); check(does() == nil, "buff key: still resting after a second" .. how)
  soon(1.3); check(does() == "item:2862", "buff key: back after two" .. how)
  list = { aspect }; look(); press(onDown)
  check(does() == "Aspect of the Hawk", "buff key: no rest after a spell" .. how)
end
C_CVar.GetCVarBool = saved.cvar

-- Combat: whatever was missing before it must not be cast in it.
COMBAT = true; fire("PLAYER_REGEN_DISABLED")
check(does() == nil, "buff key: does nothing in combat")
soon(1); check(does() == nil, "buff key: nor later in the fight")
COMBAT = false; fire("PLAYER_REGEN_ENABLED"); soon(0.3); check(does() == "Aspect of the Hawk", "buff key: back after the fight")

-- The key's name on the icon it does, and only there.
local function named()
  local found = {}
  for _, f in ipairs(FRAMES) do
    local face = rawget(f, "face")
    if f._shown and rawget(f, "row") and face and face.key._text and face.key._text ~= "" then found[#found + 1] = f.row.key .. "=" .. face.key._text end
  end
  return table.concat(found, ",")
end
list = { food, aspect }; look(); check(named() == "", "buff key: no key set, none shown")
BINDINGS[BINDING] = "SHIFT-F"; fire("UPDATE_BINDINGS"); soon(0.3)
check(named() == "aspect=s-F", "buff key: shown on the icon it does")
list = { { key = "food", last = true } }; look(); check(named() == "", "buff key: not on an icon it can't help with")
list = { food, aspect }; look()
BINDINGS = {}; fire("UPDATE_BINDINGS"); soon(0.3); check(named() == "", "buff key: gone when it is cleared")

disable(br); soon(0.3); check(does() == nil, "buff key: does nothing with Buff Reminder off")
enable(br); soon(0.3); check(does() == "Aspect of the Hawk", "buff key: works again with it on")
EDITREG.ExtrasBuffReminder.sample(true); check(does() == nil, "buff key: does nothing in Edit Mode"); EDITREG.ExtrasBuffReminder.sample(false)
Needs.Wanted = saved.wanted

-- The real rows: which are left to a click, and what counts as seated.
do
  local db = {}
  for _, k in ipairs({ "weapons", "food", "class", "pet", "group", "camp", "sleepingBag", "xpFood", "growl" }) do db[k] = br.db[k] end
  local get, readable = C_UnitAuras.GetAuraDataByIndex, AURAS
  for _, k in ipairs({ "weapons", "food", "pet", "group" }) do br.db[k] = "never" end
  br.db.camp, br.db.sleepingBag, br.db.xpFood, br.db.class = false, false, false, "always"
  SPELLNAMES[430], SPELLNAMES[433], SPELLNAMES[1229739], SPELLNAMES[1331671] = "Drink", "Food", "Welcoming Campfire", "Resting"
  C_UnitAuras.GetAuraDataByIndex = function(_, i) return AURAS[i] end
  local wrong = {}
  for _, name in ipairs({ "Drink", "Food", "Welcoming Campfire", "Resting" }) do
    AURAS = { { name = name, sourceUnit = "player" } }
    if select(3, Needs.Wanted()) ~= true then wrong[#wrong + 1] = name end
  end
  AURAS = { { name = "Well Fed", sourceUnit = "player" } }
  check(#wrong == 0 and select(3, Needs.Wanted()) == false, "buff key: eating, drinking, by the fire and in the sleeping bag count as seated " .. table.concat(wrong, ","))
  AURAS = {}

  -- A Priest's group buffs and PvP flags.
  local old = { UnitExists = UnitExists, UnitIsVisible = UnitIsVisible, UnitIsPVP = UnitIsPVP, range = C_Spell.IsSpellInRange, group = INGROUP, known = KNOWN[1243] }
  UnitClass = function(u) if u == nil or u == "player" then return "Priest", "PRIEST" end return saved.class(u) end
  SPELLNAMES[1243] = "Power Word: Fortitude"; KNOWN[1243] = true; INGROUP = true; INSTANCE = { false, "none", 0 }
  local party = { party1 = true, party2 = true }
  UnitExists = function(u) return party[u] or old.UnitExists(u) end
  UnitIsVisible = function() return true end
  C_Spell.IsSpellInRange = function() return true end
  local flagged = {}
  UnitIsPVP = function(u) return flagged[u] == true end
  disable(br); enable(br); br.db.class, br.db.group = "never", "always"
  local function on()
    fire("UNIT_FACTION", "party1"); soon(0.3)
    local row = key.row
    return row and row.key == "groupFortitude" and row.unit .. row.count or nil
  end
  check(on() == "party12", "pvp: nobody flagged: both lack it")
  flagged.party1 = true; check(on() == "party21", "pvp: a flagged member is left out while you aren't")
  flagged.party2 = true; check(on() == nil, "pvp: all of them flagged: no icon")
  flagged.player = true; check(on() == "party12", "pvp: you are flagged too: everyone again")
  flagged.player = nil; INSTANCE = { true, "party", 33 }; check(on() == "party12", "pvp: in a dungeon flags don't matter")
  UnitExists, UnitIsVisible, UnitIsPVP, C_Spell.IsSpellInRange, INGROUP, KNOWN[1243] = old.UnitExists, old.UnitIsVisible, old.UnitIsPVP, old.range, old.group, old.known
  UnitClass, INSTANCE, AURAS, C_UnitAuras.GetAuraDataByIndex = saved.class, saved.inst, readable, get
  for k, v in pairs(db) do br.db[k] = v end
  br.db.lastMain = saved.main
  disable(br); enable(br); soon(0.3)
end
