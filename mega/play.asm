; The game: waves of saucers and homing drones, shots that bounce off pillars, shields, score, radar, sound.
; play runs 50 times a second on PAL and NTSC. Places are 16.8 like the player's, 256 units a cell; angles 0..255,
; 0 = along +Z, 64 = along +X.

gstate  = $47           ; what is going on:
G_PLAY  = 0
G_INTRO = 1             ; "WAVE n"
G_CLEAR = 2             ; the wave is over
G_GATE  = 3             ; the gate to the next one is open: gate.asm
G_WARP  = 4             ; ... and the way behind it
G_OVER  = 5
G_NAME  = 6             ; the name for the table: title.asm
G_TITLE = 7
N_PERFECT = 8           ; messages that belong to no state
N_THERE = 9
gtimer  = $48           ; ticks left of that
shields = $49
wave    = $4a           ; 1..99
foes    = $4b           ; saucers of this wave that still have to be shot
spawnt  = $4c           ; ticks until the next saucer comes
dronet  = $4d           ; 4 ticks each: until a drone comes
flash   = $4e           ; ticks the border still flashes; the player cannot be hit meanwhile
score   = $4f           ; 3: BCD, low first
dirty   = $52           ; not 0: numbers of the panel have changed
rnd     = $53           ; 2
si      = $55           ; object at work
rept    = $56           ; ticks until the next shot while fire is held
tick    = $57
rad     = $58
hitter  = $59           ; the shot that hit
pc_x    = $5b           ; a point on the radar
pc_y    = $5c
spon    = $5d           ; its sprites
spx     = $03a0         ; 16: their places
speed   = $5f
cdx     = $f5           ; 2: from one point to another
cdz     = $f7           ; 2
ang     = $f9           ; its angle
dist    = $fa           ; ... and length / 16, about, at most 255
vl      = $fb           ; 2
aq      = $fd
ar      = $fe
sgx     = $ff

MAXSHIELD = 5
R_SHOT  = 42            ; a shot touches a pillar
R_SAUCER = 74           ; a saucer keeps away that far
R_HIT   = 60            ; a shot hits a saucer
R_HITD  = 44            ; ... a drone
R_ME    = 46            ; a shot hits the player
R_RAM   = 88            ; a saucer, a drone touches the player
FARAWAY = 200           ; * 16 units: a saucer this far away comes back somewhere else

; ------------------------------------------------------------ one tick
play    jsr noises
        inc tick
        jsr random
        lda flash
        beq +
        dec flash
+       ldx #0                  ; the border flashes
        lda flash
        and #4
        beq +
        ldx #9
        lda haspal
        bne +
        ldx #2
+       stx $d020
        lda gstate
        cmp #G_OVER
        bcc pl_alive
        bne +
        jsr over
        jmp pl_world
+       cmp #G_TITLE
        beq +
        jsr naming
        jmp pl_world
+       jsr title
        jmp pl_world
pl_alive
        cmp #G_WARP
        beq pl_world
        jsr trigger
        jsr update_player       ; twice the normal game's speed: two steps, each with its collisions,
        lda joy                 ; but the turn only once
        ora #$0c
        sta joy
        jsr update_player
pl_world
        lda joy
        and #16
        sta oldfire
        lda mood
        cmp #SPACE
        bne +
        jsr warp
        jmp pl_num
+       ldx #0
pw_shot stx si
        lda OKIND,x
        beq +
        jsr shot
+       ldx si
        inx
        cpx #6
        bne pw_shot
pw_foe  stx si
        lda OKIND,x
        beq pw_next
        cmp #K_GATE
        beq pw_gate
        cmp #K_BURST
        bcs pw_bang
        cmp #K_DRONE
        beq pw_dron
        jsr saucer
        jmp pw_next
pw_bang jsr explode
        jmp pw_next
pw_gate jsr gate
        jmp pw_next
pw_dron jsr drone
pw_next ldx si
        inx
        cpx #SLOTS
        bne pw_foe
        jsr director
        lda gstate
        cmp #G_TITLE
        beq +
        lda mood                ; (he has just gone through the gate)
        cmp #SPACE
        beq +
        jsr radar
pl_num  lda dirty
        beq +
        jsr numbers
+       rts

