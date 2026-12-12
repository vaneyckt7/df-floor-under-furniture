-- A constructed floor can be placed on a tile that holds finished furniture (a chair, bed, table, statue, pillar,
-- door, window ...) or that belongs to a stockpile.
-- On from the moment the game starts, nothing to set up.  "disable floor-under-furniture" switches it off until the
-- game is closed, "enable floor-under-furniture" switches it on again.
-- The game marks such a tile "occupied by a building" and DFHack's building planner (the placement screen you get
-- when buildingplan is on) refuses every occupied tile.  Here that mark is ignored for a constructed FLOOR only: the
-- planner shows the tile as fine and plans the floor, the furniture keeps its mark while dwarves build under it, and
-- when the floor is done (the game clears the mark then) the furniture marks its tile again.
-- A stockpile tile leaves its stockpile while its floor is planned (dwarves would keep storing items on the building
-- site) and joins it again when the floor is built or cancelled.  The builder uses what lies there or puts it next door.
-- shortcut: if the player erases that part of the stockpile while the floor is planned, the tile still joins again when
-- the floor is done (the erase leaves no trace on a tile that is already out; seen in game).  Erase it once more.
-- Not covered: the game's own placement screen with buildingplan off.
-- The list of planned floors is kept in the save.  If one is finished in a session where this script is not running
-- (DFHack missing after a game update), its tile is put right the next time the fort is loaded with the script on.
-- To have it off in every session: the line "disable floor-under-furniture" in dfhack-config/init/dfhack.init.
--@module = true
--@enable = true

require('dfhack.buildings')     -- constructBuilding lives in this file; DFHack loads it only when something asks
local buildings = dfhack.buildings
-- DFHack's own two functions, kept on its table so that a reload of this file wraps them and not our wrappers
buildings._floor_under_furniture = buildings._floor_under_furniture or
    {checkFreeTiles = buildings.checkFreeTiles, constructBuilding = buildings.constructBuilding}
local orig = buildings._floor_under_furniture
-- ... and this script's state with them.  DFHack keeps one environment per script FILE, and a mod's file moves when a
-- world has the mod ticked (the game runs its own copy then): a second copy must find the same list and the same switch
local S = orig

local OCC, Construction, Floor = df.tile_building_occ, df.building_type.Construction, df.construction_type.Floor
local Stockpile, Door = df.building_type.Stockpile, df.building_type.Door
local COMPLETE = {[OCC.Passable] = true, [OCC.Obstacle] = true, [OCC.Impassable] = true, [OCC.Dynamic] = true}     -- marks of a finished building (Dynamic: a door)
-- shortcut: one-tile furniture only.  Floodgates, hatches, grates, bridges, wells, farm plots, machines and workshops
-- are left out: a wrong mark there can let water or dwarves through.  Add a type after testing it.
-- shortcut: DFHack names one building per tile.  Furniture on a stockpile tile is handled by whichever it names: as
-- furniture (the tile stays in the stockpile, stored items can block the site) or as a stockpile tile (refused if the
-- furniture blocks walking).  If that furniture is taken away while its floor is planned, the built floor's tile has no
-- stockpile mark until the stockpile is repainted.  Look both up ourselves if such tiles ever matter.
local FURNITURE = {}
for _, name in ipairs{'Chair', 'Bed', 'Table', 'Coffin', 'Statue', 'Armorstand', 'Weaponrack', 'Cabinet', 'Box', 'Support',
                      'Cage', 'Chain', 'Slab', 'NestBox', 'Hive', 'Bookcase', 'DisplayFurniture', 'OfferingPlace',
                      'TractionBench', 'Door', 'WindowGlass', 'WindowGem'} do
    FURNITURE[assert(df.building_type[name], name)] = true
end
-- a door or a window holds things back (a locked door, water behind glass), so its tile must not stand unmarked: while
-- a floor is planned under one, its tile is looked at every frame and the mark is back before the game's next tick
local BARRIER = {[df.building_type.Door] = true, [df.building_type.WindowGlass] = true, [df.building_type.WindowGem] = true}

-- S.pending, S.changed, S.timer (the running timeout), S.fast (a door or window is in the list), S.frame (counts the
-- every-frame sweeps), S.off (the player said "disable"), S.onInput (the planner's own click routine) and S.hook (ours,
-- in its place) outlive a second run
-- S.pending: 'x,y,z' -> {floor = the planned floor's id, furniture = the furniture's id or nil, stockpile = the id of the stockpile
-- the tile was taken out of or nil, pile = true for furniture on a stockpile tile, fast = true under a door or window, x, y, z}
local SAVED = 'floor-under-furniture'     -- pending, kept in the save: a tile's stockpile cannot be found again after a load
-- fortress mode only: an adventurer who visits the fort gets the fort's saved list with another map under it
local function active() return dfhack.isMapLoaded() and dfhack.world.isFortressMode() end
S.pending = S.pending or active() and dfhack.persistent.getSiteData(SAVED, {}) or {}

