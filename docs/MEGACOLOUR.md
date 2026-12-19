# Megacolour: the 64 MHz picture (branch `megacolour`, experiment)

A separate test program, not part of the game yet: `mega/scene.asm`. You walk through the
pillar field, 160 x 144 pixels, every pixel in any of the 16 colours: plain sky and ground, mist, hills,
clouds, sun, moon and stars, round shaded pillars. Only for the C64 Ultimate / Ultimate 64 Elite-II at 64 MHz.

## How it works
- **Start screen** (`mega/lead.asm`): the Ultimate turns the turbo on only 2-4 seconds after a program starts (seen
  by the user), and the picture is garbage until then. So there is ordinary text first, with the measured speed.
  64 MHz must be there 25 times in a row; then it waits for fire or SPACE (the user's choice).
  Without 64 MHz it says after some 8 seconds what to set, and goes on when it is set.
- The CPU writes the border colour (`$d020`) for every pixel in step with the raster beam; the VIC's
  own display is off, no sprites. The lock to the raster and the rule "8 hires pixels are 63 cycles"
  come from c64hover (`mega/hires.asm`, our own, MIT).
- **No picture is stored.** Plain lines are the same until a pillar begins or gets wider, so a picture has some
  15 *patterns* (160 colour numbers, one page), at most 35 of 46 possible at 110,000 random places (Python). A list of
  144 bytes says which pattern a line shows. The lower half uses the same patterns as the upper one. The 34 lines
  that show something in the sky get copies of their own.
- **Every line has its own table of 128 colours.** Colour number = 4 * material + dot class (0..3); materials: what
  is behind (sky, mist, haze or ground), pillars (5 distances x 5 shades), hills, clouds, sun / moon, stars.
- **Sky and ground are plain** (the user's choice). Gradients with regular and with random dots were tried first:
  they work, but dots that stand still look wrong while turning, and moving ones show their repetition.
- **Every mood has a palette of its own** (`mega/palette.asm`, the colours are in `gen_scene.py`): the C64 sends 48 bytes
  to the Ultimate's command interface (control target 4, `$52` SET_PALETTE) while the screen is black between
  two moods. It changes only the running picture; after a C64 reset the normal colours are back (tried).
  All moods use the numbers alike: black, clouds, 3 of the sky, sun, mist, haze, ground, 2 of the hills, 5 of the
  pillars. If "Command Interface" is off or does not know the command, the moods for the normal palette are used.
  Not tried: an Ultimate with its own default palette in the second case.
- **The sky** has three plain colours; between two of them lines alternate, like in the mist.
- **Mist** lies on the horizon and hides where the pillars end: 6 plain lines above it and 16 below, where mist, a
  second colour (haze) and ground alternate line by line, so it gets thinner. It costs nothing while drawing, only
  other colours in the line tables. The hills rise behind it.
- **Pillars are solid** (the user's rule: never transparent). A pillar never has a colour of the sky, ground,
  mist or hills of its mood, and its dots mix only colours close to each other; `gen_scene.py` stops if this is
  broken. With the distance they fade to a solid colour near the mist's, in
  21 small steps: at each one only one of the five shades changes. Dots: a 4 x 4 Bayer matrix; the class counts from the pillar's left
  edge, so they stick to it.
- **The sky's things** lie on a ring of 1024 pixels, 4 a heading (pillars move 3.5 pixels in the middle to 4.2 at
  the edges, measured from the draw lists); the clouds also drift, a pixel in 16 frames. Hills are one height
  and a light / dark bit per ring pixel; the others are runs (place, width, colour) per line.
- **Four moods for different kinds of levels** (the user's decision): day, sunset, night, dawn, 64 bytes each.
  A level keeps its mood; from one to the next there is a plain cut: all line tables are made at once, the
  screen is black for a moment (estimate: 1-2 pictures). Slow transitions were built and worked, but were
  left out as not needed.
- One pixel: `ldy pattern+x` (4), `lda (tab),y` (5), `sta $d020` (4) and 2-3 cycles of padding. The
  page of the 160 `ldy` is patched between the lines.
- The next picture is built after the last line of the one shown, in a single buffer.
- **Walking** uses the game's own files unchanged (`src/world.asm`, `src/collide.asm`, `src/math.asm` and the
  tables), 50 steps a second on PAL and NTSC (there five in six frames), but two steps
  of the player each time, each with its collisions: twice the normal game's speed (the user's wish); turning is
  as before. The projection (`mega/field.asm`) is new:
  the same numbers as `tools/view_ref.py`, but plain code, no caches and no 24 KB of tables.
- **View**: 9 cells (depth 2304 units); 10 pillars in view on average, at most 21. In the last cell (0.4 s of
  walking) a pillar is lower the farther it is, so a new one rises out of the mist instead of popping up (the user
  found 7 cells with pillars of full height too jumpy). A quick test with one byte each for depth and side
  leaves out the cells that cannot be seen (no pillar lost at 24,000 random places, in Python). 14 cells
  worked too (`RADIUS` and `FAR` in both `field.asm` and `gen_scene.py`), but left little time on NTSC.
- **Round tops and bottoms**: the near side of a round pillar is nearer than its middle, so its top rises there by
  w * w / (140 - w / 2) rows (w = width in pixels): nothing far away, 3 rows at 20 pixels.
- The patterns are made from the top line down to the horizon: each is a copy of the one above plus what pillars
  have more there. A list says whose every pixel is, so nearer pillars win and every pixel is drawn about once.

## Memory
| Range | What |
|---|---|
| `$0801-$1d3a` | code (the line alone 1560 bytes, its patching 480) |
| `$2000-$67ff` | line tables (18 KB, made at every cut); before that the start screen |
| `$6800-$7dff` | patterns of the 22 lines with clouds, sun, stars |
| `$7e00-$7fff` | the palettes and the code that sends them |
| `$8000-$80ff` | four moods |
| `$8100-$89e5` | hills, clouds, sun, stars |
| `$89e6-$a555` | tables of the projection, `field.asm`, the game's walking and world |
| `$a800-$b3ff` | patterns of the 12 lines with hills |
| `$b400-$b7ff` | multiplication tables (made at start) |
| `$b800-$c5ff` | patterns of pillars, 14 more |
| `$c600-$cc2f` | products of the heading, whose pixel it is, pillars found |
| `$cd00-$cfff` | work tables |
| `$e000-$ff9f` | 32 patterns of pillars (and the vectors at `$fffa`) |

## Measured
The entries up to the last one are about earlier versions with gradients.

Real Ultimate 64-II (PAL, first version: 3 fixed colour sets, 2 x 4 dither): seen by the user: steady, no
flicker or shaking, smooth turning, fog good, dots a little rough. Counters: 50 pictures a second, none late.
Second version (time of day, 4 x 4 dots): "looks good". Plain colours, solid pillars, hills, clouds, stars,
with transitions: "day and night are perfect, also sunset and sunrise". Fixed moods and walking: "it is ok".
Start screen, mist, round pillars, twice the speed: "looks good". Counters of one walk (PAL): the next picture ready 51
lines after the end at the latest (the same walk in ue2emu: 51), none late.
9 cells with rising pillars, palettes of our own (command interface on): "looks good".

ue2emu 0.8.0, firmware 3.15a:
- First version: 0 wrong pixels of 23 040 in 5 PAL and 3 NTSC screenshots against `mega/gen_scene.py`.
- With the time of day: 0 wrong in 4 PAL and 3 NTSC screenshots (the four moods and two times between).
- About a full turn during fast colour changes, PAL and NTSC: no late picture. The next one is ready at raster
  line 261 at the latest (239 while the colours stand); the picture ends at 221, and 168 (PAL) / 119
  (NTSC) lines are outside it. The spot has at most 10 pillars in view and none very close.
- With both kinds of dots: 0 wrong in 3 PAL and 2 NTSC screenshots; with the mixed dots 3 PAL (one of each
  style) and 1 NTSC; with moving dots 4 PAL and 2 NTSC. About a full turn during fast colour changes:
  no late picture; the next one is ready about 59 lines after the picture ends at the latest (two versions of
  every pattern), of 168 (PAL) / 119 (NTSC).
- Plain colours, solid pillars, hills, clouds, sun, stars: 0 wrong in 6 PAL and 3 NTSC screenshots (the four moods
  and two times between). About a full turn during fast colour changes: no late picture; the next one is ready
  about 77 lines after the picture ends at the latest, of 168 (PAL) / 119 (NTSC).
- Four fixed moods with cuts: 0 wrong in 4 PAL and 4 NTSC screenshots (every mood on both). A full turn: no late
  picture, the next one is ready about 57 lines after the picture ends at the latest, of 168 / 119.
- Walking: the draw lists of 51 random places (20 PAL, 31 NTSC) equal Python's; 0 wrong pixels in 4 PAL and 2 NTSC
  screenshots, one with 15 pillars, the nearest over the full height and 85 pixels wide. No late picture;
  the next one is ready at most 75 lines after the picture ends (of 168 / 119), also at the 3 most crowded of
  6000 free places (15 pillars). Walking speed: 329 units a second on PAL, 322 on NTSC (one step is 6.5).
- View of 14 cells and round tops: the draw lists of 29 random places (13 PAL, 16 NTSC) equal Python's; 0 wrong pixels
  in 2 PAL and 3 NTSC screenshots (and 3 + 3 before the hills were made faster), two of them at the most crowded
  place (40 pillars, 36 patterns). No late picture while walking there; the next one is ready 95 lines (PAL) and 92
  (NTSC) after the picture ends at the latest, of 168 / 119: some 20 lines are left on NTSC.
- Mist, 7 cells: the draw lists of 21 random places (10 PAL, 11 NTSC) equal Python's; 0 wrong pixels in 3 PAL and
  3 NTSC screenshots (every mood on one of them). No late picture; the next one is ready 67 lines (PAL) and 68
  (NTSC) after the picture ends at the latest, of 168 / 119, also at the 4 most crowded places found.
- Twice the speed: 645 units a second forwards, 397 backwards, the same on PAL and NTSC; turning 36 of 256 a
  second while walking; never closer than 92 units to a pillar's middle in 8 runs among them (80 = touching).
- 9 cells, rising pillars: the draw lists of 21 random places (10 PAL, 11 NTSC) equal Python's; 0 wrong pixels in 2 PAL
  and 2 NTSC screenshots. No late picture; the next one is ready 77 lines after the picture ends at the latest on
  both, of 168 / 119, also at the 3 most crowded places found.
- Palettes: 0 wrong pixels in 4 PAL and 3 NTSC screenshots (colours compared as RGB, every mood seen), and in 2 PAL ones
  without the command interface. The command takes about 2 ms (one colour, `$53`: 0.8 ms). Draw lists of 15 more
  random places right; the next picture is ready 78 lines after the end at the latest (NTSC), none late.
- Start screen: PAL with the turbo off (1 MHz shown, then the help), switched on meanwhile (64 MHz, starts). It
  waits (9 s tried) and starts by fire and by SPACE, on PAL and NTSC. The slow first picture is gone (it was ready 89 lines after the end once,
  in the emulator; 146 on the real Ultimate).
- Not checked: 48 MHz (c64hover could not keep up there).

## Commands
64tass is the one of c64hover (`../c64hover/tools/64tass/64tass.exe`).
```
python -I mega/gen_scene.py [--preview DIR]
64tass -a -q mega/scene.asm -o build/scene.prg -l build/scene.lbl
python -I mega/emu.py load [old] | shot OUT.png | check OUT.png     (own ue2emu, see CLAUDE.md)
```
Joystick in port 2: up / down walk, left / right turn, fire = next mood.
SPACE stops the clouds or lets them drift. `emu.py lists COUNT` compares the draw lists at random places.

## Open
- Enemies, shots and radar: hardware sprites stop the CPU, so objects would be drawn into patterns
  (their lines need patterns of their own) or the sprites' timing has to be measured.
- A pillar's dark side is black by day, like the border around the picture: very near ones look cut out there.
- 320 pixels: no time for a table per pixel; would need stored lines in final colours.
- The whole screen at the sides and above (more lines) and the HUD as text (c64hover does this).