; ------------------------------------------------------------ the course of the game
newgame jsr clearobj
        sta score
        sta score + 1
        sta score + 2
        sta flash
        sta stopped
        jsr world_init
        jsr hud_game
        lda bs1                 ; the score to beat
        sta best + 1
        lda bs2
        sta best + 2
        lda #$ff
        sta myrank
        lda #MAXSHIELD
        sta shields
        lda #1
        sta wave
newwave lda wave                ; a look for each wave
        sec
        sbc #1
        and #3
        sta mood
        jsr newmood
        lda wave                ; 3 saucers in the first one, at most 8
        clc
        adc #2
        cmp #9
        bcc +
        lda #8
+       sta foes
        lda #0
        sta spawnt
        lda #75
        sta dronet
        lda #1
        sta dirty
        lda #100
        sta gtimer
        ldy #S_WAVE
        jsr sfx
        lda #G_INTRO
setstate sta gstate
        sta note
        ldx #TEXTY              ; where its message is
        cmp #G_TITLE
        bne +
        ldx #TITLETOP
+       stx msgtop
        jmp say
tell    sta note                ; another message: A
; the message that belongs to the state
say     ldx #M_NONE - msgs
        lda stopped
        beq +
        ldx #M_PAUSE - msgs
        bne sy_put
+       ldy note
        ldx sy_msg,y
sy_put  ldy #0
-       lda msgs,x
        cmp #$ff
        beq +
        sta TEXTBUF,y
        inx
        iny
        bne -
+       lda stopped
        bne sy_x
        lda gstate
        cmp #G_NAME
        bne +
        jmp sy_name
+       cmp #G_INTRO
        bne sy_x
        lda wave                ; its number
        ldx #$ff
        sec
-       inx
        sbc #10
        bcs -
        adc #10
        cpx #0
        beq +
        pha
        txa
        sta TEXTBUF,y
        iny
        pla
+       sta TEXTBUF,y
        iny
sy_x    sty textlen
        rts

        .enc "chars"
        .cdef "09", 0
        .cdef "AZ", 10
        .cdef "  ", 36
msgs
M_NONE  .byte $ff
M_PAUSE .text "PAUSED", $ff
M_INTRO .text "WAVE ", $ff
M_CLEAR .text "WAVE CLEAR", $ff
M_OVER  .text "GAME OVER", $ff
M_GATE  .text "ENTER THE GATE", $ff
M_WARP  .text "FLY THROUGH", $ff
M_PERF  .text "PERFECT 1000", $ff
M_THERE .text "GOT THROUGH", $ff
M_NAME  .text "YOUR NAME  ", $ff
M_TITLE .text "ULTIMATE 64", $ff
        .enc "none"
sy_msg  .byte M_NONE - msgs, M_INTRO - msgs, M_CLEAR - msgs, M_GATE - msgs, M_WARP - msgs, M_OVER - msgs, M_NAME - msgs, M_TITLE - msgs
        .byte M_PERF - msgs, M_THERE - msgs
note    .byte 0

; what comes next: the end of a message, the next saucer or drone, the end of the wave
director
        lda gstate
        beq di_play
        cmp #G_GATE
        bcs di_x
        dec gtimer
        bne di_x
        cmp #G_INTRO
        bne +
        lda #G_PLAY
        jmp setstate
+       jmp togate
nextwave
        inc wave                ; the next one
        lda wave
        cmp #100
        bcc +
        dec wave
+       lda shields             ; ... with one shield more
        cmp #MAXSHIELD
        bcs +
        inc shields
+       jmp newwave
di_x    rts
di_play lda foes
        ora OKIND + 6
        ora OKIND + 7
        bne +
        ldx #5                  ; all gone: no shots, no drone
-       sta OKIND,x
        dex
        bpl -
        sta OKIND + 8
        lda #5                  ; 500 points
        jsr points
        lda #120
        sta gtimer
        ldy #S_CLEAR
        jsr sfx
        lda #G_CLEAR
        jmp setstate
+       lda spawnt
        beq +
        dec spawnt
        jmp di_dron
+       ldy #0                  ; saucers here
        .for s = 6, s < 8, s += 1
        lda OKIND + s
        cmp #K_SAUCER
        bne +
        iny
+
        .next
        cpy foes
        bcs di_dron
        ldx #6
        lda wave                ; two at a time from the second wave on
        cmp #2
        bcc +
        lda OKIND + 6
        beq di_new
        inx
