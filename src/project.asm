; View transform and projection (M1.3, sped up in M1.3b): world pillars ->
; draw list.
;
; Two caches keep build_view cheap:
;  * Pillar list (PL_*): the pillars of the (2R+1) x (2R+1) cells around the
;    player's cell, found with pillar_at. It only changes when the player's
;    cell (PX_H, PZ_H) changes, so bv_scan runs once per cell crossing, not once
;    per pass. Per pillar: cell offset RX, RZ (-4..4) from the player's cell and
;    the centre PX, PZ inside its cell (64..191). Scan order: z rows, x inside.
;  * Product tables (AS/AC/RS/RC): they depend on the heading only and are
;    rebuilt when it changes. So the per-pillar view maths needs no multiply
;    except the one in the projection.
;
; Maths (all integer, reproduced exactly by tools/view_ref.py):
;   dx8, dz8 = floor((pillar centre - player position) / 16), integer units
;             (the position fraction byte is ignored), signed byte, 1 step =
;             16 units (1/16 cell). Split as dx8 = 16*RX + AX with
;             AX = floor((PX - PX_L) / 16) in -12..11 (same for z).
;   depth   = dx8*sin(h) + dz8*cos(h)      (sin/cos amplitude 127)
;   lateral = dx8*cos(h) - dz8*sin(h)      (right of the view = positive)
;   which is, with the tables,
;   depth   = RS[RX] + AS[AX] + RC[RZ] + AC[AZ]
;   lateral = RC[RX] + AC[AX] - RS[RZ] - AS[AZ]
;   AS[k] = k*sin, AC[k] = k*cos, RS[k] = 16*k*sin, RC[k] = 16*k*cos (16 bit,
;   signed index k as a byte, 256-byte pages, see AS_LO.. below).
;   d   = depth   >> 7  (16 bit sum, then 1 bit left + take the high byte)
;   lat = lateral >> 7  (same)
;   Heading 0 looks along +Z, 64 along +X, so turning right (heading grows)
;   moves pillars to the left on the screen, as in M0.
; Culling: d must be NEAR_D..127 (80 units to 2032 units; behind the player is
; rejected first, right after the depth sum), |lat| must fit a signed byte, and
; |lat| <= d + 4 (conservative pre-test, checked in Python against the exact
; column test for every d and lat: it never rejects a visible pillar), and the
; pillar's column span must touch columns 0..39.
; Projection (tables from tools/gen_tables.py, index d, no division):
;   FOV 60 degrees over 40 columns: FOCAL = 35 columns per unit of lat/depth.
;   centre column = 20 + (lat * rcp[d]) >> 4,  rcp[d] = round(560/d)
;   width  = max(1, round(175/d)) columns  (pillar 80 units wide)
;   half height = clamp(round(350/d), 1, 9) rows (pillar 320 units tall, the
;                 camera at half height: 4x taller than wide in true
;                 perspective; the view shows at most 9 rows each side of the
;                 horizon, so pillars nearer than d = 39 (630 units, 2.4 cells)
;                 are clamped and look squat, M2 problem).
;   rcp is a byte (max 127), so far pillars get coarse columns: at d = 70
;   rcp = 8, column error up to about 6% of the offset from the centre.
; The columns are clipped to 0..39 here, so the draw list is always on screen.
; Depth colour: d < COLOR_NEAR_D black, < COLOR_MID_D grey 12, else grey 11.
;
; Draw list (live RAM, also the debug dump; DL_* are 16-byte arrays, index 0 =
; farthest, painter's order):
;   $c610 DL_COUNT  number of entries (0..MAX_DRAW)
;   $c620 DL_COL    first screen column (0..39)
;   $c630 DL_WID    width in columns (>= 1, column + width <= 40)
;   $c640 DL_HALF   half height in rows (1..9)
;   $c650 DL_COLOR  colour
;   $c660 DL_DEPTH  d, 16-unit steps (sort key)
; If more than MAX_DRAW pillars qualify, the farthest are dropped.
; Pillar list: $c700 PL_RX, $c740 PL_RZ, $c780 PL_PX, $c7c0 PL_PZ (64 each),
; count in pl_count. Product tables: $c800-$cfff (8 pages).
;
; Zero page used: $02-$15, $17-$24 (free; BASIC/KERNAL are out); $16 and
; $25-$27 belong to src/view.asm. mul_s8 owns $f0-$f4, pillar_at $eb-$ef.

VIEW_RADIUS = 4         ; cells scanned around the player (R <= 4: d fits a byte)
MAX_DRAW = 16
MAX_PILLARS = 64
NEAR_D = 5              ; 80 units; keep in sync with tools/gen_tables.py
COLOR_NEAR_D = 25       ; d < 25 (400 units): black
COLOR_MID_D = 50        ; d < 50 (800 units): grey 12, beyond: grey 11
; DL_COLOR holds the pillar's character code (main.asm): all pixels %11 (near,
; colour RAM 8 = black), %01 ($d022 = 12), %10 ($d023 = 11).
COL_NEAR = CH_NEAR
COL_MID = CH_MID
COL_FAR = CH_FAR

