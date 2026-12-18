; Joystick in port 2 ($dc00, active low): bit 0 up, 1 down, 2 left,
; 3 right, 4 fire. M0: left/right turn one heading unit (of 256) a frame,
; fire flashes the border. Forward/back and diagonals come with M1.

read_input:
    lda $dc00
    sta joy
    and #$04
    bne ri_no_left
    dec heading
ri_no_left:
    lda joy
    and #$08
    bne ri_no_right
    inc heading
ri_no_right:
    lda joy
    and #$10
    bne ri_no_fire
    lda #1
    sta $d020
    rts
ri_no_fire:
    lda #0
    sta $d020
    rts