+       lda OKIND,x
        bne di_dron
di_new  lda #K_SAUCER
        sta OKIND,x
        jsr random              ; some way off before the player, or later anywhere
        ldy wave
        cpy #3
        bcs +
        and #63
        sbc #31 - 1             ; (carry clear)
        clc
        adc heading
+       jsr arrive
        lda rnd
        and #1
        sta OMISC,x
        lda #45
        sta OTMR,x
        lda #50
        sta spawnt
di_dron lda wave                ; drones from the second wave on
        cmp #2
        bcc di_no
        lda OKIND + 8
        bne di_no
        lda tick
        and #3
        bne di_no
        dec dronet
        bne di_no
        lda #K_DRONE
        sta OKIND + 8
        ldx #8
        lda #250                ; 20 seconds
        sta OTMR,x
        jsr random
        jsr arrive
di_no   rts

; object X to a place 2159 units away from the player in direction A; it looks back
arrive  sta OHD,x
        sta ang
        stx si
        tay
        lda sin_table,y
        jsr ar_part
        clc
        adc PX_L
        sta OXL,x
        lda MUL_HI
        adc PX_H
        sta OXH,x
        ldy ang
        lda cos_table,y
        jsr ar_part
        clc
        adc PZ_L
        sta OZL,x
        lda MUL_HI
        adc PZ_H
        sta OZH,x
        lda OHD,x
        eor #$80
        sta OHD,x
        rts
ar_part sta MUL_A
ar_len  lda #17
        sta MUL_B
        jsr mul_s8
        ldx si
        lda MUL_LO
        rts

; A = a random byte; keeps X, Y
random  lda rnd
        ora rnd + 1
        bne +
        lda $dc04
        ora #1
        sta rnd
+       lsr rnd + 1
        ror rnd
        bcc +
        lda rnd + 1
        eor #$b4
        sta rnd + 1
+       lda rnd
        eor tick
        rts

; the player is hit
hurt    lda flash
        bne hu_x
        lda gstate
        cmp #G_OVER
        bcs hu_x
        lda #60
        sta flash
        inc dirty
        ldy #S_HURT
        jsr sfx
        dec shields
        bne hu_x
        ldy #S_OVER
        jsr sfx
        lda #250                ; five seconds, see over
        sta gtimer
        lda #G_OVER
        jmp setstate
hu_x    rts

; A = the wave, at most 8
grade   lda wave
        cmp #8
        bcc +
        lda #8
+       rts

; A * 100 points (BCD)
points  sed
        clc
        adc score + 1
        sta score + 1
        lda score + 2
        adc #0
        sta score + 2
        cld
        inc dirty
        rts

; object X, a saucer or a drone, explodes
destroy lda #K_BURST
        sta OKIND,x
        lda #0
        sta OAGE,x
        cpx #8
        beq de_dron
        dec foes
        lda #30
        sta spawnt
        inc dirty
de_bang ldy #S_BANG
        jmp sfx
de_dron jsr grade               ; the next one comes after 8 seconds, later sooner
        asl
        asl
        eor #$ff
        clc
        adc #100
        cmp #70
        bcs +
        lda #70
+       sta dronet
        jmp de_bang

explode inc OAGE,x
        lda OAGE,x
        cmp #8
        bcc +
        ldy #K_SMOKE
        cmp #24
        bcc ex_put
        ldy #0
ex_put  tya
        sta OKIND,x
+       rts

; ------------------------------------------------------------ shots
oldfire .byte 0

trigger lda joy
        and #16
        beq +
        lda #0                  ; not pressed: the next press shoots at once
        sta rept
tr_x    rts
+       lda rept
        beq +
        dec rept
        rts
+       ldx #2
-       lda OKIND,x
        beq +
        dex
        bpl -
        rts
+       lda #12
        sta rept
        lda #K_SHOT
        sta OKIND,x
        lda #52
        sta OTMR,x
        lda #0
        sta OMISC,x
        stx si
        lda PX_F
        sta OXF,x
        lda PX_L
        sta OXL,x
        lda PX_H
        sta OXH,x
        lda PZ_F
        sta OZF,x
        lda PZ_L
        sta OZL,x
        lda PZ_H
        sta OZH,x
        lda heading             ; exactly where the player looks, between two angles too
        jsr between
        sta OVXH,x
        lda vl
        sta OVXL,x
        lda heading
        clc
        adc #64
        jsr between
        sta OVZH,x
        lda vl
        sta OVZL,x
        lda HEAD_F
        asl
        lda heading
        adc #0
        sta OHD,x
        ldy #S_SHOT
        jmp sfx

