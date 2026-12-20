; Glowing balls to collect: blue: a shield, violet: 1000 points, green: rapid fire. One at a time, in place PRIZE of the
; objects. They share colour 10, which is changed when one comes; nothing else in the landscapes uses it.
; The code lies in the pages of the sky's patterns: a pattern takes 160 bytes, so 96 are free behind each.

PRIZE   = 9             ; place among the objects
PZ_SHIELD = 0           ; what it is
PZ_POINTS = 1
PZ_RAPID = 2
R_PRIZE = 90            ; that near the player has it
RAPIDT  = 125           ; 4 ticks each: 10 seconds
PZ_LIFE = 200           ; ... 16 seconds, then it is gone
PZ_FIRST = 60           ; ... until the first one of a wave
PZ_NEXT = 100           ; ... after one is gone
PZ_COLOUR = 10
PRIZEIMG = GATEIMG + 512 ; where the gate's second image is later
HINTAT  = 80 + 26       ; the text at the lower right
HINTLEN = 14

chunk   .macro
        .cerror * > SKYP + 256 * (\1) + 160, "a prize's routine is too long"
        * = SKYP + 256 * (\1) + 160
        .endm

        #chunk 0
; every tick, not in the space between two waves
prizes  ldx #PRIZE + 3          ; the shots that only rapid fire has
-       stx si
        lda OKIND,x
        beq +
        jsr shot
+       ldx si
        dex
        cpx #PRIZE
        bne -
        lda gstate
        cmp #G_GATE
        bcs pz_none
        lda tick
        and #3
        bne pz_here
        lda rapid
        beq +
        dec rapid
+       lda OKIND + PRIZE
        bne pz_old
        lda gstate
        bne pz_x
        dec prizet
        bne pz_x
        jmp newprize
pz_old  dec OTMR + PRIZE
        bne pz_here
pz_none lda #0
        sta OKIND + PRIZE
pz_x    rts
pz_here lda OKIND + PRIZE
        beq pz_x
        jmp gotprize

        #chunk 1
newprize jsr random
        and #3
        cmp #3
        bcc +
        lda #PZ_POINTS
+       cmp #PZ_SHIELD          ; no shield for one who has them all
        bne +
        ldx shields
        cpx #MAXSHIELD
        bcc +
        lda #PZ_POINTS
+       sta ptype
        ldx #PRIZE
        lda #K_PRIZE
        sta OKIND,x
        lda #0
        sta OAGE,x
        lda #PZ_LIFE
        sta OTMR,x
        lda #PZ_NEXT
        sta prizet
        jmp putgate             ; where a gate would be, too

; a wave begins; Z and A as before do not matter
pz_wave lda #PZ_FIRST
        sta prizet
        lda #0
        sta rapid
        sta hintt
        jmp prizepic

        #chunk 2
; the ball: does he have it?
gotprize lda pcolour             ; (another landscape has reset the colour)
        cmp ptype
        beq +
        jsr setprize
+       ldx #PRIZE
        stx si
        jsr tome
        lda #R_PRIZE
        sta rad
        jsr within
        bcc pr_x
        lda #0
        sta OKIND + PRIZE
        ldy #S_PRIZE
        jsr sfx
        lda #100
        sta hintt
        ldx ptype
        lda hintof,x
        sta hint
        dex
        bmi pr_shield
        bne pr_rapid
        lda #$10                ; 1000
        jmp points
pr_rapid lda #RAPIDT
        sta rapid
pr_x    rts
pr_shield lda shields
        cmp #MAXSHIELD
        bcs pr_x
        inc shields
        inc dirty
        rts

        #chunk 3
; colour 10 for this kind of ball
setprize ldy ptype
        sty pcolour
        lda haspal
        beq se_old
        lda #PZ_COLOUR          ; the radar's sprite
        sta $d02d
        tya
        asl
        adc ptype
        sta pz_i
        ldx #$31
        ldy #0
        jsr sp_wait
        bcs se_x
        lda #4
        sta UCIID
        lda #$53                ; SET_PALETTE_COLOR: number, red, green, blue
        sta UCIID
        lda #PZ_COLOUR
        sta UCIID
        ldy pz_i
        ldx #3
-       lda pz_rgb,y
        sta UCIID
        iny
        dex
        bne -
        jmp sp_send
se_old  jmp oldprize
se_x    rts

        #chunk 4
