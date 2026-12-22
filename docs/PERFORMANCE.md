# Performance (M1.5): frames per pass, PAL and NTSC

The current baseline (VICE, ue2emu) is the last section; everything before it was measured in X64 IDE.

All numbers are labelled **measured (X64 IDE)** or **estimate**. X64 IDE's embedded C64 is
not a real machine: re-measure on the C64 Ultimate (the HUD meter below works there too).
One frame = 19 656 cycles PAL (63 x 312), 17 095 cycles NTSC (65 x 263).

## The meter (permanent)

HUD row 22: `F n  W n  PASS/S nn`.

- `F` frames the last pass took, from pass start to pass start (video frames: 1/50 s PAL,
  1/60 s NTSC), capped at 9 on screen.
- `W` worst `F` of the last 50 logic ticks (one second), updated once a second.
- `PASS/S` passes in the last 50 logic ticks (passes per second).
- Code: `pass_meter` in `src/hud.asm`, called once per pass right after `read_input`.
  Cost: about 55 cycles for the meter plus about 65 for the histogram, about 130 more once a
  second (estimate, counted from the code, not probed).
- On NTSC one frame in six has no logic tick, so an idle pass shows `F 2` about 1 pass in 6
  (measured, X64 IDE: 49 of 250 idle passes). That is the tick pacing, not slow code.
- Histogram (permanent, debug, `src/hud.asm`): per input class (0 idle, 1 up/down only,
  2 left/right only, 3 both) 8 bins = frames per pass 0..6 and 7+, 16 bit counters at
  `$c680` (low bytes, 32), `$c6a0` (high bytes, 32), index `class*8 + bin`; per class the sum
  of frames at `$c6c0` (low, 4) and `$c6c4` (high, 4). Read with `guest_memory_read` 72 bytes
  from `$c680`. Cleared by `pm_init`. A pass can show bin 0 once in a while: the IRQ can land
  between the loop's tick test and its `frame_count` read (jitter of one frame, compensated
  in the next pass). Keying by input class keeps pause/read latency (idle passes) out of the
  other classes.

## Method

1. `run` the target (PAL `launch`, NTSC `launch-2`; the first launch after a switch is
   refused, run again). The meter and histogram start from zero.
2. Scripted joystick input (`input_sequence`, port 2, one direction per step), identical on
   both standards, from the start state:
   - (a) idle until the first read (1.3 to 6 s, it is only a baseline),
   - (b) turn right 3 s (2000 + 1000 ms),
   - (c) move forward 4 s (2000 + 2000 ms),
   - (d) zig-zag 8.4 s: right 700, up 700, left 700, up 700, repeated three times.
   After each phase: `pause`, `guest_memory_read` 72 bytes at `$c680`, `resume`. The numbers
   below are the differences between the reads.
3. Per-part cycle maxima (temporary): a CIA1 timer A probe (free running, 16 bit, one count
   per cycle) around update_player, build_view (classified by what it rebuilt), clear_view,
   draw_pillars, update_hud and the sum, in a temporary `src/probe.asm` (removed after the
   measurement, `file_delete`; nothing temporary is in the build). IRQ time (about 600
   cycles a frame, the raster waits) is inside every number. The probe itself adds about
   500 cycles a pass, so histograms were taken from builds without it.
4. A scenario cannot be repeated to the cycle (wall-clock input timing, the trajectory
   differs a little between runs, and the cost depends on how near the pillars are). Treat
   differences of a few percent as noise.

## Frames per pass and passes per second (measured, X64 IDE)

Columns: passes, how many took 1 / 2 / 3+ frames, frames spent, passes per second
(= passes / frames * frame rate). Logic speed is always 50 ticks a second (passes that take
2 frames run 2 ticks).

Before the fix (build 4 419 bytes: meter, no deferral):

| Phase | PAL passes | 1 / 2 / 3+ | frames | passes/s | NTSC passes | 1 / 2 / 3+ | frames | passes/s |
|---|---|---|---|---|---|---|---|---|
| a idle | 63 | 63 / 0 / 0 | 63 | 50 | 250 | 201 / 49 / 0 | 299 | 50 |
| b turn 3 s | 151 | 147 / 3 / 0 (+1 bin 0) | 153 | 49.3 | 143 | 107 / 36 / 0 | 179 | 47.9 |
| c forward 4 s | 194 | 189 / 5 / 0 | 199 | 48.7 | 190 | 141 / 49 / 0 | 239 | 47.7 |
| d zig-zag 8.4 s | 330 | 235 / 95 / 0 | 425 | 38.8 | 362 | 215 / 147 / 0 | 509 | 42.7 |

After the fix (final build, 4 422 bytes, no probe):

| Phase | PAL passes | 1 / 2 / 3+ | frames | passes/s | NTSC passes | 1 / 2 / 3+ | frames | passes/s |
|---|---|---|---|---|---|---|---|---|
| a idle | 360 | 360 / 0 / 0 | 360 | 50 | 368 | 295 / 73 / 0 | 441 | 50 |
| b turn 3 s | 146 | 145 / 1 / 0 | 147 | 49.7 | 145 | 110 / 35 / 0 | 180 | 48.3 |
| c forward 4 s | 192 | 182 / 10 / 0 | 202 | 47.5 | 192 | 144 / 48 / 0 | 240 | 48.0 |
| d zig-zag 8.4 s | 372 | 323 / 49 / 0 | 421 | 44.2 | 364 | 220 / 144 / 0 | 508 | 43.0 |

Reading it:

- No pass took 3 frames or more in any run (PAL and NTSC), before or after.
- PAL: turning in place and open-field forward movement are 1 frame a pass (96 to 99 %).
  The zig-zag, which goes through pillars, is where passes grow to 2 frames: 29 % before,
  13 % after (PAL). The trajectory differs between the two runs, so the improvement is
  indicative, not exact.
- NTSC: 17 % of the 2-frame passes are the tickless frame; in the zig-zag 40 % of the
  passes take 2 frames both before and after (no change within noise). A pass costs about
  19 to 20k cycles with pillars in view, the NTSC frame has 17.1k: the loop is just over
  one frame, so passes land on 2 frames. This is the real "slow" feeling on NTSC.
- Passes per second never fall below about 39 (PAL) / 43 (NTSC) in these runs.

## Per-part cycle costs (measured, X64 IDE, CIA probe, maxima over the run, IRQ included)

PAL, before the fix (cumulative maxima over phases a to d; build_view by what it did):

| Part | max cycles | note |
|---|---|---|
| update_player (all pending ticks) | 6 645 | up to 8 catch-up ticks, collision contact 1.8k a tick (estimate) |
| build_view, nothing rebuilt | 9 686 .. 13 103 | grows with the pillars in view (about 20 to 25) |
| build_view + heading tables | 12 676 .. 16 006 | tables about 3k |
| build_view + scan (cell crossing) | 18 942 .. 23 657 | scan about 9 to 10.6k |
| build_view start pass (tables + scan) | 22 432 | first pass |
| clear_view | 4 532 .. 4 582 | constant |
| draw_pillars | 3 817 .. 9 814 | grows with the pillar area on screen |
| update_hud | 914 .. 926 | |
| sum of one pass (busy time, no flip wait) | 30 874 .. 39 189 | 39 189 = 1.99 frames PAL |

PAL, after the fix (probe build, same scenario, another trajectory):

| Part | max cycles | note |
|---|---|---|
| build_view, nothing rebuilt | 10 860 .. 12 700 | |
| build_view + heading tables | 12 681 .. 15 135 | |
| build_view, scan pass only | 10 538 .. 11 063 | was 18.9k .. 23.7k with the projection in it |
| clear_view | 4 546 .. 4 582 | |
| draw_pillars | 7 647 .. 13 539 | 13.5k = a pillar right in front of the camera |
| sum of one pass | 24 733 (b, c) .. 37 489 (d) | the 37.5k pass is draw 13.5k + build 12.7k |

NTSC with the probe (after the fix): build base 9 860 .. 12 039, tables 12 739 .. 14 971,
scan pass 10 551 .. 11 333, clear 4 576, draw 9 151, hud 964, pass sum 27 146 .. 29 835.
The per-part numbers are the same cycle counts as PAL (the CPU does the same work).

Pass counts by build case (zig-zag run, PAL, before): nothing 516, tables 236, scan 12,
tables + scan 0 (the start pass 1). Heading tables are rebuilt in about 70 % of the passes
while turning (the heading integer changes 0.73 a tick), a cell crossing happens about
once in 0.8 s.

## Top cost of the worst passes

1. build_view: 10 to 13k a pass for the 20 to 25 pillars of the cell cache (about 450
   cycles a pillar with transform, cull, projection, sort insert), plus 10k on a cell
   crossing (81 `pillar_at` calls, about 113 cycles each) and 3k on a heading change.
   Before the fix a crossing pass (scan + projection) reached 19 to 24k, and a crossing
   together with a heading change (turning while moving) about 40k (estimate: base 13k +
   tables 3k + scan 10.6k + clear, draw, hud 15k), i.e. 2 to 3 frames.
2. draw_pillars: up to 13.5k when a pillar is close (many columns x 18 rows).
3. clear_view 4.5k (constant), update_player when in contact (about 1.8k a tick).

## The fix (build_view, `src/project.asm`)

A pass that crosses a cell now only runs `bv_scan` (about 10.5k) and returns; the draw list of
the previous pass is drawn once more (1/50 s stale). The next pass does the tables (if the
heading changed) and the projection. Scan and the rest never share a pass any more. The
first pass of the program is such a scan pass (DL_COUNT is cleared at start, the first
image appears one pass later). Result:

- crossing pass, build_view max: 18.9 to 23.7k -> 10.5 to 11.1k (measured, PAL);
- crossing + heading change, estimated 40k -> about 24k (estimate, the scenario cannot
  steer and move at once: one direction per step);
- frames per pass histogram, see the tables: the PAL zig-zag improved (29 % -> 13 % of the
  passes at 2 frames, different trajectories), NTSC unchanged within noise.
- Side effect: one pass of stale view after each crossing (invisible in captures).

Not done (kept for M2): an incremental scan (only the new row/column of cells, about 1.5k
instead of 10.5k), a faster `pillar_at` loop with the column hash hoisted (about 4.3k, same
output), clearing only the rectangles drawn two passes ago instead of 720 cells.

## Verification after the fix (measured, X64 IDE)

- Start view: screen row 11 of both view screens matches `tools/view_ref.py 128 128 128 128 0`
  (3 pillars: columns 1-3, 8-10, 33-37, character `$e2/$e2/$e1`). The draw list itself
  cannot be read reliably with a pause: the pause lands in the middle of build_view at the
  same point every frame (DL_COUNT 1 of 3), so the screen bytes are compared instead.
- After movement (up 2 s, right 1 s, then standing still): position `$80,$80 / $82,$fe`,
  heading `$24`: row 11 of both screens matches `view_ref.py 0x80 0x80 0x82 0xfe 0x24`
  (5 pillars, columns 7-13, 19-21, 26-30).
- Speed, PAL and NTSC identical: up 2000 ms from the start = Z `$8080 -> $82fe` = 638 units
  (99 ticks, input starts slightly after the run, expected 645); right 1000 ms = heading
  `$24` = 36 steps (expected ~36).
- Collision: with up held into the field the position slides around pillars and keeps
  moving past them; no capture shows the view inside a pillar. `collide.asm` is unchanged
  by this step; a head-on stop was not specifically tested here.
- Captures (PAL and NTSC): stable, no flicker; the HUD shows `F 1 W 2 PASS/S 49` style
  readouts.

## Remaining hot spots for M2

1. Pass is just over one frame on NTSC with pillars in view: reduce the base (build 10 to
   13k, clear 4.5k, draw up to 13.5k). Candidates: clear only the old rectangles, fill
   rows with an unrolled store, fewer pillars projected (cull by cell before the product
   lookups), skip the `bv_pillar` work for pillars outside the view cone by the cell offset.
2. Incremental scan on a cell crossing (see above).
3. Near pillars: the draw cost grows with width x height; M2 mirroring and partial characters
   must not make it worse.
4. update_player catch-up with collision contact (6.6k for several ticks in one pass).
5. Real hardware: measure again with the meter on the C64 Ultimate.

## M2.2: top half drawn, bottom half mirrored (flipped charset)

All numbers **measured (X64 IDE)** unless marked **estimate**. Build 4 651 bytes from $0801
(code and data end at about $1a2c, below the flipped charset slot at $2000).

### How it works

- `flip_charset` (main.asm, once at start, about 41k cycles, estimate) copies all 256 characters
  of the RAM charset at $3800 to $2000 with the 8 rows reversed. The VIC sees RAM at $2000
  (the character ROM image is only at $1000-$1fff).
- `$d018` values: view A `$ce` / view B `$de` (screen $3000 / $3400, charset $3800), flipped
  `$c8` / `$d8` (charset $2000): `view_d018 xor D018_FLIP ($06)`. `irq_horizon` writes the
  flipped value, `irq_hud` writes `D018_HUD ($1e)`, `irq_top` writes the normal `view_d018`.
- The charset bits of `$d018` act at the next g-access (every pixel line), the screen bits at
  the next badline. So the write must fall after the last g-access of the last pixel line of
  the old region (cycle 55) and before the first g-access of the next line (cycle 16): window
  cycle 56 of line 138 to cycle 11 of line 139 (line 139 is the badline of row 11; the CPU
  stalls on a read from cycle 12). Both IRQs wait for the split line (138 / 210), write `$d021`
  as before, then burn 54 cycles (a 9-turn `dex/bne` loop) and write `$d018`: write at cycle
  61-67 (estimate), in the middle of the window on PAL (63 cycles a line) and NTSC (65). Before
  M2.2 `irq_hud` wrote `$d018` right after `$d021` (cycle about 15 of line 210), which would now
  show the last pixel line of row 19 with the wrong charset.
- `clear_view` clears rows 2..10 only (360 bytes, 8 stores a turn), `draw_pillars` draws
  `DL_HALF` rows ending at row 10, `mirror_view` copies row 10-k to row 11+k (k = 0..8), 40
  columns x 9 loads/stores, separate code for VIEW_A and VIEW_B. The init clears and mirrors
  both screens once.

### Horizon / HUD timing check (measured)

Temporary test pattern: CH_MID pixel line 0 = `$ff` (black), line 7 = `$aa` (far grey), mirror
shown with the flipped charset. In frame captures of a CH_MID pillar column (PAL and NTSC) every
view row is `black, 6 x grey, far grey`; at the horizon `far grey, far grey` (row 10 line 7,
row 11 line 0 = flipped line 7), the first pixel line of row 11 and the last of row 19 (line
210) are the flipped lines (`far grey` / black). No glitch line in either capture. This is one
capture each (the position of the write inside the window is an estimate); the pattern was
removed afterwards, nothing temporary is in the build.

### Cycles (CIA probe, IRQ included, probe removed)

| Part | before (M1, docs above) | after M2.2 |
|---|---|---|
| clear (start view) | 4 532 .. 4 582 | 2 299 (max 2 368) |
| draw (start view, 2 pillars) | about 3 817 | 1 522 (max 1 549) |
| mirror (start view) | - | 4 113 (max 4 158) |
| clear + draw (+ mirror), start view | about 8.4k | 7.9k |
| draw, pillar 25 columns wide x 9 half rows (225 top cells) | about 7.6k (estimate: 34 cycles per top cell, from 7 203 measured for 212 top cells of 3 pillars with the old draw) | 4 636 (max 4 693) = 20.6 per top cell |
| clear + draw + mirror, that scene | about 12.1k (estimate) | 2.3 + 4.6 + 4.1 = 11.0k |
| clear + draw (+ mirror), worst before (pillar right in front) | 4.5 + 13.5 = 18.0k | not reproduced (largest drawn here 5 618); about 13.8k for a 40 columns wide near pillar (estimate: 360 cells x 20.6 + 4.1 + 2.3) |

