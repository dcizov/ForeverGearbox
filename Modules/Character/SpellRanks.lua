-- Best Spell Rank (module GearboxSpellRanks): when you learn a higher rank of a spell (at a trainer,
-- or of a talent's spell), the action bar buttons holding a lower rank of it get the new rank. The
-- game leaves the old rank on the bars.
--
-- How: the spellbook is read into name -> best known rank (C_SpellBook, rank from the "Rank N"
-- subtext). Only names whose best rank changed since the last reading are promoted, so a lower
-- rank the player keeps on a bar on purpose (a cheap rank 1) stays there across logins; the first
-- reading after login is only remembered. Placing is C_Spell.PickupSpell, PlaceAction, ClearCursor
-- on action slots 1 to 120, never in combat (it waits for the end) and never while the cursor holds
-- something (it looks again a second later). Macros are left alone.
--
-- Events: LEARNED_SPELL_IN_SKILL_LINE, SPELLS_CHANGED, PLAYER_LEVEL_UP, coalesced to 0.3 s.
-- Settings: chat.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxSpellRanks", L.SPELLRANKS_DESC, {
    enabled = false, -- it changes the action bars: only once the player asks for it
    chat = true,
})
if not module then return end

module.title = L.SPELLRANKS_TITLE
module.category = "character"

module.options = {
    Kit.Options.Chat(L.SPELLRANKS_CHAT_DESC),
}

local SLOTS = 120 -- action slots: the main bar's pages, the side bars, the stance bars

local best -- name -> { id, rank } from the last reading; nil until read once since turning on
local waiting = false -- a promotion is waiting for combat to end

-- "Rank 4" -> 4, in any language (the number is the only digits). 0 when there is no rank.
local function rankIn(text)
    if not Kit.IsText(text) then return 0 end
    return tonumber(text:match("(%d+)")) or 0
end

local function rankOf(spellID)
    return rankIn(C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(spellID))
end

-- name -> { id, rank }: the highest rank of every spell in the player's spellbook.
local function readSpellbook()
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
                    local rank = Kit.IsText(item.subName, true) and rankIn(item.subName) or rankOf(id)
                    local have = out[name]
                    if not have or rank > have.rank then out[name] = { id = id, rank = rank } end
                end
            end
        end
    end
    return out
end

-- Puts `id` into every action slot holding a lower rank of `name`. Returns how many slots changed
-- and the rank they held (the last one seen).
local function promote(name, id, rank)
    local count, from = 0, nil
    for slot = 1, SLOTS do
        local kind, slotID = GetActionInfo(slot)
        if kind == "spell" and Kit.IsNumber(slotID) and slotID ~= id
            and C_Spell.GetSpellName(slotID) == name and rankOf(slotID) < rank then
            C_Spell.PickupSpell(id)
            PlaceAction(slot)
            ClearCursor()
            count, from = count + 1, rankOf(slotID)
        end
    end
    return count, from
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
    local now = readSpellbook()
    local before = best
    best = now
    if not before then return end -- the first reading is only remembered
    for name, have in pairs(now) do
        local old = before[name]
        if old and old.id ~= have.id and have.rank > old.rank then
            local count, from = promote(name, have.id, have.rank)
            if count > 0 then
                module:Print(L.SPELLRANKS_DONE:format(name, from or old.rank, have.rank, count))
            end
        end
    end
end

local updateSoon = Kit.Coalesce(update, 0.3, module)

module.Update = update -- for the checks

module.OnEnable = function(self)
    best = nil
    for _, event in ipairs({ "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "PLAYER_LEVEL_UP" }) do
        if Kit.HasEvent(event) then self:On(event, updateSoon) end
    end
    update()
end

module.OnDisable = function()
    best = nil
end
