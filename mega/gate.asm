; Between two waves: a gate opens in the field, behind it lies a dark space without pillars. The player flies through
; it by himself and steers past the spheres that come towards him; then the next landscape follows.

SPACE   = 4             ; the mood of that space
WARPTIME = 12           ; seconds
WARPEND = 5             ; no new spheres in the last ones
R_GATE  = 80            ; that near the player is in the gate
R_BALL  = 52            ; a sphere hits the player
BALLPG  = $04           ; the spheres' image is unpacked to here, 4 pages that are patterns otherwise
wtime   = $5a           ; seconds left
whit    = $5e           ; not 0: the player was hit on the way

; the wave is over: a gate somewhere before the player
togate  ldx #6
        lda #K_GATE
        sta OKIND,x
        jsr putgate
        lda #120
        sta gtimer
        ldy #S_WAVE
        jsr sfx
        lda #G_GATE
        jmp setstate
putgate lda #10                 ; 1270 units away, in the middle of a cell that never has a pillar
        sta ar_len + 1
        jsr random
        and #31
        sec
        sbc #16
        clc
        adc heading
        jsr arrive
        lda #17
        sta ar_len + 1
        lda #128
        sta OXL,x
        sta OZL,x
        lda OXH,x
        eor OZH,x
        lsr
        bcs +
        inc OXH,x
+       rts

; the gate, object X: one tick
gate    lda tick                ; its two images in turn
        lsr
        lsr
        lsr
        and #1
        sta OAGE,x
        asl
        adc #>GATEIMG
        sta sz_img + K_GATE - 1
        lda gstate
        cmp #G_GATE
        bne ga_x
        lda gtimer              ; the message goes
        beq +
        dec gtimer
        bne +
        lda #G_PLAY
        jsr tell
+       ldx si
        jsr tome
        lda #R_GATE
        sta rad
        jsr within
        bcs towarp
        jsr angle
        lda dist
        cmp #FARAWAY
        bcs putgate             ; too far away: it opens somewhere else
ga_x    rts

towarp  jsr clearobj
        sta whit
        sta spon
        jsr unball
        lda #SPACE
        sta mood
        jsr newmood
        lda #WARPTIME
        sta wtime
        lda #50
        sta gtimer
        ldy #S_CLEAR
        jsr sfx
        lda #G_WARP
        jmp setstate

clearobj ldx #MSLOTS - 1
        lda #0
-       sta OKIND,x
        dex
        bpl -
        rts

; one tick in that space, also after the end of the game there
warp    lda gstate
        cmp #G_WARP
        beq +
        jsr wa_clr
        jmp wa_objs
+       lda joy                 ; he can only turn
        ora #3
        sta joy
        jsr update_player
        lda heading             ; 16 units a tick
        jsr between
        ldx #0
        jsr wa_go
        lda heading
        clc
        adc #64
        jsr between
        ldx #3
        jsr wa_go
        dec gtimer
        bne wa_objs
        lda #50
        sta gtimer
        lda wtime
        bne +
        jmp landing
+       dec wtime
        jsr wa_text
        lda wtime
        cmp #WARPTIME - 2
        bne +
        lda #G_PLAY             ; the message goes
        jsr tell
+       lda wtime
        cmp #2
        bne wa_objs
        lda whit
        bne +
        lda #$10                ; not hit at all: 1000 points
        jsr points
        lda #N_PERFECT
        bne wa_say
+       lda #N_THERE
wa_say  jsr tell

wa_objs lda spawnt
        beq +
        dec spawnt
+       ldx #MSLOTS - 1
wa_one  stx si
        lda OKIND,x
        beq wa_new
        cmp #K_BALL
        beq wa_fly
        jsr explode
        jmp wa_next
wa_fly  dec OTMR,x
        bne +
        lda #0
        sta OKIND,x
        beq wa_next
+       jsr onstep
        lda OAGE,x
        bne wa_next             ; it passes above or below him
        jsr tome
        lda #R_BALL
        sta rad
        jsr within
        bcc wa_next
        lda #K_BURST
        sta OKIND,x
        lda #0
        sta OAGE,x
        lda flash
        bne wa_next
        inc whit
        ldy #S_BANG
        jsr sfx
        jsr hurt
wa_next ldx si
        dex
        bpl wa_one
        rts

wa_new  lda gstate
        cmp #G_WARP
        bne wa_next
        lda wtime
        cmp #WARPEND
        bcc wa_next
        lda spawnt              ; one after the other, later waves faster
        bne wa_next
        jsr grade
        lsr
        eor #$ff
        sec
        adc #12
        sta spawnt
        jsr wa_rnd              ; half of them on the player's level (0), the others above (1), below it (2)
        and #3
        cmp #3
        bcc +
        lda #0
+       sta OAGE,x
        jsr wa_rnd              ; its direction: most of them near the middle
        and #31
        sta aq
        jsr wa_rnd
        and #31
        clc
        adc aq
        ldy OAGE,x
        bne +
        lsr                     ; those that can hit him nearer to his way
        sbc #15 - 1
        jmp wa_dir
+       sbc #31 - 1
wa_dir  clc
        adc heading
        jsr arrive
        jsr wa_rnd              ; it flies a little past him
        and #15
        sec
        sbc #8
        clc
        adc OHD,x
        sta OHD,x
        lda #K_BALL
        sta OKIND,x
        lda #125
        sta OTMR,x
        jsr grade
        clc
        adc #4
        jsr fly
        jmp wa_next
