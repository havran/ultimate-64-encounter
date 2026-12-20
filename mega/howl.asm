; The drone's howl, called every tick by sound.asm; here because there is room for it.

; The nearer, the higher, brighter and faster: pitch 14 + near / 4 (+ near / 2 in the last 1000 units), near = 160 - dist
howling lda hw_time
        bne +
        ldy hw_on
        beq hw_x
        sta hw_on
        lda #$40                ; the drone is gone
        sta $d412
hw_x    rts
+       dec hw_time
        lda hw_on
        bne +
        sta vc_time + 2
        lda #$d0                ; it swells for 3 seconds, all the way
        sta $d413
        lda #$f3
        sta $d414
        lda #$f4                ; voice 3 through the filter, much resonance
        sta $d417
        lda #$40
        sta $d412
        lda #$41
        sta $d412
        sta hw_on
+       lda #160
        sec
        sbc hw_dist
        bcs +
        lda #0
+       sta hw_near
        lsr
        lsr
        sta hw_pit
        adc #16                 ; 3 to 11 waves a second
        adc hw_ph
        sta hw_ph
        bpl +
        eor #$ff
+       sta hw_tri              ; 0..127..0
        lsr
        lsr
        lsr
        pha                     ; 0..15
        lsr
        lsr
        tax                     ; 0..3
        clc
        adc #2
        sta $d411               ; the pulse's width
        lda hw_tri
        asl
        asl
        asl
        sta $d40e
        lda hw_near
        sec
        sbc #96
        bcs +
        lda #0
+       lsr
        clc
        adc hw_pit
        adc #14
        sta hw_pit
        txa
        adc hw_pit
        sta $d40f
        pla
        adc #14
        sta hw_tri
        lda hw_near
        lsr
        adc hw_tri
        sta $d416               ; the filter opens
        rts
hw_time .byte 0                 ; ticks it still howls
hw_on   .byte 0
hw_dist .byte 0
hw_near .byte 0
hw_pit  .byte 0
hw_ph   .byte 0
hw_tri  .byte 0
