; ultimate-64-encounter - milestone 1 test bed
; A first-person pillar-field shooter for the C64 / C64 Ultimate.
; M0: raster split sky/ground/HUD, a ring of pillars that turns with the
; joystick (port 2), HUD text.
; M1.2: the probe has a position on an endless plain and moves with the
; joystick (src/world.asm).
; M1.3: the view shows the real pillar field around the probe (src/project.asm
; builds a draw list, src/view.asm draws it).
; M1.3b: the logic catches up on pending ticks however long a pass takes, and
; the pass itself is cheaper (pillar cache, product tables).
; M1.3c: double buffered view screens, multicolour pillar characters with
; fixed colour RAM (no flicker, no colour RAM writes per pass).
;
; Build target "main": origin $0801 (BASIC stub "10 SYS2061"), entry "start".
; Memory map:
; M2.4e layout: all VIC data lives in VIC bank 3 ($c000-$ffff, $dd00 bits 0-1 = %00), so
; the code can grow from $0801 up to $3fff. The VIC sees RAM in the whole bank (also under
; the I/O area at $d000-$dfff); the CPU writes there only with I/O banked out, so nothing
; the main loop writes lives in $d000-$dfff. See docs/MEMORY.md.
;   $0801-            BASIC stub, code, variables, then the data tail (sin, hash, collision
;                     tables, cull arc; loaded last, sin/hash/coll copied to $5000 at start).
;                     Code room: up to $3fff (the first table, RING_PX, is at $4000)
;   $0400-$07ff       free (was the HUD screen)
;   $2000-$3fff       free (code room; was the view charsets and screens)
;   $4000-$41ff       M2.4 ring cache of the pillar cells (RING_PX $4000, RING_PZ
;                     $4100, src/project.asm); $4200-$42ff saved draw lists, M2.4h:
;                     two slots per buffer (SV_*, src/view.asm); M2.4h round 2:
;                     $4300-$430f MT_LIST (pillars whose top row is mirrored by
;                     mirror_top), $4310-$431f MR_LIST (pillars mirrored as a rectangle)
;   $3e00-$3fff       M2.7: reciprocal table of the projection (RCP_LO $3e00, RCP_HI
;                     $3f00; was $4400), generated at start by rcp_init (src/project.asm).
;                     The code must stay below $3e00 (M2.7 build: ends near $322d)
;   $4400-$4fff       M2.4b half-width tables hw[n][i] = 5 R >> (9 - n), n = -2..3,
;                     a low and a high page each, also made by rcp_init (M2.7: n = -2,
;                     view radius 7, is at $4400 / $4500; n = 4, M2.5, is at $fc00 /
;                     $fd00, see below)
;   M2.7: the pillar cell index is RZ * 15 + RX (arc table cullarc.inc: 225 entries each of
;                     arc_start / arc_len, 450 bytes in the data tail); radius 4 uses the
;                     middle 9 x 9 of it, radius 7 the circle a*a + b*b < 64 (193 cells)
;   M2.4c: $5000-$535f  sin_table (320), hash_table (256), coll_recip (96+), copied at
;                     start from the PRG end (sin_src/hash_src/coll_src)
;   M2.4c: $5400-$b3ff  per-heading product tables of all 256 headings, built at start by
;                     tb_init (about 24 KB: AS $5400, AS high $7400, RS $9400, RS high $a400)
;   M2.4e: $b400-$becf   the tables that were at $c000-$cacf, all moved down by $0c00 (same
;                     page offsets):
;                     $b400-$b5ff SQ_LO, $b600-$b7ff SQ_HI (src/math.asm)
;                     $b800-$ba0f self-test output (TEST_OUT, HASH_OUT $b810, HASHZ_OUT $b910)
;                     $ba10-$ba6f draw list (DL_*, src/project.asm)
;                     $ba80-$bac7 frame-meter histogram (HIST_*, FS_*, src/hud.asm)
;                     $bb00-$bcbf pillar list (PL_*), $bd00-$bdff survivor list (SV_D*, SV_L*)
;                     $be00-$becf pair cache and build buffer of the combined characters
;                     $bed0-$beff free (48 bytes)
;                     M2.4f: $bf00-$bfff OA, the pixel union of each view character (OA)
;   $c000-$c3e7       view screen A (VIEW_A), $c400-$c7e7 view screen B (VIEW_B); rows
;                     2-19 are the view, the other rows are unused. Sprite pointers of
;                     the future M3 sprites would sit at $c3f8 / $c7f8
;   $c800-$cbe7       HUD screen (SCREEN): rows 0-1 and 20-24 (text), always $d018 $2c
;   $cc00-$cfff       reserved for sprite data (16 blocks of 64 bytes, pointers $30-$3f),
;                     unused now
;   $d000-$dfff       I/O (colour RAM $d800: view rows 2-19 = VIEW_COLOR (8, multicolour
;                     cell, %11 colour 0 black) written once at start; text cells use
;                     colours 1/7 (below 8: hires text)). The RAM below it is not used
;   $e000-$e7ff       flipped view charset (CHARSET_F): every character of
;                     VCHARSET with its 8 rows reversed, built at start; shown for
;                     the bottom half of the view (rows 11-19) by irq_horizon
;   $e800-$ed47       view charset (VCHARSET): 169 generated characters (M2.8), code 0
;                     empty, then pillar fragments (see src/view.asm); codes 169-191
;                     are unused; the view screens use only these codes, plus
;   $ee00-$eff7       spare codes 192-223 (VIEW_A) and 224-254 (VIEW_B): combined
;                     characters built by draw_pillars (and their flipped copies in
;                     CHARSET_F at $e600-$e7f7)
;   $f000-$f7ff       HUD charset (CHARSET): ROM charset copy made at start
;   $f800-$fbff       M2.4g rotation tables made by rot_init (src/project.asm): RQ_LO $f800,
;                     RQ_HI $f900 (n^2/4 >> 4), RD_LO $fa00, RD_HI $fb00 (x^2/4 >> 3, x signed)
;   $fc00-$fdff       M2.5 half-width table hw[4][i] (depth 32 to 64 units): HW4_LO $fc00,
;                     HW4_HI $fd00, made by rcp_init (src/project.asm)
;   $fe00-$fff9       free (506 bytes); $fffa-$ffff our vectors (NMI, reset, IRQ)
;   M2.4g: src/sin16tab.inc  16-bit sine q = round(127*256*sin) (640 bytes, in the data tail,
;                     read by tb_init only; not copied)
;   M2.4c: src/cullarc.inc  arc table of the coarse cull (162 bytes, after the code)
;   zero page $02-$27 (view), $47-$57 (draw_pillars, charset generator),
;                     $58-$6b (M2.4 scan scratch and redraw box; M2.4h: $58-$5f are also
;                     the clear_old / mirror_new pointers, the scan is done by then;
;                     round 2: $5e RD_T, $69 MT_N, $6a P_STOP, $6b MR_N of the redraw),
;                     $6c-$84 (M2.4b projection scratch),
;                     $85-$a2 (M2.4c heading table pointers, player term, row base),
;                     $a3-$b6 (M2.4d combined characters, src/view.asm),
;                     $b7, $b8, $bb, $bc, $be, $d8, $d9 (M2.4f overlap test, edge flags,
;                     bottom-row pointer, charset generator index; src/view.asm),
;                     $c0-$c3 (M2.4g rotation: G, m, TL; src/project.asm),
;                     $d0 (M2.4h bv_head, the base heading of the cached terms),
;                     $e0-$e6, $eb-$ef (world), $f0-$f4 (math),
;                     $f7-$fe (text/screen pointers)
; M2.4i frame rate option (src/pace.asm, irq_top / turbo handlers in src/irq.asm): no new
; addresses besides the code and about 30 bytes of variables; no zero page. Pace 2 = half rate
; (25 / 30 fps, stock default), pace 1 = full rate (50 / 60 fps, default when turbo_check
; measures a speed-up of the C64 Ultimate turbo); F1 toggles the pace, F3 1 MHz / turbo ($d031).
; $01 = $35: BASIC and KERNAL banked out, our own IRQ/NMI vectors at $fffa-$ffff.
; VIC bank 3 ($dd00 bits 0-1 = %00): the VIC sees RAM at $c000-$ffff (no character ROM there).

