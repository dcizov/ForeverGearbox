-- The helpers every module uses (ns.Kit). Loaded before Host.lua: a timer or a
-- coalesced call is made while a module's file loads, and Host cancels them when it turns off.
--
--   Kit.IsReadable(v), IsText(v, nonEmpty), IsNumber(v)   secret-value checks
--   Kit.HasEvent(event)                                    whether this client has the event
--   Kit.SpellbookRanks()                                   name -> { id, rank }: best known rank of each spell;
--                                                          spell ID -> name of those whose rank isn't loaded
--   Kit.FullName(unit)                                     a player's first name and surname
--   Kit.MeterTotals()                                      the fight's damage per spell
--   Kit.BlendRatio(store, key, r, count, bounds)           blends a measured ratio into the learned one
--   Kit.AfterCombat(fn)                                    now, or once combat ends
--   Kit.WhenQuiet(module, fn)                              now, or once combat or a loading screen is over
--   Kit.Timer(module)                                      a restartable one-shot timer
--   Kit.After(module, seconds, fn)                         a one-shot call; several may wait at once
--   Kit.Coalesce(module, delay, fn)                        a call that runs once per burst
--   Kit.Debounce(module, delay, maxWait, fn)               a call that runs once a burst is quiet
--   Kit.HasManaBar()                                       whether the player's class has a mana bar
--   Kit.MinimapIsSquare, PlaceOnMinimapEdge, MinimapCursorAngle   our buttons on the minimap edge
--   Kit.Call(fn, ...), CallOnce(fn, ...), Report(err)      run a callback; report an error (CallOnce: the first only)
--   Kit.AuctionHouseOpen(), SearchAuctionHouse(itemID)     Blizzard's auction house window: open; search it
--   Kit.Timed, Perf*, Log*, Startup, Site                   Diagnostics.lua: /fgb profile, Troubleshooting Log
--   Kit.Options.Chat(desc)                                 the Chat Messages option every module builds alike
--   Kit.Colors                                             the text colors every module uses
--   Kit.Gold(name), ItemText(id), ClassText(name, class)   names in chat lines: gold, an item's link, class color
--   Kit.ItemTooltip.AddInfo/ItemID/Start                    lines on item tooltips (one block)
--   Kit.EditMode, Kit.NewItemMarks                          Mover.lua, ItemMarks.lua
local _, ns = ...
local L = ns.L

local Kit = {}
ns.Kit = Kit

-- Secret values ---------------------------------------------------------------------------------
-- Forever hides some values from addons (secret values). Arithmetic or comparison on one is an
-- error, so anything read from the game in combat is checked first.

---@param value any
---@return boolean
function Kit.IsReadable(value)
    return not issecretvalue(value)
end

---@param value any
---@param nonEmpty? boolean
---@return boolean
function Kit.IsText(value, nonEmpty)
    if issecretvalue(value) or type(value) ~= "string" then
        return false
    end
    return not nonEmpty or value ~= ""
end

---@param value any
---@return boolean
function Kit.IsNumber(value)
    return not issecretvalue(value) and type(value) == "number"
end

-- A unit's name with its surname, or nil. On Forever UnitName's second value is the surname and a
-- first name alone isn't one character: two on the same account can share it.
---@param unit string
---@return string|nil
function Kit.FullName(unit)
    local name, surname = UnitName(unit)
    if not Kit.IsText(name, true) then return nil end
    if not Kit.IsText(surname, true) then return name end
    return name .. Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR .. surname
end

-- Registering an event the client doesn't have is an error; Forever is still changing.
---@param event any
---@return boolean
function Kit.HasEvent(event)
    return type(event) == "string" and C_EventUtils.IsEventValid(event)
end

-- Damage meter ----------------------------------------------------------------------------------
-- What a spell really did, to correct an estimate read from its description. The meter's numbers
-- are secret during combat (GetCombatSessionSourceFromType: SecretWhenInCombat), so read after it.

