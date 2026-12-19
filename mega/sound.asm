; Sound effects, one a voice.
S_SHOT  = 0
S_BOUNCE = 1
S_BANG  = 2
S_FOE   = 3
S_HURT  = 4
S_WARN  = 5
S_WAVE  = 6
S_CLEAR = 7
S_OVER  = 8

; start effect Y; keeps X
sfx     stx sx_x + 1
        lda sv_voice,y
        tax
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
noises  ldx #2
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
        lda #15
        sta $d418
        rts

sx_reg  .byte 0, 7, 14
vc_time .byte 0, 0, 0
vc_fl   .byte 0, 0, 0
vc_fh   .byte 0, 0, 0
vc_sl   .byte 0, 0, 0
vc_sh   .byte 0, 0, 0
vc_wave .byte 0, 0, 0
;             shot bounce bang foe hurt warn wave clear over
sv_voice .byte 0,   0,   1,   2,   1,   2,   2,   2,   2
sv_wave .byte $21, $11, $81, $21, $81, $41, $11, $11, $21
sv_freq .byte $38, $48, $1c, $14, $0c, $20, $10, $18, $18
sv_low  .byte $00, $80, $a0, $c0, $e0, $60, $60, $80, $c0      ; the pitch changes by this every tick
sv_high .byte $fd, $02, $ff, $00, $ff, $00, $00, $00, $ff
sv_ad   .byte $07, $06, $0b, $08, $0a, $19, $2a, $2a, $0b
sv_sr   .byte $00, $00, $00, $00, $00, $80, $00, $00, $80
sv_time .byte 16,  14,  50,  18,  50,  40,  50,  70,  90