The mirror costs about 4.1k a pass (3 440 cycles of loads/stores plus about 600 of IRQ time
inside the number), constant, so the gain is small for thin scenery (about 0.4k at the start
view) and grows with the pillar area (about 1k for a 25 wide pillar, about 3k for a 40 wide
one, estimate). The draw cost per drawn cell is not halved by the same factor as the area
(row set-up overhead).

Alternative tried on paper only (**estimate**, not built): store each drawn cell also into
its mirror row inside `draw_pillars` and keep the full 4.5k clear: the draw loop gets about
17 instead of 22 cycles per column and row pair, so clear + draw would be about 7.5k at the
start view, 10.4k for the 25 wide pillar and 13.9k for a 40 wide one: about equal to the
mirror pass, so the mirror pass was kept (it leaves the draw loop simple and M2.3 draws only
the top characters). A cheaper mirror is possible by copying only the rows up to the highest
pillar of this and the previous pass of the same buffer (not done).

### Frames per pass (measured, same joystick scenario as above; trajectories differ run to run)

| Phase | PAL before (passes/s) | PAL after: passes, 1 / 2 / 3+, frames, passes/s | NTSC before | NTSC after |
|---|---|---|---|---|
| a idle | 50 | all 1 frame | 50 | 28 / 6 (tickless frame) |
| b turn 3 s | 49.7 | 152, 152 / 0 / 0, 152, 50.0 | 48.3 | 152, 121 / 31 / 0, 183, 49.8 |
| c forward 4 s | 47.5 | 200, 200 / 0 / 0, 200, 50.0 | 48.0 | 201, 160 / 41 / 0, 242, 49.9 |
| d zig-zag 8.4 s | 44.2 (13 % at 2 frames) | 401, 372 / 29 / 0, 430, 46.6 (7 % at 2 frames) | 43.0 (40 % at 2 frames) | 391, 271 / 120 / 0, 511, 45.9 (31 % at 2 frames) |

NTSC: about 17 % of the 2-frame passes are the tickless frame (a pass that finds no tick waits
one more frame); the zig-zag still has about 14 % extra slow passes, down from about 23 %.

### Verification (measured)

- Start view (VIEW_A, read with `guest_memory_read`, 720 bytes): rows 11..19 equal rows 10..2
  byte for byte, and the top rows equal `tools/view_ref.py 128 128 128 128 0` (columns 1-3 half
  6 `$e2`, columns 15-20 half 9 `$e1`). After turning right 1000 ms (heading `$24`, PAL) both
  screens show the draw list of `view_ref.py 0x80 0x80 0x80 0x80 0x24` (col 14 width 2 half 4
  `$e2`, col 31 width 4 half 8 `$e1`), checked by reading the top rows; the bottom rows were
  checked only in part for this state (a truncated paste, see open items).
- Speed (PAL): right 1000 ms = heading `$24` = 36 steps; right 1000 ms then up 2000 ms in open
  space: X `$8080 -> $8276`, Z `$8080 -> $821f` = 651 units (expected about 645).
- Collision: with up held into a pillar the position slides around it and the progress slows
  (Z `$8281` after 2 s with contact against about `$82fe` in the open); a head-on stop was not
  reproduced (the three aimed attempts slid past the pillar), `collide.asm` is unchanged.
- No flicker in any capture (start, turning, moving, NTSC and PAL, about 20 captures).

## M2.3: partial characters (pillar edges in multicolour pixels)

All numbers **measured (X64 IDE)** unless marked **estimate**. Build 4 978 bytes from $0801 (was
4 651), code and data end at $1b73, below the flipped charset at $2000.

### How it works

- View charset `VCHARSET` $2800 (241 characters, generated at start by `gen_view_charset` in
  `src/view.asm`, about 30k cycles once, estimate) and its flipped copy `CHARSET_F` $2000
  (`flip_charset`, now from $2800). The HUD keeps the ROM copy at $3800. `$d018`: view A `$ca`,
  view B `$da`, flipped `$c8` / `$d8` (`D018_FLIP` = `$02`), HUD `$1e`. IRQ code and timing are
  unchanged (only the constants).
- Character code = shade base + run * 8 + rows - 1; code 0 = empty (`CH_EMPTY` = 0). Shade base 1
  (near %11), 81 (mid %01), 161 (far %10); the 10 runs of the 4-pixel cell are (0,0) (0,1) (0,2)
  (0,3) (1,1) (1,2) (1,3) (2,2) (2,3) (3,3); rows = filled pixel rows counted from the cell
  bottom (1..8), so the top end of a pillar is a partial cell and the bottom end meets the horizon
  through the M2.2 mirror and flipped charset.
- Draw list (`$c610`..): `DL_L` / `DL_R` left and right x in pixels (0..159, clipped), `DL_HALF`
  half height in pixel rows (1..72), `DL_COLOR` shade base, `DL_DEPTH`.
- Projection (tables `tools/gen_tables.py`): pixel offset = `(lat * rcp) >> 3`, `rcp = round(1120/d)`,
  width `round(700/d)` pixels, half height `round(2800/d)` capped at 72. Chosen because `rcp`
  stays one byte and far pillars get 2x finer offsets than before (rcp 9..224 instead of 4..112);
  `rcp` goes up to 224, so `mul_s8` (signed) gets a fix-up (`+ lat` in the high byte when
  `rcp >= 128`). Same size and placement as M2.2 up to rounding (same focal length and
  steps). The cull test `|lat| <= d + 4` was re-checked in Python for every d and lat: the worst
  visible pillar has `|lat| - d = 0`, so it never rejects a visible pillar.
- `draw_pillars`: per pillar it precomputes left/right cell and run, the top cell fill and the
  number of cells; the top row is stored with the partial codes (left, body, right), then the
  rows below with the full-cell codes. Body cells are one `sta (ptr),y` / `dey` / `bne` loop
  (11 cycles a cell); single-cell pillars use their own path.

### Cycles (CIA probe, IRQ time included, about 35 cycles probe overhead, probe removed)

"last" = value in a stationary view (the pause lands between passes), "max" = largest seen in the
run (start view, a walk to the near pillar and the zig-zag).

| Part | M2.2 | M2.3 PAL start view | M2.3 NTSC start view | PAL near pillar | NTSC near pillar |
|---|---|---|---|---|---|
| build_view (no rescan) | not measured | 5 705 | 5 748 | 5 408 | 5 339 |
| clear_view | 2 299 | 2 292 | 2 294 | 2 294 | 2 294 |
| draw_pillars | 1 522 | 1 979 | 1 978 | 2 339 | 2 083 |
| mirror_view | 4 113 | 3 815 | 4 109 | 3 900 | 3 856 |
| clear + draw + mirror | 7.9k | 8.1k | 8.4k | 8.5k | 8.2k |

- Start view: two pillars, 81 cells (M2.2: 72 cells with the same pillars): draw +30 % in cycles,
  of which part is the per-pillar set-up (about 120 cycles a pillar, estimate) and part the 12 %
  more cells (thicker edges by rounding up to whole cells).
- Near-pillar state (right 1 s, up 3 s: three pillars, 94 cells, one of them 6 cells x 9 rows):
  about 22 cycles a cell including the set-up, M2.2 had 20.6 a cell. A 40-column near pillar
  would cost about 360 x 22 = 8k (**estimate**, not reproduced: collision keeps the player 96
  units away, d >= 6, 35 columns at most) against about 7.4k in M2.2 (estimate).
- Max over the walks (NTSC): build_view 11 342 (rescan pass), clear 2 794, draw 4 271, mirror
  4 400; PAL: build_view 10 719, clear 2 551, mirror 4 421 (draw max lost: one bad reading, the
  timer lo/hi read is not atomic, 65 333 is a negative difference). M2.2 largest draw seen was
  5 618, so the zig-zag path here simply had no pillar that big in view.
- Whole pass at the start view: about 5.7k build + 8.1k clear/draw/mirror (+ update_player,
  HUD, meter): 14k of a 19.7k PAL frame and 17.1k NTSC frame.

### Frames per pass (measured, same joystick scenario as M2.2, no probe)

| Phase | PAL M2.2 | PAL M2.3: passes, 1 / 2 frames, frames, passes/s | NTSC M2.2 | NTSC M2.3 |
|---|---|---|---|---|
| a idle | 1 frame each | 124, all 1 frame | 28 / 6 (tickless frame) | 400 passes: 321 / 79, 479 frames, 50.1 |
| b turn 3 s | 152, 50.0 | 154, 154 / 0, 154 frames, 50.0 | 152, 121 / 31, 183 frames, 49.8 | 151, 120 / 31, 182 frames, 49.8 |
| c forward 4 s | 200, 50.0 | 202, 202 / 0, 202 frames, 50.0 | 201, 160 / 41, 242 frames, 49.9 | 198, 154 / 44, 242 frames, 49.1 |
| d zig-zag 8.4 s | 401, 372 / 29, 430 frames, 46.6 | 379 (up 197: 182 / 15, turns 182: 153 / 29), 423 frames, 44.8 | 391, 271 / 120, 511 frames, 45.9 | 384 (up 200: 141 / 59, turns 184: 116 / 68), 511 frames, 45.1 |

Passes per second (passes / frames x frame rate; 60 for NTSC) are equal to M2.2 within the
differences between runs for turning and moving in open space; the zig-zag is about 1 pass a
second lower (PAL 44.8 against 46.6, NTSC 45.1 against 45.9), within the run-to-run spread
(the trajectory is different every run). No pass took 3 frames. The NTSC 2-frame passes are
mostly the tickless frame plus passes with several pillars near.

### Verification (measured)

- Build 0 errors, 0 warnings, 4 978 bytes.
- Charset: all 241 characters (1 928 bytes at $2800) and the flipped copy at $2000 read back
  with `guest_memory_read` and compared byte for byte with `tools/view_ref.py charset()`: 0
  mismatches (sum 16 544 both).
- Screens: the 9 top rows (360 bytes) of VIEW_A and rows 11..19 (mirror) compared with
  `view_ref.py` screen(): start view `128 128 128 128 0`; after right 1 s, up 2 s (X $8267 Z
  $8225 H $23, 3 pillars); with a pillar close in front (X $8365 Z $8300 H $23, d 31, half 72 rows);
  with two pillars sharing cells (same position, heading $4e: the far one at pixels 123-131
  behind the near one at 129-147, shared cell columns 32): 0 mismatches in all four states,
  rows 11..19 equal rows 10..2.
- Captures PAL and NTSC while turning and moving: no gaps, stray cells or flicker; the top
  ends move in pixel steps, the horizon has no seam. Speed: right 1000 ms = heading $23 / $24
  (35 / 36 steps), then up 2000 ms = 644 units (PAL) and 638 units (NTSC) in open space.
  Collision: moving 6 s through the field, the view never ends up inside a pillar;
  `collide.asm` unchanged, a head-on stop was not specially tested again.

## M2.4: incremental cell scan, redraw only what changed

All numbers **measured (X64 IDE)** unless marked **estimate**. Build 5 642 bytes from $0801 (was
4 978), code and data end at about $1e0b, below the flipped charset at $2000. New RAM: ring cache
$4000-$41ff and per-buffer saved draw lists $4200-$427f (free RAM above the code, VIC bank 0 does
not see it); zero page $58-$6b.

### How it works

- Ring cache (`src/project.asm`): `RING_PX` / `RING_PZ`, 16 x 16 bytes, index
  `(cz & 15) * 16 + (cx & 15)`, `RING_PX = 0` means no pillar (real PX is 64..191). A cell crossing
  (`bv_scan`) scans only the cells that entered the 9 x 9 window (one column and/or one row, 9
  cells each; 17 on a diagonal), skipping the odd (cx + cz) cells (never a pillar, never read), then
  rebuilds the pillar list `PL_*` from the ring in scan order (z rows, x inside, even cells only,
  about 41 cells), so the draw list is identical to a full scan (same pillars, same order, same
  tie breaks). A jump of more than one cell (the first pass) scans all 81 cells.
- `build_view` returns at once (`bv_ran = 0`, 148 cycles) when position (integer bytes) and
  heading are those of the last build; the main loop then also skips `update_hud`.
- Crossing: measured both ways. Inside the normal pass (scan + list rebuild + projection): about
  11.2k on average (max 12.3k to 14.2k); as a pass of its own (the draw list of the previous pass
  stays one more pass, the next pass projects): 4.1k average, max 4.3k. Frames per pass favour the
  own pass (below), so the own pass is kept (forced by `bv_lpxl`).
- `redraw_prepare` (before the flip wait, `src/view.asm`): compares the new draw list with the list
  last drawn into this back buffer (`SV_*`, 16 entries x 4 bytes per buffer, compare from the
  nearest entry, early exit). Equal: `RD_DO = 0`, no clear, draw, mirror. Different: copy the list
  and compute the box of the new picture (tallest half height -> rows from the horizon, min left
  column, max right column), union it with the box of the picture the buffer held (`ob_*`); this
  box is the dirty region.
- `clear_view` and `mirror_view` run an unrolled column body entered through a patched `jmp`
  (entry = end - 3 * rows, resp. 6 * rows), so only the bottom `RD_ROWS` rows of the top half are
  stored, for the columns `RD_CMAX` down to `RD_CM1 + 1`. Full box (9 rows, 40 columns): clear 56
  cycles a column, about the same as before (2.3k), mirror 9 x 2 stores a column (about 3.8k).

### Cycles (CIA probe, IRQ time included, about 35 cycles probe overhead, probe removed)

PAL; avg / max over the run; "n" = passes counted.

| Part | M2.3 | M2.4 |
|---|---|---|
| idle pass (nothing moved): build_view skip + prepare | about 14k (full pass) | 148 (max 163) + 203 (max 517), n = 188 / 189 (idle 3 s) |
| build_view, no crossing (forward) | 5.4 .. 5.7k | 6.0k .. 6.8k avg (max 8.6k .. 9.2k; the walk has more pillars in the list) |
| build_view while turning (heading tables) | not measured | 8.8k avg (max 9.95k), n = 111 |
| build_view, cell crossing | scan pass 10.5k .. 11.3k (max), then a normal pass | scan pass 4.1k avg (max 4.26k), n = 8; inside the normal pass instead: 11.2k avg (max 14.2k) |
| clear + draw + mirror, start view | 8.1k (PAL) | 6.0k (1 444 + 1 984 + 2 552, first two passes) |
| clear + draw + mirror, near pillar (X $8356 Z $82f4 H $21) | 8.5k | 6.8k (1 710 + 2 120 + 2 925) |
| clear + draw + mirror, turning 3 s (avg, max) | 8.1k .. 8.5k | 6.6k avg (1 669 / 2 178 / 2 776; max 2 791 / 3 701 / 4 438) |
| clear + draw + mirror, zig-zag (avg) | 8.1k .. 8.5k | 6.3k avg (1 467 / 2 402 / 2 442; max 2 805 / 5 471 / 4 401) |
| redraw_prepare | - | 364 .. 459 avg, max 599 .. 977 (runs before the flip wait) |

The CPU work is the same on NTSC (same cycle counts); the NTSC probe was not run separately.

### Frames per pass (measured, no probe, same scenario as M2.3)