SCREEN = $c800          ; HUD/title screen
COLOR = $d800
COLOR_OFFSET_HI = >(COLOR-SCREEN)
VIEW_A = $c000
VIEW_B = $c400
CHARSET = $f000         ; HUD charset (ROM copy)
VCHARSET = $e800        ; view charset (generated by gen_view_charset, src/view.asm)
CHARSET_F = $e000       ; vertically flipped copy of VCHARSET = VCHARSET - $800 (src/view.asm cmb)

; $d018 = (screen address - bank) / $400 << 4 | (charset address - bank) / $800 << 1
D018_HUD = $2c          ; screen $c800 (2), charset $f000 (6)
D018_A = $0a            ; screen $c000 (0), charset $e800 (5)
D018_B = $1a            ; screen $c400 (D018_A xor $10)
D018_FLIP = $02         ; xor: charset $e800 (bits 1-3 = 5) <-> $e000 (= 4)

; view characters: code 0 = empty, see src/view.asm for the others
CH_EMPTY = 0            ; all pixels %00 = background ($d021 sky/ground)
VIEW_COLOR = 8          ; colour RAM of the view cells: multicolour, black
MID_COLOR = 12          ; $d022, mid grey
FAR_COLOR = 11          ; $d023, far grey

; screen layout (character rows)
VIEW_TOP_ROW = 2
HORIZON_ROW = 11
HUD_TOP_ROW = 20

