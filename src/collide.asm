; Collision with pillars (M1.4). Reference: tools/collide_ref.py (same maths).
;
; Model: the player is a circle of radius PLAYER_R, a pillar a circle of radius
; PILLAR_R = 40 (the view draws pillars 80 units wide), centre at
; cell * 256 + PA_PX / PA_PZ. They overlap when the centre distance is below
; COLL_R = PLAYER_R + PILLAR_R. PLAYER_R = 40 (COLL_R = 80) since M2.5; it was
; 56 (COLL_R = 96) while the view dropped every pillar whose centre depth was
; below NEAR_D = 5 steps (80 units), so the contact distance had to stay above
; that. Since M2.5 the view keeps a pillar down to a depth of NEAR_D = 2 steps (32
; units, src/project.asm) and the smallest depth at which any part of a pillar
; is still on screen is about 41 units at the distance the collision leaves
; (smallest 78.7, tools/collide_ref.py walks), so the radius is free; 40 lets
; the player pass the narrowest gaps (198 units between two centres) with 38
; units to spare (6 before) and go up to a pillar that fills 140 of 160 pixels.
;
; Response (called by update_player after each movement step): push the player
; out along the line pillar centre -> player, to the contact distance. That
; slides along the pillar for oblique approaches and stops head-on, with no
; special case for corners. Only the integer position is used (the fraction
; byte is kept), like the view.
;   1. Candidate pillars: the player's own cell and the neighbours whose
;      pillar can reach COLL_R (on an axis: the -1 cell when the in-cell
;      position is below COLL_R-64, the +1 cell when it is at least
;      320-COLL_R; pillar centres are 64..191 inside their cell).
;   2. For each pillar: dx, dz = player - pillar centre (16 bit, must fit a
;      signed byte, |dx|, |dz| < COLL_R), d2 = dx*dx + dz*dz from the
;      quarter-square tables (f(2n) = n*n), overlap when d2 < COLL_R2.
;   3. d = floor(sqrt(d2)) by 7 trial bits (compare with f(2t)); e = COLL_R-d.
;      Unit direction u = dx * coll_recip[d] >> 6 (64 = 1.0, recip = 4096/d),
;      push = u * e / 64 rounded away from zero, added to the integer position.
;   4. One push can leave a position just inside (after one push the distance
;      is above 79.5 for every case, see "selftest" in collide_ref.py), so the
;      scan repeats (COLL_PASSES = 4) until a pass finds no overlap. If the
;      last pass still pushed, or d < COLL_MIN_D (a push of 6.5 units per tick
;      cannot get there from a free position; only two pillars squeezing the
;      player can), the player goes back to the position before the move.
;      So it never ends a tick inside a pillar, and per-tick checks suffice
;      (the step is at most 6.45 units, far below COLL_R).
; Feedback: COLL_FLASH is set to FLASH_TICKS on contact and counted down once
; per logic tick; read_input shows the border red while it is non-zero.
;
; Zero page ($28-$46, free): C_* scratch, OLD_PX_F (6 bytes, the position
; before the move, saved by update_player), COLL_FLASH.

PLAYER_R = 40
PILLAR_R = 40
COLL_R = PLAYER_R + PILLAR_R
COLL_R2 = COLL_R * COLL_R
COLL_PASSES = 4
COLL_MIN_D = 32
FLASH_TICKS = 6

C_DX = $28
C_DZ = $29
C_D2L = $2a
C_D2H = $2b
C_D = $2c
C_E = $2d
C_IX = $2e
C_IZ = $2f
C_BX = $30
C_BZ = $31
C_HIT = $32
C_PASS = $33
C_T = $34
C_BIT = $35
C_UX = $36
C_UZ = $37
C_OKX = $38             ; 3 bytes: neighbour cell -1, 0, +1 on X may hold a touching pillar
C_OKZ = $3b             ; same for Z
OLD_PX_F = $40          ; 6 bytes, same layout as PX_F..PZ_H
COLL_FLASH = $46

collide:
    lda #0
    sta C_PASS
cl_pass:
    lda #0
    sta C_HIT
    sta C_OKX
    sta C_OKX+2
    sta C_OKZ
    sta C_OKZ+2
    lda PX_H
    sta C_BX
    lda PZ_H
    sta C_BZ
    lda #1
    sta C_OKX+1
    sta C_OKZ+1
    lda PX_L
    cmp #COLL_R-64
    bcs cl_x1
    lda #1
    sta C_OKX
cl_x1:
    lda PX_L
    cmp #320-COLL_R
    bcc cl_z0
    lda #1
    sta C_OKX+2
cl_z0:
    lda PZ_L
    cmp #COLL_R-64
    bcs cl_z1
    lda #1
    sta C_OKZ
cl_z1:
    lda PZ_L
    cmp #320-COLL_R
    bcc cl_scan
    lda #1
    sta C_OKZ+2
cl_scan:
    lda #0
    sta C_IZ
cl_zloop:
    ldx C_IZ
    lda C_OKZ,x
    beq cl_znext
    lda #0
    sta C_IX
cl_xloop:
    ldx C_IX
    lda C_OKX,x
    beq cl_xnext
    jsr cl_one
    bcs cl_revert
