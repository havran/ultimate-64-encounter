# Development plan

Game design: [docs/DESIGN.md](docs/DESIGN.md). Status words used below: **done**, **next**,
**planned**. Every performance number in this file is an **estimate** until it is measured
(in X64 IDE's C64 or on the real Ultimate) and the measurement is written next to it.

## Tooling

- **X64 IDE 1.2.1** (`E:\Retro Gaming\_commodore64_\_development_\X64 IDE`). The project is
  `ultimate-64-encounter.x64proj`: a native manifest, with the sources as plain files beside it.
  Open it, Build (target `main`), Run (F5). The IDE keeps builds in memory; File > Export makes
  a PRG/D64 (needs an activated licence).
- **Assembler**: X64 IDE's native 6502 assembler (labels with `:`, `NAME = value`, `.byte`,
  `.word`, `.text`, `.fill`, `.include`). Kick Assembler compatibility mode exists but is not used.
- **MCP**: `.mcp.json` registers X64 IDE's `x64-mcp.exe`. Its offline help works without the
  IDE; build/run/read-project tools need pairing (status bar MCP > Pair), which needs an
  activated licence. MCP edits stay in the IDE's memory: only the developer saves the project
  (File > Save Project); there is no save tool, by design.
- **ue2emu** (Ultimate 64-II emulator with the real firmware) for REST, turbo and REU tests;
  see CLAUDE.md. Not used for frame timing (it runs slower than real time).
- **Real hardware**: C64 Ultimate on the LAN, via its REST API (as in ultimate-64-hover).
  An upload script comes with M2.
- **Python references** in `tools/`: `gen_tables.py` (generated tables), `pillar_map.py`,
  `view_ref.py`, `collide_ref.py` reproduce the 6502 integer maths exactly and are the test
  oracles.

## Target machine

- Baseline: **stock C64, PAL and NTSC, 1 MHz, joystick in port 2**. Must be fully playable on
  both video standards.
- Enhanced: **C64 Ultimate** with turbo (optional), second SID (optional), Command Interface
  (optional). X64 IDE's C64 emulates turbo up to 6 MHz; higher speeds only on the real Ultimate.

### PAL / NTSC
- `src/video.asm` detects the standard at start from the last raster line (PAL 312 lines,
  NTSC 263, old NTSC 262) and shows `PAL` / `NTSC` in the title row.
- Game logic runs **50 ticks a second on both**: the HUD raster IRQ counts a tick every frame
  on PAL and in 5 of 6 frames on NTSC, and the main loop runs one logic step per counted tick
  (catch-up, at most 8 a pass), however long drawing takes. All speeds and timers are counted
  in logic ticks. Measured in X64 IDE (M1): joystick right for 1 s turns 36 heading steps and
  up for 2 s moves about 640-645 units, on PAL and on NTSC alike.
- Raster IRQ lines stay below 262 (they must exist on NTSC); the display window (lines 51-250)
  is the same on both.
- Still to handle when they appear: cycle-exact raster code (63 cycles a line PAL, 65 NTSC),
  the CPU budget per frame (about 18% less time per frame on NTSC, estimate), music tempo.
- X64 IDE launch profiles: `launch` (PAL C64, the F5 default) and `launch-2` (NTSC C64).

## Architecture

### Frame (as built in M1)
- Raster IRQ chain (`src/irq.asm`), three IRQs, each two lines before its split: top (line 64:
  view screen flip, sky colour), horizon (ground colour), HUD (HUD screen, panel colour, the
  50 Hz tick). All lines below 262.
- Main loop: input -> one logic step per pending tick (movement, collision) -> build the draw
  list -> wait until the previous flip is done -> clear and draw the hidden view screen ->
  HUD -> request a flip. Rendering runs as fast as it can: measured in X64 IDE about 44-50
  passes a second on PAL and 43-50 on NTSC (see [docs/PERFORMANCE.md](docs/PERFORMANCE.md)).
- HUD row 22 shows the frame meter: frames the last pass took, the worst in the last second,
  passes a second.

### World (as built in M1)
- Player position 16.8 fixed point X/Z, heading 8.8 (256 steps per turn). One cell = 256
  units; the world wraps at 64K units (256 x 256 cells), so the plain is endless.
- Pillars come from a hashed grid (`pillar_at`: a cell holds 0 or 1 pillar at a jittered
  position); the start cell and its neighbours are empty. Since M2.1 only checkerboard cells
  (cx + cz even) can hold one, with density 104/256 there: 1 pillar per 4.9 cells, nearest
  neighbour median 349 units (was 262), minimum 198, so every gap is passable (needs 192).
