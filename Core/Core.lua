-- ForeverGearbox: small quality-of-life tools for WoW Forever (SPEC.md). It runs on its own: the
-- modules register with our Host (Core/Host.lua), keep their settings in our saved variables, and
-- show on our pages in Blizzard's Options (Core/Settings/Settings.lua, Core/Settings/SettingsPages.lua). Other addons
-- only add to it (Auctionator's prices, QuestieDB's NPCs), and where one does a module's job too,
-- the module's page says so (Core/Settings/OtherAddons.lua).
--
-- The files share only what is listed here, on the addon's namespace `ns`; everything else stays
-- local to its file. The .toc loads Locales/, then Core/, then Data/, then the modules, then Core/Settings/.
--
--   ns.L                      every text, by key (Locales/enUS.lua, Locales/deDE.lua)
--   ns.Kit                    helpers the modules use: secret-value checks, error reporting, timers,
--                             item tooltips (Core/Kit.lua); /fgb profile and the Troubleshooting Log
--                             (Core/Diagnostics.lua); Edit Mode placement (Core/Mover.lua);
--                             merchant marks (Core/ItemMarks.lua)
--   ns.Register(...)          registers a module (Core/Host.lua)
--   ns.Modules()              every module, in registration order (Core/Host.lua)
--   ns.Module(name)           a module by its name, for a file that adds to another's (Core/Host.lua)
--   ns.OnModuleStop(m, fn)    runs fn whenever the module turns off, for Kit parts (Core/Host.lua)
--   ns.SetEnabled(m, on)      turns a module on or off and saves it (Core/Host.lua)
--   ns.SetOption(m, key, v)   changes a setting as the settings pages do (Core/Host.lua)
--   ns.TakenOver(m)           whether the player left the module's job to another addon (Core/Host.lua)
--   ns.LeftTo(m, addon)       the player's "Leave This to <addon>" choice (Core/Host.lua)
--   ns.SetLeftTo(m, addon, on) saves that choice (Core/Host.lua)
--   ns.LeaveDefault(m, addon) what that choice is until the player changes it (Core/Host.lua)
--   ns.AddonTitle(addon)      another addon's title, for the settings' texts (this file)
--   ns.SettingsModel          the settings pages' rows and rules, no frames (Core/Settings/Settings.lua)
--   ns.OpenSettings(name)     opens Options at a module's page, or Gearbox's (Core/Settings/SettingsPages.lua)
--   ns.Profile()              /fgb profile: starts timing, or reports and stops (Core/Diagnostics.lua)
--   ns.Say(module, text)      a chat line the player asked for (this file)
--   ns.Hint(tooltip, text)    a green "Click to ..." line in a tooltip (this file)
--   ns.RefuseOff(module)      ns.Refuse: the module is off, and where to turn it on (this file)
--   ns.Refuse(text)           "can't do that now" as red error text, as Blizzard shows it (this file)
--   ns.DB()                   the account-wide ForeverGearboxDB, with its tables made
--   ns.CharDB()               the per-character ForeverGearboxCharDB, with its tables made
--   ns.ImportOnce(key, fn)    moves a replaced addon's settings over, once per account
--   ns.ClampInt(v, lo, hi)    a saved number made safe to use, or nil
--   ns.AddonLoaded(name)      whether another addon is loaded
--   ns.Replaces(module, spec) a module standing in for another addon: notice, import, staying idle
--   ns.SetCompartment(h)      what the addon compartment entry does (Stockpile's window sets it)
--   ns.Flyout                 the game's flyout strip and its buttons (Core/Flyout.lua)
--   ns.Stockpile              Stockpile's list and buying, for its window and Ammo Count
--                             (Modules/Items/Stockpile.lua)
--   ns.ProfCooldowns          Ready(skill line): the long cooldowns ready now, for the leveling panel
--                             (Modules/Professions/ProfCooldowns.lua)
--   ns.LootFeedRows           Loot Feed's rows: New(module) makes the feed (Modules/Items/LootFeedRows.lua)
--   ns.BuffReminder           Buff Reminder's rows to show and what they change, for its buttons; Buffs for the Soulstone Timer
--                             (Modules/Character/BuffReminder.lua, BuffReminderButtons.lua, BuffReminderOwn.lua)
--   ns.Trinkets               what Trinkets decides, for its bar, and what it asks of the bar (Bar)
--                             (Modules/Character/Trinkets.lua, TrinketsBar.lua)
--   ns.LootHistory            what Loot Feed saw you gain this login: records, byItem, itemCount, money, xp,
--                             ItemKey, Add, Clear, Watch, Toggle; LootHistory.lua hands in its window with SetToggle
--   ns.Drawers                Drawers' bars and buttons, for the drawer editor and the ready-made drawers (Modules/Interface/Drawers.lua)
--   ns.OtherAddons            the addons Gearbox works with, for the settings' Other
--                             Addons page (Core/Settings/OtherAddons.lua)
--   ns.Chat                   chat windows and whisper windows as they open (Core/Chat.lua)
--   ns.QuestieDB              QuestieDB's merchants and NPC spots when it is installed, else answers nil
--                             (Core/Integrations/QuestieDB.lua)
--   ns.Auctionator            Auctionator's auction and merchant prices, shopping lists, OnPrices;
--                             nil answers without it (Core/Integrations/Auctionator.lua)
--   ns.Syndicator             Syndicator's counts of an item in your mail and on alts, else answers nil
--                             (Core/Integrations/Syndicator.lua)
--   ns.MapPin                 the game's map pin, tracked: MapPin.Set (Core/Integrations/MapPin.lua)
--   ns.Version                version check with other players: Mine, Newer (Core/Version.lua)
--   ns.AuctionHouses          { mapID, x, y, side } of every auction house (Data/AuctionHouses.lua)
--   ns.RecipeSources          [spellID] = skill line, levels and teaching item (Data/RecipeSources.lua)
--   ns.RecipeCooldowns        [spellID] = seconds, recipes with a cooldown of an hour or more (the same file)
--   ns.RecipeSpecs            [spellID] = the specialization the items that teach it ask for (the same file)
--   ns.VendorPrices           [itemID] = what a merchant asks for one (Data/VendorPrices.lua)
--   ns.DotDurations           [spellID] = each rank's duration, for DoT Kill Prediction (Data/DotDurations.lua)
--   ns.DotSchools             [spellID] = its school mask (same file)
--   ns.DotSpeeds              [spellID] = yards a second, only for one that flies (same file)
--   ns.DotTicks               [spellID] = seconds between its ticks (same file)
--   ns.SkillUp                Profession Leveling: route, prices, trip and panel; RouteWanted for
--                             Stockpile's Leveling Route section (Modules/Professions/Leveling*.lua)
--   ns.LevelingPlan           the route planner, pure Lua (Modules/Professions/LevelingPlan.lua)
--   ns.LevelingText           all the panel's texts, tooltips (steps, materials, stops, money) and clicks (LevelingText.lua)
--   ns.LevelingRows           draws the panel's list rows (LevelingRows.lua)
--   ns.loadStarted            when this file started loading, for /fgb profile (this file)
--   ns.Test                   for the offline checks only, never read by the addon: Host (Dispatch,
--                             Stop, SavedValue, CheckSaved), Diagnostics (LogData), Settings,
--                             SettingsPages, MapPinWatcher, Mover (also Select, Dialog, Glow),
--                             LevelingRecipes (LearnSkill), LevelingJob (PlanRoute), LevelingText (ItemName, StepMenu),
--                             LevelingTrip (ForgetPlaces), and a module's locals by its name
--                             (AmmoCount, ChatInput, DotKill, BuffReminderOwn, DrawerEditor, DrawerPresets, ExecuteIcon, GatherSkill, LootFeed,
--                             LootHistory, LootMethod, ManaCost, MinimapButton, PlayerNotes, ProfCooldowns, SoulstoneTimer,
--                             SpellRanks, ThreatPlates, Trinkets, Troubleshoot, Version)
--
-- tests/checks/core/core.lua checks this list against what the files define.
local _, ns = ...
-- What files expose only for the offline checks (tests/): one table, so the list above stays the
-- whole of what the addon itself shares.
ns.Test = {}
-- When this file started loading: /fgb profile reports how long loading our files took (Data/ included).
ns.loadStarted = debugprofilestop()
local L = ns.L


-- Slash commands in a chat line, gold like the names in it (Kit.Gold), with the word that belongs
-- to them. A "/" inside a word ("and/or", a texture's path) isn't one.
local COMMAND_WORDS = { profile = true, test = true, why = true }
local function colorCommands(message)
    return (message:gsub("%f[/%w](/%l%l+)( ?)(%l*)", function(command, space, word)
        if COMMAND_WORDS[word] then return "|cffffd100" .. command .. space .. word .. "|r" end
        return "|cffffd100" .. command .. "|r" .. space .. word
    end))
end

-- Prints a reply to something the player did (a click, a slash command). The line starts with the
-- addon's name and the module's title ("Gearbox Trinkets:"). Always shown: unsolicited messages
-- go through module:Print instead, which respects the module's Chat Messages option, and through
-- Kit.WhenQuiet when they can wait.
---@param module GearboxModule|nil the module whose title prefixes the line; nil for the addon
---@param message string
function ns.Say(module, message)
    local title = module and L.CHAT_PREFIX:format(module.title or module.name) or L.ADDON_TITLE
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99" .. title .. ":|r " .. colorCommands(message))
end

-- Tells the player why something they clicked can't happen now: red error text, as Blizzard's own
-- refusals (UIErrorsMixin:AddExternalErrorMessage, Blizzard_UIErrorsFrame/Mainline/UIErrorsFrame.lua).
---@param message string
function ns.Refuse(message)
    UIErrorsFrame:AddExternalErrorMessage(message)
end

-- The answer to a command or button of a module that is off.
---@param module GearboxModule
function ns.RefuseOff(module)
    ns.Refuse(L.MODULE_OFF:format(module.title or module.name))
end

-- A "Click to ..." line in a tooltip, green as Blizzard's instruction lines
-- (GameTooltip_AddInstructionLine, Blizzard_SharedXML/SharedTooltipTemplates.lua).
---@param tooltip GameTooltip
---@param text string
function ns.Hint(tooltip, text)
    GameTooltip_AddInstructionLine(tooltip, text, true)
end

-- Saved data -------------------------------------------------------------------------------------
-- ForeverGearboxDB (account):
--   modules[name]   each module's settings the player changed (Core/Host.lua)
--   imported[key]   replaced addons and import steps already done (ns.ImportOnce)
--   newSince, newSeen   what the player has seen of new modules and options (Core/Settings/Settings.lua)
--   lastVersion     the version that ran last, to say once that it was updated (Core/Settings/SettingsPages.lua)
--   newerVersion, newerAt   a newer version other players have, and when it was heard (Core/Version.lua)
--   other keys      what modules keep that isn't a setting: buttonOrder, bagKeep, petAway, junk,
--                   instances, openSkip, spy, professions (made lazily by each module)
-- ForeverGearboxCharDB (character):
--   modules[name]   the settings a module keeps per character (its `perCharacter` keys)
-- The client assigns both before ADDON_LOADED fires; these create whatever is missing, so they are
-- safe to call from any module at any time.

---@return table ForeverGearboxDB with its tables made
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

---@return table ForeverGearboxCharDB with its tables made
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
-- Returns true only when the import completed on this call; false both when it was done before and
-- when `fn` asked to retry (the callers only need it to happen once, so they don't tell them apart).
---@param key string
---@param fn fun(): boolean|nil returns false to be retried later
---@return boolean done true when the import completed on this call
function ns.ImportOnce(key, fn)
    local done = ns.DB().imported
    if done[key] then return false end
    if fn() == false then return false end
    done[key] = true
    return true
end

-- Sanitises a saved number (ours or another addon's): rounded and clamped to [low, high], or nil
-- for anything unusable (nil, strings, NaN; `value ~= value` is the NaN test).
---@param value any
---@param low number
---@param high number
---@return integer|nil
function ns.ClampInt(value, low, high)
    if type(value) ~= "number" or value ~= value then return nil end
    return math.floor(math.max(low, math.min(high, value)) + 0.5)
end

---@param name string an addon's folder name
---@return boolean
function ns.AddonLoaded(name)
    return C_AddOns.IsAddOnLoaded(name) and true or false
end

---An addon's name as its .toc Title gives it, without colour codes; else its folder.
---@param addon string
---@return string
function ns.AddonTitle(addon)
    local ok, title = pcall(C_AddOns.GetAddOnMetadata, addon, "Title")
    if ok and type(title) == "string" and title ~= "" then
        return (title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    return addon
end

-- Modules that stand in for another addon ---------------------------------------------------------
-- Shared policy: while the old addon is loaded the module shows a notice and stays idle (OnEnable
-- returns right after the import), because loading or unloading an addon needs a /reload anyway.
-- If the old addon can toggle itself without a reload, pass `isOn`: the module then always starts
-- and checks replaced.On() before each action instead.
--
-- Every such module does the same: OnEnable starts with `if not replaced.Enable() then return end`,
-- anything that runs later asks replaced.Running() (it covers module.enabled; with `isOn`, On() as
-- well), and OnDisable calls replaced.Stop().
--
--   spec.addon    the old addon's folder name
--   spec.isOn     optional: whether the loaded addon is actually doing its job right now
--   spec.notice   { text, description } shown while it is: on the Other Addons page only (the
--                 module's own page says so without naming the addon, Core/Settings/Settings.lua)
--   spec.import   optional fn moving its settings over once (see ns.ImportOnce; key = spec.addon)
--   spec.notices  optional: the module's other notices, shown after this one
--
-- Sets module.notice: the old addon's notice (with `addon` and `waits = true`, so its page shows the
-- "Leave This to <addon>" checkbox), then spec.notices.
--
-- Returns { On, Enable, Running, Stop }:
--   On()       whether the old addon is loaded, doing its job right now, and the player left the
--              job to it (ns.LeftTo): the module should stand aside
--   Enable()   runs the import; returns whether OnEnable should continue
--   Running()  whether the module actually started; OnOptionChanged must check this, because an
--              idle module never built the frames an option change would update
--   Stop()     call from OnDisable
---@param module GearboxModule
---@param spec { addon: string, notice: string[], isOn?: fun(): boolean, import?: fun(): boolean|nil, notices?: table[] }
---@return { On: fun(): boolean, Enable: fun(): boolean, Running: fun(): boolean, Stop: fun() }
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
-- active = fn(), click = fn(button), tooltip = fn(GameTooltip) }), which holds while active() says so;
-- otherwise it opens our settings.

local settingsEntry = {
    click = function()
        ns.OpenSettings()
    end,
    tooltip = function(tooltip)
        tooltip:AddLine(L.ADDON_TITLE)
        ns.Hint(tooltip, L.COMPARTMENT_SETTINGS)
    end,
}

local moduleEntry
---@param handlers { active: (fun(): boolean), click: fun(button: string), tooltip: fun(tooltip: GameTooltip) }
function ns.SetCompartment(handlers)
    moduleEntry = handlers
end
local function compartment()
    return moduleEntry and moduleEntry.active() and moduleEntry or settingsEntry
end

function ForeverGearbox_OnCompartmentClick(_, button)
    compartment().click(button)
end

function ForeverGearbox_OnCompartmentEnter(_, owner)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    compartment().tooltip(GameTooltip)
    GameTooltip:Show()
end

function ForeverGearbox_OnCompartmentLeave()
    GameTooltip:Hide()
end
