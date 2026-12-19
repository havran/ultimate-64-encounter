; World model: player position/heading, movement and the pillar field.
;
; Zero page (all below $f0, free with BASIC/KERNAL banked out; the math code
; owns $f0-$f4, text/screen pointers own $f7-$fe):
;   $e0 PX_F  X fraction     $e1 PX_L  X integer, low     $e2 PX_H  X integer, high
;   $e3 PZ_F  Z fraction     $e4 PZ_L  Z integer, low     $e5 PZ_H  Z integer, high
;   $e6 HEAD_F heading fraction (the integer part is the byte "heading" in main.asm)
;   $eb PA_CX  $ec PA_CZ  cell to test (inputs of pillar_at)
;   $ed PA_PX  $ee PA_PZ  pillar offset inside the cell (outputs of pillar_at)
;   $ef PA_T   scratch of pillar_at
;
; Units: a position is 16.8 fixed point (fraction byte, 16 bit integer). One
; pillar-grid cell is 256 units, so the cell index on an axis is the high byte
; of the integer part (PX_H, PZ_H) and the low byte (PX_L, PZ_L) is the
; position inside the cell. The world wraps at 65536 units = 256 cells on
; each axis, so the plain is endless.
; Heading is 8.8: 256 integer steps = one turn. Convention: heading 0 looks
; along +Z, heading 64 along +X (turning right = heading grows).
; dx = sin(heading) * speed, dz = cos(heading) * speed.

PX_F = $e0
PX_L = $e1
PX_H = $e2
PZ_F = $e3
PZ_L = $e4
PZ_H = $e5
HEAD_F = $e6
PA_CX = $eb
PA_CZ = $ec
PA_PX = $ed
PA_PZ = $ee
PA_T = $ef

; Movement constants, counted in 50 Hz logic ticks.
; TURN_RATE is 8.8: 187/256 = 0.730 heading steps a tick = 36.5 steps a
; second (estimate) -> one full turn (256 steps) in 7.0 s.
TURN_RATE = 187
; MOVE_SPEED: sin/cos table amplitude is 127, so the step is
; 127 * 13 / 256 = 6.45 units a tick at most (estimate) = 322 units/s
; = 1.26 cells/s straight along an axis. The product is in 1/256 units.
MOVE_SPEED = 13
; BACK_SPEED: reverse is slower, 127 * 8 / 256 = 3.97 units a tick
; = 0.78 cells/s (estimate).
BACK_SPEED = 8

; Start: the middle of cell (128,128), heading 0.
START_CELL = 128
START_POS = START_CELL * 256 + 128

; Pillar density (M2.1): only the cells with cx + cz even may hold a pillar
; (a checkerboard), so two pillars are never in edge-neighbouring cells; such a
; cell holds one when its hash byte is below PILLAR_DENSITY (the hash table is
; a permutation: exactly 104 of 256 values qualify). Whole world, computed
; with the same hash in Python: 1 pillar per 4.9 cells; nearest-neighbour
; distance median 349 units (262 before, with 73 and no checkerboard), minimum
; 198. The player needs a centre distance above 2 * COLL_R = 192 to pass
; between two pillars (src/collide.asm), so every gap is passable.
PILLAR_DENSITY = 104

; Self-test output (SELFTEST = 1): PX bytes at $b810, PZ bytes at $b910, one
; per cell of the 16x16 area HT_X0..+15 / HT_Z0..+15, index
; (cz - HT_Z0) * 16 + (cx - HT_X0), 0 = empty cell.
HASH_OUT = $b810
HASHZ_OUT = $b910
HT_X0 = 120
HT_Z0 = 120

world_init:
    lda #0
    sta PX_F
    sta PZ_F
    sta HEAD_F
    sta heading
    sta COLL_FLASH
    lda #<START_POS
    sta PX_L
    sta PZ_L
    lda #>START_POS
    sta PX_H
    sta PZ_H
    rts

; Once per logic tick, after read_input has set "joy" (active low).
update_player:
    lda COLL_FLASH      ; contact cue counts down in logic ticks (src/collide.asm)
    beq up_no_flash
    dec COLL_FLASH
up_no_flash:
    lda joy
    and #$04
    bne up_no_left
    lda HEAD_F
    sec
    sbc #TURN_RATE
    sta HEAD_F
    bcs up_no_left      ; no borrow
    dec heading
up_no_left:
    lda joy
    and #$08
    bne up_no_right
    lda HEAD_F
    clc
    adc #TURN_RATE
    sta HEAD_F
    bcc up_no_right
    inc heading
up_no_right:
    lda joy
    and #$01
    bne up_no_fwd
    lda #MOVE_SPEED
    jmp up_move
up_no_fwd:
    lda joy
    and #$02
    bne up_done
    lda #256-BACK_SPEED
up_move:
    sta up_speed
    ldx #5              ; position before the move, for collide's revert