| Phase | PAL M2.3 | PAL M2.4 | NTSC M2.3 | NTSC M2.4 |
|---|---|---|---|---|
| b turn 3 s | 154, 154 / 0, 50.0/s | 153, 153 / 0, 50.0/s | 151, 120 / 31, 49.8/s | 149, 120 / 29, 180 frames, 49.7/s |
| c forward 4 s | 202, 202 / 0, 50.0/s | 201, 201 / 0, 50.0/s | 198, 154 / 44, 49.1/s | 200, 159 / 41, 241 frames, 49.8/s |
| d zig-zag 8.4 s | 379, 423 frames, 44.8/s, 44 passes at 2 frames (12 %) | 411, 425 frames, 48.3/s, 14 at 2 frames (3.4 %) | 384, 511 frames, 45.1/s, 127 at 2 frames (33 %) | 404, 501 frames, 48.4/s, 97 at 2 frames (24 %) |

Crossing inside the normal pass (the variant that was not kept), PAL: forward 198 passes, 196 / 2,
49.5/s; zig-zag 409 passes, 428 frames, 47.8/s, 19 at 2 frames (4.6 %). On NTSC about 17 % of the
2-frame passes are the tickless frame. Trajectories differ from run to run (a few percent noise).

### Verification (measured)

- Build 0 errors, 0 warnings, 5 642 bytes.
- Screens: the 9 top rows (360 bytes) of both VIEW_A and VIEW_B compared with `view_ref.py`
  screen(), 0 mismatches in: the start view (both buffers, rows 11..19 = rows 10..2 too);
  `0x82 0x85 0x82 0x14 0x25` (right 1 s, up 2 s: crossings in both axes, 4 pillars);
  `0x80 0x6e 0x83 0x5b 0xee` (after down, left, up; rows 11..19 mirror checked); a near pillar
  `0x83 0x56 0x82 0xf4 0x21` (buffer B mirror checked); `0x81 0xd5 0x87 0x71 0x1a` (zig-zag end);
  `0x81 0x4e 0x87 0xa7 0x29` after up / down / up / down across several cell boundaries (both
  buffers, mirror of both, and the draw list at $c610 equal to `view_ref.py`: 4 entries); NTSC
  `0x82 0xa9 0x83 0x30 0x08` (final build). No stale cells in any state (tall pillars leave the
  view while turning and moving in all of these walks).
- A diagonal crossing (both axes in one pass) was not produced (it needs a pass that straddles a
  cell corner); the code path is the column scan followed by the row scan, both exercised alone.
- Speed (PAL): right 1000 ms = heading $23 (35 steps); then up 2000 ms = X $8080 -> $826c, Z
  $8080 -> $8229 = 650 units. Captures (PAL and NTSC, turning, moving, near pillar): no flicker,
  no stray cells.
- Collision: `collide.asm` unchanged. Aimed head-on runs (pillar at dx -15, dz 495 from the start,
  `left 50 ms`, up): the probe reaches the contact distance (X $803c, Z $821d: centre distance 97.6
  of COLL_R = 96) and then slides around the pillar (the heading has integer steps of 1.4 degrees,
  so the aim error is a few units and the slide starts at once); an exact stop was not reproduced
  (same result as in M2.2 and M2.3).

### Not done / alternatives

- Row-limited and column-limited clear/mirror were built together; rows-only was not measured
  separately.
- Undrawing the old pillar rectangles (both halves) instead of a box clear: **estimate** only,
  about 5.5k a typical pass, worse than the box for wide near pillars (cost grows with cells);
  not built.
- The list rebuild after a crossing is about 2.9k (estimate); an in-place merge of the old list
  with the new edge cells would save about 1.5k (not built).

## M2.4b projection precision

All numbers **measured (X64 IDE)** unless marked **estimate**. Build 0 errors, 0 warnings, 5 979
bytes from $0801 (M2.4: 5 642), ending at $1f5b, below the charsets at $2000. New RAM: reciprocal
table $4400-$45ff and half-width tables $4600-$4fff (both made at start by `rcp_init`, so the
PRG carries no table data); zero page $6c-$84; the fine tables live inside the existing
$c800-$cfff pages. `src/viewtab.inc` is gone (the old 16-unit step tables).

### Why the pillars jumped

M2.4 reduced the pillar offset to 16-unit steps (`dx >> 4`, `dz >> 4`) and ignored the position
fraction, so the projected depth and lateral position were quantised to 16 units: walking
forward or backward at a non-axis heading moved an edge by up to 38 px in one 50 Hz tick
(about 6.4 units) and back again.

### New maths

- Work in S16 = world units x 16 (16-bit signed). With t = pillar - cell position (low byte),
  AX = floor(t / 16), lox = t and 15, the same for z:
  `depth = RS[RX] + AS[AX] + LS[lox] + RC[RZ] + AC[AZ] + LC[loz] + Cd`,
  `lateral = RC[RX] + AC[AX] + LC[lox] - RS[RZ] - AS[AZ] - LS[loz] + Cl`.
  RS = 32 k sin, AS = 2 k sin, LS[l] = floor(l sin / 8) (cell, 16-unit and unit steps).
  Cd and Cl hold the player's position fraction (PX_F, PZ_F), one signed byte each per pass.
- Normalise depth into 8192..16383 by n shifts (lateral alike), index
  `i = (D_hi and 31) * 8 + D_lo >> 5`, `R = rcp[i] = round(2^19 * 140 / (8208 + 32 i))`.
  Centre offset `c8 = |lat| * R >> 8` in 1/8 px (three 8x8 products, `mul_u8`), signed.
  `hw = 5 R >> (9 - n)` is read from a table indexed by n and i (made by `rcp_init`).
  `left = (644 + c8 - hw) >> 3`, `right = ((644 + c8 + hw) >> 3) - 1`,
  `half = min(72, (hw + 1) >> 1)`. Geometry unchanged: focal 140 px per unit, 60 degrees.
- `bv_pillar` first builds the cell part of depth and lateral (RS/RC of RX and RZ) and
  rejects at once a pillar that cannot pass the cull (cell part of depth below -12, or lateral
  above depth + 40 in the high byte; the fine parts add at most 17), then the full sums.
- The "view unchanged" test in `build_view` now also compares PX_F and PZ_F.

### jitter_check (`tools/jitter_check.py`, Python model, 50 Hz steps of the 24-bit position)

Headings 0..255, laterals 0/40/120/250, forward and backward; edge step error is the integer
edge change minus the continuous change per tick.

| Model | Edge step error max | Edge reversals | Width step error max | Half height step error max |
|---|---|---|---|---|
| M2.4 | 38.4 px | 11 106 ticks, back up to 28 px | 36.7 px | 3.8 px |
| M2.4b | 1.20 px | 0 | 1.83 px (two independently rounded edges) | 1.07 px |

### C64 against `tools/view_ref.py`

Draw list (L, R, half, colour, depth) and the visible screen rows compared byte for byte:
start view with heading 2 and $ff; walk `0x80 0xdb 0x84 0xc4` heading $f5 (fractions $82/$68,
non-axis); after a longer walk across cells X $81 -> $7e and Z $84 -> $87 (heading $e8, mirror
rows checked in an earlier run of the same maths); NTSC `0x81 0xdd 0x84 0xa4` heading $11 (draw
list). Equal in all. Two bugs found on the way and fixed (a deleted `sta V_RX` and a flag test
after `ror` that capped every half height at 72): the final build was re-compared after both.
Walk at heading $0e, up 100 ms steps: the far pillar edges 8c/94, 8e/95, 8f/97, 91/99 grow
steadily and the near pillar's right edge 22, 1e, 1a, 16 falls steadily.

### Cost (CIA probe, PAL, removed again; cycles of `build_view`)

| Pass type | passes | average | max (high byte only) |
|---|---|---|---|
| position changed, no crossing | 267 | about 12.3k | about 16k |
| heading changed | 108 | about 15.3k | about 19k |
| cell crossing | 10 | about 5k (few) | about 11.5k |

M2.4 was 6.0-6.8k, 8.8k (turn, max 9.95k): `build_view` costs about twice as much now (7 table
adds each for depth and lateral, three multiplications, normalisation, per pillar).
(A probe taken from a broken intermediate build read 6.7k and was discarded.)

### Passes per second and frames per pass (X64 IDE, frame meter)

| Phase | PAL M2.4b | PAL M2.4 | NTSC M2.4b | NTSC M2.4 |
|---|---|---|---|---|
| turn 3 s | 148 passes, 2 at 2 frames | 153, 3 | 148, 32 at 2 frames (22%) | 149 |
| forward 4 s | 197, 4 at 2 frames | 201 | 196, 43 at 2 frames (22%) | 200 |
| zig-zag 7.2 s | 328 passes in 362 frames, 34 at 2 frames (10%) | 411, 14 (3%) | 331 in 433 frames, 103 at 2 frames (31%) | 404, 97 (24%) |

Turn and forward stay at about 49 passes/s on both systems. The zig-zag (turn and move
alternating, the heaviest case) drops to about 45 passes/s (PAL) and 46 passes/s (NTSC);
the zig-zag run was 7.2 s here against 8.4 s in M2.4, so compare the shares of 2-frame passes.

### Checks

Right 1000 ms = heading $24 (36 steps). Up 2000 ms after it = X $8080 -> $8271, Z $8080 -> $821b:
645 units. PAL and NTSC captures show a clean picture, no flicker, no stray cells.
`collide.asm` unchanged; an aimed head-on run slides past the pillar (no stuck state).

### Open

- Width step error up to 1.8 px and edge error 1.2 px are the rounding of two integer edges.
- c8 is quantised by the reciprocal bucket (up to about 0.4 px at 150 px from the centre).
- Cost: possible savings are reusing the cell part in the full sums (about 150 cycles per
  surviving pillar, **estimate**) and a per-pass incremental lateral/depth update.

## M2.4c cost reduction

Goal: make `build_view` cheaper on a stock 1 MHz C64 without any visual change. The draw list
and the screen stay byte-identical to `tools/view_ref.py` (updated to the new maths below).
Numbers: **measured (X64 IDE)**, CIA timer probe (IRQ time included, about 35 cycles probe
overhead, probe removed again), PAL unless stated.

### What was built

1. Split of the view transform: pillar term (`Pd`, `Pl`, per pillar, cached with the survivors)
   and player term (`Wd`, `Wl`, once per pass, 4 `mul_us`). depth = Pd - Wd, lateral = Pl - Wl.
   A position-only pass only redoes the player term and the projection of the survivors; the
   pillar terms are recomputed only on a heading change or a cell crossing.
2. Per-heading product tables for all 256 headings, built once at start by `tb_init` (about
   500k cycles = **estimate**, about 0.5 s at start; 24 KB of RAM at $5400-$b3ff). A heading
   change only sets 8 zero-page pointers. Tables per angle: AS[k] = 2k sin, LS[l] = l sin >> 3,
   RS[j] = 32 (j-4) sin.
3. Tighter lateral cull in the pass: |lat| <= (d>>1)+(d>>3)+5 instead of d+4. Brute force over
   18M (depth, lateral) pairs: 0 visible pillars removed.
4. Coarse cull by heading arc (`src/cullarc.inc`, `tools/gen_cullarc.py`): per cell offset
   (rx, rz = -4..4) the arc of headings from which a pillar there can pass the pass cull. The
   test costs about 20 cycles per pillar and skips the pillar terms. 400k random states: 0
   pillars of the projected set outside their arc (mean arc 38 % of all headings). It replaced
   a numeric coarse cull (dh < -12, |lh| > (t>>1)+(t>>3)+38) that kept about 43 % of pillars.
5. Data relocation: sin, hash and collision tables are loaded at the PRG end (672 bytes) and
   copied to $5000 by `copy_tables` before the charsets are generated at $2000+. The PRG is
   now 6260 bytes; the code ends below $2000, only the data tail loads above it.

### Rounding

The new split changes the order of roundings. `tools/jitter_check.py new 1`: edge error 1.20 px,
width error 1.83 px, half-width error 1.07 px, 0 reversals (M2.4b: 1.20 / 1.83 / 1.07 / 0).
Width reversal ticks 21 (M2.4b 41). Variant with +0 instead of +16 in the player term rounding:
width 1.84 px, rejected.

### Cost (cycles of one pass, avg, IRQ included)

| Situation | M2.4 | M2.4b | M2.4c (before arc cull) | M2.4c now |
|---|---|---|---|---|
| walking (position pass) | 6.0-6.8k | 12.3k | 4507 | 4321 |
| turning (heading pass) | 8.8k | 15.3k | 8354 | 6925 |
| cell crossing | 4.1k | 5k | 4754 | 5176 (max 12855 for the full scan pass) |
| zig-zag, position pass | - | - | 5856 | 5576 |
| zig-zag, heading pass | - | - | 11991 | 9848 |

Redraw (clear, draw, mirror) is unchanged: avg 2611 turning, 3975 walking, about 6.5k zig-zag.

### Passes and frames per pass (HUD meter and histogram, no probe)

PAL, turn 3 s + forward 4 s + zig-zag 8.4 s: 50 passes/s in every phase, every pass 1 frame
(histogram: 0 passes of 2 frames; M2.4b: 10 %). NTSC: PASS/S 50; 2-frame passes 19.5 % (up/down)
and 19.7 % (left/right). At 50 logic ticks in 60 frames the floor is 1 in 5 passes (20 %), so
no pass overruns a frame any more (M2.4b: 31 %).

### Checks (measured, C64 against `tools/view_ref.py`)

Draw list at $c610 identical in 7 states: start view, two PAL walks toward pillars, a turn
while moving, a long walk with several cell crossings, a state with a very near pillar (drawn
black, as view_ref), and an NTSC walking state. Screen top 9 rows identical in 2 of these
(4 pillars; 2 pillars at heading $FD). The heading
steps for 1000 ms of right: 36 (as before). Up for 2000 ms from the start moves 526 units
because a pillar slides the probe (collision unchanged, red border); not comparable with the
640-650 of an open path.

### Rejected or not built

- Pillar terms by multiplication of (rx, rz) offsets per pillar: about the same cost as the
  table lookups, 2 more multiplies.
- Per-heading tables for the player term: 4 more 2 KB-per-angle tables, memory too big.
- Incremental rotation of the pillar terms on a heading step: not exact, would change the
  rounding (jitter).
- In-place merge of the survivor list: not built, the pass is no longer the largest part.
- 25/30 fps or 50/60 turbo modes: out of scope.

### Open

- Zig-zag heading pass 9.8k plus redraw 6.5k stays near one frame on PAL (about 20k cycles).
  The remaining cost is the projection (about 600 cycles per projected pillar).
- tb_init adds about 0.5 s to the start (estimate); 24 KB RAM is now used by tables.

## M2.4d combined characters (two pillars sharing an edge cell)

Goal: where a nearer pillar's partial cell lands on a cell that already shows something, the cell
shows both pillars pixel by pixel (before: the nearer pillar took the whole cell and the farther
edge snapped by up to 3 pixels). Numbers: **measured (X64 IDE)** unless marked **estimate**; PAL
unless stated.

### How it works (`src/view.asm`: `draw_pillars`, `cmb`)

- Spare codes: 241..247 for VIEW_A, 248..254 for VIEW_B, counted from 0 at the start of every draw
  into that buffer (`CB_NXT`, `CB_END`), so the shown screen never changes under the viewer. A
  combined character is written to `VCHARSET + 8 * code` and, row reversed, to `CHARSET_F + 8 *
  code` in the same loop (the mirror shows the same code in the bottom half). Code 254 ends at $2fef.
