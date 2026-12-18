; Raster IRQ chain: top (sky colour) -> horizon (ground colour) -> HUD
; (panel colour, frame tick). Three splits per frame; the main loop runs
; after the HUD split, when frame_flag goes non-zero.

irq_init:
    lda #LINE_TOP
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
    lda #SKY_COLOR
    sta $d021
    lda #LINE_HORIZON
    sta $d012
    lda #<irq_horizon
    sta $fffe
    lda #>irq_horizon
    sta $ffff
    jmp irq_done

irq_horizon:
    pha
    lda #GROUND_COLOR
    sta $d021
    lda #LINE_HUD
    sta $d012
    lda #<irq_hud
    sta $fffe
    lda #>irq_hud
    sta $ffff
    jmp irq_done

irq_hud:
    pha
    lda #HUD_COLOR
    sta $d021
    lda #LINE_TOP
    sta $d012
    lda #<irq_top
    sta $fffe
    lda #>irq_top
    sta $ffff
    inc frame_count
    lda #1
    sta frame_flag

irq_done:
    lda #$ff
    sta $d019
    pla
    rti
