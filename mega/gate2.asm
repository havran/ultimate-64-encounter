; The rest of gate.asm, where there is room for it: its images.

; a random byte that has little to do with the one before; keeps X
wa_rnd  ldy #5
-       jsr random
        dey
        bne -
        rts

; the player's place from X on += vl, A (a step of 16.8 bits)
wa_go   sta ar
        ldy #0
        cmp #0
        bpl +
        dey
+       lda vl
        clc
        adc PX_F,x
        sta PX_F,x
        lda ar
        adc PX_L,x
        sta PX_L,x
        tya
        adc PX_H,x
        sta PX_H,x
        rts

; the next wave, in the middle of a cell without a pillar
landing jsr clearobj
        lda #128
        sta PX_L
        sta PZ_L
        lda PX_H
        eor PZ_H
        lsr
        bcs +
        inc PX_H
+       jmp nextwave

wa_clr  ldx #12                 ; the game is over: no arrival
        lda #36
-       sta HUD + 80 + 26,x
        dex
        bpl -
        rts

wa_text ldx #10
-       lda wa_in,x
        sta HUD + 80 + 26,x
        dex
        bpl -
        lda wtime
        ldx #36
        cmp #10
        bcc +
        sbc #10
        ldx #1
+       stx HUD + 80 + 37
        sta HUD + 80 + 38
        rts
        .enc "chars"
wa_in   .text "ARRIVAL IN "
        .enc "none"

; the spheres' image: every byte a run: bits 0-4 pixels - 1, bits 5-7 colour
unball  lda #<BALL
        sta cdx
        lda #>BALL
        sta cdx + 1
        lda #0
        sta cdz
        lda #BALLPG
        sta cdz + 1
ub_run  ldy #0
        lda (cdx),y
        inc cdx
        bne +
        inc cdx + 1
+       pha
        and #31
        tax
        pla
        lsr
        lsr
        lsr
        lsr
        lsr
        tay
        lda ub_col,y
        ldy #0
ub_put  sta (cdz),y
        inc cdz
        bne +
        inc cdz + 1
+       dex
        bpl ub_put
        lda cdz + 1
        cmp #BALLPG + 4
        bne ub_run
        rts
ub_col  .byte 0, 112 + 11, 112 + 12, 112 + 13, 112 + 14, 112 + 15, C_WHITE, 0
