-- ns.MapPin: the game's own map pin (C_Map.SetUserWaypoint), tracked (C_SuperTrack), for any module.
-- Addons that draw an arrow or a compass show this same pin.
--
--   MapPin.Set(mapID, x, y, name)   x, y 0..1; whether a pin was set (none where the map takes none).
--                                   The pin is kept (below) until MapPin.Release or another Set.
--   MapPin.Release()                stops keeping the pin (it stays on the map as it is)
--   MapPin.Kept()                   the pin being kept: { mapID, x, y, name }, or nil
--
-- Where: a spot recorded on a building's or a floor's map (GetBestMapForUnit inside an inn or a city
-- level) is moved up to its zone's map, the way the world map shows it, so the pin doesn't go when
-- you step outside and the arrow has a route to it (on a map with no route the pin is never
-- followed).
--
-- Kept: other addons clear and untrack the game's one pin on their own (a clear-on-arrival at 10 yards of
-- it, a map route's at 15, quest focus taking the arrow). Our pin often stands
-- where the NPC was seen, not where it is now, so it went before the NPC's window was open. So:
--   * cleared, while the stop it marks is still wanted: put back once, a second later; cleared again,
--     it stays gone (you are there, and we never fight another addon in a loop);
--   * replaced by another pin (yours, or another addon's): that one stays, ours is let go;
--   * still there but no longer tracked, and nothing else is: tracked again (a quest you picked keeps
--     the arrow);
--   * after a loading screen: tracked again, or put back if the move dropped it.
-- Our own writes are told apart by a flag while we set the pin.
--
-- C_Map.CanSetUserWaypointOnMap, SetUserWaypoint, HasUserWaypoint, GetUserWaypoint, GetMapInfo,
-- GetWorldPosFromMapPos(uiMapID, vector2) -> continentID, vector2, GetMapPosFromWorldPos(continentID,
-- vector2, overrideUiMapID?) -> uiMapID, vector2, C_SuperTrack.SetSuperTrackedUserWaypoint,
-- IsSuperTrackingUserWaypoint, IsSuperTrackingAnything and the events USER_WAYPOINT_UPDATED and
-- SUPER_TRACKING_CHANGED are in Forever's generated docs (MapDocumentation,
-- SuperTrackManagerDocumentation); UiMapPoint and Enum.UIMapType are FrameXML / generated enums.
local _, ns = ...

local MapPin = {}
ns.MapPin = MapPin

local ZONE = 3          -- Enum.UIMapType.Zone: finer maps (Dungeon 4, Micro 5, Orphan 6) move up to it
local PUT_BACK = 1      -- seconds before a cleared pin is put back
local AFTER_LOAD = 2    -- seconds after a loading screen before the pin is looked at
local SAME = 0.0005     -- map units within which another pin counts as ours (rounding)

local kept         -- { mapID, x, y, name, putBack = times put back }
local writing = false

local function zoneType()
    return Enum and Enum.UIMapType and Enum.UIMapType.Zone or ZONE
end

-- Moves a spot on a map finer than a zone (a building, a city's floor) to the zone map holding it,
-- when the pin can go there. Returns mapID, x, y (unchanged when nothing better is found).
function MapPin.ZoneSpot(mapID, x, y)
    if not (C_Map and C_Map.GetMapInfo and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos
        and CreateVector2D) then
        return mapID, x, y
    end
    local info = C_Map.GetMapInfo(mapID)
    local target = mapID
    for _ = 1, 5 do
        if not info or type(info.mapType) ~= "number" or info.mapType <= zoneType() then break end
        target = info.parentMapID
        info = target and C_Map.GetMapInfo(target)
    end
    if target == mapID or type(target) ~= "number" or target == 0 then return mapID, x, y end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(target) then return mapID, x, y end
    local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if not (ok and continent and world) then return mapID, x, y end
    local ok2, onMap, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, world, target)
    if not (ok2 and onMap == target and pos and pos.x and pos.y) then return mapID, x, y end
    if pos.x < 0 or pos.x > 1 or pos.y < 0 or pos.y > 1 then return mapID, x, y end
    return target, pos.x, pos.y
