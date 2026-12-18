# ultimate-64-encounter

A first-person pillar-field shooter for the **Commodore 64** and **C64 Ultimate**, in the
spirit of the 1983 C64 classic *Encounter*: free movement on an endless plain of pillars,
saucers and homing missiles from every side, ricochet shots, radar, and a gate-and-tunnel run
to the next world. Written from scratch in 6502 assembly, with our own graphics, sound, enemies
and worlds, plus enhancements (smoother view, new enemies, power-ups, game modes, C64 Ultimate
turbo and stereo SID).

Not affiliated with the original game or its authors.

- Design: [docs/DESIGN.md](docs/DESIGN.md)
- Plan and architecture: [PLAN.md](PLAN.md)

## Status

Milestone 0: a test bed with raster splits (sky, ground, HUD) and a ring of pillars that turns
with the joystick. See [PLAN.md](PLAN.md) for what comes next.

## Build and run

The project is made for **[X64 IDE](https://x64ide.com)** 1.2.1.

1. Open `ultimate-64-encounter.x64proj` in X64 IDE.
2. **Run > Run** (F5) builds target `main` and runs it on the IDE's C64 (launch profile
   `launch`).
3. Joystick in port 2: left/right turn, fire flashes the border. In X64 IDE the keyboard
   joystick is set in **Settings > C64 > Joysticks** (Numpad, or Arrows + Ctrl).

The PRG loads at `$0801` and starts with `RUN` (BASIC stub `10 SYS2061`). It runs on PAL and
NTSC machines at the same game speed; the title row shows which one it found. In X64 IDE, the
launch profile `PAL C64` is the default and `NTSC C64` tests the other standard.

## Layout

| Path | What |
| --- | --- |
| `ultimate-64-encounter.x64proj` | X64 IDE project manifest (build target, settings) |
| `main.asm` | entry point, main loop |
| `src/` | IRQ, input, view renderer, HUD, tables |
| `docs/` | design notes |

## Licence

MIT, see [LICENSE](LICENSE).
