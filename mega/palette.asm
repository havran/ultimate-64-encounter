; A palette for every mood, sent to the Ultimate through its command interface: control target 4, command
; $52 (SET_PALETTE), 48 bytes red, green, blue. It changes only the running picture; a reset of the C64 brings
; the normal colours back. See "Control Target" in the Ultimate's documentation.

UCI     = $df1c         ; write: 1 send, 2 reply read, 4 abort; read: bit 7 data, 6 status text, 5-4 state, 0 busy
UCIID   = $df1d         ; reads $c9; write: the command
UCIDATA = $df1e
UCISTAT = $df1f

; the palette of this mood; carry set: it did not work
setpal  lda UCIID
        cmp #$c9
        bne sp_no
        ldx #$31                ; wait until it is idle
        ldy #0
        jsr sp_wait
        bcs sp_stop
        ldx mood
        ldy palofs,x
        lda #4
        sta UCIID
        lda #$52
        sta UCIID
        ldx #48
-       lda PALS,y
        sta UCIID
        iny
        dex
        bne -
        lda #1
        sta UCI
        ldx #$30                ; wait while it works on it
        ldy #$10
        jsr sp_not
        bcs sp_stop
        ldy UCISTAT             ; "00,OK"
-       bit UCI
        bpl +
        lda UCIDATA
        jmp -
+       bvc +
        lda UCISTAT
        jmp -
+       lda #2
        sta UCI
        cpy #"0"
        bne sp_no
        clc
        rts
sp_stop lda #4
        sta UCI
sp_no   sec
        rts

; wait until the bits X of the state are Y / are not Y; carry set: not within some 0.2 seconds
sp_wait lda #$f0                ; beq
        bne +
sp_not  lda #$d0                ; bne
+       sta sp_if
        stx sp_and + 1
        sty sp_cmp + 1
        ldx #0
        ldy #0
sp_look lda UCI
sp_and  and #0
sp_cmp  cmp #0
sp_if   beq +
        inx
        bne sp_look
        iny
        bne sp_look
        sec
        rts
+       clc
        rts

palofs  .byte 0, 48, 96, 144
PALS    .binary "scene_pal.bin"
MATT    = PALS + 4 * 48         ; 8 * step of the fog + shade -> colour number
        .cerror * - MATT != 21 * 8, "scene_pal.bin has another size"
