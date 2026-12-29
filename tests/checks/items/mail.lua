-- Mailbox: gold summary, the take-gold button, Open All with full bags, recipient kept, gold on open.

mb = GB.modules.ExtrasMailbox
check(mb and mb.category == "items" and option(mb, "goldButton") and option(mb, "autoGold"), "mailbox: registered with its options")
function mailControls()
  local button, text
  for _, f in ipairs(FRAMES) do
    if f._parent == InboxFrame and f._template == "UIPanelButtonTemplate" then button = f end
  end
  return button
end
MAIL = {
  { money = 5000, items = { { 2589, 20 } } },   -- gold and linen
  { money = 0, items = { { 2592, 5 } } },       -- wool only
  { money = 9000, cod = 100 },                  -- cash on delivery: left alone
  { money = 7000, gm = true },                  -- from a GM: left alone
  { money = 25000 },                            -- gold only
}
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
coin = mailControls()
check(coin and coin._shown and coin._enabled, "mailbox: the Take Gold button shows with gold waiting")
local pt = coin._point
check(pt and pt[1] == "RIGHT" and pt[2] == InboxFrame and pt[3] == "TOPRIGHT" and pt[5] < -24 and pt[5] - 11 > -62,
  "mailbox: Take Gold sits inside the header band, clear of the parchment (62 px down)")
local waiting
for _, f in ipairs(InboxFrame._children or {}) do if type(f._text) == "string" and f._text:find("30000c", 1, true) then waiting = f end end
check(waiting and waiting._shown, "mailbox: the gold waiting, without cash on delivery or GM mail")
-- The gold button: one letter, then the next once the server answers.
coin._scripts.OnClick(coin)
check(#TAKEN == 1 and TAKEN[1][1] == "money" and TAKEN[1][2] == 1, "mailbox: takes the first letter's gold")
check(not coin._enabled and coin._shown, "mailbox: the button waits while it works, greyed, still there")
runUntil(now + 0.5)
check(#TAKEN == 1, "mailbox: waits for the server's answer")
MAIL[1].money = 0; fire("MAIL_INBOX_UPDATE"); runUntil(now + 0.2)
check(#TAKEN == 2 and TAKEN[2][2] == 5, "mailbox: then the next gold, past cash on delivery and GM mail")
PENDING = true; MAIL[5].money = 0; fire("MAIL_INBOX_UPDATE"); runUntil(now + 0.5)
PENDING = false; runUntil(now + 0.2)
check(#TAKEN == 2 and not coin._shown, "mailbox: done when no gold is left (nothing to take, button hidden)")
-- Open All, items by hand.
TakeInboxItem(2, 1); MAIL[2].items = {}
-- Bags full, but Open All never ran: the button only hid (another tab).
FREESLOTS = 0
do local lines = #log; OpenAllMail:StopOpening(); check(#log == lines, "mailbox: no word about full bags when Open All didn't run") end
-- Bags full: Open All stops; a word about the items left.
FREESLOTS = 0; OpenAllMail:StartOpening(); OpenAllMail:StopOpening()
local warned = false
for _, l in ipairs(log) do if l:find("CHAT") and l:find(ns.L.MAIL_FULL:format(1):sub(1, 20), 1, true) then warned = true end end
check(warned, "mailbox: says when Open All stops on full bags with items left")
FREESLOTS = 10
-- Closing: what the mail gave.
local before = #log
fire("MAIL_CLOSED")
local said = log[#log] or ""
check(#log > before and said:find("30000c", 1, true) and said:find("x5", 1, true), "mailbox: what the mail gave, in one line: " .. said)
-- The recipient stays after a letter goes.
SendMail("Alt", "Hi", "")
SendMailFrame_Reset()
check(SendMailNameEditBox._text == "Alt", "mailbox: the recipient kept for the next letter")
mb.db.keepRecipient = false; SendMailFrame_Reset()
check(SendMailNameEditBox._text == "", "mailbox: not with the option off"); mb.db.keepRecipient = true
-- Taking the gold on opening.
MAIL = { { money = 100 } }; TAKEN = {}
mb.db.autoGold = true
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
check(#TAKEN == 1 and TAKEN[1][1] == "money", "mailbox: takes the gold by itself on opening, with the option")
fire("MAIL_CLOSED"); mb.db.autoGold = false
-- Off.
disable(mb)
check(not coin._shown, "mailbox: off hides the coin")
