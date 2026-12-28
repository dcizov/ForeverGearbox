-- Player Notes: written from the right-click menu, shown in the tooltip and when they join.
local pn = GB.modules.GearboxPlayerNotes
local PN = ns.Test.PlayerNotes
local L = ns.L
check(pn and pn.category == "groups" and pn.enabled, "notes: registered, on")

local old = { UnitName = UnitName, UnitGUID = UnitGUID, UnitIsPlayer = UnitIsPlayer, side = UnitFactionGroup, exists = UnitExists,
  isUnit = UnitIsUnit, friend = C_FriendList.GetFriendInfo, group = INGROUP, raid = IsInRaid }
local PEOPLE = { player = { "Ivayi", "Dawn" }, target = { "Mira", "Stone", "Player-1" }, party1 = { "Mira", "Stone", "Player-1" },
  enemy = { "Grim", "Fell", "Player-2", "Alliance" }, party2 = { "Tobin", "Reed", "Player-3" }, npc = { "Guard", nil, "Creature-1", npc = true } }
UnitName = function(u) local p = PEOPLE[u]; if p then return p[1], p[2] end end
UnitGUID = function(u) return PEOPLE[u] and PEOPLE[u][3] end
UnitIsPlayer = function(u) return PEOPLE[u] ~= nil and not PEOPLE[u].npc end
UnitFactionGroup = function(u) return PEOPLE[u] and PEOPLE[u][4] or "Horde" end
UnitIsUnit = function(a, b) return a == b end
local HERE = {}
UnitExists = function(u) return HERE[u] == true end
IsInRaid = function() return false end
UnitTokenFromGUID = function(guid) for u, p in pairs(PEOPLE) do if p[3] == guid and u ~= "party1" then return u end end end
local FRIENDNOTE, ALLYNOTE
C_FriendList.GetFriendInfo = function(n) if n == "Tobin Reed" and FRIENDNOTE then return { name = n, notes = FRIENDNOTE } end end
C_RecentAllies = { IsSystemEnabled = function() return true end, IsRecentAllyDataReady = function() return true end,
  GetRecentAllyByGUID = function(g) if g == "Player-3" and ALLYNOTE then return { interactionData = { note = ALLYNOTE } } end end }

local function menu(tag, context)
  local text, click
  MODIFIED[tag](nil, { CreateDivider = function() end, CreateButton = function(_, t, fn) text, click = t, fn end }, context)
  return text, click
end
local text, click = menu("MENU_UNIT_PLAYER", { unit = "target" })
check(text == L.NOTES_ADD, "notes: a player's menu offers a note")
check(not menu("MENU_UNIT_PLAYER", { unit = "enemy" }), "notes: not for the other side")
check(not menu("MENU_UNIT_PLAYER", { unit = "player" }) and not menu("MENU_UNIT_PLAYER", { unit = "npc" }), "notes: not for you or an NPC")
check(not menu("MENU_UNIT_FRIEND", { name = "Mira Stone", friendsList = 1 }), "notes: the friends list keeps the game's own note")
click()
local win = PN.Window()
check(win and win:IsShown() and win.name == "Mira Stone", "notes: the click opens the note's box")
win.box:SetText("  Great healer  "); win.save._scripts.OnClick(win.save)
check(pn.db.notes["Mira Stone"] == "Great healer" and not win:IsShown(), "notes: saved, without the spaces around it")
check(menu("MENU_UNIT_FRIEND", { name = "Mira-Stone" }) == L.NOTES_EDIT, "notes: a name in chat finds the same note")

local lines = {}
local oldAdd = GameTooltip.AddLine
GameTooltip.AddLine = function(_, t) lines[#lines + 1] = t end
PN.Tooltip(GameTooltip, { guid = "Player-1" })
check(lines[1] == L.NOTES_LINE:format("Great healer"), "notes: in their tooltip")
PN.Tooltip(GameTooltip, { guid = "Player-3" }); PN.Tooltip(GameTooltip, { guid = "Creature-1" }); PN.Tooltip(mock(), { guid = "Player-1" })
local secret = {}; SECRET[secret] = true; PN.Tooltip(GameTooltip, { guid = secret })
check(#lines == 1, "notes: nothing without a note, on an NPC, on another tooltip or for a hidden player")
FRIENDNOTE = "Guild friend"; PN.Tooltip(GameTooltip, { guid = "Player-3" })
check(lines[2] == L.NOTES_LINE:format("Guild friend"), "notes: the game's note on a friend")
FRIENDNOTE, ALLYNOTE = nil, "Fast tank"; PN.Tooltip(GameTooltip, { guid = "Player-3" })
check(lines[3] == L.NOTES_LINE:format("Fast tank"), "notes: the game's note on a recent ally"); ALLYNOTE = nil
pn.db.tooltip = false; PN.Tooltip(GameTooltip, { guid = "Player-1" }); pn.db.tooltip = true
check(#lines == 3, "notes: no tooltip line when turned off")
GameTooltip.AddLine = oldAdd

local joined = L.NOTES_JOINED:format("Mira Stone", "Great healer")
local function count() local n = 0; for _, line in ipairs(log) do if line:find(joined, 1, true) then n = n + 1 end end return n end
INGROUP = true; HERE = { party1 = true }; disable(pn); enable(pn); runTimers()
check(count() == 0, "notes: those already in the group at a reload aren't announced")
HERE = { party2 = true }; PN.Look(); HERE.party1 = true; PN.Look(); PN.Look()
check(count() == 1, "notes: announced once when they join (" .. count() .. ")")
INGROUP = false; PN.Look(); INGROUP = true; PN.Look(); check(count() == 2, "notes: and again in a new group")
pn.db.chat = false; INGROUP = false; PN.Look(); INGROUP = true; PN.Look(); pn.db.chat = true
check(count() == 2, "notes: not with its chat messages off")

select(2, menu("MENU_UNIT_PLAYER", { unit = "target" }))(); check(win.box:GetText() == "Great healer", "notes: the box opens with the note in it")
win.box:SetText(" "); win.box._scripts.OnEnterPressed(win.box); check(pn.db.notes["Mira Stone"] == nil, "notes: an empty note removes it")
disable(pn); check(not menu("MENU_UNIT_PLAYER", { unit = "target" }), "notes: off, nothing in the menu"); enable(pn)

UnitName, UnitGUID, UnitIsPlayer, UnitFactionGroup, UnitExists, UnitIsUnit, IsInRaid = old.UnitName, old.UnitGUID, old.UnitIsPlayer,
  old.side, old.exists, old.isUnit, old.raid
C_FriendList.GetFriendInfo, INGROUP = old.friend, old.group
