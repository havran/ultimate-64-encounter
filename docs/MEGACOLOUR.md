# Megacolour: the 64 MHz picture (branch `megacolour`, experiment)

A separate test program, not part of the game yet: `mega/scene.asm`. You walk through the
pillar field, 160 x 144 pixels, every pixel in any of the 16 colours: plain sky and ground, hills,
clouds, sun, moon and stars, round shaded pillars. Only for the C64 Ultimate / Ultimate 64 Elite-II at 64 MHz.

## How it works
- The CPU writes the border colour (`$d020`) for every pixel in step with the raster beam; the VIC's
  own display is off, no sprites. The lock to the raster and the rule "8 hires pixels are 63 cycles"
  come from c64hover (`mega/hires.asm`, our own, MIT).
- **No picture is stored.** All plain lines between two pillar tops are the same, so a picture has one
  *pattern* (160 colour numbers, one page) per pillar plus an empty one, at most 17. A list of 144 bytes says
  which pattern a line shows. The lower half uses the same patterns as the upper one. The 34 lines that show
  something in the sky get copies of their own.
- **Every line has its own table of 128 colours.** Colour number = 4 * material + dot class (0..3); materials: sky
  or ground, pillars (5 distances x 5 shades), hills, clouds, sun / moon, stars.
- **Sky and ground are plain** (the user's choice). Gradients with regular and with random dots were tried first:
  they work, but dots that stand still look wrong while turning, and moving ones show their repetition.
- **Pillars are solid** (the user's rule: never transparent). A pillar never has a colour of the sky, ground or
  hills of its mood, and its dots mix only colours close to each other; `gen_scene.py` stops if this is
  broken. Distance only lowers the contrast. Dots: a 4 x 4 Bayer matrix; the class counts from the pillar's left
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
  tables), 50 steps a second on PAL and NTSC (there five in six frames). The projection (`mega/field.asm`) is new:
  the same numbers as `tools/view_ref.py` with radius 7, but plain code, no caches and no 24 KB of tables.
- The patterns are made from the nearest pillar to the farthest: each is a copy of the one before with one more
  pillar behind it, so many near pillars cost little.

## Memory
| Range | What |
|---|---|
| `$0801-$1a3a` | code (the line alone 1560 bytes, its patching 480) |
| `$2000-$67ff` | line tables (18 KB, made at every cut) |
| `$6800-$7dff` | patterns of the 22 lines with clouds, sun, stars |
| `$8000-$80ff` | four moods |
| `$8100-$89e5` | hills, clouds, sun, stars |
| `$89e6-$a1a0` | tables of the projection, `field.asm`, the game's walking and world |
| `$b400-$b7ff` | multiplication tables (made at start) |
| `$c600-$c93f` | products of the heading, pillars found |
| `$cd00-$cfff` | draw list, work tables |
| `$e000-$fcff` | patterns of the pillars, of the 12 lines with hills |

## Measured
The entries up to the last one are about earlier versions with gradients.

Real Ultimate 64-II (PAL, first version: 3 fixed colour sets, 2 x 4 dither): seen by the user: steady, no
flicker or shaking, smooth turning, fog good, dots a little rough. Counters: 50 pictures a second, none late.
Second version (time of day, 4 x 4 dots): "looks good". Plain colours, solid pillars, hills, clouds, stars,
with transitions: "day and night are perfect, also sunset and sunrise". Fixed moods and walking: "it is ok".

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
- Not checked: 48 MHz (c64hover could not keep up there).

## Commands
64tass is the one of c64hover (`../c64hover/tools/64tass/64tass.exe`).
```
python -I mega/gen_scene.py [--preview DIR]
64tass -a -q mega/scene.asm -o build/scene.prg -l build/scene.lbl
python -I mega/emu.py load | shot OUT.png | check OUT.png     (own ue2emu, see CLAUDE.md)
```
It walks by itself until the joystick in port 2 is used: up / down walk, left / right turn, fire = next mood.
SPACE stops the clouds or lets them drift. `emu.py lists COUNT` compares the draw lists at random places.

## Open
- Enemies, shots and radar: hardware sprites stop the CPU, so objects would be drawn into patterns
  (their lines need patterns of their own) or the sprites' timing has to be measured.
- A pillar's dark side is black by day, like the border around the picture: very near ones look cut out there.
- 320 pixels: no time for a table per pixel; would need stored lines in final colours.
- The whole screen at the sides and above (more lines) and the HUD as text (c64hover does this).
