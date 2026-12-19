; Screen setup and HUD text.

; .text collapses runs of spaces (measured, X64 IDE 1.2.1): one space between
; words, separate entries for columns.
; Debug line columns on row 21 (first hex digit of each field).
HUD_X_COL = 16
HUD_Z_COL = 24
HUD_H_COL = 32
HUD_P_COL = 38          ; draw-list count (hex), label "P $" at column 35

clear_screen:
    ldx #0
cs_loop:
    lda #$20
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$2e8,x
    lda #1
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$2e8,x
    inx
    bne cs_loop
    rts

; Colour RAM of the view rows 2..19 (720 bytes), written once at start: a
; value >= 8 makes the cell multicolour; its low 3 bits are the %11 colour.
; Call after clear_screen.
fill_view_color:
    lda #VIEW_COLOR
    ldx #0
fvc_loop:
    sta COLOR+VIEW_TOP_ROW*40,x
    sta COLOR+VIEW_TOP_ROW*40+$100,x
    inx
    bne fvc_loop
    ldx #208                ; 208 more bytes: offsets $200..$2cf
fvc_rest:
    sta COLOR+VIEW_TOP_ROW*40+$1ff,x
    dex
    bne fvc_rest
    rts

; text_table entries: .word screen address, .byte colour, .text, .byte 0.
; A zero address ends the table. Letters are converted to screen codes.
draw_texts:
    lda #<text_table
    sta TXT
    lda #>text_table
    sta TXT+1
dt_next:
    ldy #0
    lda (TXT),y
    sta ZP_PTR
    sta ZP_CPTR
    iny
    lda (TXT),y
    beq dt_done
    sta ZP_PTR+1
    clc
    adc #COLOR_OFFSET_HI
    sta ZP_CPTR+1
    iny
    lda (TXT),y
    sta txt_color
    lda TXT
    clc
    adc #3
    sta TXT
    bcc dt_text
    inc TXT+1
dt_text:
    ldy #0
dt_char:
    lda (TXT),y
    beq dt_end
    cmp #$40
    bcc dt_store
    sbc #$40
dt_store:
    sta (ZP_PTR),y
    lda txt_color
    sta (ZP_CPTR),y
    iny
    bne dt_char
dt_end:
    iny
    tya
    clc
    adc TXT
    sta TXT
    bcc dt_next
    inc TXT+1
    jmp dt_next
dt_done:
    rts

; Debug line on row 21: X $xxxx Z $xxxx H $xx (integer parts, hex).
update_hud:
    lda PX_H
    ldx #HUD_X_COL
    jsr hex_out
    lda PX_L
    ldx #HUD_X_COL+2
    jsr hex_out
    lda PZ_H
    ldx #HUD_Z_COL
    jsr hex_out
    lda PZ_L
    ldx #HUD_Z_COL+2
    jsr hex_out
    lda heading
    ldx #HUD_H_COL
    jsr hex_out
    lda DL_COUNT
    ldx #HUD_P_COL
    jsr hex_out
    lda #0
    sta hx_force
    rts

; A = byte, X = column on screen row 21: writes two hex digits. M2.4h: not when the byte is the
; one shown in that column already (hx_cache; the first call, hx_force = 1, draws everything).
hex_out:
    ldy hx_force
    bne hx_do
    cmp hx_cache,x
    bne hx_do
    rts
hx_do:
    sta hx_cache,x
    pha
    lsr
    lsr
    lsr
    lsr
    jsr hex_digit
    sta SCREEN+21*40,x
    pla
    and #$0f
    jsr hex_digit
    sta SCREEN+21*40+1,x
    rts

; A = 0..15 -> screen code of its hex digit
hex_digit:
    cmp #10
    bcc hd_number
    sbc #9
    rts
hd_number:
    ora #$30
    rts

; Frame meter (M1.5), row 22: "F n" frames the last pass took (pass start to
; pass start, in video frames: 1/50 s PAL, 1/60 s NTSC; capped at 9 on screen),
; "W n" worst value of the last 50 logic ticks (one second), "PASS/S nn" passes
; in the last 50 logic ticks. pass_meter runs once per pass, right after
; read_input (ml_n = logic ticks this pass covers). Cost: about 55 cycles for
; the meter (estimate), +65 for the histogram below (estimate); once a second
; +130.
; Histogram (permanent, debug): per input class (0 idle, 1 up/down only,
; 2 left/right only, 3 both) 8 bins = frames per pass 0..6, 7 = 7 or more,
; 16 bit counters at HIST_LO / HIST_HI (index class*8 + bin), and per class the
; sum of frames at FS_LO / FS_HI. Read with guest_memory_read, see
; docs/PERFORMANCE.md.
HIST_LO = $ba80         ; 32 bytes
HIST_HI = $baa0         ; 32 bytes
FS_LO = $bac0           ; 4 bytes
FS_HI = $bac4           ; 4 bytes
MET_ROW = SCREEN+22*40
MET_F_COL = 4
MET_W_COL = 9
MET_RATE_COL = 19

