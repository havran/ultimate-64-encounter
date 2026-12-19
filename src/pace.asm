; M2.4i frame rate option: pace (half / full), turbo detection, F1 key, HUD label.
;
; Pace: a new picture is shown every `pace` video frames at the earliest (irq_top, src/irq.asm):
; pace 2 = half rate (25 fps PAL / 30 fps NTSC, the stock C64 default), pace 1 = full rate
; (50 fps PAL; NTSC: 60 Hz display but 50 new pictures a second, labelled 50). In half mode the main loop starts a pass only after a flip (pass_go, set by
; irq_top), so a pass has two whole frames to finish and the flips land 2 frames apart.
;
; Turbo: start writes TURBO_D031 to $d031 (C64 Ultimate speed register; a stock C64 and a C128 in
; C64 mode ignore it and read $ff there; $d030 is NOT touched: on a C128 bit 0 would switch the
; CPU to 2 MHz and blank the VIC picture). turbo_check measures the real CPU speed with CIA 2
; timer A and trusts only that: the register can read back without a speed-up.

TURBO_D031 = $04        ; speed index 4 = 6 MHz, bit 7 = 0: badline timing on
TU_LOOPS = 40
TU_CYC = 51360          ; CPU cycles of the measuring loop: 40 * (256 * 5 - 1 + 5)

pace:
    .byte 2             ; frames between flips: 2 half, 1 full
pace_full:
    .byte 0             ; $ff in full mode (the main loop then ignores pass_go)
fr_since:
    .byte 0             ; frames since the last flip (irq_top)
pass_go:
    .byte 1             ; set by irq_top at a flip, cleared when a pass starts
cpu_mhz:
    .byte 1             ; measured CPU speed in MHz (rounded)
turbo_on:
    .byte 0
tu_mhz:
    .byte 0             ; measured turbo speed, 0 = no turbo found (F3 does nothing)
speed_req:
    .byte 0             ; set by F3, done and cleared by irq_hud
keys_down:
    .byte 0             ; F1 / F3 state of the last pass
keys_now:
    .byte 0
vec_hz:
    .word irq_horizon   ; turbo_check replaces these with the turbo handlers
vec_hud:
    .word irq_hud
tu_rb:
    .byte 0
tu_lo:
    .byte 0
tu_hi:
    .byte 0
tu_nl:
    .byte 0
tu_nh:
    .byte 0
tu_t0:
    .byte 0
tu_t1:
    .byte 0
tu_tries:
    .byte 0

; Call with interrupts off, after the long start-up work (the Ultimate may need seconds before
; a turbo set at the start takes effect).
turbo_check:
    lda $d031
    sta tu_rb
    lda #1
    sta cpu_mhz
    lda tu_rb
    cmp #$ff
    beq tu_stock            ; no speed register: stock C64 (or C128 in C64 mode)
    lda #$0b
    sta $d011               ; display off: no badlines, a clean measurement
    lda #8
    sta tu_tries
tu_again:
    jsr tu_measure
    jsr tu_speed
    lda cpu_mhz
    cmp #2
    bcs tu_found
    dec tu_tries
    beq tu_fail
    ldx #25                 ; half a second, then look again
tu_wait:
    jsr tu_frame
    dex
    bne tu_wait
    jmp tu_again
tu_fail:
    lda #0                  ; register answers, no speed-up: back to the base setting
    sta $d031
    lda #1
    sta cpu_mhz
    jmp tu_end
tu_found:
    lda cpu_mhz
    sta tu_mhz              ; for F3
    lda #1
    sta turbo_on
    sta pace                ; turbo: full rate
    lda #$ff
    sta pace_full
    lda #<irq_horizon_t
    sta vec_hz
    lda #>irq_horizon_t
    sta vec_hz+1
    lda #<irq_hud_t
    sta vec_hud
    lda #>irq_hud_t
    sta vec_hud+1
tu_end:
    lda #$1b
    sta $d011
tu_stock:
    rts

; one video frame: wait for raster line 251, then for the line after it
tu_frame:
    lda $d012
    cmp #251
    bne tu_frame
tu_f2:
    lda $d012
    cmp #251
    beq tu_f2
    rts

; CIA 2 timer A ticks (the real 1 MHz clock) of a loop of known length -> tu_lo/tu_hi
tu_measure:
    lda #$ff
    sta $dd04
    sta $dd05
    lda #$10                ; force load, stopped
    sta $dd0e
    ldx #0
    ldy #TU_LOOPS
    lda #$01
    sta $dd0e               ; start
tu_m1:
    dex
    bne tu_m1
    dey
    bne tu_m1
    lda #0
    sta $dd0e
    sec
    lda #$ff
    sbc $dd04
    sta tu_lo
    lda #$ff
    sbc $dd05
    sta tu_hi
    rts