; A, vl = the sine of angle A + HEAD_F / 256, 16 units a step
between sta aq
        tay
        iny
        tya
        jsr sine
        sta ar                  ; (next: ar, sgx)
        lda vl
        sta sgx
        lda aq
        jsr sine
        lda sgx
        sec
        sbc vl
        sta MUL_B               ; the difference fits a signed byte
        lda HEAD_F
        sta MUL_A
        jsr mul_us
        lda MUL_HI
        ora #$7f
        bmi +
        lda #0
+       tay
        lda vl
        clc
        adc MUL_HI
        sta vl
        tya
        adc vl + 1
        ldx si
        rts

; vl, A = vl + 1 = the sine of angle A / 8: at most 15.9 units a step
sine    tay
        lda sin16_lo,y
        sta vl
        lda sin16_hi,y
        .for b = 0, b < 3, b += 1
        cmp #$80
        ror
        ror vl
        .next
        sta vl + 1
        rts

; the step of shot X from its heading
aim     lda OHD,x
        jsr sine
        jsr faster
        sta OVXH,x
        lda vl
        sta OVXL,x
        lda OHD,x
        clc
        adc #64
        jsr sine
        jsr faster
        sta OVZH,x
        lda vl
        sta OVZL,x
        rts
faster  cpx #3                  ; the enemies' shots: half as fast again from the second wave on
        bcc fa_x
        ldy wave
        cpy #2
        bcc fa_x
        cmp #$80
        ror
        sta ar
        lda vl
        ror
        clc
        adc vl
        sta vl
        lda ar
        adc vl + 1
fa_x    rts

; object X goes on by its step
onstep  ldy #0
        lda OVXH,x
        bpl +
        dey
+       lda OVXL,x
        clc
        adc OXF,x
        sta OXF,x
        lda OVXH,x
        adc OXL,x
        sta OXL,x
        tya
        adc OXH,x
        sta OXH,x
        ldy #0
        lda OVZH,x
        bpl +
        dey
+       lda OVZL,x
        clc
        adc OZF,x
        sta OZF,x
        lda OVZH,x
        adc OZL,x
        sta OZL,x
        tya
        adc OZH,x
        sta OZH,x
        rts

; shot X: one tick
shot    dec OTMR,x
        bne +
        lda #0
        sta OKIND,x
        rts
+       cpx #3
        bcs sh_foe
        jsr sh_one
        jsr sh_one
sh_one  ldx si                  ; the player's shots make three steps
        lda OKIND,x
        beq sh_end
        jsr onstep
        jsr bounce
        ldy #6
sh_look lda OKIND,y
        beq sh_next
        cmp #K_BURST
        bcs sh_next
        cmp #K_DRONE
        lda #R_HIT
        bcc +
        lda #R_HITD
+       sta rad
        lda OXL,x
        sec
        sbc OXL,y
        sta cdx
        lda OXH,x
        sbc OXH,y
        sta cdx + 1
        lda OZL,x
        sec
        sbc OZL,y
        sta cdz
        lda OZH,x
        sbc OZH,y
        sta cdz + 1
        sty hitter
        jsr within
        ldy hitter
        bcs sh_hit
sh_next iny
        cpy #SLOTS
        bne sh_look
sh_end    rts
sh_hit  lda #0
        sta OKIND,x
        lda #1                  ; 100 points a saucer, 200 a drone, twice that after a bounce
        cpy #8
        bne +
        asl
+       sta aq
        lda OMISC,x
        beq +
        asl aq
+       lda aq
        jsr points
        ldx hitter
        jsr destroy
        ldx si
        rts

sh_foe  jsr onstep
        jsr bounce
        lda #R_ME
        sta rad
        jsr tome
        jsr within
        bcc sh_end
        lda #0
        sta OKIND,x
        jmp hurt

