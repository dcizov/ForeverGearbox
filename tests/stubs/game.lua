-- Fake WoW API for the tests, loaded first by run.lua. Everything is a global because the addon
-- reads the game from _G; checks steer the fake game by writing the UPPER_CASE state tables
-- (BAGS, KNOWN, COMBAT, CASTING, MAIL, ...), which the stub functions read on every call.
--
-- What is faked: a manual clock and timers, one universal frame mock (mock/CreateFrame), the
-- player, items and bags, spells and macros, merchant, nameplates and soft target, chat, loot and
-- rolls, mail, summons, auras, threat, framerate and addon memory, and secret values.
--
-- Limits:
--   - Time stands still until a check calls runTimers(), which runs due timers in time order
--     and advances `now` to each (GetTime and GetServerTime read it). The queue is drained
--     completely, so a self-rescheduling timer runs up to the 10000-step cap.
--   - The frame mock answers any Capitalised method: the ones listed in mock() keep state, all
--     others are no-ops returning nil. Lower-case and _-prefixed keys read as nil, so a frame's
--     custom fields behave like plain table fields.
--   - No real layout: sizes and points are stored, not resolved. IsVisible equals IsShown (parents
--     are ignored); Show runs OnShow, but Hide does not run OnHide.
--   - No taint. In combat (InCombatLockdown) a protected frame refuses the methods the game protects:
--     nothing changes, and the call is noted in BLOCKED, which run.lua reports as a failure.
--     A frame is protected when it is made from a secure template, or holds or anchors one that is.
--     Making a secure frame in combat is not refused, but setting it up is.
--   - Later sections reassign some tables (C_Container, C_Spell.GetSpellName, UnitName, UnitGUID)
--     to extend them; read a whole section before relying on an earlier definition.

-- WoW runs Lua 5.1, where a coroutine can't yield from inside a pcall or xpcall ("attempt to yield
-- across metamethod/C-call boundary"); LuaJIT, which runs these checks, can. So the checks keep 5.1's
-- rule: a yield inside a pcall on the same coroutine errors, as it would in game.
do
  local realPcall, realXpcall, realYield, running = pcall, xpcall, coroutine.yield, coroutine.running
  local depth = setmetatable({}, { __mode = "k" })
  local MAIN = {}
  local function enter() local co = running() or MAIN; depth[co] = (depth[co] or 0) + 1; return co end
  local function pack(...) return { n = select("#", ...), ... } end
  function pcall(f, ...)
    local co = enter()
    local r = pack(realPcall(f, ...))
    depth[co] = depth[co] - 1
    return unpack(r, 1, r.n)
  end
  function xpcall(f, handler, ...)
    local co = enter()
    local args = pack(...)
    local r = pack(realXpcall(function() return f(unpack(args, 1, args.n)) end, handler))
    depth[co] = depth[co] - 1
    return unpack(r, 1, r.n)
  end
  coroutine.yield = function(...)
    local co = running()
    if co and (depth[co] or 0) > 0 then error("attempt to yield across metamethod/C-call boundary", 2) end
    return realYield(...)
  end
end


