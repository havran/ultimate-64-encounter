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
; gen_view_charset below) has 169 characters: code 0 = empty, and for each
; shade (near %11, mid %01, far %10) every run of pixels a..b of the 4-pixel cell that
; touches a cell border (7 runs) times every fill height 1..8 rows from the cell bottom:
;   code = shade base + run * 8 + rows - 1,  shade base = 1 + shade * 56 (1, 57, 113)
;   runs ordered (0,0) (0,1) (0,2) (0,3) (1,3) (2,3) (3,3)
; M2.8: the runs (1,1) (1,2) (2,2) are gone (no pillar is that narrow). That leaves 32 / 31 spare
; codes a buffer for combined characters; with 7 the view radius 7 ran out of them in about 3 %
; of random views (simulation) and a pillar behind a nearer one got a hole.
; The draw list holds left/right x in pixels (0..159) and the half height in pixel
; rows (1..72); the pillar's top cell has the fill height (H-1)%8+1, the cells below
; it are full (8 rows), and the left/right edge cells use the runs (a,3) / (0,b).
;
; M2.4f: cheaper combining. A pillar whose cell columns (groups of 5) meet no earlier pillar
; (P_OV = 0) takes the plain M2.4c fill; otherwise only the edge columns that an earlier pillar
; covers (P_LF, P_RF, read from the bottom row) and the top row go through cmb. OA[code] is the
; pixel union of each character, so a nearer full-height cell that hides the old one is found
; without building anything. Same picture as M2.4d (tools/view_ref.py render() is unchanged).
; Zero page: $25-$27, $47-$52 (draw_pillars), $53-$57 (gen_view_charset).

P_SB = $47              ; shade base code of the pillar (1 near, 57 mid, 113 far)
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
; Spare codes: 192..223 for VIEW_A, 224..254 for VIEW_B (M2.8), counted from the start of each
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
; M2.4f: cheaper combining. P_U = the groups of 5 cell columns that pillars already drawn in
; this pass touch (bit g = columns 5g..5g+4); P_OV = nonzero when the pillar being drawn meets
; one of those groups, so that it may meet a non-empty cell (a pillar in no shared group is
; drawn by the plain M2.4c code, without any cell test). OA[code] = union of all pixels of a
; view character (static codes from gen_view_charset, spare codes when they are built): the
; nearer cell hides the old character completely iff OA[old] and NOT mask = 0, which says
; whether a combined character is needed without building it.
P_U = $b7
P_OV = $b8
G_I = $bb
P_LF = $bc              ; nonzero: the left / right edge column of the pillar is covered by an
P_RF = $be              ; earlier pillar and its run is partial (cells below the top row need tests)
P_BP = $d8              ; 2 bytes: the bottom row (HORIZON_ROW-1) of the buffer being drawn
OA = $bf00
CT_O = $be00            ; pair cache: old code, near code, result (CT_MAX entries each)
CT_N = $be40
CT_R = $be80
CB_T = $bec0            ; 8 bytes: the combined character being built (+8: its flipped copy)
CT_MAX = 64

CV_A = VIEW_A+VIEW_TOP_ROW*40
CV_B = VIEW_B+VIEW_TOP_ROW*40
HR = HORIZON_ROW

