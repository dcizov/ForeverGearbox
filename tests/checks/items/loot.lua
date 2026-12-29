-- Instant Loot and Loot Feed.

-- Values the checks below keep between steps (locals, so other check files never see them).
local bg, byKey, coins, dar, de, deCloth, deRep, english, ex1, ex2, fl, flashes, honor, ll, llde
local logInner, logLines, lreg, ls, n, ob, qc, rep, row, sk, xp

-- Instant Loot ---------------------------------------------------------------------------------
fl = GB.modules.ExtrasFastLoot
check(fl and fl.enabled and fl.category == "items" , "instant loot registered")
-- Slots go one by one (SpeedyAutoLoot's pace); this runs the timers of the next 0.2 seconds.
local function paced()
  local stop = now + 0.2
  for _ = 1, 1000 do
    table.sort(timers, function(a, b) return a.t < b.t end)
    local x = timers[1]
    if not x or x.t > stop then break end
    table.remove(timers, 1); now = math.max(now, x.t); if not x.cancelled then x.fn() end
  end
end
LOOTSLOTS = { true, true, true }; LOOTED = {}
fire("LOOT_READY", true)
check(#LOOTED == 1 and LOOTED[1] == 3, "instant loot: the last slot at once, the rest paced")
paced()
check(#LOOTED == 3 and LOOTED[3] == 1 and LootFrame._alpha == 0, "instant loot: all 3 slots taken, last to first, window hidden")
fire("LOOT_OPENED", true)
check(#LOOTED == 3, "instant loot: no slot asked for twice")
fire("LOOT_CLOSED"); check(LootFrame._alpha == 1, "instant loot: window back when loot closes")
-- A busy slot: changed, then retried once.
LOOTSLOTS = { true, true }; LOOTED = {}; LOCKED = { [2] = true }
fire("LOOT_READY", true); LOCKED = nil
fire("LOOT_SLOT_CHANGED", 2); runTimers()
check(#LOOTED == 3 and LOOTED[3] == 2 and not LOOTSLOTS[2], "instant loot: a changed slot is tried again")
fire("LOOT_CLOSED")
-- Bags full: stop, show the window.
LOOTSLOTS = { true, true }; LOOTED = {}; LOCKED = { [1] = true, [2] = true }
fire("LOOT_READY", true); fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL); fire("LOOT_SLOT_CHANGED", 1); runTimers()
check(#LOOTED == 1 and LootFrame._alpha == 1, "instant loot: stops and shows the window when bags are full")
fire("LOOT_CLOSED"); LOCKED = nil
-- Leftovers bring the window back.
LOOTSLOTS = { true }; LOOTED = {}; LOCKED = { [1] = true }
fire("LOOT_READY", true); check(LootFrame._alpha == 0, "instant loot: hidden while looting")
runTimers(); check(LootFrame._alpha == 1, "instant loot: window back when something is left")
fire("LOOT_CLOSED"); LOCKED = nil
-- A slot asked for but slow to clear (a laggy server) doesn't bring the window back early.
LOOTSLOTS = { true }; LOOTED = {}; LOCKED = { [1] = true }
fire("LOOT_READY", true); now = now + 0.7
for _, x in ipairs(timers) do if x.t <= now and not x.cancelled then x.cancelled = true; x.fn() end end
check(LootFrame._alpha == 0, "instant loot: a slot still on its way keeps the window hidden")
runTimers(); check(LootFrame._alpha == 1, "instant loot: back once it stays too long")
fire("LOOT_CLOSED"); LOCKED = nil
-- The window's open fade can't make it visible while it's to stay hidden.
do
  local anim = mock(); anim._playing = false
  anim.IsPlaying = function(a) return a._playing end
  anim.Stop = function(a) a._playing = false end
  anim.Play = function(a) a._playing = true; if a._scripts.OnPlay then a._scripts.OnPlay(a) end end
  anim.Finish = function(a) a._playing = false; LootFrame:SetAlpha(1); if a._scripts.OnFinished then a._scripts.OnFinished(a) end end
  local stockAnim = LootFrame.ShowAnim
  LootFrame.ShowAnim = anim; disable(fl); enable(fl)
  LOOTSLOTS = { true }; LOOTED = {}; LOCKED = { [1] = true }
  fire("LOOT_READY", true); anim:Play()
  check(not anim._playing and LootFrame._alpha == 0, "instant loot: the window's fade is stopped while it's hidden")
  anim:Finish(); check(LootFrame._alpha == 0, "instant loot: and its end doesn't show the window")
  fire("LOOT_CLOSED"); LOCKED = nil
  anim:Play(); check(anim._playing, "instant loot: a normal open fades as usual")
  LootFrame.ShowAnim = stockAnim
end
-- Loot Everything: a container opened by hand.
LOOTSLOTS = { true }; LOOTED = {}
fire("LOOT_READY", false); check(#LOOTED == 1, "instant loot: Loot Everything takes a hand-opened container")
fire("LOOT_CLOSED")
LOOTSLOTS = { true }; LOOTED = {}; MODHELD = true
fire("LOOT_READY", false); fire("LOOT_OPENED", false)
check(#LOOTED == 0 and LootFrame._alpha == 1, "instant loot: holding the auto loot key loots by hand")
fire("LOOT_CLOSED"); MODHELD = false
fl.db.always = false; LOOTSLOTS = { true }; LOOTED = {}
fire("LOOT_READY", false); fire("LOOT_OPENED", false); check(#LOOTED == 0, "instant loot: without Loot Everything, hand-opened stays by hand")
fire("LOOT_CLOSED"); fl.db.always = true
-- Master looter: hands off.
LOOTMETHOD = 2; LOOTSLOTS = { true }; LOOTED = {}
fire("LOOT_READY", true); check(#LOOTED == 0, "instant loot: hands off for the master looter"); fire("LOOT_CLOSED"); LOOTMETHOD = nil
-- Window speed.
fl.db.speed = "window"; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true); check(#LOOTED == 0, "instant loot: window speed waits for LOOT_OPENED")
fire("LOOT_OPENED", true); paced(); check(#LOOTED == 2, "instant loot: window speed loots on open"); fire("LOOT_CLOSED"); fl.db.speed = "instant"
-- Plumber looting: stand aside.
LOADED.Plumber = true; PlumberDB = { LootUI = true }; LOOTSLOTS = { true }; LOOTED = {}
fire("LOOT_READY", true); check(#LOOTED == 0, "instant loot: waits while Plumber's loot is on"); fire("LOOT_CLOSED")
LOADED.Plumber = nil; PlumberDB = nil

-- Room in the bags and rolls: items without room stay, with one sound.
local saved = { PlaySound = PlaySound, Info = C_Item.GetItemInfo, Count = C_Item.GetItemCount,
  Free = C_Container.GetContainerNumFreeSlots, Family = C_Item.GetItemFamily }
local slotType, slotInfo, slotLink, threshold = GetLootSlotType, GetLootSlotInfo, GetLootSlotLink, GetLootThreshold
SLOTINFO = {}  -- slot -> { type, quantity, quality, link }
function GetLootSlotType(i) return SLOTINFO[i] and SLOTINFO[i][1] or 0 end
function GetLootSlotInfo(i) local v = SLOTINFO[i]; return 1, "x", v[2], nil, v[3], false end
function GetLootSlotLink(i) return SLOTINFO[i][4] end
function GetLootThreshold() return 2 end
SOUNDS = {}; PlaySound = function(id) SOUNDS[#SOUNDS+1] = id end
FREE = {}      -- bag -> { free, family }
C_Container.GetContainerNumFreeSlots = function(b) local f = FREE[b]; if f then return f[1], f[2] end return 0, 0 end
C_Item.GetItemFamily = function() return 0 end
local function linkID(x) return tonumber(tostring(x):match("item:(%d+)")) end
C_Item.GetItemInfo = function(x) if type(x) == "string" then return "Item", x, 1, nil, nil, nil, nil, 20 end return saved.Info(x) end
C_Item.GetItemCount = function(x) return BAGS[linkID(x) or x] or 0 end
local cloth = "|Hitem:2589::::::::|h[Linen Cloth]|h"
SLOTINFO = { { 2, 0, 0 }, { 1, 4, 1, cloth } }
BAGS[2589] = 17; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true); paced()
check(#LOOTED == 1 and LOOTED[1] == 1 and LootFrame._alpha == 1, "instant loot: money taken, cloth with no room left in a shown window")
check(#SOUNDS == 1 and SOUNDS[1] == 139, "instant loot: the bags-full sound plays")
fire("LOOT_SLOT_CHANGED", 1); runTimers()
check(#SOUNDS == 1, "instant loot: and only once per loot")
fire("LOOT_CLOSED")
BAGS[2589] = 16; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true); paced(); check(#LOOTED == 2, "instant loot: 4 cloth fit on a stack of 16"); fire("LOOT_CLOSED")
BAGS[2589] = nil; FREE[2] = { 1, 1 }; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true); check(#LOOTED == 1, "instant loot: a free quiver slot is no room for cloth"); fire("LOOT_CLOSED")
FREE[2] = { 1, 0 }; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true); paced(); check(#LOOTED == 2, "instant loot: a free bag slot is room"); fire("LOOT_CLOSED")
-- Several part-filled stacks: their room counts together.
do
  local slots, info, have = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, BAGS[2589]
  FREE = {}; BAGS[2589] = 40
  C_Container.GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end
  C_Container.GetContainerItemInfo = function() return { itemID = 2589, stackCount = 10 } end
  LOOTSLOTS = { true, true }; LOOTED = {}
  fire("LOOT_READY", true); paced(); fire("LOOT_CLOSED")
  check(#LOOTED == 2, "instant loot: four half stacks have room")
  C_Container.GetContainerItemInfo = function() return { itemID = 2589, stackCount = 20 } end
  LOOTSLOTS = { true, true }; LOOTED = {}
  fire("LOOT_READY", true); paced(); fire("LOOT_CLOSED")
  check(#LOOTED == 1, "instant loot: full ones don't")
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, BAGS[2589] = slots, info, have
  FREE = { [2] = { 1, 0 } }
end
-- A bind question before LOOT_OPENED: the window stays; a unique item you have doesn't stop the rest.
do
  local group, method, stacks = IsInGroup, LOOTMETHOD, SLOTINFO
  SLOTINFO = {}; LOOTSLOTS = { true }; LOOTED = {}; LOCKED = { [1] = true }
  fire("LOOT_READY", true); fire("LOOT_BIND_CONFIRM", 1); fire("LOOT_OPENED", true)
  check(LootFrame._alpha == 1, "instant loot: the window stays while a bind question waits")
  fire("LOOT_CLOSED"); LOCKED = nil
  LOOTSLOTS = { true }; LOOTED = {}; fire("LOOT_READY", true)
  check(LootFrame._alpha == 0, "instant loot: and hides again for the next loot"); fire("LOOT_CLOSED")
  ERR_ITEM_MAX_COUNT = ERR_ITEM_MAX_COUNT or "You can't carry any more of those items."
  SLOTINFO = { { 2, 0, 0 }, { 2, 0, 0 }, { 2, 0, 0 } }; LOOTSLOTS = { true, true, true }; LOOTED = {}; SOUNDS = {}
  fire("LOOT_READY", true); fire("UI_ERROR_MESSAGE", 3, ERR_ITEM_MAX_COUNT); paced()
  check(#LOOTED == 3 and #SOUNDS == 0 and LootFrame._alpha == 1, "instant loot: a unique item you have doesn't stop the rest")
  fire("LOOT_CLOSED")
  -- In a group, a lockbox of yours is nobody's roll.
  IsInGroup = function() return true end; LOOTMETHOD = Enum.LootMethod.Group
  SLOTINFO = { { 1, 1, 3, cloth } }; FREE = { [2] = { 1, 0 } }
  LOOTSLOTS = { true }; LOOTED = {}; fire("LOOT_READY", true); fire("LOOT_OPENED", true, false); paced(); fire("LOOT_CLOSED")
  check(#LOOTED == 0, "instant loot: a corpse's good item is left for the roll")
  LOOTSLOTS = { true }; LOOTED = {}; fire("LOOT_READY", true); fire("LOOT_OPENED", true, true); paced(); fire("LOOT_CLOSED")
  check(#LOOTED == 1, "instant loot: out of your own lockbox it is taken")
  IsInGroup, LOOTMETHOD, SLOTINFO = group, method, stacks
end
-- The reagent bag (bag 5) takes materials only (GetItemInfo's 17th answer).
do
  local info, material = C_Item.GetItemInfo, true
  C_Item.GetItemInfo = function(x) return "Item", x, 1, 1, 1, "", "", 20, "", 1, 1, 7, 5, 0, 0, nil, material end
  local function loot(free)
    FREE = { [5] = { free, 0 } }; LOOTSLOTS = { true, true }; LOOTED = {}; SOUNDS = {}
    fire("LOOT_READY", true); paced(); fire("LOOT_CLOSED")
    return #LOOTED, #SOUNDS
  end
  local taken, sounds = loot(1)
  check(taken == 2 and sounds == 0, "instant loot: a free reagent bag slot is room for a material")
  taken, sounds = loot(0)
  check(taken == 1 and sounds == 1, "instant loot: a full reagent bag is not")
  material = false
  taken, sounds = loot(1)
  check(taken == 1 and sounds == 1, "instant loot: nor a free slot in it for anything else")
  C_Item.GetItemInfo = info
  FREE = { [2] = { 1, 0 } }
end
SLOTINFO[2][3] = 3; INGROUP = true; LOOTMETHOD = 3; SOUNDS = {}; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true)
check(#LOOTED == 1 and #SOUNDS == 0, "instant loot: a rare under group loot is left for the roll")
fire("LOOT_CLOSED"); INGROUP = nil; LOOTMETHOD = nil
FREE = {}; SLOTINFO[2][3] = 1; fl.db.fullSound = false; SOUNDS = {}; LOOTSLOTS = { true, true }; LOOTED = {}
fire("LOOT_READY", true); check(#SOUNDS == 0, "instant loot: no sound with the option off"); fire("LOOT_CLOSED")
-- Money first, then items last to first: full bags stopping the items never strand the coins.
SLOTINFO = { { 2, 0, 0 }, { 1, 1, 1, cloth }, { 1, 1, 1, cloth } }; FREE[0] = { 5, 0 }
LOOTSLOTS = { true, true, true }; LOOTED = {}
fire("LOOT_READY", true); paced()
check(LOOTED[1] == 1 and LOOTED[2] == 3 and LOOTED[3] == 2, "instant loot: money first, then items last to first")
fire("LOOT_CLOSED"); FREE = {}
fl.db.fullSound = true; SOUNDS = {}; SLOTINFO = { { 1, 1, 1, "item" } }
LOOTSLOTS = { true }; LOCKED = { [1] = true }; LOOTED = {}
fire("LOOT_READY", true); fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
check(#SOUNDS == 1, "instant loot: the server's bags-full error plays the sound too")
fire("LOOT_CLOSED"); LOCKED = nil
PlaySound, C_Item.GetItemInfo, C_Item.GetItemCount = saved.PlaySound, saved.Info, saved.Count
C_Container.GetContainerNumFreeSlots, C_Item.GetItemFamily = saved.Free, saved.Family
GetLootSlotType, GetLootSlotInfo, GetLootSlotLink, GetLootThreshold = slotType, slotInfo, slotLink, threshold
check(option(fl, "fullSound") ~= nil, "instant loot: Sound When Bags Are Full offered in the options")
-- Which sound.
do
  local played = {}
  local ps = PlaySound
  PlaySound = function(id) played[#played + 1] = id end
  fl.db.sound = "raid"
  LOOTSLOTS = { true }; LOCKED = { [1] = true }; LOOTED = {}
  fire("LOOT_READY", true); fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
  check(played[1] == 8959, "instant loot: the chosen bags-full sound plays")
  fire("LOOT_CLOSED"); LOCKED = nil; fl.db.sound = "chime"; PlaySound = ps
end
-- Keep Auto Loot On.
CVARS.autoLootDefault = false
fl.db.autoLootOn = true; fl.OnOptionChanged(fl, "autoLootOn")
check(CVARS.autoLootDefault == true, "instant loot: Keep Auto Loot On turns the game's auto loot on")
fl.db.autoLootOn = false
-- SpeedyAutoLoot: idle while it's loaded, its settings taken over once.
LOADED.SpeedyAutoLoot = true
SpeedyAutoLootDB = { global = { enableSound = true, InventoryFullSound = 12889, alwaysEnableAutoLoot = true } }
ForeverGearboxDB.imported.SpeedyAutoLoot = nil
disable(fl); enable(fl)
LOOTSLOTS = { true }; LOOTED = {}
fire("LOOT_READY", true)
check(#LOOTED == 0 and noticeShown(fl, ns.L.FASTLOOT_SPEEDY) == true, "instant loot: waits while SpeedyAutoLoot is loaded")
check(fl.db.fullSound == true and fl.db.sound == "alarm" and fl.db.autoLootOn == true, "instant loot: SpeedyAutoLoot's settings copied")
fire("LOOT_CLOSED")
CVARS.autoLootDefault = false; ns.SetOption(fl, "autoLootOn", true)
check(CVARS.autoLootDefault == false, "instant loot: changing an option while it waits leaves the game's auto loot alone")
CVARS.autoLootDefault = true
LOADED.SpeedyAutoLoot = nil; SpeedyAutoLootDB = nil
fl.db.sound = nil; fl.db.autoLootOn = nil
disable(fl); enable(fl)
LOOTSLOTS = { true }; LOOTED = {}
fire("LOOT_READY", true); check(#LOOTED == 1, "instant loot: works again once SpeedyAutoLoot is gone"); fire("LOOT_CLOSED")

-- Loot Log -------------------------------------------------------------------------------------
ll = GB.modules.ExtrasLootLog
lreg = EDITREG.ExtrasLootLog
check(ll and ll.enabled and lreg and lreg.frame, "loot log registered, in Edit Mode")
logInner = lreg.frame.inner
function logLines() local t = {} for _, c in ipairs(FRAMES) do if c._parent == logInner and c._shown and rawget(c, "entry") then t[#t+1] = c end end return t end
-- An item's key also holds its name ("item:2589:Linen Cloth"); byKey("item:2589") finds it by the ID.
function byKey(k)
  for _, l in ipairs(logLines()) do
    if l.entry.key == k or l.entry.key:find(k .. ":", 1, true) == 1 then return l end
  end
end
BAGS[2589] = 17
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|rx4.")
cloth = byKey("item:2589")
check(cloth and cloth.name._text == "Linen Cloth" and cloth.item.Count._text == 4 and cloth.sub._text == "You have 17", "loot log: item line with count and how many you have")
qc = ns.LootFeedRows.QualityColor(1)
check(cloth.name._color and cloth.name._color[1] == qc[1] and cloth.name._color[3] == qc[3], "loot log: the name in the quality's color")
-- Loot Window, the default: the loot window's own card, tinted in the quality's color.
check(cloth.card._shown and cloth.card._atlas == "looting_itemcard_bg" and cloth.stroke._atlas == "looting_itemcard_stroke_normal"
  and cloth.card._vertex[1] == qc[1] and cloth.card._vertex[3] == qc[3],
  "loot log: Loot Window rows are the loot window's item card, tinted in the quality's color")
check(cloth._h == 46 and cloth.item._shown and cloth.item._scale == 1 and cloth.item._quality == 1,
  "loot log: the card's 46 px row and the loot window's full-size item button with its quality border")
ll.db.tooltips = true; ll.OnOptionChanged(ll, "tooltips"); cloth._scripts.OnEnter(cloth)
check(cloth.highlight._shown and cloth.highlight._blend == "ADD", "loot log: the click-state stroke lights a card under the mouse")
cloth._scripts.OnLeave(cloth); ll.db.tooltips = false; ll.OnOptionChanged(ll, "tooltips")
check(not cloth.highlight._shown, "loot log: and goes with the mouse")
-- None: no icon, the text starting at the edge.
ll.db.icons = "none"; ll.OnOptionChanged(ll, "icons")
check(not cloth.item._shown and cloth.slot._w == 1, "loot log: None: no icon, the text at the row's edge")
ll.db.icons = "plain"; ll.OnOptionChanged(ll, "icons")
check(cloth.item._shown, "loot log: an old saved icon style (Plain, Quality Border) reads as Item Buttons")
ll.db.icons = "game"; ll.OnOptionChanged(ll, "icons")
check(option(ll, "icons") and option(ll, "look") and option(ll, "look").choices[1][1] == "card", "loot log: Row Style and Icon Style offered in the options")
check(not option(ll, "look").choices[3], "loot log: two row styles, Loot Window and Clean")
check(cloth.slide._offset and cloth.slide._offset[1] == 60, "loot log: leaves sliding right")
check(ll.db.side == "auto", "loot log: Fade Toward is Automatic by default")
ll.db.x = -400; ll.OnOptionChanged(ll, "x")
check(cloth.slide._offset[1] == -60 and cloth.card._texcoord ~= nil,
  "loot log: Automatic: a feed left of the middle slides out to the left, its card mirrored")
ll.db.side = "right"; ll.OnOptionChanged(ll, "side")
check(cloth.slide._offset[1] == 60, "loot log: Fade Toward Right overrides it")
ll.db.side, ll.db.x = "auto", 330; ll.OnOptionChanged(ll, "side")
check(cloth.slide._offset[1] == 60, "loot log: on the right half it fades right")
ll.db.look = "card"; ll.OnOptionChanged(ll, "look")
flashes = 0; cloth.flashAnim.Play = function() flashes = flashes + 1 end
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r.")
check(#logLines() == 1 and cloth.item.Count._text == 5, "loot log: the same item again adds to its line")
check(flashes == 1 and cloth.flash._blend == "ADD" and cloth.flash._vertex[1] == qc[1], "loot log: the row flashes in its quality's color when more adds to it")
-- Clean: no background, outlined text.
ll.db.look = "clean"; ll.OnOptionChanged(ll, "look")
check(not cloth.card._shown and cloth.name._font[3] == "OUTLINE", "loot log: Clean: no background, the text outlined")
-- Compact Lines: one short line, the bag total right after the name.
ll.db.look = "card"; ll.db.compact = true; ll.OnOptionChanged(ll, "compact")
check(cloth._h == 24 and cloth.sub._shown and cloth.sub._text == "17x" and cloth.sub._point[1] == "LEFT"
  and cloth.sub._point[2] == cloth.name and cloth.sub._point[3] == "RIGHT",
  "loot log: Compact Lines: a 24 px line, \"17x\" right after the name instead of \"You have 17\"")
-- The count follows the bags (the loot line can come before they count it); none shows no "0x".
BAGS[2589] = nil; fire("BAG_UPDATE_DELAYED")
check(cloth.sub._text == "", "loot log: no \"0x\" when you have none (" .. tostring(cloth.sub._text) .. ")")
BAGS[2589] = 17; fire("BAG_UPDATE_DELAYED")
check(cloth.sub._text == "17x", "loot log: the count is read again when the bags update (" .. tostring(cloth.sub._text) .. ")")
ll.db.compact = false
ll.db.look = "band"; ll.OnOptionChanged(ll, "look")
check(cloth.card._shown and cloth._h == 46 and cloth.sub._shown, "loot log: an old saved style (Fading Band, Dark Card) reads as Loot Window")
ll.db.look = "card"; ll.OnOptionChanged(ll, "look")
fire("CHAT_MSG_LOOT", "You receive loot: |cff9d9d9d|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r.")
check(byKey("item:2934") ~= nil, "loot log: poor items shown at Poor")
ll.db.quality = "1"; fire("CHAT_MSG_LOOT", "You receive loot: |cff9d9d9d|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r.")
check(byKey("item:2934").item.Count._text == "", "loot log: poor items skipped above Poor"); ll.db.quality = "0"
fire("CHAT_MSG_LOOT", "Arrow receives loot: |cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r.")
check(byKey("item:4306") == nil, "loot log: other players' loot left out")
MerchantFrame:Hide(); fire("PLAYER_MONEY"); MONEY = MONEY + 1234; fire("PLAYER_MONEY")
coins = byKey("money"); check(coins and coins.name._text == "1234c", "loot log: money gained")
check(coins.item._quality == nil and coins.card._vertex[1] == 1 and coins.card._vertex[2] == 0.82 and coins.name._color[3] == 1,
  "loot log: money row without a quality border, its card gold, its amount in white")
MerchantFrame:Show(); MONEY = MONEY + 500; fire("PLAYER_MONEY"); MerchantFrame:Hide()
check(byKey("money").name._text == "1234c", "loot log: vendor sales left out")
MONEY = MONEY - 100; fire("PLAYER_MONEY"); check(byKey("money").name._text == "1234c", "loot log: spending left out")
fire("CURRENCY_DISPLAY_UPDATE", 1901, 150, 25)
honor = byKey("currency:1901"); check(honor and honor.name._text == "Honor" and honor.sub._text == "You have 150", "loot log: currency")
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your Stormwind reputation has increased by 250.")
rep = byKey("rep:Stormwind"); check(rep and rep.sub._text == "+250 reputation", "loot log: reputation")
n = #logLines()
check(n == 5, "loot log: five lines up (" .. n .. ")")
for i = 1, 3 do fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:" .. (5000 + i) .. "::::::::|h[Thing " .. i .. "]|h|r.") end
check(#logLines() == 6 and byKey("item:2589") == nil, "loot log: at 6 lines the oldest goes")
-- Newest at the bottom with New Lines at the Bottom.
ls = logLines(); local newest = byKey("item:5003")
check(newest._point and newest._point[1] == "BOTTOMLEFT" and newest._point[5] == 0, "loot log: newest line at the bottom")
-- Fading: lines go after their time, staggered.
ex1, ex2 = byKey("item:5001").expire, byKey("item:5002").expire
check(math.abs((ex2 - ex1) - 0.25) < 1e-6, "loot log: loot that came together fades 0.25 s apart")
-- Edit Mode samples, and clearing on disable.
lreg.sample(true); check(byKey("preview1") and byKey("preview3"), "loot log: Edit Mode shows examples")
check(byKey("preview1").entry.quality == 4 and byKey("preview2").entry.quality == 1 and byKey("preview4").entry.kind == "money",
  "loot log: the examples are of different qualities, so each Icon Style shows what it does")
lreg.sample(false); check(byKey("preview1") == nil, "loot log: examples go when Edit Mode closes")
-- Experience, skill-ups, quest progress, bag space, highlights, mouse.
XPNOW.xp = 400; fire("PLAYER_XP_UPDATE", "player")
xp = byKey("xp"); check(xp and xp.name._text == "+300 experience" and xp.sub._text == "40% of the way to level 11", "loot feed: experience gained, with the level's progress")
XPNOW.xp, XPNOW.level, XPNOW.max = 50, 11, 1200; fire("PLAYER_XP_UPDATE", "player")
check(byKey("xp").name._text == "+950 experience", "loot feed: a level-up counts what was left of the old level")
fire("CHAT_MSG_SKILL", "Your skill in Tailoring has increased to 51.")
fire("CHAT_MSG_SKILL", "Your skill in Tailoring has increased to 52.")
sk = byKey("skill:Tailoring"); check(sk and sk.sub._text == "Skill 52" and sk.entry.count == 52, "loot feed: a skill-up shows the new rank, not a sum")
-- Quest progress is the game's own message at the top of the screen: no row, no option, also where it was on.
ForeverGearboxDB.modules.ExtrasLootLog.objectives = true
disable(ll); enable(ll)
fire("UI_INFO_MESSAGE", 0, "Kobold Vermin slain: 3/8")
check(byKey("obj:Kobold Vermin") == nil and option(ll, "objectives") == nil and ll.db.objectives == nil,
  "loot feed: quest progress is left to the game, also with the old option saved as on")
ForeverGearboxDB.modules.ExtrasLootLog.objectives = nil
-- Bag space.
local savedInfo, savedSlots, savedFree = C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots
FREENOW = 10; C_Container.GetContainerNumFreeSlots = function(b) if b == 0 then return FREENOW, 0 end return 0, 0 end
disable(ll); enable(ll)
fire("CHAT_MSG_LOOT", "You receive loot: |cff9d9d9d|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r.")
fire("BAG_UPDATE_DELAYED")
check(byKey("item:2934") ~= nil and byKey("junk") == nil, "loot feed: junk is loot like any other, no junk summary")
FREENOW = 4; fire("BAG_UPDATE_DELAYED")
bg = byKey("bags"); check(bg and asRead(bg.name._text) == "Only 4 bag slots free", "loot feed: warns as bags fill")
FREENOW = 3; fire("BAG_UPDATE_DELAYED"); check(asRead(byKey("bags").name._text) == "Only 4 bag slots free", "loot feed: no new warning further down")
FREENOW = 0; fire("BAG_UPDATE_DELAYED"); check(byKey("bags").name._text == "Your bags are full", "loot feed: and again when full")
C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots = savedInfo, savedSlots, savedFree
-- Quest starter glow, longer rare loot.
C_TooltipInfo.GetHyperlink = function(link) if link:match("item:1307") then return { lines = { { leftText = ITEM_STARTS_QUEST } } } end end
QUALITY[1307], QUALITY[7000] = 1, 3
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:1307::::::::|h[Gold Pickup Schedule]|h|r.")
check(byKey("item:1307").glow._shown and not byKey("item:2589"), "loot feed: quest starters glow")
ll.db.rareDuration = 15
fire("CHAT_MSG_LOOT", "You receive loot: |cff0070dd|Hitem:7000::::::::|h[Blue Thing]|h|r.")
check(byKey("item:7000").expire - GetTime() >= 14.9, "loot feed: rare loot stays its own time")
ll.db.rareDuration = 0
-- Mouse: right-click dismisses; in combat the feed lets the mouse through.
row = byKey("item:1307"); check(row._mouseOn == true, "loot feed: rows take the mouse to be dismissed")
local toggled, keepToggle = 0, ns.LootHistory.Toggle
ns.LootHistory.Toggle = function() toggled = toggled + 1 end
row._scripts.OnMouseUp(row, "LeftButton")
check(toggled == 1, "loot feed: left-click on a row opens Loot History")
ns.LootHistory.Toggle = keepToggle
row._scripts.OnMouseUp(row, "RightButton"); check(row.expire == 0, "loot feed: right-click sends a row away")
COMBAT = true; fire("PLAYER_REGEN_DISABLED"); check(byKey("item:7000")._mouseOn == false, "loot feed: click-through in combat")
COMBAT = false; fire("PLAYER_REGEN_ENABLED"); check(byKey("item:7000")._mouseOn == true, "loot feed: mouse back after combat")
do -- the 10 Hz expiry check runs only while rows show
  local feedFrame = byKey("item:7000"):GetParent():GetParent()
  check(feedFrame._scripts.OnUpdate ~= nil, "loot feed: the expiry check runs while rows show")
  disable(ll)
  check(feedFrame._scripts.OnUpdate == nil, "loot feed: and stops once the feed is empty")
end
check(#logLines() == 0, "loot log: empty when off"); enable(ll)





-- Loot Feed details ---------------------------------------------------------------------------
if not ll.enabled then enable(ll) end
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your Darnassus reputation has increased by 100.")
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your Darnassus reputation has decreased by 300.")
dar = byKey("rep:Darnassus")
check(dar and dar.sub._text == "-200 reputation" and dar.sub._color[1] == ns.Kit.Colors.red[1] and dar.sub._color[2] == ns.Kit.Colors.red[2],
  "loot log: a reputation row turns red when the total becomes a loss")
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your Ironforge reputation has increased by 110. (+10.0 bonus)")
rep = byKey("rep:Ironforge"); check(rep and rep.sub._text == "+110 reputation", "loot log: reputation with a bonus")
ll.db.quality = "not a number"
fire("CHAT_MSG_LOOT", "You receive loot: |cff9d9d9d|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r.")
check(byKey("item:2934") ~= nil, "loot log: a broken saved quality reads as Poor"); ll.db.quality = "0"

-- Others' loot isn't in the feed, in a group too: it stays in chat.
local swordLink = "|cff1eff00|Hitem:2632::::::::|h[Curved Dagger]|h|r"
INGROUP = true
fire("CHAT_MSG_LOOT", "Ann receives loot: " .. swordLink .. ".", "Ann-Realm")
local others = false
for _, f in ipairs(FRAMES) do if f.entry and f.entry.id == 2632 and f._shown then others = true end end
check(not others and option(ll, "party") == nil, "loot feed: others' loot not shown, no Party Loot option")
INGROUP = false

-- Hide Loot in Chat: the feed's lines leave chat, the rest stay.
ll.OnOptionChanged(ll, "hideChat")
check(chatFilter("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r."),
  "hide in chat: your loot taken out of chat")
INGROUP = true
check(not chatFilter("CHAT_MSG_LOOT", "Ann receives loot: " .. swordLink .. "."), "hide in chat: others' loot stays in chat")
INGROUP = false
check(not chatFilter("CHAT_MSG_LOOT", "Need Roll - 54 for [Curved Dagger] by Ann"), "hide in chat: rolls stay")
local moneyWas = ll.db.money; ll.db.money = true
check(chatFilter("CHAT_MSG_MONEY", "You loot 5 Copper"), "hide in chat: your money")
ll.db.money = moneyWas
ll.db.hideChat = false; ll.OnOptionChanged(ll, "hideChat")
check(not chatFilter("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r."),
  "hide in chat: off, loot stays in chat")
ll.db.hideChat = nil; ll.OnOptionChanged(ll, "hideChat")
INGROUP = nil

-- Session history (for /loothistory): every item, money and experience, whatever the feed shows.
local H = ns.LootHistory
local before, money = #H.records, H.money
ll.db.quality = "3"
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|rx2.")
ll.db.quality = nil
local last = H.records[#H.records]
check(#H.records == before + 1 and last.kind == "item" and last.id == 2589 and last.count == 2,
  "history: an item below the feed's quality is still kept")
local heard
H.Watch(function(r) heard = r end)
MONEY = (MONEY or 0) + 250; fire("PLAYER_MONEY")
check(H.money == money + 250 and heard and heard.kind == "money", "history: money adds up, listeners told")

-- The window: By Item adds up, Latest is newest first; Clear empties it.
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|rx3.")
ns.Test.LootHistory.SetView("items")
local linen
for _, r in ipairs(ns.Test.LootHistory.Rows()) do if r.id == 2589 then linen = r end end
check(linen and linen.count >= 5, "history: By Item adds the same item up")
ns.Test.LootHistory.SetView("latest")
check(ns.Test.LootHistory.Rows()[1].kind == "item" and ns.Test.LootHistory.Rows()[1].count == 3, "history: Latest starts with the newest")
COMBAT = true; check(H.Toggle() == true and H.Toggle() == true, "history: opens and closes in combat too"); COMBAT = false
check(H.Toggle() == true and ForeverGearboxLootHistory:IsShown(), "history: the window opens")
check(ForeverGearboxLootHistory._template == "ButtonFrameTemplate" and #ForeverGearboxLootHistory.Tabs == 2
  and ForeverGearboxLootHistory.Tabs[1]._template == "PanelTabButtonTemplate", "history: Blizzard's portrait window with bottom tabs, as Stockpile")
SlashCmdList.FGBLOOTHISTORY(""); local closedBySlash = not ForeverGearboxLootHistory:IsShown()
SlashCmdList.FGBLOOTHISTORY("")
check(closedBySlash and ForeverGearboxLootHistory:IsShown() and option(ll, "hideChat") ~= nil, "history: /loothistory is the same toggle")
local action
for _, a in ipairs(ll.actions or {}) do if a.description == ns.L.LOOTHISTORY_DESC then action = a end end
local closedByAction = action and (action.fn() or true) and not ForeverGearboxLootHistory:IsShown()
if action then action.fn() end
check(closedByAction and ForeverGearboxLootHistory:IsShown(), "history: a button in Loot Feed's settings")
H.Toggle(); check(not ForeverGearboxLootHistory:IsShown(), "history: and closes it")
do -- Dragging it saves where it is, for the next time it is built (after a reload).
  local w = ForeverGearboxLootHistory
  w._point = { "TOPLEFT", UIParent, "TOPLEFT", 120, -80 }
  w._scripts.OnDragStop(w)
  local pos = ll.db.historyWindow
  check(pos[1] == "TOPLEFT" and pos[2] == "TOPLEFT" and pos[3] == 120 and pos[4] == -80, "history: a dragged window keeps its place")
end

-- Same item ID, another suffix: two things, in the feed and in By Item.
do
  local function green(name) return "You receive loot: |cff1eff00|Hitem:6512::::::::|h[" .. name .. "]|h|r." end
  local function rowsOf(name) local n = 0; for _, l in ipairs(logLines()) do if l.name._text == name then n = n + 1 end end return n end
  disable(ll); enable(ll)
  fire("CHAT_MSG_LOOT", green("Disciple's Robe of the Owl")); fire("CHAT_MSG_LOOT", green("Disciple's Robe of the Bear"))
  check(rowsOf("Disciple's Robe of the Owl") == 1 and rowsOf("Disciple's Robe of the Bear") == 1,
    "loot feed: the same item with another suffix gets its own row")
  fire("CHAT_MSG_LOOT", green("Disciple's Robe of the Bear"))
  check(#logLines() == 2, "loot feed: and the same suffix still adds to its row")
  ns.Test.LootHistory.SetView("items")
  local counts = {}
  for _, r in ipairs(ns.Test.LootHistory.Rows()) do counts[r.name] = r.count end
  check(counts["Disciple's Robe of the Owl"] == 1 and counts["Disciple's Robe of the Bear"] == 2,
    "history: By Item keeps suffixes apart")
  ns.Test.LootHistory.SetView("latest")
end

-- The history has your items with Items off too, as it has money and experience with theirs off.
do
  local before = #H.records
  ll.db.items = false
  fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r.")
  check(#H.records == before + 1 and byKey("item:4306") == nil, "history: items kept with Items off, no row in the feed")
  check(not chatFilter("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r."),
    "hide in chat: with Items off your loot stays in chat")
  ll.db.items = nil
end

-- Hide in chat leaves what the feed doesn't show: too poor for Lowest Quality, a currency that is lost.
do
  local poor = "You receive loot: |cff9d9d9d|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r."
  local fine = "You receive loot: |cff1eff00|Hitem:2632::::::::|h[Curved Dagger]|h|r."
  ll.db.quality = "2"
  check(not chatFilter("CHAT_MSG_LOOT", poor), "hide in chat: an item below Lowest Quality stays in chat")
  check(chatFilter("CHAT_MSG_LOOT", fine), "hide in chat: an item the feed shows still leaves chat")
  ll.db.quality = nil
  check(chatFilter("CHAT_MSG_LOOT", poor), "hide in chat: at Poor everything of yours leaves chat")
  check(chatFilter("CHAT_MSG_CURRENCY", "You receive currency: [Honor]x25") and chatFilter("CHAT_MSG_CURRENCY", "You receive currency: [Honor]"),
    "hide in chat: currency you gain")
  check(not chatFilter("CHAT_MSG_CURRENCY", "You've lost [Honor]x5."), "hide in chat: a lost currency stays in chat")
  check(chatFilter("CHAT_MSG_MONEY", "Your share of the loot is 5 Copper.") and chatFilter("CHAT_MSG_MONEY", "Your share of the loot is 5 Copper (+1 Copper)"),
    "hide in chat: your share of the money, with a bonus too")
end

-- Currencies the game only counts with (no description, or marked [DNT]) are no loot.
do
  local info = C_CurrencyInfo.GetCurrencyInfo
  C_CurrencyInfo.GetCurrencyInfo = function(id)
    if id == 3498 then return { name = "[DNT] Class Talent Reset", description = "[DNT] Tracks recent talent resets.", quality = 1, quantity = 1 } end
    if id == 3473 then return { name = "Renown - PvP Rank", description = "[DNT]", quality = 1, quantity = 1 } end
    if id == 3485 then return { name = "Renown - Legacy Rank", description = "", quality = 1, quantity = 1 } end
    if id == 515 then return { name = "Darkmoon Prize Ticket", description = "Awarded at the Darkmoon Faire.", quality = 1, quantity = 3 } end
    return info(id)
  end
  for _, id in ipairs({ 3498, 3473, 3485, 515 }) do fire("CURRENCY_DISPLAY_UPDATE", id, 1, 1) end
  check(not byKey("currency:3498") and not byKey("currency:3473") and not byKey("currency:3485"), "loot feed: the game's hidden currencies get no row")
  check(byKey("currency:515") ~= nil, "loot feed: a real currency does")
  C_CurrencyInfo.GetCurrencyInfo = info
end

-- Gold taken out of a bank is yours already.
do
  local had = H.money
  for kind, id in pairs(Enum.PlayerInteractionType) do
    INTERACTING = id; MONEY = MONEY + 700; fire("PLAYER_MONEY")
    check(H.money == had, "loot feed: gold taken out of a bank is no loot (" .. kind .. ")"); had = H.money
  end
  INTERACTING = nil; MONEY = MONEY + 30; fire("PLAYER_MONEY")
  check(H.money == had + 30, "loot feed: and away from the bank money counts again")
end

-- A level-up whose new level the game tells only after the new experience.
do
  local was = { xp = XPNOW.xp, max = XPNOW.max, level = XPNOW.level }
  XPNOW.xp, XPNOW.max, XPNOW.level = 1100, 1200, 11; fire("PLAYER_XP_UPDATE", "player")
  local had = H.xp
  XPNOW.xp, XPNOW.max = 50, 1400; fire("PLAYER_XP_UPDATE", "player")
  check(H.xp == had + 150, "loot feed: a level-up counts before the level itself has changed (" .. (H.xp - had) .. ")")
  XPNOW.level = 12; XPNOW.xp = 80; fire("PLAYER_XP_UPDATE", "player")
  check(H.xp == had + 180, "loot feed: and isn't counted again with the next experience (" .. (H.xp - had) .. ")")
  XPNOW.xp, XPNOW.max, XPNOW.level = was.xp, was.max, was.level
end

-- A long session: Latest keeps the last 500, By Item and the sums everything.
do
  H.Clear()
  check(#H.records == 0 and H.money == 0 and H.xp == 0 and H.itemCount == 0, "history: Clear empties it all")
  fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|rx7.")
  for _ = 1, 600 do H.Add({ kind = "xp", count = 1, name = "+1" }) end
  ns.Test.LootHistory.SetView("items")
  local list = ns.Test.LootHistory.Rows()
  check(#list == 1 and list[1].count == 7 and H.itemCount == 7, "history: By Item still has what came before the last 500 entries")
  ns.Test.LootHistory.SetView("latest")
  check(#ns.Test.LootHistory.Rows() == 500 and H.xp == 600, "history: Latest keeps the last 500")
  H.Clear(); check(#ns.Test.LootHistory.Rows() == 0, "history: empty again")
  ns.Test.LootHistory.SetView("items"); check(#ns.Test.LootHistory.Rows() == 0, "history: By Item empty again too"); ns.Test.LootHistory.SetView("latest")
end

-- The game's own /loot (its loot rolls window) stays the game's.
do
  local taken
  for i = 1, 5 do if _G["SLASH_FGBLOOTHISTORY" .. i] == "/loot" then taken = true end end
  check(not taken and SLASH_FGBLOOTHISTORY1 == "/loothistory", "history: opens with /loothistory, the game's /loot left alone")
end

-- RPGLootFeed loaded: the feed waits.
LOADED.RPGLootFeed = true
disable(ll); enable(ll)
check(noticeShown(ll, ns.L.LOOTFEED_RPG) == true and not chatFilter("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r."),
  "loot feed: waits while RPGLootFeed is loaded, chat left alone")
ns.SetOption(ll, "hideChat", true)
check(not chatFilter("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r."),
  "loot feed: changing an option while it waits leaves chat alone")
LOADED.RPGLootFeed = nil
disable(ll); enable(ll)

disable(ll)

-- German chat lines ---------------------------------------------------------------------------
-- The readers are built from the client's format strings when the file loads, so a second Loot
-- Feed is loaded with German ones. The decreased line is made up, with its arguments swapped
-- ("%2$d" before "%1$s"), as some languages' lines are.
english = { LOOT_ITEM_SELF = LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = LOOT_ITEM_SELF_MULTIPLE,
  FACTION_STANDING_INCREASED = FACTION_STANDING_INCREASED, FACTION_STANDING_DECREASED = FACTION_STANDING_DECREASED }
LOOT_ITEM_SELF = "Ihr erhaltet Beute: %s."
LOOT_ITEM_SELF_MULTIPLE = "Ihr erhaltet Beute: %sx%d."
FACTION_STANDING_INCREASED = "Euer Ruf bei der Fraktion %s hat sich um %d verbessert."
FACTION_STANDING_DECREASED = "Euer Ruf hat sich um %2$d bei der Fraktion %1$s verschlechtert."
-- Host starts modules only at login, so this one is its module base, unwrapped, and registered
-- with Edit Mode directly.
de = setmetatable({ Register = function(_, desc, defaults) return GB.NewModule("ExtrasLootLogDE", desc, defaults) end,
  Kit = setmetatable({ EditMode = setmetatable({ Register = function(m, f) EDITREG[m.name] = { frame = f } end }, { __index = ns.Kit.EditMode }) },
    { __index = ns.Kit }) }, { __index = ns })
assert(loadfile(HOME .. "Modules/Items/LootFeed.lua"))("ForeverGearbox", de)
for k, v in pairs(english) do _G[k] = v end
llde = GB.modules.ExtrasLootLogDE; enable(llde)
logInner = EDITREG.ExtrasLootLogDE.frame.inner
BAGS[2589] = 20
fire("CHAT_MSG_LOOT", "Ihr erhaltet Beute: |cffffffff|Hitem:2589::::::::|h[Leinenstoff]|h|rx3.")
deCloth = byKey("item:2589")
check(deCloth and deCloth.name._text == "Leinenstoff" and deCloth.item.Count._text == 3, "loot feed in German: item with count")
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Euer Ruf bei der Fraktion Sturmwind hat sich um 250 verbessert.")
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Euer Ruf hat sich um 50 bei der Fraktion Sturmwind verschlechtert.")
deRep = byKey("rep:Sturmwind")
check(deRep and deRep.sub._text == "+200 reputation", "loot feed in German: reputation, arguments in either order")
disable(llde)
