# Performance (M1.5): frames per pass, PAL and NTSC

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