DL_COUNT = $c610
DL_COL = $c620
DL_WID = $c630
DL_HALF = $c640
DL_COLOR = $c650
DL_DEPTH = $c660

PL_RX = $c700
PL_RZ = $c740
PL_PX = $c780
PL_PZ = $c7c0

AS_LO = $c800
AS_HI = $c900
AC_LO = $ca00
AC_HI = $cb00
RS_LO = $cc00
RS_HI = $cd00
RC_LO = $ce00
RC_HI = $cf00

V_SIN = $02
V_COS = $03
V_CX = $04
V_CZ = $05
V_ROWS = $06
V_COLS = $07
V_T = $0a
V_D = $0b
V_LAT = $0c
V_ACCL = $0d
V_ACCH = $0e
V_LL = $0f
V_LH = $10
V_RL = $11
V_RH = $12
V_COLOR = $13
V_WID = $14
V_HALF = $15
V_I = $17
V_RX = $18
V_RZ = $19
V_AX = $1a
V_AZ = $1b
V_TKL = $1d
V_TKH = $1e
V_PL = $1f              ; 2 bytes, pointer to a low-byte table page
V_PH = $21              ; 2 bytes, pointer to a high-byte table page
V_NP = $23
V_NN = $24

; The pillar scan (a cell crossing) and the rest of the pass (heading tables,
; projection) never share a pass (M1.5): a pass that crosses a cell only
; rescans and leaves the draw list of the previous pass in place (it is drawn
; once more, 1/50 s stale); the next pass does the tables and the projection.
; Before: scan + tables + projection in one pass (worst about 2 frames, 3 when
; both fell together); after: see docs/PERFORMANCE.md.
build_view:
    lda PX_H
    cmp bv_cx
    bne bv_rescan
    lda PZ_H
    cmp bv_cz
    beq bv_scan_ok
bv_rescan:
    jmp bv_scan             ; returns to the caller of build_view
bv_scan_ok:
    lda heading
    cmp bv_head
    beq bv_tab_ok
    sta bv_head
    tax
    lda sin_table,x
    sta V_SIN
    lda cos_table,x
    sta V_COS
    jsr bv_build_tables
bv_tab_ok:
    lda #0
    sta DL_COUNT
    sta V_I
    lda pl_count
    beq bv_done
bv_loop:
    jsr bv_pillar
    inc V_I
    lda V_I
    cmp pl_count
    bne bv_loop
bv_done:
    rts

; Fills the pillar list for the cells around the player's cell.
bv_scan:
    lda PX_H
    sta bv_cx
    lda PZ_H
    sta bv_cz
    lda #0
    sta pl_count
    lda #256-VIEW_RADIUS
    sta V_RZ
    lda PZ_H
    sec
    sbc #VIEW_RADIUS
    sta V_CZ
    lda #2*VIEW_RADIUS+1
    sta V_ROWS
bs_row:
    lda #256-VIEW_RADIUS
    sta V_RX
    lda PX_H
    sec
    sbc #VIEW_RADIUS
    sta V_CX
    lda #2*VIEW_RADIUS+1
    sta V_COLS
bs_cell:
    lda V_CX
    sta PA_CX
    lda V_CZ
    sta PA_CZ
    jsr pillar_at
    bcc bs_next
    ldx pl_count
    cpx #MAX_PILLARS
    bcs bs_next
    lda V_RX
    sta PL_RX,x
    lda V_RZ
    sta PL_RZ,x
    lda PA_PX
    sta PL_PX,x
    lda PA_PZ
    sta PL_PZ,x
    inc pl_count
bs_next:
    inc V_RX
    inc V_CX
    dec V_COLS
    bne bs_cell
    inc V_RZ
    inc V_CZ
    dec V_ROWS
    bne bs_row
    rts

; Product tables for the heading in V_SIN / V_COS (see header).
bv_build_tables:
    lda V_SIN
    jsr bt_step1
    lda #>AS_LO
    ldx #>AS_HI
    jsr bt_run_a
    lda V_COS
    jsr bt_step1
    lda #>AC_LO
    ldx #>AC_HI
    jsr bt_run_a
    lda V_SIN
    jsr bt_step16
    lda #>RS_LO
    ldx #>RS_HI
    jsr bt_run_r
    lda V_COS
    jsr bt_step16
    lda #>RC_LO
    ldx #>RC_HI
    jmp bt_run_r

