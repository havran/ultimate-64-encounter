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
  activated licence.
- **Real hardware**: C64 Ultimate on the LAN, via its REST API (as in ultimate-64-hover).
  An upload script comes with M2.

## Target machine

- Baseline: **stock C64, PAL and NTSC, 1 MHz, joystick in port 2**. Must be fully playable on
  both video standards.
- Enhanced: **C64 Ultimate** with turbo (optional), second SID (optional), Command Interface
  (optional). X64 IDE's C64 emulates turbo up to 6 MHz; higher speeds only on the real Ultimate.

### PAL / NTSC
- `src/video.asm` detects the standard at start from the last raster line (PAL 312 lines,
  NTSC 263, old NTSC 262) and shows `PAL` / `NTSC` in the title row.
- Game logic runs **50 ticks a second on both**: on NTSC (60 frames a second) every 6th frame
  skips the logic step. All speeds and timers are counted in logic ticks.
  Measured in X64 IDE: joystick right for 1 s turns 50 heading steps on PAL and on NTSC.
- Raster IRQ lines stay below 262 (they must exist on NTSC); the display window (lines 51-250)
  is the same on both.
- Still to handle when they appear: cycle-exact raster code (63 cycles a line PAL, 65 NTSC),
  the CPU budget per frame (about 18% less time per frame on NTSC, estimate), music tempo.
- X64 IDE launch profiles: `launch` (PAL C64, the F5 default) and `launch-2` (NTSC C64).

## Architecture

### Frame
- Raster IRQ chain owns the splits (sky / horizon / ground / HUD) and sets a frame flag.
- Main loop: input -> simulation (fixed step) -> render into the back buffer -> swap at the
  bottom of the frame. Simulation runs at 50 Hz; rendering at 25 Hz on 1 MHz, 50 Hz with turbo.

### World
- Player position 16.8 fixed point X/Z, heading 8-bit (256 steps per turn) plus fraction.
- Infinite plain: the world wraps at 64K units; pillars come from a hashed grid (cell -> 0 or 1
  pillar at a jittered position), so the field is endless without storing it.
- Visible set: cells within draw distance in a cone around the heading; transform to view
  space with 8-bit sin/cos tables and quarter-square multiply; depth via a reciprocal table.

### Renderer (char mode, double-buffered)
- VIC bank 1 ($4000-$7FFF): two screens, a custom charset, sprite frames.
- Pillars: vertical bars symmetric about the horizon. Body = full character; left/right edges
  use 8 partial-width characters, top/bottom use 8 partial-height characters, so edges move in
  single pixels. Drawn far to near.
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
| M1 | World model: move/turn in 2D, pillar grid hash, view transform, collision with pillars | **next** |
| M2 | Renderer v2: custom charset with partial edges, double buffer, depth colours; upload to real Ultimate | planned |
| M3 | Shots with ricochet, one saucer type, enemy shots, shields, radar, warning lights | planned |
| M4 | Homing missile, wave logic, gate, worlds table, world colours | planned |
| M5 | Tunnel stage | planned |
| M6 | Sound effects engine, title music | planned |
| M7 | Enemy roster, power-ups, bosses, difficulty modes, game modes | planned |
| M8 | C64U extras: turbo detection and enhanced budget, second SID, hi-score save | planned |
| M9 | Title/attract screen, polish, D64 release | planned |

## M1 details (next)

1. `src/math.asm`: sin/cos table (256 entries, signed 8-bit), quarter-square multiply tables
   built at start.
2. `src/world.asm`: player X/Z/heading, joystick -> velocity, hash grid lookup.
3. `src/project.asm`: world -> view (rotate by heading), cull behind/outside cone, screen
   column and size from depth.
4. Collision: player circle vs pillar circle in the nearest cells; slide along the pillar.
5. Keep the M0 drawing (solid columns) until M2.
6. Test: frame time with N visible pillars, measured in X64 IDE's profiler.

## Open questions

- In-game title.
- Strafe as an option or as the default for fire + left/right?
- Release format: PRG only, or D64 with a loader and hi-score file?
