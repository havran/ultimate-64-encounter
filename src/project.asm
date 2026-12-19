; View transform and projection (M1.3, sped up in M1.3b, precise in M2.4b, cheaper in M2.4c):
; world pillars -> draw list.
;
; M2.4g smooth turning: the view also uses HEAD_F ($e6, the heading fraction, 1/256 step).
; After the usual depth D and lateral L of a surviving pillar (integer heading), the small
; extra rotation d = HEAD_F/256 * 2*pi/256 (<= 0.0245 rad) is applied inside bv_project,
; after the normalisation (n, dn, ln) and before the reciprocal lookup:
;   G  = (((HEAD_F*201) >> 8) + 2) >> 2   (0..50; d = G/2048 rad; G = 0: skipped, V_G)
;   m  = dn >> 7 (64..127);  TL = RQ[m+G] - RQ[m-G]   (~ dn*d)
;   lh = ln >> 8 (signed byte); TD = RD[lh+G] - RD[lh-G] (~ ln*d)
;   dn += TD, ln -= TL (both from the unrotated dn, ln), one renormalisation step
;   (dn >= 16384: shift right, n-1; dn < 8192: shift left, n+1).
; RQ[n] = n^2/4 >> 4 (n 0..255), RD[x] = x^2/4 >> 3 (x signed byte), built by rot_init at
; $f800-$fbff. Culls, colour and the depth key use the unrotated depth (the cull arc was
; proved by brute force to lose no visible pillar for any HEAD_F, tools/gen_cullarc.py).
; The heading tables of tb_init are built from a 16-bit sine (src/sin16tab.inc), so the
; rotation has no 8-bit sine rounding steps. update_player walks along the heading
; interpolated with HEAD_F (src/world.asm), so walking and viewing agree. The "view
; unchanged" test of build_view includes HEAD_F (bv_lhf).
;
; M2.4h base heading (hysteresis): the cached pillar terms, the heading table pointers, the
; player-term sin/cos and the arc cull belong to a BASE heading b = bv_head ($d0), not to the
; current heading. The view is the base turned by the SIGNED offset s = (heading - b) * 256 +
; HEAD_F in [-256, 255], i.e. G is signed (-50..50): G = sign(s) * (((|s| * 201) >> 8) + 2) >> 2.
; The terms stay valid while heading + HEAD_F / 256 lies in [b - 1, b + 1) (o = heading - b is 0
; or -1); otherwise b moves 2 steps in the turning direction (o = 1, 2 -> b + 2; o = -2, -3 ->
; b - 2), a far jump takes the heading itself. So the terms are rebuilt about every 2nd heading
; step. The arc table (src/cullarc.inc, WIDEN 3 in tools/gen_cullarc.py) covers the window.
; Oracle: tools/view_ref.py build_view(..., base=b). Checked in Python over 153 701 passes of
; curved walks: the survivor list equals the oracle list of the same base in every pass; the
; on-screen pillars equal those of the exact heading except 1 px roundings at the screen edge
; (181 passes, 0.12 %, docs/PERFORMANCE.md).
;
; Three caches keep build_view cheap:
;  * Pillar list (PL_*): the pillars of the (2R+1) x (2R+1) cells around the player's
;    cell, found with pillar_at. It only changes when the player's cell (PX_H, PZ_H)
;    changes, so bv_scan runs once per cell crossing, not once per pass. Per pillar: the
;    cell offset + 4 (RX, RZ = 0..8), the centre inside its cell split in 16 unit steps and
;    units (PL_AX = PX >> 4, PL_LX = (PX and 15) + 16, same for z). Scan order: z rows, x
;    inside.
;  * Heading tables (M2.4c): for every one of the 256 headings the product tables
;    AS[k] = 2*k*sin (k = 0..15), LS[l] = floor(l*sin/8) (l = 0..15, stored at index 16 + l
;    of the same array) and RS[j] = 32*(j-4)*sin (j = 0..8) are made once at start
;    (tb_init); a heading change only points 8 zero page pointers at the two sets (sin of
;    the heading, cos = sin of heading + 64): no table work in the pass any more.
;  * Pillar terms (M2.4c): depth and lateral of a pillar split into a pillar term (cell
;    offset and centre, relative to the origin of the player's cell) and a player term (the
;    position inside the cell). The pillar terms (Pd, Pl) only depend on the heading and the
;    player's cell, so bv_terms computes them once per heading change or cell crossing, drops
;    every pillar that cannot be seen from anywhere in the cell (coarse cull) and keeps the
;    survivors in SV_* (about 40 % of the list). A pass that only moved the player costs one
;    16 bit subtraction each for depth and lateral per survivor, plus the projection.
;
; Maths (all integer, reproduced exactly by tools/view_ref.py). Depth and lateral are 16 bit
; signed values in S16 = world units * 16 (1/16 unit steps, since M2.4b):
;   depth   = (dx*sin(h) + dz*cos(h)) / 8      (sin/cos amplitude 127, scale /128, * 16)
;   lateral = (dx*cos(h) - dz*sin(h)) / 8      (right of the view = positive)
;   pillar term, per axis: 32*r*k + 2*(P >> 4)*k + floor((P and 15)*k / 8) with r = cell
;     offset -4..4, P the centre 64..191, k = sin or cos (RS + AS + LS lookups):
;     Pd = part(RX, PX, sin) + part(RZ, PZ, cos),  Pl = part(RX, PX, cos) - part(RZ, PZ, sin)
;   player term: u = (PX_L and 15) * 16 + (PX_F >> 4), v the same for z (8 bit, 1/16 unit):
;     Wd = AS[PX_L >> 4] + AC[PZ_L >> 4] + ((u*sin + v*cos + 16) >> 7)
;     Wl = AC[PX_L >> 4] - AS[PZ_L >> 4] + ((u*cos - v*sin + 16) >> 7)
;   depth = Pd - Wd, lateral = Pl - Wl.
;   Heading 0 looks along +Z, 64 along +X, so turning right (heading grows)
;   moves pillars to the left on the screen, as in M0.
; Coarse cull (bv_terms, cell part only: RS[RX] + RC[RZ] = depth, RC[RX] - RS[RZ] = lateral,
; high bytes dh, lh): drop the pillar when dh < -12 or |lh| > (t>>1) + (t>>3) + 38 with
; t = max(dh, 0). The fine parts and the player's position move depth and lateral by at
; most about 18 high byte steps, so no pillar that can be seen from inside the cell is
; dropped (checked against tools/view_ref.py over random states, no misses).
; Culling in the pass: depth must be >= 0 and its high byte d = NEAR_D..127 (M2.5: 2..127 =
; 32 to 2032 units; before M2.5 it was 5..127 = 80 units); |lateral high byte| <= (d>>1) +
; (d>>3) + 5 (a negative high byte is tested as its complement; only pillars the clip below
; removes anyway are dropped, M2.4b used d + 4).
; M2.5 near limit: a pillar (80 units wide, centre at least 78.7 units from the player, collision
; radius COLL_R 80) can still show a part from a depth of 41 units, so every depth from 32
; units is projected. Depth 32..63.99 units needs one more normalisation step: n = 4 (D in
; 8192..16383 after a left shift by 4). Its half-width table hw[4] does not fit the hw pages
; ($48 + 2n would be $50 = the sin table): HW4_LO $fc00 / HW4_HI $fd00 (rcp_init). Limits kept
; inside the range: lh (the lateral high byte used for the RD lookup) is clamped to +-77 (a
; visible n = 4 pillar reaches about +-78, RD is indexed by lh + G with G <= 50 inside a signed
; byte), and a rotation that would push n = 4 up to n = 5 (depth below 32 units, never visible
; at the collision distance) rejects the pillar. The cull arc (src/cullarc.inc) is made with
; D0 = 30 units (tools/gen_cullarc.py). Checked by tools/near_check.py: 0 pillars missing with
; 1 px or more visible in 19.2 million random reachable states (docs/PERFORMANCE.md, M2.5).
; Projection (no division), screen x in multicolour pixels (160 x 72 per half, 4
; pixels a column, 8 pixel rows a row), 140 pixels per unit of lateral/depth (FOV 60
; degrees over 160 pixels):
;   D and the lateral L are shifted together by n bits (n = -1, 0..4) so that D is in
;   8192..16383. i = the 8 bits of D below the leading one (the index, 0..255);
;   R = rcp[i] = round(2^19 * 140 / D_centre(i)) (14 bits, rcp_init).
;   c8 = (|L| * R) >> 16 is the pillar centre offset in 1/8 pixel: with |L| = LH:LL and
;   R = RH:RL, c8 = LH*RH + ((LH*RL + LL*RH + 128) >> 8) (three unsigned 8 x 8 products,
;   mul_u8), negated for a negative L. Q = 5 * R; h8 = Q >> (7 - n) is the pillar half
;   height in 1/8 pixel rows (320 units tall, 80 units wide: width = h8/2 in 1/8 pixel).
;   left = (644 + c8 - (h8 >> 2)) >> 3, right = ((644 + c8 + (h8 >> 2)) >> 3) - 1
;   (pixel centres inside the pillar, 644 = 640 + 4 to round), half = (h8 + 4) >> 3
;   capped at 72 rows. The pixels are clipped to 0..159 here, so the draw list is
;   always on screen.
; Depth colour: d < COLOR_NEAR_D black, < COLOR_MID_D grey 12, else grey 11.
;
; Draw list (live RAM, also the debug dump; DL_* are 16-byte arrays, index 0 =
; farthest, painter's order):
;   $ba10 DL_COUNT  number of entries (0..MAX_DRAW)
;   $ba20 DL_L      left edge x in pixels (0..159)
;   $ba30 DL_R      right edge x in pixels (DL_L..159)
;   $ba40 DL_HALF   half height in pixel rows (1..72)
;   $ba50 DL_COLOR  shade base character code (COL_NEAR 1, COL_MID 57, COL_FAR 113)
;   $ba60 DL_DEPTH  d, 16-unit steps (sort key)
; If more than MAX_DRAW pillars qualify, the farthest are dropped.
; Pillar list (64 each, count in pl_count): $bb00 PL_RX, $bb40 PL_RZ, $bb80 PL_AX,
; $bbc0 PL_LX, $bc00 PL_AZ, $bc40 PL_LZ. Survivors with their terms (64 each, count in
; V_SVN): $bd00 SV_DL, $bd40 SV_DH, $bd80 SV_LL, $bdc0 SV_LH.
; Heading tables $5400-$b3ff (see TB_* below).
;
; Zero page used: $02-$24 (free; BASIC/KERNAL are out; $16 belongs to src/view.asm),
; $6c-$84 (M2.4b), $85-$a1 (M2.4c); $25-$27 belong to src/view.asm. mul_s8 / mul_u8 own
; $f0-$f4, pillar_at $eb-$ef.

; M2.7 view radius: 4 cells at 1 MHz (the window is the full 9 x 9 square), 7 cells with turbo (a circle:
; the cells with a*a + b*b < 64, rw_w below: 193 of 225 cells, at most 57 pillars in any of the 65536
; start cells, measured with tools/view_ref.py pillar_at). The radius is chosen in build_view from turbo_on
; (view_r, view_n, win_off) and a change rescans the whole window. Cell offsets are stored + 7 (RX, RZ =
; 0..14), the arc table has 15 x 15 entries (cell index RZ * 15 + RX). Window limit: cell part of depth and
; lateral = distance of the cell centres < 8 cells = 2048 units, so the 16 bit sums (units * 16) cannot
; wrap in the cell part; a pillar whose final depth or lateral wraps (a true distance above 2047 units)
; is rejected by bv_pass / the lateral cull (proof: tools/far_check.py, no ghost in 12.8 million states).
VIEW_RADIUS = 4         ; stock radius (1 MHz)
VIEW_RADIUS_T = 7       ; turbo radius
MAX_DRAW = 16
MAX_PILLARS = 64        ; list maximum measured: 57 (radius 7 circle, all 65536 start cells)
NEAR_D = 2              ; M2.5: 32 units (was 5 = 80); depth 32..63 units is normalisation n = 4
COLOR_NEAR_D = 25       ; d < 25 (400 units): black
COLOR_MID_D = 50        ; d < 50 (800 units): grey 12, beyond: grey 11
CULL_K = 38             ; coarse cull margin (see header)
; DL_COLOR holds the shade base of the view character codes (src/view.asm):
; pixels %11 (near, colour RAM 8 = black), %01 ($d022 = 12), %10 ($d023 = 11).
COL_NEAR = 1
COL_MID = 57            ; M2.8: 56 characters a shade (was 81 / 161 with 80)
COL_FAR = 113

DL_COUNT = $ba10
DL_L = $ba20
DL_R = $ba30
DL_HALF = $ba40
DL_COLOR = $ba50
DL_DEPTH = $ba60

PL_RX = $bb00
PL_RZ = $bb40
PL_AX = $bb80
PL_LX = $bbc0
PL_AZ = $bc00
PL_LZ = $bc40
PL_CI = $bc80           ; cell index RZ * 15 + RX (arc table, M2.7: was RZ * 9 + RX)
S_RB = $a2              ; 15 * RZ of the row being listed (zero page)
V_K = $ba               ; M2.7: row table index of the row being listed (rw_*), zero page ($ba is free)
SV_DL = $bd00
SV_DH = $bd40
SV_LL = $bd80
SV_LH = $bdc0

; Heading tables, 256 headings: AS / LS arrays 32 bytes a heading (low bytes, high bytes in
; a second region $2000 higher), RS arrays 16 bytes a heading (9 used).
TB_ASLO = $5400         ; $5400-$73ff
TB_ASHI = $7400         ; $7400-$93ff
TB_RLO = $9400          ; $9400-$a3ff
TB_RHI = $a400          ; $a400-$b3ff
TB_ASHI_OFF = $20       ; high byte distance TB_ASLO -> TB_ASHI
TB_RHI_OFF = $10        ; high byte distance TB_RLO -> TB_RHI

RCP_LO = $3e00         ; M2.4b reciprocal table, 256 entries (rcp_init). M2.7: moved from $4400 (the pages
RCP_HI = $3f00         ; $44 / $45 are now hw[-2]); the code and the data tail must end below $3e00
HW_BASE = $4000         ; half-width tables hw[n][i], 16 bit, pages $4400-$4fff:
                        ; n = -2 (M2.7): lo $4400 hi $4500, -1: $4600/$4700, 0: $4800/$4900,
                        ; 1: $4a00/$4b00, 2: $4c00/$4d00, 3: $4e00/$4f00 (low page = $48 + 2n)
HW4_LO = $fc00         ; M2.5: hw[4] (depth 32..63 units); the formula page = $48 + 2n would give $50
HW4_HI = $fd00         ; (the sin table), so n = 4 has its own pages in the free RAM at $fc00
V_HLP = $80             ; 2 bytes, pointer to the low-byte page of hw[n] (low byte 0)
V_HHP = $82             ; 2 bytes, pointer to the high-byte page
V_IDX = $84             ; reciprocal index of the pillar being projected

V_SIN = $02
V_COS = $03
V_CX = $04
V_CZ = $05
V_ROWS = $06
V_COLS = $07
V_TKX = $08             ; sign extension byte of the table step
V_ACCT = $09            ; third accumulator byte (fine tables)
V_T = $0a
V_D = $0b
V_T2 = $0c
V_ACCL = $0d
V_ACCH = $0e
V_LL = $0f
V_LH = $10
V_RL = $11
V_RH = $12
V_COLOR = $13
V_HALF = $15
V_I = $17
V_RX = $18
V_RZ = $19
V_STL = $1f             ; table step (tb_init)
V_STH = $20
V_NN = $24              ; survivors in the pass loop

; M2.4b projection scratch (zero page $6c-$7f)
V_DL = $72              ; depth D (S16), low / high byte
V_DH = $73
V_RCL = $74             ; R = rcp[i], low / high
V_RCH = $75
V_SGN = $76             ; sign of the lateral (bit 7)
V_N = $77               ; normalisation shift n (-1..3)
V_BL = $78              ; cross terms sum
V_BH = $79
V_C8L = $7a             ; c8, later 644 + c8
V_C8H = $7b
V_QL = $7c              ; Q, then h8, then h8 >> 2
V_QH = $7d

; M2.4c (zero page $85-$a1): heading table pointers, sin set at PT_*, cos set at PT_* + 8
PT_ASLO = $85           ; 2 bytes each: AS/LS low bytes, AS/LS high bytes, RS low, RS high
PT_ASHI = $87
PT_RLO = $89
PT_RHI = $8b
V_WDL = $95             ; player term of depth Wd, low / high
V_WDH = $96
V_WLL = $97             ; of lateral Wl
V_WLH = $98
V_SVN = $99             ; survivors
V_U = $9a               ; player position inside the cell in 1/16 unit, x and z
V_V = $9b
V_NSIN = $9c            ; -sin
V_J = $9d               ; loop index
V_NX = $9e              ; PX_L >> 4, PZ_L >> 4
V_NZ = $9f
V_RSL = $a0             ; (u*a + v*b + 16) >> 7, low / high
V_RSH = $a1

; M2.4g heading fraction: zero page $c0-$c3, tables in free RAM $f800-$fbff (VIC bank 3 does not
; use them; the CPU reads RAM there with $01 = $35)
V_G = $c0               ; turn angle of the heading fraction: G / 2048 rad, G = 0..50 (bv_gcalc)
bv_head = $d0           ; M2.4h: base heading of the cached terms (zero page: readable at $d0; set to $ff at start)
V_M = $c1               ; depth >> 7 of the pillar being projected (64..127)
V_TLL = $c2             ; TL = depth * d, low / high
V_TLH = $c3
RQ_LO = $f800           ; RQ[n] = floor(n * n / 4) >> 4, n = 0..255 (low bytes; rot_init)
RQ_HI = $f900
RD_LO = $fa00           ; RD[x] = floor(x * x / 4) >> 3, x = -128..127, index = the byte
RD_HI = $fb00

; M2.4 scan scratch (zero page $58-$62) and the ring cache (free RAM above the code)
S_PXP = $58             ; 2 bytes, pointer to a RING_PX row
S_PZP = $5a             ; 2 bytes, pointer to a RING_PZ row
S_CX = $5c
S_CZ = $5d
S_N = $5e
S_DX = $5f
S_DZ = $60
S_T = $61
S_M = $62
RING_PX = $4000
RING_PZ = $4100

; M2.4: build_view returns at once (bv_ran = 0) when the position (integer
; bytes and, since M2.4b, the fraction bytes) and the heading are those of the
; last build: the draw list is still valid. A cell crossing scans only the cells
; that entered the 9 x 9 window (one column and/or one row of 9) into a ring cache
; and rebuilds the pillar list from the ring; a jump of more than one cell (the
; first pass) scans all 81. The scan has a pass of its own (the draw list stays).
; Ring cache RING_PX / RING_PZ, 16 x 16 bytes each, index (cz & 15) * 16 +
; (cx & 15): RING_PX = 0 means no pillar in that cell, else the pillar centre PX
; (64..191) and RING_PZ its PZ. The 9 cells of a row or column of the window never
; share a slot.
; M2.4c: a pass after a crossing or a heading change first points the table pointers at
; the heading (tb_ptr) and recomputes the survivors (bv_terms); every pass computes the
; player term (bv_player) and walks the survivors (bv_pass).
build_view:
    lda turbo_on            ; M2.7: radius 4 (1 MHz) or 7 (turbo); turbo_on is only written by irq_hud
    cmp bv_lturbo           ; (speed_apply), read once here
    bne bv_radj
    lda PX_L
    cmp bv_lpxl
    bne bv_go
    lda PZ_L
    cmp bv_lpzl
    bne bv_go
    lda PX_F
    cmp bv_lpxf
    bne bv_go
    lda PZ_F
    cmp bv_lpzf
    bne bv_go
    lda PX_H
    cmp bv_cx
    bne bv_go
    lda PZ_H
    cmp bv_cz
    bne bv_go
    lda heading
    cmp bv_lhd              ; M2.4h: the last heading (bv_head is the base heading of the terms)
    bne bv_go
    lda HEAD_F              ; M2.4g: the fraction turns the view too
    cmp bv_lhf
    bne bv_go
    lda #0
    sta bv_ran
    rts
bv_radj:
    jmp bv_rad              ; (out of branch range from the top)
bv_go:
    lda #1
    sta bv_ran
    lda HEAD_F
    sta bv_lhf
    lda heading
    sta bv_lhd
    lda PX_L
    sta bv_lpxl
    lda PZ_L
    sta bv_lpzl
    lda PX_F
    sta bv_lpxf
    lda PZ_F
    sta bv_lpzf
    lda PX_H
    cmp bv_cx
    bne bv_cross
    lda PZ_H
    cmp bv_cz
    beq bv_scan_ok
bv_cross:
    jsr bv_scan
    lda #0
    sta bv_tv               ; the survivors are those of the old cell
    lda PX_L                ; the scan has a pass of its own: the draw list stays,
    eor #$ff                ; the next pass builds (this forces it)
    sta bv_lpxl
    rts
bv_scan_ok:
    lda heading             ; M2.4h: the terms stay valid while heading + HEAD_F / 256 is in
    sec                     ; [bv_head - 1, bv_head + 1): o = heading - bv_head is 0 or -1.
    sbc bv_head             ; Else the base moves 2 steps in the turning direction (o = 1, 2 or
    beq bv_tab_ok           ; -2, -3: o becomes -1 / 0), a far jump takes the heading itself.
    cmp #$ff
    beq bv_tab_ok
    ldx bv_head
    cmp #1
    beq bv_rbp
    cmp #2
    beq bv_rbp
    cmp #$fe
    beq bv_rbm
    cmp #$fd
    beq bv_rbm
    ldx heading
    jmp bv_rbs
bv_rbp:
    inx
    inx
    jmp bv_rbs
bv_rbm:
    dex
    dex
bv_rbs:
    stx bv_head
    txa
    tax
    lda sin_table,x
    sta V_SIN
    eor #$ff
    clc
    adc #1
    sta V_NSIN
    lda cos_table,x
    sta V_COS
    txa
    ldx #0
    jsr tb_ptr              ; sin set
    lda bv_head
    clc
    adc #64
    ldx #8
    jsr tb_ptr              ; cos set
    lda #0
    sta bv_tv
bv_tab_ok:
    jsr bv_gcalc            ; M2.4g: turn angle of the heading fraction
    jsr bv_player
    lda bv_tv
    bne bv_have
    jsr bv_terms
    lda #1
    sta bv_tv
bv_have:
    lda #0
    sta DL_COUNT
    lda V_SVN
    beq bv_done
    sta V_NN                ; survivors
    lda #0
    sta V_J
bv_loop:
    jsr bv_pass
    inc V_J
    lda V_J
    cmp V_NN
    bne bv_loop
bv_done:
    rts

; M2.7: the speed changed (or the first pass): set the view radius from turbo_on (A, already read) and
; scan the whole window again (bv_cx far from PX_H: bv_scan takes the full-scan path, then bv_tv = 0 makes
; the next pass rebuild the survivors; the draw list stays as it is until that pass). Runs in the main loop
; only, between two passes: no IRQ code reads view_r / view_n / win_off.
bv_rad:
    sta bv_lturbo
    tax                     ; (sets the flags: the cmp in build_view left Z = 0)
    bne bvr_t
    lda #VIEW_RADIUS
    ldx #2*VIEW_RADIUS+1
    ldy #0                  ; row tables rw_*[0..8]
    jmp bvr_set
bvr_t:
    lda #VIEW_RADIUS_T
    ldx #2*VIEW_RADIUS_T+1
    ldy #9                  ; row tables rw_*[9..23]
bvr_set:
    sta view_r
    stx view_n
    sty win_off
    lda PX_H
    eor #$80
    sta bv_cx
    jmp bv_go

; Cell crossing: scan the cells that entered the window into the ring, then
; rebuild the pillar list (scan order: z rows, x inside, as before M2.4).
bv_scan:
    lda PX_H
    sec
    sbc bv_cx
    sta S_DX
    lda PZ_H
    sec
    sbc bv_cz
    sta S_DZ
    lda PX_H
    sta bv_cx
    lda PZ_H
    sta bv_cz
    lda S_DX
    clc
    adc #1
    cmp #3
    bcs bs_full             ; moved more than one cell: scan everything
    lda S_DZ
    clc
    adc #1
    cmp #3
    bcs bs_full
    lda S_DX
    beq bs_nocol
    bmi bs_cneg
    lda PX_H
    clc
    adc view_r
    jmp bs_cgo
bs_cneg:
    lda PX_H
    sec
    sbc view_r
bs_cgo:
    sta PA_CX               ; the new column (the whole column of the square: the circle moves too)
    lda PZ_H
    sec
    sbc view_r
    sta PA_CZ
    lda view_n
    sta S_N
bs_col:
    jsr bs_cell
    inc PA_CZ
    dec S_N
    bne bs_col
bs_nocol:
    lda S_DZ
    beq bs_rebuild
    bmi bs_rneg
    lda PZ_H
    clc
    adc view_r
    jmp bs_rgo
bs_rneg:
    lda PZ_H
    sec
    sbc view_r
bs_rgo:
    sta S_CZ                ; the new row
    jsr bs_row
    jmp bs_rebuild
bs_full:
    lda PZ_H
    sec
    sbc view_r
    sta S_CZ
    lda view_n
    sta S_M
bs_fl:
    jsr bs_row
    inc S_CZ
    dec S_M
    bne bs_fl
bs_rebuild:
    lda #0
    sta pl_count
    lda PZ_H
    sec
    sbc view_r
    sta S_CZ
    lda #7
    sec
    sbc view_r              ; RZ of the first row = 7 - radius (RX, RZ = cell offset + 7)
    sta V_RZ
    lda win_off
    sta V_K
    lda view_n
    sta V_ROWS
    lda #>RING_PX
    sta S_PXP+1
    lda #>RING_PZ
    sta S_PZP+1
br_row:
    lda S_CZ
    asl
    asl
    asl
    asl
    sta S_PXP
    sta S_PZP
    ldx V_K                 ; row table index (win_off + row number): w = rw_w[x]
    lda rw_rb,x             ; S_RB = 15 * RZ, the row part of the cell index
    sta S_RB
    lda PX_H                ; only cells with cx + cz even can hold a pillar: S_T = parity of the
    eor S_CZ                ; first cell (PX_H - w + cz) = parity of PX_H + w + cz; start at offset
    eor rw_w,x              ; -w + S_T, w + 1 - S_T cells, step 2
    and #1
    sta S_T
    lda PX_H
    sec
    sbc rw_w,x
    clc
    adc S_T
    and #15
    tay
    lda rw_rx0,x            ; V_RX = 7 - w + S_T
    clc
    adc S_T
    sta V_RX
    lda rw_w1,x             ; V_COLS = w + 1 - S_T
    sec
    sbc S_T
    sta V_COLS
br_cell:
    lda (S_PXP),y
    beq br_next
    sta V_T
    lsr
    lsr
    lsr
    lsr
    ldx pl_count
    sta PL_AX,x             ; PX >> 4
    lda V_T
    and #15
    ora #16                 ; fine table index 16 + (PX and 15)
    sta PL_LX,x
    lda (S_PZP),y
    sta V_T
    lsr
    lsr
    lsr
    lsr
    sta PL_AZ,x
    lda V_T
    and #15
    ora #16
    sta PL_LZ,x
    lda V_RX
    sta PL_RX,x
    clc
    adc S_RB
    sta PL_CI,x             ; cell index (RZ * 15 + RX) for the arc table
    lda V_RZ
    sta PL_RZ,x
    inc pl_count
br_next:
    iny
    iny
    tya
    and #15
    tay
    inc V_RX
    inc V_RX
    dec V_COLS
    beq br_rowend
    jmp br_cell
br_rowend:
    inc S_CZ
    inc V_RZ
    inc V_K
    dec V_ROWS
    beq br_end
    jmp br_row
br_end:
    rts

; Row S_CZ of the window: cells PX_H-4 .. PX_H+4 into the ring.
bs_row:
    lda S_CZ
    sta PA_CZ
    lda PX_H
    sec
    sbc view_r
    sta PA_CX
    lda view_n
    sta S_N
bsr_l:
    jsr bs_cell
    inc PA_CX
    dec S_N
    bne bsr_l
    rts

; Cell PA_CX, PA_CZ into the ring (RING_PX = 0 when it holds no pillar).
bs_cell:
    lda PA_CX               ; odd cells (cx + cz) never hold a pillar and the
    eor PA_CZ               ; rebuild never reads them: leave the ring alone
    and #1
    bne bc_rts
    lda PA_CZ
    asl
    asl
    asl
    asl
    sta S_T
    lda PA_CX
    and #15
    ora S_T
    tay
    jsr pillar_at           ; keeps Y
    bcc bc_empty
    lda PA_PX
    sta RING_PX,y
    lda PA_PZ
    sta RING_PZ,y
    rts
bc_empty:
    lda #0
    sta RING_PX,y
bc_rts:
    rts

; Reciprocal table (M2.4b), generated once at start (about 230k cycles, estimate):
; R[i] = round(2^19 * 140 / (8208 + 32 * i)), i = 0..255, 14 bits, low bytes at
; RCP_LO, high bytes at RCP_HI (free RAM, VIC bank 0 does not see it). The division is
; 19 shift-and-subtract steps of the remainder (starts at 140), then a rounding step.
; Clobbers A, X, Y and V_DL, V_DH, V_QL, V_QH, V_RCL, V_RCH, V_T.
rcp_init:
    ldy #0
    sty V_HLP           ; low bytes of the hw page pointers
    sty V_HHP
    lda #<8208
    sta V_DL
    lda #>8208
    sta V_DH
ri_loop:
    lda #140
    sta V_QL
    lda #0
    sta V_QH
    sta V_RCL
    sta V_RCH
    ldx #19
ri_bit:
    asl V_QL
    rol V_QH
    asl V_RCL
    rol V_RCH
    lda V_QL
    sec
    sbc V_DL
    sta V_T
    lda V_QH
    sbc V_DH
    bcc ri_no
    sta V_QH
    lda V_T
    sta V_QL
    inc V_RCL
ri_no:
    dex
    bne ri_bit
    asl V_QL            ; rounding: 2 * remainder >= D
    rol V_QH
    lda V_QL
    cmp V_DL
    lda V_QH
    sbc V_DH
    bcc ri_st
    inc V_RCL
    bne ri_st
    inc V_RCH
ri_st:
    lda V_RCL
    sta RCP_LO,y
    lda V_RCH
    sta RCP_HI,y
    lda V_RCL           ; Q = 5 * R, then hw[n] = Q >> (9 - n) for n = 3, 2, 1, 0, -1
    asl
    sta V_QL
    lda V_RCH
    rol
    sta V_QH
    asl V_QL
    rol V_QH
    lda V_QL
    clc
    adc V_RCL
    sta V_QL
    lda V_QH
    adc V_RCH
    sta V_QH
    ldx #5
ri_q6:
    lsr V_QH
    ror V_QL
    dex
    bne ri_q6
    lda V_QL
    sta HW4_LO,y        ; n = 4 (M2.5): Q >> 5
    lda V_QH
    sta HW4_HI,y
    lsr V_QH
    ror V_QL
    lda V_QL
    sta HW_BASE+$e00,y  ; n = 3
    lda V_QH
    sta HW_BASE+$f00,y
    lsr V_QH
    ror V_QL
    lda V_QL
    sta HW_BASE+$c00,y  ; n = 2
    lda V_QH
    sta HW_BASE+$d00,y
    lsr V_QH
    ror V_QL
    lda V_QL
    sta HW_BASE+$a00,y  ; n = 1
    lda V_QH
    sta HW_BASE+$b00,y
    lsr V_QH
    ror V_QL
    lda V_QL
    sta HW_BASE+$800,y  ; n = 0
    lda V_QH
    sta HW_BASE+$900,y
    lsr V_QH
    ror V_QL
    lda V_QL
    sta HW_BASE+$600,y  ; n = -1
    lda V_QH
    sta HW_BASE+$700,y
    lsr V_QH
    ror V_QL
    lda V_QL
    sta HW_BASE+$400,y  ; n = -2 (M2.7: a depth near 2048 units pushed over 16384 by the turn)
    lda V_QH
    sta HW_BASE+$500,y
    lda V_DL
    clc
    adc #32
    sta V_DL
    bcc ri_nc
    inc V_DH
ri_nc:
    iny
    beq ri_end
    jmp ri_loop
ri_end:
    rts

; A = signed byte -> A = $00 or $ff (its sign extension)
bv_sext:
    cmp #$80
    lda #0
    bcc bsx_p
    lda #$ff
bsx_p:
    rts

; Heading table pointers: A = angle, X = 0 (sin set) or 8 (cos set). The tables of the angle
; are at TB_ASLO + a * 32 (low bytes, 32), TB_ASHI + a * 32, TB_RLO + a * 16, TB_RHI + a * 16.
tb_ptr:
    sta V_T
    asl
    asl
    asl
    asl
    asl                     ; low byte of a * 32
    sta PT_ASLO,x
    sta PT_ASHI,x
    lda V_T
    asl
    asl
    asl
    asl                     ; low byte of a * 16
    sta PT_RLO,x
    sta PT_RHI,x
    lda V_T
    lsr
    lsr
    lsr                     ; a >> 3
    clc
    adc #>TB_ASLO
    sta PT_ASLO+1,x
    clc
    adc #TB_ASHI_OFF
    sta PT_ASHI+1,x
    lda V_T
    lsr
    lsr
    lsr
    lsr
    clc
    adc #>TB_RLO
    sta PT_RLO+1,x
    clc
    adc #TB_RHI_OFF
    sta PT_RHI+1,x
    rts

; Heading tables for all 256 headings (M2.4g: from the 16 bit sine of src/sin16tab.inc, about
; 0.7M cycles once at start, estimate). Per angle a with q = sin16[a] = 127 * 256 * sin(a):
; AS[k] = floor(2*k*q / 256) (k = 0..15) at index k, LS[l] = floor(l * (q >> 3) / 256) (l = 0..15)
; at index 16 + l (both: low bytes via PT_ASLO, high bytes via PT_ASHI), RS[j] = floor(32*(j-4)*q / 256)
; (j = 0..8, PT_RLO / PT_RHI). Each entry is bits 8..23 of a 24 bit sum of a step (2q, q >> 3, 32q;
; byte 2 of the step in V_TKX). Clobbers A, X, Y, V_T, V_J, V_QL, V_QH, V_TKX, V_STL, V_STH, V_ACC*.
tb_init:
    lda #0
    sta V_J
ti_ang:
    lda V_J
    ldx #0
    jsr tb_ptr
    ldx V_J
    lda sin16_lo,x
    sta V_QL
    lda sin16_hi,x
    sta V_QH
    lda V_QL                ; AS: step 2 q
    asl
    sta V_STL
    lda V_QH
    rol
    sta V_STH
    lda V_QH
    jsr bv_sext
    sta V_TKX
    lda #0
    sta V_ACCL
    sta V_ACCH
    sta V_ACCT
    ldy #0
    ldx #16
    jsr ti_run
    lda V_QL                ; LS: step q >> 3 (arithmetic)
    sta V_STL
    lda V_QH
    sta V_STH
    ldx #3
ti_q3:
    lda V_STH
    cmp #$80
    ror
    sta V_STH
    ror V_STL
    dex
    bne ti_q3
    lda V_STH
    jsr bv_sext
    sta V_TKX
    lda #0
    sta V_ACCL
    sta V_ACCH
    sta V_ACCT
    ldy #16
    ldx #16
    jsr ti_run
    lda V_QL                ; RS: step 32 q (|32 q| < 2^20)
    sta V_STL
    lda V_QH
    sta V_STH
    jsr bv_sext
    sta V_TKX
    ldx #5
ti_sh:
    asl V_STL
    rol V_STH
    rol V_TKX
    dex
    bne ti_sh
    lda #0                  ; start value -7 * 32 q (M2.7: 15 entries, cell offset -7..7; was -4 * 32 q, 9)
    sta V_ACCL
    sta V_ACCH
    sta V_ACCT
    ldx #7
ti_r0:
    lda V_ACCL
    sec
    sbc V_STL
    sta V_ACCL
    lda V_ACCH
    sbc V_STH
    sta V_ACCH
    lda V_ACCT
    sbc V_TKX
    sta V_ACCT
    dex
    bne ti_r0
    ldy #0
ti_r:
    lda V_ACCH
    sta (PT_RLO),y
    lda V_ACCT
    sta (PT_RHI),y
    lda V_ACCL
    clc
    adc V_STL
    sta V_ACCL
    lda V_ACCH
    adc V_STH
    sta V_ACCH
    lda V_ACCT
    adc V_TKX
    sta V_ACCT
    iny
    cpy #15
    bne ti_r
    inc V_J
    beq ti_end
    jmp ti_ang
ti_end:
    rts

; X entries of the running 24 bit sum (V_ACCT:V_ACCH:V_ACCL, step V_TKX:V_STH:V_STL) into
; (PT_ASLO),y / (PT_ASHI),y from index Y on: entry = bits 8..23 (V_ACCH, V_ACCT).
ti_run:
    lda V_ACCH
    sta (PT_ASLO),y
    lda V_ACCT
    sta (PT_ASHI),y
    lda V_ACCL
    clc
    adc V_STL
    sta V_ACCL
    lda V_ACCH
    adc V_STH
    sta V_ACCH
    lda V_ACCT
    adc V_TKX
    sta V_ACCT
    iny
    dex
    bne ti_run
    rts

; MUL_A unsigned x MUL_B signed -> MUL_HI:MUL_LO signed. Clobbers A, Y.
mul_us:
    jsr mul_u8
    lda MUL_B
    bpl mus_ok
    lda MUL_HI
    sec
    sbc MUL_A
    sta MUL_HI
mus_ok:
    rts

; M2.4g: turn angle of the heading fraction, once per pass: G = round(HEAD_F * pi / 16) =
; (((HEAD_F * 201) >> 8) + 2) >> 2 (0..50), the angle is G / 2048 rad (HEAD_F / 256 of a heading
; step is HEAD_F * 0.0000959 rad). G = 0 (HEAD_F <= 2): bv_project skips the turn.
bv_gcalc:
    lda heading             ; M2.4h: signed offset s = (heading - bv_head) * 256 + HEAD_F from the
    sec                     ; base heading of the terms, o = 0 or -1: G = sign(s) * Gf(|s|)
    sbc bv_head
    bne bg_neg
    lda HEAD_F
    jsr bg_g
    sta V_G
    rts
bg_neg:
    lda HEAD_F              ; |s| = 256 - HEAD_F
    bne bg_n1
    lda #256-50             ; |s| = 256: G = -50
    sta V_G
    rts
bg_n1:
    eor #$ff
    clc
    adc #1
    jsr bg_g
    eor #$ff
    clc
    adc #1
    sta V_G
    rts
bg_g:
    sta MUL_A               ; Gf(a) = (((a * 201) >> 8) + 2) >> 2
    lda #201
    sta MUL_B
    jsr mul_u8
    lda MUL_HI
    clc
    adc #2
    lsr
    lsr
    rts

; M2.4g: the two quarter-square tables of the turn (once at start, from SQ_LO / SQ_HI = floor(n*n/4),
; so mul_init first): RQ[n] = f(n) >> 4 for n = 0..255 (unsigned, at RQ_LO / RQ_HI), and
; RD[x] = f(|x|) >> 3 for the signed byte x (index = the byte, 0..127 and 128..255 = -128..-1,
; at RD_LO / RD_HI). Clobbers A, X, Y, V_QL, V_QH.
rot_init:
    ldx #0
rq_l:
    lda SQ_LO,x
    sta V_QL
    lda SQ_HI,x
    sta V_QH
    ldy #4
rq_s:
    lsr V_QH
    ror V_QL
    dey
    bne rq_s
    lda V_QL
    sta RQ_LO,x
    lda V_QH
    sta RQ_HI,x
    inx
    bne rq_l
    ldx #0                  ; RD: k = |x| = 0..128, f(k) >> 3 to index k (k < 128) and 256 - k
rd_l:
    lda SQ_LO,x
    sta V_QL
    lda SQ_HI,x
    sta V_QH
    ldy #3
rd_s:
    lsr V_QH
    ror V_QL
    dey
    bne rd_s
    cpx #128
    bcs rd_neg              ; k = 128: only index 128 (= -128)
    lda V_QL
    sta RD_LO,x
    lda V_QH
    sta RD_HI,x
rd_neg:
    cpx #0
    beq rd_nx
    txa
    eor #$ff
    clc
    adc #1                  ; 256 - k
    tay
    lda V_QL
    sta RD_LO,y
    lda V_QH
    sta RD_HI,y
rd_nx:
    inx
    cpx #129
    bne rd_l
    rts

; Player term of this pass (see header): Wd = V_WDH:V_WDL, Wl = V_WLH:V_WLL.
bv_player:
    lda PX_L
    lsr
    lsr
    lsr
    lsr
    sta V_NX
    lda PZ_L
    lsr
    lsr
    lsr
    lsr
    sta V_NZ
    lda PX_L
    asl
    asl
    asl
    asl
    sta V_U
    lda PX_F
    lsr
    lsr
    lsr
    lsr
    ora V_U
    sta V_U                 ; u = (PX_L and 15) * 16 + (PX_F >> 4)
    lda PZ_L
    asl
    asl
    asl
    asl
    sta V_V
    lda PZ_F
    lsr
    lsr
    lsr
    lsr
    ora V_V
    sta V_V
    lda V_U                 ; depth: u * sin + v * cos
    sta MUL_A
    lda V_SIN
    sta MUL_B
    jsr mul_us
    jsr bpl_first
    lda V_V
    sta MUL_A
    lda V_COS
    sta MUL_B
    jsr mul_us
    jsr bpl_second
    ldy V_NX                ; + AS[PX_L >> 4] + AC[PZ_L >> 4]
    lda V_RSL
    clc
    adc (PT_ASLO),y
    sta V_WDL
    lda V_RSH
    adc (PT_ASHI),y
    sta V_WDH
    ldy V_NZ
    lda V_WDL
    clc
    adc (PT_ASLO+8),y
    sta V_WDL
    lda V_WDH
    adc (PT_ASHI+8),y
    sta V_WDH
    lda V_U                 ; lateral: u * cos + v * (-sin)
    sta MUL_A
    lda V_COS
    sta MUL_B
    jsr mul_us
    jsr bpl_first
    lda V_V
    sta MUL_A
    lda V_NSIN
    sta MUL_B
    jsr mul_us
    jsr bpl_second
    ldy V_NX                ; + AC[PX_L >> 4] - AS[PZ_L >> 4]
    lda V_RSL
    clc
    adc (PT_ASLO+8),y
    sta V_WLL
    lda V_RSH
    adc (PT_ASHI+8),y
    sta V_WLH
    ldy V_NZ
    lda V_WLL
    sec
    sbc (PT_ASLO),y
    sta V_WLL
    lda V_WLH
    sbc (PT_ASHI),y
    sta V_WLH
    rts

; ACC = (first product + 16) + 32768 (a signed value made unsigned by flipping bit 15).
bpl_first:
    lda MUL_LO
    clc
    adc #16
    sta V_ACCL
    lda MUL_HI
    adc #0
    eor #$80
    sta V_ACCH
    rts

; ACC + (second product + 32768) = P1 + P2 + 16 + 65536 as a 17 bit unsigned number
; (carry = bit 16): the result V_RSH:V_RSL = (P1 + P2 + 16) >> 7 = (that >> 7) - 512.
bpl_second:
    lda V_ACCL
    clc
    adc MUL_LO
    sta V_ACCL
    lda MUL_HI
    eor #$80
    adc V_ACCH
    sta V_ACCH
    lda #0
    rol                     ; bit 16
    sta V_RSH
    lda V_ACCL
    asl                     ; carry = bit 7
    lda V_ACCH
    rol                     ; A = bits 14..7, carry = bit 15
    sta V_RSL
    rol V_RSH               ; 2 * bit 16 + bit 15
    lda V_RSH
    sec
    sbc #2
    sta V_RSH
    rts

; Survivors: the pillar terms of every pillar of the list that passes the coarse cull
; (see header), into SV_*, V_SVN = their number. Needs the table pointers (tb_ptr).
bv_terms:
    lda #0
    sta V_SVN
    sta V_J
    lda pl_count
    bne bt_loop
    rts
bt_loop:
    ldx V_J
    ldy PL_CI,x             ; coarse cull: is the base heading inside the arc of this cell?
    lda bv_head
    sec
    sbc arc_start,y
    cmp arc_len,y
    beq bt_in
    bcc bt_in
    jmp bt_next
bt_in:
    ldy PL_RX,x             ; cell part: depth RS[RX] + RC[RZ], lateral RC[RX] - RS[RZ]
    lda (PT_RLO),y
    sta V_DL
    lda (PT_RHI),y
    sta V_DH
    lda (PT_RLO+8),y
    sta V_ACCL
    lda (PT_RHI+8),y
    sta V_ACCH
    ldy PL_RZ,x
    lda V_DL
    clc
    adc (PT_RLO+8),y
    sta V_DL
    lda V_DH
    adc (PT_RHI+8),y
    sta V_DH
    lda V_ACCL
    sec
    sbc (PT_RLO),y
    sta V_ACCL
    lda V_ACCH
    sbc (PT_RHI),y
    sta V_ACCH
    ldy PL_AX,x             ; depth + AS[AX], lateral + AC[AX]
    lda V_DL
    clc
    adc (PT_ASLO),y
    sta V_DL
    lda V_DH
    adc (PT_ASHI),y
    sta V_DH
    lda V_ACCL
    clc
    adc (PT_ASLO+8),y
    sta V_ACCL
    lda V_ACCH
    adc (PT_ASHI+8),y
    sta V_ACCH
    ldy PL_LX,x             ; depth + LS[LX], lateral + LC[LX]
    lda V_DL
    clc
    adc (PT_ASLO),y
    sta V_DL
    lda V_DH
    adc (PT_ASHI),y
    sta V_DH
    lda V_ACCL
    clc
    adc (PT_ASLO+8),y
    sta V_ACCL
    lda V_ACCH
    adc (PT_ASHI+8),y
    sta V_ACCH
    ldy PL_AZ,x             ; depth + AC[AZ], lateral - AS[AZ]
    lda V_DL
    clc
    adc (PT_ASLO+8),y
    sta V_DL
    lda V_DH
    adc (PT_ASHI+8),y
    sta V_DH
    lda V_ACCL
    sec
    sbc (PT_ASLO),y
    sta V_ACCL
    lda V_ACCH
    sbc (PT_ASHI),y
    sta V_ACCH
    ldy PL_LZ,x             ; depth + LC[LZ], lateral - LS[LZ]
    lda V_DL
    clc
    adc (PT_ASLO+8),y
    sta V_DL
    lda V_DH
    adc (PT_ASHI+8),y
    sta V_DH
    lda V_ACCL
    sec
    sbc (PT_ASLO),y
    sta V_ACCL
    lda V_ACCH
    sbc (PT_ASHI),y
    sta V_ACCH
    ldx V_SVN
    lda V_DL
    sta SV_DL,x
    lda V_DH
    sta SV_DH,x
    lda V_ACCL
    sta SV_LL,x
    lda V_ACCH
    sta SV_LH,x
    inc V_SVN
bt_next:
    inc V_J
    lda V_J
    cmp pl_count
    beq bt_end
    jmp bt_loop
bt_end:
    rts

; One survivor (index V_J) -> draw list: depth and lateral from the pillar term and the
; player term, cull, project, insert.
bv_pass:
    ldx V_J
    lda SV_DL,x
    sec
    sbc V_WDL
    sta V_DL
    lda SV_DH,x
    sbc V_WDH
    sta V_DH
    bmi bp_rej              ; behind the player
    cmp #NEAR_D
    bcc bp_rej              ; nearer than 80 units
    sta V_D
    lda SV_LL,x
    sec
    sbc V_WLL
    sta V_ACCL
    lda SV_LH,x
    sbc V_WLH
    sta V_ACCH
    bpl bp_abs              ; cull |lateral high byte| > (d>>1) + (d>>3) + 5 (see header)
    eor #$ff
bp_abs:
    sta V_T
    lda V_D
    lsr
    sta V_T2
    lsr
    lsr
    clc
    adc V_T2
    adc #5
    cmp V_T
    bcc bp_rej
    jsr bv_project
    bcc bp_rej
    jmp bv_insert
bp_rej:
    rts

; Column span, clip, half height, colour. In: D = V_DH:V_DL, lateral = V_ACCH:V_ACCL,
; V_D. Out: carry set = visible; V_LL first column, V_RL last column, V_HALF,
; V_COLOR (all ranges as in the header).
bv_project:
    lda V_DH            ; normalise D into 8192..16383, the lateral alike
    cmp #64
    bcc bpj_up
    lsr V_DH            ; D >= 16384: one shift right
    ror V_DL
    lda V_ACCH
    cmp #$80
    ror
    sta V_ACCH
    ror V_ACCL
    ldx #$ff
    bne bpj_nd
bpj_up:
    ldx #0
bpj_nl:
    lda V_DH
    cmp #32
    bcs bpj_nd
    asl V_DL
    rol V_DH
    asl V_ACCL
    rol V_ACCH
    inx
    bne bpj_nl
bpj_nd:
    stx V_N
    lda V_G             ; M2.4g: turn the view by the heading fraction (G = 0: nothing to do)
    bne bpj_rot
    jmp bpj_rd
bpj_rot:
    lda V_DL            ; m = D >> 7 (64..127)
    asl
    lda V_DH
    rol
    sta V_M
    clc
    adc V_G
    tay                 ; m + G
    lda V_M
    sec
    sbc V_G
    tax                 ; m - G
    lda RQ_LO,y         ; TL = D * d = RQ[m + G] - RQ[m - G]
    sec
    sbc RQ_LO,x
    sta V_TLL
    lda RQ_HI,y
    sbc RQ_HI,x
    sta V_TLH
    lda V_ACCH          ; TD = L * d = RD[lh + G] - RD[lh - G], lh = high byte of L (signed),
    clc                 ; M2.5: clamped to -77..77 so that lh + G (G <= 50) fits a signed byte
    adc #77             ; (n = 4: a visible pillar can have lh up to 78)
    cmp #155
    lda V_ACCH          ; (keeps the carry of the cmp)
    bcc bpj_lh
    lda #77
    ldx V_ACCH
    bpl bpj_lh
    lda #256-77
bpj_lh:
    sta V_T
    clc
    adc V_G
    tay
    lda V_T
    sec
    sbc V_G
    tax
    lda V_DL            ; D = D + TD
    clc
    adc RD_LO,y
    sta V_DL
    lda V_DH
    adc RD_HI,y
    sta V_DH
    lda V_DL
    sec
    sbc RD_LO,x
    sta V_DL
    lda V_DH
    sbc RD_HI,x
    sta V_DH
    lda V_ACCL          ; L = L - TL
    sec
    sbc V_TLL
    sta V_ACCL
    lda V_ACCH
    sbc V_TLH
    sta V_ACCH
    lda V_DH            ; D back into 8192..16383: one shift either way
    cmp #64
    bcs bpj_rr
    cmp #32
    bcs bpj_rd
    lda V_N             ; below 8192: one shift left, n + 1. M2.5: from n = 4 that would be n = 5, depth
    cmp #4              ; below 32 units: no visible pillar (the player stays 78 units from a centre)
    bne bpj_sl
    clc
    rts
bpj_sl:
    asl V_DL
    rol V_DH
    asl V_ACCL
    rol V_ACCH
    inc V_N
    jmp bpj_rd
bpj_rr:
    lsr V_DH            ; 16384 and more: one shift right, n - 1
    ror V_DL
    lda V_ACCH
    cmp #$80
    ror
    sta V_ACCH
    ror V_ACCL
    dec V_N
bpj_rd:
    lda V_DL            ; index = (D high byte and 31) * 8 + D low byte >> 5
    lsr
    lsr
    lsr
    lsr
    lsr
    sta V_T
    lda V_DH
    and #31
    asl
    asl
    asl
    ora V_T
    tay
    sty V_IDX
    lda RCP_LO,y
    sta V_RCL
    lda RCP_HI,y
    sta V_RCH
    lda V_ACCH          ; |lateral|
    sta V_SGN
    bpl bpj_ap
    sec
    lda #0
    sbc V_ACCL
    sta V_ACCL
    lda #0
    sbc V_ACCH
    sta V_ACCH
bpj_ap:
    lda V_ACCH          ; c8 = LH*RH + ((LH*RL + LL*RH + 128) >> 8)
    sta MUL_A
    lda V_RCL
    sta MUL_B
    jsr mul_u8
    lda MUL_LO
    clc
    adc #128
    sta V_BL
    lda MUL_HI
    adc #0
    sta V_BH
    lda V_ACCL
    sta MUL_A
    lda V_RCH
    sta MUL_B
    jsr mul_u8
    lda V_BL
    clc
    adc MUL_LO
    lda V_BH
    adc MUL_HI
    sta V_BH
    lda V_ACCH
    sta MUL_A
    lda V_RCH
    sta MUL_B
    jsr mul_u8
    lda MUL_LO
    clc
    adc V_BH
    sta V_C8L
    lda MUL_HI
    adc #0
    sta V_C8H
    lda V_SGN
    bpl bpj_cp
    sec
    lda #0
    sbc V_C8L
    sta V_C8L
    lda #0
    sbc V_C8H
    sta V_C8H
bpj_cp:
    clc                 ; 644 + c8
    lda V_C8L
    adc #<644
    sta V_C8L
    lda V_C8H
    adc #>644
    sta V_C8H
    lda V_N             ; hw = 5 * R >> (9 - n) from the table made by rcp_init:
    asl                 ; low-byte page = $48 + 2n, high-byte page the next one
    clc
    adc #$48
    cmp #$50            ; M2.5: n = 4 (page $50 = the sin table): pages $fc / $fd
    bcc bpj_hp
    lda #>HW4_LO
bpj_hp:
    sta V_HLP+1
    clc
    adc #1
    sta V_HHP+1
    ldy V_IDX
    lda (V_HLP),y
    sta V_QL
    lda (V_HHP),y
    sta V_QH
    lda V_QL            ; half = (hw + 1) >> 1, at most 72 rows
    clc
    adc #1
    sta V_T
    lda V_QH
    adc #0
    lsr
    ror V_T
    cmp #1
    bcs bpj_hcap
    lda V_T
    cmp #73
    bcc bpj_hok
bpj_hcap:
    lda #72
bpj_hok:
    sta V_HALF
    lda V_C8L           ; left = (644 + c8 - hw) >> 3
    sec
    sbc V_QL
    sta V_LL
    lda V_C8H
    sbc V_QH
    sta V_LH
    ldy #3
bpj_ls:
    lda V_LH
    cmp #$80
    ror V_LH
    ror V_LL
    dey
    bne bpj_ls
    lda V_C8L           ; right = ((644 + c8 + hw) >> 3) - 1
    clc
    adc V_QL
    sta V_RL
    lda V_C8H
    adc V_QH
    sta V_RH
    ldy #3
bpj_rs:
    lda V_RH
    cmp #$80
    ror V_RH
    ror V_RL
    dey
    bne bpj_rs
    lda V_RL
    sec
    sbc #1
    sta V_RL
    lda V_RH
    sbc #0
    sta V_RH
    bmi bpj_gone        ; right < 0: off the left edge
    lda V_LH
    bmi bpj_lneg
    bne bpj_gone        ; left >= 256
    lda V_LL
    cmp #160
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
    cmp #160
    bcc bpj_rok
bpj_rclip:
    lda #159
    sta V_RL            ; clip the right edge
bpj_rok:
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
    lda DL_L+1,x
    sta DL_L,x
    lda DL_R+1,x
    sta DL_R,x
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
    lda DL_L-1,x
    sta DL_L,x
    lda DL_R-1,x
    sta DL_R,x
    lda DL_HALF-1,x
    sta DL_HALF,x
    lda DL_COLOR-1,x
    sta DL_COLOR,x
    dex
    jmp bi_find
bi_place:
    lda V_LL
    sta DL_L,x
    lda V_RL
    sta DL_R,x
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
; points the tables; bv_cx/bv_cz start at 0 (start cell is 128) so the first
; pass scans. bv_tv = 1: the survivors (SV_*) are valid for this heading and cell.
bv_cx:
    .byte 0
bv_cz:
    .byte 0
bv_lpxl:
    .byte 0
bv_lpzl:
    .byte 0
bv_lpxf:
    .byte 0
bv_lpzf:
    .byte 0
bv_lhf:
    .byte 0                 ; HEAD_F of the last build (M2.4g)
bv_lhd:
    .byte $ff               ; heading of the last build (M2.4h; bv_head is the base heading)
bv_ran:
    .byte 0
bv_tv:
    .byte 0
pl_count:
    .byte 0
; M2.7 view radius state (build_view / bv_rad): the speed (turbo_on) the window was built for ($ff = none
; yet, so the first pass sets it), the radius, the number of rows 2 * radius + 1, and the offset of this
; radius in the row tables (0 for radius 4, 9 for radius 7). Row tables, index win_off + k for the k-th
; row of the window (radius 4: 9 rows at RZ = 3..11, radius 7: 15 rows at RZ = 0..14): rw_w = the largest
; |a| of the window in that row (radius 4 the full square, radius 7 the circle a*a + b*b < 64,
; tools/view_ref.py WIN_W), rw_rx0 = 7 - w, rw_w1 = w + 1, rw_rb = 15 * RZ.
bv_lturbo:
    .byte $ff
view_r:
    .byte VIEW_RADIUS
view_n:
    .byte 2*VIEW_RADIUS+1
win_off:
    .byte 0
rw_w:
    .byte 4, 4, 4, 4, 4, 4, 4, 4, 4, 3, 5, 6, 6, 7, 7, 7, 7, 7, 7, 7, 6, 6, 5, 3
rw_rx0:
    .byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 4, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 4
rw_w1:
    .byte 5, 5, 5, 5, 5, 5, 5, 5, 5, 4, 6, 7, 7, 8, 8, 8, 8, 8, 8, 8, 7, 7, 6, 4
rw_rb:
    .byte 45, 60, 75, 90, 105, 120, 135, 150, 165, 0, 15, 30, 45, 60, 75, 90, 105, 120, 135, 150, 165, 180, 195, 210

    .include "src/cullarc.inc"