; A = low page, X = high page; counts for the A tables (k = -12..11).
bt_run_a:
    ldy #11
    sty V_NP
    ldy #12
    sty V_NN
    jmp bt_run
; Counts for the R tables (k = -4..4).
bt_run_r:
    ldy #VIEW_RADIUS
    sty V_NP
    sty V_NN
bt_run:
    sta V_PL+1
    stx V_PH+1
    lda #0
    sta V_PL
    sta V_PH
    jmp bv_tab

; A = signed byte -> V_TKH:V_TKL = A (sign extended)
bt_step1:
    sta V_TKL
    ldx #0
    cmp #0
    bpl bt1_pos
    ldx #$ff
bt1_pos:
    stx V_TKH
    rts

; A = signed byte -> V_TKH:V_TKL = 16 * A
bt_step16:
    sta V_T
    asl
    asl
    asl
    asl
    sta V_TKL
    lda V_T
    cmp #$80
    ror
    cmp #$80
    ror
    cmp #$80
    ror
    cmp #$80
    ror
    sta V_TKH
    rts

; Table entry k = k * (V_TKH:V_TKL): index k for k = 0..V_NP, index 256 + k for
; k = -1..-V_NN. Low bytes via (V_PL),y, high bytes via (V_PH),y.
bv_tab:
    ldy #0
    lda #0
    sta V_ACCL
    sta V_ACCH
    sta (V_PL),y
    sta (V_PH),y
    ldx V_NP
bt_pos:
    iny
    lda V_ACCL
    clc
    adc V_TKL
    sta V_ACCL
    sta (V_PL),y
    lda V_ACCH
    adc V_TKH
    sta V_ACCH
    sta (V_PH),y
    dex
    bne bt_pos
    lda #0
    sta V_ACCL
    sta V_ACCH
    ldy #0
    ldx V_NN
bt_neg:
    dey
    lda V_ACCL
    sec
    sbc V_TKL
    sta V_ACCL
    sta (V_PL),y
    lda V_ACCH
    sbc V_TKH
    sta V_ACCH
    sta (V_PH),y
    dex
    bne bt_neg
    rts

; One pillar (index V_I of the pillar list) -> draw list.
bv_pillar:
    ldx V_I
    lda PL_RX,x
    sta V_RX
    lda PL_RZ,x
    sta V_RZ
    lda PL_PX,x         ; AX = floor((PX - PX_L) / 16)
    sec
    sbc PX_L
    bcc bp_axn
    lsr
    lsr
    lsr
    lsr
    jmp bp_axd
bp_axn:
    lsr
    lsr
    lsr
    lsr
    ora #$f0
bp_axd:
    sta V_AX
    lda PL_PZ,x
    sec
    sbc PZ_L
    bcc bp_azn
    lsr
    lsr
    lsr
    lsr
    jmp bp_azd
bp_azn:
    lsr
    lsr
    lsr
    lsr
    ora #$f0
bp_azd:
    sta V_AZ
    ; depth = RS[RX] + AS[AX] + RC[RZ] + AC[AZ]
    ldy V_RX
    lda RS_LO,y
    sta V_ACCL
    lda RS_HI,y
    sta V_ACCH
    ldy V_AX
    lda V_ACCL
    clc
    adc AS_LO,y
    sta V_ACCL
    lda V_ACCH
    adc AS_HI,y
    sta V_ACCH
    ldy V_RZ
    lda V_ACCL
    clc
    adc RC_LO,y
    sta V_ACCL
    lda V_ACCH
    adc RC_HI,y
    sta V_ACCH
    ldy V_AZ
    lda V_ACCL
    clc
    adc AC_LO,y
    sta V_ACCL
    lda V_ACCH
    adc AC_HI,y
    sta V_ACCH          ; sum high byte: 0..63 keeps d in 0..127
    cmp #64
    bcs bp_end          ; behind (negative) or beyond 127 steps
    asl V_ACCL
    rol V_ACCH
    lda V_ACCH
    sta V_D
    cmp #NEAR_D
    bcc bp_end
    ; lateral = RC[RX] + AC[AX] - RS[RZ] - AS[AZ]
    ldy V_RX
    lda RC_LO,y
    sta V_ACCL
    lda RC_HI,y
    sta V_ACCH
    ldy V_AX
    lda V_ACCL
    clc
    adc AC_LO,y
    sta V_ACCL
    lda V_ACCH
    adc AC_HI,y
    sta V_ACCH
    ldy V_RZ
    lda V_ACCL
    sec
    sbc RS_LO,y
    sta V_ACCL
    lda V_ACCH
    sbc RS_HI,y
    sta V_ACCH
    ldy V_AZ
    lda V_ACCL
    sec
    sbc AS_LO,y
    sta V_ACCL
    lda V_ACCH
    sbc AS_HI,y
    sta V_ACCH
    clc
    adc #64
    bmi bp_end          ; sum outside -16384..16383
    asl V_ACCL
    rol V_ACCH
    lda V_ACCH
    sta V_LAT
    bpl bp_abs          ; cull |lat| > d + 4 (see header)
    eor #$ff
