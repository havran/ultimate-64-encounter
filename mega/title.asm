; The title over the turning landscape, the table of the best scores, entering a name.
; Reference for the picture: put_objects in gen_scene.py. The table is in memory only: it is lost when the program
; is loaded again.

BESTS   = 5
TITLETOP = 4            ; line of the small text above the big letters
LOGOY   = 22            ; the big letters: 7 rows of 4 lines, 62 squares of 2 pixels, and their shadow
LOGOX   = 18
NAMELEN = 3

        .enc "chars"
titext  .text " BEST SCORES                            "
        .text "                WAVE                    "
        .text "                WAVE     JOYSTICK PORT 2"
        .text "                WAVE     SPACE  PAUSE   "
        .text "                WAVE     F1     LOOK    "
        .text "                WAVE                    "
        .cerror * - titext != 240, "another size"
ti_fire .text "FIRE TO START"
TI_LEN  = * - ti_fire
bname   .text "U64SIDVICCIAC64"
        .enc "none"
bs1     .byte $50, $40, $30, $20, $10   ; hundreds, BCD
bs2     .byte 0, 0, 0, 0, 0
bwave   .byte 5, 4, 3, 2, 1
rowlo   .for r = 1, r <= BESTS, r += 1
        .byte <(HUD + 40 * r)
        .next
rowhi   .for r = 1, r <= BESTS, r += 1
        .byte >(HUD + 40 * r)
        .next
name    .fill NAMELEN, 10               ; the name being entered, kept for the next time
npos    .byte 0
myrank  .byte $ff                       ; the player's place in the table, $ff none

; ------------------------------------------------------------ the big letters, drawn before the objects
logo    lda #0
        sta ob_c
lo_row  lda ob_c
        clc
        adc #LOGOY
        tax
        lda MINE,x
        bne +
        jsr claim
        bcs lo_next
+       lda PATNO,x
        sta dst + 1
        lda #0
        sta dst
        lda ob_c                ; the shadow first, like the one of the messages
        sec
        sbc #2
        bcc +
        lsr
        lsr
        tay
        lda #C_BLACK
        ldx #LOGOX + 1
        jsr lo_line
+       lda ob_c
        cmp #28
        bcs lo_next
        lsr
        lsr
        tay
        lda LOGOCOL,y
        ldx #LOGOX
        jsr lo_line
lo_next inc ob_c
        lda ob_c
        cmp #30
        bne lo_row
        rts

; row Y of the letters from pixel X, colour A
lo_line sta ob_i
        stx ob_e
        tya
        asl
        asl
        asl
        tax
        clc
        adc #8
        sta ob_st
        ldy ob_e
lo_byte lda LOGOS,x
        sta ob_h
        lda #8
        sta ob_w
lo_bit  asl ob_h
        bcc +
        lda ob_i
        sta (dst),y
        iny
        sta (dst),y
        iny
        bcs lo_n
+       iny
        iny
lo_n    dec ob_w
        bne lo_bit
        inx
        cpx ob_st
        bne lo_byte
        rts
LOGOS   .binary "scene_logo.bin"        ; 7 * 8 bytes, then the rows' colours
LOGOCOL = LOGOS + 56

; ------------------------------------------------------------ the title
totitle jsr clearobj
        sta flash
        sta stopped
        lda mood
        cmp #SPACE
        bne +
        lda #0
        sta mood
        jsr newmood
+
        lda #1                  ; (its saucer is a slow one)
        sta wave
        jsr world_init
        jsr hud_title
        lda #30
        sta gtimer
        lda #G_TITLE
        jmp setstate

title   lda HEAD_F              ; a full turn in 33 seconds, another look after half of it
        clc
        adc #40
        sta HEAD_F
        bcc ti_still
        inc heading
        lda heading
        and #$7f
        bne ti_still
        jsr nextmood
ti_still
        lda OKIND + 6           ; a saucer flies about
        bne +
        lda #K_SAUCER
        sta OKIND + 6
        ldx #6
        jsr random
        jsr arrive
+       ldx #TI_LEN - 1
-       lda tick                ; "fire to start" blinks
        and #32
        beq +
        lda #36
        bne ti_put
+       lda ti_fire,x
ti_put  sta HUD + 25,x
        dex
        bpl -
        lda gtimer              ; fire starts, after a moment
        beq +
        dec gtimer
        rts
+       jmp firenew

; fire, pressed now and not before: a new game
firenew lda joy
        and #16
        bne +
        lda oldfire
        beq +
        sta rept
        jmp newgame
+       rts

; ------------------------------------------------------------ after the end of a game
over    lda gtimer
        beq ov_title
        dec gtimer
        cmp #150
        bcc firenew             ; after that fire starts again, or the title comes
        bne ov_x
        jsr placing              ; two seconds: good enough for the table?
        cpx #BESTS
        bcc toname
ov_x    rts
ov_title jmp totitle

; X = the player's place, 0..4, or 5
placing ldx #0
-       lda bs1,x
        cmp score + 1
        lda bs2,x
        sbc score + 2
        bcc +
        inx
        cpx #BESTS
        bne -