; M2.4h: redraw only what can differ, pillar by pillar (was one bounding box of all pillars).
; Each back buffer holds the picture of one of two saved draw lists (SV_*: 16 entries a slot, slot
; index = buffer * 2 + slot; sv_cur[buffer] = the slot of the picture that buffer shows, sv_cnt[slot]
; its pillar count).
; redraw_prepare (before the flip wait, so it costs no time while the loop waits):
;   same list as the buffer holds -> RD_DO = 0, nothing is cleared, drawn or mirrored;
;   else the new list is copied into the other slot (the old list stays there: it says what to clear,
;   RD_OO = its offset in SV_*, RD_OC = its count).
; clear_old clears the rectangle (columns left..right, rows nr from the horizon up and down, nr =
; (half - 1) / 8 + 1) of every pillar of the old list in both halves of the hidden screen,
; draw_pillars draws the new list into the top half, mirror_new copies the rectangle of every pillar
; of the new list from the top to the bottom half. Both run an unrolled column body entered at a
; patched jmp (6 bytes a row). The old box version (clear_view_a/b, mirror_view_a/b: bottom RD_ROWS
; rows, columns RD_CMAX down to RD_CM1 + 1) is only used by the start.
RD_CM1 = $63
RD_CMAX = $64
RD_ROWS = $65
RD_DO = $66
RD_BI = $67
RD_SO = $68
RD_OO = $58             ; M2.4h, zero page of the scan scratch (not in use here)
RD_OC = $59
RD_I = $5a
RD_K = $5b
RD_LC1 = $5c
RD_IDX = $5d
RD_SLOT = $5e
RD_NO = $5f
SV_L = $4200            ; saved draw lists: 4 slots of 16 bytes per array
SV_R = $4240
SV_HALF = $4280
SV_COL = $42c0
; M2.4h round 2: the rows below the top row of a plain pillar are written column by column into both
; halves (dca_run / dcb_run). The pillars whose top row only needs its mirror are listed in MT_LIST
; (MT_N entries), those that need the whole rectangle mirrored in MR_LIST (MR_N entries); both hold
; draw list indices and are built by draw_pillars, used by mirror_new.
MT_N = $69
P_STOP = $6a
MR_N = $6b
RD_T = $5e              ; mirror_top scratch; shares $5e with RD_SLOT (redraw_prepare), never live together
MT_LIST = $4300
MR_LIST = $4310

redraw_prepare:
    lda back_off
    lsr
    lsr
    sta RD_BI               ; 0 = VIEW_A, 1 = VIEW_B
    tax
    lda sv_cur,x
    sta RD_SLOT             ; slot of the picture this buffer shows now
    lda RD_BI
    asl
    ora RD_SLOT
    sta RD_IDX
    asl
    asl
    asl
    asl
    sta RD_OO               ; offset of the old list in SV_*
    ldx RD_IDX
    lda DL_COUNT
    cmp sv_cnt,x
    bne rp_diff
    tax
    beq rp_same
    dex
rp_cmp:
    txa
    clc
    adc RD_OO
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
    ldx RD_IDX
    lda sv_cnt,x
    sta RD_OC               ; the old picture's pillars (clear_old)
    lda RD_SLOT
    eor #1
    sta RD_SLOT
    ldx RD_BI
    sta sv_cur,x            ; the new list goes to the other slot
    lda RD_BI
    asl
    ora RD_SLOT
    tax
    lda DL_COUNT
    sta sv_cnt,x
    txa
    asl
    asl
    asl
    asl
    sta RD_NO
    ldx DL_COUNT
    beq rp_done
    dex
rp_copy:
    txa
    clc
    adc RD_NO
    tay
    lda DL_L,x
    sta SV_L,y
    lda DL_R,x
    sta SV_R,y
    lda DL_HALF,x
    sta SV_HALF,y
    lda DL_COLOR,x
    sta SV_COL,y
    dex
    bpl rp_copy
rp_done:
    lda #1
    sta RD_DO
    rts

redraw_run:
    lda RD_DO
    bne rr_go
    rts
rr_go:
    jsr clear_old
    jsr draw_pillars
    jmp mirror_new

; Clears the rectangle of every pillar of the old list (RD_OC entries from offset RD_OO of SV_*) in
; the top and the bottom half of the hidden screen: per column the unrolled body stores rows k = 8 down
; to 0 (HR-1-k and HR+k, 6 bytes a row), entered at the pillar's row count.
clear_old:
    lda RD_OC
    bne co_go
    rts
co_go:
    sta RD_K
    clc
    adc RD_OO
    tax
    dex
    stx RD_I
    lda back_off
    bne clear_old_b
coa_next:
    ldx RD_I
    lda SV_HALF,x
    sec
    sbc #1
    lsr
    lsr
    lsr
    tay                     ; rows - 1
    sec
    lda #<coa_end
    sbc mul6+1,y
    sta coa_jmp+1
    lda #>coa_end
    sbc #0
    sta coa_jmp+2
    lda SV_L,x
    lsr
    lsr
    sec
    sbc #1
    sta RD_LC1              ; left column - 1
    lda SV_R,x
    lsr
    lsr
    tax                     ; right column
    lda #CH_EMPTY
