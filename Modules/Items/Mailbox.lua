-- Mailbox (module ExtrasMailbox): additions to Blizzard_MailFrame's inbox. The stock inbox already
-- has Open All (OpenAllMail), which takes items and gold, skips GM and cash-on-delivery mail, and
-- pages past the first 50 letters. This module adds:
--   goldButton     a Take Gold button (UIPanelButtonTemplate, as Open All) at the right of the band
--                  above the letters, that takes only gold, letter by letter. Unlike Open All it
--                  keeps going with full bags. Beside Open All there is no room: the page buttons
--                  sit at its height. Shown only while a letter has gold to take (or while it is
--                  taking some, greyed out): an empty, greyed button looked broken.
--   waiting        "gold waiting" text left of it (hidden while InboxTooMuchMail shows)
--   bagsFull       a chat note when Open All stops on full bags with items left
--   summary        one chat line on MAIL_CLOSED listing gold and items taken this visit
--   keepRecipient  refills the Send Mail "To" box after a successful send
--   autoGold       starts the gold button automatically on the first inbox update of a visit
--
-- Events: MAIL_SHOW, MAIL_INBOX_UPDATE, MAIL_CLOSED, MAIL_FAILED. Hooks (hooksecurefunc via
-- module:Hook, installed on first MAIL_SHOW because Blizzard_MailFrame may load late):
-- TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail, SendMailFrame_Reset, and
-- OpenAllMail:StartOpening/StopOpening. The hooks only observe. The gold loop uses the same inbox
-- API Open All uses, one letter at a time, waiting for the server between letters
-- (C_Mail.IsCommandPending, then MAIL_INBOX_UPDATE).
--
-- Layout constraint: Open All is 120 px wide centered at the inbox bottom and the page arrows
-- (32 px) sit 14 px from each edge (MailFrame.xml), leaving about 60 px per side. That is why the
-- Take Gold button and the waiting text live in the band above the letter list.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasMailbox", L.MAIL_DESC, {
    enabled = true,
    goldButton = true,
    waiting = true,
    summary = true,
    bagsFull = true,
    keepRecipient = true,
    autoGold = false,
})
if not module then
    return
end

module.title = L.MAIL_TITLE
module.category = "items"

module.options = {
    { key = "goldButton", name = L.MAIL_GOLD_BUTTON, description = L.MAIL_GOLD_BUTTON_DESC },
    { key = "waiting", name = L.MAIL_WAITING, description = L.MAIL_WAITING_DESC },
    { key = "summary", name = L.MAIL_SUMMARY, description = L.MAIL_SUMMARY_DESC },
    { key = "bagsFull", name = L.MAIL_BAGS_FULL, description = L.MAIL_BAGS_FULL_DESC },
    { key = "keepRecipient", name = L.MAIL_KEEP, description = L.MAIL_KEEP_DESC },
    { key = "autoGold", name = L.MAIL_AUTO_GOLD, description = L.MAIL_AUTO_GOLD_DESC },
}

-- Hidden on clients without the classic inbox API.
function module:IsAvailable()
    return GetInboxHeaderInfo ~= nil and TakeInboxMoney ~= nil and GetInboxNumItems ~= nil
end

local STEP = 0.15         -- seconds between letters, matching Open All (OPEN_ALL_MAIL_MIN_DELAY)
local REPLY_WAIT = 2      -- max seconds to wait for MAIL_INBOX_UPDATE after a take before continuing
local MAX_STEPS = 200     -- safety cap on loop iterations in case the inbox never changes
local ATTACHMENTS = ATTACHMENTS_MAX_RECEIVE or ATTACHMENTS_MAX or 16
local SUMMARY_ITEMS = 6   -- item types named in the summary; further ones are only counted

local mailOpen = false
local goldButton, waitingText -- created on first MAIL_SHOW, parented to InboxFrame
local timer = Kit.Timer(module) -- gold loop timer; stops automatically when the module disables
local taking = false      -- gold loop running (button click or autoGold)
local sentAt              -- GetTime() of the last TakeInboxMoney; cleared by MAIL_INBOX_UPDATE
local steps = 0           -- iterations of the current gold loop, checked against MAX_STEPS
local autoPending = false -- autoGold: start the loop on the next MAIL_INBOX_UPDATE
local warnedFull = false  -- bags-full note already printed this visit