bp_abs:
    sta V_T
    lda V_D
    clc
    adc #4
    cmp V_T
    bcc bp_end
    jsr bv_project
    bcc bp_end
    jmp bv_insert
bp_end:
    rts

; Column span, clip, half height, colour. Out: carry set = visible;
; V_LL first column, V_WID width, V_HALF, V_COLOR.
bv_project:
    lda V_LAT
    sta MUL_A
    ldx V_D
    lda rcp_table,x
    sta MUL_B
    jsr mul_s8
    ldy #4              ; arithmetic shift right by 4
bpj_shift:
    lda MUL_HI
    cmp #$80
    ror MUL_HI
    ror MUL_LO
    dey
    bne bpj_shift
    lda MUL_LO          ; left = offset + (20 - width/2)
    clc
    adc lbase_table,x
    sta V_LL
    lda MUL_HI
    adc #0
    sta V_LH
    lda V_LL            ; right = left + width - 1
    clc
    adc wm1_table,x
    sta V_RL
    lda V_LH
    adc #0
    sta V_RH
    bmi bpj_gone        ; right < 0: off the left edge
    lda V_LH
    bmi bpj_lneg
    bne bpj_gone        ; left >= 256
    lda V_LL
    cmp #40
    bcc bpj_lok
bpj_gone:
    clc
    rts
bpj_lneg:
    lda #0
    sta V_LL            ; clip the left edge
bpj_lok:
    lda V_RH
    bne bpj_rclip
    lda V_RL
    cmp #40
    bcc bpj_rok
bpj_rclip:
    lda #39
    sta V_RL            ; clip the right edge
bpj_rok:
    lda V_RL
    sec
    sbc V_LL
    clc
    adc #1
    sta V_WID
    lda half_table,x
    sta V_HALF
    lda V_D
    cmp #COLOR_MID_D
    bcs bpj_far
    cmp #COLOR_NEAR_D
    bcs bpj_mid
    lda #COL_NEAR
    jmp bpj_col
bpj_mid:
    lda #COL_MID
    jmp bpj_col
bpj_far:
    lda #COL_FAR
bpj_col:
    sta V_COLOR
    sec
    rts

; Insert the pillar sorted by V_D, largest (farthest) first; equal depths keep
; arrival order. When the list is full the farthest entry is dropped.
bv_insert:
    ldx DL_COUNT
    cpx #MAX_DRAW
    bcc bi_find
    lda V_D
    cmp DL_DEPTH
    bcs bi_ret          ; not nearer than the farthest listed: drop the new one
    ldx #0
bi_shift:
    lda DL_COL+1,x
    sta DL_COL,x
    lda DL_WID+1,x
    sta DL_WID,x
    lda DL_HALF+1,x
    sta DL_HALF,x
    lda DL_COLOR+1,x
    sta DL_COLOR,x
    lda DL_DEPTH+1,x
    sta DL_DEPTH,x
    inx
    cpx #MAX_DRAW-1
    bne bi_shift
    dec DL_COUNT
    ldx DL_COUNT
bi_find:
    cpx #0
    beq bi_place
    lda DL_DEPTH-1,x
    cmp V_D
    bcs bi_place        ; entry before is as far or farther: stop here
    sta DL_DEPTH,x      ; move it up one place
    lda DL_COL-1,x
    sta DL_COL,x
    lda DL_WID-1,x
    sta DL_WID,x
    lda DL_HALF-1,x
    sta DL_HALF,x
    lda DL_COLOR-1,x
    sta DL_COLOR,x
    dex
    jmp bi_find
bi_place:
    lda V_LL
    sta DL_COL,x
    lda V_WID
    sta DL_WID,x
    lda V_HALF
    sta DL_HALF,x
    lda V_COLOR
    sta DL_COLOR,x
    lda V_D
    sta DL_DEPTH,x
    inc DL_COUNT
bi_ret:
    rts

; Cache state. bv_head starts at 255 (heading starts at 0) so the first pass
; builds the tables; bv_cx/bv_cz start at 0 (start cell is 128) so the first
; pass scans.
bv_head:
    .byte $ff
bv_cx:
    .byte 0
bv_cz:
    .byte 0
pl_count:
    .byte 0