; shot X bounces if it touches the pillar of its cell
bounce  lda OXH,x
        sta PA_CX
        lda OZH,x
        sta PA_CZ
        jsr pillar_at
        ldx si
        bcc bo_x
        lda OXL,x
        sec
        sbc PA_PX
        sta cdx
        lda #0
        sbc #0
        sta cdx + 1
        lda OZL,x
        sec
        sbc PA_PZ
        sta cdz
        lda #0
        sbc #0
        sta cdz + 1
        lda #R_SHOT
        sta rad
        jsr within
        bcc bo_x
        jsr angle               ; from the pillar's middle to the shot
        lda OHD,x
        sec
        sbc ang
        clc
        adc #64
        bpl bo_x                ; it flies away from it already
        lda ang
        asl
        sec
        sbc OHD,x
        eor #$80
        sta OHD,x
        lda #1
        sta OMISC,x
        jsr aim
        ldy #S_BOUNCE
        jsr sfx
        ldx si
bo_x    rts

; ------------------------------------------------------------ geometry
; cdx, cdz = from object X to the player
tome    lda PX_L
        sec
        sbc OXL,x
        sta cdx
        lda PX_H
        sbc OXH,x
        sta cdx + 1
        lda PZ_L
        sec
        sbc OZL,x
        sta cdz
        lda PZ_H
        sbc OZH,x
        sta cdz + 1
        rts

; carry set: cdx, cdz is shorter than rad (at most 127); keeps X
within  lda cdx
        ldy cdx + 1
        jsr wi_abs
        bcs wi_no
        asl
        tay
        lda SQ_LO,y
        sta vl
        lda SQ_HI,y
        sta vl + 1
        lda cdz
        ldy cdz + 1
        jsr wi_abs
        bcs wi_no
        asl
        tay
        lda SQ_LO,y
        clc
        adc vl
        sta vl
        lda SQ_HI,y
        adc vl + 1
        sta vl + 1
        lda rad
        asl
        tay
        lda vl
        cmp SQ_LO,y
        lda vl + 1
        sbc SQ_HI,y
        bcs wi_no
        sec
        rts
wi_no   clc
        rts
wi_abs  cpy #0                  ; |Y:A|; carry set: rad or more
        beq +
        iny
        bne wi_far
        eor #$ff
        clc
        adc #1
        beq wi_far
+       cmp rad
        rts
wi_far  sec
        rts

; ang = the direction of cdx, cdz, dist = its length / 16; keeps X
angle   lda cdx + 1
        sta sgx
        bpl +
        lda #0
        sec
        sbc cdx
        sta cdx
        lda #0
        sbc cdx + 1
        sta cdx + 1
+       lda cdz + 1
        sta ar
        bpl +
        lda #0
        sec
        sbc cdz
        sta cdz
        lda #0
        sbc cdz + 1
        sta cdz + 1
+       lda #0
        sta ang
        lda cdx                 ; the longer one into cdz
        cmp cdz
        lda cdx + 1
        sbc cdz + 1
        bcc +
        ldy cdx
        lda cdz
        sta cdx
        sty cdz
        ldy cdx + 1
        lda cdz + 1
        sta cdx + 1
        sty cdz + 1
        inc ang                 ; exchanged
+       lda cdx + 1             ; length: the longer one + half the other
        lsr
        sta vl + 1
        lda cdx
        ror
        clc
        adc cdz
        sta vl
        lda vl + 1
        adc cdz + 1
        cmp #16
        bcc +
        lda #255
        bne an_dist
+       asl
        asl
        asl
        asl
        sta dist
        lda vl
        lsr
        lsr
        lsr
        lsr
        ora dist
an_dist sta dist
an_fit  lda cdz + 1             ; both below 128
        bne +
        lda cdz
        bpl an_div
+       lsr cdz + 1
        ror cdz
        lsr cdx + 1
        ror cdx
        jmp an_fit
an_div  lda cdz
        beq an_none
        lda #64                 ; 64 * shorter / longer
        sta aq
        lda cdx
        cmp cdz
        beq an_tab
        ldy #6
        sty aq
        ldy #0
-       asl
        cmp cdz
        bcc +
        sbc cdz
+       sta vl
        tya
        rol
        tay
        lda vl
        dec aq
        bne -
        sty aq
an_tab  ldy aq
        lda ATAN,y
        ldy ang
        beq +
        eor #$ff
        sec
        adc #64
+       ldy ar                  ; behind
        bpl +
        eor #$ff
        sec
        adc #128
+       ldy sgx                 ; at the left
        bpl +
        eor #$ff
        clc
        adc #1
