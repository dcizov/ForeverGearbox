-- DoT Kill Prediction (module GearboxDotKill): the damage your damage-over-time spells will still
-- do to your target, shaded on the end of its health bar (target frame and nameplate), and a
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
-- Where the game restricts auras (C_Secrets.ShouldAurasBeSecret; reading then raises; enemy auras
-- in combat) nothing is read: what's tracked runs on, and a DoT cast meanwhile is timed from the
-- cast, with its duration from the game's tables (Data/DotDurations.lua,
-- tools/gen_dot_durations.py), else the one its aura showed before. Single fields that come back
-- secret are skipped.
--
-- A cast counts on the target only when UNIT_SPELLCAST_SENT named it (a [@focus] or mouseover cast
-- names another mob; an unreadable name is taken as the target). Channels (Drain Life, Drain Soul,
-- Mind Flay) count while you channel them: their total over the channel's own start and end
-- (UnitChannelInfo: haste and pushback included), ended by UNIT_SPELLCAST_CHANNEL_STOP.
--
-- Look: as Blizzard draws its own predictions on a bar (heal prediction on the target frame): the
-- health bar's own texture (read from its fill: atlas or file) again, in a colour, here purple;
-- Blizzard's Absorb-Edge shadow (Interface\RaidFrame\Absorb-Edge) where the DoT damage starts.
-- (Absorb-Fill, tried first, is dark red of its own: tinted purple it turned the bar maroon.) the skull left of the target frame's bar, above the right end of a nameplate's
-- (clear of quest and raid icons left of it), SKULL_FRAME / SKULL_PLATE px times the size option.
-- A reversed health bar (draining toward the other side) gets the tint from its other end. The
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
-- nameplate (plate.UnitFrame.healthBar); never parented to or set on Blizzard's.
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
})
if not module then
    return
end