coa_jmp:
    jmp coa_end             ; patched: coa_end - 6 * rows
    sta VIEW_A+(HR-9)*40,x
    sta VIEW_A+(HR+8)*40,x
    sta VIEW_A+(HR-8)*40,x
    sta VIEW_A+(HR+7)*40,x
    sta VIEW_A+(HR-7)*40,x
    sta VIEW_A+(HR+6)*40,x
    sta VIEW_A+(HR-6)*40,x
    sta VIEW_A+(HR+5)*40,x
    sta VIEW_A+(HR-5)*40,x
    sta VIEW_A+(HR+4)*40,x
    sta VIEW_A+(HR-4)*40,x
    sta VIEW_A+(HR+3)*40,x
    sta VIEW_A+(HR-3)*40,x
    sta VIEW_A+(HR+2)*40,x
    sta VIEW_A+(HR-2)*40,x
    sta VIEW_A+(HR+1)*40,x
    sta VIEW_A+(HR-1)*40,x
    sta VIEW_A+(HR)*40,x
coa_end:
    dex
    cpx RD_LC1
    bne coa_jmp
    dec RD_I
    dec RD_K
    bne coa_next
co_rts:
    rts
clear_old_b:
cob_next:
    ldx RD_I
    lda SV_HALF,x
    sec
    sbc #1
    lsr
    lsr
    lsr
    tay
    sec
    lda #<cob_end
    sbc mul6+1,y
    sta cob_jmp+1
    lda #>cob_end
    sbc #0
    sta cob_jmp+2
    lda SV_L,x
    lsr
    lsr
    sec
    sbc #1
    sta RD_LC1
    lda SV_R,x
    lsr
    lsr
    tax
    lda #CH_EMPTY
cob_jmp:
    jmp cob_end
    sta VIEW_B+(HR-9)*40,x
    sta VIEW_B+(HR+8)*40,x
    sta VIEW_B+(HR-8)*40,x
    sta VIEW_B+(HR+7)*40,x
    sta VIEW_B+(HR-7)*40,x
    sta VIEW_B+(HR+6)*40,x
    sta VIEW_B+(HR-6)*40,x
    sta VIEW_B+(HR+5)*40,x
    sta VIEW_B+(HR-5)*40,x
    sta VIEW_B+(HR+4)*40,x
    sta VIEW_B+(HR-4)*40,x
    sta VIEW_B+(HR+3)*40,x
    sta VIEW_B+(HR-3)*40,x
    sta VIEW_B+(HR+2)*40,x
    sta VIEW_B+(HR-2)*40,x
    sta VIEW_B+(HR+1)*40,x
    sta VIEW_B+(HR-1)*40,x
    sta VIEW_B+(HR)*40,x
cob_end:
    dex
    cpx RD_LC1
    bne cob_jmp
    dec RD_I
    dec RD_K
    bne cob_next
    rts

; Copies, for every pillar of the new list (DL_*), its rectangle from the top half to the bottom half
; (row HR+k = row HR-1-k): per column the unrolled body, entered at the pillar's row count.
mirror_new:
    lda MR_N
    bne mn_go
    jmp mirror_top
mn_go:
    sta RD_K
    lda #0
    sta RD_I
    lda back_off
    bne mirror_new_b
mna_next:
    ldx RD_I
    lda MR_LIST,x
    tax
    lda DL_HALF,x
    sec
    sbc #1
    lsr
    lsr
    lsr
    tay
    sec
    lda #<mna_end
    sbc mul6+1,y
    sta mna_jmp+1
    lda #>mna_end
    sbc #0
    sta mna_jmp+2
    lda DL_L,x
    lsr
    lsr
    sec
    sbc #1
    sta RD_LC1
    lda DL_R,x
    lsr
    lsr
    tax
