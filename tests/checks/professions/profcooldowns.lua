-- Profession Cooldowns: ready ones listed at login, each one said the moment it comes ready, other
-- characters' counted down in server time, a ready one said once.
local pc = GB.modules.GearboxProfCooldowns
local PC = ns.Test.ProfCooldowns
local L = ns.L
check(pc and pc.category == "professions" and pc.enabled, "profcd: registered, on")

local function said(text)
  for i = #log, 1, -1 do if log[i]:find(text, 1, true) then return true end end
  return false
end

-- Arcanite on cooldown with 2 hours left; Mooncloth known and ready; another character's Salt
-- Shaker ready in 1 hour.
local CD = { [17187] = { startTime = now - 45 * 3600, duration = 47 * 3600 } }
local oldCD, oldKnown = C_Spell.GetSpellCooldown, C_SpellBook.IsSpellKnown
C_Spell.GetSpellCooldown = function(id) return CD[id] or { startTime = 0, duration = 0, isEnabled = true } end
C_SpellBook.IsSpellKnown = function(id) return id == 18560 or KNOWN[id] or false end
pc.db.chars = { ["Player-1-ALT"] = { name = "Bob", realm = "Realm", ready = { salt = GetServerTime() + 3600 } },
  ["Player-2-FAR"] = { name = "Kim", realm = "Elsewhere", ready = { mooncloth = GetServerTime() - 60 } } }
local before, start = #SOUNDS, now
disable(pc); enable(pc)
-- The login summary comes after 5 s; runTimers then runs on through both alarms (+1 h, +2 h).
local summaryAt
local oldSay = ns.Say
ns.Say = function(m, text) if not summaryAt and text:find(L.PROFCD_SUMMARY:sub(1, 6), 1, true) then summaryAt = now end oldSay(m, text) end
runTimers()
ns.Say = oldSay
local me = pc.db.chars[UnitGUID("player")]
check(me and me.name == "Ivayi" and math.abs(me.ready.transmute - (1800000000 + start + 2 * 3600)) <= 1,
  "profcd: this character's transmute saved in server time")
check(summaryAt and summaryAt - start < 10 and said(L.PROFCD_SUMMARY:format(L.PROFCD_ITEM:format(L.PROFCD_MOONCLOTH, "Ivayi") .. ", " .. L.PROFCD_ITEM:format(L.PROFCD_MOONCLOTH, "Kim - Elsewhere"))),
  "profcd: login lists the ready ones, other realms named")