local function key(x, y, z) return x .. ',' .. y .. ',' .. z end

-- is the tile part of the stockpile?  With a value: make it so (0 = no, 1 = yes)
local function member(sp, x, y, value)
    local r = sp.room
    local dx, dy = x - r.x, y - r.y
    if not r.extents or dx < 0 or dy < 0 or dx >= r.width or dy >= r.height then return end     -- the player reshaped it
    if value then r.extents[dx + dy * r.width] = value end
    return r.extents[dx + dy * r.width] ~= 0
end

-- if a floor may be planned on the tile: its flags, the finished furniture on it (or nil), its stockpile (or nil)
local function site(pos)
    if S.pending[key(pos.x, pos.y, pos.z)] then return end     -- a floor is planned here already
    local _, occ = dfhack.maps.getTileFlags(pos)
    if not occ or not COMPLETE[occ.building] then return end
    local b = buildings.findAtTile(pos)
    if not b then return end
    if b:getType() == Stockpile then
        if occ.building == OCC.Passable and member(b, pos.x, pos.y) then return occ, nil, b end
    elseif FURNITURE[b:getType()] and b.x1 == b.x2 and b.y1 == b.y2 then
        return occ, b
    end
end

-- the furniture marks its tile again
local function remark(furn, p, occ)
    furn:updateOccupancy(p.x, p.y)
    -- a door locked by the player or shut by a lever: its own routine marks the tile "door" all the same,
    -- and with that mark dwarves walk through and the lock is gone (seen in game).  The lock is this mark.
    if furn:getType() == Door and furn.door_flags.forbidden then occ.building = OCC.Impassable end
    df.global.world.reindex_pathfinding = true     -- the mark alone is not enough: a statue's tile stays walkable until then
end

-- when a floor is built or cancelled the game has cleared the tile's mark: the tile joins its stockpile again and the
-- furniture marks it again.  quick: only the tiles under a door or window.  (Global so that it can be timed in the game.)
function settle(quick)
    local fast
    for k, p in pairs(S.pending) do
        if quick and not p.fast then goto next end
        local furn, sp = p.furniture and df.building.find(p.furniture), p.stockpile and df.building.find(p.stockpile)
        if not df.building.find(p.floor) then
            S.pending[k], S.changed = nil, true
            local des, occ = dfhack.maps.getTileFlags(p.x, p.y, p.z)
            -- any other mark: the floor was finished in a session without this script and the tile was built on since
            if occ.building == OCC.None then
                local back = sp and member(sp, p.x, p.y, 1)
                if back then sp:updateOccupancy(p.x, p.y) end
                if furn then remark(furn, p, occ) end
                -- the game's "stockpile" bit of the tile: DFHack clears it for every planned building
                if back or furn and p.pile then des.pile = true end
            end
        elseif p.furniture and not furn then     -- the furniture was taken away: the tile is the planned floor's alone
            S.pending[k], S.changed = nil, true
            local _, occ = dfhack.maps.getTileFlags(p.x, p.y, p.z)
            occ.building = OCC.Planned
        elseif p.fast then
            fast = true
            -- DFHack's fix/occupancy gives the tile the planned floor's mark, "walkable" (seen in game): not under a door or window
            local _, occ = dfhack.maps.getTileFlags(p.x, p.y, p.z)
            if occ.building == OCC.Passable then remark(furn, p, occ) end
        end
        ::next::
    end
    S.fast = fast
    if S.changed then dfhack.persistent.saveSiteData(SAVED, S.pending) end     -- once per sweep, not once per planned tile
    S.changed = false
end

local sweep
local function watch()
    if not S.timer and next(S.pending) then S.timer = dfhack.timeout(S.fast and 1 or 10, 'frames', sweep) end
end

-- every 10 frames while a floor is planned under furniture or on a stockpile.  Frames, not ticks: a floor can be
-- cancelled while the game is paused.  A frame timer outlives the world, hence the check.
-- With a door or window in the list: every frame for those tiles, and the whole list every 10th frame as before.
function sweep()
    S.timer = nil
    if not active() then S.pending = {} return end
    S.frame = ((S.frame or 0) + 1) % 10
    settle(S.fast and S.frame ~= 0)
    watch()
end

-- after a load, enable or disable
function rescan()
    if S.timer then dfhack.timeout_active(S.timer, nil) end
    S.timer = nil
    if not active() then S.pending = {} return end
    settle()     -- a floor that was finished in the last few frames, or while the script was not running
    watch()
end