; ... in the normal colours: in every line table
oldprize lda pz_old_c,y
        sta $d02d
        ldy #>TABLES
        sty pz_t1 + 2
        sty pz_t2 + 2
        ldx #KINDS * 2
pz_t1   sta TABLES + 112 + PZ_COLOUR
pz_t2   sta TABLES + 128 + 112 + PZ_COLOUR
        inc pz_t1 + 2
        inc pz_t2 + 2
        dex
        bne pz_t1
        rts
pz_old_c .byte 6, 4, 13         ; OLDPRIZES, PRIZES in gen_scene.py
pz_rgb  .byte $30, $50, $ff, $e8, $50, $f0, $28, $e0, $58
hintof  .byte 2 * HINTLEN, 3 * HINTLEN, 4 * HINTLEN
pz_i    .byte 0
rapid   .byte 0                 ; 4 ticks each: rapid fire left
prizet  .byte 0                 ; 4 ticks each: until the next ball
ptype   .byte 0
pcolour .byte $ff               ; the kind colour 10 is made for
hint    .byte 0                 ; a text, for hintt ticks
hintt   .byte 0

        #chunk 5
; X = a free place for a shot of the player, carry clear; rept = ticks until the next one
freeshot ldx #2
-       lda OKIND,x
        beq fr_ok
        dex
        bpl -
        lda rapid               ; three more while he has rapid fire
        beq fr_no
        ldx #PRIZE + 3
-       lda OKIND,x
        beq fr_ok
        dex
        cpx #PRIZE
        bne -
fr_no   sec
        rts
fr_ok   lda #12
        ldy rapid
        beq +
        lda #6
+       sta rept
        clc
        rts
; carry clear: shot X is the player's
hisshot cpx #PRIZE + 1
        bcs +
        cpx #3
        rts
+       clc
        rts

        #chunk 6
; the text at the lower right: what he has just got, a drone's warning, rapid fire
hints   ldx #0
        lda rapid
        beq +
        cmp #25                 ; it blinks in the last 2 seconds
        bcs hi_fast
        lda tick
        and #8
        bne +
hi_fast ldx #4 * HINTLEN
+       lda OKIND + 8
        cmp #K_DRONE
        bne +
        lda tick
        and #16
        bne +
        ldx #HINTLEN
+       lda hintt
        beq +
        dec hintt
        ldx hint
+       lda #9                  ; red: the warning
        cpx #HINTLEN
        beq +
        lda #3
+       jsr hu_col
        sta hi_c + 1
        ldy #0
-       lda hinttext,x
        sta HUD + HINTAT,y
hi_c    lda #0
        sta HCOL + HINTAT,y
        inx
        iny
        cpy #HINTLEN
        bne -
        rts

        #chunk 7
        .enc "chars"
hinttext .text "              "
        .text "WARNING  DRONE"
        .text "EXTRA SHIELD  "
        .text "1000 POINTS   "
        .text "RAPID FIRE    "
        .enc "none"
        .cerror * - hinttext != 5 * HINTLEN, "another size"

        #chunk 8
; the ball's image, in place of the gate's second one; every byte a run: bits 0-5 pixels - 1, bits 6, 7 colour
prizepic lda #<PRIZEIMG
        sta cdz
        lda #>PRIZEIMG
        sta cdz + 1
        ldx #0
pq_run  lda prizerun,x
        stx pq_x + 1
        pha
        asl
        rol
        rol
        and #3
        tay
        pla
        and #63
        tax
        lda pq_col,y
        ldy #0
pq_put  sta (cdz),y
        inc cdz
        bne +
        inc cdz + 1
+       dex
        bpl pq_put
pq_x    ldx #0
        inx
        cpx #PRIZERUN_N
        bne pq_run
        rts
pq_col  .byte 0, C_BLACK, 112 + PZ_COLOUR, C_WHITE

        #chunk 9
; the gate's second image: the first with yellow and white exchanged
gate2img ldx #0
-       lda GATEIMG,x
        jsr gi_col
        sta GATEIMG + 512,x
        lda GATEIMG + 256,x
        jsr gi_col
        sta GATEIMG + 768,x
        inx
        bne -
        rts
gi_col  cmp #C_YELLOW
        beq +
        cmp #C_WHITE
        bne ++
+       eor #C_YELLOW ^ C_WHITE
+       rts

        #chunk 10
prizerun .binary "scene_prize.bin"
PRIZERUN_N = * - prizerun
        #chunk 11