- A cell needs combining when a pillar draws a partial cell (partial run at the left / right edge,
  partial fill in the top row) and the cell is not empty. Full-run full-height cells replace the cell
  as before; an empty old cell takes the new code as before (the inline test `lda (ZP_PTR),y / beq`).
- `cmb`: new = (old AND NOT mask) OR (shade AND mask) on the rows the nearer cell fills (mask = its
  run mask, rows from the cell bottom), old rows kept above them. If nothing of the old character
  remains (the nearer pixels hide it) the result is the plain nearer code and the spare slot stays
  free. If no spare code is left the result is the plain nearer code (the old rule): fallback.
- Reuse: a pair cache (old code, new code) -> result for the whole draw (64 entries, `CT_O/N/R` at
  $ca00..$ca7f, searched newest first). In the top row's body loop and down the rows below the
  edge cells, the last old code and its result are kept in zero page and reused without a call
  (the same pair repeats down a column).
- The draw order (and so the allocation order) is: pillar by pillar far to near, row by row from
  the top, in a row the right cell, the body cells right to left, the left cell. `tools/view_ref.py`
  does the same (`render()`).
- Redraw skip: unchanged. An equal draw list gives an equal picture including the combined
  characters of that buffer (they are only rewritten when the buffer is drawn again).
- Code and RAM: PRG 6750 bytes (M2.4c 6260), +490; the low code ends at about $1fbf (65 bytes below
  $2000, **estimate** from 6750 - 672 bytes of data tail). Zero page $a3-$b5, RAM $ca00-$cac7.

### Python reference (`tools/view_ref.py`)

`screen(dl, buf)`, `render(dl, buf, spare_cap)` (codes, combined characters, statistics),
`combined_chars()`, `pixels(screen, combined)` and `ideal_pixels(dl)` (exact per pixel picture, far to
near, 160 x 72 per half). The CLI prints the screen and the combined characters; the 8th argument is
the buffer (0 = A, 1 = B).

- Match: `pixels(screen) == ideal_pixels(dl)` for every state without spare-code overflow:
  12000 random states (uniform position, heading, fraction, both buffers) 0 mismatches; two random
  walks (4000 and 15000 steps, forward and turning, both buffers) 0 mismatches.
- Spare codes needed (allocations of an uncapped run): uniform random states 12000: 0 codes in
  76.5 % of the states, 1: 2.7 %, 2: 17.0 %, 3: 0.7 %, 4: 2.5 %, 5+: 0.6 %, maximum 8 (4 states =
  0.033 % overflow of 7 codes). Random walk 15000 steps: 0: 72.6 %, 1: 2.3 %, 2: 16.8 %, 3: 0.8 %,
  4: 3.1 %, 5: 0.2 %, 6: 0.4 %, 7: 0.04 %, 8: 0.05 % (7 states = 0.047 % overflow); the walk of 4000
  steps needed at most 6. So the fallback is rare (estimate: about 1 pass in 2000).

### C64 against Python (measured, X64 IDE)

Compared: the draw list, the 9 top rows of both buffers, the combined characters at $2f88.. and
their flipped copies at $2788.., the mirror rows 11..19 where noted. All equal (0 mismatches):

| State (X, Z, heading) | System | Spare codes (need / used in the screen) | Notes |
|---|---|---|---|
| $8080 $8080 H $4d (77) | PAL | 1 / 1 (A 241, B 248) | light pillar over a far one, first version |
| $8080 $8080 H $4e (78) | PAL | 2 / 2 | final build |
| $7f82 $8151 H $d1 (209) | PAL | 4 / 2 (A 243, 244; B 250, 251) | three pillars in one cell column, mirror rows checked, both buffers |
| $7f8c $8149 H $cf (207) | PAL | 4 / 2 | final build; same state with the spare codes cut to 2 (temporary test): fallback 2, Python `spare_cap = 2` equal |
| $8080 $8080 H $4c (76) | NTSC | 1 / 1 | |
| $7f82 $8151 H $cf (207) | NTSC | 4 / 2, mirror rows checked | |

(The earlier states were taken on builds before the last speed-ups of `cmb` and the quick paths;
the final build was re-checked in H 78 and H 207.) A state without any shared cell is the normal
case of the walks above (about 3 in 4 states) and the draw list and screen matched in every one of
them.

Captures (PAL, a light pillar sliding over a farther dark one, H $4e, $51, $54; NTSC, a near black
pillar over a far one, H $cf, $d1, $d3, $d4): the edge moves smoothly, no stray cells, no flicker.

### Cost (CIA probe, IRQ time included, probe and counters removed again)

The probe timed the old `draw_pillars` (copy of the M2.4c code, run into the cleared buffer) and
the new one on every redrawn pass, on the same draw list. PAL, scenario of the meter below (turn
3 s, forward 4 s), 343 draws, cycles per `draw_pillars` call:

| Draws | n | M2.4c routine | M2.4d | difference |
|---|---|---|---|---|
| no cell shared | 256 | 1202 | 1629 (max 3375) | +427 |
| shared, no spare code needed (hidden / cached) | 21 | 1885 | 4467 (max 6535) | +2582 |
| shared, spare codes built | 66 | 2012 | 4287 (max 8006) | +2275 |
| all | 343 | 1399 | 2314 | +915 |

(First version, before the cheaper empty tests and quick paths: no share +1172, shared about +2.5k.)
A combined character costs about 600..800 cycles (**estimate**, from the numbers above: 8 rows of
about 46 cycles plus the lookup and the bookkeeping); the walks need about 0.8 of them per pass on
average (Python, random walk). Shared passes are about 25 % of the passes of this scenario.

### Frames per pass (HUD meter and histogram, no probe, same scenario as M2.4c)

PAL (M2.4c: 50 passes/s and no 2-frame pass in every phase):

| Phase | passes, frames | passes/s | 2-frame passes |
|---|---|---|---|
| b turn 3 s | 152, 152 | 50.0 | 0 (0 %) |
| c forward 4 s | 198, 201 | 49.3 | 3 (1.5 %) |
| d zig-zag 8.4 s | 403, 422 | 47.7 | 19 (4.7 %) |

NTSC (floor 20 %, M2.4c 19.5 % / 19.7 %):

| Phase | passes, frames | passes/s | 2-frame passes |
|---|---|---|---|
| b turn 3 s | 150, 180 | 50.0 | 30 (20.0 %) |
| c forward 4 s | 197, 239 | 49.5 | 42 (21.3 %) |
| d zig-zag 8.4 s | 407, 503 | 48.5 | 96 (23.6 %) |

So M2.4d costs a few passes one more frame in the busiest phases (PAL zig-zag 4.7 %, NTSC 4 points
over the floor); trajectories differ from run to run (a few percent), but PAL had none at all
before. Speed: right 1000 ms = heading $25 (37 steps, input timing +-1); up 2000 ms after it from
the start = X $8080 -> $8280, Z $8080 -> $8210 = 650 units (open path).

### Not done / ideas

- A cache of combined characters that survives the draw (keyed by static old code and new code,
  slots assigned by use) would skip most builds while pillars slide; not built (the picture would
  depend on the history of draws, which makes the Python check much harder).
- The row loop of `cm_miss` (8 rows, about 46 cycles each) could be specialised for a fully
  filled nearer cell (rows below the top row, the common case), about 10 % of a build (estimate).
- Cheaper no-share path: skip the empty-cell tests of a pillar whose columns do not meet those of any
  earlier pillar (needs the old plain loops as a second copy: about 230 bytes, 65 left below $2000).

## M2.4e memory layout: VIC data in bank 3

All VIC data moved to bank 3 (`$c000-$ffff`) and the tables that were at `$c000-$cacf` moved down
by `$0c00` to `$b400-$becf`; the full map is in `docs/MEMORY.md` and `main.asm`. Only constants,
the bank switch (`$dd00` bits = `%00`, done just before `irq_init`) and the table addresses
changed; the PRG is still 6750 bytes (measured, X64 IDE build), 0 errors, 0 warnings. Code room is
now `$1fc0-$3fff` (8256 bytes; it was 65 bytes below `$2000`).

Method notes in the older sections that name `$c610`, `$c680`, `$2f88`, `$2788`, `$3000/$3400`
refer to the old layout: draw list `$ba10..`, histogram `$ba80..`, combined characters `$ef88..`
(flipped `$e788..`), screens `$c000` (A) / `$c400` (B).

### Checks (measured, X64 IDE, C64 against Python)

- Start view (PAL, X $8080 Z $8080 H 0): draw list, top 9 rows and 5 mirror rows of buffer A equal
  `tools/view_ref.py`; all 241 static characters of `VCHARSET` equal the Python charset. `$dd00`
  read back `$94` (bank 3).
- PAL, H $69, X $8332 Z $7c41 (2 combined characters used per buffer): draw list, top 9 rows of
  both buffers, 5 mirror rows (buffer A), the combined characters (`$ef88`, `$efc0`) and their
  flipped copies (`$e788`, `$e7c0`) equal.
- All 241 flipped characters of `CHARSET_F` equal the reversed Python characters (read in two PAL
  runs, 128 + 113 characters).
- NTSC, H $57, X $85e2 Z $77f8: draw list and top 9 rows of both buffers equal.
- Self-test: the 8 products at `$b800` as expected; `HASH_OUT $b810` and `HASHZ_OUT $b910` equal to
  `tools/pillar_map.py` PX / PZ bytes (256 of 256 each).
- Captures PAL and NTSC: HUD text, colours, horizon and pillars look as before; no glitch or flicker
  seen in the captures (frame captures only, not a hardware check).

### Frames per pass (HUD histogram, no probe; scenario: turn 3 s, forward 4 s, zig-zag 8.4 s)

The zig-zag here is 600 ms up, then 600 ms left or right, 14 steps (a different trajectory from the
earlier sections, as trajectories always are).

| System, phase | passes | 2-frame passes | M2.4d |
|---|---|---|---|
| PAL turn | 144 | 0 | 152, 0 |
| PAL forward | 200 | 0 | 198, 0 |
| PAL zig-zag, run 1 | 396 | 30 (7.6 %) | 403, 19 (4.7 %) |
| PAL zig-zag, run 2 | 425 | 0 | |
| NTSC turn | 151 | 30 (19.9 %) | 150, 30 (20.0 %) |
| NTSC forward | 196 | 45 (23.0 %) | 197, 42 (21.3 %) |
| NTSC zig-zag | 412 | 95 (23.1 %) | 407, 96 (23.6 %) |

PASS/S reads 50 on the HUD in the PAL phases and 49-50 on NTSC. The two PAL zig-zag runs of the same
input differ (30 and 0 two-frame passes), so the spread is the trajectory; the code and its cycle
counts are unchanged (only constants moved) and the VIC bank does not change the CPU's cycles.

### Speed and collision (measured, PAL)

Right 1000 ms: heading $24 (36 steps). Then up 2000 ms in open space: X $8080 -> $8276, Z $8080 ->
$821f = 651 units (M2.4d: 650). From the start, heading 0, up 2000 ms: X $80d1, Z $8288 = 526 units,
the probe slides around the pillar ahead (as before: 526) and ends outside the pillars.

## M2.4f cheaper combining

Goal: win back the frame time M2.4d combined characters cost, picture unchanged. Result: **partly**.
The draw is 11 % cheaper than M2.4e on average (measured), but still about 30 % dearer than M2.4c;
PAL stays at 0-0.2 % two-frame passes in the meter scenario, NTSC stays at its 20-24 % floor.

### What changed (`src/view.asm`; allocation order and reuse rules are unchanged, so
`render()` in `tools/view_ref.py` is unchanged)

- **Overlap test per pillar.** The 40 cell columns form 8 groups of 5; `P_U` holds the groups already
  drawn, `P_OV = groups of this pillar AND P_U` (tables `dp_ge8`, `dp_le8`). `P_OV = 0`: the pillar
  uses the plain M2.4c fill (`dpf_*`). Estimate (Python, random states): 25 % of pillars take the slow
  path, 3.1 pillars a draw.
- **Edge flags on the slow path.** Only the bottom row cell of the left/right edge column says (the
  screen is the oracle) whether an earlier pillar covers that column; rows below the top row then use
  the plain loop when neither edge is covered (`P_LF`, `P_RF`, `P_BP`). Single-column pillars take the
  slow path only if `P_OV <> 0` and that cell is not empty.
- **`OA` table (`$bf00`).** Pixel union of every character. A full-height nearer cell hides the old one
  when `OA[old] AND NOT mask = 0`, without building anything; the new spare code gets
  `OA[new] = rest OR shade mask`.
- **Full-fill build loop (`cf_*`)**: 27 cycles a row, only the low byte of the slot address is patched
  (all slots are in page `$ef`); the general loop stays for top-row partial fills (`cm_gen`).
- Shade pixel byte by table (`dp_sht`) instead of a subroutine.

### Cost (measured, X64 IDE, on-C64 CIA probe, 200 random states x 2 buffers; average cycles a draw, jsr/rts removed)

Probe: PAL seed 1, NTSC seed 2 (video modes differ only in the states, the CPU cycles are the same).
Class 0 = no shared cell, 1 = only hidden or cached cells, 2 = spare characters built.

| | class 0 | class 1 | class 2 | mix average (PAL) |
|---|---|---|---|---|
| PAL n | 298 | 22 | 80 | |
| M2.4c | 1682 | 2572 | 2676 | 1930 |
| M2.4d/e | 2107 | 4811 | 5015 | 2837 |
| M2.4f | 1879 | 3806 | 4524 | 2514 |
| NTSC n | 304 | 10 | 86 | |
| M2.4c | 1678 | 2500 | 2849 | |
| M2.4d/e | 2094 | 4317 | 5192 | |
| M2.4f | 1868 | 3312 | 4712 | |

Maximum draws (PAL): 8294 (M2.4f), 8591 (M2.4d/e), 5009 (M2.4c). The new draw gave a byte-identical
result to M2.4d/e (screen top 9 rows, combined characters, flipped copies, cache count, next code) in
all 800 draws of both runs (mismatch 0). The gain per single step was not measured separately; only the first build (overlap test, `OA`, full-fill
loop: 1913 / 3852 / 4435) and the final build above were. The edge flags and plain-rows shortcut added
little (class 1 and 2 did not improve).

### Dropped
- Testing only rows up to the deepest earlier pillar (`P_RR`): no gain, +100 cycles.
- Persistent pair cache across draws: not done (would make the result depend on history, the oracle
  would need the whole draw history).
- Clear and mirror untouched.

### Where the cost still sits
With `cmb` replaced by a plain store the draws still cost about 3300 (class 1) / 3450 (class 2): the slow
path (flags, top-row tests, per-row flag tests) is about +750 over M2.4c per shared draw. The remaining excess over M2.4c is +200 (class 0), +1300 (class 1), +1800 (class 2).
Not tried: 16 column groups (false positives 25 % -> 22 %), 2x unrolled `cf_row`, lazy per-column tests.

### Checks (measured)
- Python: `pixels() == ideal_pixels()` on 10000 random states, both buffers: 19994 equal, 0 different,
  6 draws with spare-code overflow skipped.
- C64 against `tools/view_ref.py` byte for byte (draw list, top 9 rows, combined characters and flipped
  copies): NTSC 2 states with shared cells (2 combined characters each, both buffers), PAL 1 state with 5
  pillars and 4 combined characters (both buffers), PAL 1 state with 6 pillars and 2 combined characters
  (the shown buffer; the other buffer held the previous pass), and the fallback path with the spare codes
  temporarily capped to 0 (`render(..., spare_cap=0)`, 5 pillars, 2 overflows, both buffers; the cap was
  then removed). Mirror rows not re-read (the mirror code is unchanged). No state had three pillars in a
  single column; the bench covered random states with up to 10 spare codes needed.

