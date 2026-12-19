; Joystick in port 2 ($dc00, active low): bit 0 up, 1 down, 2 left,
; 3 right, 4 fire. read_input stores the raw byte in "joy" and sets the
; border: white on fire, red while COLL_FLASH (src/collide.asm) is running,
; else black. Turning and moving are in update_player (src/world.asm).

; The port is sampled in irq_hud, once per 50 Hz logic tick and in every pace mode: joy_buf,
; index = number of the tick (ticks_in) and 15. update_player gets the sample of its own tick
; (joy_tick), so a short tap counts the same at 25 and 50 fps. read_input uses the newest
; sample (border colour, meter class). The buffer holds more than MAX_CATCHUP ticks.
joy_buf:
    .fill 16, $ff

; "joy" = the sample of the tick to run next: tick ml_in - ml_n + 1 (ml_n = ticks left).
joy_tick:
    lda ml_in
    sec
    sbc ml_n
    clc
    adc #1
    and #$0f
    tax
    lda joy_buf,x
    sta joy
    rts

read_input:
    lda ml_in
    and #$0f
    tax
    lda joy_buf,x
    sta joy
    jsr scan_keys           ; M2.4i: F1 half / full rate, F3 1 MHz / turbo (src/pace.asm)
    lda joy
    and #$10
    bne ri_no_fire
    lda #1
    sta $d020
    rts
ri_no_fire:
    lda COLL_FLASH
    beq ri_black
    lda #2
    sta $d020
    rts
ri_black:
    lda #0
    sta $d020
    rts
