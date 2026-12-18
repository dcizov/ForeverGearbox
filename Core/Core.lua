-- ForeverGearbox: small quality-of-life tools for WoW Forever (SPEC.md). It runs on its own: the
-- modules register with our Host (Core/Host.lua), keep their settings in our saved variables, and
-- show on our pages in Blizzard's Options (Core/Settings.lua, Core/SettingsPages.lua). Other addons
-- only add to it (Auctionator's prices, QuestieDB's NPCs), and where one does a module's job too,
-- the module's page says so (Core/OtherAddons.lua).
--
-- The files share only what is listed here, on the addon's namespace `ns`; everything else stays
-- local to its file. The .toc loads Locales/, then Core/, then the modules, then Settings.lua and SettingsPages.lua.
--
--   ns.L                      every text, by key (Locales/enUS.lua, Locales/deDE.lua)
--   ns.Kit                    helpers the modules use: timers, secret-value checks, item tooltips,
--                             Edit Mode placement (Core/Kit.lua and the
--                             files after it)
--   ns.Register(...)          registers a module (Core/Host.lua)
--   ns.Modules()              every module, in registration order (Core/Host.lua)
--   ns.SetEnabled(m, on)      turns a module on or off and saves it (Core/Host.lua)
--   ns.SetOption(m, key, v)   changes a setting as the settings pages do (Core/Host.lua)
--   ns.TakenOver(m)           whether the player left the module's job to another addon (Core/Host.lua)
--   ns.OpenSettings(name)     opens Options at a module's page, or Gearbox's (Core/SettingsPages.lua)
--   ns.Title(text)            a module title (kept for the modules' sake; returns the text)
--   ns.Say(module, text)      a chat line the player asked for (this file)
--   ns.Hint(tooltip, text)    a green "Click to ..." line in a tooltip (this file)
--   ns.Refuse(text)           "can't do that now" as red error text, as Blizzard shows it (this file)
--   ns.DB()                   the account-wide ForeverGearboxDB, with its tables made
--   ns.CharDB()               the per-character ForeverGearboxCharDB, with its tables made
--   ns.ImportOnce(key, fn)    moves a replaced addon's settings over, once per account
--   ns.ClampInt(v, lo, hi)    a saved number made safe to use, or nil
--   ns.AddonLoaded(name)      whether another addon is loaded
--   ns.Replaces(module, spec) a module standing in for another addon: notice, import, staying idle
--   ns.SetCompartment(h)      what the addon compartment entry does (Stockpile's window sets it)
--   ns.Flyout                 the game's flyout strip and its buttons (Core/Flyout.lua)
--   ns.Stockpile              Stockpile's list and buying, for its window and Ammo Count; nil while
--                             the module couldn't register (Modules/Items/Stockpile.lua)
--   ns.LootFeedRows           Loot Feed's rows: New(module) makes the feed (Modules/Items/LootFeedRows.lua)
--   ns.LootHistory            what Loot Feed saw you gain this login: records, money, xp, Add, Watch;
--                             LootHistory.lua adds Toggle (the /loot window)
--   ns.OtherAddons            the addons Gearbox works with, for the settings' Other
--                             Addons page (Core/OtherAddons.lua)
--   ns.Chat                   chat windows, rewriting lines in them, the button column beside the
--                             chat (Core/Chat.lua)
--   ns.QuestWatch             what Track Quests by Level shares about the quests it tracks:
--                             added, Track, LevelTakes, ZoneTakes (Modules/Automation/QuestLevelWatch.lua)
--   ns.QuestieDB              QuestieDB's merchants and NPC spots when it is installed, else answers nil
--                             (Core/QuestieDB.lua)
--   ns.Auctionator            Auctionator's auction and merchant prices, shopping lists, OnPrices;
--                             nil answers without it (Core/Auctionator.lua)
--   ns.MapPin                 the game's map pin, tracked: MapPin.Set (Core/MapPin.lua)
--   ns.Version                version check with other players: Mine, Newer (Core/Version.lua)
--   ns.AuctionHouses          { mapID, x, y, side } of every auction house (Data/AuctionHouses.lua)
--   ns.RecipeSources          [spellID] = skill line, levels and teaching item (Data/RecipeSources.lua)
--   ns.VendorPrices           [itemID] = what a merchant asks for one (Data/VendorPrices.lua)
--   ns.SkillUp                Profession Leveling: route, prices, trip and panel; RouteWanted for
--                             Stockpile's Leveling Route section (Modules/Professions/Leveling*.lua)
--   ns.LevelingPlan           the route planner, pure Lua (Modules/Professions/LevelingPlan.lua)
local ADDON, ns = ...
-- When this file started loading: /fgb profile reports how long loading our files took (Data/ included).
ns.loadStarted = debugprofilestop and debugprofilestop()
local L = ns.L

ns.ADDON = ADDON


function ns.Title(text)
    return text
end

-- Prints a reply to something the player did (a click, a slash command), prefixed with the
-- module's title. Always shown: unsolicited messages go through module:Print instead, which
-- respects the module's Chat Messages option.
function ns.Say(module, message)
    local title = module and module.title or L.ADDON_TITLE
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99" .. title .. ":|r " .. message)
end

-- Tells the player why something they clicked can't happen now: red error text, as Blizzard's own
-- refusals (UIErrorsMixin:AddExternalErrorMessage, Blizzard_UIErrorsFrame/Mainline/UIErrorsFrame.lua).
function ns.Refuse(message)
    if UIErrorsFrame and UIErrorsFrame.AddExternalErrorMessage then
        UIErrorsFrame:AddExternalErrorMessage(message)
    else
        ns.Say(nil, message)
    end
end

-- A "Click to ..." line in a tooltip, green as Blizzard's instruction lines
-- (GameTooltip_AddInstructionLine, Blizzard_SharedXML/SharedTooltipTemplates.lua).
function ns.Hint(tooltip, text)
    if GameTooltip_AddInstructionLine then
        GameTooltip_AddInstructionLine(tooltip, text, true)
    else
        tooltip:AddLine(text, 0.1, 1, 0.1, true)
    end
end

-- Saved data -------------------------------------------------------------------------------------
-- ForeverGearboxDB (account):
--   modules[name]   each module's settings the player changed (Core/Host.lua)
--   imported[key]   replaced addons and import steps already done (ns.ImportOnce)
--   other keys      what modules keep that isn't a setting: buttonOrder, bagKeep, petAway, junk,
--                   instances, openSkip, spy, professions (made lazily by each module)
-- ForeverGearboxCharDB (character):
--   modules[name]   the settings a module keeps per character (its `perCharacter` keys)
-- The client assigns both before ADDON_LOADED fires; these create whatever is missing, so they are
-- safe to call from any module at any time.

function ns.DB()
    local db = ForeverGearboxDB
    if type(db) ~= "table" then
        db = {}
        ForeverGearboxDB = db
    end
    if type(db.modules) ~= "table" then db.modules = {} end
    if type(db.imported) ~= "table" then db.imported = {} end
    if type(db.leaveTo) ~= "table" then db.leaveTo = {} end
    return db
end

function ns.CharDB()
    local db = ForeverGearboxCharDB
    if type(db) ~= "table" then
        db = {}
        ForeverGearboxCharDB = db
    end
    if type(db.modules) ~= "table" then db.modules = {} end
    return db
end

-- Runs `fn` once per account for `key`, to copy a replaced addon's settings. `fn` returns false
-- when there is nothing to read yet (the old addon isn't loaded, so its saved variables don't
-- exist) and is retried on the next call; any other return marks `key` done in db.imported.
-- Returns whether the import completed on this call.
function ns.ImportOnce(key, fn)
    local done = ns.DB().imported
    if done[key] then return false end
    if fn() == false then return false end
    done[key] = true
    return true
end

-- Sanitises a saved number (ours or another addon's): rounded and clamped to [low, high], or nil
-- for anything unusable (nil, strings, NaN; `value ~= value` is the NaN test).
function ns.ClampInt(value, low, high)
    if type(value) ~= "number" or value ~= value then return nil end
    return math.floor(math.max(low, math.min(high, value)) + 0.5)
end

function ns.AddonLoaded(name)
    return C_AddOns.IsAddOnLoaded(name) and true or false
end

-- Who does a job another addon also does ------------------------------------------------------------
-- The player's choice: a module's
-- notice about another addon (`addon`, `waits`) is also a "Leave This to <addon>" checkbox on the
-- module, listed while that notice applies (Core/Settings.lua). Checked, the module waits; unchecked,
-- it does the job too. Unset, it keeps what the notice says: an addon it `waits` for gets the job,
-- one it only overlaps doesn't. Saved account-wide in ForeverGearboxDB.leaveTo["<module>@<addon>"].
-- A notice with `choice = false` is only a note (no checkbox; the module runs).
--   ns.LeftTo(module, addon)            whether the job is left to that addon
--   ns.SetLeftTo(module, addon, on)     sets it and restarts the module (Core/Host.lua ns.Resync)

---An addon's name as its .toc Title gives it, without colour codes; else its folder.
function ns.AddonTitle(addon)
    local ok, title = pcall(C_AddOns.GetAddOnMetadata, addon, "Title")
    if ok and type(title) == "string" and title ~= "" then
        return (title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    return addon
end

local function leaveDefault(module, addon)
    for _, notice in ipairs(type(module.notice) == "table" and module.notice or {}) do
        if type(notice) == "table" and notice.addon == addon then return notice.waits == true end
    end
    return false
end
ns.LeaveDefault = leaveDefault

function ns.LeftTo(module, addon)
    local saved = ns.DB().leaveTo[module.name .. "@" .. addon]
    if saved == nil then return leaveDefault(module, addon) end
    return saved == true
end

function ns.SetLeftTo(module, addon, on)
    on = on and true or false
    local key = module.name .. "@" .. addon
    if on == leaveDefault(module, addon) then
        ns.DB().leaveTo[key] = nil
    else
        ns.DB().leaveTo[key] = on
    end
    if ns.Resync then ns.Resync(module) end
end

-- Modules that stand in for another addon ---------------------------------------------------------
-- Shared policy: while the old addon is loaded the module shows a notice and stays idle (OnEnable
-- returns right after the import), because loading or unloading an addon needs a /reload anyway.
-- If the old addon can toggle itself without a reload, pass `isOn`: the module then always starts
-- and checks replaced.On() before each action instead.
--
--   spec.addon    the old addon's folder name
--   spec.isOn     optional: whether the loaded addon is actually doing its job right now
--   spec.notice   { text, description } shown while it is: on the Other Addons page only (the
--                 module's own page says so without naming the addon, Core/Settings.lua)
--   spec.import   optional fn moving its settings over once (see ns.ImportOnce; key = spec.addon)
--   spec.notices  optional: the module's other notices, shown after this one
--
-- Returns { On, Enable, Running, Stop }:
--   On()       whether the old addon is loaded and active right now
--   Enable()   runs the import; returns whether OnEnable should continue
--   Running()  whether the module actually started; OnOptionChanged must check this, because an
--              idle module never built the frames an option change would update
--   Stop()     call from OnDisable
function ns.Replaces(module, spec)
    -- Whether the other addon is there doing its job; whether the module then waits is the player's
    -- choice (ns.LeftTo).
    local function there()
        return ns.AddonLoaded(spec.addon) and (spec.isOn == nil or spec.isOn() == true)
    end
    local function on()
        return there() and ns.LeftTo(module, spec.addon)
    end
    local notices = { { text = spec.notice[1], description = spec.notice[2], shown = there, addon = spec.addon, waits = true } }
    for _, notice in ipairs(spec.notices or {}) do notices[#notices + 1] = notice end
    module.notice = notices
    local running = false
    local replaced = { On = on }
    function replaced.Enable()
        if spec.import then ns.ImportOnce(spec.addon, spec.import) end
        running = spec.isOn ~= nil or not (ns.AddonLoaded(spec.addon) and ns.LeftTo(module, spec.addon))
        return running
    end
    function replaced.Running()
        return running and module.enabled == true
    end
    function replaced.Stop()
        running = false
    end
    return replaced
end

-- The addon compartment (the .toc names these) -----------------------------------------------------
-- The ForeverGearbox_OnCompartment* globals must exist at load time because the .toc's
-- AddonCompartmentFunc* lines name them. A module can redirect them with ns.SetCompartment({
-- click = fn(button), tooltip = fn(GameTooltip) }); the default opens our settings.

local compartment = {
    click = function()
        ns.OpenSettings()
    end,
    tooltip = function(tooltip)
        tooltip:AddLine(L.ADDON_TITLE)
        ns.Hint(tooltip, L.COMPARTMENT_SETTINGS)
    end,
}

function ns.SetCompartment(handlers)
    compartment = handlers
end

function ForeverGearbox_OnCompartmentClick(_, button)
    compartment.click(button)
end

function ForeverGearbox_OnCompartmentEnter(_, owner)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    compartment.tooltip(GameTooltip)
    GameTooltip:Show()
end

function ForeverGearbox_OnCompartmentLeave()
    GameTooltip:Hide()
end