### Frames per pass (HUD histogram, no probe; turn 3 s, forward 4 s, zig-zag 8.4 s = 600 ms up / 600 ms left or right)

| System, phase | passes | 2-frame passes |
|---|---|---|
| PAL turn, run 1 / 2 | 151 / 151 | 0 / 0 |
| PAL forward, run 1 / 2 | 204 / 201 | 0 / 0 |
| PAL zig-zag, run 1 / 2 | 423 / 427 | 0 / 1 (0.2 %) |
| NTSC turn | 149 | 30 (20.1 %) |
| NTSC forward | 199 | 39 (19.6 %) |
| NTSC zig-zag | 405 | 98 (24.2 %) |

NTSC was run once (not twice). M2.4c: PAL 0 %, NTSC about 19.6 %; M2.4e: PAL zig-zag 0-7.6 %, NTSC 20-23 %.

### Speed and collision (measured, PAL)
Right 1000 ms: heading $25 (37 steps). Up 2000 ms in open space: X $8080 -> $8280, Z $8080 -> $8210 = 650
units. HUD PASS/S 50.

### Build
7285 bytes PRG (data tail included), 0 errors, 0 warnings; the
probe build was 9027 bytes and has been removed.

## M2.4g smooth turning

### Problem and idea
The view used only the integer heading (256 steps a turn, 3.4 px a step at the view centre). TURN_RATE
is 187/256 = 0.73 step per tick, so the picture jumped 3.4 px on most ticks and stood still on about
27 % of them (HEAD_F was ignored by the view). Now HEAD_F rotates every surviving pillar by
d = HEAD_F/256 * 2 pi/256 (max 0.0245 rad): lat' = lat - depth*d, depth' = depth + lat*d.
Both products come from two small square tables (`a*d` as `((a+G)^2 - (a-G)^2)/4`, G = d * 2048 rad
in 0..50), applied inside `bv_project` after the normalisation (see the header of `src/project.asm`).
No new reciprocal tables (n = -2 and n = 4 never occur: 1.5M random states, Python). Per-heading
tables and the cached pillar terms stay valid for the integer heading; the cost lands only on the
projection of the surviving pillars. Culls, colour and the depth key use the unrotated depth.

The heading tables are now built from a 16-bit sine (`src/sin16tab.inc`, 640 bytes): with the 8-bit
sine the rotation worked, but the sine rounding showed as uneven steps (Python: max step error 2.61 px,
evenness 4 px, mean 0.473; 16-bit: 1.41 / 2 / 0.394). `update_player` walks along the heading
interpolated with HEAD_F (speed unchanged), otherwise the view would look up to 1.4 degrees ahead of
the walk direction (about 7 px/s drift at depth 150, estimate).

### Turning evenness (Python oracle, `tools/jitter_check.py ... turn`, 16000 states x 2 directions, 3.44M edge steps)
| | M2.4f | M2.4g |
|---|---|---|
| max error of the step vs the ideal step | 4.33 px | 1.41 px |
| mean step error | 1.514 px | 0.394 px |
| edge reversals | 0 | 0 |
| ticks where an edge within 40 px of the centre does not move although the continuous step is >= 1 px | 26.9 % | 0.0 % |
| largest change of step between two ticks | 8 px | 2 px |
| pillar width step error | 4.18 | 2.07 |

These are Python numbers (same maths as the C64, which matches the oracle byte for byte, below).
Per-tick evenness was not measured on the C64 itself.

### Walking (Python, `tools/jitter_check.py ... walk`, all 256 headings, 4 lateral offsets, both directions)
| | edge error | width error | half error | edge reversals | width reversals |
|---|---|---|---|---|---|
| M2.4f (reference table sine) | 1.20 | 1.83 | 1.07 | 0 | 21 |
| M2.4g, HEAD_F = 0 (table) | 1.29 | 1.91 | 1.00 | 0 | 197 |
| M2.4g, HEAD_F in {0,37,90,140,200,255} (true sine) | 1.32 | 1.92 | 1.08 | 0 | 818 |
| M2.4g view with exact-sine movement (test only) | 1.20 | 1.87 | 0.96 | 0 | 0 |

The extra width reversals come from the 8-bit-sine walk direction being up to about 0.2 degrees
off the precise view axis (the view maths alone is as good as M2.4f). Edge errors grow by at most 0.12 px.

### HEAD_F = 0 against M2.4f
Not identical, because of the 16-bit sine tables (rounding): 300k random states, 62562 pillars visible in
both: 28262 identical, 30930 differ by 1 px, 50 by 2 px, 1 by 3 px; 244 pillars have another cull
result (at the boundaries). Python.

### Cull proof
`tools/gen_cullarc.py` `check`: 24,000,000 random states with random HEAD_F, 4,300,900 visible
pillars: 0 dropped by the lateral cull, 0 outside their arc. `cullarc.inc` and the pass-cull thresholds
are unchanged (Python).

### Checks (measured, X64 IDE; C64 against `tools/view_ref.py` byte for byte: draw list, top 9 rows of both buffers, combined characters)
- PAL start, HEAD_F 0: PASS (draw list `l 03 40, r 0e 56, half 17 2e`).
- PAL, X $8080 Z $8080, HEAD_F $b9 (right 530 ms): PASS.
- PAL, X $817a Z $8309, HEAD_F $62 (up, left, up): PASS.
- PAL, same place, HEAD_F $d6 (right 560 ms): PASS, mirror rows of both buffers checked too.
- PAL, start position, HEAD_F $a8 (right 2.4 s): PASS.
- PAL, start position, HEAD_F $44, shared cells (2 combined characters in each buffer): PASS.
- PAL, start position, HEAD_F $bf (left 3.8 s), shared cells: PASS.
- NTSC, start position, HEAD_F $89 and $fd: PASS (full compare).
No mismatch in any state. Not checked on the C64: the spare-code overflow path, mirror rows in all
states (one state only).
Edges while turning right on the C64 (NTSC, 60 ms holds, six reads): the smallest left edge went
90, 82, 72, 67, 62, 52: one direction, no reversal. The holds are not locked to ticks, so this
shows the direction only, not the per-tick evenness. Captures PAL and NTSC while turning: no stray cells,
no flicker seen (a very near pillar is black, as before).

### Cost (measured, X64 IDE, PAL, CIA probe around `build_view`, probe removed again; average cycles of a pass that rebuilt, IRQ included)
| | M2.4c (last probe table) | M2.4g |
|---|---|---|
| walking (up 4 s, n = 200) | 4321 | 4999 |
| turning (right 3 s, n = 151) | 6925 | 6800 (max 9723) |

The baseline is the last probe table (M2.4c); M2.4d-f did not change `build_view`, but the baseline
was not re-measured. Walking costs about 16 % more (rotation on every projected pillar, about 150
cycles each, estimate). Turning costs about the same on average: about 27 % of the ticks (no
integer heading change) now only redo the projection. The walking maximum was not read (the probe
slot was overwritten by HUD text). Start-up (`tb_init` with the 16-bit sine plus `rot_init`): estimate
0.7M cycles (was about 0.5M), not measured.

### Frames per pass (HUD histogram, no probe; turn 3 s, forward 4 s, zig-zag 8.4 s = 600 ms up / 600 ms left or right)
| System, phase | passes | 2-frame passes |
|---|---|---|
| PAL turn, run 1 / 2 | 151 / 152 | 0 / 0 |
| PAL forward, run 1 / 2 | 198 / 198 | 3 (1.5 %) / 2 (1.0 %) |
| PAL zig-zag, run 1 / 2 | 429 / 419 | 2 (0.5 %) / 8 (1.9 %) |
| NTSC turn | 150 | 30 (20.0 %) |
| NTSC forward | 199 | 43 (21.6 %) |
| NTSC zig-zag | 423 | 85 (20.1 %) |

M2.4f: PAL 0-0.2 %, NTSC 20-24 %. NTSC is at its usual floor (NTSC was run once). PAL now has a few
two-frame passes in forward and zig-zag (0.5-1.9 %): a small measured regression from the extra cost
of walking passes. PASS/S reads 50 on the HUD.

### Speed and collision (measured, PAL)
Right 1000 ms: HEAD_F $86 (the step count was not read; the walk direction that follows,
atan2(507, 405) = 51.4 degrees, fits 36.5 steps of 1.406 degrees). Up 2000 ms in open space:
X $8080 -> $827b, Z $8080 -> $8215 = 650 units (M2.4f: 650). From the start, up 2000 ms:
X $80d1, Z $8288 = 526 units, the probe slides around the pillar ahead (as before).

### Build
8309 bytes PRG (data tail included; was 7285: the 640-byte `sin16tab.inc` and the rotation code),
0 errors, 0 warnings. The probe build was 8458 bytes and has been removed (`src/probe.asm` deleted,
the two probe edits of `main.asm` reverted).


## M2.4h walking and turning together

The real Ultimate showed PASS/S falling to 39. All earlier tests pressed one direction at a time;
walking and turning together (input class 3 of the histogram) is the worst case: the heading
changes, so the cached pillar terms are rebuilt, and the walk moves every pillar too.

### Test method: two directions at once
Temporary hook in `read_input` (removed again, nothing of it is in the build): fire = up + left
(up + right every other 128 reads, about 2.5 s), and on the first read the player state is set from
a table (default = the start state). Input script: `input_sequence` fire for 2000 + 2000 + 2000 +
2000 + 1700 ms (one call lasts at most 10 s). Read the histogram (72 bytes at `$ba80`) after the
run; class 3 = indices 24..31 (low) and 56..63 (high). A temporary CIA probe (`src/probe.asm`, also
deleted) split a pass into: input and meter, `update_player`, scan, player term, pillar terms,
projection and insert, `redraw_prepare`, flip wait, clear, draw, mirror, HUD. The probe costs about
95 cycles a mark and about 1.7k a pass, so its percentages are higher than the real ones.

### Before (measured, X64 IDE, PAL, class 3, probe build, 417 passes, cycles per pass, probe overhead included)
| Part | average | slowest pass |
|---|---|---|
| input + meter | 2525 | |
| update_player | 1874 | |
| scan | 184 | |
| player term | 1407 | |
| pillar terms (rebuilt every heading step) | 2451 | 4680 |
| projection + insert | 4796 | 9230 |
| redraw_prepare | 610 | |
| clear | 1648 | |
| draw | 2988 | |
| mirror | 2516 | |
| HUD + tail | 672 | |

Work without idle and wait: average 19.1k, slowest pass 32.0k cycles (a PAL frame has 19656, of which
about 1.6k go to badlines and IRQs). Without the probe the coordinator measured 23 two-frame passes
of 353 (6.5 %) on PAL (X64 IDE), against 0 % turning alone and 1 to 1.5 % walking alone.
Python cost model (random states, 16.5 pillars in the list, 6.4 terms survivors, 3.5 projected):
the pillar terms cost about 345 cycles per survivor, the box clear and mirror about 2.85k together.
The slowest probed pass (32.0k) had a terms rebuild, many projected pillars and a big redraw at once.
A Python ranking of the worst stretches along a curved walk and a drive to that spot was not done;
the hook walk (alternating left and right arcs from the start) was the worst path measured.

### What was changed
1. Base-heading hysteresis (`src/project.asm`, `bv_head` in zero page `$d0`). The cached pillar terms,
   the heading table pointers, the player term sin/cos and the arc cull use a base heading `b`; the
   view is the base rotated by a signed offset s = (heading - b) * 256 + HEAD_F in [-256, 255], so
   G is signed (-50..50): G = sign(s) * (((|s| * 201) >> 8) + 2) >> 2. The terms stay valid while
   heading + HEAD_F / 256 lies in [b - 1, b + 1); otherwise the base moves 2 steps in the turning
   direction (a far jump takes the heading). Terms are rebuilt about every 2nd heading step instead
   of every step. Rotating by atan(d) with scale (1 + d^2 / 2) is a depth/size error of 0.12 % at most.
   The arc table of the cull (`src/cullarc.inc`, `tools/gen_cullarc.py`) was widened (WIDEN 3) for
   the signed window. Cull proof (Python, 28 seeds x 500k = 14M random states): 2 510 395 visible
   pillars, 0 lost to the lateral cull, 0 lost to the arc. Oracle: `tools/view_ref.py`
   `build_view(..., base)`.
   Win: terms 2451 -> 1880 cycles on average (measured, probe build).
2. HUD digit cache (`hex_out` skips a digit pair that has not changed; `hx_force` for the first
   draw): HUD + tail 672 -> 614 cycles (measured, probe build).
3. Redraw per pillar instead of one box (`src/view.asm`): each buffer keeps two saved lists (slot
   0/1) and `redraw_prepare` leaves the old list in the other slot. `clear_old` clears the rectangle
   of every pillar of the old list (both halves), `draw_pillars` draws as before, `mirror_new` copies
   the rectangle of every pillar of the new list. Python model (mean over curved walks): clear +
   mirror 913 + 848 cycles per pass against 1104 + 1743 for the one box. Measured (probe): clear
   1631 -> 1591, mirror 2515 -> 2162. The picture is byte identical (below).
4. `update_hud` moved before the flip wait (it writes the HUD screen, not the hidden view screen), so
   it runs in time that was waiting anyway.

### After (measured, X64 IDE, probe build, class 3, PAL, 1463 passes)
Average work 17.4k (was 19.1k), slowest pass 28.8k (was 32.0k). The probe marked 3.6 % two-frame
passes (15 % in the first probe run, 11.2 % after items 1 and 2). NTSC (probe build): 26.1 %.

### Frames per pass (HUD histogram, no probe, X64 IDE, final build)
| System, class | passes | 2-frame passes |
|---|---|---|
| PAL, 3 (walk + turn, hook; 10 s only) | 510 | 3 (0.6 %): TOO SHORT, the 60 s walk gives 2.4 %, see round 2 |
| PAL, 1 (up, 4 s) | 208 | 0 |
| PAL, 2 (right, 3 s) | 157 | 0 |
| NTSC, 3 | 394 | 91 (23.1 %) |
| NTSC, 1 | 210 | 42 (20.0 %) |
| NTSC, 2 | 158 | 32 (20.3 %) |
| NTSC, 0 (idle) | 489 | 97 (19.8 %) |

Before (coordinator, no probe, PAL class 3): 23 of 353 (6.5 %). NTSC sits on its usual floor of
about 20 % (one frame in six has no logic tick); class 3 is 3 points above it. Not done: each path
twice (every row above is one run), the lowest PASS/S of a one-second stretch (the histogram holds
no per-second minimum; the HUD value was not read during the run), and a before run without the
probe on the same path.

### Picture check (measured, X64 IDE, final build)
`cmp_c64` (scratch script over `tools/view_ref.py`) compared draw list, top 9 rows of both view
buffers, bottom 9 rows (mirror) and combined characters with the oracle after curved walks:

| System | state | base | combined characters | result |
|---|---|---|---|---|
| PAL | PX $7727.8b PZ $832c.76, heading $e5, HEAD_F $b4 | $e5 | 2 | all PASS (probe build with the same redraw code) |
| PAL | PX $7e67.8d PZ $839a.22, heading $a0, HEAD_F $4f | $a1 (o = -1) | 0 | all PASS (bottom rows 6-8 assumed empty, not read) |
| NTSC | PX $89bc.68 PZ $7a5e.8d, heading $23, HEAD_F $10 | $23 | 0 | all PASS |
| NTSC | PX $8d84.3e PZ $7894.e0, heading $51, HEAD_F $d0 | $51 | 2 (shared cells) | all PASS |