mna_jmp:
    jmp mna_end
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
mna_end:
    dex
    cpx RD_LC1
    bne mna_jmp
    inc RD_I
    dec RD_K
    bne mna_next
    jmp mirror_top
mirror_new_b:
mnb_next:
    ldx RD_I
    lda MR_LIST,x
    tax
    lda DL_HALF,x
    sec
    sbc #1
    lsr
    lsr
    lsr
    tay
    sec
    lda #<mnb_end
    sbc mul6+1,y
    sta mnb_jmp+1
    lda #>mnb_end
    sbc #0
    sta mnb_jmp+2
    lda DL_L,x
    lsr
    lsr
    sec
    sbc #1
    sta RD_LC1
    lda DL_R,x
    lsr
    lsr
    tax
mnb_jmp:
    jmp mnb_end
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
mnb_end:
    dex
    cpx RD_LC1
    bne mnb_jmp
    inc RD_I
    dec RD_K
    bne mnb_next
    jmp mirror_top

; Copies the top row cells of the pillars in MT_LIST to their mirror row (row HR+r for the top row
; HR-1-r, r = rows - 1): the rows below the top row of such a pillar were written to both halves.
mirror_top:
    lda MT_N
    bne mt_go
    rts
mt_go:
    sta RD_K
    lda #0
    sta RD_I
mt_next:
    ldx RD_I
    lda MT_LIST,x
    tax
    lda DL_HALF,x
    sec
    sbc #1
    lsr
    lsr
    lsr
    sta RD_T                ; r
    lda #HR-1
    sec
    sbc RD_T
    tay                     ; source row
    lda row_lo,y
    sta mt_ld+1
    lda row_hi,y
    clc
    adc back_off
    sta mt_ld+2
    lda #HR
    clc
    adc RD_T
    tay                     ; destination row
    lda row_lo,y
    sta mt_st+1
    lda row_hi,y
    clc
    adc back_off
    sta mt_st+2
    lda DL_L,x
    lsr
    lsr
    sec
    sbc #1
    sta RD_LC1
    lda DL_R,x
    lsr
    lsr
    tax
mt_ld:
    lda VIEW_A,x            ; patched: source row
mt_st:
    sta VIEW_A,x            ; patched: destination row
    dex
    cpx RD_LC1
    bne mt_ld
    inc RD_I
    dec RD_K
    bne mt_next
    rts

; Column bodies of the plain rows (M2.4h round 2): A = code, X = column, rows k = 7 down to 0 of
; the top half (HR-1-k) and the bottom half (HR+k), 6 bytes a row, entered at P_ROWS rows from the
; end by the patched jmp; the column loop runs X down to P_STOP + 1.
dca_jmp:
    jmp dca_end
    sta VIEW_A+(HR-8)*40,x
    sta VIEW_A+(HR+7)*40,x
    sta VIEW_A+(HR-7)*40,x
    sta VIEW_A+(HR+6)*40,x
    sta VIEW_A+(HR-6)*40,x
    sta VIEW_A+(HR+5)*40,x
    sta VIEW_A+(HR-5)*40,x
    sta VIEW_A+(HR+4)*40,x
    sta VIEW_A+(HR-4)*40,x
    sta VIEW_A+(HR+3)*40,x
    sta VIEW_A+(HR-3)*40,x
    sta VIEW_A+(HR+2)*40,x
    sta VIEW_A+(HR-2)*40,x
    sta VIEW_A+(HR+1)*40,x
    sta VIEW_A+(HR-1)*40,x
    sta VIEW_A+(HR)*40,x
dca_end:
    dex
    cpx P_STOP
    bne dca_jmp
    rts
dcb_jmp:
    jmp dcb_end
    sta VIEW_B+(HR-8)*40,x
    sta VIEW_B+(HR+7)*40,x
    sta VIEW_B+(HR-7)*40,x
    sta VIEW_B+(HR+6)*40,x
    sta VIEW_B+(HR-6)*40,x
    sta VIEW_B+(HR+5)*40,x
    sta VIEW_B+(HR-5)*40,x
    sta VIEW_B+(HR+4)*40,x
    sta VIEW_B+(HR-4)*40,x
    sta VIEW_B+(HR+3)*40,x
    sta VIEW_B+(HR-3)*40,x
    sta VIEW_B+(HR+2)*40,x
    sta VIEW_B+(HR-2)*40,x
    sta VIEW_B+(HR+1)*40,x
    sta VIEW_B+(HR-1)*40,x
    sta VIEW_B+(HR)*40,x
