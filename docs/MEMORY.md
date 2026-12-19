# Memory layout (M2.4e, VIC bank 3)

All VIC data lives in VIC bank 3 (`$c000-$ffff`, `$dd00` bits 0-1 = `%00`), so the code can grow
from `$0801` up to `$3fff`. Reference copy of the comment at the top of `main.asm`.

| Range | What | Notes |
|---|---|---|
| `$0400-$07ff` | free | was the HUD screen |
| `$0801-$1fbf` | BASIC stub, code, variables | measured (X64 IDE build): PRG 6750 bytes, code ends at about `$1fbf` |
| after the code | data tail (sin 320, hash 256, collision reciprocal 96+, `cullarc`) | loads last; `copy_tables` moves sin/hash/coll to `$5000` first thing at start |
| `$2000-$3fff` | free, code room | 8256 bytes beyond `$1fbf`; the tail follows the code (it may load over `$4000+`, which is fine: it is only read by `copy_tables`, and must end below `$5000`) |
| `$4000-$427f` | ring cache of the pillar cells, saved draw lists | `RING_PX/PZ`, `SV_L/R/HALF/COL` |
| `$4400-$4fff` | reciprocal and half-width tables | `rcp_init` |
| `$5000-$535f` | sin, hash, collision reciprocal | copied from the PRG tail |
| `$5400-$b3ff` | per-heading product tables (24 KB) | `tb_init` |
| `$b400-$b5ff` / `$b600-$b7ff` | `SQ_LO` / `SQ_HI` | was `$c000/$c200` |
| `$b800-$ba0f` | self-test output (`TEST_OUT` `$b800`, `HASH_OUT` `$b810`, `HASHZ_OUT` `$b910`) | was `$c400-$c60f` |
| `$ba10-$ba6f` | draw list `DL_COUNT $ba10`, `DL_L $ba20`, `DL_R $ba30`, `DL_HALF $ba40`, `DL_COLOR $ba50`, `DL_DEPTH $ba60` | was `$c610..` |
| `$ba80-$bac7` | frame-meter histogram `HIST_LO $ba80`, `HIST_HI $baa0`, `FS_LO $bac0`, `FS_HI $bac4` | was `$c680..` |
| `$bb00-$bcbf` | pillar list `PL_RX $bb00`, `PL_RZ $bb40`, `PL_AX $bb80`, `PL_LX $bbc0`, `PL_AZ $bc00`, `PL_LZ $bc40`, `PL_CI $bc80` | was `$c700..` |
| `$bd00-$bdff` | survivors `SV_DL $bd00`, `SV_DH $bd40`, `SV_LL $bd80`, `SV_LH $bdc0` | was `$c900..` |
| `$be00-$becf` | combined-character pair cache (`CT_O $be00`, `CT_N $be40`, `CT_R $be80`), build buffer `CB_T $bec0` (+8: its flipped copy) | was `$ca00..` |
| `$bed0-$bfff` | free (304 bytes) | |
| `$c000-$c3e7` | view screen A (`VIEW_A`) | rows 2-19 used; `$d018` high nibble 0 |
| `$c400-$c7e7` | view screen B (`VIEW_B`) | `D018_B = D018_A xor $10` |
| `$c800-$cbe7` | HUD screen (`SCREEN`) | `$d018 = $2c` |
| `$cc00-$cfff` | reserved for sprite data (16 blocks, pointers `$30-$3f`) | unused; sprite pointers sit at `$c3f8` / `$c7f8` / `$cbf8` |
| `$d000-$dfff` | I/O (colour RAM `$d800` written once at start) | RAM below it is not used (the CPU cannot write it with I/O in) |
| `$e000-$e7ff` | `CHARSET_F`: flipped copy of `VCHARSET` | `$d018` charset bits 4 |
| `$e800-$ef87` | `VCHARSET`: 241 generated characters | `$d018` charset bits 5 |
| `$ef88-$eff7` | spare codes 241-247 (buffer A), 248-254 (buffer B): combined characters (flipped copies at `$e788-$e7f7`) | |
| `$f000-$f7ff` | `CHARSET`: HUD charset (ROM copy) | `$d018` charset bits 6 |
| `$f800-$fff9` | free (2042 bytes) | |
| `$fffa-$ffff` | our NMI / reset / IRQ vectors | nothing may write here |

`$d018` values: `D018_HUD = $2c` (screen `$c800`, charset `$f000`), `D018_A = $0a` (screen `$c000`,
charset `$e800`), `D018_B = $1a` (screen `$c400`), `D018_FLIP = $02` (xor: charset `$e800` <->
`$e000`). The IRQ code in `src/irq.asm` is unchanged (same lines, same cycle counts): only these
constants differ. Screen A <-> B stays a single `eor #$10`, the flip a single `eor #D018_FLIP`.

The tables that were at `$c000-$cacf` moved down by exactly `$0c00`, so every page offset is
unchanged (nothing in the code relies on page alignment beyond that).

Start order (`main.asm`): `copy_tables` first; the charsets and screens are built while the VIC
still shows bank 0 (the KERNAL screen); the switch to bank 3 and `$d018 = D018_HUD` happens just
before `irq_init`, when everything the VIC will fetch is ready (no garbage frame).

Checks (measured, X64 IDE, PAL and NTSC; see `docs/PERFORMANCE.md`, section M2.4e): draw list, top
9 rows of both buffers, mirror rows, all 241 static characters and their flipped copies, the
combined characters, self-test output, all byte for byte against `tools/view_ref.py` and
`tools/pillar_map.py`.
