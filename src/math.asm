; Math foundation: quarter-square multiplication and a self-test.
;
; Zero page used here (all free; main program uses $f7-$fe, the raster IRQ
; only touches A, so these are safe in the main loop):
;   $f0 MUL_A    multiplicand (signed 8 bit)
;   $f1 MUL_B    multiplier   (signed 8 bit)
;   $f2 MUL_LO   product, low byte
;   $f3 MUL_HI   product, high byte
;   $f4 MUL_TMP  scratch
;
; RAM tables (built at run time by mul_init):
;   $b400-$b5ff SQ_LO  low byte of f(n) = floor(n*n/4), n = 0..511
;   $b600-$b7ff SQ_HI  high byte of f(n)
;   Index n < 256 is SQ_x + n, index n >= 256 is SQ_x + $100 + (n - 256).
; Self-test results (if SELFTEST = 1): $b800-$b80f, 8 pairs x (lo, hi).

MUL_A = $f0
MUL_B = $f1
MUL_LO = $f2
MUL_HI = $f3
MUL_TMP = $f4

SQ_LO = $b400
SQ_HI = $b600
TEST_OUT = $b800

SELFTEST = 1

; Builds SQ_LO/SQ_HI. Uses f(n+1) = f(n) + ((n+1) >> 1). Clobbers A, X, Y
; and zero page $f0-$f4. Call once, before the first mul_s8.
mul_init:
    lda #0
    sta MUL_A           ; n, low byte
    sta MUL_B           ; n, high byte
    sta MUL_LO          ; f(n), low
    sta MUL_HI          ; f(n), high
mi_loop:
    ldy MUL_A
    lda MUL_B
    bne mi_page2
    lda MUL_LO
    sta SQ_LO,y
    lda MUL_HI
    sta SQ_HI,y
    jmp mi_step
mi_page2:
    lda MUL_LO
    sta SQ_LO+256,y
    lda MUL_HI
    sta SQ_HI+256,y
mi_step:
    lda MUL_A           ; t = (n + 1) >> 1  (n+1 is 9 bit, t fits a byte)
    clc
    adc #1
    sta MUL_TMP
    lda MUL_B
    adc #0
    lsr
    ror MUL_TMP
    lda MUL_LO
    clc
    adc MUL_TMP
    sta MUL_LO
    bcc mi_nocarry
    inc MUL_HI
mi_nocarry:
    inc MUL_A
    bne mi_nextn
    inc MUL_B
mi_nextn:
    lda MUL_B
    cmp #2
    bne mi_loop
    rts

; Unsigned 8 bit x unsigned 8 bit -> 16 bit (M2.4b, also the core of mul_s8).
; In: MUL_A, MUL_B. Out: MUL_HI:MUL_LO. MUL_A and MUL_B unchanged. Clobbers A, Y.
; Uses a*b = f(a+b) - f(|a-b|).
mul_u8:
    lda MUL_A
    clc
    adc MUL_B
    tay
    bcs mu_big
    lda SQ_LO,y
    sta MUL_LO
    lda SQ_HI,y
    sta MUL_HI
    jmp mu_diff
mu_big:
    lda SQ_LO+256,y
    sta MUL_LO
    lda SQ_HI+256,y
    sta MUL_HI
mu_diff:
    lda MUL_A
    sec
    sbc MUL_B
    bcs mu_abs
    eor #$ff
    adc #1              ; carry is clear here
mu_abs:
    tay
    lda MUL_LO
    sec
    sbc SQ_LO,y
    sta MUL_LO
    lda MUL_HI
    sbc SQ_HI,y
    sta MUL_HI
    rts

; Signed 8 bit x signed 8 bit -> signed 16 bit.
; In:  MUL_A, MUL_B = two's complement bytes, full range -128..127 is valid
;      (-128 * -128 = 16384 works).
; Out: MUL_HI:MUL_LO = product (two's complement). MUL_A and MUL_B unchanged.
; Clobbers A, Y, MUL_TMP. Uses a*b = f(a+b) - f(|a-b|) on the unsigned bytes,
; then corrects the high byte for negative operands:
; signed = unsigned - 256*(b if a<0) - 256*(a if b<0).
mul_s8:
    jsr mul_u8
    lda MUL_A           ; a < 0: high byte -= b
    bpl ms_bpos
    lda MUL_HI
    sec
    sbc MUL_B
    sta MUL_HI
ms_bpos:
    lda MUL_B           ; b < 0: high byte -= a
    bpl ms_done
    lda MUL_HI
    sec
    sbc MUL_A
    sta MUL_HI
ms_done:
    rts

; One-shot self-test: multiplies the pairs in st_pairs, stores lo, hi of each
; product at TEST_OUT + 2*i. Needs mul_init first. Clobbers A, X, Y.
run_selftest:
    ldx #0
st_loop:
    lda st_pairs,x
    sta MUL_A
    lda st_pairs+1,x
    sta MUL_B
    jsr mul_s8
    lda MUL_LO
    sta TEST_OUT,x
    lda MUL_HI
    sta TEST_OUT+1,x
    inx
    inx
    cpx #16
    bne st_loop
    rts

; pairs (a, b): 127*127, -128*127, -1*-1, 0*55, 100*-50, -77*-3,
; -128*-128, 1*-128
st_pairs:
    .byte $7f, $7f
    .byte $80, $7f
    .byte $ff, $ff
    .byte $00, $37
    .byte $64, $ce
    .byte $b3, $fd
    .byte $80, $80
    .byte $01, $80
