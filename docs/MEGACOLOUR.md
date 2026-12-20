# Megacolour: the 64 MHz game (branch `megacolour`)

A separate program beside the normal game: `mega/scene.asm`, a first playable version. The view has
160 x 122 pixels, every one in any of the 16 colours: plain sky and ground, mist, hills, clouds, sun, moon and
stars, round shaded pillars, saucers, drones and shots. Below it are score, radar and shields.
Only for the C64 Ultimate / Ultimate 64 Elite-II at 64 MHz.

## The game (`mega/play.asm`, `mega/sound.asm`)
Joystick in port 2: up / down walk, left / right turn, fire shoots (held: again every 12 ticks). SPACE: pause.
F1: another look.
- **Title** (`mega/title.asm`): big letters over the landscape, which turns slowly and changes its look every 16 seconds,
  a saucer, the five best scores. Fire or SPACE starts.
- **After GAME OVER**: two seconds later a score that is good enough asks for a name of 3 characters (up / down letter,
  left / right place, fire next) and is red in the table; otherwise fire plays again, and after 5 seconds the title comes.
  The table is in memory only: loading the program again brings back the first one.
- **Waves**: wave n brings n + 2 saucers, at most 8; from wave 3 on two at a time. A wave shot down gives 500
  points. Then a gate opens; behind it and the flight the next wave waits, with a shield more and the next of the four looks.
