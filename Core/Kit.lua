-- The helpers every module uses (ns.Kit). Loaded before Host.lua: a timer or a
-- coalesced call is made while a module's file loads, and Host cancels them when it turns off.
--
--   Kit.IsReadable(v), IsText(v, nonEmpty), IsNumber(v)   secret-value checks
--   Kit.HasEvent(event)                                    whether this client has the event
--   Kit.SpellbookRanks()                                   name -> { id, rank }: best known rank of each spell
--   Kit.MeterTotals(), Kit.BlendRatio(...)                 the fight's damage per spell; learned ratios
--   Kit.AfterCombat(fn)                                    now, or once combat ends
--   Kit.Timer(module)                                      a restartable one-shot timer
--   Kit.Coalesce(fn, delay, module)                        a call that runs once per burst
--   Kit.IsKeyDown(key)                                     "shift", "ctrl", "alt" or "none"
--   Kit.Timed, PerfStart/Stop/On, NoteStartup, Startup     /fgb profile's timing
--   Kit.Log(module, list, entry), LogCount, Logging        the Troubleshooting Log (player's choice)
--   Kit.Options.Chat(desc), Options.Key(key, name, desc)   options every module builds alike
--   Kit.Colors                                             the text colors every module uses
--   Kit.ItemTooltip.AddInfo/ItemID/Start                    lines on item tooltips (one block)
--   Kit.EditMode, Kit.NewItemMarks                          Mover.lua, ItemMarks.lua
local _, ns = ...
local L = ns.L

local Kit = {}
ns.Kit = Kit

-- Secret values ---------------------------------------------------------------------------------
-- Forever hides some values from addons (secret values). Arithmetic or comparison on one is an
-- error, so anything read from the game in combat is checked first.

function Kit.IsReadable(value)
    return not (issecretvalue and issecretvalue(value))
end

function Kit.IsText(value, nonEmpty)
    if issecretvalue and issecretvalue(value) or type(value) ~= "string" then
        return false
    end
    return not nonEmpty or value ~= ""
end

-- A unit's name as the game shows it. On Forever, UnitName's second value is the character's
-- surname, which Blizzard joins to the first name with CHARACTERNAME_SURNAME_SEPARATOR
-- (NameUtil.FormatUnitNameForDisplay, Blizzard_FrameXMLUtil/Camelot/NameUtil.lua, forever branch).
-- Our own join, so no Blizzard code runs from ours. nil when the name is secret or unknown.
function Kit.UnitFullName(unit)
    local name, surname = UnitName(unit)
    if not Kit.IsText(name, true) then return nil end
    if Kit.IsText(surname, true) then
        local consts = Constants and Constants.CharacterNameSeparatorConsts
        local sep = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR
        return name .. (Kit.IsText(sep) and sep or " ") .. surname
    end
    return name
end

function Kit.IsNumber(value)
    return not (issecretvalue and issecretvalue(value)) and type(value) == "number"
end

-- Registering an event the client doesn't have is an error; Forever is still changing.
function Kit.HasEvent(event)
    local utils = C_EventUtils
    if type(event) ~= "string" then return false end
    return not (utils and utils.IsEventValid) or utils.IsEventValid(event) and true or false
end

-- Damage meter ----------------------------------------------------------------------------------
-- What a spell really did, to correct an estimate read from its description. The meter's numbers
-- are secret during combat (GetCombatSessionSourceFromType: SecretWhenInCombat), so read after it.

---The player's damage per spell ID in the fight that just ended, or nil while the meter isn't ready.
function Kit.MeterTotals()
    local meter = C_DamageMeter
    local types = Enum.DamageMeterSessionType and Enum.DamageMeterType
    if not (meter and meter.GetCombatSessionSourceFromType and types) then return nil end
    local ok, source = pcall(meter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current,
        Enum.DamageMeterType.DamageDone, UnitGUID("player"))
    if not (ok and type(source) == "table" and type(source.combatSpells) == "table") then return nil end
    local totals = {}
    for _, spell in ipairs(source.combatSpells) do
        if Kit.IsNumber(spell.spellID) and Kit.IsNumber(spell.totalAmount) then
            totals[spell.spellID] = (totals[spell.spellID] or 0) + spell.totalAmount
        end
    end
    return totals
end

---Blends a measured ratio into `store[key]` ({ ratio, weight }), weighted by `count` against what was
---learned before (whose weight stops counting at `cap`). Ratios outside [min, max] are ignored.
function Kit.BlendRatio(store, key, r, count, min, max, cap)
    if not (Kit.IsNumber(r) and r >= min and r <= max and count > 0) then return false end
    local old = store[key]
    local weight = type(old) == "table" and Kit.IsNumber(old.weight) and math.min(old.weight, cap) or 0
    local blended = ((weight > 0 and old.ratio or 0) * weight + r * count) / (weight + count)
    store[key] = { ratio = math.floor(blended * 1000 + 0.5) / 1000, weight = weight + count }
    return true
end

-- Spellbook -------------------------------------------------------------------------------------

-- "Rank 4" -> 4, in any language (the number is the only digits). 0 when there is no rank.
local function rankIn(text)
    if not Kit.IsText(text) then return 0 end
    return tonumber(text:match("(%d+)")) or 0
end

-- name -> { id, rank }: the highest rank of every active spell in the player's spellbook, the rank
-- read from its "Rank N" subtext (Forever renumbers some ranks, so the IDs' order says nothing).
function Kit.SpellbookRanks()
    local book = C_SpellBook
    local out = {}
    if not (book and book.GetNumSpellBookSkillLines and book.GetSpellBookSkillLineInfo and book.GetSpellBookItemInfo) then
        return out
    end
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or 1
    for line = 1, book.GetNumSpellBookSkillLines() or 0 do
        local info = book.GetSpellBookSkillLineInfo(line)
        if info and Kit.IsNumber(info.itemIndexOffset) and Kit.IsNumber(info.numSpellBookItems) then
            for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = book.GetSpellBookItemInfo(i, bank)
                local id, name = item and item.spellID, item and item.name
                if item and item.itemType == spellType and Kit.IsNumber(id) and Kit.IsText(name, true)
                    and not item.isPassive then
                    local rank = rankIn(Kit.IsText(item.subName, true) and item.subName
                        or C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id))
                    local have = out[name]
                    if not have or rank > have.rank then out[name] = { id = id, rank = rank } end
                end
            end
        end
    end
    return out
end

-- Errors in our callbacks are reported but never stop what called them.
local function report(err)
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) end
end