; raster lines (first text row starts at line 51)
LINE_TOP = 51 + VIEW_TOP_ROW * 8
LINE_HORIZON = 51 + HORIZON_ROW * 8
LINE_HUD = 51 + HUD_TOP_ROW * 8

; world 1 colours (later: per-world table)
SKY_COLOR = 14
GROUND_COLOR = 5
HUD_COLOR = 0

; most logic ticks run in one pass: a stall cannot spiral (8 ticks = 0.16 s)
MAX_CATCHUP = 8

; zero page
TXT = $f7
ZP_PTR = $fb
ZP_CPTR = $fd

; BASIC stub at $0801: 10 SYS2061
    .byte $0b, $08, $0a, $00, $9e, $32, $30, $36, $31, $00, $00, $00

start:
    sei
    cld
    ldx #$ff
    txs
    lda #$35
    sta $01
    lda #TURBO_D031         ; M2.4i: ask for the turbo first, so the start-up work already runs fast
    sta $d031               ; (no effect on a stock C64; measured by turbo_check below)
    lda #$ff
    sta $dc02               ; CIA 1 port A: outputs (joystick 2 lines, keyboard columns)
    sta $dc00
    lda #0
    sta $dc03               ; port B: inputs (keyboard rows)
    jsr copy_tables         ; the data tables at the end of the PRG -> $5000 (first: the tail may load over $4000+)
    lda #$7f
    sta $dc0d
    sta $dd0d
    lda $dc0d
    lda $dd0d
    lda #0
    sta $d015
    sta $d020
    sta heading
    sta ticks_in
    sta ticks_out
    sta frame_count
    sta ntsc_frame
    sta flip_req
    sta DL_COUNT            ; build_view's first pass only scans (src/project.asm)
    lda #$ff
    sta bv_head             ; M2.4h: no base heading yet (src/project.asm)
    lda #4
    sta back_off            ; drawing goes to VIEW_B first, VIEW_A is shown
    lda #D018_A
    sta view_d018
    lda #$1b
    sta $d011
    lda #$d8                ; multicolour on, 40 columns
    sta $d016
    lda #MID_COLOR
    sta $d022
    lda #FAR_COLOR
    sta $d023
    lda #<nmi_handler
    sta $fffa
    lda #>nmi_handler
    sta $fffb
    jsr copy_charset
    jsr gen_view_charset    ; src/view.asm
    jsr flip_charset
    jsr detect_video
    jsr mul_init
    jsr rcp_init            ; M2.4b reciprocal table at $3e00 (M2.7), half-width tables (src/project.asm)
    jsr tb_init             ; M2.4c heading tables $5400-$b3ff (src/project.asm)
    jsr rot_init            ; M2.4g quarter-square tables of the turn $f800-$fbff (src/project.asm)
    jsr world_init
    jsr pm_init
    jsr turbo_check         ; M2.4i: measure the CPU speed, choose the default pace (src/pace.asm)
    lda #SELFTEST
    beq no_selftest
    jsr run_selftest
    jsr run_hashtest
