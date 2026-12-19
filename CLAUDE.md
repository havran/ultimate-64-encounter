# ultimate-64-encounter: a pillar-field shooter for the C64 / C64 Ultimate

## What this is
A first-person shooter in the gameplay style of *Encounter* (C64, 1983), written from scratch
in **6502 assembly** for **X64 IDE**. Runs on a stock PAL or NTSC C64; the C64 Ultimate's turbo, second
SID and Command Interface are optional extras. Design in `docs/DESIGN.md`, plan and
architecture in `PLAN.md`. Repository: github.com/havran/ultimate-64-encounter, public, MIT.

## Working rules
- Reply in the user's language (Slovak or English). Code, comments, commit messages and docs in
  **English**. Be concise; say plainly what is verified and what is assumed.
- Label every number: **measured (X64 IDE / real Ultimate)** or **estimate**. Do not claim
  something ran or looked right unless it was checked.
- **Originality**: the game is our own. Never copy code, graphics, sound, levels or names from
  the original game or from remakes (github.com/air/encounter has no licence: reference for
  feel and timings only).
- Commit, push or release only when the user asks. The repo is public: check what goes in.
- Secrets: the Ultimate's network password is `ULTIMATE_PASSWORD` in the environment or in
  `E:\Retro Gaming\_commodore64_\_ultimate_64_development_\.env`. Never print or commit it.

## X64 IDE project
- `ultimate-64-encounter.x64proj` is the native manifest; sources are the files beside it. The
  IDE rewrites the manifest when the developer saves: do not hand-edit it while the IDE has the
  project open. New source files: create them on disk, then in the IDE right-click > Include in
  Project and Save Project (or add them through the MCP `file_create` tool).
- One build target `main`: PRG, origin `$0801`, root `main.asm`, entry symbol `start`. The
  entry symbol must stay set: without it the IDE starts at `$0801` (the BASIC stub bytes), hits
  `BRK` and the C64 shows `READY.`
- Run (F5) follows the active launch profile `launch` (PAL C64). `launch-2` runs the same
  target on an NTSC C64. The first launch after switching between them is often refused
  ("host result -7", measured); running again works.

## PAL / NTSC (required)
- Every feature must work on PAL and NTSC. Test both profiles before calling a change done.
- Game logic runs 50 ticks a second on both (`logic_tick` in `src/video.asm`): count speeds
  and timers in logic ticks, never in frames.
- Raster IRQ lines below 262. Cycle-exact code must allow 63 (PAL) and 65 (NTSC) cycles a line.
- Assembler: X64 IDE native dialect. `.include "src/..."` paths are relative to the project root.
  `.text` collapses runs of spaces into one (measured): use separate text entries for columns.
- The IDE builds in memory; exports (PRG/D64) need an activated licence.
- MCP: `x64-mcp.exe` is registered for the user and in `.mcp.json`. `help_search` /
  `help_read` work offline; project, build and run tools need pairing (IDE status bar: MCP >
  Pair, the user gives the code; the grant lasts some hours). With it: `run`, `frame_capture`
  to see the C64 picture, `input_sequence` for joystick/keys. Source edits go through
  `edit_preview` + `edit_apply` (the user allows them in the IDE); they stay unsaved until the
  project is saved in the IDE (File > Save Project).
- The keyboard joystick in the IDE is set to Arrows + Ctrl on port 2 (user setting).

## Test machines (in this order)
1. **X64 IDE** (VICE inside): daily build and test, PAL and NTSC, through MCP.
2. **ue2emu**: an emulator of the Ultimate 64-II running the real firmware 3.15a. Use it for the
   whole PRG through the Ultimate's REST API, turbo, REU, Command Interface. Results are
   **measured (ue2emu)**, not hardware; it runs about 2.5x slower than real time (measured in
   c64hover), so do not take frame timing from it.
3. **Real Ultimate 64-II** (firmware 3.15a): the user watches and reports. X64 IDE already
   knows it as a C64U device (`c64u_devices`, default device, label `Ultimate-64-II-7AEF66`).
   It is the user's machine: do not run, stop or restore it on it without the user's request.

## ue2emu (Ultimate 64-II emulator)
- Folder `EMU` = `E:\Retro Gaming\_commodore64_\_emulators_\ue2emu-0.8.0-windows-x86_64`.
  Its `AI_OVLADANIE.md` (Slovak) describes the MCP server `ue2-mcp.exe`, REST and the control
  port. `ue2emu.exe run --help` lists every option.
- Rules: a ue2emu already running belongs to the user (its window, `spustit.bat`, REST on
  8080): do not close it. Never share its `flash.bin`: copy it for your own instance and delete
  the copy afterwards. Keep every port on `127.0.0.1` (REST and the control port have no
  password). Stop only your own instance (control command `quit`, or its process id). Do not
  run `ue2emu install`.