- **Gate** (`mega/gate.asm`, the idea is the user's): a ring of light some 1270 units ahead, yellow on the radar. It stands in a
  cell without a pillar; whoever goes too far from it finds it somewhere else.
- **The flight** behind it takes 12 seconds through a dark space without pillars: the player only turns. It starts with 800 units
  a second, goes up to 1600 (2400 from wave 3, 3200 from wave 6 on) and slows down at the end. Spheres come towards him, at most 16, half of them at his height; the others pass above and below. One that
  hits costs a shield; no hit at all gives 1000 points. Later waves have faster spheres and more of them.
- **Saucers** (100 points) come out of the mist, circle the player, keep off the pillars and shoot.
- **Drones** (200 points) come from wave 2 on and head for the player; the HUD warns. A howl (`mega/howl.asm`, our own sound)
  tells how near it is: higher, brighter and faster, swelling on the way. It has the SID's third voice and the filter; other effects
  that want that voice then take the first or second.
- **Balls to collect** (`mega/prizes.asm`, the user's idea), one at a time, some 1270 units ahead, also on the radar in their colour: blue:
  a shield (only for one who lacks some), violet: 1000 points, green: rapid fire for 10 seconds (twice as fast, six shots in the air instead of
  three). The first comes 5 seconds after a wave has begun, the next 8 seconds after one is gone; each waits 16 seconds.
- **Speeds** (tuned by the user's playing: the first version was too slow, the second too hard), in units a second: the player 967 forwards; drones 745 (wave 2)
  to 1140, saucers 370 to 770, the enemies' shots 595, from wave 4 on 794, from wave 7 on 992. A saucer waits 1.8 to 2.5 seconds between two shots in wave 1, later down to 0.7.
  The player turns 36 of 256 steps a second for the first 6 ticks, to aim, then 72 (`mega/steer.asm`). For
  comparison the remake's as multiples of its player's speed: missile 1.5, saucer 0.83, the fastest part between two worlds 5 (read as reference for timing only).
- **Shots** bounce off pillars, the player's and the enemy's; a hit after a bounce counts double.
- 5 shields; after a hit the player is safe for 60 ticks and the border flashes.
- **Radar**: what is round the player, ahead is up. Yellow: saucers, white: their shots, red: the drone, blue, violet, green: a ball.
- Everything counts in ticks, 50 a second on PAL and NTSC. All numbers are first guesses, to be tuned by playing.

## How it works
- **Start screen** (`mega/lead.asm`): the Ultimate turns the turbo on only 2-4 seconds after a program starts (seen
  by the user), and the picture is garbage until then. So there is ordinary text first, with the measured speed.
  64 MHz must be there 25 times in a row; then the title comes, which waits for fire or SPACE (the user's choice
  was that the game waits; before there was a title, this screen did).
  Without 64 MHz it says after some 8 seconds what to set, and goes on when it is set.
- The CPU writes the background colour (`$d021`) for every pixel in step with the raster beam. The lock to the raster and the rule "8 hires pixels are 63 cycles"
  come from c64hover (`mega/hires.asm`, our own, MIT).
- **The text below** is the VIC's own 40-column screen, 3 rows, with sprites for the radar's points (the user's wish; a
  drawn panel was tried first and cost 22 lines of time). While the view is shown the VIC must not stop the CPU to
  fetch text: the vertical scroll in `$d011` is changed in every line so that it never matches. The VIC then shows
  the byte at the end of its bank (`$7fff`), which has to be 0. The technique is c64hover's (`mega/engine.asm`).
- **Objects** (`mega/objects.asm`): images of 31 x 32 or 31 x 16 pixels, scaled line by line into the patterns, the
  farthest first; nearer pillars cover them. A line that shows one gets a pattern of its own (68 in all, 64 between the waves). Drawing stops
  at raster line 60, so with very many of them the last lines of one could be missing, but the picture is in time.
- The sphere's image is stored as runs (153 bytes) and unpacked into 4 pages that hold patterns in the rest of the game.
- The title's letters are squares of 2 pixels x 4 lines with a shadow, drawn before the objects.
- Messages are letters of 4 x 7 pixels, twice as high, with a black shadow.
- **No picture is stored.** Plain lines are the same until a pillar begins or gets wider, so a picture has some
  15 *patterns* (160 colour numbers, one page), at most 35 at 110,000 random places (Python). A list of
  122 bytes says which pattern a line shows. The lower half uses the same patterns as the upper one. The 34 lines
  that show something in the sky get copies of their own.
- **A line has one of 28 tables of 128 colours**: 7 kinds of background times 4 rows of the dots. Colour number = 4 * material + dot class (0..3); materials: what
  is behind (sky, mist, haze or ground), pillars (5 distances x 5 shades), hills, clouds, sun / moon, stars.
  The last 16 numbers are the colours themselves, for objects and messages.
- **Sky and ground are plain** (the user's choice). Gradients with regular and with random dots were tried first:
  they work, but dots that stand still look wrong while turning, and moving ones show their repetition.
- **Every mood has a palette of its own** (`mega/palette.asm`, the colours are in `gen_scene.py`): the C64 sends 48 bytes
  to the Ultimate's command interface (control target 4, `$52` SET_PALETTE) while the screen is black between
  two moods. It changes only the running picture; after a C64 reset the normal colours are back (tried).
  All moods use the numbers alike: black, white, yellow and red (the same in all of them, for objects, text and HUD),
  3 of the sky (two of them also for the hills), mist, haze, ground, 5 of the pillars. Colour 10 belongs to
  the ball to collect: it is sent alone (`$53` SET_PALETTE_COLOR) when one comes; with the normal palette its place in the line tables changes. If "Command Interface" is off or does not know the command, the moods for the normal palette are used.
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
- One pixel: `ldy pattern+x` (4), `lda (tab),y` (5), `sta $d021` (4) and 2-3 cycles of padding. The
  page of the 160 `ldy` is patched between the lines.
- The next picture is built after the last line of the one shown, in a single buffer.
- **Walking** uses the game's own files unchanged (`src/world.asm`, `src/collide.asm`, `src/math.asm` and the
  tables), 50 steps a second on PAL and NTSC (there five in six frames), but three steps
  of the player each time, each with its collisions: three times the normal game's speed (the user's wish). The projection (`mega/field.asm`) is new:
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
| `$0200-$0279` | which lines have a pattern of their own |
| `$0400-$07ff` | 4 patterns, or the sphere |
| `$0300-$03bf` | colours of the objects' images, places of the radar's sprites |
| `$0801-$1fff` | code (the line alone 1560 bytes, its patching 480), sound |
| `$2000-$2dff` | the 28 line tables (made at every cut); before that the start screen |
| `$2e00-$43ae` | objects, the game's rules, gate and flight, HUD |
| `$4400-$47ff` | text screen, 3 sprites |
| `$4800-$4a27` | its characters |
| `$4a28-$4f78` | title, table of the best scores, entering a name, distance and shade -> colour |
| `$5000-$55ee` | gate (its second image, or the ball to collect, is made when needed), sphere, the rest of the flight's code, howl |
| `$5600-$67ff` | 18 patterns; before that the objects' images |
| `$6800-$7dff` | patterns of the 22 lines with clouds, sun, stars; in the last 96 bytes of the first 11 pages the balls' code (11 more such pieces are free) |
| `$7e00-$7fff` | the palettes and the code that sends them; `$7fff` is 0 for the VIC |
| `$8000-$80ff` | four moods |
| `$8100-$89e5` | hills, clouds, sun, stars; the look of the space between two waves |
| `$89e6-$a7ff` | tables of the projection, `field.asm`, the game's walking and world, the drone's image |
| `$a800-$b3ff` | patterns of the 12 lines with hills |
| `$b400-$b7ff` | multiplication tables (made at start) |
| `$b800-$c5ff` | 14 more patterns |
| `$c600-$cfff` | products of the heading, whose pixel it is, pillars found, work tables, objects |
| `$d000-$dfff` | the objects' images, under the I/O |
| `$e000-$ff9f` | 32 patterns (and the vectors at `$fffa`) |

## Measured
The entries are in the order of the versions; the last ones are about the game.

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
- Objects and messages: 0 wrong pixels in 8 PAL and 4 of 5 NTSC screenshots with random objects; in the fifth (8 or 9, some
  very near) the last lines were missing on purpose, see above.
- **The game** with text HUD, played by a script (it turns to the nearest enemy, shoots, walks): waves 1, 2, 5, 8 on PAL and
  NTSC, wave cleared, look changed, drones, game over, new game, best score, pause, F1, and once without the command
  interface (NTSC). No late picture: the next one is ready at most 112 lines after the view ends on PAL (of 190) and
  101 on NTSC (of 141). 0 wrong pixels of 19 520 in 5 PAL and 4 NTSC screenshots.
- 28 bounces: the angle is right within 13 degrees (places taken only now and then, so part of it is the measuring);
  saucers never closer than 74 units to a pillar's middle.
- Real Ultimate (PAL): the game runs; the enemies "look good" (the user).
- **Title**: all around in steps of 6 headings no late picture: the next one is ready at most 68 lines after the view ends
  on PAL (108 once, when it starts; of 190) and 110 on NTSC (of 141). 0 wrong pixels in 4 PAL and 4 NTSC screenshots (the four looks; once without
  the command interface). Tried: fire and SPACE start; game over by a real hit; name entered, places moved down; a low
  score: fire plays again, or the title comes by itself; start with the turbo off and switched on later.
- **Gate and flight**: 0 wrong pixels in 5 PAL and 9 NTSC screenshots of the flight with 6 to 9 spheres in view (one wave of them
  at the pace of wave 7), 2 NTSC ones without the command interface, and 2 of the gate on PAL. No late picture: the next one is ready at most 105 lines after the
  view ends on PAL (of 190) and 104 on NTSC (of 141). A script played wave 1 to its end, walked into the gate and flew (NTSC);
  also tried: hits, the bonus, the next wave, game over on the way, name and title after it. Without steering: 2 hits in 7 seconds.
  The title and 3 screenshots with random objects once more on PAL: 0 wrong.
- Real Ultimate (PAL): this version starts, title without a late picture (49 + 56 lines at most after the view ends).
- **Howl and higher speeds**: the emulator's sound recorded (`--audio-wav`, PAL and NTSC): from 310 to about 1300 Hz, loudness (RMS) from 570 to 8180 in
  2 seconds; silent in the pause (RMS 0), it ends with the drone and with the game. Waves 2, 5, 8 on PAL and 3, 8 on NTSC, 10 seconds each with 8 saucers to come, and
  the flight at the speed of wave 8 (NTSC): no late picture, at most 108 lines of 190 (PAL) and 104 of 141 (NTSC). 0 wrong pixels in 6 NTSC screenshots. Flying without
  steering in wave 1: 3 hits in 7 seconds.
- **Balls to collect**: 0 wrong pixels in 15 PAL and 4 NTSC screenshots; in 9 of the PAL ones a ball is in plain view (each kind, all four looks, with and without
  the command interface), in the NTSC ones it was behind a pillar. Each kind collected: shield, points, rapid fire all came. They come by
  themselves, go after their time, keep their colour through F1; the gate after them is right. Waves 2 and 8 with rapid fire and 8 saucers to come: no late picture (105
  lines of 190 on PAL, 102 of 141 on NTSC).
- **Easier again, the player more agile** (the user: "difficulty is too high, slow rotation and speed, enemies fire too fast"): walking 967 units a second, a turn of 97
  degrees in a second, shots at 595 / 794 / 992 in waves 1-3 / 4-6 / 7 on. A simple script that does not dodge lost 3 shields in wave 1 within 12 seconds before and none now, and cleared
  the wave. Waves 1, 3, 8 on PAL, 3, 8 on NTSC: no late picture. 0 wrong pixels in 4 NTSC screenshots, 3 of them with a ball in view.
- Real Ultimate (PAL): the versions with the balls and with the new speeds start, title without a late picture (at most 108 and 105 lines).
- Not checked: how it sounds to a person, how hard the game is for a person, gate and flight on the real Ultimate.
- Not checked: 48 MHz (c64hover could not keep up there).

## Commands
64tass is the one of c64hover (`../c64hover/tools/64tass/64tass.exe`).
```
python -I mega/gen_scene.py [--preview DIR]
64tass -a -q mega/scene.asm -o build/scene.prg -l build/scene.lbl
python -I mega/emu.py load [old] | shot OUT.png | check OUT.png     (own ue2emu, see CLAUDE.md)
```
`emu.py check` pauses the game (it stays paused). `emu.py lists COUNT` compares the draw lists at random places.

## Open
- Tuning by playing: speeds, how often they shoot, number of enemies. Later: more kinds of
  enemies, the table of best scores kept on a disk.
- A pillar's dark side is black by day, like the border around the picture: very near ones look cut out there.
- 320 pixels: no time for a table per pixel; would need stored lines in final colours.
- The whole screen at the sides and above (more lines).