One more PAL state (PX $7dc2, o = -1, 4
pillars) passed with the build before item 3 (draw list and top rows only). So 4 states with the final
redraw code, 2 on NTSC: fewer than the 6 asked for. "Right after a cell crossing" was not hit on purpose
(every state comes after a walk over several cells). The hysteresis list equals a full rebuild by
construction (the terms are a pure function of the base heading) plus the cull proof above; a
separate Python long-walk comparison of an incremental against a full rebuild was not written.
Capture (PAL, after a curved walk): clean picture, no stray cells (one capture; no NTSC capture, none
during the motion: `input_sequence` blocks).

### Jitter (`tools/jitter_check.py new 1 turn 1500`; the turn mode now follows the base policy)
Turn: max edge step error 1.42 px (M2.4g 1.41), mean 0.394 (0.394), 0 reversals, stall 0.0 %, width
step error max 1.88 px. Walk mode (offset 0 only, unchanged): max 1.32 px, 0 reversals (M2.4g 1.32).
The walk with negative offsets was not added to the script.

### Speed and collision (measured, X64 IDE PAL)
From the start, up 2000 ms: X $80d1 (as before), Z $82a8 (M2.4g: about $8288; the wall-clock start of
the input differs by a few ticks). Right 1000 ms: heading $27 + HEAD_F $72 = 39.4 steps (M2.4g: about
36.5; the logic code is unchanged and the hold time of `input_sequence` varies, not repeated). Up
2000 ms in open space (650 units) was not repeated.

### Dropped / not done
- Plus or minus 2 step window (needs RQ/RD range extension, +200 cycles of abs handling).
- Triple buffering (no spare character codes, ticks are real-time).
- Projection unrolling, cheaper player term, cheaper `update_player` (estimated about 1.2k together; the
  "not needed at 0.6 %" was wrong, see round 2). The plain-fill column-major draw was built in round 2.
- Hook and probe are removed; the round-1 final build was 8882 bytes (end of the PRG $0801 + 8882 = $2ab3,
  data tail included), 0 errors, 0 warnings.


## M2.4h round 2: the 60 s curved walk (PAL, X64 IDE)

### Correction of round 1
The "0.6 % two-frame passes on PAL class 3" above came from a 10 s hook run (510 passes) that did not
meet the heavy stretches. The coordinator's 60 s hook walk (12 x 256 reads, up + left / up + right every
128 reads, round-1 final build): 62 one-second windows, 46 at 50 PASS/S, mean 48.8, minimum 36; class 3:
2 999 one-frame and 73 two-frame passes = 2.4 %, in clusters (measured, X64 IDE, PAL, no probe).
Slow seconds hold several or near pillars: below 47 PASS/S the mean was 3.6 drawn pillars, 17 columns,
102 cells (at 50: 2.5, 11, 57). Worst second of that run: start X $594E Z $99C4 heading $D1, 7 pillars,
29 columns, 171 cells, half height up to 72.

### What was built
`draw_pillars` writes the rows below the top row of every plain pillar column by column into BOTH halves
(unrolled `sta` pairs, entered at a patched `jmp`, 16 stores for 8 row pairs, `dca_jmp` / `dcb_jmp` in
`src/view.asm`), so those pillars need no mirror pass: only the top row cells are copied (`mirror_top`,
list `MT_LIST` `$4300`, count `MT_N` `$69`). Pillars drawn through the combined-character path
(`dpt_t`, `ds_go`) go into `MR_LIST` (`$4310`, count `MR_N` `$6b`) and are mirrored as a rectangle by
`mirror_new` as before. Single-column plain pillars use the same code (`dpf_rows`). The bytes of the
picture are unchanged (checked below).

Not built (no time left in the round): projection unrolling / inlined multiplies, cheaper player term,
cheaper `update_player`, skipping pillars that a nearer one covers completely, not clearing cells the
new picture overwrites (the slow path reads cell emptiness, so that would not be exact), keeping terms
rebuild, cell crossing and big redraw out of the same pass.

### 60 s walk after round 2 (measured, X64 IDE, no probe, same hook, 63 windows; walk 1 PAL reproduced twice)
| Walk | System | windows at 50 | mean | minimum | slowest stretch |
|---|---|---|---|---|---|
| 1 (game start state, as the coordinator's) | PAL | 48 of 63 | 49.14 | 33 | windows 53-55: 44, 33, 43 |
| 2 (start X $7a40 Z $6b90 heading $20) | PAL | 47 of 63 | 48.44 | 35 | windows 31-35: 42, 42, 38, 39, 45 |
| 1 | NTSC | 41 of 63 | 48.63 | 37 | scattered 41..47 |

Before (coordinator, PAL, round-1 build, walk 1): 46 of 62 at 50, mean 48.8, minimum 36. The mean rose by
0.35 and 2 more windows reach 50, but the MINIMUM DID NOT IMPROVE (33 against 36): the target of 49-50 as
the minimum is NOT reached. The path is not the coordinator's (a slower pass moves the player fewer ticks
per read, so the path depends on the build), so the two minima are not a like-for-like comparison. The
worst stretch of walk 1 (windows 53-55, X $5316..$51EB, Z $9985..$997A, heading $D1..$AC) is, by the Python
model (not measured on the C64): a cell crossing in Z ($98 -> $99) while turning at 36.5 steps/s, 6
pillars, 158 to 284 cells, half 72.

### Measured cost of heavy scenes (X64 IDE PAL, temporary CIA probe, about 1.7k per pass of probe overhead)
- From the start of a heavy scene X $CEC4 Z $96A1 heading $B7 (6.5 pillars, 208 cells average), first 50
  passes: average work 25.6k cycles (probe included), slowest pass 55.1k; 56 % of the passes over 18 432.
  Parts (average / slowest): update_player 3434 / 10189, terms 2546 / 5270, projection 6974 / 11608,
  clear 2236 / 6284, draw 5647 / 13465, mirror 1771 / 5358.
- Cold pass (first pass of a static 7-pillar, 421-cell, half-72 scene with 6 combined characters): 35.7k
  cycles: projection 9.5k, draw 12.9k, mirror 5.5k, terms 4.7k.
- The coordinator's worst spot X $594E Z $99C4 heading $D1 (3 pillars at that exact state): first 50
  passes average work 9.8k, slowest 18.3k, none over 18 432.
- A before/after of the SAME window does not exist: the "before" probe run (255 passes of a 5 s walk,
  average work 14.3k, clear 1477, draw 2682, mirror 898) and the "after" run (the first 50 passes of the
  same start, average work 9.8k, clear 653, draw 1322, mirror 422) cover different parts of the walk, so no
  gain in cycles is claimed from them. Python cost model (`sim4.py`, estimate): about 0.8k per heavy pass.

### Picture check on the final redraw code (measured, X64 IDE; scratch script over `tools/view_ref.py`)
Draw list, Fletcher sums of screen rows 2..19 (top and mirrored bottom half) of BOTH view buffers, and the
combined characters of both buffers, against the oracle with the same base. All PASS:

| # | System | state | base | pillars | max half | cells | comb. chars |
|---|---|---|---|---|---|---|---|
| 1 | PAL | static PX $CEC4.84 PZ $96A1.72 heading $B7 | $B7 | 7 | 72 | 421 | 6 |
| 2 | PAL | walk end PX $D250.6E PZ $9F84.87 heading $60 HEAD_F $D8 | $60 | 5 | 40 | 89 | 4 |
| 3 | PAL | walk end PX $CFC9.6A PZ $81F2.B7 heading $B9 HEAD_F $4E | $BA (o = -1) | 4 | 65 | 104 | 0 |
| 4 | NTSC | walk end PX $9E33.8C PZ $8575.C9 heading $13 HEAD_F $8A | $13 | 4 | 71 | 124 | 2 |
| 5 | NTSC | walk end PX $9F6D.B0 PZ $85FE.3D heading $20 | $21 (o = -1) | 4 | 36 | 63 | 0 |
| 6 | NTSC | walk end PX $9F6E.B0 PZ $85F8.3D heading $20 | $21 (o = -1) | 4 | 36 | 71 | 0 |
| 7 | NTSC | walk end PX $9EA2.B6 PZ $8573.5A heading $1D HEAD_F $C4 | $1D | 3 | 25 | 41 | 2 |
| 8 | PAL | walk end PX $5507.95 PZ $9705.F4 heading $D3 (probe build, same redraw code) | $D3 | 4 | 25 | 40 | 0 |

(State #7 first showed FAIL for the combined characters of buffer B because the dump was mistyped by
hand; re-read from the C64 it matched the oracle.) Only #1 is a heavy scene
(5+ pillars with half 72); #2 has 5 pillars but half 40. A state right after a cell crossing was not
obtained: the walks end at arbitrary points (#5 and #6 end just before a Z crossing). States are read
after 12 idle passes, so both buffers hold the final list.

### Proof over long curved walks (Python: 32 walks x 6 000 ticks, 153 701 passes of 1 or 2 ticks, 61 002
base moves, 0 far jumps, random left / right / up segments)
(a) the survivors of the arc cull at the base (`src/cullarc.inc`) projected at (base, s) give EXACTLY the
list of `view_ref.build_view(base=b)` in every pass: 0 differences in 153 701.
(b) the on-screen pillars of the base view against those of the exact heading (heading + HEAD_F / 256, no
base): the SET differs in 181 passes (0.12 %), always by one pillar. In a detail run of 8 walks all 44
differing pillars are borderline: 31 only in the base view, 13 only in the exact view; the edge is 1 px
apart at the screen limit (left 159 against 160, -1 against 0) or the near cut of the depth key flips. No
pillar is lost to the cull; the differences are 1 px roundings of the rotation at the border.

### Jitter, offset -1 (`JITTER_OFFSET=-1 python -I tools/jitter_check.py new 8 walk`, heading step 8)
Base b = heading + 1, s = -256 + hf, 312 832 ticks: max edge step error 1.27 px (offset 0: 1.27), 0
reversals (0), width step error max 1.88 (1.92), half height step error max 1.08 (1.08).

### Speed, turn rate, collision (measured, X64 IDE PAL)
Right 1000 ms from heading $00: $25.41 = 37.25 steps (first hold, about 51 ticks); right 1000 ms again:
$49.C7 - $25.41 = 36.52 steps. The logic rate is 187/256 a tick = 36.5 a second (estimate): unchanged;
round 1's 39.4 was a start-up sample of the hold time, not a different rate.
Collision: from the start, up 4000 ms (about 220 ticks): C64 X $80D1 Z $8506.D8; `tools/collide_ref.py`
(`U:200`) gives X $80D1 Z $8506: the same cell and offset (the wall-clock length of the hold differs by a
few ticks, the position is the same because the pillar stops the walk).
Captures (PAL, NTSC): clean pictures, PASS/S 50 shown on both.

### Status of the build
Hook and probe removed; the clean build is 9228 bytes by the IDE (end of the PRG $0801 + 9228 = $2c0d, data tail included) (0 errors, 0 warnings). Zero page `$5e`
(`RD_T`), `$69` `MT_N`, `$6a` `P_STOP`, `$6b` `MR_N`; lists `$4300-$431f`.

## M2.4i frame rate option (X64 IDE)

All numbers below are **measured (X64 IDE)** unless marked estimate. The real Ultimate was not touched.

### What was built
- **Pace.** `pace` = frames between two flips: 2 (half: 25 fps PAL / 30 fps NTSC) or 1 (full: 50 / 60).
  `irq_top` takes a pending flip only when `fr_since >= pace` (frames counted in the IRQ), and then sets
  `pass_go`. In half mode the main loop starts a pass only when `pass_go` is set, i.e. right after a flip, so
  a pass has two whole frames and the flips land 2 frames apart; after an overrun the next flip comes as soon
  as the picture is ready and the 2-frame cadence continues from there. In full mode (`pace_full` = `$ff`) the
  loop ignores `pass_go`: the same flow as before. Light scenes cannot run faster than the pace.
- **Ticks.** Logic stays 50 ticks a second. A half-mode pass covers 2 ticks on PAL; on NTSC the passes get
  2, 2, 1 ticks (every 6th frame has no tick). `MAX_CATCHUP` 8 is unchanged and still enough: a half-mode pass
  starts after a flip, so it finds at most the ticks of one flip interval (2-4 frames).
- **Turbo.** `start` writes `TURBO_D031` = `$04` (6 MHz, badline timing on) to `$d031` first thing, so the
  start-up work runs fast. After the start-up work `turbo_check` reads `$d031` back: `$ff` = no register
  (stock C64, C128 in C64 mode; nothing else is done, `$d030` is never written because on a C128 bit 0 means
  2 MHz and a blank VIC). Otherwise it measures the CPU with CIA 2 timer A (display off, a loop of 51 360
  CPU cycles; ticks = real 1 MHz clock; speed = round(51 360 / ticks)). Only the measurement counts: below
  2 MHz it waits half a second and measures again, up to 8 times (the Ultimate keeps 1 MHz for about 2.8 s
  after a reset through the REST API, c64hover HISTORY), then writes `$d031` = 0 and runs the stock path.
  Found: full rate and the turbo IRQ handlers. Not found: half rate and the 1 MHz handlers.
- **IRQ timing under turbo.** `irq_top` is the same code on both (everything new is before its raster wait).
  `irq_horizon` / `irq_hud` (1 MHz delay loops) are untouched; `vec_hz` / `vec_hud` (set by `turbo_check`)
  select `irq_horizon_t` / `irq_hud_t` instead: `$d021` as before, then poll `$d012` until the NEXT line and
  write `$d018` at once (about cycle 1-6 of that line, estimate; the window is cycle 56 to cycle 11).
  Other 1 MHz assumptions checked: `detect_video` and the start-up loops poll the raster, there are no cycle
  counts elsewhere; the only timed code is the three IRQs and `tu_measure`.
- **F1** (keyboard row 0, column 4, edge triggered): `scan_keys` in `read_input` after the joystick sample:
  `$dc00` = `$fe`, read `$dc01` bit 4, `$dc00` = `$ff` again. It toggles `pace` and redraws the label.
- **F3** (column 5, same scan): 1 MHz / turbo, only where turbo was found. It sets `speed_req`; `irq_hud` then
  calls `speed_apply` after the last split of the frame, which writes `$d031` and swaps the raster handlers
  together. The pace stays. All four combinations checked on PAL, both speeds at full rate on NTSC; X64 IDE
  reports the CPU at 6 and 1 MHz (measured, X64 IDE).
