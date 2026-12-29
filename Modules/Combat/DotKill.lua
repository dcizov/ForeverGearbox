-- DoT Kill Prediction (module GearboxDotKill): the damage your damage-over-time spells will still
-- do to your target, striped on the end of its health bar (target frame and nameplate), and a
-- skull beside the bar while that is enough to kill it, so you can stop casting and move on.
--
-- Which debuffs: every harmful aura you cast on the target (C_UnitAuras.GetUnitAuras "HARMFUL|
-- PLAYER") whose description reads "<damage> ... over <duration>": the number right before the
-- aura's own duration is the periodic damage, one more before it an initial hit (Immolate,
-- Moonfire, Rake). Found by the numbers, not the words, so any client language and any class
-- (Corruption, Bane of Agony, Shadow Word: Pain, Serpent Sting, Rend ...). Siphon Life gives a
-- per-tick amount (every 3 s) instead. Left: damage x time left / duration (Bane of Agony deals
-- more at the end, so its estimate errs low).
--
-- Health is secret (UnitHealth SecretReturns): StatusBars compare. The shade is a reverse-filled
-- bar over the health bar's own fill (max = health, value = damage left), so it covers the part of
-- the remaining health the DoTs will take. The skull rides the end of a long bar clipped to one
-- icon, visible only once the value reaches the max (as Execute Icon).
--
-- Corrected by what the damage meter saw (Kit.MeterTotals after combat, per spell name, kept per
-- character): each aura's share that ran while you watched it (plus its initial hit) is the
-- estimate; an aura lost from sight early (target changed) keeps its spell out of that fight.
--
-- Every cast is timed at once, with its duration from the game's tables (Data/DotDurations.lua,
-- tools/gen_dot_durations.py), else the one its aura showed before: an opening shot is cast while auras can be
-- read but lands in combat, where they can't (C_Secrets.ShouldAurasBeSecret; reading then raises; enemy auras in
-- combat). Where they can, the aura itself takes over once it is there, and a cast that left none goes. Single
-- fields that come back secret are skipped.
--
-- Per mob: switching targets puts a mob's DoTs aside (`mobs`, by GUID, or by nameplate where the game hides it) and
-- coming back shows what is left. Only the target's hits are watched, so an unproven one gets time for its next
-- tick then. All are forgotten when combat ends. A cast counts for the mob targeted when it was sent.
--
-- A cast counts on the target only when UNIT_SPELLCAST_SENT named it (a [@focus] or mouseover cast
-- names another mob; an unreadable name is taken as the target). One that missed, was resisted or met an
-- immune mob is taken out again: UNIT_COMBAT names the outcome and its school (only the amount is secret),
-- not whose it was, so the first one that fits right after the cast (or once a bolt or arrow can have
-- arrived) counts as the cast's. What the failed cast had replaced runs on. A white swing in the same
-- instant as a bleed can be taken for the bleed's outcome. Channels (Drain Life, Drain Soul,
-- Mind Flay) count while you channel them: their total over the channel's own start and end
-- (UnitChannelInfo: haste and pushback included), ended by UNIT_SPELLCAST_CHANNEL_STOP.
--
-- Many immune mobs get no such report (a sting on a poison-immune elemental, 2026-12-29). So a timed DoT must
-- also tick: no hit of its school when its first tick is due (ns.DotTicks, plus the longest flight) takes it
-- out, and that kind of mob is remembered (`immune`, by NPC ID): there the spell counts only once it has ticked,
-- which also clears the mark. Someone else's hit of the same school at that moment can pass for a tick.
--
-- Look: thin white stripes (Textures/DotStripes.tga) over that part of the health, a little
-- darker, in a thin white outline that is thicker where the DoT damage starts. A mask cuts all of it to the bar's shape, as Blizzard's own overlays are:
-- on the target frame Blizzard's mask atlas, on a nameplate, which has none, ours (DotShape.tga: the cut
-- corners and dark rim of the health texture). Both files: tools/gen_dot_stripes.py.
-- The outline on a nameplate is not masked (the dark rim would swallow it) but lies further inside.
-- No color of its own: the bar's says the threat (Threat Colors), and stays readable.
-- The skull is left of the target frame's bar, above the right end of a nameplate's
-- (clear of quest and raid icons left of it), SKULL_FRAME / SKULL_PLATE px times the size option.
-- A reversed health bar (draining toward the other side) gets the stripes from its other end. The
-- update loop's frame is hidden (no OnUpdate) while nothing is tracked.
--
-- Troubleshooting Log (Kit.Log, while the player has it on): each DoT tracked (name; aura, cast or
-- channel; start; duration; estimate), each fight's outcome (mob name, never a player's; the most
-- DoT damage left that was shown; died, survived or switched target), learned
-- ratios, and counts of aura reads allowed or hidden and of target hits with a readable or secret
-- amount (both seen hidden in combat on 2026-12-19; counted to notice if a patch changes that).
-- Whether the skull showed can't be logged: the skull bar is laid out from secret health, and
-- measuring it (GetRight) is blocked ("Can't measure restricted regions", 2026-12-19).
--
-- Frames: ours, anchored to TargetFrame...HealthBarsContainer.HealthBar's fill and the target's
-- nameplate (plate.UnitFrame.healthBar); nothing is set on Blizzard's. The game restacks nameplates
-- all the time, so our level is read from the bar again at every update. The stripes still lie over
-- the name and health numbers (seen in game, at the bar's own level), so on a nameplate they are drawn
-- once more above it, cut off to that part: outside it Blizzard's own show.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxDotKill", L.DOTKILL_DESC, {
    enabled = true,
    targetFrame = true,
    plates = true,
    skullSize = 100, -- percent
    ratios = {},    -- spell name -> { ratio, weight }
    durations = {}, -- spell name -> seconds, for timing from the cast when auras can't be read
    immune = {},    -- NPC ID -> { spell name -> true }: it never ticked on this kind of mob
})