+       rts

; the player's line goes into the table at place X
toname  stx myrank
        ldy #BESTS - 1
-       cpy myrank
        beq +
        lda bs1 - 1,y
        sta bs1,y
        lda bs2 - 1,y
        sta bs2,y
        lda bwave - 1,y
        sta bwave,y
        dey
        bpl -
+       lda score + 1
        sta bs1,y
        lda score + 2
        sta bs2,y
        lda wave
        sta bwave,y
        tya                     ; the names: 3 characters each
        sta aq
        asl
        adc aq
        adc #NAMELEN
        sta aq
        ldx #BESTS * NAMELEN - 1
-       cpx aq
        bcc +
        lda bname - NAMELEN,x
        sta bname,x
        dex
        bpl -
+       lda #0
        sta npos
        sta rept
        ldx #TI_LEN2 - 1        ; what to do, below the score
-       lda ti_name,x
        sta HUD + 5 * 40 + (40 - TI_LEN2) / 2,x
        lda #3
        jsr hu_col
        sta HCOL + 5 * 40 + (40 - TI_LEN2) / 2,x
        dex
        bpl -
        ldy #S_CLEAR
        jsr sfx
        lda #G_NAME
        jmp setstate
        .enc "chars"
ti_name .text "UP DOWN LETTER   FIRE NEXT"
TI_LEN2 = * - ti_name
        .enc "none"

; every tick while the name is entered
naming  jsr say                 ; (the letter blinks)
        lda joy
        and #16
        bne +
        lda oldfire
        bne na_next
+       lda joy
        and #15
        eor #15
        bne +
        sta rept
        rts
+       ldy rept
        beq +
        dec rept
        rts
+       ldy #9                  ; held: again every 10 ticks
        sty rept
        ldx npos
        lsr
        bcs na_up
        lsr
        bcs na_down
        lsr
        bcs na_left
        cpx #NAMELEN - 1        ; right
        bcs na_x
        inc npos
        bcc na_tick
na_left cpx #0
        beq na_x
        dec npos
na_tick ldy #S_BOUNCE
        jmp sfx
na_up   inc name,x
        lda name,x
        cmp #37
        bcc na_tick
        lda #0
        sta name,x
        beq na_tick
na_down dec name,x
        bpl na_tick
        lda #36
        sta name,x
        bne na_tick
na_next inc npos
        lda npos
        cmp #NAMELEN
        bcc na_tick
        lda myrank              ; done
        asl
        adc myrank
        tay
        ldx #0
-       lda name,x
        sta bname,y
        iny
        inx
        cpx #NAMELEN
        bne -
        ldy #S_WAVE
        jsr sfx
        jmp totitle
na_x    rts

; the name behind the message, from character Y
sy_name ldx #0
-       lda name,x
        cpx npos
        bne +
        lda tick
        and #16
        beq sn_on
        lda #36
        bne +
sn_on   lda name,x
+       sta TEXTBUF,y
        iny
        inx
        cpx #NAMELEN
        bne -
        jmp sy_x

; ------------------------------------------------------------ the text of the title
hud_title
        ldx #119
-       lda titext,x
        sta HUD,x
        lda titext + 120,x
        sta HUD + 120,x
        dex
        bpl -
        ldx #39
-       lda #1
        cpx #24
        bcs +
        lda #3
+       jsr hu_col
        sta HCOL,x
        lda ticol,x
        jsr hu_col
        .for r = 1, r <= BESTS, r += 1
        sta HCOL + 40 * r,x
        .next
        dex
        bpl -
        lda #0
        sta spon
        ldx #BESTS - 1
hr_row  stx si
        lda rowlo,x
        sta cdx
        lda rowhi,x
        sta cdx + 1
        txa
        clc
        adc #1
        ldy #1
        sta (cdx),y
        txa                     ; its name
        asl
        adc si
        tax
        ldy #4
-       lda bname,x
        sta (cdx),y
        inx
        iny
        cpy #4 + NAMELEN
        bne -
        ldx si
        iny
        lda bs2,x
        jsr hr_two
        lda bs1,x
        jsr hr_two
        lda #0
        jsr hr_two
        lda bwave,x             ; its wave
        ldx #$ff
        sec
-       inx
        sbc #10
        bcs -
        adc #10
        ldy #22
        sta (cdx),y
        dey
        txa
        sta (cdx),y
        ldx si
        dex
        bpl hr_row
        ldx myrank              ; the player's own line is red
        cpx #BESTS
        bcs +
        lda rowlo,x
        sta cdx
        lda rowhi,x
        adc #(HCOL - HUD) >> 8
        sta cdx + 1
        lda #9
        jsr hu_col
        ldy #22
-       sta (cdx),y
        dey
        bpl -
+       rts
hr_two  pha
        lsr
        lsr
        lsr
        lsr
        sta (cdx),y
        iny
        pla
        and #15
        sta (cdx),y
        iny
        rts
ticol   .fill 3, 14                     ; place
        .fill 5, 3                      ; name
        .fill 7, 1                      ; score
        .fill 9, 14                     ; wave
        .fill 16, 13
