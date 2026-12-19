; The screen before the game: ordinary text, so it is steady at any speed, until 64 MHz is really there.
; The Ultimate turns the turbo on only some seconds after a program starts; the picture of scene.asm
; would be garbage until then. The loop that is timed with a CIA comes from our own c64hover
; (mega/start.asm, MIT).
;
; It lies where the line tables are made afterwards, so it takes no memory; it runs once. In zero page it
; only uses src and dst.

STEADY  = 25            ; measurements in a row that must be right: half a second
STARTS  = 150           ; ... and it starts by itself
PATIENT = 130           ; ... wrong ones before it says what to set (at 1 MHz about 8 s)
TSCREEN = $0400

; the time of 41 090 CPU cycles: ld_t = CIA cycles. 1 MHz 41 000, 48 MHz 870, 64 MHz 650
ld_time lda #$8f                ; asked for again each time: the setting may have changed
        sta $d031
        lda #1
        sta $d030
        lda #$ff
        sta $dd04
        sta $dd05
        lda #$11                ; load, go
        sta $dd0e
        ldx #0
        ldy #32
-       dex
        bne -
        dey
        bne -
        lda #0
        sta $dd0e
        .cerror (>*) != (>ld_time), "the loop crosses a page"
        lda $dd04
        eor #$ff
        sta ld_t
        lda $dd05
        eor #$ff
        sta ld_t + 1
        rts

lead    lda $dd02               ; VIC bank 0: the text screen and the ROM's characters
        ora #3
        sta $dd02
        lda $dd00
        ora #3
        sta $dd00
        lda #$15
        sta $d018
        lda #$c8
        sta $d016
        lda #0
        sta $d020
        sta $d021
        ldx #0
-       lda #$20
        .for p = 0, p < 4, p += 1
        sta TSCREEN + 256 * p,x
        .next
        inx
        bne -
        ldx #LD_ROWS * 40 / 2   ; the little picture: blocks in colours
-       lda #$a0
        sta TSCREEN + 40 * LD_TOP - 1,x
        sta TSCREEN + 40 * LD_TOP + LD_ROWS * 20 - 1,x
        lda ld_pic - 1,x
        sta $d800 + 40 * LD_TOP - 1,x
        lda ld_pic + LD_ROWS * 20 - 1,x
        sta $d800 + 40 * LD_TOP + LD_ROWS * 20 - 1,x
        dex
        bne -
        .for t in ld_title, ld_kind, ld_cpu, ld_wait, ld_joy, ld_keys
        ldx #t - ld_texts
        jsr ld_print
        .next
        ldx #ld_pal - ld_texts
        lda ntsc
        beq +
        ldx #ld_ntsc - ld_texts
+       jsr ld_print
        jsr ld_line
        lda #$1b
        sta $d011

ld_loop jsr ld_line             ; below the text: no bad lines while measuring
        jsr ld_time
        jsr ld_show
        lda ld_t                ; 64 MHz?
        cmp #<800
        lda ld_t + 1
        sbc #>800
        bcs ld_slow
        inc ld_good
        lda ld_good
        cmp #STARTS
        bcs ld_done
        cmp #STEADY
        bcc ld_loop
        bne +
        .for t in ld_on, ld_none1, ld_none2
        ldx #t - ld_texts
        jsr ld_print
        .next
+       lda $dc00               ; fire
        and #16
        beq ld_done
        lda #$7f                ; SPACE
        sta $dc00
        ldx #0                  ; (time for the keyboard's lines)
-       dex
        bne -
        lda $dc01
        ldx #$ff
        stx $dc00
        and #16
        beq ld_done
        jmp ld_loop
ld_done jsr ld_line
        lda #$0b                ; dark until the first picture is ready
        sta $d011
        rts

ld_slow lda ld_good             ; gone again?
        cmp #STEADY
        lda #0
        sta ld_good
        bcc +
        sta ld_bad
        ldx #ld_wait - ld_texts
        jsr ld_print
+       lda ld_bad
        cmp #PATIENT
        beq ld_next
        inc ld_bad
        cmp #PATIENT - 1
        bne ld_next
        .for t in ld_no, ld_set1, ld_set2
        ldx #t - ld_texts
        jsr ld_print
        .next