-- Totals for the closing summary: gold, and item counts by ID in first-seen order.
local got = { money = 0, counts = {}, links = {}, order = {} }
local lastTake = {}       -- item ID -> count of its most recent take, reverted on MAIL_FAILED

-- Selected GetInboxHeaderInfo fields with safe defaults: money, CoD amount, item count, isGM.
local function header(index)
    local _, _, _, _, money, cod, _, itemCount, _, _, _, _, isGM = GetInboxHeaderInfo(index)
    return Kit.IsNumber(money) and money or 0, Kit.IsNumber(cod) and cod or 0,
        Kit.IsNumber(itemCount) and itemCount or 0, isGM == true
end

-- Totals over takeable letters (no CoD, not from a GM): money, item count, letter count.
-- Only covers the letters currently loaded into the inbox (the server sends up to 50 at a time).
local function inbox()
    local money, items, letters = 0, 0, 0
    for i = 1, GetInboxNumItems() or 0 do
        local m, cod, count, gm = header(i)
        if cod == 0 and not gm and (m > 0 or count > 0) then
            money, items, letters = money + m, items + count, letters + 1
        end
    end
    return money, items, letters
end

-- Compact money string for the waiting text: copper is dropped at 1 gold or more.
local function shortMoney(money)
    if money >= 10000 then money = money - money % 100 end
    return GetMoneyString(money, true)
end

-- Open All disables its button while it runs; that is the only public "running" signal.
local function openAllBusy()
    return OpenAllMail ~= nil and not OpenAllMail:IsEnabled()
end

-- Inbox controls -------------------------------------------------------------------------------------

-- Refreshes the gold button's visibility/enabled state and the waiting text. Cheap; called on every
-- inbox update, option change and loop start/stop.
local function updateControls()
    if not (goldButton and waitingText) then return end
    local money = inbox()
    -- Only while there is gold to take, or while taking it (greyed, so it doesn't vanish mid-run).
    goldButton:SetShown(module.enabled and module.db.goldButton and (money > 0 or taking))
    local usable = money > 0 and not taking and not openAllBusy()
    goldButton:SetEnabled(usable)
    -- InboxTooMuchMail uses the same spot above the letters; it takes precedence.
    local warned = InboxTooMuchMail and InboxTooMuchMail.IsShown and InboxTooMuchMail:IsShown()
    waitingText:SetShown(module.enabled and module.db.waiting and money > 0 and not warned)
    waitingText:SetText(money > 0 and L.MAIL_WAITING .. ": " .. shortMoney(money) or "")
end

-- Index of the first takeable letter with gold, or nil.
local function nextGold()
    for i = 1, GetInboxNumItems() or 0 do
        local money, cod, _, gm = header(i)
        if money > 0 and cod == 0 and not gm then return i end
    end
end

local function stopGold()
    taking, sentAt = false, nil
    timer:Cancel()
    updateControls()
end

-- One iteration of the gold loop. Waits while the previous take is unanswered (command pending,
-- or no MAIL_INBOX_UPDATE yet and under REPLY_WAIT), then takes the next letter's gold. Indices are
-- re-scanned every step because taking gold can delete a letter and shift the rest.
local stepGold
stepGold = function()
    if not (taking and mailOpen and module.enabled) then return stopGold() end
    local pending = C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()
    if pending or (sentAt and GetTime() - sentAt < REPLY_WAIT) then
        return timer:Start(STEP, stepGold)
    end
    local index = nextGold()
    steps = steps + 1
    if not index or steps > MAX_STEPS then return stopGold() end
    sentAt = GetTime()
    TakeInboxMoney(index)
    timer:Start(STEP, stepGold)
end

-- Starts the gold loop unless it is running, the mailbox is closed, Open All is running, or there is
-- no gold to take.
local function startGold()
    if taking or not mailOpen or openAllBusy() or not nextGold() then return end
    taking, steps, sentAt = true, 0, nil
    updateControls()
    stepGold()
end

local function onGoldEnter(self)
    local money, items, letters = inbox()
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.MAIL_GOLD)
    GameTooltip:AddLine(taking and L.MAIL_TAKING or L.MAIL_GOLD_TIP, 1, 1, 1, true)
    if money > 0 then
        GameTooltip:AddLine(L.MAIL_WAITING_TIP:format(GetMoneyString(money, true), letters), 1, 0.82, 0, true)
    end
    if items > 0 then GameTooltip:AddLine(L.MAIL_ITEMS_TIP:format(items), 1, 0.82, 0, true) end
    GameTooltip:Show()