- Visible set: the pillars of the 9 x 9 cells around the player, cached and rescanned only on
  a cell crossing (in a pass of its own); depth and lateral from per-heading product tables;
  cull behind, too near (80 units), too far, outside a 60 degree view; column, width and
  half height from depth tables; draw list sorted far to near, at most 16.
- Collision (`src/collide.asm`): player circle (radius 56) against pillar circles (radius 40);
  pushed out along the centre line, which slides at an angle and stops head-on; never ends a
  tick inside a pillar.

### Renderer
- Now (M1): VIC bank 0. HUD/title screen `$0400`, view screens `$3000` / `$3400`
  (double buffer, flipped in the top IRQ), RAM charset `$3800` (ROM copy plus pillar
  characters). The view is multicolour text with colour RAM written once; three solid pillar
  characters take their shade from colour RAM / `$d022` / `$d023` (near black, mid grey,
  far grey). Pillars are whole-character columns.
- M2 target: pillars as vertical bars symmetric about the horizon. Body = full character;
  left/right edges and top/bottom use partial characters, so edges move in (multicolour)
  pixels. Drawn far to near.
- Cheaper drawing for M2: draw only the top half and make the bottom half a mirrored copy
  through a vertically flipped charset (pillars are symmetric about the horizon); redraw only
  what changed; scan only the newly entered row or column of cells on a crossing. Bank 3
  chosen (M2.4e, `docs/MEMORY.md`); `$cc00-$cfff` is reserved for sprites.
- Saucers, missiles, shots, explosions, gate: hardware sprites, scaled by choosing one of
  several pre-drawn sizes plus X/Y expand. More than 8 objects -> multiplexer (needed in boss
  waves only).
- HUD: bottom rows in text mode; radar as a 4x4-character block with plotted points.

### Sound
- SFX engine on SID voice 1-2 (shots, explosions, warnings), music/drone on voice 3.
- Second SID (C64U, optional) takes music in stereo.

## Milestones

| # | Goal | Status |
| --- | --- | --- |
| M0 | Repo, X64 IDE project, raster splits, ring of pillars that turns, HUD text, PAL/NTSC detection and 50 Hz logic tick | **done** (826 bytes, 0 errors; checked in X64 IDE on PAL and NTSC: 50 heading steps a second on both, measured) |
| M1 | World model: move/turn in 2D, pillar grid hash, view transform, collision with pillars | **done** (4422 bytes, 0 errors; checked in X64 IDE on PAL and NTSC; double buffer, depth shades and the frame meter came early; see below) |
| M2 | Renderer v2: partial-character edges, mirrored bottom half, cheaper redraw; upload to real Ultimate | **next** |
| M3 | Shots with ricochet, one saucer type, enemy shots, shields, radar, warning lights | planned |
| M4 | Homing missile, wave logic, gate, worlds table, world colours | planned |
| M5 | Tunnel stage | planned |
| M6 | Sound effects engine, title music | planned |
| M7 | Enemy roster, power-ups, bosses, difficulty modes, game modes | planned |
| M8 | C64U extras: turbo detection and enhanced budget, second SID, hi-score save | planned |
| M9 | Title/attract screen, polish, D64 release | planned |

## M1 result (done)

All measured in X64 IDE unless marked.
1. `src/math.asm`: quarter-square signed 8 x 8 multiply (all 65536 products checked against
   Python), `src/sintab.inc` sin/cos, amplitude 127.
2. `src/world.asm`: movement in logic ticks (turn 7 s a full turn, forward 1.26 cells/s,
   back 0.78 cells/s, estimates from the constants); pillar hash checked byte for byte against
   `tools/pillar_map.py` over 16 x 16 cells.
3. `src/project.asm`: draw list equal to `tools/view_ref.py` in every state compared.
4. `src/collide.asm`: final positions equal to `tools/collide_ref.py` (integer and fraction)
   in head-on, glancing and NTSC runs.
5. Speed fix, double buffer and fixed colour RAM (no flicker), frame meter; results in
   [docs/PERFORMANCE.md](docs/PERFORMANCE.md): no pass took 3 frames or more; the slowest
   phase (zig-zag through the field) runs about 44 passes a second on PAL and 43 on NTSC.
   On NTSC a pass with pillars in view costs about 19-20k cycles against a 17.1k frame.

## M2 details (next)

Done so far: 1, 2, 3, 3b-3h, 5 and the pillar spacing (checkerboard cells), 4, 7; next 6.

1. Partial characters for pillar edges (left/right) and ends (top/bottom), generated tables;
   Python reference for the screen it should produce.
