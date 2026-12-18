; PAL/NTSC: detection, the 50 Hz logic tick and the HUD label.
; PAL C64: 312 raster lines, 50 frames a second. NTSC: 263 lines (old NTSC
; 262), 60 frames a second. Game logic runs 50 ticks a second on both: on NTSC
; every 6th frame skips the logic step, so speeds and timers are the same.
; Raster IRQ lines must exist on both: keep them below 262 (the display window,
; lines 51-250, is the same on PAL and NTSC).

; Out: video_ntsc = 0 PAL, 1 NTSC. Call with interrupts off.
; Waits for the raster counter to wrap to 0; A then holds the low byte of the
; last line: PAL $37 (311), NTSC $06 (262) or $05 (old NTSC, 261).
detect_video:
vd_line:
    lda $d012
vd_same:
    cmp $d012
    beq vd_same
    bmi vd_line
    ldx #0
    cmp #$20
    bcs vd_store
    inx
vd_store:
    stx video_ntsc
    rts

; The 50 Hz tick itself is counted in irq_hud (src/irq.asm): ticks_in grows
; once per logic tick, the main loop runs update_player once per pending tick.

; "PAL" or "NTSC" at the right of the title row.
VIDEO_LABEL_POS = 0*40+35

draw_video_label:
    ldx #3
dvl_loop:
    lda video_ntsc
    beq dvl_pal
    lda ntsc_text,x
    jmp dvl_store
dvl_pal:
    lda pal_text,x
dvl_store:
    sta SCREEN+VIDEO_LABEL_POS,x
    lda #7              ; below 8: hires cell in multicolour mode
    sta COLOR+VIDEO_LABEL_POS,x
    dex
    bpl dvl_loop
    rts

; screen codes
pal_text:
    .byte 16, 1, 12, 32
ntsc_text:
    .byte 14, 20, 19, 3

video_ntsc:
    .byte 0
ntsc_frame:
    .byte 0
