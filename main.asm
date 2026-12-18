; ultimate-64-encounter - milestone 0 test bed
; A first-person pillar-field shooter for the C64 / C64 Ultimate.
; M0: raster split sky/ground/HUD, a ring of pillars that turns with the
; joystick (port 2), HUD text. No world movement yet (that is M1).
;
; Build target "main": origin $0801 (BASIC stub "10 SYS2061"), entry "start".
; Memory: program from $0801, screen $0400, ROM charset, zero page $f7-$fe.
; $01 = $35: BASIC and KERNAL banked out, our own IRQ/NMI vectors at $fffa-$ffff.

SCREEN = $0400
COLOR = $d800
COLOR_OFFSET_HI = >(COLOR-SCREEN)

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
    sta frame_flag
    sta frame_count
    sta ntsc_frame
    lda #$1b
    sta $d011
    lda #$15
    sta $d018
    lda #<nmi_handler
    sta $fffa
    lda #>nmi_handler
    sta $fffb
    jsr detect_video
    jsr clear_screen
    jsr draw_texts
    jsr draw_video_label
    jsr irq_init
    cli

; One pass a frame; the logic runs at 50 ticks a second on PAL and NTSC.
main_loop:
    lda frame_flag
    beq main_loop
    lda #0
    sta frame_flag
    jsr logic_tick
    bcc main_loop
    jsr read_input
    jsr clear_view
    jsr draw_pillars
    jsr update_hud
    jmp main_loop

nmi_handler:
    rti

    .include "src/video.asm"
    .include "src/irq.asm"
    .include "src/input.asm"
    .include "src/view.asm"
    .include "src/hud.asm"
    .include "src/tables.inc"

; variables
heading:
    .byte 0
joy:
    .byte 0
frame_flag:
    .byte 0
frame_count:
    .byte 0