end

local function createControls()
    if goldButton or not (InboxFrame and OpenAllMail) then return end
    -- Open All's template, sized to its text, in the dark band between the title bar and the
    -- parchment (InboxFrameBg starts 62 px down, MailFrame.xml). Centered in it on InboxTooMuchMail's
    -- line (TOP -25, 32 high: center 41 px down), its right edge on the letters' (MailItem1: x 13,
    -- 305 wide, so 20 px in from the frame's 338). Anchored to InboxFrame, never to a letter: hung
    -- off MailItem1 it sat across the parchment's top edge.
    goldButton = CreateFrame("Button", nil, InboxFrame, "UIPanelButtonTemplate")
    goldButton:SetText(L.MAIL_GOLD)
    local textWidth = goldButton:GetFontString() and goldButton:GetFontString():GetStringWidth() or 0
    goldButton:SetSize(math.max(90, textWidth + 24), 22)
    goldButton:SetPoint("RIGHT", InboxFrame, "TOPRIGHT", -20, -41)
    goldButton:SetScript("OnClick", function(self)
        startGold()
        if GameTooltip:IsOwned(self) then onGoldEnter(self) end -- refresh "taking..." text
    end)
    goldButton:SetScript("OnEnter", onGoldEnter)
    goldButton:SetScript("OnLeave", GameTooltip_Hide)
    -- Left of the button, in the same band.
    waitingText = InboxFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    waitingText:SetPoint("RIGHT", goldButton, "LEFT", -8, 0)
    waitingText:SetJustifyH("RIGHT")
    waitingText:SetWordWrap(false)
end

-- Visit summary --------------------------------------------------------------------------------------
-- The hooks below run after the Blizzard call, but the letter is still in the inbox at that point
-- (removal arrives later with MAIL_INBOX_UPDATE), so its header and items can still be read.