module.title = L.DOTKILL_TITLE
module.category = "combat"
module.perCharacter = { ratios = true, durations = true, immune = true }
local test -- the Test action: a sample skull and bar for a few seconds (defined below)
module.actions = {
    { name = L.DOTKILL_TEST_NAME, button = L.DOTKILL_TEST_BUTTON, description = L.DOTKILL_TEST_DESC,
      fn = function() test() end },
}

module.options = {
    { key = "targetFrame", name = L.DOTKILL_TARGET, description = L.DOTKILL_TARGET_DESC },
    { key = "plates", name = L.DOTKILL_PLATES, description = L.DOTKILL_PLATES_DESC },
    { key = "skullSize", advanced = true, name = L.DOTKILL_SKULL_SIZE, description = L.DOTKILL_SKULL_SIZE_DESC,
      min = 60, max = 200, step = 10, format = "%d%%" },
}

local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local LONG = 1000
local EVERY = 0.1 -- seconds between updates while DoTs tick
local RATIO_BOUNDS = { min = 0.3, max = 3, cap = 10 }
local METER_TRIES, METER_WAIT = 6, 0.5
-- Per-tick descriptions ("Transfers 15 health ... every 3 sec. Lasts 30 sec."): the tick interval.
local TICK_FORM = { [18265] = 3, [18879] = 3, [18880] = 3, [18881] = 3, -- Siphon Life
    [689] = 1, [699] = 1, [709] = 1, [7651] = 1, [11699] = 1, [11700] = 1, -- Drain Life
    [403677] = 1, [403685] = 1, [403686] = 1, [403687] = 1, [403688] = 1, [403689] = 1 }
local SKULL_FRAME, SKULL_PLATE = 26, 22
-- White and black over the health, so the bar keeps its color.
local GAP = { 0, 0, 0, 0.25 } -- between the stripes; darker, one threat color passes for another
local STRIPE = { 1, 1, 1, 1 } -- light: dark ones were lost beside the dark, empty end of the bar
local LINE = { 1, 1, 1, 1 } -- the outline
local STRIPES = "Interface\\AddOns\\ForeverGearbox\\Textures\\DotStripes"
local SHAPE = "Interface\\AddOns\\ForeverGearbox\\Textures\\DotShape"
local OUTSIDE = "CLAMPTOBLACKADDITIVE" -- a mask's wrap mode: nothing shows beyond it
local LINE_WIDTH = 2 -- where the damage starts; the other sides 1, in whole pixels
local PLATE_INSET = 2 -- from a nameplate bar's edge: there the outline's corners fit in the bar's cut ones
local FILL = "Interface\\Buttons\\WHITE8X8"
-- UNIT_COMBAT's words for a cast that did nothing; true: only swings and shots, never a spell.
local AVOIDED = { MISS = false, RESIST = false, IMMUNE = false, EVADE = false, REFLECT = false,
    DODGE = true, PARRY = true, DEFLECT = true }