- **Joystick** sampled at 50 Hz in every mode: `irq_hud` stores one sample per logic tick in `joy_buf`
  (16 entries, index = tick number and 15) and `update_player` gets the sample of its own tick (`joy_tick`,
  src/input.asm). Before, all ticks of a pass used one sample, so at 25 fps a tap counted in pairs of ticks.
  Check (measured, X64 IDE, PAL): 8 taps of nominally 20 ms at 25 fps turned exactly 13 ticks, an odd number; the
  same script at 50 fps 9 ticks (the tool's hold times vary, so the two counts are not comparable).
  `scan_keys` drives `$dc00` too: the IRQ restores it from `kb_row`.
- **HUD** row 22, columns 24-36: "25 FPS 1 MHZ" etc.; the MHz value is the measured speed, rounded. The
  PASS/S meter and the histogram are unchanged.
- **Project machine**: C64 Ultimate, CPU optional, 6 MHz, badline timing on, turbo control
  U64/C64U Turbo Registers, changes at run time on (F3); palette, SIDs, Command Interface not used.
  For the stock path: Settings > Project machine > turbo "Not used" (tested), or no machine at all (tested).

### Results (X64 IDE, 60 s S-curve walk: up + left / up + right every 128 ticks, PASS/S logged per second)
| Video | Machine | Default | HUD | Windows | PASS/S min | mean | at the pace | Frames per pass (class 3) |
|---|---|---|---|---|---|---|---|---|
| PAL | stock | half | 25 FPS 1 MHZ | 60 | 23 | 24.97 | 58 of 60 (23 and 24 after one 3-frame pass) | 1: 2 (start), 2: 1779, 3: 6 |
| NTSC | stock | half | 30 FPS 1 MHZ | 64 | 25 | about 29.8 | 61 of 64 (29, 25, 26 in one heavy stretch) | 1: 2, 2: 1997, 3: 30 (1.5 %) |
| PAL | turbo | full | 50 FPS 5-6 MHZ | 60 | 50 | 50.0 | 60 of 60 | 1: 5884, nothing else |
| NTSC | turbo | full | 60 FPS 6 MHZ | 64 | 50 | 50.0 | 64 of 64 | 1: 3194, 2: 798 (the pass after each tick-less frame) |

- NTSC full: PASS/S is 50, not 60: a pass needs a pending tick and one frame in 6 has none, so only 50
  new pictures a second exist (the label "60 FPS" is the display rate). Half mode on NTSC gives 30.
- The measured speed in X64 IDE at "6 MHz" is about 5.5 effective (PAL: 9377 ticks for 51 360 cycles = 5.48,
  a later start showed 6; NTSC: 6): the emulated turbo CPU is slower than 6 x the PAL clock, so the HUD shows
  5 or 6 on PAL. A real Ultimate is not measured here.
- Pass work at 6 MHz (CIA timer, excluding the wait for the previous flip), the same walk: PAL 3402 passes,
  mean 2217 us, slowest 5773 us (probably the cold first pass); NTSC 3509 passes, mean 2230 us, slowest
  5774 us. A PAL frame is 19 656 us (NTSC 17 095): the slowest pass takes 29 % (34 %) of a frame. The heavy
  scene of M2.4h round 2 (55k cycles slowest at 1 MHz) would take about 10k us at this speed (estimate, not
  run).
- Flip cadence (half mode, PAL stock, the frame number of the last 256 flips): all 255 gaps are 2. After an
  overrun (the 3-frame passes above) the next flip comes one frame late and the gaps are 2 again. NTSC stock:
  246 of 255 gaps are 2, 8 are 3 (a stretch of 3-frame passes; an NTSC frame is 17 095 cycles, so 2 frames
  are 34k), one is the ring seam. Full mode, turbo: PAL all 1; NTSC 1 with a 2 every 6th frame.
- Unevenness of the NTSC half mode: the passes get 2, 2, 1 ticks, so every third flip moves the player (and
  the turn) half as far as the other two. Not quantified further, not judged by eye.

### Splits under turbo (same state, stock against 6 MHz)
Start state at rest (X $8080 Z $8080, 2-3 pillars), PAL and NTSC, captures compared pixel by pixel (scratch
script): every view pixel is identical (horizon and HUD edge included); the only differences are in the
pixel rows above the view (see below). Moving: the walk captures were looked at (and a mirror-symmetry
statistic gave the same scale of noise for stock and turbo), no wrong line seen; no pixel comparison of
moving states (they cannot be reproduced exactly).
Existing artefact, not from M2.4i (the captures of builds before it show it too): `irq_top` writes `$d018`
at line 64, so the last 2 pixel lines of text row 1 (lines 65-66) show character `$20` of the view charset:
two white lines above the view. Under turbo the write was not aligned to a line, so the start of the top
line jumped between frames (seen in captures). Fixed: `irq_top` now writes `$d018` in the window at the end
of SPLIT_TOP, as the horizon split does (delay loop at 1 MHz, poll under turbo). Captures, PAL and NTSC,
1 MHz and 6 MHz: no white line (measured, X64 IDE). Build with F3 and the joystick buffer: 10033 bytes.

### Picture against tools/view_ref.py (draw list, 9 top rows of both buffers, combined characters)
| State | Machine | Pillars | Result |
|---|---|---|---|
| PAL PX $80D1.00 PZ $8268.20 heading $00 | stock | 2 | PASS |
| NTSC PX $8127.12 PZ $8115.4C heading $22 base $23 | stock | 3 | PASS |
| NTSC PX $8130.9E PZ $811D.D4 heading $22 base $23 | turbo | 3 | PASS |
| PAL PX $7FC2.14 PZ $8152.08 heading $E2 base $E3 | turbo | 5, 4 combined chars | PASS |

### Speed and collision
Right 1000 ms from the start: PAL stock half $23 (35 steps), PAL turbo full $23, NTSC stock half $25 (37);
the difference is the length of the key hold. Up 2000 ms from the start: X $80D1 in both modes (the collision
column as before); Z $8268 (stock half) and $828E (turbo full), also hold timing; the pillar stop was not
reached. "Open space 650 units" was not measured.

### Not checked
Real Ultimate (turbo registers, the start-up delay, the `$d018` window at real turbo timing), badline timing
off, the retry loop of `turbo_check` (the emulator reports the speed at once), a stock-mode full-rate walk, a
C128.

## M2.5 near limit (the view right next to a pillar)

All numbers are **measured (X64 IDE)** for the C64 and **measured (Python)** for the checks in `tools/`, unless marked estimate.
The real Ultimate was not touched.

### What changed
- **Near limit.** `NEAR_D` 5 -> 2: depths from 32 units are projected (before: 80). Depth 32..63.99 units is a new normalisation, n = 4
  (D shifted left by 4 into 8192..16383). The half-width table of n = 4 cannot sit in the hw pages (`$48 + 2n` = `$50` is the sin
  table), so it is at `HW4_LO $fc00` / `HW4_HI $fd00` (512 bytes of the 1018 that were free; `$fe00-$fff9` = 506 bytes stay free).
  `rcp_init` fills it (one more shift of the same Q = 5R).
- **Ranges that had to follow.** The rotation lookup RD is indexed by the signed byte lh + G (G <= 50), so lh (high byte of the lateral)
  is clamped to +-77 (a visible n = 4 pillar reaches about +-78; the clamp error is negligible, below 1 px in the exact-geometry check).
  A rotation that would carry n = 4 to n = 5 (depth below 32 units) rejects the pillar; the least depth at which any part is visible at
  the collision distance is 41 units. The 16 bit c8 / hw / left8 / right8 need no change (n = 4 values are the same size as n = 3).
  The clip and the lateral cull `(d>>1)+(d>>3)+5` are unchanged. The arc cull table (`src/cullarc.inc`) is regenerated with `D0 = 30`
  in `tools/gen_cullarc.py` (rows 4-6 of both tables changed; mean arc fraction 0.378).
- **Collision.** `PLAYER_R` 56 -> 40, so `COLL_R` 96 -> 80; `src/colltab.inc` is 80 entries (the table `collide_ref.py table` prints);
  header text of `src/collide.asm` updated. The narrowest pair of pillars is 198.3 units apart: free width 38 units (was 6).
- **HUD label.** NTSC full rate showed `60 FPS`; `fps_tens` in `src/pace.asm` now gives 50 (the pass rate is 50, the logic is 50 ticks).
- **Size.** Clean build 10064 bytes (was 10033), 0 errors, 0 warnings (measured, X64 IDE).

### Visibility check (tools/near_check.py, exact geometry)
Random reachable states (position anywhere, any heading and fraction, both base offsets o = 0 and -1, centre distance from 78.5 units),
the pillar's exact screen interval (billboard 80 units wide, 140 px per unit of lateral / depth, 160 px view) against what the C64 rule
(`tools/view_ref.py` + the arc table) draws. A pillar counts as missing when at least 1 px of it is visible and it is not drawn.

| Rule | States | Visible >= 1 px | Missing >= 1 px | 0.5..1 px | < 0.5 px |
|---|---|---|---|---|---|
| new (NEAR_D 2, new arcs), 6 runs of 3.2 M, seeds 2, 11-14, 31 | 19 200 000 | about 1.358 M per run | **0** | 23-32 per run | 1225-1272 per run |
| old (NEAR_D 5, old arcs), the states of new seed 11 | 3 200 000 | 1 357 731 | 299 177 (22 %) | 1618 | 2806 |
| old rule, states reachable with the old COLL_R 96 (centre distance >= 94.6) | 3 200 000 | 1 323 144 | 114 045 (8.6 %) | 1444 | 2620 |

- The pillars below 1 px missing are screen-edge roundings only (the visible part is less than a column at x = 0 or 159).
- Smallest depth with a visible part: 41.0 units (exact), smallest depth drawn 40.9. The old limit drew from 78.6 / 78.7 units.
- Largest near edge error: 2 px against the exact geometry (5-13 states per 3.2 M above 1 px, none above 2 px); 1 px against the
  127/128-scaled geometry of the C64 world.
- Draw order: **not tested by a script.** Argument only: pillar centres are at least 198 units apart and a pillar is 80 units wide, so two
  pillars whose depth keys differ by less than one step (16 units) cannot overlap on the screen; the sort by key is the correct painter
  order. Two near pillars (state 1 below) were drawn byte for byte as the Python model.

### Edges up close (tools/jitter_check.py, true depth classes)
Per tick, integer edge change against the continuous change, same sampling as before (heading step 1, heading fractions 0, 37, 90, 140,
200, 255, `JITTER_OFFSET` 0 and -1). The ticks are now split by the true depth of both samples: far = both >= 80 units (the range of
M2.4), near = 45..80, n100 = 45..100.

| Case | Depth class | Max step error (px/tick) | Reversals |
|---|---|---|---|
| walk, offset 0 | far | 1.32 (code before M2.5: 1.32, identical) | 0 |
| walk, offset -1 | far | 1.34 (code before M2.5: 1.34, identical) | 0 |
| walk, offset 0 / -1 | near 45..80 | 1.30 / 1.29 | 0 |
| walk, offset 0 / -1 | 45..100 | 1.30 / 1.29 | 0 |
| turn (1488 states x 2 directions), distance 120..1100 | far | 1.42 (code before M2.5: 1.42) | 0, stall 0 % |
| turn, same states | near 45..80 | 1.31 | 0, stall 0 % |
| turn "nturn" (2992 states x 2, pillar 78..140 units away), ticks 45..100 | 45..100 | 1.57 | 0, stall 0 % |

The far numbers equal the numbers before M2.5 (the maths below 80 units is not used there). Ticks with a true depth below 45 units (a
pillar seen from the side at the collision distance; 608 ticks in 2992 states) reach 1.83 px/tick, also with 0 reversals; they are
not part of the claim.

### Collision (tools/collide_ref.py, copy of src/collide.asm and src/world.asm)
`tick()` now uses the interpolated sin / cos of `src/world.asm` (it used the integer heading before).
- `selftest`: one push leaves 79.56 units at least (COLL_R 80); the passes of `collide` do the rest.
- `walks 640 6000` (random joystick walks, 3 864 984 ticks): smallest true distance to a pillar centre 78.72, 0 ticks ended inside
  COLL_R - 1.5 (the old tolerance).
- `stuck 256 5` (65 536 runs: 256 positions x 256 headings, up held 120 ticks): 351 head-on stops (moved < 300 units; by design the
  player stops head-on and can turn away), 0 stuck (a stop counts as stuck only when turning 8 ticks and going up 120 ticks does not
  move it 300 units either). Smallest distance 78.64.
- `gaps`: 15 pillar pairs closer than 220 units, the narrowest 198.3, 208.0, 208.8 ...; 178 walks through the narrowest 40 pairs,
  178 passed, 0 failed.
- **C64 = collide_ref**: two 640 tick walks, PAL, X64 IDE (hook in `joy_tick`: up + right 40 ticks, up + left 40 ticks, 8 times; both
  walks touch pillars). The end position and fraction are equal in every byte.
  Walk A from `PX_F..PZ_H, HEAD_F, heading` = `9e 53 65 3d ff 80 00 10`: C64 and Python both `fe b3 6f a5 15 8b 00` (104 contact ticks in
  Python). Walk B from `91 5a 77 f7 ac 65 a0 70`: both `b1 f1 77 0f 53 56 a0` (54 contact ticks). Hook removed afterwards.

### C64 against tools/view_ref.py (draw list, 9 top rows of buffers A and B, combined characters)
Memory read through the IDE while paused and compared byte for byte. All PASS.

| # | Machine | State | Pillars | Depth keys | Notes |
|---|---|---|---|---|---|
| 1 | PAL | head-on, centre distance 82 | 2 | 5 and below | 2 near pillars |
| 2 | PAL | n = 4, HEAD_F $80 | 5 | 3 | n = 4 with a non-zero fraction |
| 3 | PAL | HEAD_F $c0 | 4 | 4 | |
| 4 | PAL | HEAD_F $30 | 6 | 3 | 2 combined characters in each buffer |
| 5 | NTSC | | 3 | 4 | 2 combined characters |
| 6 | NTSC | HEAD_F $a0 | 7 | 4 | 5 combined characters |
| 7 | PAL | distance 100, bearing 60 degrees, heading $44, HEAD_F $ff | 4 | 68, 52, 34, 22 | aimed at the lh clamp; no combined characters |

States 2-6 have a pillar below 80 units (5 states; 2 NTSC); states 2 and 4 are n = 4 with a non-zero fraction. The mirror rows were
compared for state 4 only (buffer A, 256 bytes, rows 11-17, equal to the reversed top rows). Whether the lh clamp was actually reached in
state 7 is not known.

### Capture series (frame_capture, PAL and NTSC)
From a head-on position 82 units from a pillar (it fills x 12..148) turning right step by step, heading $10, $1A, $22, $2A, $33, $38 (PAL):
the pillar's right edge slides left monotonically (about 115, 61, 19 px) and is gone at $38; it never vanishes while a part is on screen;
turning back to $33 gives the same picture. NTSC at heading $1E, $2C, $38 shows the same. The HUD reads `50 FPS` in PAL and NTSC.

### Speed (60 s S-curve walk, hook in `joy_tick`: 128 ticks up+left, 128 ticks up+right, from the start position)
Windows are the HUD windows (PASS/S, 50 ticks); the first window of a run is cut short by the script start and is dropped. Frames per
pass come from the class-0 histogram of the frame meter (`$ba80`).

| Machine | Rate | Windows | Min | Mean | Passes (frames per pass) |
|---|---|---|---|---|---|
| PAL 6 MHz | full | 62 | 50 | 50.0 | 3138 x 1 frame |
| PAL 1 MHz | half | 63 | 25 | 25.0 | 1550 x 2 frames |
| NTSC 6 MHz | full | 62 | 50 | 50.0 | 2477 x 1 frame, 619 x 2 frames (the pass after a tick-less frame) |
| NTSC 1 MHz | half | 61 | 25 | 29.8 | 1836 x 2 frames, 23 x 3 frames (57 windows at 30, 4 below) |

Before M2.5 (PAL 1 MHz half): min 23, 58 of 60 windows at 25. A first PAL half run had 64 windows at 25 and then 6 windows at 50; the
cause is not known (it ended with my wait and the pause), the repeat above has none.

Walk that keeps sliding along a pillar (PAL 1 MHz half; state `9e 53 65 3d ff 80 00 10`, a pillar about 82 units ahead; up + right 40
ticks, up + left 40 ticks, repeated, the collision slides along it): 63 windows, min 18, mean 24.6, 57 windows at 25 and 6 below (24, 22,
23, 20, 18, 18); 1524 passes of 2 frames and 51 of 3 frames (2.03 frames per pass). Turning in place beside the same pillar (40 ticks
right, 40 ticks left): PAL 1 MHz half every window 25, NTSC 1 MHz half every window 30.

### Not done or not checked
- The real Ultimate (the user's machine).
- The sliding walk at 6 MHz full rate, and the sliding walk on NTSC (not measured).
- Mirror rows for states other than 4; the lh clamp path was not shown to be reached on the C64.
- The draw order by script (argument only).

## M2.7 longer view with turbo

Goal: a view radius of 7 cells with turbo (4 cells at 1 MHz as before), F3 stepping through the turbo speeds, correct at any
speed from 1 to 64 MHz. All numbers are measured in X64 IDE (PAL and NTSC profiles) unless marked estimate or simulation.

### What changed
- Radius is chosen at run time in `build_view` from `turbo_on` (`bv_lturbo`, `view_r`, `view_n`, `win_off`). A change sets the
  radius and rescans the whole window in a pass of its own; the draw list stays until the next pass.
- Radius 4 keeps the full 9 x 9 square, radius 7 is the circle a*a + b*b < 64 (193 of 225 cells, row half widths 3 5 6 6 7 7 7 7 7 7 7 6
  6 5 3). The cell part of depth and lateral stays below 2048 units, so the 16 bit sums (units * 16) cannot wrap for any listed pillar;
  a pillar beyond that wraps and is rejected by the `bmi` depth test or the lateral cull (a wrapped lateral always gives |lh| >= 111
  against a cull bound of at most 83). A full 15 x 15 square would not fit the 64 entry list (at least 63 pillars); the circle peaks at 57.
- Tables: reciprocal table moved to `$3e00/$3f00`, new half-width table n = -2 at `$4400/$4500` (depth near 2048 units can need it),
  arc table 15 x 15 (450 bytes), RS tables 15 entries a heading, row tables `rw_*` (96 bytes). See `docs/MEMORY.md`.
- Pace: F3 steps 1 -> 6 -> 12 -> 24 -> 48 -> 64 -> 1 MHz, but only speeds that `turbo_check` measured at start are offered (candidates 12,
  24, 48, 64 are tested; a candidate counts when the measured MHz is within 1/8 of nominal). X64 IDE caps `$d031` at 6 MHz, so
  here the list is 1 and 6 only; the 12..64 entries could not be run.
- Build: 10796 bytes (was 10064), ends at `$322c`, 0 errors, 0 warnings.

### `$d031` speed indexes (source: X64 IDE Help topic c64-ultimate and `generated/c64u.inc` `X64_C64U_MHZ_*`, both agree)
1 MHz 0, 2 MHz 1, 3 MHz 2, 4 MHz 3, 6 MHz 4, 8 MHz 5, 10 MHz 6, 12 MHz 7, 14 MHz 8, 16 MHz 9, 20 MHz 10, 24 MHz 11, 32 MHz 12,
40 MHz 13, 48 MHz 14, 64 MHz 15. Bit 7 (badlines off) is never set. The Help says the resident C64 in X64 IDE supports 1, 2, 3, 4 and 6
MHz only and `$d031` reads back capped at 6 MHz.

### Why 12 to 64 MHz should work (reasoning, not tested)
- Every raster poll waits for a raster LINE (`$d012`), not a cycle count, so it is speed independent. IRQ handlers cannot run twice in one
  line because each acknowledges `$d019`, and the turbo exit `irq_done_t` reads `$d019` back after the write.
- The measuring loop counts in units of the video standard's 1 MHz clock in 16 bit: 51 360 ticks at 1 MHz, about 790 at 64 MHz (no
  overflow, about 0.13 % resolution). A 64 MHz reading is about 65 on PAL and 63 on NTSC, hence the 1/8 tolerance.
- CIA and VIC register accesses take at least one 1 MHz bus slot at any speed; the joystick sample ORs four reads of `$dc00` and the
  keyboard scan three reads of `$dc01` (active low, so OR) to let the lines settle. The stock handlers are untouched.
- The one cycle sensitive spot is the `dex; bne` loop `tu_m1` (a taken branch that crosses a page adds a cycle): it is at `$2aa6`, no
  page crossing (read from memory in the final build).
- Not covered: what a real Ultimate does with `$d031` above 6 MHz. The user should look at the HUD speed digits and PASS/S after each F3 step.

### Checks before the C64 runs
- Pillar list maximum over all 65536 start cells at radius 7: 57 (mean 39.19). 64 entries are enough.
- `tools/far_check.py`: 12.8 million simulated states at radius 7 (4 runs of 3.2M, required distance 1792 units): 0 pillars missing
  within 1792 units (window, arc, near, lateral and clip counters all 0), 0 ghosts, largest edge error 2 px (a single state above 1 px in
  two runs). The deepest drawn pillar is about 2080 units (unrotated depth cull plus the heading fraction). Misses beyond 1792 units
  (about 80 000 a run) are not required.
- Arc table: the radius 4 window of the 15 x 15 table equals the old 9 x 9 table (0 differing cells); `gen_cullarc.py check()` (restricted
  to the circle): 0 pillars lost.
- `tools/jitter_check.py new 1 turn 4000` with `JITTER_DIST=1000,1900 JITTER_BAND=1000,1900 VIEWREF_R=7` (far pillars while turning; the
  `JITTER_DIST` variable is new): 193 362 edge steps, 0 reversals, 0 stalls in 119 010 centre steps, largest step error 1.40 px,
  evenness 2 px, width step error 1.19 px.

### C64 against `tools/view_ref.py` (X64 IDE, byte for byte)
| # | Machine | Radius | State | What was compared | Result |
|---|---|---|---|---|---|
| 1 | PAL 6 MHz | 7 | start, heading 00, 6 pillars to depth key 106 (about 1700 units) | draw list | PASS |
| 2 | PAL 6 MHz | 7 | after 4 cells in x and 3 in z (incremental scans), 7 pillars, depth key 98 | draw list, top 9 rows of both buffers, 4 combined characters | PASS |
| 3 | PAL 6 MHz | 7 | PX 8386, PZ 8878 h 04, 6 pillars, depth key 113 | draw list | PASS |
| 4 | PAL 6 MHz | 7 | PX 8835, PZ 88b2 h 37, 7 pillars, depth key 112 | draw list | PASS |
| 5 | PAL 6 -> 1 -> 6 MHz | 4 then 7 | PX 8424, PZ 8419 h 20: radius 4 after F3 (4 pillars), radius 7 after F3 again (6 pillars) | draw list both; radius 7 also screens and 2 combined characters | PASS, PASS |
| 6 | PAL 1 MHz | 4 | PX 841c, PZ 8874 h 0d, 2 pillars | draw list | PASS |
| 7 | NTSC 6 MHz | 7 | PX 8387, PZ 836d h 15, 9 pillars, depth key 121 | draw list, both buffers, 6 combined characters | PASS |
| 8 | NTSC 6 MHz | 7 | PX 81a6, PZ 8801 h f6, 10 pillars, depth key 112 | draw list | PASS |

- A first run of state 5 at radius 4 failed: the draw list still held 7 pillars of radius 7 because the radius switch did not set the
  flags for `bne bvr_t` (the `cmp` in `build_view` left Z = 0). Fixed with a `tax` in `bv_rad`; the table above is from the fixed build.
- Not obtained: a state timed to be the very first pass after a cell crossing (states 2 to 8 were reached by walking over several cells,
  so every one went through the incremental ring scan), and a diagonal crossing (the walk does not produce one on demand).
- The compare used the build before the row table change below for states 1 to 6; states 7 and 8 were taken with the build that has it
  (but before the probe was removed); the final build (probe removed, comments changed) was only run for the captures.

### Speed, 60 s S-curve walk (hook in `joy_tick`: 128 ticks up + left, 128 ticks up + right, from the start position)
Windows are the HUD windows (PASS/S, 50 ticks), logged each second. The 6 MHz rows were measured with a timing probe (CIA 1 timer A, real
1 MHz clock; the probe costs about 0.5 ms a pass at 1 MHz) and before the row table change below. The 1 MHz rows marked "light" were
measured afterwards without timing marks.

| Machine | Rate | Windows | Min | Mean | Passes (frames per pass) |
|---|---|---|---|---|---|
| PAL 6 MHz, radius 7 | full | 60 | 50 | 50.0 | 3305 x 1 frame |
| NTSC 6 MHz, radius 7 | full | 60 | 50 | 50.0 | 2717 x 1 frame, 678 x 2 frames (the pass after a tick-less frame) |
| PAL 1 MHz, radius 4 (light) | half | 60 | 22 | 24.95 | 1817 x 2 frames, 6 x 3 frames, 2 x 1 (start) |
| NTSC 1 MHz, radius 4 (light) | half | 60 | 25 | 29.8 | 1956 x 2 frames, 28 x 3 frames, 2 x 1 (start) |

- 1 MHz before M2.7 (M2.6 table above): PAL min 23, mean 24.97, 1779 x 2 and 6 x 3; NTSC min 25, mean about 29.8, 1997 x 2 and 30 x 3.
  The stock path did not get slower. A task note quoted "PAL every window 25" as the before figure; the M2.6 table says min 23 and
  six 3-frame passes, and the six 3-frame passes (one window at 22) are the same stretch now: heading $F5 .. $EA turning continuously,
  six consecutive passes with build_view 16.1 to 18.6 ms (measured, probe build) and a pass work of 39.7 to 50.9 ms, i.e. a heading change
  with many pillars in view, not a crossing and not the new code.
- Pass work at 6 MHz, radius 7 (CIA timer, without the wait for the flip): PAL 3305 passes, mean 4218 us, slowest 10 062 us (51 % of a
  19 656 us frame); NTSC 3395 passes, mean 4227 us, slowest 10 564 us (62 % of a 17 095 us frame). Before M2.7, radius 4: mean 2217 us,
  slowest 5773 us. Not split further into first pass, heading change and crossing.
- Cell crossing cost (build_view of a pass that crossed a cell, 6 MHz, radius 7): PAL 106 crossings, mean 2087 us, max 5571 us; NTSC 108
  crossings, mean 2085 us, max 5572 us. Largest build_view of a pass without crossing: 5285 us (PAL), 5286 us (NTSC). At 1 MHz, radius 4,
  probe build: crossings NTSC mean 6597 us (105), max 14 015 us; PAL max 13 748 us (M2.5 had a 12 855 max for the scan pass).
- The first 1 MHz timing run suggested the row prologue of `bs_rebuild` had grown by about 47 cycles a row (the half width came from a
  |RZ - 7| lookup). It now uses four precomputed row tables (`rw_*`, 24 bytes each) and costs about 4 cycles a row more than before M2.7
  (estimate, counted from the code). The light 1 MHz rows above are after this change.
- Radius 5 at 1 MHz: not measured.

### Captures
PAL, the same spot (PX 80c1, PZ 82a9, heading 15): 6 MHz radius 7 shows 5 pillars (HUD `P $05`, `50 FPS 5 MHZ`, PASS/S 50), after F3
1 MHz radius 4 shows only the near pair (`P $02`, `1 MHZ`). NTSC 6 MHz radius 7 at PX 80c1, PZ 82a2: 6 pillars (`P $06`), PASS/S 50.

### Not done or not checked
- 12 to 64 MHz (the IDE offers 1 and 6 only), and the real Ultimate. The F3 list for those speeds and the high speed hardening are
  reasoned, not run.
- `tools/near_check.py` still expects the old 81 entry arc table: not updated, not run for M2.7 (the radius 4 arcs are identical, checked).
- A state right after a crossing on purpose and a diagonal crossing (see above).
- Docstrings of `tools/view_ref.py` still say "-4..4" in places.

## M2.8 spare characters (holes between overlapping pillars)

- Seen by the user on the real Ultimate 64-II while turning: a far pillar behind a nearer one had a
  hole. Cause: a picture had 7 spare codes for combined characters; when they run out the nearer
  pillar takes the whole cell. `tools/view_ref.py` models the same rule, so the byte compares passed.
- Simulation (30 000 random views each): more than 7 needed in 0.03 % of the views at radius 4, 3.3 %
  at radius 7.
- Fix: the runs (1,1), (1,2), (2,2) need a pillar of 1 or 2 pixels, the narrowest is 5. Without them
  the view charset has 169 characters instead of 241 and each buffer gets a page of spare codes
  (A 192-223, B 224-254). The high byte of the destination is patched once per draw.
- Simulation after the fix, every pixel of the top half compared with rectangles drawn far to near:
  8 000 pictures at radius 4 and 28 800 at radius 7 (half of that many views, both buffers), 0 wrong
  pixels, at most 17 spare codes needed.
- C64 against Python (X64 IDE): draw list, view rows 4-8, combined characters and their flipped
  copies equal in three views: PAL with 4 and 10 combined characters, NTSC with 8 (12 pillars).
- Build 10765 bytes, 0 errors. The 60 s walk was not repeated: the work per character is the same.

## Baseline after the move to 64tass (2026-12-22)

X64 IDE is no longer used for measuring. From here on compare with this section, not with the X64 IDE tables above:
same method, but another emulator and not the same way walked. Build 10765 bytes, code as in M2.8. The walks
(`tools/walk.asm`, `python tools/test_walk.py`) are the 60 s S-curve, 128 ticks up + left, 128 ticks up + right, from

1. the game's start,
2. X `$7a40` Z `$6b90` heading `$20` (walk 2 of M2.4h),
3. X `$cec4` Z `$96a1` heading `$b7` (the heavy scene of M2.4h).

Measured (VICE 3.10 x64sc), 1 MHz, half rate, 60 windows of 50 ticks:

| Walk | System | PASS/S min | mean | frames a pass |
|---|---|---|---|---|
| 1 | PAL | 25 | 25.02 | 1: 2 (start), 2: 1499 |
| 2 | PAL | 23 | 24.98 | 1: 2, 2: 1493, 3: 4 |
| 3 | PAL | 21 | 24.88 | 1: 2, 2: 1475, 3: 16 |
| 1 | NTSC | 23 | 29.80 | 1: 2, 2: 1760, 3: 26 |
| 2 | NTSC | 26 | 29.90 | 1: 2, 2: 1778, 3: 14 |
| 3 | NTSC | 22 | 29.60 | 1: 2, 2: 1729, 3: 40, 4: 5 |

Measured (ue2emu 0.8.0), 6 MHz, full rate, view radius 7: all three walks 50 in every window; PAL 3000 passes of 1 frame,
NTSC 2401 of 1 and 599 of 2 (the pass after a tick-less frame).

- X64 IDE had for walk 1 (M2.7): PAL min 22, mean 24.95, six passes of 3 frames; NTSC min 25, mean 29.8, 28 of them. The
  means agree; the slow stretches lie elsewhere, as the way walked depends on the timing.
- Repeated runs in VICE gave the same numbers.
- Not measured here: cycles of the single parts, 12 to 64 MHz, the real Ultimate.

Picture (measured, ue2emu, `python tools/test_view.py`): 24 stops each on PAL and NTSC at 1 and 6 MHz, up to 12 pillars, all
bytes equal to `tools/view_ref.py`.

Reference corrected (2026-12-22): `tools/view_ref.py` drew a pillar at the far edge that is not there, when one more than 2048 units
behind the player wrapped in 16 bits (radius 7 only). Found by `test_view.py` on NTSC at 6 MHz, X `$7d2e` Z `$89f1`
heading `$e8`. The C64 was right: its arc cull drops such pillars.