dcb_end:
    dex
    cpx P_STOP
    bne dcb_jmp
    rts

sv_cnt:
    .byte 0, 0, 0, 0
sv_cur:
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
    sta CT_CNT              ; empty pair cache, no column group drawn, spare codes of this buffer
    sta P_U
    sta MT_N                ; M2.4h round 2: no pillar listed for the mirror yet
    sta MR_N
    lda back_off
    bne dp_initb
    lda #192                ; VIEW_A: 192..223, all in page $ee (M2.8)
    ldx #224
    ldy #>(VCHARSET+$600)
    bne dp_inits
dp_initb:
    lda #224                ; VIEW_B: 224..254, all in page $ef
    ldx #255
    ldy #>(VCHARSET+$700)
dp_inits:
    sta CB_NXT
    stx CB_END
    sty cf_d1+2             ; high bytes of the spare slots, the same for the whole draw
    sty cm_d1+2
    tya
    sec
    sbc #>(VCHARSET-CHARSET_F)
    sta cf_d2+2
    sta cm_d2+2
    lda #<(VIEW_A+(HR-1)*40)
    sta P_BP
    lda #>(VIEW_A+(HR-1)*40)
    clc
    adc back_off
    sta P_BP+1
    ldx #0
    cpx DL_COUNT
    bne dp_loop
    rts
dp_loop:
    stx P_IDX
    lda DL_COLOR,x
    sta P_SB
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
    ldx P_W1            ; right cell: the groups of 5 columns this pillar touches
    lda dp_le8,x
    ldx P_LC
    and dp_ge8,x
    tax
    and P_U             ; shared with a pillar drawn before?
    sta P_OV
    txa
    ora P_U
    sta P_U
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
    lda P_OV
    beq dpf_go
    jmp dp_mslow
; Plain path (M2.4c): no earlier pillar touches these column groups, so every cell is empty.
dpf_go:
    ldy P_W1
    lda P_CR
    sta (ZP_PTR),y
    dey
    beq dpf_left
    lda P_CB
dpf_body:
    sta (ZP_PTR),y
    dey
    bne dpf_body
dpf_left:
    lda P_CL
    sta (ZP_PTR),y
    lda P_ROWS
    beq dpf_rows        ; (one row: nothing below, the codes below are not needed)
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
; Top row drawn into the top half, P_CL / P_CB / P_CR = full codes of the rows below. M2.4h round 2:
; the top row is listed for the mirror (mirror_top), the P_ROWS rows below are written column by column
; into both halves.
dpf_rows:
    ldx MT_N
    lda P_IDX
    sta MT_LIST,x
    inc MT_N
    ldy P_ROWS
    bne dpr_go
    jmp dpf_next
dpr_go:
    lda back_off
    bne dpr_b
    sec
    lda #<dca_end
    sbc mul6,y
    sta dca_jmp+1
    lda #>dca_end
    sbc #0
    sta dca_jmp+2
    lda P_W1
    beq dra_left
    clc
    adc P_LC
    tax
    dex
    stx P_STOP
    inx
    lda P_CR
    jsr dca_jmp
    lda P_W1
    cmp #2
    bcc dra_left
    clc
    adc P_LC
    tax
    dex
    lda P_LC
    sta P_STOP
    lda P_CB
    jsr dca_jmp
dra_left:
    ldx P_LC
    dex
    stx P_STOP
    inx
    lda P_CL
    jsr dca_jmp
    jmp dpf_next
