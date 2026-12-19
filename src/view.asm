; The probe's forward view: rows VIEW_TOP_ROW..HUD_TOP_ROW-1 (18 rows).
; Pillars are multicolour characters symmetric about the horizon (the camera is
; at half a pillar's height). The shade comes from the character, not colour RAM
; (which is filled once at start): see main.asm. build_view (src/project.asm)
; leaves a draw list, far to near, so drawing in list order is the painter's
; algorithm. The list is already clipped to pixels 0..159, so no edge test is
; needed here.
; Everything is drawn into the hidden view screen (back_off = 0 for VIEW_A,
; 4 for VIEW_B, added to the high byte); main.asm flips it in at the next frame.
;
; M2.2: only the top half (rows VIEW_TOP_ROW..HORIZON_ROW-1, 9 rows) is cleared
; and drawn. mirror_view then copies row HORIZON_ROW-1-k to row HORIZON_ROW+k
; (k = 0..8) with the same screen codes; the bottom half is shown with the
; vertically flipped charset (CHARSET_F, switched in by irq_horizon), so every
; glyph appears upside down there: a mirror image about the horizon.
; M2.3: partial characters. The view charset (VCHARSET $e800, generated at start by
; gen_view_charset below) has 241 characters: code 0 = empty, and for each
; shade (near %11, mid %01, far %10) every contiguous run of pixels a..b inside the
; 4-pixel cell (10 runs) times every fill height 1..8 rows from the cell bottom:
;   code = shade base + run * 8 + rows - 1,  shade base = 1 + shade * 80 (1, 81, 161)
;   runs ordered (0,0) (0,1) (0,2) (0,3) (1,1) (1,2) (1,3) (2,2) (2,3) (3,3)
; The draw list holds left/right x in pixels (0..159) and the half height in pixel
; rows (1..72); the pillar's top cell has the fill height (H-1)%8+1, the cells below
; it are full (8 rows), and the left/right edge cells use the runs (a,3) / (0,b).
;
; Zero page: $25-$27, $47-$52 (draw_pillars), $53-$57 (gen_view_charset).

P_SB = $47              ; shade base code of the pillar (1 near, 81 mid, 161 far)
P_T = $48               ; half height in pixel rows - 1
P_TR1 = $49             ; filled rows - 1 of the top cell (0..7)
P_B = $4a               ; right pixel inside its cell (0..3)
P_A4 = $4b              ; 4 * left pixel inside its cell (0, 4, 8, 12)
P_LC = $4c              ; left cell column
P_BL = $4d              ; base code of the left column (shade + run offset)
P_BB = $4e              ; base code of body columns
P_BR = $4f              ; base code of the right column
P_CL = $50              ; code to store now: left, body, right
P_CB = $51
P_CR = $52
P_W1 = $25              ; width in cells - 1
P_ROWS = $26            ; rows left below the top row
P_IDX = $27             ; draw list index

; M2.4d combined characters: where a partial cell of a nearer pillar lands on a cell that
; already shows something, the cell gets a character built pixel by pixel (see cmb below).
; Spare codes: 241..247 for VIEW_A, 248..254 for VIEW_B, counted from the start of each
; draw into that buffer, so the screen being shown never changes under the viewer.
CB_N = $a3              ; code of the nearer pillar's cell
CB_O = $a4              ; code the cell shows now
CB_M = $a5              ; pixel mask of the nearer cell (run mask)
CB_NM = $a6             ; not CB_M
CB_SM = $a7             ; shade pixel byte and mask
CB_S = $a8              ; shade pixel byte of the pillar ($ff, $55, $aa)
CB_TOP = $a9            ; 8 - filled rows of the nearer cell (first filled row)
CB_Y = $aa
CB_OR = $ab             ; or of what remains of the old character
CB_TMP = $ac
CB_NXT = $ad            ; next spare code
CB_END = $ae            ; first code that is not spare
CT_CNT = $af            ; entries in the pair cache
CB_LO = $b0             ; body loop of the top row: last old code and its result
CB_LR = $b1
CB_RLO = $b2            ; rows below the top row: last old code at the right / left edge
CB_RLR = $b3            ; and the result stored for it
CB_LLO = $b4
CB_LLR = $b5
CT_O = $be00            ; pair cache: old code, near code, result (CT_MAX entries each)
CT_N = $be40
CT_R = $be80
CB_T = $bec0            ; 8 bytes: the combined character being built (+8: its flipped copy)
CT_MAX = 64

CV_A = VIEW_A+VIEW_TOP_ROW*40
CV_B = VIEW_B+VIEW_TOP_ROW*40
HR = HORIZON_ROW

; M2.4: redraw only what can differ. Per back buffer the state of its content is
; kept: the draw list last drawn into it (SV_*, sv_cnt) and the bounding box of
; that picture (ob_rows tallest content in rows from the horizon, ob_cmin/ob_cmax
; column span; empty = rows 0, cmin 40, cmax 0).
; redraw_prepare (before the flip wait, so it costs no time while the loop waits):
;   same list as the buffer holds -> RD_DO = 0, nothing is cleared, drawn or mirrored;
;   else copy the list into SV_*, and RD_ROWS / RD_CMAX / RD_CM1 (= cmin - 1) = the
;   union of the old and the new picture's box: clear and mirror cover that box.
; clear_view / mirror_view run an unrolled column body entered at a patched jmp so
; that only the bottom RD_ROWS rows of the top half (9 cells a column at most) are
; stored, for the columns RD_CMAX down to RD_CM1 + 1.
RD_CM1 = $63
RD_CMAX = $64
RD_ROWS = $65
RD_DO = $66
RD_BI = $67
RD_SO = $68
RD_NMIN = $69
RD_NMAX = $6a
RD_NROWS = $6b
SV_L = $4200            ; saved draw list per buffer: 16 bytes of A, then 16 of B
SV_R = $4220
SV_HALF = $4240
SV_COL = $4260

redraw_prepare:
    lda back_off
    lsr
    lsr
    sta RD_BI
    asl
    asl
    asl
    asl
    sta RD_SO
    ldx RD_BI
    lda DL_COUNT
    cmp sv_cnt,x
    bne rp_diff
    tax
    beq rp_same
    dex
rp_cmp:
    txa
    clc
    adc RD_SO
    tay
    lda DL_L,x
    cmp SV_L,y
    bne rp_diff
    lda DL_R,x
    cmp SV_R,y
    bne rp_diff
    lda DL_HALF,x
    cmp SV_HALF,y
    bne rp_diff
    lda DL_COLOR,x
    cmp SV_COL,y
    bne rp_diff
    dex
    bpl rp_cmp
rp_same:
    lda #0
    sta RD_DO
    rts
rp_diff:
    ldx RD_BI
    lda DL_COUNT
    sta sv_cnt,x
    lda #40
    sta RD_NMIN
    lda #0
    sta RD_NMAX
    sta RD_NROWS
    ldx DL_COUNT
    beq rp_bbox
    dex
rp_copy:
    txa
    clc
    adc RD_SO
    tay
    lda DL_L,x
    sta SV_L,y
    lsr
    lsr
    cmp RD_NMIN
    bcs rp_nomin
    sta RD_NMIN
rp_nomin:
    lda DL_R,x
    sta SV_R,y
    lsr
    lsr
    cmp RD_NMAX
    bcc rp_nomax
    sta RD_NMAX
rp_nomax:
    lda DL_HALF,x
    sta SV_HALF,y
    cmp RD_NROWS
    bcc rp_noh
    sta RD_NROWS
rp_noh:
    lda DL_COLOR,x
    sta SV_COL,y
    dex
    bpl rp_copy
rp_bbox:
    lda RD_NROWS            ; tallest half height -> rows from the horizon
    beq rp_rows0
    sec
    sbc #1
    lsr
    lsr
    lsr
    clc
    adc #1
rp_rows0:
    sta RD_NROWS
    ldx RD_BI               ; union with the box of the old picture
    lda ob_rows,x
    cmp RD_NROWS
    bcs rp_r1
    lda RD_NROWS
rp_r1:
    sta RD_ROWS
    lda ob_cmin,x
    cmp RD_NMIN
    bcc rp_c1
    lda RD_NMIN
rp_c1:
    sta RD_CM1
    lda ob_cmax,x
    cmp RD_NMAX
    bcs rp_c2
    lda RD_NMAX
rp_c2:
    sta RD_CMAX
    lda RD_NROWS            ; the new picture's box is the buffer's box from now on
    sta ob_rows,x
    lda RD_NMIN
    sta ob_cmin,x
    lda RD_NMAX
    sta ob_cmax,x
    dec RD_CM1
    lda #1
    sta RD_DO
    rts

redraw_run:
    lda RD_DO
    bne rr_go
    rts
rr_go:
    jsr clear_view
    jsr draw_pillars
    jmp mirror_view

sv_cnt:
    .byte 0, 0
ob_rows:
    .byte 0, 0
ob_cmin:
    .byte 40, 40
ob_cmax:
    .byte 0, 0
mul3:
    .byte 0, 3, 6, 9, 12, 15, 18, 21, 24, 27
mul6:
    .byte 0, 6, 12, 18, 24, 30, 36, 42, 48, 54

; Clears the bottom RD_ROWS rows of the top half (rows HR-RD_ROWS..HR-1) of the
; hidden screen in the columns RD_CMAX down to RD_CM1 + 1.
clear_view:
    lda back_off
    bne clear_view_b
clear_view_a:
    ldy RD_ROWS
    sec
    lda #<cva_end
    sbc mul3,y
    sta cva_jmp+1
    lda #>cva_end
    sbc #0
    sta cva_jmp+2
    lda #CH_EMPTY
    ldx RD_CMAX
cva_jmp:
    jmp cva_end             ; patched: cva_end - 3 * RD_ROWS
    sta VIEW_A+(HR-9)*40,x
    sta VIEW_A+(HR-8)*40,x
    sta VIEW_A+(HR-7)*40,x
    sta VIEW_A+(HR-6)*40,x
    sta VIEW_A+(HR-5)*40,x
    sta VIEW_A+(HR-4)*40,x
    sta VIEW_A+(HR-3)*40,x
    sta VIEW_A+(HR-2)*40,x
    sta VIEW_A+(HR-1)*40,x
cva_end:
    dex
    cpx RD_CM1
    bne cva_jmp
    rts

clear_view_b:
    ldy RD_ROWS
    sec
    lda #<cvb_end
    sbc mul3,y
    sta cvb_jmp+1
    lda #>cvb_end
    sbc #0
    sta cvb_jmp+2
    lda #CH_EMPTY
    ldx RD_CMAX
cvb_jmp:
    jmp cvb_end
    sta VIEW_B+(HR-9)*40,x
    sta VIEW_B+(HR-8)*40,x
    sta VIEW_B+(HR-7)*40,x
    sta VIEW_B+(HR-6)*40,x
    sta VIEW_B+(HR-5)*40,x
    sta VIEW_B+(HR-4)*40,x
    sta VIEW_B+(HR-3)*40,x
    sta VIEW_B+(HR-2)*40,x
    sta VIEW_B+(HR-1)*40,x
cvb_end:
    dex
    cpx RD_CM1
    bne cvb_jmp
    rts

; Copies the top half of the hidden screen to the bottom half, mirrored about
; the horizon: row HR+k = row HR-1-k, k = 0..8, one column per loop turn.
; M2.4: only the bottom RD_ROWS rows of the top half, columns RD_CMAX down to
; RD_CM1 + 1. The column body runs k = 8 down to 0 (6 bytes a step) and is
; entered at k = RD_ROWS - 1.
mirror_view:
    lda back_off
    bne mirror_view_b
mirror_view_a:
    ldy RD_ROWS
    sec
    lda #<mva_end
    sbc mul6,y
    sta mva_jmp+1
    lda #>mva_end
    sbc #0
    sta mva_jmp+2
    ldx RD_CMAX
mva_jmp:
    jmp mva_end
    lda VIEW_A+(HR-9)*40,x
    sta VIEW_A+(HR+8)*40,x
    lda VIEW_A+(HR-8)*40,x
    sta VIEW_A+(HR+7)*40,x
    lda VIEW_A+(HR-7)*40,x
    sta VIEW_A+(HR+6)*40,x
    lda VIEW_A+(HR-6)*40,x
    sta VIEW_A+(HR+5)*40,x
    lda VIEW_A+(HR-5)*40,x
    sta VIEW_A+(HR+4)*40,x
    lda VIEW_A+(HR-4)*40,x
    sta VIEW_A+(HR+3)*40,x
    lda VIEW_A+(HR-3)*40,x
    sta VIEW_A+(HR+2)*40,x
    lda VIEW_A+(HR-2)*40,x
    sta VIEW_A+(HR+1)*40,x
    lda VIEW_A+(HR-1)*40,x
    sta VIEW_A+(HR)*40,x
mva_end:
    dex
    cpx RD_CM1
    bne mva_jmp
    rts

mirror_view_b:
    ldy RD_ROWS
    sec
    lda #<mvb_end
    sbc mul6,y
    sta mvb_jmp+1
    lda #>mvb_end
    sbc #0
    sta mvb_jmp+2
    ldx RD_CMAX
mvb_jmp:
    jmp mvb_end
    lda VIEW_B+(HR-9)*40,x
    sta VIEW_B+(HR+8)*40,x
    lda VIEW_B+(HR-8)*40,x
    sta VIEW_B+(HR+7)*40,x
    lda VIEW_B+(HR-7)*40,x
    sta VIEW_B+(HR+6)*40,x
    lda VIEW_B+(HR-6)*40,x
    sta VIEW_B+(HR+5)*40,x
    lda VIEW_B+(HR-5)*40,x
    sta VIEW_B+(HR+4)*40,x
    lda VIEW_B+(HR-4)*40,x
    sta VIEW_B+(HR+3)*40,x
    lda VIEW_B+(HR-3)*40,x
    sta VIEW_B+(HR+2)*40,x
    lda VIEW_B+(HR-2)*40,x
    sta VIEW_B+(HR+1)*40,x
    lda VIEW_B+(HR-1)*40,x
    sta VIEW_B+(HR)*40,x
mvb_end:
    dex
    cpx RD_CM1
    bne mvb_jmp
    rts

; Draws DL_COUNT entries into the top half, far to near. Per pillar: cells
; lc = left>>2 .. rc = right>>2, left run (a,3), body (0,3), right run (0,b) (one
; run (a,b) if lc = rc), the column has nrows = (H-1)/8+1 cells ending at row
; HORIZON_ROW-1; the top cell has fill (H-1)%8+1 rows, the others 8. The top row is
; drawn with the codes of the partial fill, then the rows below with the full
; codes. A drawn cell replaces the whole cell (nearer pillar on top).
draw_pillars:
    lda #0
    sta CT_CNT              ; empty pair cache, spare codes of this buffer
    lda back_off
    bne dp_initb
    lda #241                ; VIEW_A: 241..247
    ldx #248
    bne dp_inits
dp_initb:
    lda #248                ; VIEW_B: 248..254
    ldx #255
dp_inits:
    sta CB_NXT
    stx CB_END
    ldx #0
    cpx DL_COUNT
    bne dp_loop
    rts
dp_loop:
    stx P_IDX
    lda DL_COLOR,x
    sta P_SB
    cmp #81                 ; the shade's pixel byte: near $ff, mid $55, far $aa
    lda #$ff
    bcc dp_shd
    lda P_SB
    cmp #161
    lda #$55
    bcc dp_shd
    lda #$aa
dp_shd:
    sta CB_S
    lda DL_HALF,x
    sec
    sbc #1
    sta P_T
    and #7
    sta P_TR1
    lda P_T
    lsr
    lsr
    lsr
    sta P_ROWS          ; rows below the top row (0..8)
    lda DL_R,x
    and #3
    sta P_B
    lda DL_R,x
    lsr
    lsr
    sta P_W1            ; right cell, then width - 1
    lda DL_L,x
    and #3
    asl
    asl
    sta P_A4
    lda DL_L,x
    lsr
    lsr
    sta P_LC
    lda P_W1
    sec
    sbc P_LC
    sta P_W1
    lda #HORIZON_ROW-1
    sec
    sbc P_ROWS
    tay                 ; top row
    lda row_lo,y
    clc
    adc P_LC
    sta ZP_PTR
    lda row_hi,y
    adc back_off        ; high byte + carry of the low add + buffer offset
    sta ZP_PTR+1
    lda P_W1
    bne dp_multi
    jmp dp_single
dp_multi:
    ldy P_A4
    lda dp_ro+3,y       ; left run (a,3)
    clc
    adc P_SB
    sta P_BL
    lda P_B             ; right run (0,b) = run index b
    asl
    asl
    asl
    clc
    adc P_SB
    sta P_BR
    lda P_SB            ; body run (0,3) = run 3
    clc
    adc #24
    sta P_BB
    lda P_BL            ; top row codes
    clc
    adc P_TR1
    sta P_CL
    lda P_BB
    clc
    adc P_TR1
    sta P_CB
    lda P_BR
    clc
    adc P_TR1
    sta P_CR
    lda P_TR1           ; CB_TOP = 7 - TR1 = first filled row of the top cell (0 = full)
    eor #7
    sta CB_TOP
    ldy P_W1            ; top row: right edge cell, body, left edge cell. A cell that is
    lda (ZP_PTR),y      ; not empty may overlap a farther pillar: dr_rx / dr_lx / cmb
    beq dt_r1
    jsr dr_rx
    jmp dt_r2
dt_r1:
    lda P_CR
    sta (ZP_PTR),y
dt_r2:
    dey
    beq dt_left
    lda CB_TOP
    bne dt_bc           ; partial fill: the body cells may overlap another pillar
    lda P_CB
dt_body:
    sta (ZP_PTR),y
    dey
    bne dt_body
    beq dt_left
dt_bc:
    lda #$ff
    sta CB_M
    lda #0
    sta CB_LO           ; last old code seen in this loop (0 = none) and its result
dt_bl:
    lda (ZP_PTR),y
    bne dt_bs
    lda P_CB
    sta (ZP_PTR),y
dt_bn:
    dey
    bne dt_bl
    beq dt_left
dt_bs:
    cmp CB_LO           ; same old code as the cell before: same result
    beq dt_bq
    sta CB_LO
    lda P_CB
    jsr cmb
    lda (ZP_PTR),y
    sta CB_LR
    jmp dt_bn
dt_bq:
    lda CB_LR
    sta (ZP_PTR),y
    jmp dt_bn
dt_left:
    lda (ZP_PTR),y
    beq dt_l1
    jsr dr_lx
    jmp dpt_done
dt_l1:
    lda P_CL
    sta (ZP_PTR),y
dpt_done:
    lda P_ROWS
    beq dp_next
    lda P_BL            ; full codes for the rows below
    clc
    adc #7
    sta P_CL
    lda P_BB
    clc
    adc #7
    sta P_CB
    lda P_BR
    clc
    adc #7
    sta P_CR
    lda #0
    sta CB_TOP
    sta CB_RLO          ; the rows below repeat the same pair (old code, new code) down a
    sta CB_LLO          ; column: keep the last old code of each edge and its result
dm_row:
    lda ZP_PTR
    clc
    adc #40
    sta ZP_PTR
    bcc dm_nc
    inc ZP_PTR+1
dm_nc:
    ldy P_W1            ; full body cells replace whatever is there; only the edge
    lda (ZP_PTR),y      ; cells can be partial
    beq dm_r1
    cmp CB_RLO
    beq dm_rq
    sta CB_RLO
    jsr dr_rx
    lda (ZP_PTR),y
    sta CB_RLR
    jmp dm_r2
dm_rq:
    lda CB_RLR
    bne dm_rst
dm_r1:
    lda P_CR
dm_rst:
    sta (ZP_PTR),y
dm_r2:
    dey
    beq dm_left
    lda P_CB
dm_body:
    sta (ZP_PTR),y
    dey
    bne dm_body
dm_left:
    lda (ZP_PTR),y
    beq dm_l1
    cmp CB_LLO
    beq dm_lq
    sta CB_LLO
    jsr dr_lx
    lda (ZP_PTR),y
    sta CB_LLR
    jmp dm_next
dm_lq:
    lda CB_LLR
    bne dm_lst
dm_l1:
    lda P_CL
dm_lst:
    sta (ZP_PTR),y
dm_next:
    dec P_ROWS
    bne dm_row
dp_next:
    ldx P_IDX
    inx
    cpx DL_COUNT
    beq dp_done
    jmp dp_loop
dp_done:
    rts

; A pillar inside one cell column: run (a,b).
dp_single:
    lda P_A4
    ora P_B
    tay
    lda dp_ro,y
    clc
    adc P_SB
    sta P_BL
    lda P_TR1
    eor #7
    sta CB_TOP
    lda P_BL
    clc
    adc P_TR1
    sta CB_TMP
    ldy #0
    lda (ZP_PTR),y
    beq ds_t1
    lda CB_TMP
    jsr ds_put
    jmp ds_t2
ds_t1:
    lda CB_TMP
    sta (ZP_PTR),y
ds_t2:
    lda P_ROWS
    beq dp_next
    lda P_BL
    clc
    adc #7
    sta P_CL
    lda #0
    sta CB_TOP
ds_row:
    lda ZP_PTR
    clc
    adc #40
    sta ZP_PTR
    bcc ds_nc
    inc ZP_PTR+1
ds_nc:
    ldy #0
    lda (ZP_PTR),y
    bne ds_slow
    lda P_CL
    sta (ZP_PTR),y
ds_next:
    dec P_ROWS
    bne ds_row
    jmp dp_next
ds_slow:
    lda P_CL
    jsr ds_put
    jmp ds_next

; Slow paths, called when the cell at (ZP_PTR),y is not empty; Y is kept. ds_put: single
; column pillar (run (a,b)), A = the new code; dr_lx / dr_rx: left / right edge cell of a
; wider pillar. They set the run mask CB_M and go to dr_x: a full-run cell with all
; 8 rows (CB_TOP = 0) simply replaces the old cell, else cmb combines.
ds_put:
    sta CB_TMP
    lda P_A4
    ora P_B
    tax
    lda dp_ro,x
    jmp dr_m
dr_lx:
    lda P_CL
    sta CB_TMP
    ldx P_A4
    lda dp_ro+3,x       ; left run (a,3)
dr_m:
    lsr
    lsr
    lsr
    tax
    lda gv_runmask,x
    sta CB_M
    lda CB_TMP
    jmp dr_x
dr_rx:
    ldx P_B             ; right run (0,b) = run index b
    lda gv_runmask,x
    sta CB_M
    lda P_CR
dr_x:
    ldx CB_M
    inx                 ; mask $ff -> 0
    bne dr_c
    ldx CB_TOP
    bne dr_c
    sta (ZP_PTR),y
    rts
dr_c:
    jmp cmb

; Stores code A (the nearer pillar's cell: mask CB_M, first filled row CB_TOP) into the cell
; at (ZP_PTR),y. An empty cell takes A. Otherwise the cell becomes the old picture with the
; nearer pillar's pixels on top: a combined character (spare code, written to VCHARSET and,
; row-reversed, to CHARSET_F). Results are cached per (old code, new code) for the draw.
; When the nearer pixels hide the whole old character, or no spare code is left, the result
; is A itself (the old rule: the nearer pillar takes the cell). Keeps Y.
cmb:
    sta CB_N
    lda (ZP_PTR),y
    bne cm_old
    lda CB_N
    sta (ZP_PTR),y
    rts
cm_old:
    sta CB_O
    sty CB_Y
    ldx CT_CNT
cm_find:
    dex
    bmi cm_miss
    lda CT_O,x
    cmp CB_O
    bne cm_find
    lda CT_N,x
    cmp CB_N
    bne cm_find
    lda CT_R,x
cm_put:
    ldy CB_Y
    sta (ZP_PTR),y
    rts
cm_miss:
    lda CB_M
    eor #$ff
    sta CB_NM
    lda CB_M
    and CB_S
    sta CB_SM
    lda CB_O            ; old character at VCHARSET + 8 * code (code in the low pages)
    asl
    asl
    asl
    sta cm_ld+1
    lda CB_O
    lsr
    lsr
    lsr
    lsr
    lsr
    clc
    adc #>VCHARSET
    sta cm_ld+2
    lda CB_NXT          ; the combined character is built in its spare slot (VCHARSET and,
    cmp CB_END          ; row-reversed, CHARSET_F) at once; no slot left: in a scratch area
    bcs cm_ns
    asl
    asl
    asl
    sta cm_d1+1
    sta cm_d2+1
    lda CB_NXT
    lsr
    lsr
    lsr
    lsr
    lsr
    clc
    adc #>VCHARSET
    sta cm_d1+2
    sec
    sbc #8              ; CHARSET_F = VCHARSET - $800
    sta cm_d2+2
    bne cm_go
cm_ns:
    lda #<CB_T
    sta cm_d1+1
    lda #<(CB_T+8)
    sta cm_d2+1
    lda #>CB_T
    sta cm_d1+2
    sta cm_d2+2
cm_go:
    lda #0
    sta CB_OR
    tax
    ldy #7
cm_row:
cm_ld:
    lda VCHARSET,y      ; patched
    cpy CB_TOP
    bcc cm_keep         ; row above the nearer cell's fill: old pixels only
    and CB_NM
cm_keep:
    sta CB_TMP          ; what stays of the old character in this row
    ora CB_OR
    sta CB_OR
    lda CB_TMP
    bcc cm_st
    ora CB_SM           ; plus the nearer pillar's pixels
cm_st:
cm_d1:
    sta VCHARSET,y      ; patched
cm_d2:
    sta CHARSET_F,x     ; patched: row y goes to row 7 - y
    inx
    dey
    bpl cm_row
    lda CB_N
    ldx CB_OR
    beq cm_rec          ; nothing of the old character remains: plain nearer code (the
    ldx CB_NXT          ; slot stays unused)
    cpx CB_END
    bcs cm_rec          ; no spare code left: the nearer pillar takes the cell
    lda CB_NXT
    inc CB_NXT
cm_rec:
    ldx CT_CNT
    cpx #CT_MAX
    bcc cm_add
    jmp cm_put
cm_add:
    sta CT_R,x
    lda CB_O
    sta CT_O,x
    lda CB_N
    sta CT_N,x
    inc CT_CNT
    lda CT_R,x
    jmp cm_put

; Run offset (run index * 8) for the run a..b, index a * 4 + b (a <= b only).
dp_ro:
    .byte 0, 8, 16, 24
    .byte 0, 32, 40, 48
    .byte 0, 0, 56, 64
    .byte 0, 0, 0, 72

; Generates the view charset at VCHARSET (main.asm): character 0 empty, then for
; shade 0..2 (pixel bytes $ff, $55, $aa) and run 0..9 (masks below), fill height
; 1..8: the bottom `rows` bytes hold the run's pixels, the rest is 0. Call before
; cli (uses ZP_PTR and $53-$57). About 30k cycles once (estimate).
G_SB = $53
G_M = $54
G_K = $55
G_R = $56
G_S = $57

gen_view_charset:
    lda #0
    ldy #7
gv_zero:
    sta VCHARSET,y
    dey
    bpl gv_zero
    lda #<(VCHARSET+8)
    sta ZP_PTR
    lda #>(VCHARSET+8)
    sta ZP_PTR+1
    lda #0
    sta G_S
gv_shade:
    ldx G_S
    lda gv_shadebyte,x
    sta G_SB
    lda #0
    sta G_R
gv_run:
    ldx G_R
    lda gv_runmask,x
    and G_SB
    sta G_M
    lda #1
    sta G_K
gv_rows:
    ldy #7
    ldx G_K
    lda G_M
gv_fill:
    sta (ZP_PTR),y
    dey
    dex
    bne gv_fill
    cpy #$ff
    beq gv_done_char
    lda #0
gv_clear:
    sta (ZP_PTR),y
    dey
    bpl gv_clear
gv_done_char:
    lda ZP_PTR
    clc
    adc #8
    sta ZP_PTR
    bcc gv_nc
    inc ZP_PTR+1
gv_nc:
    inc G_K
    lda G_K
    cmp #9
    bne gv_rows
    inc G_R
    lda G_R
    cmp #10
    bne gv_run
    inc G_S
    lda G_S
    cmp #3
    bne gv_shade
    rts

gv_shadebyte:
    .byte $ff, $55, $aa
; runs (0,0) (0,1) (0,2) (0,3) (1,1) (1,2) (1,3) (2,2) (2,3) (3,3)
gv_runmask:
    .byte $c0, $f0, $fc, $ff, $30, $3c, $3f, $0c, $0f, $03
