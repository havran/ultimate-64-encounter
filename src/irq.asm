; Raster IRQ chain: top (view screen flip, sky colour) -> horizon (ground
; colour) -> HUD (HUD screen, panel colour, frame tick). Three IRQs per frame.
;
; Timing: a split takes effect on a SPLIT_* line, one line before the first
; text line of the new region (the region's first badline is the next line).
; Each IRQ fires two lines earlier (LN_IRQ_* lines, none of them a badline, so
; the handler is not stretched), does its quick work, then waits until the
; raster reaches the SPLIT line (cmp $d012 loop, 7 cycles a turn) and writes
; the new $d021 with a preloaded X register: the write lands at cycle 7-13 of
; the SPLIT line (estimate), before the display of that line starts, so the
; colour boundary is a clean line. $d018 for the next region is written before
; that region's badline fetches its video matrix (cycle 15 of the next line).
; The SPLIT line is the last pixel line of the region above, so the boundary
; moves up by one pixel line (invisible).
; All lines are below 262, so they exist on PAL and NTSC.

; Double buffer (view screens VIEW_A/VIEW_B, see main.asm): the main loop
; draws into the hidden screen, sets pend_d018 and flip_req = 1. irq_top takes
; the request at the top of the frame (line LN_IRQ_TOP, before the first view
; row is fetched at line 67): view_d018 = pend_d018, flip_req = 0. The main
; loop waits for flip_req = 0 before it touches the old front screen again.
; X is saved in irq_x (the main loop uses X and Y).

LN_IRQ_TOP = LINE_TOP - 3          ; 64
SPLIT_TOP = LINE_TOP - 1        ; 66
LN_IRQ_HORIZON = LINE_HORIZON - 3  ; 136
SPLIT_HORIZON = LINE_HORIZON - 1 ; 138
LN_IRQ_HUD = LINE_HUD - 3          ; 208
SPLIT_HUD = LINE_HUD - 1        ; 210

irq_init:
    lda #LN_IRQ_TOP
    sta $d012
    lda #<irq_top
    sta $fffe
    lda #>irq_top
    sta $ffff
    lda #1
    sta $d01a
    lda #$ff
    sta $d019
    rts

; M2.4i: the next handlers come from vec_hz / vec_hud (src/pace.asm): the 1 MHz ones below, or
; the turbo ones at the end of this file. A flip is taken only when `pace` frames (2 half, 1 full)
; have passed since the last one (fr_since counts the frames, saturating); the flip also sets
; pass_go, which starts the next pass in half mode. All of this is before the raster wait.
irq_top:
    pha
    stx irq_x
    lda #LN_IRQ_HORIZON
    sta $d012
    lda vec_hz
    sta $fffe
    lda vec_hz+1
    sta $ffff
    lda fr_since
    cmp #$80
    bcs it_fs
    inc fr_since
it_fs:
    lda flip_req
    beq it_keep
    lda fr_since
    cmp pace
    bcc it_keep
    lda pend_d018
    sta view_d018
    lda #0
    sta flip_req
    sta fr_since
    lda #1
    sta pass_go
it_keep:
    ldx #SKY_COLOR
    lda #SPLIT_TOP-1
it_wait:
    cmp $d012
    bcs it_wait             ; loops while SPLIT_TOP-1 >= raster line
    stx $d021
    ; $d018 (view screen and charset) in the same window as in irq_horizon: after the last
    ; g-access of SPLIT_TOP. Written earlier, the last lines of row 1 would show its blanks
    ; ($20) with the view charset: a white line above the view.
    lda turbo_on
    bne it_turbo
    ldx #8                  ; 1 MHz: 4+2+2+39+4+4 = 55 cycles after the $d021 write (estimate)
it_delay:
    dex
    bne it_delay
    lda view_d018
    sta $d018
    jmp irq_done
it_turbo:
    ldx view_d018           ; turbo: poll for the next line, see irq_horizon_t
    lda #SPLIT_TOP
it_wait2:
    cmp $d012
    bcs it_wait2
    stx $d018
    jmp irq_done_t          ; M2.7: turbo exit (acknowledge read back)

irq_horizon:
    pha
    stx irq_x
    lda #LN_IRQ_HUD
    sta $d012
    lda vec_hud             ; irq_hud or irq_hud_t (before the raster wait: no timing effect)
    sta $fffe
    lda vec_hud+1
    sta $ffff
    lda view_d018           ; view screen, flipped charset (bottom half)
    eor #D018_FLIP
    sta ih_d018
    ldx #GROUND_COLOR
    lda #SPLIT_HORIZON-1
ih_wait:
    cmp $d012
    bcs ih_wait
    stx $d021               ; cycle 7-13 of line SPLIT_HORIZON (estimate)
    ; The charset bits of $d018 act at the next g-access, so the write must
    ; land after the last g-access of SPLIT_HORIZON (cycle 55) and before the
    ; first of the next line (cycle 16): window cycle 56 of SPLIT_HORIZON to
    ; cycle 11 of the line after (a badline: its c-accesses start at 15, the
    ; CPU would stall on a read from cycle 12). Delay 2+44+4+4 = 54 cycles
    ; after the $d021 write: write at cycle 61-67 (estimate), centre of the
    ; window. The screen bits are unchanged (same view screen).
    ldx #9
ih_delay:
    dex
    bne ih_delay            ; 9 turns x 5 - 1 = 44 cycles
    lda ih_d018
    sta $d018
    jmp irq_done

ih_d018:
    .byte 0

irq_hud:
    pha
    stx irq_x
    lda #LN_IRQ_TOP
    sta $d012
    lda #<irq_top
    sta $fffe
    lda #>irq_top
    sta $ffff
    ldx #HUD_COLOR
    lda #SPLIT_HUD-1
iu_wait:
    cmp $d012
    bcs iu_wait
    stx $d021
    ; $d018 (HUD screen, normal charset) in the same window as in irq_horizon:
    ; after the last g-access of SPLIT_HUD (the last pixel line of view row 19,
    ; drawn with the flipped charset) and before the first of the HUD row.
    ; Delay 2+44+2+2+4 = 54 cycles after the $d021 write (estimate: cycle 61-67).
    ldx #9
iu_delay:
    dex
    bne iu_delay
    nop
    lda #D018_HUD
    sta $d018
hud_tail:
    lda speed_req           ; F3: change the CPU speed here, after the last split of the frame,
    beq ht_no_speed         ; so speed and handlers always match (src/pace.asm)
    jsr speed_apply
ht_no_speed:
    inc frame_count
    ; 50 Hz logic ticks: every frame on PAL, 5 of 6 frames on NTSC. The main
    ; loop counts ticks_in against its own ticks_out (main.asm).
    lda video_ntsc
    beq irq_tick
    inc ntsc_frame
    lda ntsc_frame
    cmp #6
    bne irq_tick
    lda #0
    sta ntsc_frame
    beq irq_done        ; always taken: this NTSC frame has no tick
irq_tick:
    lda #$ff                ; joystick sample of the new tick (src/input.asm)
    sta $dc00
    ldx ticks_in
    inx
    txa
    and #$0f
    tax
    lda $dc00
    sta joy_buf,x
    lda kb_row              ; scan_keys may be reading its keyboard row right now
    sta $dc00
    inc ticks_in

irq_done:
    lda #$ff
    sta $d019
    ldx irq_x
    pla
    rti

; M2.4i turbo handlers (used when turbo_check measured a real speed-up, src/pace.asm). The delay
; loops of the 1 MHz handlers above are counted in cycles of a 1 MHz CPU, so here the $d018 write
; waits for the raster to reach the NEXT line instead: the poll sees the new line within about
; 2 cycles (1 MHz units) of its start, so the write lands at cycle ~1-6 of that line, inside the
; window (cycle 56 of the split line to cycle 11 of the next). $d021 uses the same poll as before.
irq_horizon_t:
    pha
    stx irq_x
    lda #LN_IRQ_HUD
    sta $d012
    lda vec_hud
    sta $fffe
    lda vec_hud+1
    sta $ffff
    lda view_d018
    eor #D018_FLIP
    sta ih_d018
    ldx #GROUND_COLOR
    lda #SPLIT_HORIZON-1
iht_wait:
    cmp $d012
    bcs iht_wait
    stx $d021
    ldx ih_d018
    lda #SPLIT_HORIZON
iht_wait2:
    cmp $d012
    bcs iht_wait2           ; loops while SPLIT_HORIZON >= raster line
    stx $d018
    jmp irq_done_t

irq_hud_t:
    pha
    stx irq_x
    lda #LN_IRQ_TOP
    sta $d012
    lda #<irq_top
    sta $fffe
    lda #>irq_top
    sta $ffff
    ldx #HUD_COLOR
    lda #SPLIT_HUD-1
iut_wait:
    cmp $d012
    bcs iut_wait
    stx $d021
    ldx #D018_HUD
    lda #SPLIT_HUD
iut_wait2:
    cmp $d012
    bcs iut_wait2
    stx $d018
    ; falls through into hud_tail_t

; M2.7 turbo tail of the HUD interrupt: the same work as hud_tail / irq_tick / irq_done above, with two
; changes for a fast CPU (every I/O access takes at least one 1 MHz bus slot, whatever the CPU speed,
; but the instructions between two accesses take almost no time at 12-64 MHz):
;  * joystick: after $dc00 = $ff the port lines need time to rise (the keyboard column the main loop
;    may have driven low); the port is read four times and the bytes are ORed (active low: a line counts
;    as pressed only when it reads low every time), so a line that has not risen yet cannot show a press;
;  * acknowledge: $d019 is read back after the write, so the VIC has dropped its interrupt line before
;    RTI re-enables interrupts (no second entry into the same handler within the raster line).
hud_tail_t:
    lda speed_req
    beq htt_no_speed
    jsr speed_apply
htt_no_speed:
    inc frame_count
    lda video_ntsc
    beq irq_tick_t
    inc ntsc_frame
    lda ntsc_frame
    cmp #6
    bne irq_tick_t
    lda #0
    sta ntsc_frame
    beq irq_done_t          ; always taken: this NTSC frame has no tick
irq_tick_t:
    lda #$ff
    sta $dc00
    ldx ticks_in
    inx
    txa
    and #$0f
    tax
    lda $dc00
    ora $dc00
    ora $dc00
    ora $dc00
    sta joy_buf,x
    lda kb_row              ; scan_keys may be reading its keyboard row right now
    sta $dc00
    inc ticks_in
irq_done_t:
    lda #$ff
    sta $d019
    lda $d019               ; read back: the acknowledge has reached the VIC
    ldx irq_x
    pla
    rti

irq_x:
    .byte 0
