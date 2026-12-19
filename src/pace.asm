; M2.4i frame rate option: pace (half / full), turbo detection, F1 key, HUD label.
; M2.7: F3 steps through the turbo speeds that the machine really delivers (speed list sp_*).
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
;
; M2.7 speed list. $d031 holds the index of the C64 Ultimate's speed list (bit 7 = 1 would turn the
; badline stalls off: never set here): 0 = 1 MHz, 1 = 2, 2 = 3, 3 = 4, 4 = 6, 5 = 8, 6 = 10, 7 = 12,
; 8 = 14, 9 = 16, 10 = 20, 11 = 24, 12 = 32, 13 = 40, 14 = 48, 15 = 64 MHz (X64 IDE Help, topic
; "C64 Ultimate", section Turbo for the list, and sdk generated/c64u.inc and x64/c64u.inc
; X64_C64U_MHZ_* for the indexes: both agree). F3 offers 1, the speed found at start (6), and 12,
; 24, 48, 64 only when turbo_check measured them: it sets each candidate in turn, waits a frame,
; measures the CPU and keeps the speed when the measured value lies within 1/8 of the nominal one
; (the measure counts in units of the 1 MHz clock of the video standard: 64 MHz measures 65 on PAL,
; 63 on NTSC). Speeds the machine does not deliver (or X64 IDE, which stops at 6 MHz) are skipped.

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
    .byte 1             ; speed shown on the HUD in MHz (measured at start, nominal for the others)
turbo_on:
    .byte 0             ; 1 while a turbo speed is set (sp_cur <> 0): the turbo IRQ handlers, view radius 7
tu_mhz:
    .byte 0             ; measured start speed, 0 = no turbo found (F3 does nothing)
speed_req:
    .byte 0             ; set by F3, done and cleared by irq_hud (speed_apply)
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
tu_cand:
    .byte 0
; speed list: entry 0 = 1 MHz, entry 1 = the start speed, then the measured candidates, in rising order
sp_n:
    .byte 1             ; entries
sp_cur:
    .byte 0             ; the entry in use (written by scan_keys before speed_req, read by speed_apply)
sp_reg:
    .byte 0, 0, 0, 0, 0, 0     ; $d031 values
sp_mhz:
    .byte 1, 0, 0, 0, 0, 0     ; MHz for the HUD
tus_reg:
    .byte 7, 11, 14, 15        ; candidates: 12, 24, 48, 64 MHz
tus_mhz:
    .byte 12, 24, 48, 64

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
    sta sp_mhz+1
    lda #TURBO_D031
    sta sp_reg+1
    lda #2
    sta sp_n
    lda #1
    sta sp_cur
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
    jsr tu_scan             ; M2.7: which higher speeds does this machine deliver?
tu_end:
    lda #$1b
    sta $d011
tu_stock:
    rts

; M2.7: measure the candidate speeds 12, 24, 48, 64 MHz (display off, interrupts off), append the ones
; that are delivered to the speed list, then back to the start speed. The 16 bit tick count of
; tu_measure is at most 51 360 (1 MHz) and 790 at 64 MHz: no overflow, and 1 tick of 790 is 0.13 %.
tu_scan:
    ldy #0
tus_next:
    sty tu_cand
    lda tus_reg,y
    sta $d031
    jsr tu_frame            ; a frame for the machine to switch
    jsr tu_measure
    jsr tu_speed            ; cpu_mhz = measured speed (rounded)
    ldy tu_cand
    lda tus_mhz,y
    lsr
    lsr
    lsr                     ; nominal / 8
    sta tu_t0
    lda tus_mhz,y
    sec
    sbc tu_t0
    sta tu_t1               ; lowest accepted measure
    lda tus_mhz,y
    clc
    adc tu_t0
    sta tu_t0               ; highest accepted measure
    lda cpu_mhz
    cmp tu_t1
    bcc tus_skip            ; slower than the candidate
    cmp tu_t0
    beq tus_ok
    bcs tus_skip            ; faster than the candidate?! not a speed we know: skip it too
tus_ok:
    ldx sp_n
    lda tus_reg,y
    sta sp_reg,x
    lda tus_mhz,y
    sta sp_mhz,x
    inc sp_n
tus_skip:
    iny
    cpy #4
    bne tus_next
    lda #TURBO_D031
    sta $d031               ; back to the start speed
    lda tu_mhz
    sta cpu_mhz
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

; CIA 2 timer A ticks (the real 1 MHz clock) of a loop of known length -> tu_lo/tu_hi.
; The inner loop (dex / bne, 5 cycles a turn but the last, TU_CYC above) must not cross a page:
; a taken branch over a page boundary takes a cycle more. The address of tu_m1 is checked after the
; build (docs/PERFORMANCE.md M2.7); keep tu_measure away from the end of a page when code moves.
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

; F1 (keyboard row 0, column 4) toggles half / full, F3 (column 5) steps through the speed list
; (1 MHz, 6, 12, 24, 48, 64 MHz, as far as they were measured, then 1 MHz again), both edge
; triggered. Call after the joystick has been read: PA0 is driven low for a moment, then $dc00
; goes back to $ff (DDRA = $ff). F3 does nothing when no turbo was found (sp_n = 1).
; M2.7: the row is read three times and a key counts only when all three reads agree (OR of the
; active-low bytes): every read of an I/O register takes at least one 1 MHz bus slot at any CPU
; speed, so the first two reads also give the column line time to settle (a 64 MHz CPU would
; otherwise read right after the write), and a read that an interrupt (irq_hud writes $dc00 too)
; caught half way cannot make a key press.
; irq_hud samples the joystick on the same port: it puts kb_row back afterwards, so kb_row is
; set before $dc00 here, both times.
kb_row:
    .byte $ff
scan_keys:
    lda #$fe
    sta kb_row
    sta $dc00
    lda $dc01
    ora $dc01
    ora $dc01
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
    lda sp_n
    cmp #2
    bcc sk_label            ; no turbo on this machine
    lda speed_req
    bne sk_label            ; the last request is not done yet
    ldx sp_cur
    inx
    cpx sp_n
    bcc sk_set
    ldx #0                  ; after the last speed: 1 MHz
sk_set:
    stx sp_cur
    lda sp_mhz,x
    sta cpu_mhz
    lda #1
    sta speed_req           ; irq_hud does the switch (speed_apply)
sk_label:
    jmp pace_label
sk_ret:
    rts

; Switches to the speed sp_cur: speed register and the matching raster handlers (the 1 MHz ones
; for entry 0, else the turbo ones; 6 -> 12 -> ... only changes the register). Called by irq_hud
; (or irq_hud_t) after the last split of the frame; the next users of the handlers are irq_top and
; later. Uses A and X only (the IRQ does not save Y).
speed_apply:
    lda #0
    sta speed_req
    ldx sp_cur
    beq sa_slow
    lda #<irq_horizon_t
    sta vec_hz
    lda #>irq_horizon_t
    sta vec_hz+1
    lda #<irq_hud_t
    sta vec_hud
    lda #>irq_hud_t
    sta vec_hud+1
    lda #1
    sta turbo_on
    lda sp_reg,x
    sta $d031
    rts
sa_slow:
    sta turbo_on            ; A = 0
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

; M2.5: NTSC full rate shows 50, not 60: a pass needs a pending tick and one frame in six has none, so only 50
; new pictures a second are made (the display refresh is 60 Hz). NTSC half rate: 30.
fps_tens:
    .byte $35, $32, $35, $33
fps_ones:
    .byte $30, $35, $30, $30
