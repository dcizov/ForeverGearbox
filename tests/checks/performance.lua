-- FPS and Latency: the line, its colors, which latency, the tooltip, and memory out of combat only.

resetFontColors()
pf = GB.modules.ExtrasPerformance
check(pf and pf.category == "interface" and option(pf, "fps") and option(pf, "latency"), "performance: registered with its options")
local frame
for _, f in ipairs(FRAMES) do if f.inner and f.text and f._scripts.OnEnter and f._parent == UIParent and f.art then frame = f end end
check(frame and frame._shown ~= false, "performance: on screen from login")
local function text() return frame.text._text or "" end
check(text():find("|cgrn60|r", 1, true) and text():find("|cgrn55|r", 1, true) and not text():find("40", 1, true),
  "performance: framerate and world latency, green when fine")
FPS, NET[4] = 30, 220; runUntil(now + 1.5)
check(text():find("|cyel30|r", 1, true) and text():find("|cyel220|r", 1, true), "performance: yellow when it gets worse, every second")
FPS, NET[4] = 12, 480; runUntil(now + 1.5)
check(text():find("|cred12|r", 1, true) and text():find("|cred480|r", 1, true), "performance: red when bad")
pf.db.latency = "both"; pf.OnOptionChanged()
check(text():find("|cgrn40|r", 1, true) and text():find("|cred480|r", 1, true), "performance: both latencies")
pf.db.latency = "off"; pf.db.fps = false; pf.OnOptionChanged()
check(frame._shown == false, "performance: hidden with nothing to show")
pf.db.latency = "world"; pf.db.fps = true; FPS, NET[4] = 60, 55; pf.OnOptionChanged()
check(frame._shown, "performance: back again")

MEMORY = { { "Questie", 40000 }, { "Tiny", 100 } }
local lines = {}
GameTooltip.AddDoubleLine = function(_, l, r) lines[#lines + 1] = l .. "=" .. r end
GameTooltip.AddLine = function(_, l) lines[#lines + 1] = l end
frame._scripts.OnEnter(frame)
local all = table.concat(lines, ";")
check(all:find("Questie=39.1 MB", 1, true) and all:find("Tiny=100 KB", 1, true) and all:find("Questie", 1, true) < all:find("Tiny", 1, true),
  "performance: the tooltip lists addons by memory, most first")
lines = {}; COMBAT = true; frame._scripts.OnEnter(frame); COMBAT = false
check(not table.concat(lines, ";"):find("Questie", 1, true), "performance: no memory reading in combat")

-- The options
pf.db.units = false; pf.OnOptionChanged()
check(text():find("|cgrn60|r", 1, true) and text():find(" | ", 1, true) and not text():find("fps", 1, true), "performance: Units off reads 60 | 55")
pf.db.units = true; pf.db.colors = false; pf.OnOptionChanged()
check(text():find("60 ", 1, true) and not text():find("|cgrn", 1, true), "performance: Colors off")
pf.db.colors = true
pf.db.fpsWarn = 80; pf.OnOptionChanged()
check(text():find("|cyel60|r", 1, true), "performance: the warning point moves")
pf.db.fpsWarn = 40
pf.db.show = "bad"; pf.OnOptionChanged()
check(frame._shown == false, "performance: Only When Bad hides it while all is fine")
NET[4] = 400; runUntil(now + 1.5)
check(frame._shown, "performance: and shows it when latency goes bad")
NET[4] = 55; pf.db.show = "combat"; pf.OnOptionChanged()
check(frame._shown == false, "performance: In Combat hides it out of combat")
fire("PLAYER_REGEN_DISABLED")
check(frame._shown, "performance: and shows it once combat starts")
fire("PLAYER_REGEN_ENABLED"); pf.db.show = "always"; pf.OnOptionChanged()
check(frame.inner._scale == 1.2 and frame._w >= 24 * 1.2 + 20, "performance: sized to the text times scale, plus 10 around")
pf.db.vertical = true; pf.OnOptionChanged()
check(text():find("\n", 1, true), "performance: Vertical stacks the numbers")
pf.db.vertical = false; pf.db.mouseover = true; pf.OnOptionChanged()
check(frame._alpha == 0, "performance: Show on Mouseover fades it out")
frame._scripts.OnEnter(frame)
check(frame._alpha == 0 or frame._alpha == 1, "performance: hovering runs")
pf.db.mouseover = false; pf.OnOptionChanged()
check(frame._alpha == 1, "performance: and back")
local art = mock(); art._shown = true; frame.art[#frame.art + 1] = art
pf.db.background = false; pf.OnOptionChanged()
check(not art._shown and frame.text._fontObject == "GameFontHighlightOutline", "performance: Background off hides the box, outlines the text")
pf.db.background = true; pf.OnOptionChanged()
check(art._shown and frame.text._fontObject == "GameFontHighlight", "performance: and brings it back")
check(frame._scripts.OnClick == nil and option(pf, "every").advanced and not option(pf, "mouseover").advanced,
  "performance: no click action; the fine-tuning options behind Show Advanced Options")
MEMORY = {}
disable(pf)
check(frame._shown == false, "performance: off hides it")
enable(pf)
