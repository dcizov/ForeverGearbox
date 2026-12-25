-- Button Bag and Ammo Count: features, settings copied from MBB and QuiverCount, idling.
Lx = ns.L -- its own, not loot.lua's: each check file sets up what it reads

-- Pets.
PETS = { { "G-A", true, true }, { "G-B", true, false }, { "G-C", true, true } }
SUMMONED, OUTPET = {}, nil
C_PetJournal = { GetNumPets = function() return #PETS end,
  GetPetInfoByIndex = function(i) local p = PETS[i]; return p[1], nil, p[2], nil, nil, p[3] end,
  GetSummonedPetGUID = function() return OUTPET end,
  SummonPetByGUID = function(g) SUMMONED[#SUMMONED+1] = g; OUTPET = g end,
  DismissSummonedPet = function() OUTPET = nil end }
function IsStealthed() return false end
function IsMounted() return MOUNTED end
function IsFlying() return false end
function UnitInVehicle() return false end
ON_TAXI = false
function UnitIsDeadOrGhost() return false end
-- Ammo.
AMMO = 2512; ITEMCLASS[2512] = { 6, 2 }; BAGS[2512] = 180
Enum.ItemClass = { Projectile = 6 }
function GetInventoryItemID(_, slot) if slot == 0 then return AMMO end end
FAMILY = { [2] = 1 }
C_Container.GetContainerNumFreeSlots = function(b) return 3, FAMILY[b] or 0 end
for i = 0, 3 do local b = mock("CharacterBag" .. i .. "Slot"); b.Count = mock(); _G["CharacterBag" .. i .. "Slot"] = b end
NumberFontNormal = mock()
SOUNDS = {}
SOUNDKIT = { RAID_WARNING = 8959, MAP_PING = 3175, READY_CHECK = 8960 }
function PlaySound(k) SOUNDS[#SOUNDS+1] = k end
-- Minimap and its buttons.
Minimap = mock("Minimap"); Minimap._w, Minimap._h = 140, 140; Minimap._center = { 500, 500 }
MinimapBackdrop = mock("MinimapBackdrop")
function minimapButton(name, x, y) local b = mock(name); b._type = "Button"; b._shown = true; b._center = { x, y }; b._parent = Minimap
  b._point = { "CENTER", Minimap, "CENTER", x - 500, y - 500 }; if name then _G[name] = b end; return b end
BUGSACK = minimapButton("LibDBIcon10_BugSack", 500, 575)
ZETA = minimapButton("LibDBIcon10_Zeta", 425, 500)
TRACKING = minimapButton("MiniMapTracking", 560, 560)
NAMELESS = minimapButton(nil, 430, 450)
INNERPIN = minimapButton("SomePinOnTheMap", 510, 510)
Minimap._kids = { BUGSACK, ZETA, TRACKING, NAMELESS, INNERPIN }
SECURE = { MiniMapTracking = true }
function issecurevariable(a, b) return SECURE[b or a] == true end
function GetMinimapShape() return "ROUND" end
function GetCursorPosition() return 500, 400 end
ac, bb = GB.modules.ExtrasAmmoCount, GB.modules.ExtrasButtonBag
check(ac and bb, "the two modules registered")
check(ac.category == "items" and bb.category == "interface", "their categories")
for _, m in ipairs({ ac, bb }) do enable(m) end

-- Ammo Count
quiver = CharacterBag1Slot
function ammoText() for _, c in ipairs(quiver._children or {}) do if c._shown then return c end end end
fire("BAG_UPDATE"); runUntil(now + 0.2)
t = ammoText()
check(t and t._text == 180 and t._color[1] == 1 and t._color[2] == 0.82, "ammo: 180 on the quiver's bag button, yellow")
check(quiver.Count._alpha == 0, "ammo: the game's own count hidden there")
warnFrame = EDITREG.ExtrasAmmoCount and EDITREG.ExtrasAmmoCount.frame
check(warnFrame and warnFrame._shown and asRead(warnFrame.text._text) == "Low Ammo: only 180 arrows left!", "ammo: warning below 200")
check(#SOUNDS == 1, "ammo: sound once")
fire("BAG_UPDATE"); runUntil(now + 0.2); check(#SOUNDS == 1, "ammo: no second sound while still low")
BAGS[2512] = 450; fire("BAG_UPDATE"); runUntil(now + 0.2)
check(ammoText()._text == 450 and ammoText()._color[2] == 1 and not warnFrame._shown, "ammo: white with plenty, warning gone")
BAGS[2512] = 90; fire("BAG_UPDATE"); runUntil(now + 0.2)
check(ammoText()._color[2] == ns.Kit.Colors.red[2] and ammoText()._color[1] == 1 and #SOUNDS == 2, "ammo: red below 150, sound again on a new low")
BAGS[2512] = 89; fire("BAG_UPDATE"); runUntil(now + 0.2); check(#SOUNDS == 3, "ammo: a sound for every shot while low, as QuiverCount")
ac.db.soundWhen = "once"; ac.OnOptionChanged(ac, "soundWhen")
BAGS[2512] = 88; fire("BAG_UPDATE"); runUntil(now + 0.2); check(#SOUNDS == 3, "ammo: Once plays it once per low stretch")
ac.db.soundWhen = "each"; ac.db.soundKey = "READY_CHECK"; ac.OnOptionChanged(ac, "soundKey")
check(#SOUNDS == 4 and SOUNDS[4] == SOUNDKIT.READY_CHECK, "ammo: picking a sound plays it")
ac.db.soundKey = "MAP_PING"; ac.OnOptionChanged(ac, "soundKey")
check(#SOUNDS == 5 and SOUNDS[5] == SOUNDKIT.RAID_WARNING, "ammo: an old saved sound plays as the raid warning"); ac.db.soundKey = "RAID_WARNING"
disable(ac); check(quiver.Count._alpha == 1 and ammoText() == nil, "ammo: off gives the game's count back")
LOADED.QuiverCount = true; QuiverCountDB = { fontSize = 15, thresholds = { high = 500, mid = 100 }, lowAmmoThreshold = 300, lowAmmoSoundEnabled = false, lowAmmoSoundKey = "READY_CHECK" }
enable(ac); runUntil(now + 0.2)
check(ac.db.size == 15 and ac.db.high == 500 and ac.db.mid == 100 and ac.db.warnAt == 300 and ac.db.sound == false and ac.db.soundKey == "READY_CHECK", "ammo: took over QuiverCount's settings")
check(ammoText() == nil and noticeShown(ac, Lx.AMMO_OLD) == true, "ammo: waits while QuiverCount is loaded")
ok, err = pcall(ac.OnOptionChanged, ac, "warnAt")
check(ok and ammoText() == nil, "ammo: changing an option while QuiverCount is loaded neither breaks nor draws over it" .. (ok and "" or (": " .. tostring(err))))
-- QuiverCount stays loaded until a reload, so the module starts again with it off.
LOADED.QuiverCount = nil; disable(ac); enable(ac); fire("BAG_UPDATE"); runUntil(now + 0.2); check(ammoText() ~= nil, "ammo: works once QuiverCount is off")

-- Button Bag
check(BUGSACK._parent ~= Minimap and ZETA._parent ~= Minimap, "button bag: addon buttons on the edge taken")
check(TRACKING._parent == Minimap and NAMELESS._parent == Minimap and INNERPIN._parent == Minimap, "button bag: Blizzard's, nameless and map pins left")
tray = BUGSACK._parent
check(tray and not tray._shown, "button bag: closed at first")
BUGSACK:SetPoint("TOPLEFT", Minimap, "TOPLEFT", 1, 1)
check(BUGSACK._point[1] == "CENTER" and BUGSACK._point[2] ~= Minimap or BUGSACK._point[2] == Minimap and BUGSACK._point[4] == 0,
  "button bag: the addon can't move a taken button")
bagButton = tray._parent
bagButton._scripts.OnClick(bagButton)
check(tray._shown, "button bag: click opens it")
check(BUGSACK._point[2] == bagButton and math.abs(BUGSACK._point[4] + 31) < 1e-9 and ZETA._point[4] == -62, "button bag: fanned out to the left in name order")
ZETA:Hide(); runUntil(now + 0.1)
bagButton._mouse = true; runUntil(now + 0.5); check(tray._shown, "button bag: stays open under the mouse")
bagButton._mouse = false; runUntil(now + 1.5); check(not tray._shown, "button bag: folds away a second after the mouse leaves")
ZETA:Show(); runUntil(now + 0.1)
disable(bb)
check(BUGSACK._parent == Minimap and BUGSACK._point[2] == Minimap and BUGSACK._point[4] == 0 and BUGSACK._point[5] == 75, "button bag: off gives every button back where it was")
BUGSACK:SetPoint("TOP", Minimap, "TOP", 0, 9); check(BUGSACK._point[5] == 9, "button bag: its addon can move it again")
BUGSACK:SetPoint("CENTER", Minimap, "CENTER", 0, 75)
LOADED.MBB = true; MBB_DB = { ButtonOrder = { "LibDBIcon10_Zeta", "LibDBIcon10_BugSack" } }
MBB_Options = { AttachToMinimap = 1, ButtonPos = { 35.38, -169.8 }, ExpandDirection = 4, MaxButtonsPerLine = 0, CollapseTimeout = 2 }
enable(bb)
check(bb.db.direction == "down" and bb.db.closeAfter == 2 and bb.db.angle > 240 and bb.db.angle < 300, "button bag: took over MBB's direction, timeout and place (" .. bb.db.angle .. ")")
check(BUGSACK._parent == Minimap, "button bag: waits while MinimapButtonBag is loaded")
disable(bb); LOADED.MBB = nil; enable(bb)
bagButton._scripts.OnClick(bagButton)
check(ZETA._point[5] == -31 and BUGSACK._point[5] == -62, "button bag: MBB's order kept, opening downward")
-- The right-click menu, size, detaching, LibDBIcon's fade.
local function menuEntry(name)
  local found
  local function node() local n = { kids = {} }
    function n:CreateTitle() end
    function n:CreateButton(label, fn) local k = node(); k.label, k.fn = label, fn; self.kids[#self.kids+1] = k; if label == name then found = k end; return k end
    function n:CreateCheckbox(label, get, set) local k = { label = label, get = get, set = set }; self.kids[#self.kids+1] = k; return k end
    return n end
  MENUUTIL_WAS = MenuUtil
  MenuUtil = { CreateContextMenu = function(owner, gen) gen(owner, node()) end }
  bagButton._scripts.OnClick(bagButton, "RightButton")
  return found
end
local zeta = menuEntry("Zeta")
check(zeta and zeta.kids[1].label == "Keep on Minimap" and zeta.kids[1].get() == false, "button bag: right-click lists the buttons")
zeta.kids[1].set()
check(ZETA._parent == Minimap and ns.DB().bagKeep.LibDBIcon10_Zeta, "button bag: Keep on Minimap gives the button back")
fire("PLAYER_REGEN_ENABLED"); check(ZETA._parent == Minimap, "button bag: and a rescan leaves it there")
menuEntry("Zeta").kids[1].set(); check(ZETA._parent ~= Minimap, "button bag: unticked, it goes back in the bag")
-- Full looks ask only about children that could be a button; a new one is still collected.
do
  local asked = 0
  local pin = minimapButton(nil, 430, 450); pin.GetName = function() asked = asked + 1 end
  Minimap._kids[#Minimap._kids + 1] = pin
  Minimap.GetNumChildren = function(s) return #s._kids end
  runUntil(now + 3.1); local first = asked
  runUntil(now + 65)
  check(first == 1 and asked == 1, "button bag: a map pin is looked at once, not at every scan (" .. asked .. ")")
  local looks, kids = 0, Minimap.GetChildren
  Minimap.GetChildren = function(s) looks = looks + 1; return kids(s) end
  fire("PLAYER_REGEN_ENABLED")
  check(looks == 0, "button bag: nothing new after a fight, nothing looked through")
  COMBAT = true
  LATE = minimapButton("LateAddonMinimapButton", 500, 425); Minimap._kids[#Minimap._kids + 1] = LATE
  runUntil(now + 3.1); check(LATE._parent == Minimap, "button bag: a new button waits for the end of combat")
  COMBAT = false; fire("PLAYER_REGEN_ENABLED")
  check(looks == 1 and LATE._parent ~= Minimap, "button bag: and is collected right after it")
  -- Unticking Keep on Minimap in combat: collected after it, with no new child.
  menuEntry("Zeta").kids[1].set()
  COMBAT = true; menuEntry("Zeta").kids[1].set(); check(ZETA._parent == Minimap, "button bag: unticked in combat, it stays for now")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); check(ZETA._parent ~= Minimap, "button bag: and goes into the bag after it")
  COMBAT = true; menuEntry("Zeta").kids[1].set(); check(ZETA._parent ~= Minimap, "button bag: ticked in combat, it stays in the bag for now")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); check(ZETA._parent == Minimap, "button bag: and is back on the minimap after it")
  menuEntry("Zeta").kids[1].set()
  menuEntry("LateAddon").kids[1].set() -- out again, for the checks below
  ns.DB().bagKeep.LateAddonMinimapButton = nil
  Minimap._kids[#Minimap._kids], Minimap._kids[#Minimap._kids - 1] = nil, nil
  Minimap.GetChildren, Minimap.GetNumChildren = kids, nil
end
menuEntry("BugSack").kids[2].fn()
check(ns.DB().buttonOrder[1] == "LibDBIcon10_BugSack", "button bag: Move Earlier changes the order")
bb.db.buttonScale = 50; bb.OnOptionChanged(bb, "buttonScale"); check(tray._scale == 0.5, "button bag: Button Size scales the buttons")
bb.db.detached = true; bb.OnOptionChanged(bb, "detached")
check(bagButton._parent == UIParent and bagButton._point[2] == UIParent and bagButton._point[4] == bb.db.x, "button bag: detached, it sits where it was put")
check(EDITREG.ExtrasButtonBag and EDITREG.ExtrasButtonBag.frame == bagButton, "button bag: detached, it is placed in Edit Mode")
bb.db.detached, bb.db.buttonScale = false, 100; bb.OnOptionChanged(bb, "detached")
check(bagButton._parent == Minimap, "button bag: back on the minimap")
check(bagButton._parent == Minimap, "button bag: back on the minimap")
disable(bb); BUGSACK.showOnMouseover = true; enable(bb)
check(BUGSACK.showOnMouseover == false, "button bag: LibDBIcon's mouseover fade paused in the bag")
disable(bb); check(BUGSACK.showOnMouseover == true, "button bag: and back when given back")
BUGSACK.showOnMouseover = nil; MenuUtil = MENUUTIL_WAS; MENUUTIL_WAS = nil