; cpu_mhz = round(TU_CYC / ticks)
tu_speed:
    lda tu_lo
    ora tu_hi
    beq tu_bad
    lda #<TU_CYC
    sta tu_nl
    lda #>TU_CYC
    sta tu_nh
    ldx #0
tu_div:
    lda tu_nl
    sec
    sbc tu_lo
    tay
    lda tu_nh
    sbc tu_hi
    bcc tu_rem
    sta tu_nh
    sty tu_nl
    inx
    bne tu_div
tu_bad:
    lda #1
    sta cpu_mhz
    rts
tu_rem:                     ; remainder in tu_nl/tu_nh: round up when >= ticks / 2
    lda tu_hi
    lsr
    sta tu_t1
    lda tu_lo
    ror
    sta tu_t0
    lda tu_nl
    cmp tu_t0
    lda tu_nh
    sbc tu_t1
    bcc tu_nr
    inx
tu_nr:
    stx cpu_mhz
    rts

; F1 (keyboard row 0, column 4) toggles half / full, F3 (column 5) 1 MHz / turbo, both edge
; triggered. Call after the joystick has been read: PA0 is driven low for a moment, then $dc00
; goes back to $ff (DDRA = $ff). F3 does nothing when no turbo was found (tu_mhz = 0).
; irq_hud samples the joystick on the same port: it puts kb_row back afterwards, so kb_row is
; set before $dc00 here, both times.
kb_row:
    .byte $ff
scan_keys:
    lda #$fe
    sta kb_row
    sta $dc00
    lda $dc01
    ldx #$ff
    stx kb_row
    stx $dc00
    eor #$ff
    and #$30                ; 1 = pressed: $10 F1, $20 F3
    sta keys_now
    lda keys_down
    eor #$ff
    and keys_now            ; pressed now, not pressed in the last pass
    ldx keys_now
    stx keys_down
    tax
    beq sk_ret
    and #$10
    beq sk_f3
    lda pace
    eor #3                  ; 1 <-> 2
    sta pace
    lda pace_full
    eor #$ff
    sta pace_full
sk_f3:
    txa
    and #$20
    beq sk_label
    lda tu_mhz
    beq sk_label            ; no turbo on this machine
    ldx #1
    stx speed_req           ; irq_hud does the switch (speed_apply)
    ldx turbo_on
    beq sk_mhz
    lda #1                  ; turbo is on now: next is 1 MHz
sk_mhz:
    sta cpu_mhz
sk_label:
    jmp pace_label
sk_ret:
    rts

; Switches 1 MHz <-> turbo: speed register and the matching raster handlers. Called by irq_hud
; after the last split of the frame; the next users of the handlers are irq_top and later.
; Uses A only.
speed_apply:
    lda #0
    sta speed_req
    lda turbo_on
    eor #1
    sta turbo_on
    beq sa_slow
    lda #<irq_horizon_t
    sta vec_hz
    lda #>irq_horizon_t
    sta vec_hz+1
    lda #<irq_hud_t
    sta vec_hud
    lda #>irq_hud_t
    sta vec_hud+1
    lda #TURBO_D031
    sta $d031
    rts
sa_slow:
    lda #<irq_horizon
    sta vec_hz
    lda #>irq_horizon
    sta vec_hz+1
    lda #<irq_hud
    sta vec_hud
    lda #>irq_hud
    sta vec_hud+1
    lda #0
    sta $d031
    rts

; HUD row 22: "NN FPS NN MHZ" (the words are in text_table, src/hud.asm; digits here)
PL_FPS_COL = SCREEN+22*40+24
PL_MHZ_COL = SCREEN+22*40+31

pace_label:
    lda video_ntsc
    asl
    clc
    adc pace                ; 1..4 = PAL full, PAL half, NTSC full, NTSC half
    tax
    lda fps_tens-1,x
    sta PL_FPS_COL
    lda fps_ones-1,x
    sta PL_FPS_COL+1
    lda cpu_mhz
    ldx #$20
    cmp #10
    bcc pl_one
    ldx #$30
pl_t:
    cmp #10
    bcc pl_one
    sbc #10
    inx
    bne pl_t
pl_one:
    ora #$30
    sta PL_MHZ_COL+1
    stx PL_MHZ_COL
    rts

; M2.5: NTSC full rate shows 50, not 60: a pass needs a pending tick and one frame in six has none, so only
; 50 new pictures a second are made (the display refresh is 60 Hz). NTSC half rate: 30.
fps_tens:
    .byte $35, $32, $35, $33
fps_ones:
    .byte $30, $35, $30, $30
