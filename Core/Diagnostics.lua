-- /fgb profile's timing and the Troubleshooting Log, on ns.Kit. Loaded right after Kit.lua (Kit.Timer
-- names its timers with Kit.Site and runs them under Kit.Timed) and before Host.lua, which times
-- every module event and hook with Kit.Timed.
--
--   Kit.Timed(module, what, fn, ...)                       fn(...) timed while a profile runs
--   Kit.PerfStart/PerfStop/PerfOn                          /fgb profile
--   Kit.NoteStartup(what, ms), Kit.Startup()               what loading and OnEnable cost
--   Kit.Log(module, list, entry), LogCount, Logging        the Troubleshooting Log (player's choice)
--   Kit.LogSwitch, LogSave, LogResume                      the log's lifetime (Troubleshoot module)
--   Kit.Site()                                             "File.lua:line" of a Kit helper's caller
local _, ns = ...
local Kit = ns.Kit
local L = ns.L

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

-- Notes one timed call of key that began at start, then hands back fn's values, however many.
local function noteTimed(key, start, ...)
    local spent = debugprofilestop() - start
    depth = depth - 1
    if not perf then return ... end -- stopped from inside the call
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
    return ...
end

-- fn(...) timed under "<module's name>: <what>" (the name built only while timing: no garbage off).
---@param module GearboxModule|nil
---@param what string
---@param fn function
---@return any ...
function Kit.Timed(module, what, fn, ...)
    if not perf then return fn(...) end
    local key = timedKey(module, what)
    depth = depth + 1
    return noteTimed(key, debugprofilestop(), fn(...))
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
ns.Test.Diagnostics = { LogData = function() return log end } -- this character's log, for the checks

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
---@param module GearboxModule
---@param list string
---@param entry table plain values only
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
---@param module GearboxModule
---@param key string
---@param n? number 1 when nil
function Kit.LogCount(module, key, n)
    if not log then return end
    local counts = moduleLog(module).counts
    counts[key] = (counts[key] or 0) + (n or 1)
end

-- On: this character's log, carried on (class, race and level refreshed, for context), and the
-- profile. Off: every log deleted and the profile stopped if the log started it.
---@param on boolean
function Kit.LogSwitch(on)
    if on then
        local db = ns.DB()
        local all = type(db.troubleshoot) == "table" and db.troubleshoot or {}
        if all.modules then all = {} end -- the first build's single log
        db.troubleshoot = all
        local first, realm = tostring((UnitName("player")) or "?"), GetRealmName and GetRealmName()
        local key = Kit.FullName("player") or "?"
        if type(realm) == "string" and realm ~= "" then key = key .. "-" .. realm end -- empty on Forever
        local _, class = UnitClass("player")
        local _, race = UnitRace("player")
        -- Logs from before the surname counted ("First", and "First-" from the first build): taken over
        -- by the character of that class and race, since another one can share the first name.
        for _, old in ipairs({ first, first .. "-" }) do
            local was = all[old]
            if all[key] == nil and type(was) == "table" and was.class == class and was.race == race then
                all[key], all[old] = was, nil
            end
        end
        local mine = all[key]
        if type(mine) ~= "table" or type(mine.modules) ~= "table" then mine = { modules = {}, sessions = 0 } end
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
---@return string|nil
function Kit.Site()
    local stack = debugstack and debugstack(2, 6, 0)
    if type(stack) ~= "string" then return nil end
    for file, line in stack:gmatch("([%w_]+%.lua)%]?:(%d+)") do
        if file ~= "Kit.lua" and file ~= "Host.lua" then return file .. ":" .. line end
    end
end

local startup = {} -- what -> ms, since this login or /reload (a module turned on again: the latest)
---@param what string
---@param ms number
function Kit.NoteStartup(what, ms)
    if type(ms) == "number" then startup[what] = ms end
end
-- What starting up cost, the slowest first: { { what, ms }, ... }.
---@return { [1]: string, [2]: number }[]
function Kit.Startup()
    local out = {}
    for what, ms in pairs(startup) do out[#out + 1] = { what, ms } end
    table.sort(out, function(x, y) return x[2] > y[2] end)
    return out
end

-- /fgb profile ---------------------------------------------------------------------------------------
-- "/fgb profile" (or "perf"): start timing every module's events, hooks and timers; again: what
-- they cost, slowest first, with the slowest frame we made and how many frames we kept over 5 ms.
-- Both times it lists what starting up cost (loading the files, each module's OnEnable), noted at
-- every login and /reload, when no profile can be running yet.
local PERF_SHOWN, STARTUP_SHOWN = 10, 6
local function startupLine()
    local list = Kit.Startup()
    if #list == 0 then return end
    local parts = {}
    for i = 1, math.min(STARTUP_SHOWN, #list) do
        local e = list[i]
        parts[i] = L.PERF_STARTUP_PART:format(e[1] == "files" and L.PERF_STARTUP_FILES or e[1], e[2])
    end
    ns.Say(nil, L.PERF_STARTUP:format(table.concat(parts, ", ")))
end

-- Also the Troubleshooting Log page's Profile button.
function ns.Profile()
    if not Kit.PerfOn() then
        Kit.PerfStart()
        ns.Say(nil, L.PERF_TIMING_ON)
        startupLine()
        return
    end
    local seconds = math.floor(GetTime() - (Kit.perfStarted or GetTime()) + 0.5)
    local list, sum = Kit.PerfStop()
    Kit.LogResume() -- the Troubleshooting Log keeps timing
    if #list == 0 then
        ns.Say(nil, L.PERF_TIMING_NONE:format(seconds))
    else
        local worst = sum.worst
        ns.Say(nil, L.PERF_TIMING_RESULT:format(seconds, worst and worst.ms or 0, worst and worst.key or "-", sum.slowFrames))
    end
    for i = 1, math.min(PERF_SHOWN, #list) do
        local e = list[i]
        ns.Say(nil, L.PERF_TIMING_LINE:format(e[1], e[4], e[2], e[3], e[5]))
    end
    startupLine()
end
