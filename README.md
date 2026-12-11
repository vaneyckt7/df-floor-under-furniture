# Floors Under Furniture for Dwarf Fortress (DFHack)

A DFHack tool. With it, a **constructed floor** can be placed on a tile that holds finished furniture (a chair,
bed, table, statue, cabinet ...) or that belongs to a stockpile. Without it, the build menu refuses those tiles,
so paving a finished room means taking it apart first.

It adds no menu and no command to learn: Build > Constructions > Floor accepts more tiles than before.

Unlike a drawing-only overlay, this writes to the fort: it takes a stockpile tile out of its stockpile while a
floor is planned there and puts it back afterwards, and it restores the "occupied" mark of furniture when the
floor under it is done. The list of planned floors is saved with the game.

## Install

Needs Dwarf Fortress 53.17 (Steam) with DFHack 53.17-r1; other versions are untested. DFHack's building planner
(`buildingplan`, on by default) must be on.

**As a mod:** `python tools/build_mod.py` assembles `dist/floor_under_furniture/` with `info.txt`, `preview.png`
and `scripts_modinstalled/` holding the script. Copy that folder into the game's user `mods/` folder (on Windows
`%APPDATA%\Bay 12 Games\Dwarf Fortress\mods\`). DFHack adds `scripts_modinstalled/` of every installed mod to
its script path and loads the script when the game starts, so it works in existing forts and does not have to be
added to a world. To publish, run `python tools/upload_workshop.py <libsteam_api library>` (it rebuilds the folder
first; a new item is private unless told otherwise, and a later upload leaves the item's visibility as it is; see
the top of that file); `steam/workshop_description.txt` is the Workshop text. The gallery pictures are not part
of that upload: run it again with `dist/floor_under_furniture images` to send them.

Two things to know when updating: raise `NUMERIC_VERSION` in `steam/info.txt` with every change to the script (a
world that has the mod ticked runs the game's own copy of it, and DFHack picks between copies by that number), and
a copy of the script in `dfhack-config/scripts/` always wins over the mod's.

**By hand:** copy `game/floor-under-furniture.lua` into `<Dwarf Fortress>/dfhack-config/scripts/`. It is one file.

## Use

Build > Constructions > Floor, then drag the box as usual. Tiles with furniture or a stockpile on them are shown
as fine and get a floor. The furniture stays and keeps working while dwarves build under it.

- It is on from the moment the game starts.
- `disable floor-under-furniture` switches it off until the game is closed; `enable floor-under-furniture`
  switches it on again. For off in every session, put the disable line in `dfhack-config/init/dfhack.init`.
- `floor-under-furniture` alone says whether it is on.

## How it works

- **The planner asks, the tool answers.** DFHack's building planner asks `dfhack.buildings.checkFreeTiles` for
  every tile under the box and refuses a tile the game marks "occupied by a building". The tool wraps that
  function: for a constructed floor, asked by the planner, a tile with finished one-tile furniture or a stockpile
  on it counts as free. Every other question gets DFHack's own answer.
- **Furniture.** The furniture keeps its mark while the floor is built. When a floor is finished the game clears
  the tile's mark; the tool then sets the furniture's mark again.
- **Stockpiles.** A stockpile tile leaves its stockpile when its floor is planned (dwarves would keep storing
  items on the building site) and joins it again when the floor is built or cancelled.
- **The sweep.** While floors are planned, the tool looks at them once every 10 frames (55 microseconds with 25
  floors planned, measured). With none planned, no timer runs.
- **The save.** The list of planned floors is kept in the fort's save. If a floor is finished in a session
  without the tool, its tile is put right the next time the fort is loaded with the tool on.
- **On by default.** At game start DFHack loads every script of an installed mod that has the line
  `--@module = true`. That load installs the wrappers. The list of planned floors and the on/off switch are kept on DFHack's
  `dfhack.buildings` table, not in the script: DFHack can load the mod's file from a second folder (when a world has
  the mod ticked), and that copy must find the same state.

## Limits

- Only through DFHack's building planner. With `buildingplan` off, the game's own placement screen still refuses.
- One-tile furniture only: chair, bed, table, coffin, statue, armor stand, weapon rack, cabinet, chest, support,
  cage, chain, slab, nest box, hive, bookcase, display furniture, altar, traction bench. Doors, floodgates,
  hatches, grates, windows, bridges, wells, farm plots, machines and workshops are left alone.
- If the player erases part of a stockpile while a floor is planned on it, the tile joins the stockpile again
  when the floor is done. Erase it once more.
- A floor planned within 10 frames of an autosave is not in that save's list.
- While the box is over many stockpile or furniture tiles, each of them costs about 15 microseconds per frame
  (measured: a plain tile 2.7, a chair 16.7, a stockpile tile 18.4).
- Not tried: removing a built floor from under furniture, a save made in a session without DFHack, other
  versions.

## Files

- `game/floor-under-furniture.lua` - the tool.
- `steam/` - `info.txt`, `preview.png`, the Workshop text and `gallery/` with three pictures for the Workshop
  page (each under 1 MB, the upload limit): the floor box over furniture and stockpiles, floors built under
  furniture, and the whole screen with the planner. In the first and third the box was held in place through the
  planner's own state, since the pictures were taken with the game in the background; the green and red marks
  are the planner's real answers.
- `tools/` - `build_mod.py`, `upload_workshop.py` and two tests: `lua tools/test.lua` runs the tool against a
  stub of DFHack and the game, `python tools/test_upload.py` runs the upload script against a fake Steam
  (nothing is sent).
