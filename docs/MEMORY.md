# Memory layout (M2.8, VIC bank 3)

All VIC data lives in VIC bank 3 (`$c000-$ffff`, `$dd00` bits 0-1 = `%00`), so the code can grow
from `$0801` up to `$3fff`. Reference copy of the comment at the top of `main.asm`.

| Range | What | Notes |
|---|---|---|
| `$0400-$07ff` | free | was the HUD screen |
| `$0801-$320d` | BASIC stub, code, variables, data tail | measured (X64 IDE build): PRG 10765 bytes (M2.8; 10796 at M2.7, 10064 at M2.5) |
| after the code | data tail (sin 320, hash 256, collision reciprocal 80, `cullarc` 450 since M2.7: 225 entries each of `arc_start` / `arc_len`) | loads last; `copy_tables` moves sin/hash/coll to `$5000` first thing at start |
| `$320e-$3dff` | free, code room (M2.7: the code must stay below `$3e00`) | 3058 bytes; the tail follows the code (it may load over `$4000+`, which is fine: it is only read by `copy_tables`, and must end below `$5000`) |
| `$4000-$42ff` | ring cache of the pillar cells, saved draw lists (M2.4h: two slots per buffer, `$4200-$42ff`) | `RING_PX/PZ`, `SV_L/R/HALF/COL` |
| `$4300-$431f` | M2.4h round 2: `MT_LIST` `$4300` (16 pillar indices whose top row `mirror_top` copies to the bottom half), `MR_LIST` `$4310` (16 indices mirrored as a rectangle by `mirror_new`) | `MT_LIST`, `MR_LIST` |
| `$3e00-$3fff` | M2.7: reciprocal table `RCP_LO $3e00`, `RCP_HI $3f00` (was `$4400/$4500`) | `rcp_init` |
| `$4400-$4fff` | half-width tables hw[n] for n = -2..3, low and high page each (M2.7: n = -2 at `$4400/$4500`, n = -1 `$4600/$4700`, 0 `$4800/$4900`, 1 `$4a00/$4b00`, 2 `$4c00/$4d00`, 3 `$4e00/$4f00`) | `rcp_init` |
| `$5000-$535f` | sin, hash, collision reciprocal | copied from the PRG tail |
| `$5400-$b3ff` | per-heading product tables (24 KB) | `tb_init` |
| `$b400-$b5ff` / `$b600-$b7ff` | `SQ_LO` / `SQ_HI` | was `$c000/$c200` |
| `$b800-$ba0f` | self-test output (`TEST_OUT` `$b800`, `HASH_OUT` `$b810`, `HASHZ_OUT` `$b910`) | was `$c400-$c60f` |
| `$ba10-$ba6f` | draw list `DL_COUNT $ba10`, `DL_L $ba20`, `DL_R $ba30`, `DL_HALF $ba40`, `DL_COLOR $ba50`, `DL_DEPTH $ba60` | was `$c610..` |
| `$ba80-$bac7` | frame-meter histogram `HIST_LO $ba80`, `HIST_HI $baa0`, `FS_LO $bac0`, `FS_HI $bac4` | was `$c680..` |
| `$bb00-$bcbf` | pillar list `PL_RX $bb00`, `PL_RZ $bb40`, `PL_AX $bb80`, `PL_LX $bbc0`, `PL_AZ $bc00`, `PL_LZ $bc40`, `PL_CI $bc80` | was `$c700..` |
| `$bd00-$bdff` | survivors `SV_DL $bd00`, `SV_DH $bd40`, `SV_LL $bd80`, `SV_LH $bdc0` | was `$c900..` |
| `$be00-$becf` | combined-character pair cache (`CT_O $be00`, `CT_N $be40`, `CT_R $be80`), build buffer `CB_T $bec0` (+8: its flipped copy) | was `$ca00..` |
| `$bed0-$beff` | free (48 bytes) | |
| `$bf00-$bfff` | `OA`: pixel union of every view character, indexed by code (M2.4f; static codes made in `gen_view_charset`, spare codes set when a combined character is built) | |
| `$c000-$c3e7` | view screen A (`VIEW_A`) | rows 2-19 used; `$d018` high nibble 0 |
| `$c400-$c7e7` | view screen B (`VIEW_B`) | `D018_B = D018_A xor $10` |
| `$c800-$cbe7` | HUD screen (`SCREEN`) | `$d018 = $2c` |
| `$cc00-$cfff` | reserved for sprite data (16 blocks, pointers `$30-$3f`) | unused; sprite pointers sit at `$c3f8` / `$c7f8` / `$cbf8` |
| `$d000-$dfff` | I/O (colour RAM `$d800` written once at start) | RAM below it is not used (the CPU cannot write it with I/O in) |
| `$e000-$e7ff` | `CHARSET_F`: flipped copy of `VCHARSET` | `$d018` charset bits 4 |
| `$e800-$ed47` | `VCHARSET`: 169 generated characters (M2.8; codes 169-191 unused) | `$d018` charset bits 5 |
| `$ee00-$eff7` | spare codes 192-223 (buffer A), 224-254 (buffer B): combined characters (flipped copies at `$e600-$e7f7`) | |
| `$f000-$f7ff` | `CHARSET`: HUD charset (ROM copy) | `$d018` charset bits 6 |
| `$f800-$fbff` | M2.4g rotation tables: `RQ_LO $f800`, `RQ_HI $f900` (n^2/4 >> 4), `RD_LO $fa00`, `RD_HI $fb00` (x^2/4 >> 3, x signed byte) | `rot_init` (src/project.asm) |
| `$fc00-$fdff` | M2.5 half-width table hw[4] (depth 32-64 units): `HW4_LO $fc00`, `HW4_HI $fd00` | `rcp_init` (src/project.asm) |
| `$fe00-$fff9` | free (506 bytes) | |
| `$fffa-$ffff` | our NMI / reset / IRQ vectors | nothing may write here |