end

local function track()
    if not (C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint) then return end
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    -- On Forever a pin is sometimes not tracked a moment later: asked
    -- again on the next frame if it didn't stick.
    local tracked = C_SuperTrack.IsSuperTrackingUserWaypoint
    if tracked and C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() == true and tracked() ~= true then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
        end)
    end
end

-- Sets the game's pin, without the keeping. Whether it was set.
local function place(mapID, x, y, name)
    writing = true
    local set = false
    if C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint
        and C_Map.CanSetUserWaypointOnMap(mapID) then
        local point
        if UiMapPoint and UiMapPoint.CreateFromCoordinates then
            point = UiMapPoint.CreateFromCoordinates(mapID, x, y)
        else
            point = { uiMapID = mapID, position = CreateVector2D(x, y) }
        end
        C_Map.SetUserWaypoint(point)
        track()
        set = true
    end
    writing = false
    return set
end

function MapPin.Set(mapID, x, y, name)
    if type(mapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number"
        or x < 0 or x > 1 or y < 0 or y > 1 then
        return false
    end
    mapID, x, y = MapPin.ZoneSpot(mapID, x, y)
    local set = place(mapID, x, y, name)
    kept = set and { mapID = mapID, x = x, y = y, name = name, putBack = 0 } or nil
    return set
end

function MapPin.Release()
    kept = nil
end

function MapPin.Kept()
    return kept
end

-- Whether the game's pin now is ours: same map, same spot.
local function isOurs()
    if not (kept and C_Map.GetUserWaypoint) then return false end
    local point = C_Map.GetUserWaypoint()
    local pos = point and point.position
    return point ~= nil and point.uiMapID == kept.mapID and pos ~= nil
        and math.abs(pos.x - kept.x) < SAME and math.abs(pos.y - kept.y) < SAME
end

local function hasPin()
    return C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() == true
end

local function after(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) else fn() end
end

-- The pin changed (USER_WAYPOINT_UPDATED), and not by us.
local function onPinChanged()
    if writing or not kept then return end
    if hasPin() then
        if not isOurs() then kept = nil end -- another pin took its place: that one wins
        return
    end
    if kept.putBack >= 1 then return end -- cleared twice: you're there; leave it
    local wanted = kept
    after(PUT_BACK, function()
        if kept ~= wanted or hasPin() then return end
        wanted.putBack = wanted.putBack + 1
        place(wanted.mapID, wanted.x, wanted.y, wanted.name)
    end)
end

-- Our pin is there but untracked, and nothing else (a quest you picked) has the arrow: track it.
local function retrack()
    if not (kept and hasPin() and isOurs() and C_SuperTrack) then return end
    if C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint() then return end
    if C_SuperTrack.IsSuperTrackingAnything and C_SuperTrack.IsSuperTrackingAnything() then return end
    writing = true
    track()
    writing = false
end

local function onLoaded()
    after(AFTER_LOAD, function()
        if not kept then return end
        if hasPin() then
            retrack()
        elseif kept.putBack < 1 then
            kept.putBack = kept.putBack + 1
            place(kept.mapID, kept.x, kept.y, kept.name)
        end
    end)
end

if CreateFrame then
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("USER_WAYPOINT_UPDATED")
    watcher:RegisterEvent("SUPER_TRACKING_CHANGED")
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:SetScript("OnEvent", function(_, event)
        if event == "USER_WAYPOINT_UPDATED" then
            onPinChanged()
        elseif event == "SUPER_TRACKING_CHANGED" then
            if not writing then after(0, retrack) end
        else
            onLoaded()
        end
    end)
    MapPin.watcher = watcher -- for the checks
end
