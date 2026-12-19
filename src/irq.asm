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

irq_top:
    pha
    stx irq_x
    lda #LN_IRQ_HORIZON
    sta $d012
    lda #<irq_horizon
    sta $fffe
    lda #>irq_horizon
    sta $ffff
    lda flip_req
    beq it_keep
    lda pend_d018
    sta view_d018
    lda #0
    sta flip_req
it_keep:
    lda view_d018
    sta $d018
    ldx #SKY_COLOR
    lda #SPLIT_TOP-1
it_wait:
    cmp $d012
    bcs it_wait             ; loops while SPLIT_TOP-1 >= raster line
    stx $d021
    jmp irq_done

irq_horizon:
    pha
    stx irq_x
    lda #LN_IRQ_HUD
    sta $d012
    lda #<irq_hud
    sta $fffe
    lda #>irq_hud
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
    inc ticks_in

irq_done:
    lda #$ff
    sta $d019
    ldx irq_x
    pla
    rti

irq_x:
    .byte 0
