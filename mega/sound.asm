; Sound effects, one a voice; the drone's howl has the third voice and the filter while a drone lives.
S_SHOT  = 0
S_BOUNCE = 1
S_BANG  = 2
S_FOE   = 3
S_HURT  = 4
S_WAVE  = 5
S_CLEAR = 6
S_OVER  = 7
S_PRIZE = 8

; start effect Y; keeps X
sfx     stx sx_x + 1
        ldx sv_voice,y
        cpx #2
        bne sx_go
        lda hw_time
        bne +
        sta $d417               ; not through the filter
        beq sx_go
+       dex                     ; the drone howls: another voice, a free one if there is one
        lda vc_time + 1
        beq sx_go
        dex
sx_go
        lda sv_time,y
        sta vc_time,x
        lda sv_low,y
        sta vc_sl,x
        lda sv_high,y
        sta vc_sh,x
        lda sv_freq,y
        sta vc_fh,x
        lda #0
        sta vc_fl,x
        lda sv_wave,y
        sta vc_wave,x
        lda sx_reg,x
        tax
        lda #0
        sta $d404,x
        sta $d402,x
        lda #8
        sta $d403,x
        lda sv_freq,y
        sta $d401,x
        lda sv_ad,y
        sta $d405,x
        lda sv_sr,y
        sta $d406,x
        lda sv_wave,y
        sta $d404,x
sx_x    ldx #0
        rts

; every tick: the pitches move, a voice ends
noises  jsr howling
        ldx #2
no_one  lda vc_time,x
        beq no_next
        dec vc_time,x
        lda vc_fl,x
        clc
        adc vc_sl,x
        sta vc_fl,x
        lda vc_fh,x
        adc vc_sh,x
        sta vc_fh,x
        ldy sx_reg,x
        sta $d401,y
        lda vc_fl,x
        sta $d400,y
        lda vc_time,x
        bne no_next
        lda vc_wave,x
        and #$fe
        sta $d404,y
no_next dex
        bpl no_one
        rts

quiet   ldx #24
        lda #0
-       sta $d400,x
        dex
        bpl -
        sta hw_time
        sta hw_on
; silent while the game is paused
hush    lda stopped
        beq +
        lda #$0f
+       eor #$1f                ; low-pass filter, volume 15 or 0
        sta $d418
        rts

; a drone is dist * 16 units away; every tick, or the howl ends
howl    lda gstate
        cmp #G_OVER
        bcs +
        lda dist
        sta hw_dist
        lda #2
        sta hw_time
+       rts

; in the space between two waves (gate.asm, here is room for it): up to 4 steps a tick, one by one, so nothing is missed
wa_fast ldx wtime
        lda wa_more,x
        cmp #2
        bcc +
        ldx wave                ; not so fast in the first waves
        lda #1
        cpx #3
        bcc +
        lda #2
        cpx #6
        bcc +
        lda #3
+       sta wa_n
-       lda wa_n
        beq wa_go_x
        dec wa_n
        jsr wa_move
        jsr wa_objs
        jmp -
wa_move lda heading
        jsr between
        ldx #0
        jsr wa_go
        lda heading
        clc
        adc #64
        jsr between
        ldx #3
        jmp wa_go
wa_go_x rts
wa_n    .byte 0
wa_more .byte 0, 0, 1, 2, 2, 2, 2, 2, 2, 2, 2, 1, 0     ; steps more, by the seconds left: it gets faster, and slower at the end

sx_reg  .byte 0, 7, 14
vc_time .byte 0, 0, 0
vc_fl   .byte 0, 0, 0
vc_fh   .byte 0, 0, 0
vc_sl   .byte 0, 0, 0
vc_sh   .byte 0, 0, 0
vc_wave .byte 0, 0, 0
;             shot bounce bang foe hurt wave clear over prize
sv_voice .byte 0, 0, 1, 2, 1, 2, 2, 2, 0
sv_wave .byte $21, $11, $81, $21, $81, $11, $11, $21, $11
sv_freq .byte $38, $48, $1c, $14, $0c, $10, $18, $18, $1c
sv_low  .byte $00, $80, $a0, $c0, $e0, $60, $80, $c0, $00      ; the pitch changes by this every tick
sv_high .byte $fd, $02, $ff, $00, $ff, $00, $00, $ff, $02
sv_ad   .byte $07, $06, $0b, $08, $0a, $2a, $2a, $0b, $0a
sv_sr   .byte $00, $00, $00, $00, $00, $00, $00, $80, $00
sv_time .byte 16, 14, 50, 18, 50, 50, 70, 90, 28
