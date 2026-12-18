; The probe's forward view: rows VIEW_TOP_ROW..HUD_TOP_ROW-1 (18 rows).
; Pillars are solid multicolour characters (CH_NEAR/CH_MID/CH_FAR: all pixels
; one colour), symmetric about the horizon (the camera is at half a pillar's
; height). The shade comes from the character, not colour RAM (which is filled
; once at start): see main.asm. build_view (src/project.asm) leaves a draw
; list, far to near, so drawing in list order is the painter's algorithm.
; The list is already clipped to columns 0..39, so no edge test is needed here.
; Everything is drawn into the hidden view screen (back_off = 0 for VIEW_A,
; 4 for VIEW_B, added to the high byte); main.asm flips it in at the next frame.
; M2 replaces this with partial-width/height edge characters.
;
; Zero page: $16 P_CHAR, $25 P_W1, $26 P_ROWS, $27 P_IDX.

P_CHAR = $16            ; character of the pillar being drawn
P_W1 = $25              ; width - 1
P_ROWS = $26            ; rows left
P_IDX = $27             ; draw list index

CV_A = VIEW_A+VIEW_TOP_ROW*40
CV_B = VIEW_B+VIEW_TOP_ROW*40

; Fills the 720 view bytes of the hidden screen with spaces (all pixels
; background): 16 stores per loop turn, stride 45.
clear_view:
    lda back_off
    bne clear_view_b
clear_view_a:
    lda #CH_EMPTY
    ldx #44
cva_loop:
    sta CV_A,x
    sta CV_A+45,x
    sta CV_A+90,x
    sta CV_A+135,x
    sta CV_A+180,x
    sta CV_A+225,x
    sta CV_A+270,x
    sta CV_A+315,x
    sta CV_A+360,x
    sta CV_A+405,x
    sta CV_A+450,x
    sta CV_A+495,x
    sta CV_A+540,x
    sta CV_A+585,x
    sta CV_A+630,x
    sta CV_A+675,x
    dex
    bpl cva_loop
    rts

clear_view_b:
    lda #CH_EMPTY
    ldx #44
cvb_loop:
    sta CV_B,x
    sta CV_B+45,x
    sta CV_B+90,x
    sta CV_B+135,x
    sta CV_B+180,x
    sta CV_B+225,x
    sta CV_B+270,x
    sta CV_B+315,x
    sta CV_B+360,x
    sta CV_B+405,x
    sta CV_B+450,x
    sta CV_B+495,x
    sta CV_B+540,x
    sta CV_B+585,x
    sta CV_B+630,x
    sta CV_B+675,x
    dex
    bpl cvb_loop
    rts

; Draws DL_COUNT entries: column DL_COL, width DL_WID, half height DL_HALF
; rows above and below HORIZON_ROW, character DL_COLOR. The row pointer starts
; at the pillar's first column, Y counts the width down, a row is 40 bytes on.
; No colour RAM is touched.
draw_pillars:
    ldx #0
    cpx DL_COUNT
    beq dp_done
dp_loop:
    stx P_IDX
    lda DL_COLOR,x
    sta P_CHAR
    lda DL_WID,x
    sec
    sbc #1
    sta P_W1
    lda #HORIZON_ROW
    sec
    sbc DL_HALF,x
    tay                 ; first row
    lda DL_HALF,x
    asl
    sta P_ROWS
    lda row_lo,y
    clc
    adc DL_COL,x
    sta ZP_PTR
    lda row_hi,y
    adc back_off        ; high byte + carry of the low add + buffer offset
    sta ZP_PTR+1
dp_row:
    ldy P_W1
    lda P_CHAR
dp_cell:
    sta (ZP_PTR),y
    dey
    bpl dp_cell
    lda ZP_PTR
    clc
    adc #40
    sta ZP_PTR
    bcc dp_nc
    inc ZP_PTR+1
dp_nc:
    dec P_ROWS
    bne dp_row
    ldx P_IDX
    inx
    cpx DL_COUNT
    bne dp_loop
dp_done:
    rts
