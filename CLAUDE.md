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

## Memory map (M0)
- `$0801` BASIC stub, code and data follow.
- `$0400` screen, ROM charset, `$01 = $35`, own vectors at `$fffa-$ffff`.
- Zero page `$f7-$fe`.