; Clears the histogram and the frame sums (RAM at power-on is not zero).
pm_init:
    lda #0
    ldx #$47                ; $ba80-$bac7
pi_loop:
    sta HIST_LO,x
    dex
    bpl pi_loop
    rts

pass_meter:
    lda frame_count
    tax
    sec
    sbc pm_last
    stx pm_last
    sta pm_f
    cmp pm_worst
    bcc pm_noworst
    sta pm_worst
pm_noworst:
    cmp #10                 ; F digit, capped at 9
    bcc pm_fdig
    lda #9
pm_fdig:
    ora #$30
    sta MET_ROW+MET_F_COL
    lda joy                 ; histogram: input class and frames-per-pass bin
    and #$0f
    tay
    lda cls_tab,y
    sta pm_cls
    asl
    asl
    asl
    sta pm_base
    lda pm_f
    cmp #8
    bcc pm_bin
    lda #7
pm_bin:
    clc
    adc pm_base
    tax
    inc HIST_LO,x
    bne pm_h_ok
    inc HIST_HI,x
pm_h_ok:
    ldx pm_cls
    lda FS_LO,x
    clc
    adc pm_f
    sta FS_LO,x
    bcc pm_fs_ok
    inc FS_HI,x
pm_fs_ok:
    inc pm_passes
    lda pm_tacc             ; one second = 50 logic ticks
    clc
    adc ml_n
    sta pm_tacc
    cmp #50
    bcc pm_ret
    sbc #50
    sta pm_tacc
    lda pm_worst            ; window done: show worst and passes
    cmp #10
    bcc pm_wdig
    lda #9
pm_wdig:
    ora #$30
    sta MET_ROW+MET_W_COL
    lda #0
    sta pm_worst
    lda pm_passes
    ldx #0
    stx pm_passes
    ldx #$30
pm_tens:
    cmp #10
    bcc pm_ones
    sbc #10
    inx
    bne pm_tens
pm_ones:
    ora #$30
    sta MET_ROW+MET_RATE_COL+1
    stx MET_ROW+MET_RATE_COL
pm_ret:
    rts

; joy & $0f (bits 0 up, 1 down, 2 left, 3 right, active low) -> class
cls_tab:
    .byte 3, 3, 3, 2, 3, 3, 3, 2, 3, 3, 3, 2, 1, 1, 1, 0

pm_last:
    .byte 0
pm_f:
    .byte 0
pm_worst:
    .byte 0
pm_cls:
    .byte 0
pm_base:
    .byte 0
pm_passes:
    .byte 0
pm_tacc:
    .byte 0

txt_color:
    .byte 0
hx_force:
    .byte 1
hx_cache:
    .fill 40, 0

text_table:
    .word SCREEN+0*40+9
    .byte 1
    .text "PROBE VIEW M1 TEST BED"
    .byte 0
    .word SCREEN+21*40+2
    .byte 7
    .text "SHIELDS 4"
    .byte 0
    .word SCREEN+21*40+13
    .byte 7
    .text "X $"
    .byte 0
    .word SCREEN+21*40+21
    .byte 7
    .text "Z $"
    .byte 0
    .word SCREEN+21*40+29
    .byte 7
    .text "H $"
    .byte 0
    .word SCREEN+21*40+35
    .byte 7
    .text "P $"
    .byte 0
    .word SCREEN+22*40+2
    .byte 7
    .text "F"
    .byte 0
    .word SCREEN+22*40+7
    .byte 7
    .text "W"
    .byte 0
    .word SCREEN+22*40+12
    .byte 7
    .text "PASS/S"
    .byte 0
    .word SCREEN+22*40+24   ; M2.4i: digits are written by pace_label (src/pace.asm)
    .byte 7
    .text "00 FPS"
    .byte 0
    .word SCREEN+22*40+31
    .byte 7
    .text "00 MHZ"
    .byte 0
    .word SCREEN+23*40+2
    .byte 1             ; HUD colours stay below 8: hires cells in multicolour mode
    .text "JOY 2: LEFT/RIGHT TURN, UP/DOWN MOVE"
    .byte 0
    .word 0
