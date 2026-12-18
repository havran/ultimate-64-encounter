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