+       sta ang
        rts
an_none sta ang
        rts
ATAN    .binary "scene_atan.bin"

; ------------------------------------------------------------ enemies
; turn object X towards angle A, at most Y
turn    sec
        sbc OHD,x
        beq tu_x
        sty aq
        bmi tu_left
        cmp aq
        bcc tu_all
        tya
tu_all  clc
        adc OHD,x
        sta OHD,x
tu_x    rts
tu_left eor #$ff
        clc
        adc #1
        cmp aq
        bcc +
        tya
+       sta aq
        lda OHD,x
        sec
        sbc aq
        sta OHD,x
        rts

; object X flies on along its heading, speed / 2 units a tick
fly     sta speed
        ldy OHD,x
        lda sin_table,y
        jsr fl_part
        sta OVXH,x
        lda MUL_LO
        sta OVXL,x
        ldy OHD,x
        lda cos_table,y
        jsr fl_part
        sta OVZH,x
        lda MUL_LO
        sta OVZL,x
        jmp onstep
fl_part sta MUL_A
        lda speed
        sta MUL_B
        jsr mul_s8
        ldx si
        lda MUL_HI
        rts

saucer  jsr tome
        jsr angle
        lda dist
        cmp #FARAWAY
        bcc +
        jsr random              ; too far away: it comes from somewhere else
        jmp arrive
+       jsr random
        cmp #2
        bcs +
        lda OMISC,x             ; now and then it goes round the other way
        eor #1
        sta OMISC,x
+       lda dist
        cmp #64
        lda #0                  ; far away: towards the player
        bcs sa_turn
        lda dist
        cmp #26
        lda #64                 ; round the player
        bcs +
        lda #100                ; too near: away
+       ldy OMISC,x
        beq sa_turn
        eor #$ff
        clc
        adc #1
sa_turn clc
        adc ang
        ldy #3
        jsr turn
        lda wave                ; speed: 0.8 of the player's, later 1.3
        asl
        adc #18
        cmp #34
        bcc +
        lda #34
+       jsr fly
        jsr avoid
        lda #R_RAM
        sta rad
        jsr tome
        jsr within
        bcc +
        jsr destroy             ; rammed
        jmp hurt
+       jsr angle
        lda gstate              ; it shoots
        bne sa_x
        lda dist
        cmp #130
        bcs sa_x
        dec OTMR,x
        bne sa_x
        jsr random
        and #31
        sta aq
        jsr grade
        asl
        asl
        asl
        eor #$ff
        sec
        adc #66
        bcc +
        cmp #22
        bcs ++
+       lda #22
+       clc
        adc aq
        sta OTMR,x
        ldy #5
-       lda OKIND,y
        beq +
        dey
        cpy #3
        bcs -
sa_x    rts
+       lda #K_FOE
        sta OKIND,y
        .for f in OXL, OXH, OZL, OZH
        lda f,x
        sta f,y
        .next
        jsr random              ; not quite exactly
        and #7
        sec
        sbc #3
        clc
        adc ang
        sta OHD,y
        lda #0
        sta OMISC,y
        lda #130
        sta OTMR,y
        tya
        tax
        jsr aim
        ldx si
        ldy #S_FOE
        jmp sfx

; object X keeps off the pillars: the four cells round it
avoid   ldy #0
        lda OXL,x
        bmi +
        dey
+       tya
        clc
        adc OXH,x
        sta av_x
        ldy #0
        lda OZL,x
        bmi +
        dey
+       tya
        clc
        adc OZH,x
        sta av_z
        lda #3
        sta av_n
av_cell lda av_n
        lsr
        clc
        adc av_x
        sta PA_CX
        lda av_n
        and #1
        clc
        adc av_z
        sta PA_CZ
        jsr pillar_at
        ldx si
        bcc av_next
        lda OXL,x
        sec
        sbc PA_PX
        sta cdx
        lda OXH,x
        sbc PA_CX
        sta cdx + 1
        lda OZL,x
        sec
        sbc PA_PZ
        sta cdz
        lda OZH,x
        sbc PA_CZ
        sta cdz + 1
        lda #R_SAUCER
        sta rad
        jsr within
        bcs av_out
av_next dec av_n
        bpl av_cell
        rts