`$d018` values: `D018_HUD = $2c` (screen `$c800`, charset `$f000`), `D018_A = $0a` (screen `$c000`,
charset `$e800`), `D018_B = $1a` (screen `$c400`), `D018_FLIP = $02` (xor: charset `$e800` <->
`$e000`). Screen A <-> B stays a single `eor #$10`, the flip a single `eor #D018_FLIP`.

The tables that were at `$c000-$cacf` moved down by exactly `$0c00`, so every page offset is
unchanged (nothing in the code relies on page alignment beyond that).

Start order (`main.asm`): `copy_tables` first; the charsets and screens are built while the VIC
still shows bank 0 (the KERNAL screen); the switch to bank 3 and `$d018 = D018_HUD` happens just
before `irq_init`, when everything the VIC will fetch is ready (no garbage frame).

Checks (measured, X64 IDE, PAL and NTSC; see `docs/PERFORMANCE.md`, section M2.4e): draw list, top
9 rows of both buffers, mirror rows, all 241 static characters and their flipped copies, the
combined characters, self-test output, all byte for byte against `tools/view_ref.py` and
`tools/pillar_map.py`.

M2.4f zero page: `$b7` `P_U` (column groups drawn so far), `$b8` `P_OV` (overlap of the current pillar), `$bb` `G_I` (charset generator index into `OA`), `$bc` / `$be` `P_LF` / `P_RF` (edge cell already covered), `$d8/$d9` `P_BP` (pointer to the bottom row of the hidden buffer).

M2.4g: zero page `$c0` `V_G` (rotation angle G), `$c1` `V_M`, `$c2/$c3` `V_TLL/V_TLH` (lateral term). The data tail grew by `src/sin16tab.inc` (640 bytes: `sin16_lo`, `sin16_hi`, 16-bit sine `round(127*256*sin)`, read only by `tb_init`, not copied). PRG 8309 bytes (measured, X64 IDE build, was 7285).

