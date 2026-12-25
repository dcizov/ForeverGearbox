-- Best Spell Rank (module GearboxSpellRanks): when you learn a higher rank of a spell (at a trainer,
-- or of a talent's spell), the action bar buttons holding a lower rank of it get the new rank. The
-- game leaves the old rank on the bars.
--
-- How: the spellbook is read into name -> best known rank (C_SpellBook, rank from the "Rank N"
-- subtext). Only names whose best rank changed since the last reading are promoted, and only the
-- buttons holding the previous best rank, so a lower rank the player keeps on a bar on purpose (a
-- cheap rank 1) stays there, also when the next rank is learned; the first reading after login is
-- only remembered. A spell whose rank text the client hasn't loaded yet keeps its previous reading
-- (or none) until SPELL_DATA_LOAD_RESULT brings it: read too early, a rank 1 looks like the best and
-- the buttons kept on it would be taken for the previous best rank. Placing is C_Spell.PickupSpell, PlaceAction, ClearCursor
-- on action slots 1 to 120, never in combat (it waits for the end) and never while the cursor holds
-- something (it looks again a second later). Macros are left alone.
--
-- Events: LEARNED_SPELL_IN_SKILL_LINE, SPELLS_CHANGED, PLAYER_LEVEL_UP, SPELL_DATA_LOAD_RESULT (only
-- for spells asked for here), coalesced to 0.3 s.
-- Settings: chat.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxSpellRanks", L.SPELLRANKS_DESC, {
    enabled = false, -- it changes the action bars: only once the player asks for it
    chat = true,
})

module.title = L.SPELLRANKS_TITLE
module.category = "character"

module.options = {
    Kit.Options.Chat(L.SPELLRANKS_CHAT_DESC),
}

local SLOTS = 120 -- action slots: the main bar's pages, the side bars, the stance bars

local best -- name -> { id, rank } from the last reading; nil until read once since turning on
local loading = {} -- spell ID -> true once its data was asked for
local waiting = false -- a promotion is waiting for combat to end

local readSpellbook = Kit.SpellbookRanks -- name -> { id, rank }, and the spells whose rank isn't loaded

-- Puts `newID` into every action slot holding `oldID` (the previous best rank). Slots holding an
-- even lower rank were kept that way on purpose and stay. Returns how many slots changed.
local function promote(oldID, newID)
    local count = 0
    for slot = 1, SLOTS do
        local kind, slotID = GetActionInfo(slot)
        if kind == "spell" and slotID == oldID then
            C_Spell.PickupSpell(newID)
            PlaceAction(slot)
            ClearCursor()
            count = count + 1
        end
    end
    return count
end

local retry = Kit.Timer(module) -- the cursor was busy: look again in a moment

local function update()
    if not (GetActionInfo and PlaceAction and ClearCursor and C_Spell.PickupSpell) then return end
    if InCombatLockdown() then
        if not waiting then
            waiting = true
            Kit.AfterCombat(function()
                waiting = false
                if module.enabled then update() end
            end)
        end
        return
    end
    if GetCursorInfo() then -- the player is holding something: leave the bars alone for now
        retry:Start(1, update)
        return
    end
    local now, unread = readSpellbook()
    local before = best
    for id, name in pairs(unread) do
        now[name] = before and before[name] -- as last read, until the client has it
        if not loading[id] then
            loading[id] = true
            C_Spell.RequestLoadSpellData(id)
        end
    end
    best = now
    if not before then return end -- the first reading is only remembered
    for name, have in pairs(now) do
        local old = before[name]
        if old and old.id ~= have.id and have.rank > old.rank then
            local count = promote(old.id, have.id)
            if count > 0 then
                module:Print(L.SPELLRANKS_DONE:format(Kit.Gold(name), old.rank, have.rank, count))
            end
        end
    end
end

local updateSoon = Kit.Coalesce(module, 0.3, update)

module.Update = update -- for the checks

module.OnEnable = function(self)
    best = nil
    for _, event in ipairs({ "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "PLAYER_LEVEL_UP" }) do
        if Kit.HasEvent(event) then self:On(event, updateSoon) end
    end
    -- A spell that fails to load stays as it was: asking again would only go round in circles.
    self:On("SPELL_DATA_LOAD_RESULT", function(_, spellID, success)
        if Kit.IsNumber(spellID) and loading[spellID] and success then updateSoon() end
    end)
    update()
end

module.OnDisable = function()
    best = nil
    wipe(loading)
end