---The player's damage per spell ID in the fight that just ended, or nil while the meter isn't ready.
---@return table<integer, number>|nil
function Kit.MeterTotals()
    local ok, source = pcall(C_DamageMeter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current,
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
---learned before. `bounds` is { min =, max =, cap = }: ratios outside [min, max] are ignored, and
---what was learned before weighs at most `cap`.
---@param store table
---@param key any
---@param r number
---@param count number
---@param bounds { min: number, max: number, cap: number }
---@return boolean blended
function Kit.BlendRatio(store, key, r, count, bounds)
    if not (Kit.IsNumber(r) and r >= bounds.min and r <= bounds.max and count > 0) then return false end
    local old = store[key]
    local weight = type(old) == "table" and Kit.IsNumber(old.weight) and math.min(old.weight, bounds.cap) or 0
    local blended = ((weight > 0 and old.ratio or 0) * weight + r * count) / (weight + count)
    store[key] = { ratio = math.floor(blended * 1000 + 0.5) / 1000, weight = weight + count }
    return true
end

-- Nameplate texts -------------------------------------------------------------------------------
-- What lies over a nameplate's health bar covers its texts, at the bar's own level too (seen in game), so
-- it draws them once more on a frame of its own above.

---@param plate Frame the nameplate's UnitFrame
---@param healthBar StatusBar
---@return FontString[] name, health, left and right text (any may be missing)
function Kit.PlateTexts(plate, healthBar)
    return { plate.name, healthBar.Text, healthBar.LeftText, healthBar.RightText }
end

-- Gives `copies` (made on `frame` where missing) the look and place of `sources`.
---@param frame Frame
---@param sources FontString[]
---@param copies FontString[]
function Kit.CopyTexts(frame, sources, copies)
    for i = 1, 4 do
        local source, copy = sources[i], copies[i]
        if source then
            if not copy then
                copy = frame:CreateFontString(nil, "OVERLAY", "SystemFont_NamePlate")
                copy:SetWordWrap(false)
                copy:SetSmoothScaling(true) -- as Blizzard's, so both draw the letters alike
                copies[i] = copy
            end
            local font, height = source:GetFontObject(), source:GetFontHeight()
            if font then copy:SetFontObject(font) end
            if Kit.IsNumber(height) and height > 0 then copy:SetTextHeight(height) end
            copy:SetJustifyH(source:GetJustifyH())
            copy:ClearAllPoints()
            copy:SetAllPoints(source)
        elseif copy then
            copy:Hide()
        end
    end
end

-- Brings the copies up to date. A name, number or color may be secret: only passed on.
---@param sources FontString[]
---@param copies FontString[]
function Kit.UpdateTexts(sources, copies)
    for i = 1, 4 do
        local source, copy = sources[i], copies[i]
        if source then
            local shown = source:IsShown()
            if Kit.IsReadable(shown) and shown then
                copy:SetText(source:GetText())
                copy:SetTextColor(source:GetTextColor())
                copy:Show()
            else
                copy:Hide()
            end
        end
    end
end

-- Spellbook -------------------------------------------------------------------------------------

-- "Rank 4" -> 4, in any language (the number is the only digits). 0 when there is no rank.
local function rankIn(text)
    if not Kit.IsText(text) then return 0 end
    return tonumber(text:match("(%d+)")) or 0
end

-- name -> { id, rank }: the highest rank of every active spell in the player's spellbook, the rank
-- read from its "Rank N" subtext (Forever renumbers some ranks, so the IDs' order says nothing).
-- Also spell ID -> name for the spells whose rank text the client hasn't loaded: those count as
-- rank 0 here, so their name's best rank may be wrong until it has.
---@return table<string, { id: integer, rank: integer }>
---@return table<integer, string>
function Kit.SpellbookRanks()
    local book = C_SpellBook
    local out, unread = {}, {}
    local bank = Enum.SpellBookSpellBank.Player
    local spellType = Enum.SpellBookItemType.Spell
    for line = 1, book.GetNumSpellBookSkillLines() or 0 do
        local info = book.GetSpellBookSkillLineInfo(line)
        if info and Kit.IsNumber(info.itemIndexOffset) and Kit.IsNumber(info.numSpellBookItems) then
            for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = book.GetSpellBookItemInfo(i, bank)
                local id, name = item and item.spellID, item and item.name
                if item and item.itemType == spellType and Kit.IsNumber(id) and Kit.IsText(name, true)
                    and not item.isPassive then
                    local text = Kit.IsText(item.subName, true) and item.subName or C_Spell.GetSpellSubtext(id)
                    if not Kit.IsText(text, true) and not C_Spell.IsSpellDataCached(id) then unread[id] = name end
                    local rank = rankIn(text)
                    local have = out[name]
                    if not have or rank > have.rank then out[name] = { id = id, rank = rank } end
                end
            end
        end
    end
    return out, unread
end

-- Errors in our callbacks are reported but never stop what called them: Kit.Report hands an error
-- to the game's error handler (BugSack and the like show it), Kit.Call runs fn and reports from inside
-- xpcall, so the report has the stack of the line that failed. Kit.Call returns true and fn's values,
-- or false and the error.
---@param err any
function Kit.Report(err)
    geterrorhandler()(err)
end

local function reportAndPass(err)
    Kit.Report(err)
    return err
end

---@param fn function
---@return boolean ok
---@return any ... fn's values, or the error
function Kit.Call(fn, ...)
    return xpcall(fn, reportAndPass, ...)
end

-- Kit.Call for rules asked on every refresh (a settings row's shown/usable, a notice's shown):
-- each function's error is reported the first time only. Same results as Kit.Call.
local reported = setmetatable({}, { __mode = "k" })
---@param fn function
---@return boolean ok
---@return any ... fn's values, or the error
function Kit.CallOnce(fn, ...)
    return xpcall(fn, function(err)
        if reported[fn] then return err end
        reported[fn] = true
        return reportAndPass(err)
    end, ...)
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

---@param fn function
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

-- Chat lines nobody asked for wait here while they'd be missed: in combat and during a loading
-- screen, and for QUIET seconds after either. fn is dropped if its module turned off meanwhile.
local QUIET = 3
local unsaid, loadingScreen = {}, false

local function noisy() return loadingScreen or InCombatLockdown() end

local function sayUnsaid()
    if noisy() then return end -- the end of it asks again
    local list = unsaid
    unsaid = {}
    for _, entry in ipairs(list) do
        local module = entry.module
        if not module or (module.enabled and module._stops == entry.stops) then Kit.Call(entry.fn) end
    end
end

local quietFrame = CreateFrame("Frame")
quietFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
quietFrame:RegisterEvent("LOADING_SCREEN_ENABLED")
quietFrame:RegisterEvent("LOADING_SCREEN_DISABLED")
quietFrame:SetScript("OnEvent", function(_, event)
    if event == "LOADING_SCREEN_ENABLED" then
        loadingScreen = true
        return
    elseif event == "LOADING_SCREEN_DISABLED" then
        loadingScreen = false
    elseif event ~= "PLAYER_REGEN_ENABLED" then
        return
    end
    if #unsaid > 0 then C_Timer.After(QUIET, sayUnsaid) end
end)

---@param module GearboxModule|nil nil for the addon itself
---@param fn function
function Kit.WhenQuiet(module, fn)
    if module and not module.enabled then return end
    if noisy() then
        unsaid[#unsaid + 1] = { module = module, stops = module and module._stops, fn = fn }
    else
        Kit.Call(fn)
    end
end

-- Timers ------------------------------------------------------------------------------------------
-- Made once per module while its file loads. Nothing starts or runs while the module is off, and
-- Host cancels every one of a module's timers when it turns off (module._timers, see ns.OnModuleStop).

local function own(module, timer)
    module._timers = module._timers or {}
    module._timers[#module._timers + 1] = timer
end

---@param module GearboxModule
---@return { Start: fun(self, seconds: number, fn: function): boolean, Cancel: fun(self), IsPending: fun(self): boolean }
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

-- fn once, seconds from now, if the module is on then and has not turned off in between. Unlike a
-- Kit.Timer, every call waits on its own (several can be pending), and none can be cancelled.
---@param module GearboxModule
---@param seconds number
---@param fn function
function Kit.After(module, seconds, fn)
    if not module.enabled then return end
    local stops = module._stops
    C_Timer.After(seconds, function()
        if module.enabled and module._stops == stops then Kit.Timed(module, "after", Kit.Call, fn) end
    end)
end

-- Returns queue, cancel. queue() runs `fn` once, `delay` seconds after the first call of a burst;
-- calls made while one is waiting are dropped.
---@param module GearboxModule
---@param delay number|nil seconds; 0 when nil
---@param fn function
---@return fun() queue
---@return fun() cancel
function Kit.Coalesce(module, delay, fn)
    assert(type(module) == "table" and type(fn) == "function", "Kit.Coalesce(module, delay, fn)")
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
---@param module GearboxModule
---@param delay number seconds of quiet
---@param maxWait number seconds at most after the first call
---@param fn function
---@return fun() queue
---@return fun() cancel
function Kit.Debounce(module, delay, maxWait, fn)
    assert(type(module) == "table" and type(fn) == "function", "Kit.Debounce(module, delay, maxWait, fn)")
    local timer, first = Kit.Timer(module), nil
    local function run()
        first = nil
        fn()
    end
    local function queue()
        if not module.enabled then return end
        local now = GetTime()
        -- A new burst when nothing waits: Host may have cancelled the timer (the module turned off).
        if not timer:IsPending() then first = now end
        local wait = math.min(delay, math.max(0, first + maxWait - now))
        timer:Start(wait, run)
    end
    local function cancel()
        first = nil
        timer:Cancel()
    end
    return queue, cancel
end

-- The player ---------------------------------------------------------------------------------------

-- Classes with a mana bar on this client; the mana modules stay off (IsAvailable) for the others.
local MANA_CLASSES = { DRUID = true, HUNTER = true, MAGE = true, PALADIN = true, PRIEST = true,
    SHAMAN = true, WARLOCK = true }

---@return boolean
function Kit.HasManaBar()
    return MANA_CLASSES[select(2, UnitClass("player"))] == true
end

-- The minimap edge ---------------------------------------------------------------------------------
-- Our buttons that sit on the minimap's edge (Minimap Button, Button Bag), at an angle in degrees
-- that the player drags. Only our own frames are moved; Minimap is just anchored to.

---@return boolean
function Kit.MinimapIsSquare()
    return GetMinimapShape ~= nil and GetMinimapShape() == "SQUARE"
end

---Puts `frame` just outside the minimap edge at `angle` degrees. On a square minimap the unit
---vector is stretched by sqrt(2) and clamped, so the frame follows the square's edge.
---@param frame Frame
---@param angle number degrees
function Kit.PlaceOnMinimapEdge(frame, angle)
    local radians = math.rad(angle)
    local radius = Minimap:GetWidth() / 2 + 5
    local x, y = math.cos(radians), math.sin(radians)
    if Kit.MinimapIsSquare() then
        x = math.max(-1, math.min(1, x * 1.4142))
        y = math.max(-1, math.min(1, y * 1.4142))
    end
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

---While dragging: the angle from the minimap's centre to the cursor, whole degrees in [0, 360). The
---cursor position is in screen pixels, so it is divided by the minimap's effective scale first.
---@return integer
function Kit.MinimapCursorAngle()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    return math.floor(math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360 + 0.5)
end

-- Options -----------------------------------------------------------------------------------------

Kit.Options = {}

-- The "Chat Messages" checkbox for a module that uses module:Print; its defaults need chat = true.
---@param description string
---@return table option
function Kit.Options.Chat(description)
    return { key = "chat", name = L.CHAT_MESSAGES, description = description }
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

-- Names in chat lines, so they stand out: places, spells and NPCs in gold, an item as its link
-- (its quality's color, and it can be clicked), a character in the class color when it is known.
---@param name string|nil
---@return string
function Kit.Gold(name)
    return "|cffffd100" .. (name or "?") .. "|r"
end

---@param itemID number
---@return string
function Kit.ItemText(itemID)
    local name, link = C_Item.GetItemInfo(itemID)
    return link or Kit.Gold(name or C_Item.GetItemNameByID(itemID) or ("item:" .. itemID))
end

---@param name string|nil
---@param class string|nil the class token, such as "HUNTER"
---@return string
function Kit.ClassText(name, class)
    local color = class and RAID_CLASS_COLORS[class]
    if color then return color:WrapTextInColorCode(name or "?") end
    return Kit.Gold(name)
end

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
---@param itemID integer
---@return boolean searched
function Kit.SearchAuctionHouse(itemID)
    local frame = _G.AuctionHouseFrame
    local name = C_Item.GetItemNameByID(itemID)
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
---@return boolean
function Kit.AuctionHouseOpen()
    local frame = _G.AuctionHouseFrame
    if not frame then return false end
    return frame:IsShown() and true or false
end

Kit.ItemTooltip = {}

-- Our lines on an item tooltip form one block, set apart from the game's lines and other addons'
-- by an empty line before it, as the game sets apart its own sections. Host's post call marks each
-- tooltip it is about to fill (Start); the first of our lines on it adds the gap.
local gapDue = setmetatable({}, { __mode = "k" })
---@param tooltip GameTooltip
function Kit.ItemTooltip.Start(tooltip)
    if tooltip then gapDue[tooltip] = true end
end

-- align "right" (default): label left, text right. "inline": one line, label then text, in color.
---@param tooltip GameTooltip
---@param label string
---@param text any
---@param color? string|number[] a Kit.Colors name or { r, g, b }
---@param align? "right"|"inline"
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
---@param data any
---@return integer|nil
function Kit.ItemTooltip.ItemID(data)
    local id = type(data) == "table" and data.id
    return Kit.IsNumber(id) and id or nil
end
