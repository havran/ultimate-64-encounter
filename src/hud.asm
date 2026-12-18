; Screen setup and HUD text.

; .text collapses runs of spaces (measured, X64 IDE 1.2.1): one space between
; words, separate entries for columns.
HEADING_POS = 21*40+29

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

update_hud:
    lda heading
    lsr
    lsr
    lsr
    lsr
    jsr hex_digit
    sta SCREEN+HEADING_POS
    lda heading
    and #$0f
    jsr hex_digit
    sta SCREEN+HEADING_POS+1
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
    .text "PROBE VIEW M0 TEST BED"
    .byte 0
    .word SCREEN+21*40+2
    .byte 7
    .text "SHIELDS 4"
    .byte 0
    .word SCREEN+21*40+20
    .byte 7
    .text "HEADING $00"
    .byte 0
    .word SCREEN+23*40+2
    .byte 15
    .text "JOY 2: LEFT/RIGHT TURN, FIRE FLASH"
    .byte 0
    .word 0