no_selftest:
    jsr clear_screen
    jsr fill_view_color
    jsr draw_texts
    jsr draw_video_label
    jsr pace_label          ; M2.4i: "NN FPS NN MHZ" digits
    lda #9                  ; the start clears and mirrors the whole top half
    sta RD_ROWS
    lda #39
    sta RD_CMAX
    lda #$ff
    sta RD_CM1
    jsr clear_view_a
    jsr mirror_view_a       ; bottom halves start empty too
    jsr clear_view_b
    jsr mirror_view_b
    ; Switch to VIC bank 3 ($c000-$ffff) only now, when its screens and charsets are ready
    ; (bits 0-1 of $dd00 = %00, both lines outputs), then the HUD screen and charset.
    lda $dd02
    ora #3
    sta $dd02
    lda $dd00
    and #$fc
    sta $dd00
    lda #D018_HUD
    sta $d018
    jsr irq_init
    cli

; Logic runs 50 ticks a second on PAL and NTSC: irq_hud adds to ticks_in once
; per tick (every frame on PAL, 5 of 6 on NTSC), the loop runs update_player
; once per pending tick (at most MAX_CATCHUP, the rest are dropped), then
; builds and draws once. ticks_in is only written by the IRQ, ticks_out only
; here, so reading ticks_in once needs no interrupt lock.
; Drawing goes to the hidden view screen (back_off: 0 = VIEW_A, 4 = VIEW_B).
; When it is done the loop sets pend_d018 and flip_req; irq_top shows the new
; screen at the top of the next frame and clears flip_req. The loop waits for
; flip_req = 0 before it clears the screen that was shown until then. The IRQ
; keeps counting ticks_in meanwhile, so the catch-up still sees every tick.
main_loop:
    lda pass_go             ; M2.4i: half rate: a pass starts only after a flip (pass_go, irq_top);
    ora pace_full           ; full rate ($ff): no gating, as before
    beq main_loop
    lda ticks_in
    sta ml_in
    sec
    sbc ticks_out
    beq main_loop
    cmp #MAX_CATCHUP+1
    bcc ml_cap
    lda #MAX_CATCHUP
ml_cap:
    sta ml_n
    lda ml_in
    sta ticks_out
    lda #0
    sta pass_go             ; the next pass (half rate) waits for the next flip
    jsr read_input
    jsr pass_meter          ; HUD frame meter and histogram (src/hud.asm)
ml_tick:
    jsr joy_tick            ; "joy" = the sample of this tick (src/input.asm)
    jsr update_player
    dec ml_n
    bne ml_tick
    jsr build_view          ; returns at once when nothing moved (bv_ran = 0)
    jsr redraw_prepare      ; same list as the hidden screen holds? else the old list is kept
    lda bv_ran              ; M2.4h: the HUD digits go in before the flip wait (HUD screen, not
    beq ml_nohud            ; the hidden view screen: no need to wait, and it is free time then)
    jsr update_hud
ml_nohud:
ml_flipwait:
    lda flip_req
    bne ml_flipwait
    jsr redraw_run          ; clear old, draw, mirror (skipped when nothing differs)
    lda view_d018           ; stable: only the IRQ writes it, and flip_req = 0
    eor #$10                ; D018_A <-> D018_B
    sta pend_d018
    lda back_off
    eor #4
    sta back_off            ; next pass draws into the screen shown until the flip
    lda #1
    sta flip_req
    jmp main_loop

nmi_handler:
    rti

; Copies the ROM charset (upper case / graphics set, 2 KB) to CHARSET (the HUD
; charset; the view has its own, VCHARSET). The character ROM is mapped in at
; $d000 with $01 = $31 while interrupts are off (call before cli).
copy_charset:
    lda #$31
    sta $01
    ldx #0
