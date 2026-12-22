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

Milestone 2, the renderer: you can walk through the pillar field, with collisions, on PAL and NTSC, at 25 / 30
pictures a second on a stock C64 and 50 with the C64 Ultimate's turbo. No enemies, shots or sound yet. See
[PLAN.md](PLAN.md) for what comes next. The branch `megacolour` has a separate game for the
C64 Ultimate at 64 MHz.

## Build and run

You need Python 3 and [64tass](https://tass64.sourceforge.net/) (included for Windows; Debian: `apt install 64tass`).

```
python build.py
```

This writes `build/encounter.prg`. It loads at `$0801` and starts with `RUN`: open it in VICE, copy it to a real
machine, or send it to an Ultimate on your network with `python tools/upload.py --ip <address>`.
Joystick in port 2: left / right turn, up / down move, fire flashes the border. F1 changes the
frame rate, F3 the turbo speed.

## Tests

| Command | What | Needs |
| --- | --- | --- |
| `python tools/test_view.py` | the picture equals the Python reference, PAL and NTSC, 1 and 6 MHz | ue2emu |
| `python tools/test_walk.py` | frame rate on three scripted walks at 1 MHz | VICE 3.10 |
| `python tools/test_walk.py --turbo` | the same at 6 MHz | ue2emu |

Set `UE2EMU_DIR` and `VICE_DIR` to the emulators' folders if they are not found.

## Layout

| Path | What |
| --- | --- |
| `build.py`, `build.asm` | the build: start address and `main.asm` |
| `main.asm` | entry point, main loop |
| `src/` | IRQ, input, world, collision, view renderer, HUD, tables |
| `tools/` | table generators, Python references, tests, upload, 64tass |
| `docs/` | design, memory map, performance |
| `ultimate-64-encounter.x64proj` | optional: opens the project in [X64 IDE](https://x64ide.com) |

## Licence

MIT, see [LICENSE](LICENSE).

`tools/64tass` is 64tass 1.60, under its own licences (see the files there).
