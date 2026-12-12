-- lua tools/test.lua   (Lua 5.3 or later, no game needed): runs floor-under-furniture.lua against a small stand-in for DFHack and the game.
local OCC = {None = 0, Planned = 1, Passable = 2, Obstacle = 3, Well = 4, Floored = 5, Impassable = 6, Dynamic = 7}
local TYPES = {'Chair', 'Bed', 'Table', 'Coffin', 'Statue', 'Armorstand', 'Weaponrack', 'Cabinet', 'Box', 'Support', 'Cage', 'Chain', 'Slab',
               'NestBox', 'Hive', 'Bookcase', 'DisplayFurniture', 'OfferingPlace', 'TractionBench', 'Door', 'WindowGlass', 'WindowGem', 'Floodgate', 'Workshop', 'Construction', 'Trap', 'Stockpile'}
local building_type = {}
for i, n in ipairs(TYPES) do building_type[n] = i end

local tiles, world, next_id, timers, calls = {}, {}, 1, {}, {check = 0, construct = 0, flags = 0, saved = 0}
local every     -- the wait of the newest timeout, in frames
local save_file = {}     -- what DFHack keeps for the save, as text like the real one
local function occ(x, y) local k = x .. ',' .. y; tiles[k] = tiles[k] or {building = OCC.None}; return tiles[k] end
local piles, fortress = {}, true
local function des(x, y) local k = x .. ',' .. y; piles[k] = piles[k] or {pile = false}; return piles[k] end     -- the game's "stockpile" bit
local function building(kind, x, y, stage, mark, x2, y2)     -- stage 1 = finished
    local b = {id = next_id, kind = kind, x1 = x, y1 = y, x2 = x2 or x, y2 = y2 or y, z = 0, stage = stage, mark = mark, type = kind == 'Construction' and 'Floor' or nil,
               getType = function(self) return building_type[self.kind] end, updateOccupancy = function(self, tx, ty) occ(tx, ty).building = self.mark end}
    next_id = next_id + 1
    world[#world + 1] = b
    if mark then for tx = x, b.x2 do for ty = y, b.y2 do occ(tx, ty).building = stage == 1 and mark or OCC.Planned end end end
    return b
end
local function stockpile(x, y, x2, y2)     -- like the game's: a box and a map of the tiles in it, counted from 0
    local b = building('Stockpile', x, y, 1, OCC.Passable, x2, y2)
    b.room = {x = x, y = y, width = x2 - x + 1, height = y2 - y + 1, extents = {}}
    for i = 0, b.room.width * b.room.height - 1 do b.room.extents[i] = 1 end
    for tx = x, x2 do for ty = y, y2 do des(tx, ty).pile = true end end
    b.has = function(self, tx, ty) return self.room.extents[tx - self.room.x + (ty - self.room.y) * self.room.width] == 1 end
    b.updateOccupancy = function(self, tx, ty) if self:has(tx, ty) then occ(tx, ty).building = OCC.Passable end end
    return b
end
local function remove(b) for i, o in ipairs(world) do if o == b then table.remove(world, i) end end end
local function finish(floor) remove(floor); occ(floor.x1, floor.y1).building = OCC.None end     -- what the game does when a floor is done

local ui = {type = building_type.Construction, subtype = 'Floor'}     -- what the build menu has selected
df = {tile_building_occ = OCC, building_type = building_type, construction_type = {Floor = 'Floor', Wall = 'Wall'},
      building = {find = function(id) for _, b in ipairs(world) do if b.id == id then return b end end end},
      global = {world = {buildings = {all = world}, reindex_pathfinding = false},
                buildreq = setmetatable({selection_pos = {x = -30000, y = -30000, z = -30000}}, {__index = function(_, k) return ({building_type = ui.type, building_subtype = ui.subtype})[k] end})}}
SC_MAP_LOADED, SC_MAP_UNLOADED = 1, 2
function xyz2pos(x, y, z) return {x = x, y = y, z = z} end
local fail_construct, oldest
local loaded = true
local function text(v)     -- a table as Lua text: what is kept is a copy, never the script's own table
    if type(v) ~= 'table' then return type(v) == 'string' and ('%q'):format(v) or tostring(v) end
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = '[' .. text(k) .. ']=' .. text(x) end
    return '{' .. table.concat(parts, ',') .. '}'
end
local mouse, took, small, own_calls     -- the mouse's tile; the planner took the click itself; its window is folded away
local function planner_class()
    local c
    c = {onInput = function() assert(not c.gone, 'a planner that DFHack dropped is called'); own_calls = own_calls + 1; return took end,
         is_minimized = function() return small end}
    return c
end
local planner = {PlannerOverlay = planner_class()}     -- DFHack's planner file; not read yet when the game starts
dfhack = {gui = {getMousePos = function() return mouse end}, onStateChange = {}, isMapLoaded = function() return loaded end, world = {isFortressMode = function() return fortress end},
          persistent = {saveSiteData = function(k, v) calls.saved = calls.saved + 1; save_file[k] = text(v) end,
                        getSiteData = function(k, default) if save_file[k] then return load('return ' .. save_file[k])() end return default end},
          maps = {getTileFlags = function(a, y) calls.flags = calls.flags + 1; if type(a) == 'table' then a, y = a.x, a.y end return des(a, y), occ(a, y) end},
          timeout = function(n, mode, fn) assert((n == 10 or n == 1) and mode == 'frames'); every = n; timers[#timers + 1] = fn; return #timers end,
          timeout_active = function(...) assert(select('#', ...) == 2 and select(2, ...) == nil, 'the real one only cancels with a second argument'); timers[(...)] = false end,
          buildings = {
              -- like DFHack: nothing without a mark, else the newest building on the tile; after a load (its cache is empty) the oldest
              findAtTile = function(pos)
                  if occ(pos.x, pos.y).building == OCC.None then return end
                  local found
                  for _, b in ipairs(world) do if b.x1 <= pos.x and pos.x <= b.x2 and b.y1 <= pos.y and pos.y <= b.y2 and (not b.has or b:has(pos.x, pos.y)) and not (oldest and found) then found = b end end
                  return found
              end,
              checkFreeTiles = function(pos) calls.check = calls.check + 1; return occ(pos.x, pos.y).building == OCC.None end,
              constructBuilding = function(info)
                  calls.construct = calls.construct + 1
                  if fail_construct then error('boom') end
                  local pos = info.pos or info
                  if occ(pos.x, pos.y).building ~= OCC.None then return nil, 'cannot place at this position' end
                  des(pos.x, pos.y).pile = false     -- like DFHack: every building that is not a stockpile clears the bit
                  return building('Construction', pos.x, pos.y, 0, OCC.Planned)
              end}}
package.preload['dfhack.buildings'] = function() return dfhack.buildings end
local path = (arg[0]:match('^(.*)/') or '.') .. '/../game/floor-under-furniture.lua'
local env = setmetatable({}, {__index = _G})
local function run(flags) dfhack_flags = flags; assert(loadfile(path, 't', env))() end
local function tick()     -- the pending timeouts fire: 10 frames pass, or 1 with a door or window in the list
    local due = timers; timers = {}
    for _, fn in ipairs(due) do if fn then fn() end end
end
local function running() local n = 0; for _, fn in ipairs(timers) do if fn then n = n + 1 end end return n end
local B = dfhack.buildings
local ONE = {x = 1, y = 1}
-- the planner asks from its own file; the script tells it from other callers by that file's name
local ask = assert(load('local B = ...; return function(x, y, size, ...) local free = B.checkFreeTiles({x = x, y = y or 0, z = 0}, size or {x = 1, y = 1}, ...); return free end',
                        '@hack/lua/plugins/buildingplan/planneroverlay.lua'))(B)
local function floor(x, y, subtype, type_) return B.constructBuilding{pos = xyz2pos(x, y, 0), type = type_ or building_type.Construction, subtype = subtype or 'Floor'} end

local chair = building('Chair', 1, 0, 1, OCC.Passable)
local statue = building('Statue', 2, 0, 1, OCC.Impassable)
building('Floodgate', 3, 0, 1, OCC.Dynamic)
building('Chair', 4, 0, 0, OCC.Passable)                -- a chair that is only planned
building('Workshop', 5, 0, 1, OCC.Passable, 7)          -- three tiles wide
occ(8, 0).building = OCC.Passable                        -- a mark with no building under it
local cage = building('Cage', 9, 0, 1, OCC.Passable)
building('Workshop', 10, 0, 1, OCC.Passable)            -- one tile, finished, but no furniture
building('Table', 11, 0, 1, OCC.Passable, 12)           -- furniture by name, but two tiles wide
local pillar = building('Support', 13, 0, 1, OCC.Obstacle)     -- a pillar that blocks walking
building('Table', 14, 0, 1, OCC.Passable, 14, 1)        -- furniture by name, but two tiles tall
local bed = building('Bed', 15, 0, 1, OCC.Passable)
local door = building('Door', 16, 0, 1, OCC.Dynamic)     -- like the game's: its own routine marks the tile "door", locked or not
door.door_flags = {forbidden = false}
local glass = building('WindowGlass', 17, 0, 1, OCC.Impassable)
building('WindowGem', 18, 0, 1, OCC.Impassable)
local pile = stockpile(30, 0, 32, 1)                     -- 3 x 2 tiles

-- DFHack loads the file at game start (as a module): on, with no command from the player
run{module = true}
assert(not B._floor_under_furniture.hook, 'the planner is not there yet: nothing to hook, no error')
package.loaded['plugins.buildingplan.planneroverlay'] = planner
dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)     -- the fort is loaded: the planner is there now
assert(planner.PlannerOverlay.onInput == B._floor_under_furniture.hook, 'hooked at map load')
assert(env.isEnabled() and ask(1))
local state = B._floor_under_furniture     -- the script keeps its list and its switch there, for every copy of its file
local function bare(e)     -- the bare command, in environment e: what it prints
    local say, text, keep = print, nil, env
    print = function(t) text = t end; env = e or env; run{}; print, env = say, keep
    return text
end
-- "disable": DFHack's own answers, and it holds when the file is loaded again or the bare command is run
run{enable = true, enable_state = false}
assert(not env.isEnabled() and not ask(1) and not floor(1, 0))
run{module = true}
assert(not env.isEnabled())
assert(bare():find('is off', 1, true) and not env.isEnabled())
-- a second copy of the file (DFHack loads the mod's file from another folder once a world has the mod ticked): still off
local copy = setmetatable({}, {__index = _G})
do local keep = env; env = copy; run{module = true}; env = keep end
assert(not copy.isEnabled() and not env.isEnabled() and not ask(1))
run{enable = true, enable_state = true}
assert(env.isEnabled())
-- ... and so does "enable": the bare command leaves it on
assert(bare():find('is on', 1, true) and env.isEnabled())

-- the planner's question: yes under furniture, and the mark is untouched by asking
assert(ask(0), 'empty floor')
assert(ask(1) and occ(1, 0).building == OCC.Passable, 'under a chair')
assert(ask(2) and occ(2, 0).building == OCC.Impassable, 'under a statue')
assert(ask(13) and occ(13, 0).building == OCC.Obstacle, 'under a pillar that blocks walking')
for _, x in ipairs{3, 4, 5, 6, 7, 8, 10, 11, 12, 14} do assert(not ask(x), 'floodgate, planned chair, workshop, bare mark, wide and tall table: no, tile ' .. x) end
assert(not ask(14, 1), 'the tall table\'s lower tile: no')
assert(ask(16) and occ(16, 0).building == OCC.Dynamic and ask(17) and ask(18) and occ(18, 0).building == OCC.Impassable, 'under a door, a glass window, a gem window')
ui.subtype = 'Wall'; assert(not ask(1), 'a wall is selected: no')
ui.subtype, ui.type = 'Floor', building_type.Trap; assert(not ask(1), 'a trap whose subtype has the floor\'s number: no')
ui.type = building_type.Construction
assert(not B.checkFreeTiles(xyz2pos(1, 0, 0), ONE), 'another tool asks (not the planner): DFHack\'s answer')
assert(not ask(1, 0, ONE, nil, false), 'a caller with more arguments gets DFHack\'s answer')
assert(not ask(1, 0, {x = 2, y = 1}), 'a bigger building: no')

-- the first click of a box: the game ignores it on a tile with a building, so the box is started for it
local sel = df.global.buildreq.selection_pos
local function click(x, key)     -- a click on tile x: was it taken, and where does the box start now
    local P = package.loaded['plugins.buildingplan.planneroverlay'].PlannerOverlay
    mouse, own_calls, sel.x, sel.y, sel.z = x and xyz2pos(x, 0, 5), 0, -30000, -30000, -30000
    local taken = P.onInput(P, {[key or '_MOUSE_L'] = true})
    assert(own_calls == 1, 'the planner\'s own routine runs once, first')
    return taken, sel.x
end
assert(select(2, click(1)) == 1 and sel.y == 0 and sel.z == 5 and click(1), 'on a chair, with no question from the planner before: taken, the box starts there')
assert(select(2, click(30)) == 30, 'on a stockpile tile')
assert(not click(0) and sel.x < 0 and not click(3) and sel.x < 0 and not click(nil), 'bare floor, a floodgate, off the map: the game\'s')
assert(not click(1, 'SELECT') and sel.x < 0, 'another key')
took = true; assert(click(1) and sel.x < 0, 'the planner took the click itself (its own window)'); took = nil
small = true; assert(not click(1), 'the planner is folded away'); small = nil
ui.subtype = 'Wall'; assert(not click(1), 'a wall is selected'); ui.subtype = 'Floor'
ui.type = building_type.Trap; assert(not click(1), 'a trap'); ui.type = building_type.Construction
do
    local P = package.loaded['plugins.buildingplan.planneroverlay'].PlannerOverlay
    mouse, own_calls, sel.x = xyz2pos(1, 0, 0), 0, 7
    assert(not P.onInput(P, {_MOUSE_L = true}) and sel.x == 7, 'a box is being drawn already: the second click is the planner\'s')
end
-- this file is loaded again: the new routine stands in for the old one, the planner's own is still called once
do local before = state.hook; run{module = true}; assert(state.hook ~= before and planner.PlannerOverlay.onInput == state.hook and click(1)) end
-- DFHack loads its planner again: the new one is hooked at the next map load, with its own routine under it
package.loaded['plugins.buildingplan.planneroverlay'].PlannerOverlay.gone = true
package.loaded['plugins.buildingplan.planneroverlay'].PlannerOverlay = planner_class()
assert(not click(1)); dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED); assert(click(1))
-- "disable": the click is the game's again
run{enable = true, enable_state = false}; assert(not click(1)); run{enable = true, enable_state = true}; assert(click(1))

-- planning: only a floor, only under furniture; the furniture keeps its mark
assert(not floor(1, 0, 'Wall') and not floor(3, 0) and not floor(5, 0) and not floor(8, 0))
assert(not floor(1, 0, 'Floor', building_type.Trap), 'a trap whose subtype has the floor\'s number: no')
local f1 = assert(floor(1, 0))
assert(occ(1, 0).building == OCC.Passable and state.pending['1,0,0'].floor == f1.id and running() == 1)
assert(not ask(1) and not floor(1, 0), 'not a second floor on the same tile')
oldest = true
assert(not ask(1) and not floor(1, 0), 'nor after a load, when DFHack answers with the furniture and not the planned floor')
oldest = false
local f2 = assert(floor(2, 0))
assert(occ(2, 0).building == OCC.Impassable and running() == 1, 'one timer for all')
assert(floor(0, 0) and state.pending['0,0,0'] == nil, 'a floor on empty ground is DFHack\'s own business')
local f15 = assert(B.constructBuilding{x = 15, y = 0, z = 0, type = building_type.Construction, subtype = 'Floor'}, 'the position as x, y, z')
assert(state.pending['15,0,0'].furniture == bed.id)

-- the floor is built: the game clears the mark, the furniture marks its tile again
tick(); assert(occ(1, 0).building == OCC.Passable and running() == 1 and not df.global.world.reindex_pathfinding, 'nothing happens while the floor is planned')
finish(f1); tick()
assert(occ(1, 0).building == OCC.Passable and state.pending['1,0,0'] == nil and running() == 1 and not des(1, 0).pile)
assert(df.global.world.reindex_pathfinding, 'and the path map is rebuilt: a statue\'s tile is walkable until then')
finish(f15); tick()
-- the furniture is taken away first: the tile is the planned floor's
remove(statue); occ(2, 0).building = OCC.None; tick()
assert(occ(2, 0).building == OCC.Planned and next(state.pending) == nil and running() == 0, 'no timer when nothing is planned')

-- a door or a window: its tile is looked at every frame, so that it never stands unmarked while the game runs
local fc, fd = assert(floor(1, 0)), nil
assert(every == 10 and running() == 1 and not state.pending['1,0,0'].fast, 'a chair alone: every 10 frames')
fd = assert(floor(16, 0))
assert(every == 1 and running() == 1 and state.pending['16,0,0'].fast and occ(16, 0).building == OCC.Dynamic, 'a door joins: the slow timer is replaced')
local fw = assert(floor(17, 0)); assert(running() == 1 and state.pending['17,0,0'].fast)
state.frame = 0
finish(fd); finish(fc); tick()
assert(occ(16, 0).building == OCC.Dynamic and state.pending['16,0,0'] == nil and every == 1, 'the door is marked again one frame later')
assert(occ(1, 0).building == OCC.None and state.pending['1,0,0'], 'the chair is not looked at every frame')
for _ = 2, 9 do tick() end
assert(occ(1, 0).building == OCC.None and running() == 1)
tick(); assert(occ(1, 0).building == OCC.Passable and state.pending['1,0,0'] == nil, '... but every 10th, as before')
-- a load with a window's floor still planned: every frame again
tick(); dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
assert(state.pending['17,0,0'].fast and every == 1 and running() == 1)
-- the window is taken away: nothing fast is left
remove(glass); occ(17, 0).building = OCC.None; tick()
assert(occ(17, 0).building == OCC.Planned and next(state.pending) == nil and running() == 0)
finish(fw)
local fe = assert(floor(18, 0)); assert(every == 1, 'a gem window too'); finish(fe); tick()
assert(occ(18, 0).building == OCC.Impassable and running() == 0)
local fb = assert(floor(15, 0)); assert(every == 10, 'and the next chair or bed gets the slow timer again'); finish(fb); tick()
-- a locked door: the game's lock is the flag plus the mark "blocked", and that mark must come back, not the door's own
door.door_flags.forbidden = true; occ(16, 0).building = OCC.Impassable
local fl = assert(floor(16, 0)); assert(occ(16, 0).building == OCC.Impassable, 'locked while the floor is planned')
finish(fl); tick()
assert(occ(16, 0).building == OCC.Impassable and next(state.pending) == nil, 'a locked door stays locked when its floor is built')
-- the lock is read when the floor is done, not when it is planned: locked then unlocked, and the other way round
fl = assert(floor(16, 0)); door.door_flags.forbidden = false; occ(16, 0).building = OCC.Dynamic
finish(fl); tick(); assert(occ(16, 0).building == OCC.Dynamic, 'unlocked while the floor was planned: an unlocked door')
fl = assert(floor(16, 0)); door.door_flags.forbidden = true; occ(16, 0).building = OCC.Impassable
finish(fl); tick(); assert(occ(16, 0).building == OCC.Impassable, 'locked while the floor was planned: a locked door')
-- DFHack's fix/occupancy marks a tile with a planned floor "walkable": a door or window gets its own mark back a frame later
fl = assert(floor(16, 0)); fw = assert(floor(18, 0)); fc = assert(floor(1, 0)); state.frame = 0
occ(16, 0).building, occ(18, 0).building, occ(1, 0).building = OCC.Passable, OCC.Passable, OCC.Obstacle
df.global.world.reindex_pathfinding = false; tick()
assert(occ(16, 0).building == OCC.Impassable and occ(18, 0).building == OCC.Impassable and df.global.world.reindex_pathfinding, 'door and window marked again')
assert(occ(1, 0).building == OCC.Obstacle and state.pending['16,0,0'] and state.pending['18,0,0'], 'a chair is left alone, the floors stay planned')
door.door_flags.forbidden = false; occ(16, 0).building = OCC.Passable; tick()
assert(occ(16, 0).building == OCC.Dynamic, 'an unlocked door: the door mark')
df.global.world.reindex_pathfinding = false; tick(); assert(not df.global.world.reindex_pathfinding, 'nothing is done while the marks are right')
finish(fl); finish(fw); finish(fc); for _ = 1, 10 do tick() end
assert(next(state.pending) == nil and running() == 0)

-- DFHack's function fails: the mark is back and the error is passed on
fail_construct = true
local ok, err = pcall(floor, 9, 0)
assert(not ok and tostring(err):find('boom') and occ(9, 0).building == OCC.Passable and state.pending['9,0,0'] == nil)
fail_construct = false

-- a load: the old map's list is dropped untouched, the list that was kept in the save is back
local f9 = assert(floor(9, 0))
tick(); assert(running() == 1 and save_file['floor-under-furniture']:find('9,0,0', 1, true), 'the list is kept in the save within 10 frames')
state.pending = {['20,0,0'] = {floor = 9001, furniture = chair.id, x = 20, y = 0, z = 0}}     -- left over from another map
dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
assert(occ(20, 0).building == OCC.None and state.pending['20,0,0'] == nil, 'another map\'s list marks nothing here')
assert(state.pending['9,0,0'].floor == f9.id and state.pending['9,0,0'].furniture == cage.id and state.pending['0,0,0'] == nil and running() == 1)
-- switching on twice wraps DFHack's functions once
run{enable = true, enable_state = true}
assert(running() == 1, 'the old timer is stopped')
calls.check = 0; ask(1); assert(calls.check == 2, 'wrapped once: DFHack is asked, and once more with the mark hidden')
calls.check, calls.flags = 0, 0; assert(ask(40) and calls.check == 1 and calls.flags == 0, 'a free tile costs DFHack\'s own answer and nothing more')
-- a floor is finished and the script is switched off (or on again) in the same moment: the furniture is marked at once
finish(f9)
run{enable = true, enable_state = false}
assert(not env.isEnabled() and not ask(1))
assert(occ(9, 0).building == OCC.Passable and next(state.pending) == nil and running() == 0)
-- off, with a floor still planned: it still gets its furniture's mark back later
run{enable = true, enable_state = true}
local f13 = assert(floor(13, 0))
run{enable = true, enable_state = false}
finish(f13); tick()
assert(occ(13, 0).building == OCC.Obstacle and running() == 0)
-- a stockpile tile: yes for a floor; the tile leaves its stockpile while the floor is planned and joins it again after
run{enable = true, enable_state = true}
assert(ask(30) and occ(30, 0).building == OCC.Passable and pile:has(30, 0), 'asking changes nothing')
ui.subtype = 'Wall'; assert(not ask(30) and not floor(30, 0, 'Wall'), 'a wall on a stockpile: no'); ui.subtype = 'Floor'
fail_construct = true
assert(not pcall(floor, 30, 0) and pile:has(30, 0) and occ(30, 0).building == OCC.Passable, 'DFHack fails: the tile stays in its stockpile')
fail_construct = false
calls.saved = 0
local s1, s2 = assert(floor(30, 0)), assert(floor(31, 1))
assert(not pile:has(30, 0) and not pile:has(31, 1) and pile:has(31, 0) and occ(30, 0).building == OCC.Planned and not des(30, 0).pile, 'out of the stockpile, the mark is the planned floor\'s')
assert(state.pending['30,0,0'].stockpile == pile.id and state.pending['30,0,0'].furniture == nil and not ask(30) and not floor(30, 0))
tick(); assert(calls.saved == 1 and not pile:has(30, 0), 'kept in the save once for both tiles; nothing else happens while the floors are planned')
finish(s1); tick()
assert(pile:has(30, 0) and occ(30, 0).building == OCC.Passable and des(30, 0).pile and not pile:has(31, 1) and not des(31, 1).pile and state.pending['30,0,0'] == nil, 'built: back in the stockpile, the other tile not yet')
-- save, another map, load: the tile still finds its stockpile, also when its floor was finished while the script was not running
dfhack.onStateChange['floor-under-furniture'](SC_MAP_UNLOADED)
assert(next(state.pending) == nil and not pile:has(31, 1))
finish(s2)
dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
assert(pile:has(31, 1) and occ(31, 1).building == OCC.Passable and des(31, 1).pile and next(state.pending) == nil and running() == 0, 'after a load')
assert(load('return ' .. save_file['floor-under-furniture'])()['31,1,0'] == nil, 'and the save\'s list is empty again')
-- the player reshapes or removes the stockpile while a floor is planned: nothing is written outside its tile map
local s3, s4 = assert(floor(32, 0)), assert(floor(32, 1))
pile.room.x, pile.room.width, pile.room.height, pile.room.extents = 30, 2, 2, {[0] = 1, 1, 1, 1}
finish(s3); tick()
assert(pile.room.extents[4] == nil and pile.room.extents[2] == 1 and occ(32, 0).building == OCC.None and not des(32, 0).pile, 'the tile is right of the stockpile now: left alone')
pile.room.width, pile.room.height, pile.room.extents = 3, 1, {[0] = 1, 1, 1}
finish(s4); tick()
assert(pile.room.extents[5] == nil and occ(32, 1).building == OCC.None, 'the tile is below the stockpile now: left alone')
local s5 = assert(floor(30, 0))
remove(pile); finish(s5); tick()
assert(occ(30, 0).building == OCC.None and next(state.pending) == nil and running() == 0, 'the stockpile is gone: left alone')
pile = stockpile(30, 0, 32, 1)
-- a stockpile whose tile carries another mark (furniture that blocks walking stands on it): no
occ(31, 0).building = OCC.Obstacle; assert(not ask(31) and not floor(31, 0)); occ(31, 0).building = OCC.Passable
-- furniture on a stockpile tile (handled as furniture, the tile stays in): the tile gets the game's stockpile bit back
local seat = building('Chair', 32, 1, 1, OCC.Passable)
local s6 = assert(floor(32, 1))
assert(state.pending['32,1,0'].furniture == seat.id and pile:has(32, 1) and not des(32, 1).pile)
finish(s6); tick()
assert(des(32, 1).pile and occ(32, 1).building == OCC.Passable)
remove(seat)
-- floors are finished in a session without the script and the player builds doors on the tiles: left alone at the next load
local s7, f1c = assert(floor(30, 1)), assert(floor(1, 0))
tick(); dfhack.onStateChange['floor-under-furniture'](SC_MAP_UNLOADED)
finish(s7); finish(f1c); occ(30, 1).building, occ(1, 0).building, df.global.world.reindex_pathfinding = OCC.Dynamic, OCC.Dynamic, false
dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
assert(not pile:has(30, 1) and not des(30, 1).pile and occ(30, 1).building == OCC.Dynamic and occ(1, 0).building == OCC.Dynamic)
assert(next(state.pending) == nil and not df.global.world.reindex_pathfinding)
occ(30, 1).building, occ(1, 0).building = OCC.None, OCC.Passable
-- an adventurer visits the fort (the same site, another map): the fort's list is not used and not lost
local s8 = assert(floor(31, 1)); tick()
fortress = false; tick()
assert(next(state.pending) == nil and running() == 0 and not pile:has(31, 1) and save_file['floor-under-furniture']:find('31,1,0', 1, true), 'the timer finds an adventurer')
fortress = true; dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
assert(state.pending['31,1,0'].floor == s8.id and running() == 1)
fortress = false; dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
assert(next(state.pending) == nil and running() == 0 and save_file['floor-under-furniture']:find('31,1,0', 1, true), 'so does a load')
fortress = true; dfhack.onStateChange['floor-under-furniture'](SC_MAP_LOADED)
finish(s8); tick()
assert(pile:has(31, 1) and des(31, 1).pile and next(state.pending) == nil)
-- the world is unloaded with a floor still planned: the list is dropped, no tile is touched, the timer stops
run{enable = true, enable_state = true}
local f1b = assert(floor(1, 0))
loaded = false; finish(f1b); tick()
assert(next(state.pending) == nil and running() == 0 and occ(1, 0).building == OCC.None)
-- the script is started for the first time with the fort already loaded: the list in the save counts
loaded = true
pile.room.extents[1], occ(31, 0).building = 0, OCC.None
save_file['floor-under-furniture'] = text{['31,0,0'] = {floor = 9999, stockpile = pile.id, x = 31, y = 0, z = 0}}
env, state.pending = setmetatable({}, {__index = _G}), nil     -- a new game session: no list yet
run{enable = true, enable_state = true}
assert(pile:has(31, 0) and occ(31, 0).building == OCC.Passable and next(state.pending) == nil)
-- ... but not when an adventurer is there
pile.room.extents[1], occ(31, 0).building, fortress = 0, OCC.None, false
save_file['floor-under-furniture'] = text{['31,0,0'] = {floor = 9999, stockpile = pile.id, x = 31, y = 0, z = 0}}
env, state.pending = setmetatable({}, {__index = _G}), nil
bare()     -- the bare command: no rescan hides a wrong first read
assert(next(state.pending) == nil and not pile:has(31, 0))
run{module = true}
assert(next(state.pending) == nil and not pile:has(31, 0))
print('ok')