cc_loop:
    lda $d000,x
    sta CHARSET,x
    lda $d100,x
    sta CHARSET+$100,x
    lda $d200,x
    sta CHARSET+$200,x
    lda $d300,x
    sta CHARSET+$300,x
    lda $d400,x
    sta CHARSET+$400,x
    lda $d500,x
    sta CHARSET+$500,x
    lda $d600,x
    sta CHARSET+$600,x
    lda $d700,x
    sta CHARSET+$700,x
    inx
    bne cc_loop
    lda #$35
    sta $01
    rts

; Builds CHARSET_F: all 256 characters of VCHARSET with their 8 rows in reverse
; order (row i -> row 7-i). Call after gen_view_charset, before cli (uses ZP_PTR
; and ZP_CPTR). About 256 x 160 cycles = 41k cycles once (estimate).
flip_charset:
    lda #<VCHARSET
    sta ZP_PTR
    lda #>VCHARSET
    sta ZP_PTR+1
    lda #<CHARSET_F
    sta ZP_CPTR
    lda #>CHARSET_F
    sta ZP_CPTR+1
    ldx #0                  ; 256 characters (X wraps to 0 after the last)
fc_char:
    ldy #0
    lda (ZP_PTR),y
    ldy #7
    sta (ZP_CPTR),y
    ldy #1
    lda (ZP_PTR),y
    ldy #6
    sta (ZP_CPTR),y
    ldy #2
    lda (ZP_PTR),y
    ldy #5
    sta (ZP_CPTR),y
    ldy #3
    lda (ZP_PTR),y
    ldy #4
    sta (ZP_CPTR),y
    ldy #4
    lda (ZP_PTR),y
    ldy #3
    sta (ZP_CPTR),y
    ldy #5
    lda (ZP_PTR),y
    ldy #2
    sta (ZP_CPTR),y
    ldy #6
    lda (ZP_PTR),y
    ldy #1
    sta (ZP_CPTR),y
    ldy #7
    lda (ZP_PTR),y
    ldy #0
    sta (ZP_CPTR),y
    clc
    lda ZP_PTR
    adc #8
    sta ZP_PTR
    bcc fc_n1
    inc ZP_PTR+1
fc_n1:
    clc
    lda ZP_CPTR
    adc #8
    sta ZP_CPTR
    bcc fc_n2
    inc ZP_CPTR+1
fc_n2:
    dex
    bne fc_char
    rts

    .include "src/video.asm"
    .include "src/irq.asm"
    .include "src/input.asm"
    .include "src/world.asm"
    .include "src/collide.asm"
    .include "src/project.asm"
    .include "src/view.asm"
    .include "src/hud.asm"
    .include "src/pace.asm"         ; M2.4i
    .include "src/math.asm"
    .include "src/tables.inc"

; M2.4c: the data tables (sin, hash, collision reciprocal; 672 bytes, src/*tab.inc, included
; at the very end of the PRG, so the code may grow to $3fff and the tail then loads from
; $4000 on, over the tables of M2.4) are copied to SIN_HOME first thing at the start, before
; anything writes $4000+. The tail must end below $5000 (the copy runs upwards). The code
; refers to the tables at their home addresses (sin_table, hash_table, coll_recip, cos_table).
SIN_HOME = $5000
sin_table = SIN_HOME
hash_table = sin_table + 320
coll_recip = hash_table + 256

copy_tables:
    ldx #0
ct_l:
    lda sin_src,x
    sta SIN_HOME,x
    lda sin_src+$100,x
    sta SIN_HOME+$100,x
    lda sin_src+$200,x
    sta SIN_HOME+$200,x
    inx
    bne ct_l
    rts

; variables
heading:
    .byte 0
joy:
    .byte 0
frame_count:
    .byte 0
ticks_in:
    .byte 0
ticks_out:
    .byte 0
ml_in:
    .byte 0
ml_n:
    .byte 0
flip_req:
    .byte 0
view_d018:
    .byte 0
pend_d018:
    .byte 0
back_off:
    .byte 0

; Data tables last (M2.4c): they may end above $2000, the code and variables above must not.
    .include "src/sintab.inc"
    .include "src/hashtab.inc"
    .include "src/colltab.inc"
    .include "src/sin16tab.inc"     ; M2.4g: read once by tb_init at start (stays where it loads)