M2.4h: zero page `$d0` `bv_head` (base heading of the cached pillar terms, `$ff` at start; src/project.asm). `$58-$5f` are shared by the scan scratch (`S_*`) and the redraw pointers (`RD_OO`, `RD_OC`, `RD_I`, `RD_K`, `RD_LC1`, `RD_IDX`, `RD_SLOT`, `RD_NO`; src/view.asm); they never live at the same time. `$4200-$42ff`: saved draw lists, four slots of 16 entries per array (`SV_L $4200`, `SV_R $4240`, `SV_HALF $4280`, `SV_COL $42c0`; slot = buffer * 2 + `sv_cur[buffer]`). `src/cullarc.inc` regenerated with `WIDEN = 3` (arc entries 2 longer, same size). PRG 8882 bytes (measured, X64 IDE build, was 8309).

M2.4h round 2 (redraw): zero page `$5e` `RD_T`, `$69` `MT_N`, `$6a` `P_STOP` (column stop of the unrolled bodies `dca_jmp` / `dcb_jmp`), `$6b` `MR_N`; all inside `$58-$6b`, used only while `draw_pillars` / `mirror_*` run. Plain pillars write rows 1.. of every column into both screen halves (`dpr_go` / `dpr_b`), so only their top row goes through `mirror_top`; combined-character pillars are mirrored as rectangles. The clean build is 9228 bytes (measured, X64 IDE, was 8882 after round 1; end of the PRG $2c0d, data tail included), 0 errors, 0 warnings.

M2.4i (frame rate option): no address changes and no zero page. New file `src/pace.asm` (code and about 30 bytes of variables: `pace`, `pace_full`, `fr_since`, `pass_go`, `cpu_mhz`, `turbo_on`, `tu_mhz`, `speed_req`, `keys_down`, `keys_now`, `kb_row`, and `joy_buf` (16 bytes, src/input.asm), `vec_hz`, `vec_hud`, `tu_*`); turbo IRQ handlers `irq_horizon_t` / `irq_hud_t` at the end of `src/irq.asm`. Registers written: `$d031` (turbo speed), `$dc02` / `$dc03` / `$dc00` (CIA 1 port directions and `$ff`, for the F1 / F3 scan). The clean build is 10033 bytes (measured, X64 IDE, was 9228), 0 errors, 0 warnings.

M2.5 (near limit): the half-width table of normalisation n = 4 (depth 32-64 units) is at `$fc00` (low bytes) and `$fd00` (high bytes), made by `rcp_init`; `$fc00-$fff9` was free before, `$fe00-$fff9` (506 bytes) still is. The collision table `colltab.inc` is now 80 entries (COLL_R 80, was 96) and `cullarc.inc` was regenerated (D0 = 30 units); both live in the data tail, no address changes. The clean build is 10064 bytes (measured, X64 IDE, was 10033), 0 errors, 0 warnings.

M2.7 (longer view with turbo): view radius 4 cells at 1 MHz, 7 cells with turbo (the circle a*a + b*b < 64, 193 of 225 cells). The reciprocal table moved to `$3e00/$3f00` and the half-width table for normalisation n = -2 (depth near 2048 units, where the rotation can push D over 16384 again) took its old place at `$4400/$4500`. `src/cullarc.inc` is now 15 x 15 (cell index `PL_CI` = RZ * 15 + RX, cell offsets stored + 7); the 9 x 9 window of radius 4 is its middle, with identical arcs (checked: 0 differing cells). The per-heading `RS` product tables hold 15 entries per heading (`32 * (j - 7) * q`), 16 bytes a heading, same 24 KB region. New zero page `V_K $ba` (row table index while the pillar list is rebuilt). New variables in `src/project.asm`: `bv_lturbo`, `view_r`, `view_n`, `win_off` and the row tables `rw_w`, `rw_rx0`, `rw_w1`, `rw_rb` (24 bytes each: 9 rows of radius 4, then 15 rows of radius 7). `src/pace.asm`: the speed list `sp_n`, `sp_cur`, `sp_reg`, `sp_mhz` (4 + 1 entries) and the candidate table `tus_reg` / `tus_mhz`. The pillar list stays at 64 entries (`MAX_PILLARS`): the largest list in the radius 7 circle is 57 over all 65536 start cells (measured, tools/view_ref.py `pillar_at`). Clean build 10796 bytes (measured, X64 IDE, was 10064), ends at `$322c`.