dpr_b:
    sec
    lda #<dcb_end
    sbc mul6,y
    sta dcb_jmp+1
    lda #>dcb_end
    sbc #0
    sta dcb_jmp+2
    lda P_W1
    beq drb_left
    clc
    adc P_LC
    tax
    dex
    stx P_STOP
    inx
    lda P_CR
    jsr dcb_jmp
    lda P_W1
    cmp #2
    bcc drb_left
    clc
    adc P_LC
    tax
    dex
    lda P_LC
    sta P_STOP
    lda P_CB
    jsr dcb_jmp
drb_left:
    ldx P_LC
    dex
    stx P_STOP
    inx
    lda P_CL
    jsr dcb_jmp
dpf_next:
    ldx P_IDX
    inx
    cpx DL_COUNT
    beq dpf_done
    jmp dp_loop
dpf_done:
    rts
; Slow path: the pillar may meet cells that already show an earlier pillar (cmb below).
dp_mslow:
    lda P_TR1           ; CB_TOP = 7 - TR1 = first filled row of the top cell (0 = full)
    eor #7
    sta CB_TOP
    lda #0              ; the rows below the top row meet an earlier pillar only at an edge
    sta P_LF            ; column that one of them covers (its bottom row cell is not empty,
    sta P_RF            ; every pillar fills the bottom row of its columns), and only when
    ldy P_LC            ; that edge is a partial run
    lda (P_BP),y
    beq dtf_r
    lda P_A4
    sta P_LF            ; left run (a,3): partial when a > 0
dtf_r:
    lda P_LC
    clc
    adc P_W1
    tay
    lda (P_BP),y
    beq dtf_d
    lda P_B
    eor #3
    sta P_RF            ; right run (0,b): partial when b < 3
dtf_d:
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
    bne dpt_go
    jmp dpf_rows        ; only the top row: listed for its mirror
dpt_go:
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
    lda P_LF
    ora P_RF
    bne dpt_t
    jmp dpf_rows        ; no edge cell of the rows below can be shared: plain rows
dpt_t:
    ldx MR_N            ; the whole rectangle is mirrored afterwards
    lda P_IDX
    sta MR_LIST,x
    inc MR_N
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
    lda P_RF            ; cells can be partial
    beq dm_r1
    lda (ZP_PTR),y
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
    lda P_LF            ; 0: the left run is the full cell or no earlier pillar covers it
    beq dm_l1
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
    lda P_OV
    beq dps_fast
    ldy P_LC            ; the one column is shared with an earlier pillar iff its bottom row
    lda (P_BP),y        ; cell is not empty
    bne dp_sslow
dps_fast:
    lda P_A4            ; plain path (M2.4c)
    ora P_B
    tay
    lda dp_ro,y
    clc
    adc P_SB
    sta P_BL
    clc
    adc P_TR1
    ldy #0
    sta (ZP_PTR),y
    lda P_BL
    clc
    adc #7
    sta P_CL
    jmp dpf_rows
dp_sslow:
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
    bne ds_go
    jmp dpf_rows        ; only the top cell: listed for its mirror
ds_go:
    ldx MR_N            ; the whole column is mirrored afterwards
    lda P_IDX
    sta MR_LIST,x
    inc MR_N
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
    lda CB_NXT
    cmp CB_END
    bcc cm_m1
cm_plain:               ; no spare code left, or nothing of the old character remains: the
    lda CB_N            ; nearer pillar takes the cell (plain code, the slot stays unused)
    jmp cm_rec
