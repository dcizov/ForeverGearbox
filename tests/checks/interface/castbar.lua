-- Cast Bar.
local m = GB.modules.ExtrasCastBar
check(m and m.category == "interface" and m.enabled and m.title, "cast bar: registered, on its page, on and titled")

local cb, bar = GB.modules.ExtrasCastBar, PlayerCastingBarFrame
check(bar._scale == nil and bar.Text._fontObject == "GameFontHighlight" and bar.Text._point[1] == "TOPRIGHT" and bar.Text._point[5] == 3
  and bar.Text._point[4] == -40 and bar.Text._font[2] == 11 and bar.Text._font[3] == "OUTLINE"
  and bar.TextBorder._alpha == 0 and bar.CastTimeText._font[3] == "OUTLINE" and bar.CastTimeText._font[2] <= 10 and bar.CastTimeText._point[1] == "RIGHT", "cast bar: plain look and timer; the size left to Edit Mode")
CHANNEL = { "Volley", "", 1, 10000, 16000 }; fire("UNIT_SPELLCAST_CHANNEL_START", "player")
local shown = 0; for _, t in ipairs(bar._children or {}) do if t._shown then shown = shown + 1 end end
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
local craftLine = find(function(f) return f._parent == bar and f.text end)
check(craftLine and craftLine._shown and craftLine.text._text == "3 left · 0:06", "cast bar: 3 crafts left, 6 s in all (" .. tostring(craftLine and craftLine.text._text) .. ")")
-- The profession window shows the count itself: only the time while it's open, changing mid-craft.
local saveWindow = ProfessionsFrame
ProfessionsFrame = mock(); ProfessionsFrame._shown = true
craftLine._scripts.OnUpdate(craftLine, 1)
check(craftLine._shown and craftLine.text._text == "0:06 left", "cast bar: only the time once the profession window opens (" .. tostring(craftLine.text._text) .. ")")
fire("UNIT_SPELLCAST_START", "player")
check(craftLine.text._text == "0:06 left", "cast bar: only the time when a craft starts with the window open")
ProfessionsFrame._shown = false; craftLine._scripts.OnUpdate(craftLine, 1)
check(craftLine.text._text == "3 left · 0:06", "cast bar: the count is back once the window closes")
ProfessionsFrame = saveWindow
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
CASTING = nil; C_TradeSkillUI.GetRemainingRecasts = function() return nil end
enable(cb); disable(cb)
disable(cb)
check(bar.Text._font[2] == 12 and bar.Text._point[1] == "TOP" and bar.TextBorder._alpha == 1
  and bar.CastTimeText._font[2] == 16 and bar.CastTimeText._point[1] == "LEFT", "cast bar: everything back when off")
enable(cb)
bar:SetScale(1.2); runTimers() -- Edit Mode's Bar Size
check(math.abs(bar._scale - 1.2) < 1e-9, "cast bar: Edit Mode's size stays")
bar:SetScale(1)