function Kit.Call(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then report(err) end
end

-- Timing (/fgb profile): while on, every module event, hook and timer is timed with
-- debugprofilestop under "module: what", to find what makes a hitch in game. Off by default; off,
-- it costs one check per call. Kept per key: total ms, calls, the longest call, calls over SLOW ms.
-- Kept per frame (GetTime() is the same all through one): our ms in it, to name the frame we made
-- slowest and count those over SLOW ms. Startup (loading and each module's OnEnable) is always
-- noted, since a profile can't be running yet then: Kit.NoteStartup, Kit.Startup.
local SLOW = 5
local perf -- { [key] = { total ms, calls, peak ms, slow calls } } while timing
local frameAt, frameMs, frameTop, frameTopMs = nil, 0, nil, 0
local worst, slowFrames = nil, 0
local depth = 0
Kit.perfStarted = nil

local function closeFrame()
    if frameAt and frameMs > 0 then
        if frameMs > SLOW then slowFrames = slowFrames + 1 end
        if not worst or frameMs > worst.ms then worst = { ms = frameMs, key = frameTop } end
    end
    frameAt, frameMs, frameTop, frameTopMs = nil, 0, nil, 0
end

-- "<module's name>: <what>", made once per pair (timing may run all session with the
-- Troubleshooting Log).
local timedKeys = setmetatable({}, { __mode = "k" })
local function timedKey(module, what)
    local m = module or timedKeys
    local keys = timedKeys[m]
    if not keys then
        keys = {}
        timedKeys[m] = keys
    end
    local key = keys[what]
    if not key then
        key = tostring(module and module.name or "?") .. ": " .. tostring(what)
        keys[what] = key
    end
    return key
end

-- fn(...) timed under "<module's name>: <what>" (the name built only while timing: no garbage off).
function Kit.Timed(module, what, fn, ...)
    if not perf then return fn(...) end
    local key = timedKey(module, what)
    depth = depth + 1
    local start = debugprofilestop()
    local a, b, c = fn(...)
    local spent = debugprofilestop() - start
    depth = depth - 1
    if not perf then return a, b, c end -- stopped from inside the call
    local s = perf[key]
    if not s then
        s = { 0, 0, 0, 0 }
        perf[key] = s
    end
    s[1], s[2] = s[1] + spent, s[2] + 1
    if spent > s[3] then s[3] = spent end
    if spent > SLOW then s[4] = s[4] + 1 end
    if depth == 0 then -- an outer call: its time counts once for the frame
        local now = GetTime()
        if now ~= frameAt then
            closeFrame()
            frameAt = now
        end
        frameMs = frameMs + spent
        if spent > frameTopMs then frameTop, frameTopMs = key, spent end
    end
    return a, b, c
end

function Kit.PerfStart()
    perf = {}
    frameAt, frameMs, frameTop, frameTopMs, worst, slowFrames, depth = nil, 0, nil, 0, nil, 0, 0
    Kit.perfStarted = GetTime()
end

-- The timings so far, slowest peak first: { { key, total, calls, peak, slow }, ... }, and a summary
-- { worst = { ms, key } or nil, slowFrames = n }; nil when off.
function Kit.PerfStop()
    if not perf then return nil end
    closeFrame()
    local out = {}
    for key, s in pairs(perf) do out[#out + 1] = { key, s[1], s[2], s[3], s[4] } end
    table.sort(out, function(x, y) return x[4] > y[4] end)
    perf = nil
    return out, { worst = worst, slowFrames = slowFrames }
end

function Kit.PerfOn() return perf ~= nil end

-- Troubleshooting Log -----------------------------------------------------------------------------
-- What modules guessed and how it turned out, to read from the saved file after a /reload:
-- ForeverGearboxDB.troubleshoot["Name-Realm"], one log per character (the player's own), kept across
-- /reload and logins so a character's learning shows over several sessions. Only while the player
-- turns it on (module GearboxTroubleshoot): off, Kit.Log and Kit.LogCount do nothing and every
-- character's log is deleted. Never sent anywhere; never another player's name. Each list keeps its
-- last LOG_MAX entries, stamped with t (GetTime, 2 decimals), combat and session (that log's login
-- count). While on, the profile above runs too, and the session's timings are saved at logout
-- (Kit.LogSave), replacing the last session's.
local LOG_MAX = 80
local log           -- the saved table while on
local logOwnsPerf   -- the log started the profile, so it stops it

function Kit.Logging() return log ~= nil end
function Kit.LogData() return log end -- this character's log, for the checks

local function moduleLog(module)
    local name = tostring(module and module.name or "?")
    local m = log.modules[name]
    if not m then
        m = { counts = {} }
        log.modules[name] = m
    end
    return m
end

-- entry (a table of plain values) added to the module's `list`. Secret values must not be passed.
function Kit.Log(module, list, entry)
    if not log then return end
    local m = moduleLog(module)
    local items = m[list]
    if not items then
        items = {}
        m[list] = items
    end
    entry.t = math.floor(GetTime() * 100) / 100
    entry.combat = InCombatLockdown() and true or false
    entry.session = log.sessions
    if #items >= LOG_MAX then table.remove(items, 1) end
    items[#items + 1] = entry
end

-- Adds n (default 1) to the module's counter `key`.
function Kit.LogCount(module, key, n)
    if not log then return end
    local counts = moduleLog(module).counts
    counts[key] = (counts[key] or 0) + (n or 1)
end

-- On: this character's log, carried on (class, race and level refreshed, for context), and the
-- profile. Off: every log deleted and the profile stopped if the log started it.
function Kit.LogSwitch(on)
    if on then
        local db = ns.DB()
        local all = type(db.troubleshoot) == "table" and db.troubleshoot or {}
        if all.modules then all = {} end -- the first build's single log
        db.troubleshoot = all
        local name, realm = UnitName("player"), GetRealmName and GetRealmName()
        local key = tostring(name or "?")
        if type(realm) == "string" and realm ~= "" then key = key .. "-" .. realm end -- empty on Forever
        if all[key] == nil and all[key .. "-"] ~= nil then -- the first build added "-" for an empty realm
            all[key], all[key .. "-"] = all[key .. "-"], nil
        end
        local mine = all[key]
        if type(mine) ~= "table" or type(mine.modules) ~= "table" then mine = { modules = {}, sessions = 0 } end
        local _, class = UnitClass("player")
        local _, race = UnitRace("player")
        mine.class, mine.race, mine.level = class, race, UnitLevel("player")
        mine.sessions = (tonumber(mine.sessions) or 0) + 1
        mine.lastLogin = date and date("%Y-%m-%d %H:%M:%S") or "?"
        all[key] = mine
        log = mine
        if not perf then
            Kit.PerfStart()
            logOwnsPerf = true
        end
    else
        log = nil
        ns.DB().troubleshoot = nil
        if logOwnsPerf and perf then Kit.PerfStop() end
        logOwnsPerf = nil
    end
end

-- At logout and /reload: the profile's timings so far (slowest peak first, top LOG_MAX) and startup.
function Kit.LogSave()
    if not (log and perf) then return end
    closeFrame()
    local out = {}
    for key, s in pairs(perf) do
        out[#out + 1] = { what = key, totalMs = math.floor(s[1] * 100) / 100, calls = s[2],
            peakMs = math.floor(s[3] * 100) / 100, slowCalls = s[4] }
    end
    table.sort(out, function(x, y) return x.peakMs > y.peakMs end)
    for i = LOG_MAX + 1, #out do out[i] = nil end
    log.timing = { seconds = math.floor(GetTime() - (Kit.perfStarted or GetTime())), worstFrame = worst,
        slowFrames = slowFrames, list = out, startup = Kit.Startup and Kit.Startup() or nil }
end

-- /fgb profile stopped the profile the log was using: start it again.
function Kit.LogResume()
    if log and not perf then
        Kit.PerfStart()
        logOwnsPerf = true
    end
end

-- Where the caller of a Kit helper sits ("Leveling.lua:775"): the first line of the stack outside
-- Kit.lua. Read once, when a timer is made at load, so timers have names in a profile. Nil where the
-- client gives no stack (the offline tests).
function Kit.Site()
    local stack = debugstack and debugstack(2, 6, 0)
    if type(stack) ~= "string" then return nil end
    for file, line in stack:gmatch("([%w_]+%.lua)%]?:(%d+)") do
        if file ~= "Kit.lua" and file ~= "Host.lua" then return file .. ":" .. line end
    end
end

local startup = {} -- what -> ms, since this login or /reload (a module turned on again: the latest)
function Kit.NoteStartup(what, ms)
    if type(ms) == "number" then startup[what] = ms end
end
-- What starting up cost, the slowest first: { { what, ms }, ... }.
function Kit.Startup()
    local out = {}
    for what, ms in pairs(startup) do out[#out + 1] = { what, ms } end
    table.sort(out, function(x, y) return x[2] > y[2] end)
    return out
end

-- Combat ------------------------------------------------------------------------------------------

local waiting = {}
local combatFrame = CreateFrame("Frame")
combatFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local list = waiting
    waiting = {}
    for _, fn in ipairs(list) do
        Kit.Call(fn)
    end
end)

function Kit.AfterCombat(fn)
    if not InCombatLockdown() then
        Kit.Call(fn)
        return
    end
    if #waiting == 0 then
        combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    end
    waiting[#waiting + 1] = fn
end

-- Timers ------------------------------------------------------------------------------------------
-- Made once per module while its file loads. Nothing starts or runs while the module is off, and
-- Host cancels every one of a module's timers when it turns off (module._timers).

local function own(module, timer)
    module._timers = module._timers or {}
    module._timers[#module._timers + 1] = timer
end

function Kit.Timer(module)
    assert(type(module) == "table", "Kit.Timer(module)")
    local handle
    local timer = {}
    local what = "timer " .. (Kit.Site() or "?")
    function timer:Start(seconds, fn)
        self:Cancel()
        if not module.enabled then return false end
        handle = C_Timer.NewTimer(seconds, function()
            handle = nil
            if module.enabled then Kit.Timed(module, what, Kit.Call, fn) end
        end)
        return true
    end
    function timer:Cancel()
        if handle then
            handle:Cancel()
            handle = nil
        end
    end
    function timer:IsPending()
        return handle ~= nil
    end
    own(module, timer)
    return timer
end

-- Returns queue, cancel. queue() runs `fn` once, `delay` seconds after the first call of a burst;
-- calls made while one is waiting are dropped.
function Kit.Coalesce(fn, delay, module)
    assert(type(fn) == "function" and type(module) == "table", "Kit.Coalesce(fn, delay, module)")
    local timer = Kit.Timer(module)
    local function queue()
        if module.enabled and not timer:IsPending() then
            timer:Start(delay or 0, fn)
        end
    end
    local function cancel()
        timer:Cancel()
    end
    return queue, cancel
end

-- Returns queue, cancel. queue() runs `fn` once a burst of calls has been quiet for `delay`
-- seconds, or `maxWait` seconds after the burst's first call at the latest. For events that come
-- in hundreds (GET_ITEM_INFO_RECEIVED as a profession window loads its items), where Coalesce
-- would run `fn` every `delay` seconds for as long as the burst lasts.
function Kit.Debounce(fn, delay, maxWait, module)
    assert(type(fn) == "function" and type(module) == "table", "Kit.Debounce(fn, delay, maxWait, module)")
    local timer, first = Kit.Timer(module), nil
    local function run()
        first = nil
        fn()
    end
    local function queue()
        if not module.enabled then return end
        local now = GetTime()
        first = first or now
        local wait = math.min(delay, math.max(0, first + maxWait - now))
        timer:Start(wait, run)
    end
    local function cancel()
        first = nil
        timer:Cancel()
    end
    return queue, cancel
end

-- Keys --------------------------------------------------------------------------------------------

local KEY_DOWN = {
    shift = function() return IsShiftKeyDown() end,
    ctrl = function() return IsControlKeyDown() end,
    alt = function() return IsAltKeyDown() end,
}

function Kit.IsKeyDown(key)
    local test = KEY_DOWN[key]
    return test ~= nil and test() and true or false
end

-- Options -----------------------------------------------------------------------------------------

Kit.Options = {}

-- The "Chat Messages" checkbox for a module that uses module:Print; its defaults need chat = true.
function Kit.Options.Chat(description)
    return { key = "chat", name = L.CHAT_MESSAGES, description = description }
end

-- A modifier key to hold; its default is one of shift, ctrl, alt, none.
function Kit.Options.Key(key, name, description)
    return { key = key, name = name, description = description, choices = {
        { "shift", SHIFT_KEY or "Shift" },
        { "ctrl", CTRL_KEY or "Ctrl" },
        { "alt", ALT_KEY or "Alt" },
        { "none", NONE or "None" },
    } }
end

-- Colors ------------------------------------------------------------------------------------------
-- One set of text colors for every module, { r, g, b }: the game's own font colors where it has one
-- (SharedColorConstants.lua), so a warning is the red of the game's error text, a gain the green of
-- its instruction lines. `gray` is ours: a note under something (a timestamp, "no price yet");
-- `disabled` is the game's gray for what can't be used now.

local function gameColor(color, r, g, b)
    if type(color) == "table" and type(color.r) == "number" then return { color.r, color.g, color.b } end
    return { r, g, b }
end

Kit.Colors = {
    gold = gameColor(NORMAL_FONT_COLOR, 1, 0.82, 0),
    white = gameColor(HIGHLIGHT_FONT_COLOR, 1, 1, 1),
    red = gameColor(RED_FONT_COLOR, 1, 0.125, 0.125),
    green = gameColor(GREEN_FONT_COLOR, 0.1, 1, 0.1),
    orange = gameColor(ORANGE_FONT_COLOR, 1, 0.5, 0.25),
    disabled = gameColor(GRAY_FONT_COLOR, 0.5, 0.5, 0.5),
    gray = { 0.6, 0.6, 0.6 },
}

local COLORS = Kit.Colors

-- Item tooltips -------------------------------------------------------------------------------------
-- module:OnItemInfo(fn) (Host.lua) calls fn(tooltip, data) after the game fills in an item tooltip;
-- these add lines in one style: the label in gold, its value to the right in `color`.

local function rgb(color)
    if type(color) == "table" then return color[1], color[2], color[3] end
    local c = COLORS[color] or COLORS.white
    return c[1], c[2], c[3]
end

-- Opens an item in Blizzard's auction house Buy tab through the house window's own search
-- (SetSearchText and the search bar's StartSearch, as a Shift click on a link does): Buy mode when
-- SetSearchText refuses in the current one, the category filter cleared. Returns whether it searched:
-- not while the house is closed or the item's name isn't loaded yet.
function Kit.SearchAuctionHouse(itemID)
    local frame = _G.AuctionHouseFrame
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    local bar = frame and frame:IsShown() and frame.SearchBar
    if not (bar and Kit.IsText(name, true) and frame.SetSearchText and bar.StartSearch) then return false end
    if not frame:SetSearchText(name) then
        local modes = _G.AuctionHouseFrameDisplayMode
        if not (modes and modes.Buy and frame.SetDisplayMode) then return false end
        frame:SetDisplayMode(modes.Buy)
        if not frame:SetSearchText(name) then return false end
    end
    if frame.CategoriesList and frame.CategoriesList.SetSelectedCategory then
        frame.CategoriesList:SetSelectedCategory(nil)
    end
    bar:StartSearch()
    return true
end

-- Whether Blizzard's auction house window is open.
function Kit.AuctionHouseOpen()
    local frame = _G.AuctionHouseFrame
    return frame ~= nil and frame:IsShown() and true or false
end

Kit.ItemTooltip = {}

-- Our lines on an item tooltip form one block, set apart from the game's lines and other addons'
-- by an empty line before it, as the game sets apart its own sections. Host's post call marks each
-- tooltip it is about to fill (Start); the first of our lines on it adds the gap.
local gapDue = setmetatable({}, { __mode = "k" })
function Kit.ItemTooltip.Start(tooltip)
    if tooltip then gapDue[tooltip] = true end
end

-- align "right" (default): label left, text right. "inline": one line, label then text, in color.
function Kit.ItemTooltip.AddInfo(tooltip, label, text, color, align)
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    text = tostring(text or "")
    local r, g, b = rgb(color)
    if gapDue[tooltip] then
        gapDue[tooltip] = nil
        if (tooltip.NumLines and tooltip:NumLines() or 0) > 0 then tooltip:AddLine(" ") end
    end
    if align == "inline" then
        tooltip:AddLine(text ~= "" and (label .. " " .. text) or label, r, g, b)
    else
        tooltip:AddDoubleLine(label, text, 1, 0.82, 0, r, g, b)
    end
end

-- The item ID of a tooltip's data, or nil.
function Kit.ItemTooltip.ItemID(data)
    local id = type(data) == "table" and data.id
    return Kit.IsNumber(id) and id or nil
end