ld_next jmp ld_loop

; wait for the start of raster line 251, the first one below the text
ld_line lda #251
-       cmp $d012
        beq -
-       cmp $d012
        bne -
        rts

; the speed in MHz: 41 730 / ld_t, rounded (the Ultimate's 64 are 63 times the C64's clock)
ld_show lda ld_t + 1
        lsr
        tax
        lda ld_t
        ror
        clc
        adc #<41730
        sta src
        txa
        adc #>41730
        sta src + 1
        ldx #$ff
-       inx
        lda src
        sec
        sbc ld_t
        sta src
        lda src + 1
        sbc ld_t + 1
        sta src + 1
        bcs -
        txa
        ldx #$20                ; tens
        cmp #10
        bcc ld_ones
        ldx #$2f
        sec
-       inx
        sbc #10
        bcs -
        adc #10
ld_ones stx TSCREEN + 40 * LD_CPUROW + LD_CPUCOL
        ora #$30
        sta TSCREEN + 40 * LD_CPUROW + LD_CPUCOL + 1
        rts

; text X of the list: place, colour, address of the characters, which end with $ff
ld_print lda ld_texts,x
        sta dst
        sta src
        lda ld_texts + 1,x
        sta dst + 1
        eor #>(TSCREEN ^ $d800)
        sta src + 1
        lda ld_texts + 2,x
        sta ld_col + 1
        lda ld_texts + 3,x
        sta ld_from + 1
        lda ld_texts + 4,x
        sta ld_from + 2
        ldy #0
ld_from lda $ffff,y
        bmi +
        sta (dst),y
ld_col  lda #0
        sta (src),y
        iny
        bne ld_from
+       rts

LD_TOP  = 2
LD_ROWS = 8
LD_CPUROW = 15
LD_CPUCOL = 21
ld_t    .word 0
ld_good .byte 0
ld_bad  .byte 0

ldtext  .macro                  ; row, column, colour, text
        .word TSCREEN + 40 * (\1) + (\2)
        .byte \3
        .word txt
        .section ldchars
txt     .text \4, $ff
        .send
        .endm

        .enc "screen"
ld_texts
ld_title #ldtext 11, 9, 1, "ultimate 64 encounter"
ld_kind #ldtext 12, 11, 12, "megacolour 64 mhz"
ld_cpu  #ldtext LD_CPUROW, 11, 15, "processor    mhz"
ld_wait #ldtext 17, 3, 7, "    waiting for the turbo ...     "
ld_on   #ldtext 17, 3, 13, "   the turbo is on. fire starts   "
ld_no   #ldtext 17, 3, 10, "no 64 mhz yet. ultimate's menu:   "
ld_set1 #ldtext 18, 3, 15, "u64 specific settings,"
ld_set2 #ldtext 19, 3, 15, "turbo control: u64 turbo registers"
ld_none1 #ldtext 18, 3, 0, "                      "
ld_none2 #ldtext 19, 3, 0, "                                  "
ld_joy  #ldtext 21, 3, 12, "joystick in port 2: walk and turn"
ld_keys #ldtext 22, 3, 12, "fire: next landscape  space: clouds"
ld_pal  #ldtext 24, 36, 11, "pal"
ld_ntsc #ldtext 24, 35, 11, "ntsc"
        .cerror * - ld_texts > 256, "too many texts"
        .dsection ldchars

        .enc "ldcolours"        ; a character is a colour
        .cdef "09", 0
        .cdef "af", 10
ld_pic  .text "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
        .text "eeee111eee00bbccff1eeeeeeeeeeeee11111eee"
        .text "eeffffffee00bbccff1eeeeeeeeeeefffffffffe"
        .text "eeeeeeeeee00bbccff1eeeee0bcf1eeeeeeeeeee"
        .text "88bcf9eeee00bbccff1889990bcf1988899bcfee"
        .text "33bcf3333300bbccff1333330bcf1333333bcf33"
        .text "555555555500bbccff1555550bcf155555555555"
        .text "555555555500bbccff1555555555555555555555"
        .enc "none"
        .cerror * - ld_pic != LD_ROWS * 40, "another size"