2. Draw the top half only, mirror the bottom half through a flipped charset.
3. Redraw only what changed between the two buffers; incremental cell scan on a crossing.
   3b. Projection precision (pillars jumped when walking at an angle: offsets were cut to
   16-unit steps); 3c. cost reduction at 1 MHz with the picture unchanged; 3d. combined
   characters built on the fly where two pillars share an edge cell (today the nearer pillar
   takes the whole cell, so the farther edge snaps by up to 3 px); a few spare codes per
   buffer, written to both charsets, fallback to the old rule when they run out; 3e. memory
   layout: VIC data moved to bank 3, code room up to `$3fff` (docs/MEMORY.md); 3f. win back
   the cost of the combined characters (PAL zig-zag 2-frame passes 0% -> ~5%); 3g. smooth
   turning (the view uses the heading fraction); 3h. cheaper walking + turning: still falls to
   PASS/S 33-36 in heavy scenes at 1 MHz (measured, X64 IDE), hence item 5.
4. Revisit the near limit (80 units) and the player radius (56) once pillars can be drawn
   taller than 9 rows each side.
   Done 2026-12-19 (M2.5): near limit 32 units, player radius 40 (contact at 80 units from a
   pillar centre). Height needed nothing: a pillar fills the view from about 311 units. No
   visible pillar is dropped any more (simulation). Open: sliding along a pillar at 1 MHz
   drops below 25 fps now and then (6 of 63 one-second windows, lowest 18, X64 IDE).
5. Frame rate option (decided 2026-12-19): stock C64 runs a fixed 25 fps (PAL) / 30 fps
   (NTSC) pace; 50 / 60 fps is for the C64 Ultimate with turbo. Optimise at 1 MHz first,
   without visual compromises, before relying on the lower rate.
   Built 2026-12-19 (src/pace.asm): turbo is detected by measuring the CPU speed and set to
   6 MHz; F1 toggles the pace, F3 1 / 6 MHz (test keys, to move when the menu exists). On the
   real Ultimate 64-II (PAL): turbo found, 6 MHz, 50 FPS, PASS/S 50 (one reading over REST);
   25 fps judged good by the user.
   The joystick is sampled on every 50 Hz tick in both modes (short taps count the same). NTSC full
   rate is labelled "50 FPS" (50 new pictures a second).
   Switching 1 / 6 MHz with F3 on the real Ultimate: no flicker noticed (user, PAL).
   Possible extra, not planned: a C128 in C64 mode can run at 2 MHz (`$d030` bit 0), but
   the VIC picture is garbage meanwhile, so only in the top and bottom border. Estimate:
   +36 % cycles a frame on PAL, +24 % on NTSC. Needs two more raster interrupts and a test
   on a C128 or in VICE x128.
6. Upload script and a first run on the real Ultimate; read the frame meter there.
   First run done 2026-12-19 (commit b68e9fa, X64 IDE Run on C64U, PAL, turbo off): runs
   fine, PASS/S 50, no glitch at the horizon charset switch (observed by the user on the
   real Ultimate 64-II, firmware 3.15a). Upload script still to do.

7. Longer view with turbo (asked for by the user 2026-12-19, after item 4): view radius 7 cells
   (about 1800 units) instead of 4 when turbo is on; the 16x16 cell ring allows no more. Stock
   C64 stays at 4 (try 5 within the 2-frame budget). F3 steps through the turbo speeds (1, 6,
   12, 24, 48, 64 MHz) to find the lowest one that holds 50 fps in heavy scenes; X64 IDE
   emulates up to 6 MHz, the rest is checked on the real Ultimate. Seeing further is an
   advantage for turbo players: let the radar (M3) even it out.
   Built 2026-12-19 (M2.7): circle of 7 cells with turbo, 9x9 cells at 1 MHz; at 6 MHz 50 fps
   in every second, slowest pass about half a frame on PAL (X64 IDE). F3 offers only speeds
   measured at start: the real Ultimate 64-II delivers all of 6, 12, 24, 48 and 64 MHz (speed
   list read over REST), 50 FPS and PASS/S 50 at 6 MHz at the start position. Open: how the
   picture and PASS/S hold at 12-64 MHz (X64 IDE stops at 6 MHz); radius 5 at 1 MHz was not
   measured.
   Fixed the same day (M2.8): holes where far pillars overlap, seen by the user on the real
   Ultimate. The 7 spare characters a picture ran out in about 3 % of random views; now 32 / 31.

## Open questions

- In-game title.
- Strafe as an option or as the default for fire + left/right?
- Release format: PRG only, or D64 with a loader and hi-score file?