now, timers = 10000, {} -- GetTime() counts from the computer's start: never near 0 in game
function GetTime() return now end
C_Timer = { After = function(s, fn) timers[#timers+1] = { t = now + s, fn = fn } end,
  NewTimer = function(s, fn) local h = { t = now + s, fn = fn }; function h:Cancel() self.cancelled = true end
    timers[#timers+1] = h; return h end }
-- Runs every queued timer in time order, advancing `now`; capped at 10000 steps.
function runTimers()
  for _ = 1, 10000 do
    table.sort(timers, function(a, b) return a.t < b.t end)
    local t = table.remove(timers, 1)
    if not t then return end
    now = math.max(now, t.t)
    if not t.cancelled then t.fn() end
  end
end
function geterrorhandler() return function(e) note("ERROR " .. tostring(e)); FAILED = true end end
function GetLocale() return "enUS" end
-- A text as the player reads it: without color codes, and |4one:many; chosen by the number before it.
function asRead(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  while true do
    local a, b, one, many = s:find("|4([^:;]*):([^:;]*);")
    if not a then return s end
    local n
    for d in s:sub(1, a - 1):gmatch("%d+") do n = tonumber(d) end
    s = s:sub(1, a - 1) .. (n == 1 and one or many) .. s:sub(b + 1)
  end
end
RAWCHAT = {} -- every chat line as it was sent, codes and all; `log` has it as read
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) RAWCHAT[#RAWCHAT + 1] = m; note("CHAT " .. asRead(m)) end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
-- Post-hook like the real one, but it wraps the function in place; no taint is modelled.
HOOKS = {} -- every hook made, in order: { t, m, f } (restoreGame in helpers.lua keeps them)
function hooked(orig, f) return function(...) local r = { orig(...) }; f(...); return unpack(r) end end
function hooksecurefunc(a, b, c) local t, m, f = a, b, c; if type(a) == "string" then t, m, f = _G, a, b end
  HOOKS[#HOOKS + 1] = { t = t, m = m, f = f }
  t[m] = hooked(t[m], f) end
function UnitGUID() return "Player-6942-009F6795" end
function UnitName() return "Ivayi" end
function GetRealmName() return "Realm" end
function UnitClass() return "Hunter", "HUNTER" end
POWER = 2
function UnitPowerType() return POWER end
Enum = { PowerType = { Mana = 0 }, ChatChannelType = { None = 0, Custom = 1 } }
function GetMoneyString(c) return c .. "c" end
MONEY = 1000000
function GetMoney() return MONEY end
BAGS = { [3030] = 340 }
BANKED = {} -- itemID -> count in the bank, counted by GetItemCount's includeBank
C_Item = { GetItemCount = function(id, includeBank) return (BAGS[id] or 0) + (includeBank and BANKED[id] or 0) end, GetItemIconByID = function() return 2 end,
  GetItemInfo = function(id) if id == 3030 then return "Razor Arrow", "|Hitem:3030|h", 1, nil, nil, nil, nil, 1000, nil, 132382 end end,
  GetItemInfoInstant = function(id) return id, nil, nil, nil, 132382 end }
function C_AddOns_IsLoaded(n) return LOADED[n] end
LOADED = {}
C_AddOns = { IsAddOnLoaded = function(n) return LOADED[n] or false end, GetAddOnMetadata = function(a, f)
  if a == "ForeverGearbox" and f == "Version" then return "0.2.0" end end }
ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } }
RAID_CLASS_COLORS = { HUNTER = { WrapTextInColorCode = function(_, s) return s end } }
function IsControlKeyDown() return false end
function IsShiftKeyDown() return false end
function GetCursorInfo() end


-- Macros, spells and secure stubs for Drawers ----------------------------------------------
MAX_ACCOUNT_MACROS = 120
MACROS = {
  [1] = { "Mana - F++", 134400, "#showtooltip\n/use Mana Potion" },
  [121] = { "Aspects", 132252, "#plumber:drawer\n#/cast spell:14319\n#/cast spell:5118\n#/cast spell:13163\n#/cast spell:13161\n/click PLMR1" },
  [122] = { "Consume & Trvl", 134414, "#plumber:drawer\n#/macro Mana - F++\n#/macro Health - F++\n#/use item:6948\n#/use item:211527\n/click PLMR2" },
  [123] = { "FeedPet", 132165, "#showtooltip\n/cast Feed Pet" },
  [124] = { "Pet & Util", 132183, "#plumber:drawer\n#/macro FeedPet\n#/cast spell:883\n#/cast spell:982\n/click PLMR3" },
  [125] = { "Tracking", 132328, "#plumber:drawer\n#/cast spell:1494\n#/cast spell:19883\n/click PLMR4" },
  [126] = { "Traps & CC", 135813, "#plumber:drawer\n#/cast spell:1499\n#/cast spell:13809\n/click PLMR5" },
}
function GetNumMacros() local a, c = 0, 0 for i in pairs(MACROS) do if i <= 120 then a = a + 1 else c = c + 1 end end return a, c end
function GetMacroInfo(x) if type(x) == "string" then for _, m in pairs(MACROS) do if m[1] == x then return m[1], m[2], m[3] end end return end
  local m = MACROS[x]; if m then return m[1], m[2], m[3] end end
function GetMacroIndexByName(n) for i, m in pairs(MACROS) do if m[1] == n then return i end end return 0 end
EDITS = 0
-- A new macro goes to the first free index of its half; PICKED is the one on the cursor.
function CreateMacro(name, icon, body, perCharacter)
  assert(not COMBAT, "CreateMacro in combat")
  local i = perCharacter and 121 or 1
  while MACROS[i] do i = i + 1 end
  MACROS[i] = { name, icon, body }
  return i
end
function PickupMacro(i) PICKED = i end
function EditMacro(i, name, icon, body) assert(not COMBAT, "EditMacro in combat"); EDITS = EDITS + 1; local old = MACROS[i] or {}; MACROS[i] = { name or old[1], icon or old[2], body or old[3] }; return i end
COMBAT = false
-- The game says PLAYER_REGEN_DISABLED just before the lockdown starts: its handlers may still change
-- protected frames, whether the check set COMBAT before firing it or not.
ENTERING = false
function entering(event, fn)
  if event ~= "PLAYER_REGEN_DISABLED" then return fn() end
  local was = ENTERING
  ENTERING = true
  local ok, err = pcall(fn)
  ENTERING = was
  if not ok then error(err, 0) end
end
function InCombatLockdown() return COMBAT and not ENTERING end
KNOWN = { [14319] = true, [5118] = true, [13163] = true, [13161] = true, [883] = true, [982] = true, [1494] = true, [19883] = true, [1499] = true, [13809] = true }
SPELLNAMES = { [14319] = "Aspect of the Hawk", [5118] = "Aspect of the Cheetah", [1499] = "Freezing Trap" }
C_Spell = { GetSpellName = function(id) return SPELLNAMES[id] or ("Spell" .. id) end, GetSpellTexture = function() return 1 end,
  GetSpellCooldown = function() return { startTime = 0, duration = 0, isEnabled = true } end, IsSpellUsable = function() return true end }
C_SpellBook = { IsSpellKnown = function(id) return KNOWN[id] or false end }
-- A spellbook of one skill line holding BOOK's spells ({ id, name, sub = rank text }); empty at login.
BOOK = {}
C_SpellBook.GetNumSpellBookSkillLines = function() return 1 end
C_SpellBook.GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #BOOK } end
C_SpellBook.GetSpellBookItemInfo = function(i)
  local b = BOOK[i]; if b then return { itemType = 1, spellID = b.id, name = b.name, subName = b.sub, isPassive = false } end end
C_Container = { GetItemCooldown = function() return 0, 0, 1 end }
function GetCVarBool() return true end
WRAPS = 0
function SecureHandlerWrapScript(b, s, h, pre, post)
  if InCombatLockdown() then return blocked("SecureHandlerWrapScript", b) end
  WRAPS = WRAPS + 1; b._pre, b._post, b._header = pre, post, h end

-- Protected frames ------------------------------------------------------------------------------
BLOCKED = {} -- each change a protected frame refused in combat, as text
SECURE = {}  -- every frame made from a secure template
-- The methods the game protects (IsProtectedFunction in Forever's generated docs: SimpleFrame,
-- SimpleScriptRegion, SimpleScriptRegionResizing, SimpleRegion and SimpleButton), and SetAttribute.
PROTECTED = {}
for name in ([[ AddRoleset ClearAttribute ClearAttributes EnableGamePadButton EnableGamePadStick EnableKeyboard Hide
  Lower Raise RemoveRoleset ResizeToBoundsRect SetClampRectInsets SetClampedToScreen SetFixedFrameLevel
  SetFixedFrameStrata SetFrameLevel SetFrameStrata SetHitRectInsets SetHyperlinksEnabled SetID
  SetIgnoreParentScale SetRolesets SetScale SetShown SetToplevel SetUsingParentLevel Show StartMoving
  StartSizing StopMovingOrSizing EnableMouse EnableMouseMotion EnableMouseWheel SetCollapsesLayout
  SetMouseClickEnabled SetMouseMotionEnabled SetParent SetPassThroughButtons SetPropagateMouseClicks
  SetPropagateMouseMotion SetRoundLayoutToNearestPixel AdjustPointsOffset ClearAllPoints ClearPoint
  ClearPointsOffset SetAllPoints SetHeight SetPoint SetPointsOffset SetSize SetWidth Disable Enable
  RegisterForClicks RegisterForMouse SetEnabled SetAttribute SetFrameRef ]]):gmatch("%a+") do PROTECTED[name] = true end
-- Our own templates (Drawers.xml) that inherit secure ones.
SECURE_TEMPLATES = { ForeverGearboxDrawerRootTemplate = true }

function blocked(what, frame)
  local where = "?"
  for line in debug.traceback():gmatch("[^\n]+") do
    local at = line:match("([%w_]+%.lua:%d+)")
    if at and not line:find("stubs/game.lua", 1, true) then where = at break end
  end
  BLOCKED[#BLOCKED + 1] = ("%s on %s at %s"):format(what, frame._name or frame._template or "a frame holding or anchoring a secure one", where)
end

-- protected, explicitly: as the game's IsProtected. Every parent and anchor of a secure frame is too.
function isProtected(frame)
  if frame._secure then return true, true end
  local seen = {}
  local function reaches(f)
    if f == frame then return true end
    if seen[f] then return false end
    seen[f] = true
    if f._parent and reaches(f._parent) then return true end
    for to in pairs(f._anchors or {}) do if reaches(to) then return true end end
    return false
  end
  for _, f in ipairs(SECURE) do if reaches(f) then return true, false end end
  return false, false
end

-- The frame a SetPoint goes to: named as an object or a global's name, else the parent.
local function anchorOf(s, _, to)
  if type(to) == "string" then to = _G[to] end
  return type(to) == "table" and to or s._parent
end

-- Universal frame mock: every frame, texture, font string and animation is one of these. State
-- lives in _-prefixed fields (_shown, _point, _text, _font, ...) that checks may read directly.
-- Methods are created lazily on first access and cached on the object.
function mock(name)
  local o = { _shown = false, _alpha = 1, _scripts = {}, _name = name, _text = "" }
  return setmetatable(o, { __index = function(t, k)
    if k:match("^[%l_]") then return nil end
    local f
    if k == "Show" then f = function(s) s._shown = true; if s._scripts.OnShow then s._scripts.OnShow(s) end end
    elseif k == "Hide" then f = function(s) s._shown = false end
    elseif k == "IsShown" then f = function(s) return s._shown end
    elseif k == "SetShown" then f = function(s, v) s._shown = v and true or false end
    elseif k == "SetAlpha" then f = function(s, a) s._alpha = a end
    elseif k == "GetAlpha" then f = function(s) return s._alpha end
    elseif k == "SetWordWrap" then f = function(s, v) s._wrap = v end
    elseif k == "SetScript" then f = function(s, n, fn) s._scripts[n] = fn end
    elseif k == "HookScript" then f = function(s, n, fn) local o2 = s._scripts[n]; s._scripts[n] = function(...) if o2 then o2(...) end fn(...) end end
    elseif k == "SetText" then f = function(s, v) s._text = v end
    elseif k == "SetFontObject" then f = function(s, v) s._fontObject = v end
    elseif k == "GetRegions" then f = function(s) return unpack(s._regions or {}) end
    elseif k == "SetStatusBarColor" then f = function(s, r, g, b, a) s._sbColor = { r, g, b, a } end
    elseif k == "SetColorTexture" then f = function(s, r, g, b, a) s._solid = { r, g, b, a } end
    elseif k == "SetHorizTile" then f = function(s, v) s._horizTile = v end
    elseif k == "SetVertTile" then f = function(s, v) s._vertTile = v end
    elseif k == "SetValue" then f = function(s, v) s._value = v end
    elseif k == "SetMinMaxValues" then f = function(s, lo, hi) s._min, s._max = lo, hi end
    elseif k == "GetStatusBarTexture" then f = function(s) s._fill = s._fill or mock(); return s._fill end
    elseif k == "SetStatusBarTexture" then f = function(s, asset) s._sbt = asset; return true end
    elseif k == "GetAtlas" then f = function(s) return s._atlas end
    elseif k == "GetTexture" then f = function(s) return s._texture end
    elseif k == "SetFormattedText" then f = function(s, fmt, ...)
        local args = { ... }
        for i = 1, select("#", ...) do args[i] = tostring(args[i]) end
        s._text = string.format(fmt, unpack(args))
      end
    elseif k == "SetAlphaFromBoolean" then f = function(s, v, yes, no) s._alpha = v and (yes or 1) or (no or 0) end
    elseif k == "GetText" then f = function(s) return s._text end
    elseif k == "GetStringWidth" then f = function(s) return #tostring(s._text or "") * 6 end
    elseif k == "GetName" then f = function(s) return s._name end
    elseif k == "HasFocus" then f = function() return false end
    elseif k == "GetNumber" then f = function() return 0 end
    elseif k == "GetPoint" then f = function(s) if s._point then return unpack(s._point) end return "CENTER", nil, "CENTER", 10, 20 end
    elseif k == "IsEnabled" then f = function(s) return s._enabled end
    elseif k == "SetChecked" then f = function(s, v) s._checked = v end
    elseif k == "GetChecked" then f = function(s) return s._checked end
    elseif k == "SetEnabled" then f = function(s, v) s._enabled = v end
    elseif k == "SetAttribute" then f = function(s, a, v) s._attr = s._attr or {}; s._attr[a] = v end
    elseif k == "GetAttribute" then f = function(s, a) return s._attr and s._attr[a] end
    elseif k == "SetFrameRef" then f = function(s, a, v) s._refs = s._refs or {}; s._refs[a] = v end
    elseif k == "GetFrameRef" then f = function(s, a) return s._refs and s._refs[a] end
    elseif k == "SetSize" then f = function(s, w, h) s._w, s._h = w, h end
    elseif k == "SetTexCoord" then f = function(s, ...) s._texcoord = { ... } end
    elseif k == "SetTexture" then f = function(s, t, wrap) s._texture = t; s._wrap = wrap end
    elseif k == "SetDesaturated" then f = function(s, v) s._desaturated = v end
    elseif k == "AddMaskTexture" then f = function(s, m) s._mask = m end
    elseif k == "GetAtlas" then f = function(s) return s._atlas end
    elseif k == "SetAtlas" then f = function(s, a) s._atlas = a end
    elseif k == "GetTexCoord" then f = function(s) return 0, 0, 0, 1, 1, 0, 1, 1 end
    elseif k == "SetDrawLayer" then f = function(s, layer, sub) s._layer, s._sublayer = layer, sub end
    elseif k == "SetClipsChildren" then f = function(s, v) s._clips = v end
    elseif k == "SetBlendMode" then f = function(s, m) s._blend = m end
    elseif k == "SetHeight" then f = function(s, h) s._h = h end
    elseif k == "GetWidth" then f = function(s) return s._w or 1000 end
    elseif k == "GetHeight" then f = function(s) return s._h or 800 end
    elseif k == "GetMousePosition" then f = function() return 0.5, 0.25 end
    elseif k == "SetPoint" then f = function(s, ...)
        s._point = { ... }
        local to = anchorOf(s, ...)
        if to then s._anchors = s._anchors or {}; s._anchors[to] = true end
      end
    elseif k == "GetNormalTexture" then f = function(s) s._nt = s._nt or mock(); return s._nt end
    elseif k == "CreateTexture" or k == "CreateFontString" or k == "CreateMaskTexture" then f = function(s) local c = mock(); s._children = s._children or {}; table.insert(s._children, c); return c end
    elseif k == "GetPushedTexture" or k == "CreateAnimationGroup" or k == "CreateAnimation" then f = function() return mock() end
    elseif k == "SetGradient" then f = function(s, o, a, b) s._grad = { o, a, b } end
    elseif k == "SetOffset" then f = function(s, x, y) s._offset = { x, y } end
    elseif k == "SetFrameStrata" then f = function(s, v) s._strata = v end
    elseif k == "SetVertexColor" then f = function(s, r, g, b, a) s._vertex = { r, g, b, a } end
    elseif k == "SetWidth" then f = function(s, v) s._w = v end
    elseif k == "SetScale" then f = function(s, v) s._scale = v end
    elseif k == "GetScale" then f = function(s) return s._scale or 1 end
    elseif k == "IsProtected" then f = isProtected
    elseif k == "GetNumPoints" then f = function(s) return s._point and 1 or 0 end
    elseif k == "ClearAllPoints" then f = function(s) s._point, s._anchors = nil, nil end
    elseif k == "SetFont" then f = function(s, file, size, flags) s._font = { file, size, flags } end
    elseif k == "GetFont" then f = function(s) local t = s._font or { "Fonts\\FRIZQT__.TTF", 12, "" }; return t[1], t[2], t[3] end
    elseif k == "GetJustifyH" then f = function() return "CENTER" end
    elseif k == "SetTextColor" then f = function(s, r, g, b) s._color = { r, g, b } end
    elseif k == "GetFrameLevel" then f = function(s) return s._level or 1 end
    elseif k == "SetFrameLevel" then f = function(s, v) s._level = v end
    elseif k == "GetSize" then f = function(s) return s._w or 200, s._h or 20 end
    elseif k == "GetAtlas" then f = function(s) return s._atlas end
    elseif k == "SetParent" then f = function(s, p) s._parent = p end
    elseif k == "GetParent" then f = function(s) return s._parent end
    elseif k == "IsVisible" then f = function(s) return s._shown end
    elseif k == "GetChildren" then f = function(s) return unpack(s._kids or {}) end
    elseif k == "GetCenter" then f = function(s) if s._center then return s._center[1], s._center[2] end end
    elseif k == "IsObjectType" then f = function(s, t) return s._type == t end
    elseif k == "GetEffectiveScale" then f = function(s) return s._effectiveScale or 1 end
    elseif k == "SetReverseFill" then f = function(s, v) s._reverse = v end
    elseif k == "SetAllPoints" then f = function(s, to)
        s._allPoints = to
        to = anchorOf(s, nil, to)
        s._anchors = to and { [to] = true } or nil
      end
    elseif k == "GetTextColor" then f = function(s) return unpack(s._color or { 1, 1, 1 }) end
    elseif k == "GetTop" then f = function(s) return s._top end
    elseif k == "GetBottom" then f = function(s) return s._bottom end
    elseif k == "GetLeft" then f = function(s) return s._left end
    elseif k == "GetRight" then f = function(s) return s._right end
    elseif k == "SetupMenu" then f = function(s, fn) s._menu = fn end
    elseif k == "EnableMouse" then f = function(s, on) s._mouseOn = on end
    elseif k == "IsMouseOver" then f = function(s) return s._mouse == true end
    else f = function() end end
    if PROTECTED[k] then
      local apply = f
      f = function(s, ...)
        if InCombatLockdown() and isProtected(s) then return blocked(k, s) end
        return apply(s, ...)
      end
    end
    rawset(t, k, f); return f end })
end
-- Every frame goes into FRAMES (run.lua's gameEvent walks it) and named ones become globals. A few
-- templates get the child regions modules expect; other templates add nothing.
FRAMES = {}
function GetPhysicalScreenSize() return 2560, 1440 end
function CreateFrame(kind, name, parent, template) local f = mock(name); f._parent = parent; FRAMES[#FRAMES+1] = f; if template == "ButtonFrameTemplate" then f.Inset = mock() end
  f._template = template
  if type(template) == "string" and (template:find("Secure") or SECURE_TEMPLATES[template]) then
    f._secure = true
    SECURE[#SECURE + 1] = f
  end
  if type(template) == "string" and template:find("ActionButtonTemplate") then f.icon, f.cooldown, f.Count = mock(), mock(), mock()
    f.HotKey, f.SpellHighlightTexture, f.SpellHighlightAnim = mock(), mock(), mock(); f.SpellHighlightTexture._shown = false end
  if template == "LargeSideTabButtonTemplate" then -- Forever's side tab: its icon, checked look, click handler
    f.Icon = mock(); f.SetChecked = function(s, v) s._checked = v end
    f.SetCustomOnMouseUpHandler = function(s, fn) s._mouseUp = fn end
  end
  if template == "InputBoxInstructionsTemplate" then f.Instructions = mock() end -- its hint text
  if template == "TooltipBackdropTemplate" then f.NineSlice = mock() end
  if kind == "ItemButton" then f.icon, f.Count = mock(), mock(); f.SetItemButtonQuality = function(s, q, link) s._quality, s._qlink = q, link end end
  if name then _G[name] = f end; return f end
UIParent, GameTooltip = mock(), mock()
function GameTooltip_Hide() end
UISpecialFrames, SlashCmdList = {}, {}
function CloseSpecialWindows() end -- modules hook it (Escape)
mana = mock(); MANABAR = mana
PlayerFrame = mock()
function PlayerFrame_UpdateManaBarVisuals() end
function PlayerFrame_Update() end
function ChatEdit_InsertLink() end
MerchantFrame = mock()
MerchantFrameTab1, MerchantFrameTab2 = mock(), mock() -- Merchant and Buyback; the Stockpile tab follows Tab2
VENDOR = { { id = 3030, price = 50, stack = 200, max = 1000 }, { id = 159, price = 25, stack = 1, max = 20 } }
function GetMerchantNumItems() return #VENDOR end
function GetMerchantItemID(i) return VENDOR[i] and VENDOR[i].id end
function GetMerchantItemLink(i) return "item:" .. VENDOR[i].id end
C_MerchantFrame = { GetItemInfo = function(i) local v = VENDOR[i]; return { price = v.price, stackCount = v.stack, numAvailable = v.left or -1, hasExtendedCost = v.currency or false, isPurchasable = true } end }
function GetMerchantItemMaxStack(i) return VENDOR[i].max end
BUYS = {}
function BuyMerchantItem(i, n)
  local v = VENDOR[i]; BUYS[#BUYS+1] = { id = v.id, n = n }
  assert(n <= v.max, "amount over the purchase limit")
  local cost = math.ceil(n * v.price / v.stack)
  assert(cost <= MONEY, "bought without the gold")
  MONEY = MONEY - cost
  C_Timer.After(0.3, function() BAGS[v.id] = (BAGS[v.id] or 0) + n end)
end
Item = { CreateFromItemID = function() return { IsItemEmpty = function() return false end, ContinueOnItemLoad = function(_, fn) fn() end } end }
provider = { list = {} }
function provider:Flush() self.list = {} end
function provider:InsertTable(t) for _, v in ipairs(t) do self.list[#self.list+1] = v end end
function CreateDataProvider(t) if t then provider = setmetatable({ list = {} }, { __index = provider }); provider:InsertTable(t) end return provider end
ScrollBoxConstants = ScrollBoxConstants or { RetainScrollPosition = true }
initializer = nil
-- A view's rows come from SetElementInitializer (one template) or SetElementFactory (a template
-- per row: the factory picks one, and `initializer` runs its init on the row the check passes;
-- FACTORY_TEMPLATE says which template it picked).
function CreateScrollBoxListLinearView() return { SetElementExtent = function() end,
  SetElementExtentCalculator = function() end,
  SetElementInitializer = function(_, _, fn) initializer = fn end,
  SetElementFactory = function(_, pick)
    initializer = function(row, data)
      pick(function(template, init) FACTORY_TEMPLATE = template; if init then init(row, data) end end, data)
    end
  end } end
ScrollUtil = { InitScrollBoxListWithScrollBar = function() end }
function tContains(t, value) for _, v in pairs(t) do if v == value then return true end end return false end
MenuUtil = { CreateContextMenu = function() end }

-- Pet food, items, soft target, map, chat, cast bar, errors, loot rolls ------------------------
function strsplit(sep, str) local t = {} for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do t[#t+1] = part end return unpack(t) end
for k, v in pairs({ [6991] = "Feed Pet", [1766] = "Kick", [6552] = "Pummel", [72] = "Shield Bash", [2139] = "Counterspell",
  [8042] = "Earth Shock", [19244] = "Spell Lock", [15487] = "Silence", [1510] = "Volley", [5740] = "Rain of Fire",
  [5143] = "Arcane Missiles", [2643] = "Multi-Shot", [75] = "Auto Shot", [1120] = "Drain Soul" }) do SPELLNAMES[k] = v end
MANACOST = { [2643] = 100 }
C_Spell = C_Spell or {}
oldSpellName = C_Spell.GetSpellName
C_Spell.GetSpellName = function(id) return SPELLNAMES[id] or (oldSpellName and oldSpellName(id)) end
C_Spell.GetSpellPowerCost = function(id) if MANACOST[id] then return { { type = 0, cost = MANACOST[id], costPerSec = 0 } } end return {} end
GameFontNormal = mock()
NUM_BAG_SLOTS, NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4, 5 -- the fifth is the reagent bag
BAG0 = { 4540, 3030, 117, 4540 }
-- Replaces the C_Container above, so GetItemCooldown is gone from here on.
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #BAG0 or 0 end, GetContainerItemID = function(b, s) return b == 0 and BAG0[s] or nil end,
  GetContainerItemInfo = function() return nil end, UseContainerItem = function() end }
C_Container.GetContainerNumFreeSlots = function() return 0, 0 end -- full bags unless a check says otherwise
C_PetInfo = { CanPetEatItem = function(id) return id == 4540 or id == 117 end }
PetFrameHappiness = mock()
-- Items: ITEMCLASS gives class/subclass by item ID; item 44 is a recipe teaching spell 3275.
ITEMCLASS = { [8492] = { 15, 2 }, [8631] = { 15, 5 }, [2589] = { 7, 5 }, [44] = { 9, 0 } }
oldInstant = C_Item.GetItemInfoInstant
C_Item.GetItemInfoInstant = function(x) local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
  local c = ITEMCLASS[id]; if c then return id, nil, nil, nil, 1, c[1], c[2] end return oldInstant(id) end
C_Item.GetItemSpell = function(id) if id == 44 then return "Learn", 3275 end end
C_Item.GetItemNameByID = function(id) return ({ [2589] = "Linen Cloth", [44] = "Pattern" })[id] end
oldCount = C_Item.GetItemCount
C_Item.GetItemCount = function(id, ...) return oldCount(id, ...) end
-- Forever: ReagentsFromBankAllowed() is false, so crafting counts the bags only.
ItemUtil = { GetCraftingReagentCount = function(id) return C_Item.GetItemCount(id, false, false, false, false) end }
BAGS[2589] = 7
function GetProfessions() end
function GetProfessionInfo() end
C_TradeSkillUI = { GetProfessionInfoBySkillLineID = function() return nil end, GetRecipeInfo = function() return nil end, GetRecipeSchematic = function(spell) if spell == 3275 then return { recipeID = 1, outputItemID = 1251,
  reagentSlotSchematics = { { required = true, quantityRequired = 2, reagents = { { itemID = 2589 } } } } } end end }
C_CurrencyInfo = { GetCurrencyInfo = function() end, GetCurrencyLink = function() return nil end }
-- Soft target.
SOFT = { name = "Copper Vein", guid = "GameObject-0-1-2-3-1731-00000" }
oldName, oldGUID = UnitName, UnitGUID
function UnitName(u) if u == "softinteract" then return SOFT.name end return oldName(u) end
function UnitGUID(u) if u == "softinteract" then return SOFT.guid end if u == "pet" then return "Pet-1" end return oldGUID(u) end
function UnitIsGameObject(u) return u == "softinteract" end
SOFTICON = mock(); SOFTICON._atlas = "Cursor_Mine_32"; SOFTICON._shown = true
SOFTFRAME = mock(); SOFTFRAME._shown = true; SOFTFRAME.Icon = SOFTICON
PLATE = mock(); PLATE.UnitFrame = { SoftTargetFrame = SOFTFRAME }
C_NamePlate = { GetNamePlateForUnit = function(u) if u == "softinteract" then return PLATE end end }
CVARS = { SoftTargetIconGameObject = true }
C_CVar = { GetCVarBool = function(n) return CVARS[n] end,
  GetCVar = function(n) local v = CVARS[n]; if v == nil then return nil end return v and "1" or "0" end }
CASTING, CHANNEL = nil, nil
function UnitCastingInfo() if CASTING then return unpack(CASTING) end end
function UnitChannelInfo() if CHANNEL then return unpack(CHANNEL) end end
WORLDCURSOR = nil
C_TooltipInfo = { GetWorldCursor = function() return WORLDCURSOR end }
Enum.TooltipDataLineType = { QuestObjective = 8, QuestPlayer = 26 }
-- Map.
PINS = { { StartPlayerPing = function(p, a, b) p.pinged = { a, b } end } }
WorldMapFrame = mock()
WorldMapFrame.EnumeratePinsByTemplate = function(_, t) local i = 0; return function() i = i + 1; if t == "GroupMembersPinTemplate" then return PINS[i] end end end
-- Chat.
MODIFIED = {}
Menu = { ModifyMenu = function(tag, fn) MODIFIED[tag] = fn end }
ChatFrameUtil = { ShowChatChannelContextMenu = function() end }
CHANNELS = { [5] = { channelType = 1, zoneChannelID = 22 }, [6] = { channelType = 1, zoneChannelID = 32 } }
ADDON_SENT = {}
C_ChatInfo = { GetChannelInfoFromIdentifier = function(id) return CHANNELS[id] end,
  RegisterAddonMessagePrefix = function(p) ADDON_PREFIX = p return true end,
  SendAddonMessage = function(p, m, kind, target) ADDON_SENT[#ADDON_SENT + 1] = { p, m, kind, target } return 0 end }
Enum.SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8, AddOnMessageLockdown = 11 }
LE_PARTY_CATEGORY_INSTANCE = 2
LEFT = {}
function LeaveChannelByLocalID(id) LEFT[#LEFT+1] = id end
-- Cast bar.
PlayerCastingBarFrame = mock(); PlayerCastingBarFrame._w, PlayerCastingBarFrame._h = 200, 20
PlayerCastingBarFrame.Text = mock(); PlayerCastingBarFrame.Text._point = { "TOP", nil, "BOTTOM", 0, -2 }
PlayerCastingBarFrame.Text._font = { "Fonts\\FRIZQT__.TTF", 12, "" }
PlayerCastingBarFrame.TextBorder = mock()
PlayerCastingBarFrame.CastTimeText = mock(); PlayerCastingBarFrame.CastTimeText._point = { "LEFT", nil, "RIGHT", 10, 0 }
PlayerCastingBarFrame.CastTimeText._font = { "Fonts\\FRIZQT__.TTF", 16, "" } -- GameFontHighlightLarge
PlayerCastingBarFrame.Border = mock()
function PlayerFrame_GetManaBar() return MANABAR end
-- Errors, meter, loot.
ERROR_NAMES = { [1] = "ERR_SPELL_COOLDOWN", [2] = "ERR_INV_FULL", [3] = "ERR_OUT_OF_RAGE", [4] = "ERR_NOT_IN_GROUP" }
function GetGameMessageInfo(i) return ERROR_NAMES[i] or "ERR_UNKNOWN", 100 + i, nil end
UIErrorsFrame = mock(); UIErrorsFrame._w, UIErrorsFrame._h = 512, 60; UIErrorsFrame.errors = {}; UIErrorsFrame.AddExternalErrorMessage = function(self, m) table.insert(self.errors, m) end; UIErrorsFrame._font = { "Fonts\\FRIZQT__.TTF", 16, "" }
INSTANCE = { false, "none", 0 }
function IsInInstance() return INSTANCE[1], INSTANCE[2] end
function GetInstanceInfo() return "X", INSTANCE[2], 0, "", 5, 0, false, INSTANCE[3] end
SESSIONS = { 1, 2 }; RESETS = 0
C_DamageMeter = { GetAvailableCombatSessions = function() return SESSIONS end, ResetAllCombatSessions = function() RESETS = RESETS + 1 end }
StaticPopupDialogs, POPUPS = {}, {}
function StaticPopup_Show(n) POPUPS[#POPUPS+1] = n; return StaticPopupDialogs[n] end
function StaticPopup_Hide() end
YES, NO = "Yes", "No"
ROLLS = {}
LOOT = { [1] = 8492, [2] = 2589, [3] = 8631 }
function GetLootRollItemInfo(id) return 1, "x", 1, 3, false, true end
function GetLootRollItemLink(id) return "|Hitem:" .. LOOT[id] .. "|h" end
function RollOnLoot(id, kind) ROLLS[#ROLLS+1] = { id, kind } end
C_ToyBox = { GetToyInfo = function(id) if id == 1973 then return id, "Toy" end end }

-- Loot ----------------------------------------------------------------------------------------
LOOTSLOTS = {}   -- slot -> item still there
LOOTED = {}      -- slot asked for, in order
function GetNumLootItems() return #LOOTSLOTS end
function LootSlotHasItem(i) return LOOTSLOTS[i] == true end
function LootSlot(i) LOOTED[#LOOTED+1] = i; if not LOCKED or not LOCKED[i] then LOOTSLOTS[i] = false end end
LootFrame = mock()
CVARS.autoLootDefault = true
MODHELD = false
function IsModifiedClick() return MODHELD end
function IsAltKeyDown() return ALT end -- set ALT = true in a check to hold Alt
C_PartyInfo = { GetLootMethod = function() return LOOTMETHOD or 0, LOOTMETHOD and 0 or nil end }
Enum.LootMethod = { Masterlooter = 2 }
function UnitIsUnit(a, b) return a == b end
function UnitIsOwnerOrControllerOfUnit(owner, unit) return OWNED ~= nil and OWNED[unit] == owner end
ERR_INV_FULL = "Inventory is full."
SOUNDS = {}  -- sound IDs played, in order
SKILL_RANK_UP = "Your skill in %s has increased to %d."
ERR_QUEST_ADD_KILL_SII = "%s slain: %d/%d"
ITEM_STARTS_QUEST = "This Item Begins a Quest"
XPNOW = { xp = 100, max = 1000, level = 10 }  -- the player's experience
function UnitXP() return XPNOW.xp end
function UnitXPMax() return XPNOW.max end
function UnitLevel() return XPNOW.level end
function PlaySound(id) SOUNDS[#SOUNDS+1] = id end
BINDINGS = {} -- "CLICK Name:LeftButton" -> key
function GetBindingKey(action) return BINDINGS[action] end
function GetBindingText(key, short) return short and key:gsub("SHIFT%-", "s-") or key end
function IsBindingForGamePad(key) return key:find("^PAD") ~= nil end
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
LOOT_ITEM_PUSHED_SELF = "You receive item: %s."
LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d."
LOOT_ITEM = "%s receives loot: %s."
LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d."
YOU_LOOT_MONEY = "You loot %s"
LOOT_MONEY_SPLIT = "Your share of the loot is %s."
LOOT_MONEY_SPLIT_MOD = "Your share of the loot is %s (+%s)"
CURRENCY_GAINED = "You receive currency: %s"
CURRENCY_GAINED_MULTIPLE = "You receive currency: %sx%d"
FACTION_STANDING_INCREASED = "Your %s reputation has increased by %d."
FACTION_STANDING_DECREASED = "Your %s reputation has decreased by %d."
FACTION_STANDING_INCREASED_ACH_BONUS = "Your %s reputation has increased by %d. (+%.1f bonus)"
ITEM_QUALITY_COLORS[1].r, ITEM_QUALITY_COLORS[1].g, ITEM_QUALITY_COLORS[1].b = 1, 1, 1
ITEM_QUALITY_COLORS[0] = { r = 0.6, g = 0.6, b = 0.6, hex = "" }
ITEM_QUALITY_COLORS[2] = { r = 0.1, g = 1, b = 0, hex = "" }
ITEM_QUALITY0_DESC, ITEM_QUALITY1_DESC, ITEM_QUALITY2_DESC = "Poor", "Common", "Uncommon"
QUALITY = { [2589] = 1, [2934] = 0, [6948] = 1, [4306] = 1, [12345] = 2 }
C_Item.GetItemQualityByID = function(x) local id = tonumber(tostring(x):match("item:(%d+)")) or x; return QUALITY[id] end
function CreateColor(r, g, b, a) return { r, g, b, a } end
-- Which kind of NPC window is open: INTERACTING = Enum.PlayerInteractionType.<kind>.
Enum.PlayerInteractionType = { Banker = 8, GuildBanker = 10, CharacterBanker = 67, AccountBanker = 68 }
C_PlayerInteractionManager = { IsInteractingWithNpcOfType = function(kind) return INTERACTING == kind end }
C_CurrencyInfo.GetCurrencyInfo = function(id) if id == 1901 then return { name = "Honor", iconFileID = 99, quality = 1, quantity = 150 } end end

ColorManager = { GetAtlasDataForLootBorderItemQuality = function(q) return "loottoast-itemborder-" .. q end }

-- Buff Reminder: the player's buffs, weapon buffs, and the state driver.
DRIVERS = {}
function RegisterStateDriver(f, state, rule)
  if InCombatLockdown() then return blocked("RegisterStateDriver", f) end
  DRIVERS[#DRIVERS + 1] = { f = f, state = state, rule = rule } end
function UnitIsDeadOrGhost() return false end
C_RecentAllies = { IsSystemEnabled = function() return false end } -- no recent allies
function UnitIsGhost() return false end
function UnitHasIncomingResurrection() return false end
function IsStealthed() return false end
ON_TAXI = false
function UnitOnTaxi() return ON_TAXI end
function UnitInVehicle() return false end
function IsMounted() return MOUNTED end
function IsInGroup() return INGROUP end
function UnitIsGroupLeader() return false end
function GetPetActionInfo() end -- an empty pet bar
function IsResting() return false end
function UnitPowerMax() return 0 end
AURAS = {}
C_UnitAuras = { GetAuraDataByIndex = function(_, i) return AURAS[i] end, GetBuffDataByIndex = function() end }
function GetNumTotemSlots() return 0 end
function GetTotemInfo() end
WEAPONBUFF = {}
-- WEAPONBUFF[slot]: milliseconds left, or true for one without an end.
C_PaperDollInfo = C_PaperDollInfo or {}
C_PaperDollInfo.GetTemporaryEnchantmentInfo = function(slot) local left = WEAPONBUFF[slot]
  if left ~= nil then return { enchantID = 1, remainingTimeMs = left == true and 0 or left, chargesRemaining = 0, hasExpirationTime = left ~= true } end end
C_Item.IsUsableItem = function(id) return not UNUSABLE or not UNUSABLE[id] end
function GetInventoryItemID() end

-- Mail: MAIL holds the letters, { money, cod, gm, items = { { id, count }, ... } }. A take only asks the
-- server; a check changes MAIL and fires MAIL_INBOX_UPDATE for its answer.
MAIL, TAKEN, PENDING, FREESLOTS = {}, {}, false, 10
function GetInboxNumItems() return #MAIL, #MAIL end
function GetInboxHeaderInfo(i) local m = MAIL[i]; if not m then return end
  local n = 0; for _ in pairs(m.items or {}) do n = n + 1 end
  return nil, nil, "Sender", "Subject", m.money or 0, m.cod or 0, 30, n, false, false, false, true, m.gm or false end
function GetInboxItem(i, a) local it = MAIL[i] and MAIL[i].items and MAIL[i].items[a]; if it then return "Item", it[1], 1, it[2] end end
function HasInboxItem(i, a) return MAIL[i] and MAIL[i].items and MAIL[i].items[a] ~= nil end
function TakeInboxMoney(i) TAKEN[#TAKEN + 1] = { "money", i } end
function TakeInboxItem(i, a) TAKEN[#TAKEN + 1] = { "item", i, a } end
function AutoLootMailItem(i) TAKEN[#TAKEN + 1] = { "all", i } end
function SendMail() end
function SendMailFrame_Reset() SendMailNameEditBox:SetText("") end
C_Mail = { IsCommandPending = function() return PENDING end }
C_Container.CalculateTotalNumberOfFreeBagSlots = function() return FREESLOTS end
MailFrame = MailFrame or mock("MailFrame")
InboxFrame = mock("InboxFrame")
OpenAllMail = mock("OpenAllMail"); OpenAllMail._enabled = true
function OpenAllMail:StartOpening() self._enabled = false end
function OpenAllMail:StopOpening() self._enabled = true end
SendMailNameEditBox = mock("SendMailNameEditBox")

-- Summons and resurrections (Accept Summons and Resurrections)
SUMMON = nil -- { name, area, left, start }
SUMMONS_OK, ACCEPTED_RES, HIDDEN = 0, 0, {}
C_SummonInfo = {
  GetSummonConfirmSummoner = function() return SUMMON and SUMMON.name end,
  GetSummonConfirmAreaName = function() return SUMMON and SUMMON.area end,
  GetSummonConfirmTimeLeft = function() return SUMMON and math.max(0, SUMMON.left - now) or 0 end,
  IsSummonSkippingStartExperience = function() return SUMMON and SUMMON.start or false end,
  ConfirmSummon = function() SUMMONS_OK = SUMMONS_OK + 1 end,
  CancelSummon = function() end }
function HideSummonConfirmationDialogs() HIDDEN[#HIDDEN+1] = "summon" end
CANTELEPORT, DEAD, ENCOUNTER, CORPSE_DELAY = true, false, false, 0
function PlayerCanTeleport() return CANTELEPORT end
function UnitAffectingCombat() return COMBAT end
function AcceptResurrect() ACCEPTED_RES = ACCEPTED_RES + 1 end
function GetCorpseRecoveryDelay() return CORPSE_DELAY end
function IsEncounterInProgress() return ENCOUNTER end
C_GameRules = { IsHardcoreActive = function() return HARDCORE or false end }
GROUP, FRIENDS, GUILD = {}, {}, {}
function UnitInParty(n) return GROUP[n] or false end
function UnitInRaid() return nil end
C_FriendList = { GetFriendInfo = function(n) return FRIENDS[n] and { name = n } or nil end }
function IsInGuild() return #GUILD > 0 end
function GetNumGuildMembers() return #GUILD end
function GetGuildRosterInfo(i) return GUILD[i] end
function Ambiguate(n) return (n:gsub("%-.*$", "")) end

-- Secret values: a value listed in SECRET reads as secret.
SECRET = {}
function issecretvalue(v) return v ~= nil and SECRET[v] == true end

-- Framerate, latency, addon memory, and the game's font colors.
FPS, NET = 60, { 12.5, 3.25, 40, 55 }
function GetFramerate() return FPS end
function GetNetStats() return NET[1], NET[2], NET[3], NET[4] end
MEMORY = {}
function UpdateAddOnMemoryUsage() end
function GetAddOnMemoryUsage(i) return MEMORY[i] and MEMORY[i][2] or 0 end
C_AddOns.GetNumAddOns = function() return #MEMORY end
C_AddOns.GetAddOnInfo = function(i) return MEMORY[i] and MEMORY[i][1] end
local isLoaded = C_AddOns.IsAddOnLoaded
C_AddOns.IsAddOnLoaded = function(n) if type(n) == "number" then return MEMORY[n] ~= nil end return isLoaded(n) end
local function fontColor(r, g, b, hex)
  return { r = r, g = g, b = b, GetRGB = function(c) return c.r, c.g, c.b end,
    WrapTextInColorCode = function(_, t) return "|c" .. hex .. t .. "|r" end }
end
-- The skill-up checks swap in plain ones; a check file that reads colors calls this first.
function resetFontColors()
  RED_FONT_COLOR, YELLOW_FONT_COLOR, GREEN_FONT_COLOR = fontColor(1, 0, 0, "red"), fontColor(1, 1, 0, "yel"), fontColor(0, 1, 0, "grn")
end
resetFontColors()

-- Threat: nothing on any mob until a check sets THREAT[unit] = { tanking, status, scaled, raw }.
THREAT, ATTACKABLE = {}, {}
function UnitExists(u) return THREAT[u] ~= nil or ATTACKABLE[u] ~= nil or u == "player" end
function UnitCanAttack(_, u) return ATTACKABLE[u] == true end
function UnitIsDead() return false end
function UnitHealth() return 100 end
function UnitDetailedThreatSituation(unit) local t = THREAT[unit]; if t then return t[1], t[2], t[3], nil, t[4] end end
function GetThreatStatusColor(s) return s / 3, 0.5, 0 end

-- Server time follows the test clock; dates in local time.
function GetServerTime() return math.floor(1800000000 + now) end
date = date or os.date

-- Enemy players for Nearby Enemies: ENEMIES[unit] = { name, class, level, race, guild, guid, friend,
-- targetsMe }. A unit listed there exists, is a player, and is an enemy unless `friend`.
ENEMIES = {}
local enemyName, enemyGUID, enemyClass, enemyLevel, enemyExists, enemyIsUnit =
  UnitName, UnitGUID, UnitClass, UnitLevel, UnitExists, UnitIsUnit
function UnitName(u) local e = ENEMIES[u]; if e then return e.name, e.realm end return enemyName(u) end
function UnitGUID(u) local e = ENEMIES[u]; if e then return e.guid end return enemyGUID(u) end
function UnitClass(u) local e = ENEMIES[u]; if e then return e.class, e.class end return enemyClass(u) end
function UnitLevel(u) local e = ENEMIES[u]; if e then return e.level end return enemyLevel(u) end
function UnitExists(u) return ENEMIES[u] ~= nil or enemyExists(u) end
function UnitIsUnit(a, b)
  local e = ENEMIES[a:match("^(.-)target$") or ""]
  if e and b == "player" then return e.targetsMe == true end
  return enemyIsUnit(a, b)
end
function UnitIsPlayer(u) return ENEMIES[u] ~= nil or u == "player" or u:find("^party%d$") ~= nil end
function UnitIsEnemy(_, u) local e = ENEMIES[u]; return e ~= nil and not e.friend end
function UnitRace(u) local e = ENEMIES[u]; return e and e.race or "Orc" end
function GetGuildInfo(u) local e = ENEMIES[u]; return e and e.guild end
function UnitFactionGroup() return "Horde" end
function UnitIsPVP() return PVPFLAG == true end
function GetZoneText() return "Riverglades" end
function GetSubZoneText() return "Sunnyglade" end
function GetMaxPlayerLevel() return 60 end
MAPPOS = { 2548, 0.45, 0.51 }
RECAP = nil -- the death recap's events
C_DeathRecap = { GetRecapEvents = function() return RECAP end }
FEIGN = false
function UnitIsFeignDeath() return FEIGN end
function time() return math.floor(1800000000 + now) end

-- Nameplates (Player/NPC/Mob/Quest/Combo plates). PLATES lists the plates on screen; newPlate(unit)
-- makes one with the parts Blizzard's UnitFrame has. UNITS[unit] = { player, friend, attackable,
-- pvp, class, classification, level, name, guild, guid, power } describes a plate's unit.
PLATES, UNITS = {}, {}
function newPlate(unit)
  local plate = mock()
  local frame = mock()
  frame.unit = unit
  frame.name = mock()
  frame.PlayerLevelDiffFrame = mock()
  frame.HealthBarsContainer = mock()
  local bar = mock()
  bar.SetStatusBarColor = function(s, r, g, b) s._bar = { r, g, b } end
  bar.GetStatusBarColor = function(s) local c = s._bar or { 0, 1, 0 }; return c[1], c[2], c[3] end
  frame.HealthBarsContainer.healthBar, frame.healthBar = bar, bar
  frame.name.GetTextColor = function(s) local c = s._color or { 1, 1, 1 }; return c[1], c[2], c[3] end
  plate.UnitFrame = frame
  PLATES[unit] = plate
  return plate, frame
end
C_NamePlate.GetNamePlates = function() local list = {}; for _, p in pairs(PLATES) do list[#list+1] = p end return list end
local softPlate = C_NamePlate.GetNamePlateForUnit
C_NamePlate.GetNamePlateForUnit = function(u) return PLATES[u] or softPlate(u) end
-- BLIZZ: the color Blizzard picks. Modules hook this at login, so a check sets BLIZZ and never replaces it.
function CompactUnitFrame_UpdateHealthColor(frame) if BLIZZ then frame.healthBar:SetStatusBarColor(unpack(BLIZZ)) end end
function CompactUnitFrame_UpdateName() end
local function described(u, key, fallback) local d = UNITS[u]; if d and d[key] ~= nil then return d[key] end return fallback end
local plainIsPlayer, plainCanAttack, plainIsPVP, plainClass, plainLevel, plainName, plainGuild, plainGUID =
  UnitIsPlayer, UnitCanAttack, UnitIsPVP, UnitClass, UnitLevel, UnitName, GetGuildInfo, UnitGUID
function UnitIsPlayer(u) if UNITS[u] then return UNITS[u].player == true end return plainIsPlayer(u) end
function UnitIsFriend(_, u) return described(u, "friend", true) == true end
function UnitCanAttack(a, u) if UNITS[u] then return UNITS[u].attackable == true end return plainCanAttack(a, u) end
function UnitIsPVP(u) if UNITS[u] then return UNITS[u].pvp == true end return plainIsPVP(u) end
function UnitClass(u) if UNITS[u] and UNITS[u].class then return UNITS[u].class, UNITS[u].class end return plainClass(u) end
function UnitLevel(u) if UNITS[u] and UNITS[u].level then return UNITS[u].level end return plainLevel(u) end
function UnitName(u) if UNITS[u] and UNITS[u].name then return UNITS[u].name end return plainName(u) end
function UnitGUID(u) if UNITS[u] and UNITS[u].guid then return UNITS[u].guid end return plainGUID(u) end
function GetGuildInfo(u) if UNITS[u] then return UNITS[u].guild end return plainGuild(u) end
function UnitClassification(u) return described(u, "classification", "normal") end
local plainPowerType = UnitPowerType
function UnitPowerType(u, ...) if UNITS[u] and UNITS[u].power then return UNITS[u].power end return plainPowerType(u, ...) end
function UnitIsTapDenied() return false end
function UnitThreatSituation() return nil end
function GetQuestDifficultyColor(level) return { r = 1, g = level > 60 and 0 or 1, b = 0 } end
RAID_CLASS_COLORS = { HUNTER = { r = 0.67, g = 0.83, b = 0.45 }, ROGUE = { r = 1, g = 0.96, b = 0.41 },
  MAGE = { r = 0.25, g = 0.78, b = 0.92 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
for _, color in pairs(RAID_CLASS_COLORS) do
  color.WrapTextInColorCode = function(c, s) return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, s) end
end
COMBO = 0
function GetComboPoints() return COMBO end
TOOLTIPS = {} -- unit -> tooltip lines { { leftText, type } }
C_TooltipInfo.GetUnit = function(u)
  local lines = TOOLTIPS[u]; if not lines then return nil end
  local data = { lines = {} }
  for i, l in ipairs(lines) do data.lines[i] = { leftText = l[1], type = l[2] } end
  return data
end
Enum.TooltipDataLineType.QuestTitle = 17
Enum.NamePlateSimplifiedType = { FriendlyPlayer = 1, FriendlyNpc = 2 }
CVARS.nameplateShowFriendlyPlayers, CVARS.nameplateShowFriendlyNpcs = false, false
CVARS.nameplateShowOnlyNameForFriendlyPlayerUnits = true
CVARS.nameplateShowEnemyMinions, CVARS.nameplateShowFriendlyPlayerMinions = true, true
CVARS.nameplateShowFriendlyPlayerPets, CVARS.nameplateShowEnemyPets = true, true
CVARS.UnitNameNPC, CVARS.UnitNameFriendlyPetName = true, true
CVAR_TEXT = { nameplateSimplifiedTypes = "0" } -- CVars read as text, not as booleans
local boolCVar = C_CVar.GetCVar
C_CVar.GetCVar = function(n) if CVAR_TEXT[n] ~= nil then return CVAR_TEXT[n] end return boolCVar(n) end
C_CVar.SetCVar = function(n, v) if CVAR_TEXT[n] ~= nil then CVAR_TEXT[n] = tostring(v) else CVARS[n] = (v == "1" or v == 1 or v == true) end end
C_CVar.SetCVarBitfield = function(n, bit, on)
  local v = tonumber(CVAR_TEXT[n]) or 0
  local mask = 2 ^ (bit - 1)
  local has = math.floor(v / mask) % 2 == 1
  if on and not has then v = v + mask elseif not on and has then v = v - mask end
  CVAR_TEXT[n] = tostring(v)
end

-- Chat windows: ChatFrame1 and ChatFrame2 keep their lines (LINES[frame]) as a
-- ScrollingMessageFrame does: { text, r, g, b, extra... }.
local function named(name) local f = mock(name); _G[name] = f; return f end
function newChatFrame(i)
  local f = named("ChatFrame" .. i)
  f._name = "ChatFrame" .. i
  f._shown = true
  f.lines = {}
  f.AddMessage = function(s, text, r, g, b, ...) s.lines[#s.lines+1] = { text, r or 1, g or 1, b or 1, ... } end
  f.GetNumMessages = function(s) return #s.lines end
  f.GetMessageInfo = function(s, n) local l = s.lines[n]; if l then return unpack(l, 1, 10) end end
  f.TransformMessages = function(s, pred, fn)
    for _, l in ipairs(s.lines) do if pred(l[1], unpack(l, 2, 10)) then local t = { fn(unpack(l, 1, 10)) }; for k = 1, 10 do l[k] = t[k] end end end
  end
  f.RemoveMessagesByPredicate = function(s, pred)
    local kept = {}; for _, l in ipairs(s.lines) do if not pred(l[1], unpack(l, 2, 10)) then kept[#kept+1] = l end end; s.lines = kept
  end
  f.SetFading = function(s, on) s._fading = on end
  f.GetFading = function(s) if s._fading == nil then return true end return s._fading end
  f.SetTimeVisible = function(s, t) s._visible = t end
  f.GetTimeVisible = function(s) return s._visible or 120 end
  f.editBox = named("ChatFrame" .. i .. "EditBox")
  f.editBox.SetAltArrowKeyMode = function(s, on) s._altArrows = on end
  f.editBox.GetAltArrowKeyMode = function(s) if s._altArrows == nil then return true end return s._altArrows end
  f.editBox.AddHistoryLine = function() end
  f.editBox.SetCursorPosition = function() end
  f.editBox.HasFocus = function(s) return s._focus == true end
  f.editBox.GetAlpha = function(s) return s._alpha or 1 end
  f.buttonFrame = named("ChatFrame" .. i .. "ButtonFrame")
  local tab = named("ChatFrame" .. i .. "Tab"); tab._shown = true
  tab.GetAlpha = function(s) return s._alpha or 1 end
  f.isDocked = true
  return f
end
CHAT_FRAMES = { "ChatFrame1", "ChatFrame2" }
NUM_CHAT_WINDOWS = 2
newChatFrame(1); newChatFrame(2)
ChatFrameMenuButton = named("ChatFrameMenuButton"); ChatFrameMenuButton:SetParent(ChatFrame1.buttonFrame)
ChatFrameChannelButton = named("ChatFrameChannelButton"); ChatFrameChannelButton:SetParent(ChatFrame1.buttonFrame)
QuickJoinToastButton = named("QuickJoinToastButton"); QuickJoinToastButton._point = { "BOTTOMLEFT", nil, "TOPLEFT", 0, 0 }; QuickJoinToastButton._shown = true
GENERAL_CHAT_DOCK = { selected = ChatFrame1 }
function FCFDock_GetChatFrames() return { ChatFrame1, ChatFrame2 } end
function FCFDock_GetSelectedWindow(dock) return dock.selected end
function FCFDock_SelectWindow(dock, frame) dock.selected = frame end
function FCF_FadeInChatFrame() end
function FCF_FadeOutChatFrame() end
function FCF_OpenTemporaryWindow() local i = #CHAT_FRAMES + 1; newChatFrame(i); CHAT_FRAMES[i] = "ChatFrame" .. i; return _G["ChatFrame" .. i] end
CHAT_FRAME_FADE_OUT_TIME, CHAT_FRAME_TAB_NORMAL_NOMOUSE_ALPHA = 2, 0.2
CHAT_FILTERS, NAME_FILTERS = {}, {} -- event -> { fn }; { fn }
ChatFrameUtil.AddMessageEventFilter = function(e, fn) CHAT_FILTERS[e] = CHAT_FILTERS[e] or {}; table.insert(CHAT_FILTERS[e], fn) end
ChatFrameUtil.RemoveMessageEventFilter = function(e, fn) for i, f in ipairs(CHAT_FILTERS[e] or {}) do if f == fn then table.remove(CHAT_FILTERS[e], i) return end end end
ChatFrameUtil.AddSenderNameFilter = function(fn) table.insert(NAME_FILTERS, fn) end
ChatFrameUtil.RemoveSenderNameFilter = function(fn) for i, f in ipairs(NAME_FILTERS) do if f == fn then table.remove(NAME_FILTERS, i) return end end end
-- What the filters make of a chat event: discarded (true) or not.
function chatFilter(event, ...) for _, fn in ipairs(CHAT_FILTERS[event] or {}) do if fn(ChatFrame1, event, ...) then return true end end return false end
PLAYERINFO = {} -- guid -> level, for GetPlayerInfoByGUID
function GetPlayerInfoByGUID(guid) local l = PLAYERINFO[guid]; if l then return "Mage", "MAGE", "Human", "HUMAN", 0, "Name", "", l end end
function IsInRaid() return false end
function GetNumSubgroupMembers() return 0 end
function GetNumGroupMembers() return 0 end
SOUNDKIT = { ALARM_CLOCK_WARNING_3 = 12889, RAID_WARNING = 8959, IG_CHARACTER_INFO_OPEN = 839, IG_CHARACTER_INFO_CLOSE = 840, TELL_MESSAGE = 3081, GM_CHAT_WARNING = 15273, READY_CHECK = 8960, MAP_PING = 3175 }
DRUNK_MESSAGE_SELF1 = "You feel sober again."
DRUNK_MESSAGE_OTHER1 = "%s seems to be sobering up."
DUEL_WINNER_KNOCKOUT = "%1$s has defeated %2$s in a duel"
DUEL_WINNER_RETREAT = "%2$s has fled from %1$s in a duel"
ERR_LEARN_SPELL_S = "You have learned a new spell: %s."
CHAT_YOU_JOINED_NOTICE = "Joined Channel: [%s]"
CHAT_YOU_LEFT_NOTICE = "Left Channel: [%s]"
QUESTLOG = {} -- quest ID -> level, for C_QuestLog
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetLogIndexForQuestID = function(id) if QUESTLOG[id] then return id end end
C_QuestLog.GetInfo = function(i) return QUESTLOG[i] and { level = QUESTLOG[i] } end
-- The quest log and watch list (Track Quests by Level): QUESTS[id] = { level, trivial, complete };
-- WATCHES the watch list in order (Forever adds a quest at the top), at most 25.
QUESTS, WATCHES, SUPERTRACK = {}, {}, nil
local function watchIndex(id) for i, w in ipairs(WATCHES) do if w == id then return i end end end
C_QuestLog.GetNumQuestLogEntries = function() local n = 0; for _ in pairs(QUESTS) do n = n + 1 end; return n, n end
C_QuestLog.IsOnQuest = function(id) return QUESTS[id] ~= nil end
C_QuestLog.GetQuestDifficultyLevel = function(id) return QUESTS[id] and QUESTS[id].level or 0 end
C_QuestLog.GetTitleForQuestID = function(id) return QUESTS[id] and QUESTS[id].title end
C_QuestLog.IsQuestTrivial = function(id) return QUESTS[id] and QUESTS[id].trivial or false end
C_QuestLog.IsComplete = function(id) return QUESTS[id] and QUESTS[id].complete or false end
C_QuestLog.ReadyForTurnIn = function(id) return QUESTS[id] and QUESTS[id].complete or false end
C_QuestLog.GetNumQuestWatches = function() return #WATCHES end
C_QuestLog.GetQuestIDForQuestWatchIndex = function(i) return WATCHES[i] end
C_QuestLog.AddQuestWatch = function(id)
  if not QUESTS[id] or watchIndex(id) or #WATCHES >= 25 then return false end
  table.insert(WATCHES, 1, id); return true
end
C_QuestLog.RemoveQuestWatch = function(id)
  local i = watchIndex(id); if not i then return false end
  table.remove(WATCHES, i); return true
end
-- No atlas is known unless a check says so (C_Texture.GetAtlasInfo answers nil for a missing one).
C_Texture = { GetAtlasInfo = function() return nil end }
-- Where you are and the map pin: unknown, and no pin, unless a check sets them.
C_Map = {
  GetBestMapForUnit = function() return nil end, GetPlayerMapPosition = function() return nil end,
  GetMapInfo = function() return nil end, GetWorldPosFromMapPos = function() return nil end,
  GetMapPosFromWorldPos = function() return nil end, CanSetUserWaypointOnMap = function() return false end,
  SetUserWaypoint = function() end, ClearUserWaypoint = function() end,
  HasUserWaypoint = function() return false end, GetUserWaypoint = function() return nil end,
}
C_MountJournal = { GetMountFromItem = function() return nil end, GetMountInfoByID = function() return nil end }
C_TooltipInfo.GetHyperlink = function() return nil end
C_Spell.IsSpellDataCached = function() return true end
C_Spell.IsSpellPassive = function() return false end
C_Spell.IsSpellHarmful = function() return false end
C_Spell.IsSpellHelpful = function() return false end
C_Item.IsItemDataCachedByID = function() return true end
C_SuperTrack = C_SuperTrack or {}
C_SuperTrack.GetSuperTrackedQuestID = function() return SUPERTRACK end
C_SuperTrack.IsSuperTrackingAnything = function() return SUPERTRACK ~= nil end
C_SuperTrack.SetSuperTrackedQuestID = function(id) SUPERTRACK = id end
-- QUESTROWS: the quest log as rows ({ isHeader, title } or { questID }) when a check sets it;
-- QUESTS[id].onMap for C_QuestLog.IsOnMap; ZONE for GetRealZoneText.
QUESTROWS, ZONE = nil, "Riverglades"
local plainInfo = C_QuestLog.GetInfo
C_QuestLog.GetInfo = function(i) if QUESTROWS then return QUESTROWS[i] end return plainInfo(i) end
local plainEntries = C_QuestLog.GetNumQuestLogEntries
C_QuestLog.GetNumQuestLogEntries = function()
  if not QUESTROWS then return plainEntries() end
  local n = 0; for _, r in ipairs(QUESTROWS) do if r.questID then n = n + 1 end end
  return #QUESTROWS, n
end
C_QuestLog.IsOnMap = function(id) local q = QUESTS[id]; return q and q.onMap or false, false end
function GetRealZoneText() return ZONE end
-- Unit frames (Class Colors).
function UnitFrame_Update() end
function UnitReaction() return 2 end
function UnitPlayerControlled() return false end
function UnitIsConnected() return true end
-- Merchants (Auto Repair).
REPAIR = { can = true, cost = 0, guild = false, withdraw = 0, repaired = nil }
function CanMerchantRepair() return REPAIR.can end
function GetRepairAllCost() return REPAIR.cost, REPAIR.cost > 0 end
function RepairAllItems(guild) REPAIR.repaired = guild and "guild" or "own" end
function CanGuildBankRepair() return REPAIR.guild end
function GetGuildBankWithdrawMoney() return REPAIR.withdraw end

-- Auction house (Quick Post): posts are recorded in POSTS; AH_PRICES[itemID] is the price a check
-- finds; ItemLocation is a plain bag/slot pair.
POSTS = {}
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
  return { bag = bag, slot = slot, IsValid = function() return true end } end }
ItemLocation.CreateFromEquipmentSlot = function(_, slot)
  return { equipmentSlot = slot, IsValid = function() return true end } end
EQUIP_LOCKED = {} -- equipment slot -> true while a swap there is on its way
UNBOUND = {} -- item ID -> its bind type (Enum.ItemBind), while a copy in the bags isn't bound
Enum.ItemBind = { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3, Quest = 4 }
C_Item.IsBound = function(loc) return UNBOUND[C_Container.GetContainerItemID(loc.bag, loc.slot)] == nil end
Constants = Constants or {}
Constants.CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " }
C_Item.IsLocked = function(loc) return EQUIP_LOCKED[loc.equipmentSlot] == true end
Enum.ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }
Enum.AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 }
C_AuctionHouse = {
  PostItem = function(loc, d, q, bid, buyout) POSTS[#POSTS + 1] = { loc.bag, loc.slot, q, buyout } end,
  PostCommodity = function(loc, d, q, price) POSTS[#POSTS + 1] = { loc.bag, loc.slot, q, price } end,
  GetItemCommodityStatus = function() return 2 end,
  IsSellItemValid = function() return true end,
  GetAvailablePostCount = function() return 99 end,
  CalculateCommodityDeposit = function() return 30 end,
  CalculateItemDeposit = function() return 30 end,
  IsThrottledMessageSystemReady = function() return true end,
  SupportsCopperValues = function() return true end,
  GetItemKeyFromItem = function() return { itemID = 0 } end,
  GetItemKeyInfo = function() return nil end,
  MakeItemKey = function(id) return { itemID = id } end,
  SendSearchQuery = function() end,
  GetNumCommoditySearchResults = function() return 1 end,
  GetCommoditySearchResultInfo = function(id) return { unitPrice = AH_PRICES[id], quantity = 5, numOwnerItems = 0 } end,
  GetNumItemSearchResults = function() return 0 end,
  GetItemSearchResultInfo = function() return nil end,
  HasSearchResults = function() return false end, -- a search still loading unless a check says so
}
AH_PRICES = {}

-- A profiling clock in milliseconds (Kit.Timed, /gearbox perf).
function debugprofilestop() return os.clock() * 1000 end

-- The game's font colors, for the few checks that draw text in them.
local function fontColor(r, g, b)
  return { r = r, g = g, b = b, GetRGB = function() return r, g, b end,
    WrapTextInColorCode = function(_, s) return s end }
end
GRAY_FONT_COLOR = GRAY_FONT_COLOR or fontColor(0.5, 0.5, 0.5)
RED_FONT_COLOR = RED_FONT_COLOR or fontColor(1, 0.1, 0.1)
NORMAL_FONT_COLOR = NORMAL_FONT_COLOR or fontColor(1, 0.82, 0)

-- The game's addon profiler: SlowAddon kept the last frame busy.
Enum = Enum or {}
Enum.AddOnProfilerMetric = { SessionAverageTime = 0, RecentAverageTime = 1, LastTime = 3, PeakTime = 4 }
C_AddOnProfiler = {
  IsEnabled = function() return true end,
  GetOverallMetric = function() return 95 end,
  GetApplicationMetric = function() return 118 end,
  GetTopKAddOnsForMetric = function()
    return { { addOnName = "SlowAddon", metricValue = 80.3 }, { addOnName = "OtherAddon", metricValue = 4 },
      { addOnName = "IdleAddon", metricValue = 0.2 } }
  end,
}

-- Names every Forever client has, which modules call without asking whether they exist. Values as in
-- the client's generated documentation; each answers "nothing there" unless a check says otherwise.
Constants.MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 30 }
Constants.QuestWatchConsts = { MAX_QUEST_WATCHES = 25 }
Constants.LegacyConsts = { LEGACY_TREE_PROFESSIONS_ID = 1187 }
Enum.ItemClass = { Weapon = 2, Projectile = 6, Recipe = 9, Miscellaneous = 15 }
Enum.ItemWeaponSubclass = { Axe1H = 0, Axe2H = 1, Bows = 2, Guns = 3, Mace1H = 4, Mace2H = 5, Polearm = 6,
  Sword1H = 7, Sword2H = 8, Warglaive = 9, Staff = 10, Unarmed = 13, Dagger = 15, Thrown = 16, Crossbow = 18, Wand = 19, Fishingpole = 20 }
NUM_PET_ACTION_SLOTS = 10
function IsXPUserDisabled() return false end
C_Secrets = { ShouldAurasBeSecret = function() return false end }
Enum.ItemMiscellaneousSubclass = { CompanionPet = 2, Mount = 5 }
Enum.BagIndex = { Keyring = -1, Backpack = 0, ReagentBag = 5 }
Enum.LootSlotType = { None = 0, Item = 1, Money = 2 }
Enum.LootMethod = { Freeforall = 0, Roundrobin = 1, Masterlooter = 2, Group = 3, Needbeforegreed = 4, Personal = 5 }
Enum.UIMapType = { Zone = 3 }
Enum.CraftingReagentType = { Modifying = 0, Basic = 1 }
Enum.SpellBookSpellBank = { Player = 0 }
Enum.SpellBookItemType = { Spell = 1 }
Enum.DamageMeterSessionType = { Current = 1 }
Enum.DamageMeterType = { DamageDone = 0 }
Enum.NamePlateThreatDisplay = { HealthBarColor = 3 }
Enum.InputDeviceInterfaceType = { Gamepad = 1 }
Enum.TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Object = 4 }
BACKPACK_CONTAINER, ATTACHMENTS_MAX_RECEIVE, MERCHANT_ITEMS_PER_PAGE = 0, 16, 10
RETRIEVING_ITEM_INFO = "Retrieving item information"
SOUNDKIT.UI_MAP_WAYPOINT_SUPER_TRACK_ON = 170270
SOUNDKIT.UI_GARRISON_ARCHITECT_TABLE_BUILDING_PLACEMENT_ERROR = 47355
C_EventUtils = { IsEventValid = function() return true end }
C_InputInterfaceStyle = { GetCurrentStyle = function() return 0 end }
C_Traits = { GetConfigIDByTreeID = function() return nil end, GetNodeInfo = function() return nil end }
C_CVar.GetCVarBitfield = function() return false end
C_Item.RequestLoadItemDataByID = C_Item.RequestLoadItemDataByID or function() end
C_Spell.GetSpellAutoCast = C_Spell.GetSpellAutoCast or function() end -- nothing for a spell it does not find
C_Spell.RequestLoadSpellData = C_Spell.RequestLoadSpellData or function() end
C_DamageMeter.GetCombatSessionSourceFromType = function() return nil end
UiMapPoint = { CreateFromCoordinates = function(mapID, x, y) return { uiMapID = mapID, position = { x = x, y = y } } end }
function CreateVector2D(x, y) return { x = x, y = y } end
function GetTimePreciseSec() return debugprofilestop() / 1000 end
function debugstack() return "" end
function GetCritChance() return 0 end
function GetSpellCritChance() return 0 end
function GetShapeshiftFormID() return nil end
function GetPartyAssignment() return false end
function UnitGroupRolesAssigned() return "NONE" end
function UnitSelectionColor() return 1, 0, 0 end
function SpellIsTargeting() return false end
function GetLootThreshold() return 2 end
function GetLootSlotType() return Enum.LootSlotType.Item end
function GetLootSlotInfo() end
function GetLootSlotLink() end
function GetActiveLootRollIDs() return nil end
function PlayerHasToy() return false end
C_PetJournal = C_PetJournal or { GetPetInfoByItemID = function() end, GetNumCollectedInfo = function() return 0, 0 end }
LootFrame.ShowAnim = mock()
LootFrame.ShowAnim.IsPlaying = function() return false end
InboxTooMuchMail = mock("InboxTooMuchMail")
function GetInboxItemLink() return nil end
function IsTradeskillTrainer() return false end
function GetNumTrainerServices() return 0 end
function GetTrainerServiceNumAbilityReq() return 0 end
function GetTrainerServiceStepIndex() return nil end
function GetTrainerServiceSkillLine() return nil end
function CanAutoSetGamePadCursorControl() return false end
function HandleModifiedItemClick() end
function PanelTemplates_SetTab() end
function PanelTemplates_SetNumTabs() end
function PanelTemplates_TabResize() end
function GameTooltip_AddInstructionLine(tooltip, text) tooltip:AddLine(text, 0.1, 1, 0.1, true) end
function GetMouseFoci() return {} end
function GetCVar(n) return C_CVar.GetCVar(n) end
Minimap = mock("Minimap"); Minimap._w, Minimap._h = 140, 140; Minimap._center = { 500, 500 }
function Mixin(object, ...)
  for _, mixin in ipairs({ ... }) do for k, v in pairs(mixin) do object[k] = v end end
  return object
end
ShrinkUntilTruncateFontStringMixin = { SetFontObjectsToTry = function(self, ...) self._fonts = { ... } end }
NineSliceUtil = { ApplyLayout = function(frame, layout, kit)
  frame._look = kit
  for piece in pairs(layout) do
    if type(rawget(frame, piece)) ~= "table" then frame[piece] = frame:CreateTexture() end
  end
end }
Menu.GetManager = function() return { GetOpenMenu = function() return nil end } end
ChatFrameUtil.GetColoredChatName = function() return "name" end
ChatFrameUtil.InsertLink = function() return false end