av_out  jsr angle               ; to the same side of it, R_SAUCER away
        ldy ang
        lda sin_table,y
        jsr av_part
        clc
        adc PA_PX
        sta OXL,x
        tya
        adc PA_CX
        sta OXH,x
        ldy ang
        lda cos_table,y
        jsr av_part
        clc
        adc PA_PZ
        sta OZL,x
        tya
        adc PA_CZ
        sta OZH,x
        rts
av_part sta MUL_B
        lda #R_SAUCER * 2 + 2
        sta MUL_A
        jsr mul_us
        ldy #0
        lda MUL_HI
        bpl +
        dey
+       rts
av_x    .byte 0
av_z    .byte 0
av_n    .byte 0

drone   lda tick
        and #3
        bne +
        dec OTMR,x
        bne +
        jmp destroy             ; out of fuel
+       jsr tome
        jsr angle
        jsr howl
        lda ang
        ldy #4
        jsr turn
        lda wave                ; 1.4 times as fast as the player, later 1.8
        asl
        adc #32
        cmp #48
        bcc +
        lda #48
+       jsr fly
        lda #R_RAM / 2 + 10
        sta rad
        jsr tome
        jsr within
        bcc +
        jsr destroy
        jmp hurt
+       rts

; ------------------------------------------------------------ the text below the view
HUD     = SCREEN + 3 * 40       ; the rows that are seen (the first three are empty ones above the picture)
HCOL    = $d800 + 3 * 40
H_PIP   = 37                    ; characters: a shield, a saucer, the radar (3 rows of 10)
H_FOE   = 38
H_RADAR = 39
RADCOL  = 15
BLIPX   = 24 + 8 * RADCOL + 40 - 2      ; the sprites' place for the radar's middle
BLIPY   = HUDTOP + 12 - 2 - 1

        .enc "chars"
hudtext .text " SCORE                    SHIELD        "
        .text " BEST                     ENEMY         "
        .text " WAVE                                   "
warning .text "WARNING  DRONE"
        .enc "none"
hudcol  .fill 7, 14                     ; colours of the 40 columns
        .fill 8, 1
        .fill 10, 13
        .fill 7, 14
        .fill 8, 9

hud_game
        ldx #119
-       lda hudtext,x
        sta HUD,x
        lda #36
        sta HUD + 120,x
        dex
        bpl -
        ldx #RADCOL + 9
        ldy #9
-       tya
        clc
        adc #H_RADAR
        sta HUD,x
        adc #10
        sta HUD + 40,x
        adc #10
        sta HUD + 80,x
        dex
        dey
        bpl -
        ldx #39
-       lda hudcol,x
        jsr hu_col
        sta HCOL,x
        sta HCOL + 40,x
        sta HCOL + 80,x
        dex
        bpl -
        ldx #4                          ; shields yellow, the warning red
-       lda #3
        jsr hu_col
        sta HCOL + 33,x
        dex
        bpl -
        ldx #13
-       lda #9
        jsr hu_col
        sta HCOL + 80 + 26,x
        dex
        bpl -
        rts

hud_init ldx #7                         ; sprites: 0-2 shots, 3, 4 saucers, 5 the drone
-       lda sp_shape,x
        sta SCREEN + $3f8,x
        lda sp_col,x
        jsr hu_col
        sta $d027,x
        dex
        bpl -
        lda #0
        sta $d010
        sta $d017
        sta $d01b
        sta $d01c
        sta $d01d
        sta $d020
        sta $d021
        sta spon
        lda $dd02                       ; VIC bank 1
        ora #3
        sta $dd02
        lda $dd00
        and #$fc
        ora #2
        sta $dd00
        lda #((SCREEN & $3c00) >> 6) | ((CHARSET & $3800) >> 10)
        sta $d018
        lda #$c8
        sta $d016
        rts
hu_col  ldy haspal                      ; colour A in this palette; keeps X
        bne +
        tay
        lda plain,y
+       rts
SHAPE   = (BLIPS & $3fff) / 64
sp_shape .byte SHAPE + 2, SHAPE + 2, SHAPE + 2, SHAPE, SHAPE, SHAPE + 1, SHAPE, SHAPE
sp_col  .byte 1, 1, 1, 3, 3, 9, 0, 0

