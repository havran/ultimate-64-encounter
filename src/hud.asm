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
    rts

; A = byte, X = column on screen row 21: writes two hex digits.
hex_out:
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

txt_color:
    .byte 0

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
    .word SCREEN+23*40+2
    .byte 1             ; HUD colours stay below 8: hires cells in multicolour mode
    .text "JOY 2: LEFT/RIGHT TURN, UP/DOWN MOVE"
    .byte 0
    .word 0
