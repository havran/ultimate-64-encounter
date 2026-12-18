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
;   $0801-            BASIC stub, code, data (must end below $3000)
;   $0400-$07e7       HUD screen: rows 0-1 and 20-24 (text), always $d018 $1e
;   $3000-$33e7       view screen A, $3400-$37e7 view screen B (rows 2-19 are
;                     the view; the other rows of A/B are unused)
;   $3800-$3fff       RAM charset: ROM charset copy at start, then CH_NEAR,
;                     CH_MID, CH_FAR (solid multicolour cells) redefined
;   $d800             colour RAM: view rows 2-19 = VIEW_COLOR (8, multicolour
;                     cell, %11 colour 0 black) written once at start; text
;                     cells use colours 1/7 (below 8: hires text)
;   $c000-$cfff       RAM tables (src/math.asm, src/project.asm)
;   zero page $02-$27 (view), $e0-$e6, $eb-$ef (world), $f0-$f4 (math),
;                     $f7-$fe (text/screen pointers)
; $01 = $35: BASIC and KERNAL banked out, our own IRQ/NMI vectors at $fffa-$ffff.
; VIC bank 0 ($dd00 = 3): the VIC sees RAM at $0400/$3000/$3400/$3800.

SCREEN = $0400          ; HUD/title screen
COLOR = $d800
COLOR_OFFSET_HI = >(COLOR-SCREEN)
VIEW_A = $3000
VIEW_B = $3400
CHARSET = $3800

; $d018 = screen address / $400 << 4 | charset address / $800 << 1
D018_HUD = $1e          ; screen $0400, charset $3800
D018_A = $ce            ; screen $3000
D018_B = $de            ; screen $3400 (D018_A xor $10)

; characters (the ROM set uses only $00-$7f, text uses $00-$3f)
CH_EMPTY = $20          ; space: all pixels %00 = background ($d021 sky/ground)
CH_NEAR = $e0           ; all pixels %11 = colour RAM low bits (VIEW_COLOR&7 = black)
CH_MID = $e1            ; all pixels %01 = $d022
CH_FAR = $e2            ; all pixels %10 = $d023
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
    lda #4
    sta back_off            ; drawing goes to VIEW_B first, VIEW_A is shown
    lda #D018_A
    sta view_d018
    ; VIC bank 0 (bits 0-1 of $dd00 = %11, both lines outputs)
    lda $dd02
    ora #3
    sta $dd02
    lda $dd00
    ora #3
    sta $dd00
    lda #$1b
    sta $d011
    lda #$d8                ; multicolour on, 40 columns
    sta $d016
    lda #D018_HUD
    sta $d018
    lda #MID_COLOR
    sta $d022
    lda #FAR_COLOR
    sta $d023
    lda #<nmi_handler
    sta $fffa
    lda #>nmi_handler
    sta $fffb
    jsr copy_charset
    jsr detect_video
    jsr mul_init
    jsr world_init
    jsr pm_init
    lda #SELFTEST
    beq no_selftest
    jsr run_selftest
    jsr run_hashtest
no_selftest:
    jsr clear_screen
    jsr fill_view_color
    jsr draw_texts
    jsr draw_video_label
    jsr clear_view_a
    jsr clear_view_b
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
    jsr read_input
    jsr pass_meter          ; HUD frame meter and histogram (src/hud.asm)
ml_tick:
    jsr update_player
    dec ml_n
    bne ml_tick
    jsr build_view
ml_flipwait:
    lda flip_req
    bne ml_flipwait
    jsr clear_view
    jsr draw_pillars
    jsr update_hud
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

; Copies the ROM charset (upper case / graphics set, 2 KB) to CHARSET and
; defines the solid pillar characters. The character ROM is mapped in at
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
    ldx #7
cc_def:
    lda #$ff
    sta CHARSET+CH_NEAR*8,x
    lda #$55
    sta CHARSET+CH_MID*8,x
    lda #$aa
    sta CHARSET+CH_FAR*8,x
    dex
    bpl cc_def
    rts

    .include "src/video.asm"
    .include "src/irq.asm"
    .include "src/input.asm"
    .include "src/world.asm"
    .include "src/collide.asm"
    .include "src/project.asm"
    .include "src/view.asm"
    .include "src/hud.asm"
    .include "src/math.asm"
    .include "src/tables.inc"
    .include "src/sintab.inc"
    .include "src/hashtab.inc"
    .include "src/viewtab.inc"
    .include "src/colltab.inc"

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