local PHYSICAL = 1 -- school mask
local BEFORE, AFTER = 0.1, 0.4 -- seconds around a cast in which its outcome comes
local FAR = 41 -- yards: the longest flight waited for
local EARLY, LATE = 0.2, 0.5 -- seconds a tick may come before and after its time
local sent = {} -- the last cast UNIT_SPELLCAST_SENT named: guid, other (it went to another mob), key (the target's)

-- auraInstanceID (or "cast:"..name) -> { name, id, dot, direct, applied, duration, expires }. A timed one also
-- has start, flight, tickBy (its first tick must have come by then) until it is proven, before (the start of an
-- unproven cast it replaced), and is held (not shown) on a mob remembered as immune.
local tracked = {}
local pending = {}   -- "cast:"..name -> { entry, replaced = { key -> entry }, at, till }: outcome not known yet
local avoided       -- { action, school, at }: the last one on the target, which can come before the cast's event
local hasEnemy = false -- an enemy is targeted
local targetKey -- which mob it is: its GUID, or "plate:" and its nameplate's unit; nil when neither can be read
local mobs = {} -- key -> tracked, of mobs you switched away from
local fight, dirty = {}, {} -- name -> { count, expected }; names lost from sight this fight
local displays = {}  -- "frame" / "plate" -> { holder, shade, window, skullBar }
local ticker
local meterRetry = Kit.Timer(module) -- made once; Host cancels it when the module turns off

-- Troubleshooting Log -------------------------------------------------------------------------------

local function round(v) return math.floor(v * 100 + 0.5) / 100 end
local outcome -- the enemy your DoTs are on: { mob, start, most }

local function logAuras(readable)
    if not Kit.Logging() then return end
    Kit.LogCount(module, (readable and "aurasReadable" or "aurasHidden") .. (InCombatLockdown() and "InCombat" or ""))
end

local function logDot(entry, how)
    if not Kit.Logging() then return end
    Kit.Log(module, "dots", { name = entry.name, how = how, applied = round(entry.applied), duration = entry.duration,
        estimate = math.floor(entry.dot + entry.direct + 0.5) })
    if not outcome then
        local mob = UnitName("target")
        if UnitIsPlayer("target") == true or not Kit.IsText(mob, true) then mob = "?" end
        outcome = { mob = mob, start = GetTime(), most = 0 }
    end
end

local function fightOver(how)
    if outcome and Kit.Logging() then
        Kit.Log(module, "outcomes", { mob = outcome.mob, how = how, mostLeft = math.floor(outcome.most + 0.5),
            lasted = round(GetTime() - outcome.start) })
    end
    outcome = nil
end

-- Description --------------------------------------------------------------------------------------

-- The numbers of a description in order, percentages left out; thousands separators dropped.
local function numbers(text)
    local list = {}
    text = text:gsub("(%d)[,%.](%d%d%d)", "%1%2")
    for num, pct in text:gmatch("(%d+%.?%d*)%s*(%%?)") do
        if pct == "" then list[#list + 1] = tonumber(num) end
    end
    return list
end

---Periodic damage and initial hit from a description, given the aura's duration.
local function parse(desc, duration, spellID)
    if not (Kit.IsText(desc, true) and Kit.IsNumber(duration) and duration > 0) then return nil end
    local nums = numbers(desc)
    local every = TICK_FORM[spellID]
    if every then
        for _, n in ipairs(nums) do
            if math.abs(n - duration) >= 0.5 and n ~= every then return n * duration / every, 0 end
        end
        return nil
    end
    local at
    for i, n in ipairs(nums) do
        if math.abs(n - duration) < 0.5 then at = i end
    end
    if not at or at < 2 then return nil end
    return nums[at - 1], at > 2 and nums[at - 2] or 0
end

local function ratioOf(name)
    local saved = module.db.ratios[name]
    return type(saved) == "table" and Kit.IsNumber(saved.ratio) and saved.ratio or 1
end

-- Learning -----------------------------------------------------------------------------------------

-- An aura's share that ran (from applied until `untilT`), plus its initial hit, into the fight.
local function credit(entry, untilT)
    local ran = math.max(0, math.min(untilT, entry.expires) - entry.applied)
    local tally = fight[entry.name] or { count = 0, expected = 0 }
    tally.count = tally.count + 1
    tally.expected = tally.expected + entry.dot * math.min(1, ran / entry.duration) + (entry.direct or 0)
    fight[entry.name] = tally
end

-- Takes back what credit(entry, untilT) added.
local function uncredit(entry, untilT)
    local tally = fight[entry.name]
    if not tally then return end
    local ran = math.max(0, math.min(untilT, entry.expires) - entry.applied)
    tally.count = tally.count - 1
    tally.expected = tally.expected - entry.dot * math.min(1, ran / entry.duration) - (entry.direct or 0)
    if tally.count <= 0 then fight[entry.name] = nil end
end

-- The target changed: what still runs is put aside for when you come back, and its spells are out of this
-- fight (nobody sees how long it ran). A channel ends with it.
local function leaveTarget()
    local now = GetTime()
    if tracked.channel then dirty[tracked.channel.name] = true; tracked.channel = nil end
    for key, entry in pairs(tracked) do
        if entry.expires <= now then
            credit(entry, now)
            tracked[key] = nil
        else
            dirty[entry.name] = true
        end
    end
    if targetKey and next(tracked) then mobs[targetKey] = tracked end
    tracked, avoided = {}, nil
    wipe(pending)
end

-- What still runs on the mob now targeted.
local function returnToTarget()
    local now = GetTime()
    for key, dots in pairs(mobs) do
        for k, entry in pairs(dots) do
            if entry.expires <= now then dots[k] = nil end
        end
        if not next(dots) then mobs[key] = nil end
    end
    if not (targetKey and mobs[targetKey]) then return end
    tracked, mobs[targetKey] = mobs[targetKey], nil
    for _, entry in pairs(tracked) do -- its ticks went unseen: wait for the next
        if entry.tickBy then entry.tickBy = math.max(entry.tickBy, now + ns.DotTicks[entry.id] + LATE) end
    end
end

local function learn(tries)
    if not next(fight) then return wipe(dirty) end
    if InCombatLockdown() then
        wipe(fight); wipe(dirty)
        return
    end
    local totals = Kit.MeterTotals()
    if not totals then
        if tries > 1 then meterRetry:Start(METER_WAIT, function() learn(tries - 1) end) else wipe(fight); wipe(dirty) end
        return
    end
    local byName = {}
    for id, total in pairs(totals) do
        local name = C_Spell.GetSpellName(id)
        if Kit.IsText(name, true) then byName[name] = (byName[name] or 0) + total end
    end
    for name, tally in pairs(fight) do
        local total = byName[name]
        if not dirty[name] and total and total > 0 and tally.expected > 0 then
            Kit.BlendRatio(module.db.ratios, name, total / tally.expected, tally.count, RATIO_BOUNDS)
            local r = module.db.ratios[name]
            Kit.Log(module, "learned", { spell = name, fight = round(total / tally.expected), ratio = r and r.ratio,
                weight = r and r.weight })
        end
    end
    wipe(fight); wipe(dirty)
end

local function onCombatEnd()
    if outcome then -- out of combat the target's state reads
        local dead = UnitIsDead("target")
        fightOver(dead == true and "died" or "survived")
    end
    local now = GetTime()
    wipe(mobs)
    wipe(pending) -- what they replaced is in this fight's learning for good
    for _, entry in pairs(tracked) do
        credit(entry, now)
        -- what still ticks after combat isn't in this fight's meter: start it over
        entry.applied, entry.direct = now, 0
    end
    learn(METER_TRIES)
end

-- Reading the target's DoTs ------------------------------------------------------------------------

-- Whether addons may read auras now. Where not (C_Secrets.ShouldAurasBeSecret), an aura read raises
-- an error from addon code ("RequiresUnitAuraAccess", FailureMode Error) and names this addon.
local function aurasReadable()
    local secrets = C_Secrets
    if secrets and secrets.ShouldAurasBeSecret then
        local ok, hidden = pcall(secrets.ShouldAurasBeSecret)
        if not ok or hidden ~= false then return false end
    end
    return true
end

-- Our debuffs on the target; nil when they can't be read (restricted auras raise).
local function ourAuras()
    local ok, auras = pcall(C_UnitAuras.GetUnitAuras, "target", "HARMFUL|PLAYER")
    return ok and type(auras) == "table" and auras or nil
end

-- UNIT_AURA on the target: start, refresh and end what we track.
-- Ended ones (time ran out) out of what's tracked, into the fight.
local function dropEnded(now)
    for key, entry in pairs(tracked) do
        if entry.expires <= now then
            credit(entry, now)
            tracked[key] = nil
        end
    end
end

local function scanAuras()
    if not hasEnemy then return end
    local auras = aurasReadable() and ourAuras()
    logAuras(auras)
    if not auras then return dropEnded(GetTime()) end -- running on; new casts timed (onCast)
    local now, seen = GetTime(), {}
    for _, aura in ipairs(auras) do
        local id, key = aura.spellId, aura.auraInstanceID
        local duration, expires = aura.duration, aura.expirationTime
        if Kit.IsNumber(id) and Kit.IsReadable(key) and key ~= nil and Kit.IsNumber(duration) and duration > 0
            and Kit.IsNumber(expires) then
            local name = C_Spell.GetSpellName(id)
            local dot, direct = parse(C_Spell.GetSpellDescription(id), duration, id)
            local channelled = tracked.channel and tracked.channel.name == name
            local cast = Kit.IsText(name, true) and tracked["cast:" .. name]
            local old = cast and expires - duration < cast.start - EARLY -- what a recast still in the air replaces
            if dot and dot > 0 and Kit.IsText(name, true) and not channelled and not old then
                seen[key] = true
                module.db.durations[name] = duration
                tracked["cast:" .. name] = nil -- the aura itself is readable after all
                local entry = tracked[key]
                if entry and math.abs(entry.expires - expires) > 0.1 then -- refreshed
                    credit(entry, now)
                    entry = nil
                end
                if not entry then
                    tracked[key] = { name = name, id = id, dot = dot, direct = direct,
                        applied = expires - duration, duration = duration, expires = expires, proven = true }
                    logDot(tracked[key], "aura")
                end
            end
        end
    end
    for key, entry in pairs(tracked) do
        -- A timed cast whose aura isn't there though it must have landed did nothing.
        local waiting = key == "channel" or entry.landBy and now <= entry.landBy
        if not seen[key] and not (waiting and entry.expires > now) then
            if entry.landBy then dirty[entry.name] = true else credit(entry, now) end
            tracked[key] = nil
        end
    end
end

-- Which mob the target is; nil when the game hides its GUID and it has no nameplate.
local function mobKey()
    local guid = UnitGUID("target")
    if not Kit.IsReadable(guid) then
        local plate = C_NamePlate.GetNamePlateForUnit("target")
        local unit = plate and plate.UnitFrame and plate.UnitFrame.unit
        return Kit.IsText(unit, true) and "plate:" .. unit or nil
    end
    return guid
end

-- Whether a cast sent at this name went to another mob than the target.
local function atAnother(name)
    if not Kit.IsText(name, true) then return false end
    local target = UnitName("target")
    return Kit.IsText(target, true) and name ~= target
end

local function onSent(_, _, targetName, castGUID)
    if not (Kit.IsReadable(castGUID) and castGUID) then return end
    sent.guid, sent.other = castGUID, atAnother(targetName)
    sent.key = UnitCanAttack("player", "target") == true and mobKey() or nil
end

-- Whether an outcome of this kind and school can be this spell's: a spell is never dodged or parried, and
-- a pet's or party member's miss mostly has another school. 0, or nothing in our table: unknown.
local function fits(spellID, school, meleeOnly)
    local own = ns.DotSchools[spellID]
    if not own then return true end
    if meleeOnly and own ~= PHYSICAL then return false end
    return not Kit.IsNumber(school) or school == 0 or bit.band(school, own) ~= 0
end

-- Whether a hit is surely of this spell's school.
local function sameSchool(spellID, school)
    local own = ns.DotSchools[spellID]
    return own ~= nil and Kit.IsNumber(school) and bit.band(school, own) ~= 0
end

-- The kind of a mob (its NPC ID); nil for players, pets and where the game hides it.
local function kindOf(key)
    return key and tonumber(key:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")) or nil
end

local function isImmune(name, key)
    local kind = kindOf(key)
    local spells = kind and module.db.immune[kind]
    return type(spells) == "table" and spells[name] == true
end

local function setImmune(name, immune)
    local kind, all = kindOf(targetKey), module.db.immune
    if not kind then return end
    if immune then
        if type(all[kind]) ~= "table" then all[kind] = {} end
        all[kind][name] = true
    elseif type(all[kind]) == "table" then
        all[kind][name] = nil
        if not next(all[kind]) then all[kind] = nil end
    end
end

-- A timed DoT that never took hold: out, and its spell out of this fight's learning (an earlier cast of it
-- may have been counted).
local function neverTicked(key, entry)
    tracked[key], pending[key] = nil, nil
    dirty[entry.name] = true
    setImmune(entry.name, true)
    Kit.LogCount(module, "castsNeverTicked")
end

local function dropTickless()
    local now = GetTime()
    for key, entry in pairs(tracked) do
        if entry.tickBy and now > entry.tickBy then
            neverTicked(key, entry)
        end
    end
end

-- Whether a tick of this DoT is due: a period after it landed, or another one later. An unproven cast it replaced
-- may have kept its own rhythm; an initial hit of the new one is none of its ticks.
local function tickDue(entry, now)
    local period = ns.DotTicks[entry.id]
    local function fitsRhythm(start)
        local ran = now - start
        return ran >= period - EARLY and (ran + EARLY) % period <= EARLY + entry.flight + LATE
    end
    if fitsRhythm(entry.start) then return true end
    return entry.before ~= nil and (entry.direct == 0 or now - entry.start > entry.flight + AFTER) and fitsRhythm(entry.before)
end

-- A hit on the target: the first tick of what waits for one.
local function onTick(school)
    local now = GetTime()
    for _, entry in pairs(tracked) do
        if entry.tickBy and sameSchool(entry.id, school) and tickDue(entry, now) then
            entry.tickBy, entry.held, entry.proven = nil, nil, true
            setImmune(entry.name, false)
        end
    end
end

-- The cast did nothing: out of what's tracked, and what it had replaced runs on.
local function takeBack(key, cast)
    pending[key] = nil
    if tracked[key] ~= cast.entry then return end
    tracked[key] = nil
    local now = GetTime()
    for old, entry in pairs(cast.replaced) do
        uncredit(entry, cast.at)
        tracked[old] = entry
        -- a tick meanwhile went to the failed cast: wait for the next
        if entry.tickBy then entry.tickBy = math.max(entry.tickBy, now + ns.DotTicks[entry.id] + LATE) end
    end
    dropEnded(now)
end

-- UNIT_COMBAT on the target: the outcome of a cast still waiting for one.
local function onOutcome(action, school)
    if not (Kit.IsText(action) and hasEnemy) then return end
    local now, meleeOnly = GetTime(), AVOIDED[action]
    if meleeOnly == nil and action ~= "WOUND" then return end
    local key, cast -- the newest one it fits
    for k, waiting in pairs(pending) do
        if now > waiting.till then
            pending[k] = nil
        elseif fits(waiting.entry.id, school, meleeOnly) and (action == "IMMUNE" or not waiting.landed)
            and not (cast and cast.at >= waiting.at) then
            key, cast = k, waiting
        end
    end
    if action == "WOUND" then
        -- It hit, so a later miss is another's; its damage over time can still meet an immunity. A spell
        -- without an initial hit says nothing here: that was a tick or someone else's.
        if cast and (cast.entry.direct > 0 or ns.DotSchools[cast.entry.id] == PHYSICAL) then cast.landed = true end
        return
    end
    if not cast then
        if action == "IMMUNE" then -- to its ticks
            for k, entry in pairs(tracked) do
                if entry.tickBy and sameSchool(entry.id, school) and tickDue(entry, now) then return neverTicked(k, entry) end
            end
        end
        avoided = { action = action, school = school, at = now }
        return
    end
    Kit.LogCount(module, "castsAvoided")
    if action == "IMMUNE" and sameSchool(cast.entry.id, school) then setImmune(cast.entry.name, true) end
    takeBack(key, cast)
end

-- A DoT cast: timed from the cast, on the mob it was sent at.
local function onCast(_, _, castGUID, spellID)
    if not Kit.IsNumber(spellID) then return end
    local dots, mob = tracked, targetKey
    if Kit.IsReadable(castGUID) and castGUID and castGUID == sent.guid then
        if sent.other then return end
        if sent.key and sent.key ~= targetKey then -- you switched targets during the cast
            mob = sent.key
            mobs[mob] = mobs[mob] or {}
            dots = mobs[mob]
        end
    end
    local here = dots == tracked
    if here and not hasEnemy then return end
    local name = C_Spell.GetSpellName(spellID)
    if not Kit.IsText(name, true) then return end
    if here and tracked.channel and tracked.channel.id == spellID then return end -- a channel's cast event: counted already
    local duration = ns.DotDurations[spellID] or module.db.durations[name]
    if not Kit.IsNumber(duration) then return end
    local dot, direct = parse(C_Spell.GetSpellDescription(spellID), duration, spellID)
    if not dot then return end
    local key, now = "cast:" .. name, GetTime()
    -- A recast replaces what ran of that spell, whether it was read from its aura or timed.
    local replaced, proven, before = {}, false, nil
    for k, entry in pairs(dots) do
        if entry.name == name and k ~= "channel" then
            if here then credit(entry, now) end
            dots[k], replaced[k] = nil, entry
            proven = proven or entry.proven
            before = entry.before or entry.start
        end
    end
    local speed = ns.DotSpeeds[spellID]
    local flight = speed and FAR / speed or 0
    local entry = { name = name, id = spellID, dot = dot, direct = direct, applied = now, duration = duration,
        expires = now + duration, start = now, flight = flight, landBy = now + flight + AFTER,
        proven = proven } -- what ran before has ticked: this mob isn't immune
    dots[key] = entry
    if ns.DotTicks[spellID] and not proven then
        entry.before = before
        entry.tickBy = now + flight + ns.DotTicks[spellID] + LATE
        entry.held = isImmune(name, mob) or nil
    end
    if not here then
        dirty[name] = true -- nobody sees how long it runs
        return
    end
    logDot(entry, "cast")
    pending[key] = { entry = entry, replaced = replaced, at = now, till = entry.landBy }
    if avoided and not speed and now - avoided.at <= BEFORE and fits(spellID, avoided.school, AVOIDED[avoided.action]) then
        Kit.LogCount(module, "castsAvoided")
        takeBack(key, pending[key])
    end
    avoided = nil
end

-- Channels: tracked from the channel's own times; "channel" is its key.
local function onChannel()
    local name, _, _, startMS, endMS, _, _, spellID = UnitChannelInfo("player")
    local old = tracked.channel
    if not (Kit.IsNumber(startMS) and Kit.IsNumber(endMS) and Kit.IsNumber(spellID) and endMS > startMS) then
        if old then credit(old, GetTime()); tracked.channel = nil end
        return
    end
    if old and old.id == spellID then -- pushback or haste: the same channel, new end
        old.expires = endMS / 1000
        old.duration = old.expires - old.applied
        return
    end
    if old then credit(old, GetTime()) end
    tracked.channel = nil
    if not hasEnemy then return end
    local base = ns.DotDurations[spellID]
    local dot = base and parse(C_Spell.GetSpellDescription(spellID), base, spellID)
    if not (dot and dot > 0 and Kit.IsText(name, true)) then return end
    tracked.channel = { name = name, id = spellID, dot = dot, direct = 0, applied = startMS / 1000,
        duration = (endMS - startMS) / 1000, expires = endMS / 1000 }
    tracked["cast:" .. name], pending["cast:" .. name] = nil, nil -- the cast event came first
    logDot(tracked.channel, "channel")
end

local function onChannelStop()
    local entry = tracked.channel
    if entry then
        credit(entry, GetTime())
        tracked.channel = nil
    end
end

---Damage the tracked DoTs will still do, learned ratios applied.
local function damageLeft()
    local now, left = GetTime(), 0
    for _, entry in pairs(tracked) do
        if entry.expires > now and not entry.held then
            left = left + entry.dot * (entry.expires - now) / entry.duration * ratioOf(entry.name)
        end
    end
    return left
end

-- Display ------------------------------------------------------------------------------------------

local function newDisplay()
    local d = {}
    d.holder = CreateFrame("Frame", nil, UIParent)
    d.shade = CreateFrame("StatusBar", nil, d.holder)
    d.shade:SetStatusBarTexture(FILL)
    d.shade:SetStatusBarColor(GAP[1], GAP[2], GAP[3], GAP[4])
    d.shade:SetReverseFill(true)
    -- The stripes keep their size and place on the bar; this frame cuts them, and the line, to the part.
    d.stripeFrame = CreateFrame("Frame", nil, d.shade)
    d.stripeFrame:SetClipsChildren(true)
    d.stripes = d.stripeFrame:CreateTexture(nil, "ARTWORK")
    d.stripes:SetTexture(STRIPES, "REPEAT", "REPEAT")
    d.stripes:SetHorizTile(true)
    d.stripes:SetVertTile(true)
    d.stripes:SetVertexColor(STRIPE[1], STRIPE[2], STRIPE[3], STRIPE[4])
    d.outline = {} -- start, finish, top, bottom
    for i = 1, 4 do
        d.outline[i] = d.stripeFrame:CreateTexture(nil, "ARTWORK", nil, 1)
        d.outline[i]:SetColorTexture(LINE[1], LINE[2], LINE[3], LINE[4])
    end
    d.mask = d.shade:CreateMaskTexture()
    d.mask:SetTexture(SHAPE, OUTSIDE, OUTSIDE)
    d.shade:GetStatusBarTexture():AddMaskTexture(d.mask)
    d.stripes:AddMaskTexture(d.mask)
    d.textClip = CreateFrame("Frame", nil, d.holder) -- the bar's texts again, only where the stripes are
    d.textClip:SetClipsChildren(true)
    d.textFrame = CreateFrame("Frame", nil, d.textClip)
    d.textFrame:SetAllPoints(d.textClip)
    d.texts = {}
    d.window = CreateFrame("Frame", nil, d.holder)
    d.window:SetClipsChildren(true)
    d.window:SetFrameStrata("HIGH") -- above the target frame's own art, which covered it
    d.skullBar = CreateFrame("StatusBar", nil, d.window)
    d.skullBar:SetPoint("RIGHT", d.window, "RIGHT")
    d.skullBar:SetStatusBarTexture(FILL)
    d.skullBar:SetStatusBarColor(0, 0, 0, 0)
    d.skull = d.skullBar:CreateTexture(nil, "ARTWORK")
    d.skull:SetTexture(SKULL)
    d.skull:SetPoint("RIGHT", d.skullBar:GetStatusBarTexture(), "RIGHT")
    d.holder:Hide()
    return d
end

-- Keeps a display at its health bar's own level, stripes and copied texts above it.
-- What can't be read stays as it was.
local function keepLevel(d)
    local level, strata = d.bar:GetFrameLevel(), d.bar:GetFrameStrata()
    level = Kit.IsNumber(level) and level or d.level
    strata = Kit.IsText(strata) and strata or d.strata
    if level == d.level and strata == d.strata then return end
    d.level, d.strata = level, strata
    if strata then d.holder:SetFrameStrata(strata) end
    if level then
        d.holder:SetFrameLevel(level)
        d.shade:SetFrameLevel(level)
        d.stripeFrame:SetFrameLevel(level + 1)
        d.textClip:SetFrameLevel(level + 2)
        d.textFrame:SetFrameLevel(level + 3)
    end
    d.window:SetFrameStrata("HIGH") -- after the holder's, which its children take on
end

-- The texts on a nameplate's bar again: name, health and percent.
local function attachTexts(d, plate, healthBar)
    d.sources = plate and Kit.PlateTexts(plate, healthBar) or {}
    d.textClip:ClearAllPoints()
    d.textClip:SetAllPoints(d.shade:GetStatusBarTexture())
    Kit.CopyTexts(d.textFrame, d.sources, d.texts)
end

-- Lays the part over the health bar's fill and sizes its outline, in units of that bar rounded to whole
-- pixels (at least one). On a nameplate the part lies a little inside: at the fill's own size it came out a
-- pixel taller at the top and bottom, over the inner lines of Blizzard's border. Placed again only when a
-- scale changed.
local function placeShade(d)
    local theirs, ours = d.bar:GetEffectiveScale(), d.shade:GetEffectiveScale()
    if not (Kit.IsNumber(ours) and ours > 0) then ours = 1 end
    if not (Kit.IsNumber(theirs) and theirs > 0) then theirs = ours end
    local _, height = GetPhysicalScreenSize()
    local perPixel = 768 / height -- the UI is 768 units high at scale 1
    local unit = math.max(1, math.floor(theirs / perPixel + 0.5)) * perPixel / ours
    if d.unit == unit then return end
    d.unit = unit
    d.outline[1]:SetWidth(LINE_WIDTH * unit)
    d.outline[2]:SetWidth(unit)
    d.outline[3]:SetHeight(unit)
    d.outline[4]:SetHeight(unit)
    local inset = d.onPlate and PLATE_INSET * unit or 0
    d.shade:ClearAllPoints()
    d.shade:SetPoint("TOPLEFT", d.fill, "TOPLEFT", inset, -inset)
    d.shade:SetPoint("BOTTOMRIGHT", d.fill, "BOTTOMRIGHT", -inset, inset)
    if d.onPlate then -- the shape of the whole bar, which its fill is a part of
        d.mask:ClearAllPoints()
        d.mask:SetPoint("TOPLEFT", d.bar, "TOPLEFT", unit, -unit)
        d.mask:SetPoint("BOTTOMRIGHT", d.bar, "BOTTOMRIGHT", -unit, unit)
    end
end

-- The target frame's mask, read from Blizzard's at every update: small mobs have another.
local function followMask(d)
    local theirs = d.theirMask
    if not theirs then return end
    local atlas = theirs:GetAtlas()
    if not (Kit.IsText(atlas) and atlas ~= "") or atlas == d.maskAtlas then return end
    d.maskAtlas = atlas
    d.mask:SetAtlas(atlas, false, nil, true, OUTSIDE, OUTSIDE)
    d.mask:ClearAllPoints()
    d.mask:SetAllPoints(theirs)
end

-- Brings the copied texts up to date. The plate's scale changes as it moves or becomes the target; where it can't be read there is no copy.
local function updateTexts(d)
    local first = d.sources[1]
    if not first then return d.textClip:Hide() end
    local theirs, ours = first:GetEffectiveScale(), d.textClip:GetEffectiveScale()
    if not (Kit.IsNumber(theirs) and Kit.IsNumber(ours)) or theirs <= 0 or ours <= 0 then
        return d.textClip:Hide()
    end
    if d.textScale ~= theirs / ours then
        d.textScale = theirs / ours
        d.textFrame:SetScale(d.textScale)
    end
    Kit.UpdateTexts(d.sources, d.texts)
    d.textClip:Show()
end

-- Puts a display on a health bar (ours anchored to it; nothing set on theirs). `plate`: the nameplate's
-- unit frame, nil for the target frame, which has a `mask`.
local function attach(d, healthBar, size, plate, mask)
    if d.bar == healthBar then return end
    d.bar = healthBar
    local fill = healthBar:GetStatusBarTexture()
    d.holder:ClearAllPoints()
    d.holder:SetAllPoints(healthBar)
    d.fill, d.onPlate, d.unit = fill, plate ~= nil, nil -- placed by show, which follows the plate's scale
    -- A bar that drains toward the other side has its health's end at the fill's other edge. The game may
    -- hide which side (seen on nameplates, though undocumented): then the usual one.
    local reversed = healthBar.GetReverseFill and healthBar:GetReverseFill()
    reversed = Kit.IsReadable(reversed) and reversed == true
    d.shade:SetReverseFill(not reversed)
    d.theirMask, d.maskAtlas = mask, nil
    if not plate then -- until Blizzard's mask is read, or without it
        d.mask:SetTexture(SHAPE, OUTSIDE, OUTSIDE)
        d.mask:ClearAllPoints()
        d.mask:SetAllPoints(healthBar)
        if not d.outlineMasked then
            d.outlineMasked = true
            for _, side in ipairs(d.outline) do side:AddMaskTexture(d.mask) end
        end
    end
    local tint = d.shade:GetStatusBarTexture()
    d.stripeFrame:ClearAllPoints()
    d.stripeFrame:SetAllPoints(tint)
    d.stripes:ClearAllPoints()
    d.stripes:SetAllPoints(healthBar)
    local start, finish = reversed and "RIGHT" or "LEFT", reversed and "LEFT" or "RIGHT"
    for i, ends in ipairs({ { "TOP" .. start, "BOTTOM" .. start }, { "TOP" .. finish, "BOTTOM" .. finish },
        { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
        d.outline[i]:ClearAllPoints()
        for _, point in ipairs(ends) do d.outline[i]:SetPoint(point, tint, point) end
    end
    attachTexts(d, plate, healthBar)
    size = math.floor(size * module.db.skullSize / 100 + 0.5)
    d.window:SetSize(size, size)
    d.window:ClearAllPoints()
    if plate then
        d.window:SetPoint("BOTTOMRIGHT", healthBar, "TOPRIGHT", 0, 2) -- clear of icons left of the plate
    else
        d.window:SetPoint("RIGHT", healthBar, "LEFT", -3, 0)
    end
    d.skullBar:SetSize(size * LONG, size)
    d.skull:SetSize(size, size)
end

local function show(d, health, left)
    keepLevel(d)
    placeShade(d)
    followMask(d)
    updateTexts(d)
    d.shade:SetMinMaxValues(0, health)
    d.shade:SetValue(left)
    d.skullBar:SetMinMaxValues(0, health)
    d.skullBar:SetValue(left)
    d.holder:Show()
end

local function hide(d)
    if d then d.holder:Hide() end
end

local function targetHealthBar()
    local f = TargetFrame
    local container = f and f.TargetFrameContent and f.TargetFrameContent.TargetFrameContentMain
        and f.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer
    local bar = container and container.HealthBar
    if bar and not (bar.IsForbidden and bar:IsForbidden()) and f:IsVisible() then return bar, container.HealthBarMask end
end

local function plateHealthBar()
    local plate = C_NamePlate.GetNamePlateForUnit("target")
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return nil end
    local frame = plate.UnitFrame
    local bar = frame and frame.healthBar
    if bar and not (bar.IsForbidden and bar:IsForbidden()) and bar:IsVisible() then return bar, frame end
end

local KINDS = { "frame", "plate" }
local bars = {} -- reused each update

local testUntil
local testTimer = Kit.Timer(module) -- ends the Test button's preview; a second press starts it over
local function update()
    if ticker then ticker:SetShown(next(tracked) ~= nil) end -- hidden: no OnUpdate while idle
    if testUntil and GetTime() < testUntil then return end -- /dotkill test is showing
    -- Died (UnitIsDead is never secret): what ran counts, the rest never will. Checked before
    -- anything else, so a mob that dies after its DoTs ran out isn't "switched" from later, and
    -- what it had running isn't kept out of learning as if lost from sight.
    local dead = hasEnemy and UnitIsDead("target")
    dead = Kit.IsReadable(dead) and dead == true
    if dead and (outcome or next(tracked)) then
        fightOver("died")
        local now = GetTime()
        for _, entry in pairs(tracked) do credit(entry, now) end
        wipe(tracked)
    end
    if next(tracked) then dropTickless() end
    local left = next(tracked) and damageLeft() or 0
    if outcome and left > outcome.most then outcome.most = left end -- Troubleshooting Log
    local attackable = Kit.IsReadable(UnitCanAttack("player", "target")) and UnitCanAttack("player", "target")
    if left <= 0 or not attackable or dead then
        hide(displays.frame); hide(displays.plate)
        return
    end
    local health = UnitHealth("target")
    local plate, mask
    bars.frame, bars.plate = nil, nil
    if module.db.targetFrame then bars.frame, mask = targetHealthBar() end
    if module.db.plates then bars.plate, plate = plateHealthBar() end
    for _, kind in ipairs(KINDS) do
        local hb = bars[kind]
        if hb then
            displays[kind] = displays[kind] or newDisplay()
            attach(displays[kind], hb, kind == "frame" and SKULL_FRAME or SKULL_PLATE, kind == "plate" and plate or nil,
                kind == "frame" and mask or nil)
            show(displays[kind], health, left)
        else
            hide(displays[kind])
        end
    end
end

local function onTarget()
    -- Only an enemy: a friendly target never gets a DoT, and heals over time aren't counted.
    local enemy = UnitCanAttack("player", "target") == true
    local key = enemy and mobKey() or nil
    if outcome and (key == nil or key ~= targetKey) then fightOver("switched") end
    leaveTarget()
    hasEnemy, targetKey = enemy, key
    returnToTarget()
    for _, d in pairs(displays) do d.bar = nil end -- plates are reused: anchor again
    scanAuras()
    update()
end

-- UNIT_COMBAT on the target: a cast's outcome; and is the amount readable? (Troubleshooting Log)
local function onHit(_, _, action, _, amount, school)
    if Kit.IsText(action) and action == "WOUND" and next(tracked) then onTick(school) end
    if next(pending) or (Kit.IsText(action) and AVOIDED[action] ~= nil) then
        onOutcome(action, school)
        update()
    end
    if not (Kit.Logging() and next(tracked)) then return end
    Kit.LogCount(module, Kit.IsNumber(amount) and "hitsReadable" or "hitsSecret")
end

-- /dotkill test: the skull and a fully striped bar on the current target for TEST_FOR seconds, to see where
-- they sit. Nothing is tracked, so the next update clears it.
local TEST_FOR = 5
testUntil = 0
function test()
    if not module.enabled then return ns.RefuseOff(module) end
    if not UnitExists("target") then return ns.Say(module, L.DOTKILL_TEST_NONE) end
    local found, plate, mask = {}, nil, nil
    if module.db.targetFrame then found.frame, mask = targetHealthBar() end
    if module.db.plates then found.plate, plate = plateHealthBar() end
    local any = false
    for kind, hb in pairs(found) do
        if hb then
            displays[kind] = displays[kind] or newDisplay()
            displays[kind].bar = nil
            attach(displays[kind], hb, kind == "frame" and SKULL_FRAME or SKULL_PLATE, kind == "plate" and plate or nil,
                kind == "frame" and mask or nil)
            show(displays[kind], 1, 1)
            any = true
        end
    end
    if not any then return ns.Say(module, L.DOTKILL_TEST_NONE) end
    testUntil = GetTime() + TEST_FOR
    ns.Say(module, L.DOTKILL_TEST:format(TEST_FOR))
    testTimer:Start(TEST_FOR, function() testUntil = 0; update() end)
end

SLASH_FGBDOTKILL1 = "/dotkill"
SlashCmdList.FGBDOTKILL = function(text)
    if Kit.IsText(text) and text:lower():match("^%s*test") then return test() end
    ns.Say(module, L.DOTKILL_HELP)
end

ns.Test.DotKill = { Test = test, Parse = parse, Fight = function() return outcome end, Left = damageLeft, Displays = displays }

module.OnEnable = function(self)
    ticker = ticker or CreateFrame("Frame")
    local since = 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < EVERY then return end
        since = 0
        if next(tracked) then update() end
    end)
    self:On("PLAYER_TARGET_CHANGED", onTarget)
    self:OnUnit("UNIT_AURA", { "target" }, function() scanAuras(); update() end)
    self:OnUnit("UNIT_HEALTH", { "target" }, update)
    self:OnUnit("UNIT_SPELLCAST_SENT", { "player" }, onSent)
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, function(...)
        onCast(...); update()
    end)
    self:OnUnit("UNIT_SPELLCAST_CHANNEL_START", { "player" }, function() onChannel(); update() end)
    self:OnUnit("UNIT_SPELLCAST_CHANNEL_UPDATE", { "player" }, function() onChannel(); update() end)
    self:OnUnit("UNIT_SPELLCAST_CHANNEL_STOP", { "player" }, function() onChannelStop(); update() end)
    self:On("NAME_PLATE_UNIT_REMOVED", function(_, unit) -- the token goes to another mob
        local key = "plate:" .. unit
        mobs[key] = nil
        if targetKey == key then targetKey = nil end
        if sent.key == key then sent.key = nil end
    end)
    self:On("NAME_PLATE_UNIT_ADDED", function()
        if hasEnemy and not targetKey then targetKey = mobKey() end
        for _, d in pairs(displays) do d.bar = nil end
        update()
    end)
    self:On("PLAYER_REGEN_ENABLED", onCombatEnd)
    self:OnUnit("UNIT_COMBAT", { "target" }, onHit)
    onTarget()
end

module.OnOptionChanged = function()
    for _, d in pairs(displays) do d.bar = nil end -- skull size: placed again
    update()
end

module.OnDisable = function()
    if ticker then ticker:SetScript("OnUpdate", nil); ticker:Hide() end
    wipe(sent); wipe(mobs)
    hasEnemy, targetKey = false, nil
    wipe(tracked); wipe(pending); wipe(fight); wipe(dirty); outcome, avoided = nil, nil
    hide(displays.frame); hide(displays.plate)
end