- Own headless instance (verified 2026-12-18: boot, `run_prg`, `readmem`, `c64screen`, `png`,
  `joy`, `quit`), run from `EMU` in the background, with the flash copied to the scratchpad:
  ```
  ue2emu.exe run --firmware firmware/update.ue2 --flash <scratch>/flash_claude.bin
    --roms firmware/roms --net user --hostfwd tcp:127.0.0.1:8091:80
    --control 127.0.0.1:6411 --headless
  ```
  REST answers on `127.0.0.1:8091` within about 6 s (measured).
- REST (the real Ultimate's API, the same calls work on hardware):
  - `GET /v1/info`
  - `POST /v1/runners:run_prg` with the PRG as `application/octet-stream`
  - `GET /v1/machine:readmem?address=0400&length=16` (address hex, length decimal)
  - `PUT /v1/configs/<category>/<item>?value=...` (turbo, REU, video mode; not saved to flash)
  - No screenshots or joystick over REST: use the control port.
- Control port (`tools/ue2ctl.py "cmd" "cmd" ...`, one TCP line per command, answer ends in
  `ok` or `error ...`): `wait <ms>` (emulated time), `c64screen` (screen as text), `png <path>`,
  `joy 2 up+fire 500`, `joy-hold 2 right` / `joy-release 2` (directions joined by `+`, so a
  true diagonal is possible here, unlike X64 IDE's `input_sequence`), `key <name> [ms]`,
  `type <text>`, `monitor m 0400 040f`, `quit`.
- The PRG to send comes from X64 IDE: File > Save Program (licensed export). The IDE's
  build exists only in memory otherwise.
- Not tried yet: adding the ue2emu instance to X64 IDE as a C64U device by address
  (`127.0.0.1:8091`) to use Run on C64U against it, and the `ue2-mcp.exe` MCP server from this
  project.

## Memory map (M2.8; full list in `docs/MEMORY.md` and the comment at the top of `main.asm`)
- `$01 = $35` (BASIC and KERNAL out), own vectors at `$fffa-$ffff`. **VIC bank 3**
  (`$dd00` bits = `%00`): all VIC data is in `$c000-$ffff`.
- `$0801` BASIC stub and code; code must stay below `$3e00`
  (`$3e00-$3fff` reciprocal table). A data tail (sin, hash, collision
  tables) loads behind it and is copied to `$5000` at start. `$0400-$07ff` is free.
- `$4000-$431f` cell ring, saved draw lists, mirror lists; `$4400-$4fff` half-width
  tables; `$5000-$535f` copied data tables; `$5400-$b3ff` per-heading product tables (24 KB,
  built at start); `$b400-$becf` multiply tables, self-test output, draw list (`$ba10`),
  frame-meter histogram, pillar list, survivors, combined-character cache; `$bf00-$bfff` `OA`
  (pixel union of each view character).
- `$c000` / `$c400` view screens (double buffer), `$c800` HUD screen, `$cc00-$cfff` reserved
  for sprites; `$e000` flipped view charset, `$e800` view charset (169 pillar characters,
  spare combined codes 192-223 / 224-254 for screen A / B), `$f000` HUD charset; `$f800-$fbff` rotation tables;
  `$fc00-$fdff` near half-width table, `$fe00-$fff9` free. Nothing the main loop writes lives under I/O (`$d000-$dfff`). Colour RAM written once at start.
- Zero page: `$02-$27` view, `$28-$46` collision, `$47-$b6` draw, scan, projection,
  combining, `$e0-$ef` player and `pillar_at`, `$f0-$f4` multiply, `$f7-$fe` text/screen
  pointers; also used: `$b7`, `$b8`, `$ba`, `$bb`, `$bc`, `$be`, `$c0-$c3`, `$d0`, `$d8`, `$d9`. The
  rest of `$b7-$df` is free.
- Frame rate (`src/pace.asm`): a stock C64 shows a new picture every 2 frames (25 / 30 fps), with
  turbo (6 MHz, found by measuring the CPU speed) every frame. F1 toggles the pace, F3 steps
  through the speeds measured at start (1, 6, 12, 24, 48, 64 MHz; X64 IDE delivers only 1 and 6).
  View radius: 4 cells at 1 MHz, 7 with turbo (`view_r`, set in `build_view`).
  The joystick is sampled in `irq_hud`, one sample per logic tick. The project machine is C64
  Ultimate with turbo optional; to test the stock path in X64 IDE set turbo to "Not used" there.
- Symbols are case-insensitive in the assembler: a constant may not share a name with a label.