-- Records one attachment as taken.
local function addItem(index, attachment)
    local _, itemID, _, count = GetInboxItem(index, attachment)
    if not (Kit.IsNumber(itemID) and Kit.IsNumber(count) and count > 0) then return end
    if not got.counts[itemID] then
        got.counts[itemID] = 0
        got.order[#got.order + 1] = itemID
        got.links[itemID] = GetInboxItemLink and GetInboxItemLink(index, attachment) or nil
    end
    got.counts[itemID] = got.counts[itemID] + count
    lastTake[itemID] = count
end

local function onTakeMoney(index)
    if Kit.IsNumber(index) then got.money = got.money + header(index) end
end

local function onTakeItem(index, attachment)
    if Kit.IsNumber(index) and Kit.IsNumber(attachment) then addItem(index, attachment) end
end

-- AutoLootMailItem: shift-click on a letter (InboxFrame_OnModifiedClick) takes everything. CoD
-- letters are not taken this way, so they are not counted.
local function onAutoLoot(index)
    if not Kit.IsNumber(index) then return end
    local money, cod = header(index)
    if cod > 0 then return end
    got.money = got.money + money
    for attachment = 1, ATTACHMENTS do
        if HasInboxItem == nil or HasInboxItem(index, attachment) then addItem(index, attachment) end
    end
end

-- MAIL_FAILED carries the item ID of a failed take (e.g. bags full); undo its last count.
local function onMailFailed(_, itemID)
    if Kit.IsNumber(itemID) and lastTake[itemID] and got.counts[itemID] then
        got.counts[itemID] = math.max(0, got.counts[itemID] - lastTake[itemID])
        lastTake[itemID] = nil
    end
end

-- Prints the visit summary: gold first, then up to SUMMARY_ITEMS items, then "and N more".
local function sayWhatCame()
    if not module.db.summary then return end
    local parts = {}
    if got.money > 0 then parts[#parts + 1] = GetMoneyString(got.money, true) end
    local named, rest = 0, 0
    for _, itemID in ipairs(got.order) do
        local count = got.counts[itemID]
        if count > 0 then
            if named < SUMMARY_ITEMS then
                named = named + 1
                local name = got.links[itemID] or C_Item.GetItemNameByID(itemID) or L.MAIL_ITEM:format(itemID)
                parts[#parts + 1] = count > 1 and L.MAIL_COUNT:format(name, count) or name
            else
                rest = rest + 1
            end
        end
    end
    if rest > 0 then parts[#parts + 1] = L.MAIL_MORE:format(rest) end
    if #parts > 0 then module:Print(L.MAIL_GOT:format(table.concat(parts, ", "))) end
end

local function resetVisit()
    got.money = 0
    wipe(got.counts)
    wipe(got.links)
    wipe(got.order)
    wipe(lastTake)
    warnedFull = false
end

-- Hook on OpenAllMail:StopOpening. Open All stops silently on full bags; print a note once per
-- visit when bags are full and items remain.
local function onOpenAllStopped()
    updateControls()
    if not (module.db.bagsFull and mailOpen) or warnedFull then return end
    local free = C_Container.CalculateTotalNumberOfFreeBagSlots and C_Container.CalculateTotalNumberOfFreeBagSlots()
    local money, items = inbox()
    if free == 0 and items > 0 then
        warnedFull = true
        module:Print((money > 0 and module.db.goldButton) and L.MAIL_FULL_GOLD:format(items) or L.MAIL_FULL:format(items))
    end
end

-- Hook on OpenAllMail:StartOpening. Open All and the gold loop must not interleave server
-- commands, so starting Open All cancels the gold loop (and startGold refuses while Open All runs).
local function onOpenAllStarted()
    if taking then stopGold() end
    updateControls()
end

-- Keep recipient --------------------------------------------------------------------------------------

local lastRecipient

-- SendMail(recipient, subject, body) hook: remember who the letter went to.
local function onSendMail(name)
    if Kit.IsText(name) and name ~= "" then lastRecipient = name end
end

-- SendMailFrame_Reset clears the form after MAIL_SEND_SUCCESS; put the recipient back (only if the
-- box is empty) and clear the selection so typing doesn't replace it.
local function onSendReset()
    if module.db.keepRecipient and lastRecipient and SendMailNameEditBox
        and SendMailNameEditBox:GetText() == "" then
        SendMailNameEditBox:SetText(lastRecipient)
        SendMailNameEditBox:HighlightText(0, 0)
    end
end

-- Lifecycle -------------------------------------------------------------------------------------------

-- Called on every MAIL_SHOW; module:Hook installs each hook once and its callbacks only run while
-- the module is enabled. Deferred to MAIL_SHOW because OpenAllMail exists only after
-- Blizzard_MailFrame has loaded.
local function hookMail()
    module:Hook("TakeInboxMoney", onTakeMoney)
    module:Hook("TakeInboxItem", onTakeItem)
    module:Hook("AutoLootMailItem", onAutoLoot)
    module:Hook("SendMail", onSendMail)
    module:Hook("SendMailFrame_Reset", onSendReset)
    module:Hook(OpenAllMail, "StartOpening", onOpenAllStarted)
    module:Hook(OpenAllMail, "StopOpening", onOpenAllStopped)
end

local function onMailShow()
    mailOpen = true
    resetVisit()
    createControls()
    hookMail()
    autoPending = module.db.autoGold
    updateControls()
end

local function onInboxUpdate()
    if not mailOpen then return end
    sentAt = nil -- server has answered the last take; stepGold may continue
    updateControls()
    if autoPending then
        autoPending = false
        startGold()
    end
end

local function onMailClosed()
    if not mailOpen then return end
    mailOpen = false
    autoPending = false
    stopGold()
    sayWhatCame()
    resetVisit()
end

module.OnEnable = function(self)
    self:On("MAIL_SHOW", onMailShow)
    self:On("MAIL_INBOX_UPDATE", onInboxUpdate)
    self:On("MAIL_CLOSED", onMailClosed)
    self:On("MAIL_FAILED", onMailFailed)
    if MailFrame and MailFrame:IsShown() then onMailShow() end -- enabled while at a mailbox
end

module.OnDisable = function()
    stopGold()
    mailOpen, autoPending = false, false
    if goldButton then goldButton:Hide() end
    if waitingText then waitingText:Hide() end
end

module.OnOptionChanged = function()
    updateControls()
end