cl_xnext:
    inc C_IX
    lda C_IX
    cmp #3
    bne cl_xloop
cl_znext:
    inc C_IZ
    lda C_IZ
    cmp #3
    bne cl_zloop
    lda C_HIT
    beq cl_done
    inc C_PASS
    lda C_PASS
    cmp #COLL_PASSES
    beq cl_revert
    jmp cl_pass
cl_revert:
    ldx #5
cr_loop:
    lda OLD_PX_F,x
    sta PX_F,x
    dex
    bpl cr_loop
    lda #FLASH_TICKS
    sta COLL_FLASH
cl_done:
    rts

; Tests one candidate pillar (cell offsets C_IX, C_IZ from the pass's base
; cell, index 1 = same cell) and pushes the player out of it. Out: carry
; set = give up (revert), clear = ok (C_HIT set when a push was made).
cl_one:
    lda C_BX
    clc
    adc C_IX
    tax
    dex
    stx PA_CX
    lda C_BZ
    clc
    adc C_IZ
    tax
    dex
    stx PA_CZ
    jsr pillar_at
    bcs co_have
    clc
    rts
co_have:
    lda PX_L
    sec
    sbc PA_PX
    sta C_DX
    tax
    lda PX_H
    sbc PA_CX
    jsr cl_fit
    bcs co_miss
    lda PZ_L
    sec
    sbc PA_PZ
    sta C_DZ
    tax
    lda PZ_H
    sbc PA_CZ
    jsr cl_fit
    bcs co_miss
    lda C_DX
    jsr cl_abs
    cmp #COLL_R
    bcs co_miss
    asl
    tay
    lda SQ_LO,y
    sta C_D2L
    lda SQ_HI,y
    sta C_D2H
    lda C_DZ
    jsr cl_abs
    cmp #COLL_R
    bcs co_miss
    asl
    tay
    lda C_D2L
    clc
    adc SQ_LO,y
    sta C_D2L
    lda C_D2H
    adc SQ_HI,y
    sta C_D2H
    lda C_D2L
    cmp #<COLL_R2
    lda C_D2H
    sbc #>COLL_R2
    bcc co_hit
co_miss:
    clc
    rts
co_hit:
    lda #0
    sta C_D
    lda #64
    sta C_BIT
co_sq:
    lda C_D
    ora C_BIT
    sta C_T
    asl
    tay
    lda C_D2L
    sec
    sbc SQ_LO,y
    lda C_D2H
    sbc SQ_HI,y
    bcc co_sqno
    lda C_T
    sta C_D
co_sqno:
    lsr C_BIT
    bne co_sq
    lda C_D
    cmp #COLL_MIN_D
    bcs co_far
    sec
    rts
co_far:
    lda #COLL_R
    sec
    sbc C_D
    sta C_E
    ldx C_D
    lda coll_recip,x
    sta MUL_B
    lda C_DX
    sta MUL_A
    jsr mul_s8
    jsr cl_shift6
    sta C_UX
    lda C_DZ
    sta MUL_A
    jsr mul_s8
    jsr cl_shift6
    sta C_UZ
    lda C_UX
    jsr cl_push
    ldx #0
    jsr cl_add
    lda C_UZ
    jsr cl_push
    ldx #3
    jsr cl_add
    lda #1
    sta C_HIT
    lda #FLASH_TICKS
    sta COLL_FLASH
    clc
    rts

; A = high byte, X = low byte of a 16 bit signed value. Carry clear = the
; value fits a signed byte (low byte then holds it).
cl_fit:
    cmp #0
    bne cf_high
    cpx #$80            ; high 0: low must be below $80 (carry set = reject)
    rts
cf_high:
    cmp #$ff
    bne cf_bad
    cpx #$80            ; high $ff: low must be $80 or more
    bcs cf_ok
cf_bad:
    sec
    rts
cf_ok:
    clc
    rts

; A = |A| (signed byte; -128 gives $80)
cl_abs:
    bpl ca_ret
    eor #$ff
    clc
    adc #1
ca_ret:
    rts

; A = (MUL_HI:MUL_LO) >> 6, arithmetic (the value fits 14 bits + sign)
cl_shift6:
    asl MUL_LO
    rol MUL_HI
    asl MUL_LO
    rol MUL_HI
    lda MUL_HI
    rts

; A = unit direction component (64 = 1.0) -> A = component * C_E / 64,
; rounded away from zero (positive: up, negative: floor).
cl_push:
    sta MUL_A
    lda C_E
    sta MUL_B
    jsr mul_s8
    lda MUL_HI
    bmi cp_shift
    lda MUL_LO
    clc
    adc #63
    sta MUL_LO
    bcc cp_shift
    inc MUL_HI
cp_shift:
    jmp cl_shift6

; Adds the signed byte in A to the integer position of an axis: X = 0 for X,
; 3 for Z (PX_L,x / PX_H,x).
cl_add:
    ldy #0
    cmp #0
    bpl ad_pos
    ldy #$ff
ad_pos:
    clc
    adc PX_L,x
    sta PX_L,x
    tya
    adc PX_H,x
    sta PX_H,x
    rts
