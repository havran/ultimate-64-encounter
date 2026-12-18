# Game design

Working title: **ultimate-64-encounter** (the repo name). The in-game title is still open; it
will be our own, not the 1983 game's.

## Concept

A fast first-person shooter on an endless plain of tall pillars. You drive a probe, turn and
move freely, and fight saucers and homing missiles that can come from any side. Shots bounce
off pillars. Clear a wave and a gate opens; reach it in time, line up, and dive through a
tunnel full of obstacles to the next world.

This is the gameplay type of Paul Woakes' *Encounter* (Novagen, 1983) on the C64, rebuilt from
scratch with our own code, graphics, sound, enemies and worlds, and with enhancements the
original did not have. We use the original and the WebGL remake
[air/encounter](https://github.com/air/encounter) only to study the *feel*: speeds, timings,
pacing. Nothing is copied from either: the remake has no licence, so its code and assets stay
out of this repo.

## Core loop (kept from the genre)

- **First-person view** through the probe's window: sky, horizon, ground, pillars.
- **Free movement**: joystick forward/back moves, left/right turns, diagonals turn while moving.
- **Pillars** are obstacles: you cannot drive through them; your and enemy shots ricochet off them.
- **Enemies**: saucers that fly in and shoot at your position; homing missiles that pass
  through pillars and must be shot.
- **Radar** shows enemies, missiles and the gate around you; **warning lights** say what is
  coming (saucer, missile, enemy shot).
- **Shields** are lives (max 9). A hit costs one.
- **Wave -> gate -> tunnel -> next world.** Miss the gate or crash in the tunnel and you drop
  back a world and lose a shield.
- **Restart at any world reached** in this session.

## Enhancements

Grouped by cost. Each one is a separate milestone item in [PLAN.md](../PLAN.md), so any can be
dropped without breaking the rest.

### Feel and presentation
- **Smoother view**: pillars drawn with sub-character edge precision (320 px across instead of
  40 columns), double-buffered, so they slide instead of jumping.
- **Depth cue**: far pillars in darker colours, near ones solid; optional ground pattern that
  moves with you so forward speed is visible.
- **Per-world palettes and skies**: sunset, night, red desert, ice; horizon colour bands with
  raster splits.
- **Screen shake, hit flash, explosion debris** sprites.
- **Better radar**: colour per threat type, gate arrow at the radar edge when it is out of range.

### Gameplay
- **Enemy roster of our own**: a scout (single shot), a gunner (bursts), a splitter (breaks in
  two), a sniper (long range, telegraphs its shot with a flash), a miner (drops static mines
  between pillars), a world boss every fourth world.
- **Missile lock warning** with a rising tone and a radar trail.
- **Power-ups** from destroyed enemies: rapid fire, shield +1, radar jammer (missiles lose you
  for a few seconds), smart bomb (one per world).
- **Ricochet bonus**: score multiplier for kills made with a bounced shot.
- **Gate approach**: a time bar instead of a hidden timer; the gate's distance on the HUD.
- **Tunnel stage** reworked: obstacles in patterns, with a perfect-run bonus.
- **Difficulty modes**: Cadet / Pilot / Ace (enemy speed, shot rate, missile frequency).
- **Modes**: Arcade (worlds in order), Survival (endless waves, one world), Time attack
  (clear a world as fast as possible).

### C64 Ultimate extras (optional, a stock-C64 path always exists)
- **Turbo CPU** (`$D031`): more pillars on screen, longer draw distance, 50 fps instead of
  25 fps. Detected at start; at 1 MHz the game runs the classic budget.
- **Second SID**: stereo sound, music in the tunnel while effects keep both voices free.
- **Ultimate Audio samples**: voice warnings ("missile!") where the hardware has it.
- **High-score table and settings saved** through the Ultimate Command Interface DOS (or to
  disk on a stock C64 with a drive).

## Controls

| Input | Action |
| --- | --- |
| Joystick port 2 | up forward, down back, left/right turn, diagonals turn while moving |
| Fire | shoot (hold for auto-fire with rapid-fire power-up) |
| Fire + left/right (option) | strafe instead of turn |
| SPACE | pause |
| F1 / F3 / F5 / F7 | start / mode / difficulty / world select |
| 1-9 | start at a world reached this session |

## Worlds

Ten worlds of our own. Each sets sky/horizon/ground/pillar colours, pillar density and
pattern, enemy roster and wave size, and a tunnel pattern. Worlds 4, 8 and 10 end with a boss.
The table lives in `src/worlds.inc` (from M4).

## Out of scope

No copied graphics, sounds, music, levels or names from the original or from any remake. No
claim of affiliation.