module.title = L.DOTKILL_TITLE
module.category = "combat"
module.perCharacter = { ratios = true, durations = true }
module.actions = {
    { name = L.DOTKILL_TEST_NAME, button = L.DOTKILL_TEST_BUTTON, description = L.DOTKILL_TEST_DESC,
      fn = function() ns.DotKill.Test() end },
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
local RATIO_MIN, RATIO_MAX, WEIGHT_CAP = 0.3, 3, 10
local METER_TRIES, METER_WAIT = 6, 0.5
-- Per-tick descriptions ("Transfers 15 health ... every 3 sec. Lasts 30 sec."): the tick interval.
local TICK_FORM = { [18265] = 3, [18879] = 3, [18880] = 3, [18881] = 3, -- Siphon Life
    [689] = 1, [699] = 1, [709] = 1, [7651] = 1, [11699] = 1, [11700] = 1, -- Drain Life
    [403677] = 1, [403685] = 1, [403686] = 1, [403687] = 1, [403688] = 1, [403689] = 1 }
local SKULL_FRAME, SKULL_PLATE = 26, 22
local TINT = { 0.78, 0.45, 1, 0.8 } -- purple, on the bar's own (greyscale) texture
local FILL = "Interface\\TargetingFrame\\UI-StatusBar" -- when the bar's own can't be read
local EDGE = "Interface\\RaidFrame\\Absorb-Edge"
local EDGE_WIDTH = 8
local sentGUID, sentName -- the last cast UNIT_SPELLCAST_SENT named, and its target name

local tracked = {}   -- auraInstanceID (or "cast:"..name) -> { name, id, dot, direct, applied, duration, expires }
local targetGUID
local fight, dirty = {}, {} -- name -> { count, expected }; names lost from sight this fight
local displays = {}  -- "frame" / "plate" -> { holder, shade, window, skullBar }
local ticker, meterRetry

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

-- The target changed: auras still running are out of sight, their spells out of this fight.
local function lostSight()
    local now = GetTime()
    for _, entry in pairs(tracked) do
        if entry.expires <= now then credit(entry, now) else dirty[entry.name] = true end
    end
    wipe(tracked)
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
            Kit.BlendRatio(module.db.ratios, name, total / tally.expected, tally.count, RATIO_MIN, RATIO_MAX, WEIGHT_CAP)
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
        if UnitGUID("target") == targetGUID then fightOver(dead == true and "died" or "survived") end
    end
    local now = GetTime()
    for _, entry in pairs(tracked) do credit(entry, now) end
    -- what still ticks after combat isn't in this fight's meter: start those over
    for key, entry in pairs(tracked) do
        entry.applied, entry.direct = now, 0
        tracked[key] = entry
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

local function ourAuras()
    local list = {}
    local get = C_UnitAuras and C_UnitAuras.GetUnitAuras
    if get then
        local ok, auras = pcall(get, "target", "HARMFUL|PLAYER")
        if ok and type(auras) == "table" then return auras end
    end
    local byIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    for i = 1, 40 do
        local ok, aura = pcall(byIndex or error, "target", i, "HARMFUL|PLAYER")
        if not (ok and aura) then break end
        list[#list + 1] = aura
    end
    return list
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
    if not targetGUID then return end -- no enemy targeted
    local readable = aurasReadable()
    logAuras(readable)
    if not readable then return dropEnded(GetTime()) end -- running on; new casts timed (onCast)
    local now, seen = GetTime(), {}
    for _, aura in ipairs(ourAuras()) do
        local id, key = aura.spellId, aura.auraInstanceID
        local duration, expires = aura.duration, aura.expirationTime
        if Kit.IsNumber(id) and Kit.IsReadable(key) and key ~= nil and Kit.IsNumber(duration) and duration > 0
            and Kit.IsNumber(expires) then
            local name = C_Spell.GetSpellName(id)
            local dot, direct = parse(C_Spell.GetSpellDescription(id), duration, id)
            local channelled = tracked.channel and tracked.channel.name == name
            if dot and dot > 0 and Kit.IsText(name, true) and not channelled then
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
                        applied = expires - duration, duration = duration, expires = expires }
                    logDot(tracked[key], "aura")
                end
            end
        end
    end
    for key, entry in pairs(tracked) do
        local fromCast = type(key) == "string"
        if not seen[key] and not (fromCast and entry.expires > now) then
            credit(entry, now)
            tracked[key] = nil
        end
    end
end

-- A DoT cast while its aura can't be read: timed from the cast with the duration seen before.
-- Whether a cast went to the target: the name UNIT_SPELLCAST_SENT gave, where readable.
local function atTarget(castGUID)
    local name = castGUID ~= nil and castGUID == sentGUID and sentName or nil
    if not Kit.IsText(name, true) then return true end
    local target = UnitName("target")
    return not Kit.IsText(target, true) or name == target
end

local function onSent(_, _, targetName, castGUID)
    if Kit.IsReadable(castGUID) and castGUID then sentGUID, sentName = castGUID, targetName end
end

local function onCast(_, _, castGUID, spellID)
    if not atTarget(castGUID) then return end
    if not (targetGUID and Kit.IsNumber(spellID) and UnitGUID("target") == targetGUID) then return end
    if aurasReadable() then return end -- the aura itself will be read
    local name = C_Spell.GetSpellName(spellID)
    if not Kit.IsText(name, true) then return end
    local duration = (ns.DotDurations or {})[spellID] or module.db.durations[name]
    if not Kit.IsNumber(duration) then return end
    local dot, direct = parse(C_Spell.GetSpellDescription(spellID), duration, spellID)
    if not dot then return end
    local key, now = "cast:" .. name, GetTime()
    -- A recast replaces what ran of that spell, whether it was read from its aura or timed.
    for k, entry in pairs(tracked) do
        if entry.name == name and k ~= "channel" then
            credit(entry, now)
            tracked[k] = nil
        end
    end
    tracked[key] = { name = name, id = spellID, dot = dot, direct = direct, applied = now, duration = duration,
        expires = now + duration }
    logDot(tracked[key], "cast")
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
    if not targetGUID or UnitGUID("target") ~= targetGUID then return end
    local base = (ns.DotDurations or {})[spellID]
    local dot = base and parse(C_Spell.GetSpellDescription(spellID), base, spellID)
    if not (dot and dot > 0 and Kit.IsText(name, true)) then return end
    tracked.channel = { name = name, id = spellID, dot = dot, direct = 0, applied = startMS / 1000,
        duration = (endMS - startMS) / 1000, expires = endMS / 1000 }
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
        if entry.expires > now then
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
    d.shade:SetStatusBarColor(TINT[1], TINT[2], TINT[3], TINT[4])
    d.shade:SetReverseFill(true)
    d.edge = d.shade:CreateTexture(nil, "OVERLAY")
    d.edge:SetTexture(EDGE)
    d.edge:SetWidth(EDGE_WIDTH)
    d.window = CreateFrame("Frame", nil, d.holder)
    d.window:SetClipsChildren(true)
    d.window:SetFrameStrata("HIGH") -- above the target frame's own art, which covered it
    d.skullBar = CreateFrame("StatusBar", nil, d.window)
    d.skullBar:SetPoint("RIGHT", d.window, "RIGHT")
    d.skullBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    d.skullBar:SetStatusBarColor(0, 0, 0, 0)
    d.skull = d.skullBar:CreateTexture(nil, "ARTWORK")
    d.skull:SetTexture(SKULL)
    d.skull:SetPoint("RIGHT", d.skullBar:GetStatusBarTexture(), "RIGHT")
    d.holder:Hide()
    return d
end

-- Puts a display on a health bar (ours anchored to it; nothing set on theirs).
local function attach(d, healthBar, size, plate)
    if d.bar == healthBar then return end
    d.bar = healthBar
    local fill = healthBar:GetStatusBarTexture()
    d.holder:SetFrameStrata(healthBar:GetFrameStrata())
    -- At the bar's own level, as Blizzard keeps its prediction parts in the bar itself: over the
    -- fill, under the border and the name above it (at +5 it darkened the border and the name).
    d.holder:SetFrameLevel(healthBar:GetFrameLevel())
    d.shade:SetFrameLevel(healthBar:GetFrameLevel())
    d.window:SetFrameStrata("HIGH") -- after the holder's, which its children take on
    d.holder:ClearAllPoints()
    d.holder:SetAllPoints(healthBar)
    -- The health bar's own texture, read (never set) from its fill: an atlas, else a file.
    local atlas = fill and fill.GetAtlas and fill:GetAtlas()
    local file = fill and fill.GetTexture and fill:GetTexture()
    local asset = (Kit.IsText(atlas) and atlas ~= "" and atlas)
        or ((Kit.IsText(file) and file ~= "" or Kit.IsNumber(file)) and file) or FILL
    if d.shade:SetStatusBarTexture(asset) == false then d.shade:SetStatusBarTexture(FILL) end
    d.shade:SetStatusBarColor(TINT[1], TINT[2], TINT[3], TINT[4])
    d.shade:ClearAllPoints()
    d.shade:SetPoint("TOPLEFT", fill, "TOPLEFT")
    d.shade:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    -- A bar that drains toward the other side has its health's end at the fill's other edge.
    local reversed = healthBar.GetReverseFill and healthBar:GetReverseFill() == true
    d.shade:SetReverseFill(not reversed)
    local tint = d.shade:GetStatusBarTexture()
    d.edge:ClearAllPoints()
    local side = reversed and "RIGHT" or "LEFT"
    d.edge:SetPoint("TOP" .. side, tint, "TOP" .. side)
    d.edge:SetPoint("BOTTOM" .. side, tint, "BOTTOM" .. side)
    -- Its shadow falls inward: mirrored on a right-hand start, as Blizzard flips its right one.
    if reversed then d.edge:SetTexCoord(1, 0, 0, 1) else d.edge:SetTexCoord(0, 1, 0, 1) end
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
    local bar = f and f.TargetFrameContent and f.TargetFrameContent.TargetFrameContentMain
        and f.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer
        and f.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar
    if bar and not (bar.IsForbidden and bar:IsForbidden()) and f:IsVisible() then return bar end
end

local function plateHealthBar()
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit("target")
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return nil end
    local frame = plate.UnitFrame
    local bar = frame and frame.healthBar
    if bar and not (bar.IsForbidden and bar:IsForbidden()) and bar:IsVisible() then return bar end
end

local KINDS = { "frame", "plate" }
local bars = {} -- reused each update

local testUntil
local function update()
    if ticker then ticker:SetShown(next(tracked) ~= nil) end -- hidden: no OnUpdate while idle
    if testUntil and GetTime() < testUntil then return end -- /dotkill test is showing
    -- Died (UnitIsDead is never secret): what ran counts, the rest never will. Checked before
    -- anything else, so a mob that dies after its DoTs ran out isn't "switched" from later, and
    -- what it had running isn't kept out of learning as if lost from sight.
    local dead = targetGUID and UnitIsDead("target")
    dead = Kit.IsReadable(dead) and dead == true
    if dead and (outcome or next(tracked)) then
        fightOver("died")
        local now = GetTime()
        for _, entry in pairs(tracked) do credit(entry, now) end
        wipe(tracked)
    end
    local left = next(tracked) and damageLeft() or 0
    if outcome and left > outcome.most then outcome.most = left end -- Troubleshooting Log
    local attackable = Kit.IsReadable(UnitCanAttack("player", "target")) and UnitCanAttack("player", "target")
    if left <= 0 or not attackable or dead then
        hide(displays.frame); hide(displays.plate)
        return
    end
    local health = UnitHealth("target")
    bars.frame = module.db.targetFrame and targetHealthBar() or nil
    bars.plate = module.db.plates and plateHealthBar() or nil
    for _, kind in ipairs(KINDS) do
        local hb = bars[kind]
        if hb then
            displays[kind] = displays[kind] or newDisplay()
            attach(displays[kind], hb, kind == "frame" and SKULL_FRAME or SKULL_PLATE, kind == "plate")
            show(displays[kind], health, left)
        else
            hide(displays[kind])
        end
    end
end

local function onTarget()
    if outcome and UnitGUID("target") ~= targetGUID then fightOver("switched") end
    lostSight()
    -- Only an enemy: a friendly target never gets a DoT, and heals over time aren't counted.
    targetGUID = UnitCanAttack("player", "target") == true and UnitGUID("target") or nil
    for _, d in pairs(displays) do d.bar = nil end -- plates are reused: anchor again
    scanAuras()
    update()
end

-- UNIT_COMBAT on the target while DoTs are tracked: is the amount readable? (Troubleshooting Log)
local function onHit(_, _, _, _, amount)
    if not (Kit.Logging() and next(tracked)) then return end
    Kit.LogCount(module, Kit.IsNumber(amount) and "hitsReadable" or "hitsSecret")
end

-- /dotkill test: the skull and a full tint on the current target for TEST_FOR seconds, to see where
-- they sit. Nothing is tracked, so the next update clears it.
local TEST_FOR = 5
testUntil = 0
local function test()
    if not module.enabled then return ns.Refuse(L.DOTKILL_OFF) end
    if not UnitExists("target") then return ns.Say(module, L.DOTKILL_TEST_NONE) end
    local found = { frame = module.db.targetFrame and targetHealthBar(), plate = module.db.plates and plateHealthBar() }
    local any = false
    for kind, hb in pairs(found) do
        if hb then
            displays[kind] = displays[kind] or newDisplay()
            displays[kind].bar = nil
            attach(displays[kind], hb, kind == "frame" and SKULL_FRAME or SKULL_PLATE, kind == "plate")
            show(displays[kind], 1, 1)
            any = true
        end
    end
    if not any then return ns.Say(module, L.DOTKILL_TEST_NONE) end
    testUntil = GetTime() + TEST_FOR
    ns.Say(module, L.DOTKILL_TEST:format(TEST_FOR))
    C_Timer.After(TEST_FOR, function() testUntil = 0; update() end)
end

SLASH_FGBDOTKILL1 = "/dotkill"
SlashCmdList.FGBDOTKILL = function(text)
    if Kit.IsText(text) and text:lower():match("^%s*test") then return test() end
    ns.Say(module, L.DOTKILL_HELP)
end

ns.DotKill = { Test = test, Parse = parse, Fight = function() return outcome end, Left = damageLeft, Displays = displays } -- for the checks

module.OnEnable = function(self)
    ticker = ticker or CreateFrame("Frame")
    local since = 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < EVERY then return end
        since = 0
        if next(tracked) then update() end
    end)
    meterRetry = Kit.Timer(self)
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
    self:On("NAME_PLATE_UNIT_ADDED", function() for _, d in pairs(displays) do d.bar = nil end update() end)
    self:On("PLAYER_REGEN_ENABLED", onCombatEnd)
    self:OnUnit("UNIT_COMBAT", { "target" }, onHit)
    onTarget()
end

module.OnOptionChanged = function(_, key)
    for _, d in pairs(displays) do d.bar = nil end -- skull size: placed again
    update()
end

module.OnDisable = function()
    if ticker then ticker:SetScript("OnUpdate", nil); ticker:Hide() end
    sentGUID, sentName = nil, nil
    wipe(tracked); wipe(fight); wipe(dirty); outcome = nil
    hide(displays.frame); hide(displays.plate)
end