numbers lda #0
        sta dirty
        tax
        .for b = 2, b >= 0, b -= 1
        lda best + b
        jsr tw_hi
        sta HUD + 40 + 7,x
        lda best + b
        and #15
        sta HUD + 40 + 8,x
        lda score + b
        jsr tw_hi
        sta HUD + 7,x
        lda score + b
        and #15
        sta HUD + 8,x
        inx
        inx
        .next
        lda wave
        ldx #$ff
        sec
-       inx
        sbc #10
        bcs -
        adc #10
        stx HUD + 80 + 7
        sta HUD + 80 + 8
        ldx #MAXSHIELD - 1
-       lda #36
        cpx shields
        bcs +
        lda #H_PIP
+       sta HUD + 33,x
        dex
        bpl -
        ldx #7
-       lda #36
        cpx foes
        bcs +
        lda #H_FOE
+       sta HUD + 40 + 32,x
        dex
        bpl -
        rts
tw_hi   lsr
        lsr
        lsr
        lsr
        rts
best    .byte 0, 0, 0

; the radar: what is round the player, his heading up. 64.5 units a pixel, 258 a line
radar   lda #0
        sta spon
        ldx #3
ra_one  stx si
        lda OKIND,x
        beq ra_next
        cmp #K_BURST
        beq ra_next
        cmp #K_SMOKE
        beq ra_next
        jsr tome
        lda cdx                 ; / 32
        ldy cdx + 1
        jsr ra_sh5
        bcs ra_next
        sta cdx
        lda cdz
        ldy cdz + 1
        jsr ra_sh5
        bcs ra_next
        sta cdz
        ldy heading             ; (both point to the player: the other way round)
        lda cos_table,y
        ldx sin_table,y
        jsr ra_turn             ; dz * sin - dx * cos: to the right
        sta pc_x
        ldy heading
        ldx cos_table,y
        lda sin_table,y
        eor #$ff
        clc
        adc #1
        jsr ra_turn             ; dz * cos + dx * sin: down
        cmp #$80
        ror
        cmp #$80
        ror
        jsr ra_put
ra_next ldx si
        inx
        cpx #SLOTS
        bne ra_one
        ldy #13                 ; a drone is here: say so
        lda OKIND + 8
        cmp #K_DRONE
        bne ra_calm
        lda tick
        and #16
        bne ra_calm
-       lda warning,y
        sta HUD + 80 + 26,y
        dey
        bpl -
        rts
ra_calm lda #36
-       sta HUD + 80 + 26,y
        dey
        bpl -
        rts

; A = (cdz * X - cdx * A) / 256
ra_turn sta MUL_B
        lda cdx
        sta MUL_A
        stx aq
        jsr mul_s8
        lda MUL_LO
        sta vl
        lda MUL_HI
        sta vl + 1
        lda aq
        sta MUL_B
        lda cdz
        sta MUL_A
        jsr mul_s8
        lda MUL_LO
        sec
        sbc vl
        lda MUL_HI
        sbc vl + 1
        rts

; A = Y:A / 32; carry set: it does not fit a signed byte
ra_sh5  sta vl
        tya
        clc
        adc #16
        cmp #32
        bcs +
        tya
        .for b = 0, b < 3, b += 1
        asl vl
        rol
        .next
        clc
+       rts

; the sprite of object si to pc_x to the right, A lines down; outside: at the rim
ra_put  sta pc_y
        bpl +
        eor #$ff
        clc
        adc #1
+       cmp #RIMS
        bcc +
        lda #RIMS - 1
        ldy pc_y
        sta pc_y
        bpl +
        lda #256 - (RIMS - 1)
        sta pc_y
        lda #RIMS - 1
+       tay
        lda RIM,y
        sta aq
        lda pc_x
        bpl +
        eor #$ff
        clc
        adc #1
        cmp aq
        bcc ra_at
        lda #0
        sec
        sbc aq
        sta pc_x
        jmp ra_at
+       cmp aq
        bcc ra_at
        lda aq
        sta pc_x
ra_at   lda si
        sec
        sbc #3
        tay                     ; sprite
        asl
        tax
        lda pc_x
        clc
        adc #BLIPX
        sta spx,x
        lda pc_y
        clc
        adc #BLIPY
        sta spx + 1,x
        lda ra_bit,y
        ora spon
        sta spon
        rts
ra_bit  .byte 1, 2, 4, 8, 16, 32
RIM     .binary "scene_rim.bin"
RIMS    = * - RIM
gameend
