; How the player moves, and how fast the enemies' shots are. Also in the corners behind the sky's patterns (prizes.asm).

TURNFAST = 6            ; ticks of turning, then twice as fast

        #chunk 11
; one tick: three steps of the normal game, each with its collisions
walk    jsr update_player
        jsr turning
        jsr update_player
        lda joy
        ora #$0c
        sta joy
        jmp update_player
; ... between two waves he only turns
flysteer lda joy
        ora #3
        sta joy
        jsr update_player
        jsr turning
        jmp update_player

; a second turn in this tick? Not at first, so that he can aim
turning lda joy
        and #$0c
        cmp #$0c
        beq tn_none
        lda held
        cmp #TURNFAST
        bcs tn_x
        inc held
        bne tn_slow
tn_none lda #0
        sta held
tn_slow lda joy
        ora #$0c
        sta joy
tn_x    rts
held    .byte 0

        #chunk 12
; A, vl = part of the step of shot X: the enemies' are 3/4 as fast up to wave 3, 5/4 from wave 7 on
faster  jsr hisshot
        bcc fa_x
        ldy wave
        cpy #4
        bcc fa_do
        cpy #7
        bcc fa_x
fa_do   sta ar                  ; a quarter of it: aq, sgx
        sta sgx
        lda vl
        sta aq
        .for b = 0, b < 2, b += 1
        lda sgx
        cmp #$80
        ror sgx
        ror aq
        .next
        cpy #7
        bcs fa_more
        lda vl
        sec
        sbc aq
        sta vl
        lda ar
        sbc sgx
fa_x    rts
fa_more lda vl
        clc
        adc aq
        sta vl
        lda ar
        adc sgx
        rts
        #chunk 13