up_save:
    lda PX_F,x
    sta OLD_PX_F,x
    dex
    bpl up_save
    jsr up_isin         ; M2.4g: the direction follows heading + fraction (view and walk agree)
    sta MUL_A
    lda up_speed
    sta MUL_B
    jsr mul_s8
    ldx #0
    jsr add_move        ; X += sin * speed
    jsr up_icos
    sta MUL_A
    lda up_speed
    sta MUL_B
    jsr mul_s8
    ldx #3
    jsr add_move        ; Z += cos * speed
    jmp collide         ; push out of pillars (src/collide.asm), returns to the caller
up_done:
    rts

; M2.4g: sine / cosine of heading + HEAD_F / 256, interpolated linearly between the table entries
; of the heading and the next one: A = s[h] + floor((s[h+1] - s[h]) * HEAD_F / 256) (the next
; entry wraps at 255 -> 0). Without it the walk would go along the integer heading while the view
; looks up to 1.4 degrees further (a pillar straight ahead would drift sideways). Clobbers X, Y,
; MUL_A, MUL_B, MUL_LO, MUL_HI.
up_isin:
    ldx heading
    ldy heading
    iny
    lda sin_table,x
    sta up_s0
    lda sin_table,y
    jmp up_ip
up_icos:
    ldx heading
    ldy heading
    iny
    lda cos_table,x
    sta up_s0
    lda cos_table,y
up_ip:
    sec
    sbc up_s0
    sta MUL_B           ; next - this, signed (-3..3)
    lda HEAD_F
    sta MUL_A
    jsr mul_us          ; MUL_HI = floor(diff * HEAD_F / 256)
    lda up_s0
    clc
    adc MUL_HI
    rts

up_speed:
    .byte 0
up_s0:
    .byte 0

; Adds the signed 16 bit product MUL_HI:MUL_LO (1/256 units) to the 24 bit
; position whose fraction byte is at PX_F + X (X = 0 for X, 3 for Z).
add_move:
    lda MUL_HI
    bmi am_neg
    lda #0
    beq am_ext
am_neg:
    lda #$ff
am_ext:
    sta MUL_TMP         ; sign extension byte
    clc
    lda MUL_LO
    adc PX_F,x
    sta PX_F,x
    lda MUL_HI
    adc PX_L,x
    sta PX_L,x
    lda MUL_TMP
    adc PX_H,x
    sta PX_H,x
    rts

; In: PA_CX, PA_CZ = cell. Out: carry set = the cell holds a pillar, and
; PA_PX, PA_PZ = its centre inside the cell (64..191 each, so a pillar of
; radius ~40 never reaches the cell edge). Clobbers A, X; keeps Y.
; Hash (H = hash_table, a permutation of 0..255):
;   b = H[(H[cx] + cz) & 255]    pillar if b < PILLAR_DENSITY
;   d = H[(b + cx) & 255]        PX = 64 + (d & $7f)
;   e = H[(d + cz) & 255]        PZ = 64 + (e & $7f)
; Only cells with cx + cz even can hold one (checkerboard, see
; PILLAR_DENSITY). The start cell and its 8 neighbours are forced empty.
pillar_at:
    lda PA_CX
    eor PA_CZ
    lsr                 ; bit 0 of cx + cz -> carry
    bcs pa_none         ; odd cell: never a pillar
    lda PA_CX
    sec
    sbc #START_CELL-1
    cmp #3
    bcs pa_go
    lda PA_CZ
    sec
    sbc #START_CELL-1
    cmp #3
    bcc pa_none
pa_go:
    ldx PA_CX
    lda hash_table,x
    clc
    adc PA_CZ
    tax
    lda hash_table,x
    cmp #PILLAR_DENSITY
    bcs pa_none
    clc
    adc PA_CX
    tax
    lda hash_table,x
    sta PA_T
    and #$7f
    clc
    adc #64
    sta PA_PX
    lda PA_T
    clc
    adc PA_CZ
    tax
    lda hash_table,x
    and #$7f
    clc
    adc #64
    sta PA_PZ
    sec
    rts
pa_none:
    clc
    rts

; One-shot hash test (SELFTEST): fills HASH_OUT / HASHZ_OUT.
run_hashtest:
    ldy #0
    lda #HT_Z0
    sta PA_CZ
ht_row:
    lda #HT_X0
    sta PA_CX
ht_cell:
    jsr pillar_at
    bcc ht_empty
    lda PA_PX
    sta HASH_OUT,y
    lda PA_PZ
    sta HASHZ_OUT,y
    jmp ht_next
ht_empty:
    lda #0
    sta HASH_OUT,y
    sta HASHZ_OUT,y
ht_next:
    iny
    inc PA_CX
    lda PA_CX
    cmp #HT_X0+16
    bne ht_cell
    inc PA_CZ
    lda PA_CZ
    cmp #HT_Z0+16
    bne ht_row
    rts
