; Joystick in port 2 ($dc00, active low): bit 0 up, 1 down, 2 left,
; 3 right, 4 fire. read_input stores the raw byte in "joy" and flashes the
; border on fire. Turning and moving are in update_player (src/world.asm).

read_input:
    lda $dc00
    sta joy
    and #$10
    bne ri_no_fire
    lda #1
    sta $d020
    rts
ri_no_fire:
    lda #0
    sta $d020
    rts