-- A box starts with a click that the planner leaves to the game, and the game ignores that click on a tile that
-- holds a building.  So the box is started here, the way the game does it: the tile becomes the box's first corner.
-- shortcut: one of the game's buttons that lies over such a tile is not told from the map (DFHack has no test for it,
-- its planner places on such a click too): the click starts a box, a right click drops it.  Compare with the buttons'
-- places if it ever bites.
local function onInput(self, keys)
    if S.onInput(self, keys) then return true end
    local br, pos = df.global.buildreq, keys._MOUSE_L and not S.off and not self:is_minimized() and dfhack.gui.getMousePos()
    if not pos or br.selection_pos.x >= 0 or br.building_type ~= Construction or br.building_subtype ~= Floor or
        not site(pos) then return false end
    br.selection_pos.x, br.selection_pos.y, br.selection_pos.z = pos.x, pos.y, pos.z
    return true
end

-- ... in the place of the planner's own routine.  At game start this file may be read before the planner: so also at
-- every map load.  (The planner asks nothing about a tile before a box is started, so its question comes too late.)
local function hook()
    local M = package.loaded['plugins.buildingplan.planneroverlay']
    local P = M and M.PlannerOverlay
    if not P or P.onInput == onInput then return end
    if P.onInput ~= S.hook then S.onInput = P.onInput end     -- the planner's own, not ours from an earlier load
    S.hook, P.onInput = onInput, onInput
end

-- the planner's question "may a one-tile building go here?", while a constructed floor is selected.  Who asks is read
-- from the caller's file: the menu's mode is no use, the planner counts the materials for its "choose items" window with
-- the placement mode switched off, and other tools (dwarfvet) ask the same question and must get DFHack's answer.
local function checkFreeTiles(pos, size, ...)
    local free = orig.checkFreeTiles(pos, size, ...)
    if free then return free end     -- most tiles: DFHack's own answer and nothing more (the planner asks per tile, per frame)
    local br, caller = df.global.buildreq, debug.getinfo(2, 'S')
    local occ = select('#', ...) == 0 and size.x == 1 and size.y == 1 and br.building_type == Construction and
        br.building_subtype == Floor and caller and caller.source:find('planneroverlay%.lua$') and site(pos)
    if not occ then return free end
    local was = occ.building
    occ.building = OCC.None
    free = orig.checkFreeTiles(pos, size)     -- every other rule (the tile's shape, water, magma) still counts
    occ.building = was
    return free
end

local function constructBuilding(info)
    local pos = info.pos or (info.x and xyz2pos(info.x, info.y, info.z))
    local occ, furn, sp
    if pos and info.type == Construction and info.subtype == Floor then occ, furn, sp = site(pos) end
    if not occ then return orig.constructBuilding(info) end
    local was, pile = occ.building, furn and dfhack.maps.getTileFlags(pos).pile or nil
    occ.building = OCC.None
    local ok, floor, err = pcall(orig.constructBuilding, info)
    if ok and floor then
        if sp then member(sp, pos.x, pos.y, 0) end     -- else haulers refill the tile as fast as the builder clears it
        local fast = furn and BARRIER[furn:getType()]
        S.pending[key(pos.x, pos.y, pos.z)] = {floor = floor.id, furniture = furn and furn.id, stockpile = sp and sp.id,
                                             pile = pile, fast = fast, x = pos.x, y = pos.y, z = pos.z}
        if fast and not S.fast then     -- the 10-frame timer is too slow from here on
            if S.timer then dfhack.timeout_active(S.timer, nil) end
            S.timer, S.fast = nil, true
        end
        -- shortcut: the list reaches the save at the next sweep, so an autosave within 10 frames of planning misses the
        -- floor (after loading THAT save its tile stays out of the stockpile).  Saving here costs 0.14 s on a 100-tile
        -- drag (measured); if it ever bites, keep the list as text and append a line per tile (saveSiteDataString).
        S.changed = true
        watch()
    end
    -- furniture keeps its mark, a dwarf builds the floor all the same (tested in game); a stockpile tile is the floor's now
    if furn or not (ok and floor) then occ.building = was end
    if not ok then error(floor, 0) end
    return floor, err
end

function isEnabled() return buildings.constructBuilding ~= orig.constructBuilding end

dfhack.onStateChange['floor-under-furniture'] = function(sc)
    if sc == SC_MAP_UNLOADED then S.pending = {} rescan() end     -- the old list is another map's
    if sc == SC_MAP_LOADED then S.pending = dfhack.persistent.getSiteData(SAVED, {}) rescan() hook() end
end

-- On by default: at game start DFHack loads every script that has the module line above, also from the folder of an
-- installed mod (seen in game), and that load switches this on.  "disable" holds until the game is closed.
if dfhack_flags.enable then S.off = not dfhack_flags.enable_state end
if not dfhack_flags.module and not dfhack_flags.enable then
    print('floor-under-furniture is ' .. (isEnabled() and 'on' or 'off') .. '. Use: disable (or enable) floor-under-furniture')
    return
end
buildings.checkFreeTiles = S.off and orig.checkFreeTiles or checkFreeTiles
buildings.constructBuilding = S.off and orig.constructBuilding or constructBuilding
rescan()     -- also when switched off: floors that are planned already still get their tile put right
hook()