check(said(L.PROFCD_READY:format(L.PROFCD_SALT, "Bob")) and #SOUNDS > before, "profcd: an alt's cooldown said when it comes ready, with a sound")
check(said(L.PROFCD_READY:format(L.PROFCD_TRANSMUTE, "Ivayi")), "profcd: own transmute said when ready")
local after = #log
pc:Ring()
check(#log == after, "profcd: each said only once")
CD[17187] = nil
-- Scanning again doesn't move a ready cooldown's time (so it isn't said again).
local at = me.ready.transmute
C_SpellBook.IsSpellKnown = function(id) return id == 17187 or id == 18560 end
PC.Scan(); check(me.ready.transmute == at, "profcd: a ready cooldown keeps its time")

-- Ready during a fight: the line and its sound wait for the end of it.
do
  local first, sounds = #log, #SOUNDS
  me.ready.transmute = GetServerTime() - 1
  COMBAT = true; pc:Ring()
  check(#log == first and #SOUNDS == sounds, "profcd: nothing said or played in combat")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); runUntil(now + 4)
  check(said(L.PROFCD_READY:format(L.PROFCD_TRANSMUTE, "Ivayi")) and #log > first and #SOUNDS == sounds + 1, "profcd: said and played after it")
  check(me.class == "HUNTER", "profcd: the class is saved for the name's color")
end

-- In a fight cooldown events come all the time: one look after it, and none when nothing came.
do
  local looks, get = 0, C_Spell.GetSpellCooldown
  C_Spell.GetSpellCooldown = function(id) if id == 18560 then looks = looks + 1 end return get(id) end
  runUntil(now + 2); looks = 0
  COMBAT = true
  for _ = 1, 5 do fire("SPELL_UPDATE_COOLDOWN"); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1); runUntil(now + 2) end
  check(looks == 0, "profcd: nothing read during a fight")
  CD[18560] = { startTime = now, duration = 95 * 3600 }
  COMBAT = false; fire("PLAYER_REGEN_ENABLED"); runUntil(now + 2)
  check(looks == 1 and me.ready.mooncloth > GetServerTime() + 94 * 3600, "profcd: read once after it, with what changed meanwhile")
  looks = 0; fire("PLAYER_REGEN_ENABLED"); runUntil(now + 2); check(looks == 0, "profcd: a fight without cooldown changes reads nothing")
  fire("SPELL_UPDATE_COOLDOWN"); runUntil(now + 2); check(looks == 1, "profcd: out of combat as before")
  C_Spell.GetSpellCooldown = get
end

-- A secret answer keeps what was saved.
local secret = {}; SECRET[secret] = true
CD[18560] = { startTime = secret, duration = secret }
C_SpellBook.IsSpellKnown = function() return false end
local moon = me.ready.mooncloth
PC.Scan(); check(me.ready.mooncloth == moon, "profcd: unreadable cooldowns keep the saved time")

-- The time left read again gives a moment a second off: the same cooldown, said once.
do
  C_SpellBook.IsSpellKnown = function(id) return id == 18560 end
  CD[18560] = { startTime = now, duration = 1000 }
  PC.Scan()
  local at = me.ready.mooncloth
  CD[18560] = { startTime = now + 2, duration = 1000 }; PC.Scan()
  check(me.ready.mooncloth == at, "profcd: two seconds off is the same cooldown")
  CD[18560] = { startTime = now + 60, duration = 1000 }; PC.Scan()
  check(me.ready.mooncloth == at + 60, "profcd: a minute later is another")
  -- A profession given up: its cooldowns go; not while the game names no professions at all.
  C_SpellBook.IsSpellKnown = function() return false end
  CD[18560] = nil
  local list, one, mine = GetProfessions, GetProfessionInfo, 197
  GetProfessionInfo = function(i) return "P", 1, 1, 75, 1, 1, ({ [3] = mine, [4] = 171, [5] = 165 })[i] end
  PC.Scan(); check(me.ready.mooncloth, "profcd: kept while the game names no professions")
  GetProfessions = function() return 3, 4, nil, 5 end
  PC.Scan(); check(me.ready.mooncloth, "profcd: kept while you have the profession")
  mine = 202
  PC.Scan(); check(me.ready.mooncloth == nil and me.ready.transmute, "profcd: gone once the profession is, the others stay")
  GetProfessions, GetProfessionInfo = list, one
  me.ready.mooncloth = moon
  CD[18560] = { startTime = secret, duration = secret }
end

-- Others off: only this character.
ns.SetOption(pc, "others", false)
PC.Summary()
check(log[#log]:find("Ivayi", 1, true) and not log[#log]:find("Bob", 1, true), "profcd: others left out when turned off")
ns.SetOption(pc, "others", true)

-- On demand: every one known, ready or how long until.
me.ready.salt = GetServerTime() + 5 * 3600 + 12 * 60
local n0 = #log; SlashCmdList.FGBPROFCD("")
local listed = {}
for i = n0 + 1, #log do listed[#listed + 1] = log[i] end
local text = table.concat(listed, "\n")
check(text:find(L.PROFCD_LIST_IN:format(L.PROFCD_ITEM:format(L.PROFCD_SALT, "Ivayi"), L.PROFCD_HOURS:format(5, 12)), 1, true)
  and text:find(L.PROFCD_LIST_READY:format(L.PROFCD_ITEM:format(L.PROFCD_TRANSMUTE, "Ivayi")), 1, true),
  "profcd: /cooldowns lists ready ones and the time left on the others")
check(pc.actions and pc.actions[1] and pc.actions[1].button == L.PROFCD_LIST_BUTTON, "profcd: a list button on the page")
pc.db.chars = {}; n0 = #log; PC.List()
check(#log >= n0 + 1 and log[#log]:find(L.PROFCD_NONE, 1, true), "profcd: says when none are known yet")

-- Surnames: two characters with one first name are told apart.
do
  local plain = UnitName
  function UnitName() return "Ivayi", "Dawnfield" end
  pc.db.chars = { ["Player-1-ALT"] = { name = "Ivayi Stone", realm = "Realm", ready = { salt = GetServerTime() - 60 } } }
  disable(pc); enable(pc)
  check(pc.db.chars[UnitGUID("player")].name == "Ivayi Dawnfield", "profcd: saved with the surname")
  n0 = #log; PC.List()
  check(log[n0 + 1] and table.concat(log, "\n", n0 + 1):find("Ivayi Stone", 1, true), "profcd: and listed with it")
  UnitName = plain
end

-- An unreadable cooldown (restricted) keeps what was saved: a running one isn't called ready.
do
  local mine = pc.db.chars[UnitGUID("player")]
  local at = GetServerTime() + 5000
  mine.ready.mooncloth = at
  C_Spell.GetSpellCooldown = function() return { startTime = "secret", duration = "secret" } end
  C_SpellBook.IsSpellKnown = function(id) return id == 18560 end
  PC.Scan()
  check(mine.ready.mooncloth == at, "profcd: an unreadable cooldown keeps the time saved")
end

disable(pc)
pc.db.chars = {}
C_Spell.GetSpellCooldown, C_SpellBook.IsSpellKnown = oldCD, oldKnown
