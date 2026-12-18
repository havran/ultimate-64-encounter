; The probe's forward view: rows VIEW_TOP_ROW..HUD_TOP_ROW-1 (18 rows).
; M0 draws pillars as solid reverse-space columns, symmetric about the
; horizon (the camera is at half a pillar's height). Pillars are listed far
; to near, so drawing in table order is the painter's algorithm.
; M1 replaces this with partial-width/height edge characters and a double
; buffered screen.

clear_view:
    lda #$20
    ldx #0
cv_loop:
    sta SCREEN+VIEW_TOP_ROW*40,x
    sta SCREEN+VIEW_TOP_ROW*40+240,x
    sta SCREEN+VIEW_TOP_ROW*40+480,x
    inx
    cpx #240
    bne cv_loop
    rts

; Screen column = (pillar angle - heading) + 20: a 40-unit field of view
; (56 degrees). Pillars whose left column is off screen are skipped (M0).
draw_pillars:
    ldx #0
dp_loop:
    stx pillar_index
    lda pillar_angle,x
    sec
    sbc heading
    clc
    adc #20
    cmp #40
    bcs dp_next
    sta p_col
    lda pillar_width,x
    sta p_width
    lda pillar_color,x
    sta p_color
    lda #HORIZON_ROW
    sec
    sbc pillar_half,x
    sta p_row
    lda pillar_half,x
    asl
    sta p_rows
dp_row:
    ldy p_row
    lda row_lo,y
    sta ZP_PTR
    sta ZP_CPTR
    lda row_hi,y
    sta ZP_PTR+1
    clc
    adc #COLOR_OFFSET_HI
    sta ZP_CPTR+1
    ldy p_col
    ldx p_width
dp_cell:
    cpy #40
    bcs dp_cell_done
    lda #$a0
    sta (ZP_PTR),y
    lda p_color
    sta (ZP_CPTR),y
    iny
    dex
    bne dp_cell
dp_cell_done:
    inc p_row
    dec p_rows
    bne dp_row
    ldx pillar_index
dp_next:
    inx
    cpx #PILLAR_COUNT
    bne dp_loop
    rts

pillar_index:
    .byte 0
p_col:
    .byte 0
p_width:
    .byte 0
p_color:
    .byte 0
p_row:
    .byte 0
p_rows:
    .byte 0