cm_m1:
    lda CB_M
    eor #$ff
    sta CB_NM
    ldx P_SB            ; the pillar's shade pixel byte
    lda dp_sht,x
    and CB_M
    sta CB_SM
    lda CB_TOP
    bne cm_gen
    ; Nearer cell filled in all 8 rows (the rows below a pillar's top row): what remains of the
    ; old character is its pixel union OA[old] without the mask; nothing remains = hidden.
    ldx CB_O
    lda OA,x
    and CB_NM
    beq cm_plain
    sta CB_OR
    txa                 ; old character at VCHARSET + 8 * code (code in the low pages)
    asl
    asl
    asl
    sta cf_ld+1
    lda CB_NXT          ; the new one in its spare slot (VCHARSET and, row-reversed, CHARSET_F);
    asl                 ; the low byte is patched here, the high byte by draw_pillars
    asl
    asl
    sta cf_d1+1
    sta cf_d2+1
    txa
    lsr
    lsr
    lsr
    lsr
    lsr
    clc
    adc #>VCHARSET
    sta cf_ld+2
    ldx #0
    ldy #7
cf_row:
cf_ld:
    lda VCHARSET,y      ; patched
    and CB_NM
    ora CB_SM           ; plus the nearer pillar's pixels
cf_d1:
    sta VCHARSET+$700,y ; patched low byte
cf_d2:
    sta CHARSET_F+$700,x ; patched low byte: row y goes to row 7 - y
    inx
    dey
    bpl cf_row
    bmi cm_alloc
; Top row of a pillar (partial fill from row CB_TOP down): the general loop.
cm_gen:
    lda CB_O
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
    lda CB_NXT
    asl
    asl
    asl
    sta cm_d1+1
    sta cm_d2+1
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
    sta VCHARSET+$700,y ; patched low byte
cm_d2:
    sta CHARSET_F+$700,x ; patched low byte: row y goes to row 7 - y
    inx
    dey
    bpl cm_row
    lda CB_OR
    bne cm_alloc
    jmp cm_plain        ; nothing of the old character remains
cm_alloc:
    lda CB_OR           ; the new character's pixel union: what remains plus the nearer pixels
    ora CB_SM
    ldx CB_NXT
    sta OA,x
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

; Run offset (run index * 8) for the run a..b, index a * 4 + b (a <= b only). M2.8: the runs (1,1),
; (1,2), (2,2) have no characters (a pillar is at least 5 pixels wide, the draw list clips only at
; the screen edge, so a run always touches a cell border); their entries point to (1,3) and (2,3).
dp_ro:
    .byte 0, 8, 16, 24
    .byte 0, 32, 32, 32
    .byte 0, 0, 40, 40
    .byte 0, 0, 0, 48

; Groups of 5 cell columns (group = column / 5, 8 groups): per column the mask of the groups from
; its group up (dp_ge8) and of the groups up to its group (dp_le8); a pillar from column l to r
; touches the groups dp_ge8[l] and dp_le8[r].
; The shade's pixel byte (near $ff, mid $55, far $aa) by shade base code (1, 57, 113); cmb only.
dp_sht:
    .byte 0, $ff
    .fill 55, 0
    .byte $55
    .fill 55, 0
    .byte $aa
dp_ge8:
    .byte $ff, $ff, $ff, $ff, $ff, $fe, $fe, $fe
    .byte $fe, $fe, $fc, $fc, $fc, $fc, $fc, $f8
    .byte $f8, $f8, $f8, $f8, $f0, $f0, $f0, $f0
    .byte $f0, $e0, $e0, $e0, $e0, $e0, $c0, $c0
    .byte $c0, $c0, $c0, $80, $80, $80, $80, $80
dp_le8:
    .byte $01, $01, $01, $01, $01, $03, $03, $03
    .byte $03, $03, $07, $07, $07, $07, $07, $0f
    .byte $0f, $0f, $0f, $0f, $1f, $1f, $1f, $1f
    .byte $1f, $3f, $3f, $3f, $3f, $3f, $7f, $7f
    .byte $7f, $7f, $7f, $ff, $ff, $ff, $ff, $ff

; Generates the view charset at VCHARSET (main.asm): character 0 empty, then for
; shade 0..2 (pixel bytes $ff, $55, $aa) and run 0..6 (masks below), fill height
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
    sta G_I             ; M2.4f: OA[0] = 0, OA[code] = pixel union of the static characters
    sta OA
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
    ldx G_I
    lda G_M
    sta OA+1,x
    inc G_I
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
    cmp #7
    bne gv_run
    inc G_S
    lda G_S
    cmp #3
    bne gv_shade
    rts

gv_shadebyte:
    .byte $ff, $55, $aa
; runs (0,0) (0,1) (0,2) (0,3) (1,3) (2,3) (3,3)
gv_runmask:
    .byte $c0, $f0, $fc, $ff, $3f, $0f, $03
