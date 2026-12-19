; 64 MHz test scene: 160 x 144 pixels, every one in any of the 16 colours, 50 / 60 pictures a second.
; Only for the C64 Ultimate / Ultimate 64 Elite-II at 64 MHz; 64tass source (not X64 IDE).
;
; The CPU writes the border colour in step with the raster beam. The lock to the raster, the delay
; macros and the 63 cycles for 8 hires pixels come from our own c64hover (mega/hires.asm, MIT).
; New here: no picture is stored. A line is one of some 50 patterns of 160 colour numbers, and
; every line has its own table of 128 colours (see gen_scene.py). The patterns of the next picture
; are built while the beam is outside the picture: one for each pillar and an empty one, then copies of
; them with hills, clouds, sun and stars for the 34 lines that show some.
;
; There are four moods, meant for different kinds of levels: day, sunset, night, dawn.
;
; It turns by itself; a joystick in port 2 takes over: left / right turn, fire = the next mood,
; down = stop the clouds, up = let them drift.
;
; Build:  python -I mega/gen_scene.py
;         64tass -a -q mega/scene.asm -o build/scene.prg -l build/scene.lbl

        * = $0801
        .word (+), 10
        .byte $9e
        .text "2061"
        .byte 0
+       .word 0

tab     = $10           ; 2: colour table of the line
lcnt    = $12           ; line of the picture
mood    = $13           ; 0..3
phase   = $15           ; 0..15: the picture that many cycles earlier
vec     = $16           ; 2
head    = $18           ; heading 0..255
manual  = $19           ; not 0: the joystick has been used
oldjoy  = $1a
n       = $1b           ; pillars in the list
j       = $1c           ; pattern being built
i       = $1d           ; pillar being drawn
src     = $1e           ; 2
dst     = $20           ; 2
lev     = $22
acc     = $23           ; 2: shade position, 8.8
step    = $25
base    = $26
right   = $27
tmp     = $28
cur     = $29
ntsc    = $2a           ; 0 PAL, 1 NTSC
frames  = $2b           ; 2: pictures shown
work    = $2d           ; 2: raster line at which the next picture was ready (largest since up / down was pressed)
late    = $2f           ; pictures that were not ready in time
stopped = $30           ; not 0: the clouds stand
cutting = $31           ; not 0: the mood has changed, this picture may be late
gl      = $32           ; the line being made
kp      = $33           ; 2: the colours of this mood: pairs of the pillars
ks      = $35           ; 2: ... and the shares
thr     = $3a           ; 4: the dither thresholds of the line
pa      = $3e           ; first colour (low nibble)
pb      = $3f           ; second colour
share   = $40
dofs    = $41           ; place in the line's table
msrc    = $42           ; material
drift   = $43           ; 2: pixels the clouds have moved, 0..1023
dwait   = $45           ; frames until they move again
back    = $47           ; its sky or ground
view    = $48           ; 2: ring pixel at the left edge, 4 * heading
hp      = $4a           ; 2: hills from there on
row     = $4c
tlist   = $4d           ; 2: list of the things in a line
cnt     = $4f
place   = $50           ; 2: where one starts on the screen
stop    = $52           ; ... and the first pixel behind it
colour  = $53
npp     = $54           ; 2: dot classes, so that Y = x gives the pillar's own place

LINES   = 144
HALF    = 72
TOPLINE = 78            ; raster line of the first picture line
LINECYC = 3969          ; CPU cycles of a PAL line: 63 * 63 (NTSC 65 * 63: 126 = 18 delay rounds more)
X0WAIT  = 1030          ; from the start of line TOPLINE (about) to the slide
LINEWAIT = LINECYC - 2520 - 704
MOODS   = 4
MATS    = 25            ; pillar materials
HILL    = 4 * (1 + MATS) ; colour numbers behind those: hills lit, dark, clouds, sun, stars
STARS   = 2 * MATS + 5  ; places in the record of a mood (pairs, shares, hills .. sun, then these)
SKY     = 2 * MATS + 6
KEYLEN  = 64
HILLS   = 12            ; lines with hills
ROWS    = 22            ; lines with clouds, sun, stars

TABLES  = $2000         ; the colours of every line, 128 bytes each
LISTS   = $6800
DAY     = $9c00
SKYDATA = DAY + MOODS * KEYLEN   ; a page boundary: hills, ring of 1024 + 160
THINGS  = SKYDATA + $500 ; low, high bytes of the lists (from here), the lines, the lists
SKYP    = $b000         ; the patterns of those lines, a page each
EL      = $cd00         ; the list of the picture being built, 16 bytes a field
ER      = $cd10
EH      = $cd20
EB      = $cd30
ES      = $cd40
EA0     = $cd50
EA1     = $cd60
LEVEL   = $ce00         ; half height -> pattern
PATNO   = $cf00         ; page of the pattern of every line
PATS    = $e000         ; at most 17 patterns of pillars, a page each
HILLP   = $f100         ; the patterns of the lines with hills, from the horizon up

; exactly \1 cycles (11 .. 1786), X = 0 afterwards
delay   .macro
        n = (\1 - 3) / 7
        r = \1 - 7 * n - 1      ; 2 .. 8
        ldx #n
top     dex
        nop
        bne top
        .cerror (>top) != (>*), "the delay loop crosses a page"
        .if r == 2
        nop
        .elsif r == 3
        bit $00
        .elsif r == 4
        .fill 2, $ea
        .elsif r == 5
        nop
        bit $00
        .elsif r == 6
        .fill 3, $ea
        .elsif r == 7
        .fill 2, $ea
        bit $00
        .else
        .fill 4, $ea
        .fi
        .endm

longdelay .macro
        #delay (\1) / 3
        #delay (\1) / 3
        #delay (\1) - 2 * ((\1) / 3)
        .endm

start   sei
        .cerror start != $080d, "entry point moved"
        cld
        ldx #$ff
        txs
        lda #$35                ; all RAM except I/O
        sta $01
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        sta $d015
        ldx #lcnt
-       sta 0,x
        inx
        cpx #$58
        bne -
        lda #$e0                ; joystick lines in
        sta $dc02
        lda #0
        sta $dc03
        lda #8
        sta phase
        lda #<rtionly
        sta $fffa
        sta $fffe
        lda #>rtionly
        sta $fffb
        sta $ffff
        lda #$0b                ; DEN = 0: border all over the screen, no bad lines
        sta $d011

        ; PAL or NTSC: the last raster line is 311 or 262
-       lda $d011
        bpl -
        ldx #0
-       lda $d012
        cmp #8
        bcc +
        ldx #$ff                ; a line after 263: PAL
+       lda $d011
        bmi -
        inx                     ; 0 PAL, 1 NTSC
        stx ntsc
        txa
        beq +
        .for w in lk1, lk2, lk3, lk4, lk5
        lda w + 1
        clc
        adc #18
        sta w + 1
        .next
+
        lda #$8f                ; the Ultimate's 64 MHz
        sta $d031
        lda #1
        sta $d030
        jsr newmood
        jsr build
        jmp frame

; ------------------------------------------------------------ one picture
        .align 256              ; the delay loops may not cross a page
frame   lda #>slide
        sta vec + 1
        lda phase
        and #15
        clc
        adc #<slide
        sta vec
        lda #0
        sta lcnt
        tax
        jsr setrow

        ; lock: find the start of line TOPLINE - 4, then look again in the next three lines,
        ; 4, 2 and 1 cycles earlier each, and wait that much longer when the line has not begun yet
        ldy #TOPLINE - 5
-       lda $d011
        bmi -
        cpy $d012
        bne -
        iny
-       cpy $d012
        bne -
lk1     #longdelay LINECYC - 12
        iny
        cpy $d012
        beq +                   ; 3 if it has begun, 2 + 5 if not
        nop
        bit $00
+
lk2     #longdelay LINECYC - 11
        iny
        cpy $d012
        beq +
        bit $00
+
lk3     #longdelay LINECYC - 10
        iny
        cpy $d012
        beq +
        nop
+
lk4     #longdelay LINECYC + X0WAIT
        jmp (vec)

; after the last line
shown   inc frames
        bne +
        inc frames + 1
+       jsr control
        jsr drifting
        jsr build
        lda cutting
        bne sh_cut
        ; how long that took: the raster line now, counted from the picture's end
        lda $d011
        asl
        lda $d012
        bcs late1               ; line 256 and on
        cmp #TOPLINE + LINES
        bcs early               ; still under the picture, above line 256
        cmp #TOPLINE - 6        ; the top of the next frame
        bcc late2
        inc late
late2   ldx #2
        bne +
late1   ldx #1
        bne +
early   ldx #0
+       cpx work + 1
        bcc sh_x
        bne +
        cmp work
        bcc sh_x
+       sta work
        stx work + 1
sh_cut  lda #0                  ; a cut to another mood: one or two black pictures, not counted
        sta cutting
sh_x    jmp frame

rtionly rti

; ------------------------------------------------------------ joystick, or turn by itself
control lda $dc00
        eor #$1f
        and #$1f
        tax
        beq idle
        ldy #1
        sty manual
        and #4
        beq +
        dec head
+       txa
        and #8
        beq +
        inc head
+       lda oldjoy              ; what was not pressed the last time
        eor #$1f
        stx oldjoy
        and oldjoy
        tax
        and #16
        beq +
        txa                     ; fire: the next mood
        pha
        ldx mood
        inx
        cpx #MOODS
        bcc ct_mood
        ldx #0
ct_mood stx mood
        jsr newmood
        pla
        tax
+       txa
        and #3
        beq +
        and #2                  ; down: stop the clouds, up: go on
        sta stopped
        lda #0                  ; the counters start again
        sta work
        sta work + 1
        sta late
+       rts
idle    sta oldjoy
        lda manual
        bne +
        inc head
+       rts

; ------------------------------------------------------------ the clouds
drifting lda stopped
        bne dr_x
        dec dwait               ; a pixel in 16 frames
        bpl dr_x
        lda #15
        sta dwait
        inc drift
        bne dr_x
        ldx drift + 1
        inx
        txa
        and #3
        sta drift + 1
dr_x    rts

; ------------------------------------------------------------ the line tables of a mood
newmood lda mood
        lsr
        ror
        ror                     ; * 64, carry clear
        and #$c0
        sta kp
        clc
        adc #MATS
        sta ks
        lda #>DAY
        sta kp + 1
        sta ks + 1
        inc cutting
        lda #LINES - 1
        sta gl
gl_line ldx gl
        lda tablo,x
        sta dst
        lda tabhi,x
        sta dst + 1
        txa
        and #3
        asl
        asl
        tax
        .for b = 0, b < 4, b += 1
        lda bayer + b,x
        sta thr + b
        .next
        ldy #SKY
        lda gl
        cmp #HALF
        bcc +
        iny                     ; the ground
+       lda (kp),y
        sta back
        ldy #0
        jsr same4
        sty dofs
        lda #0
        sta msrc
-       ldy msrc
        jsr put4
        inc msrc
        lda msrc
        cmp #MATS
        bne -
        lda #2 * MATS           ; hills, clouds, sun, stars
        sta msrc
-       ldy msrc
        lda (kp),y
        cpy #STARS
        bne +
        tax                     ; no stars: the sky
        bne +
        lda back
+       ldy dofs
        jsr same4
        sty dofs
        inc msrc
        lda msrc
        cmp #STARS + 1
        bne -
        dec gl
        lda gl
        cmp #$ff
        bne gl_line
        rts

same4   .for b = 0, b < 4, b += 1
        sta (dst),y
        iny
        .next
        rts

bayer   .byte 1, 9, 3, 11, 13, 5, 15, 7, 4, 12, 2, 10, 16, 8, 14, 6

; the four colours of material Y
put4    lda (kp),y
        sta pa                  ; (the VIC takes the low nibble)
        lsr
        lsr
        lsr
        lsr
        sta pb
        lda (ks),y
        sta share
        ldy dofs
        .for b = 0, b < 4, b += 1
        lda share
        cmp thr + b
        lda pa
        bcc +
        lda pb
+       sta (dst),y
        iny
        .next
        sty dofs
        rts

; ------------------------------------------------------------ patterns of the next picture
build   ldx head
        lda LISTS,x
        sta src
        lda LISTS + 256,x
        clc
        adc #>LISTS
        sta src + 1
        ldy #0
        lda (src),y
        sta n
        ldx #0
        cpx n
        beq bd_none
-       .for f in EL, ER, EH, EB, ES, EA0, EA1
        iny
        lda (src),y
        sta f,x
        .next
        inx
        cpx n
        bne -
bd_none lda #0
        sta dst
        sta j
bd_pat  lda j
        clc
        adc #>PATS
        sta dst + 1
        ldy #0                  ; sky / ground
-       tya
        and #3
        sta (dst),y
        iny
        cpy #160
        bne -
        ldx j
        cpx n
        beq bd_lines            ; the last one stays empty
        lda EH,x
        sta lev
        ldx #0                  ; every pillar at least as high as this one, far to near
bd_pil  lda EH,x
        cmp lev
        bcc bd_next
        lda EA0,x
        sta acc
        lda EA1,x
        sta acc + 1
        lda ES,x
        sta step
        lda EB,x                ; the first dot class is in bits 0 and 1
        and #$fc
        sta base
        eor EB,x
        sec
        sbc EL,x                ; the dots stick to the pillar: class number = x - left + first
        sta npp
        lda #>classes
        sbc #0
        sta npp + 1
        lda ER,x
        sta right
        ldy EL,x
bd_px   lda acc + 1
        cmp #4
        bcc +
        lda #4
+       asl
        asl
        adc base                ; (carry is clear)
        ora (npp),y
        sta (dst),y
        lda acc
        clc
        adc step
        sta acc
        bcc +
        inc acc + 1
+       cpy right
        beq bd_next
        iny
        bne bd_px
bd_next inx
        cpx n
        bne bd_pil
        inc j
        jmp bd_pat

bd_lines                        ; which pattern every line shows
        lda #$ff
        ldx #HALF
-       sta LEVEL,x
        dex
        bne -
        ldx #0
        cpx n
        beq +
-       ldy EH,x
        txa
        sta LEVEL,y
        inx
        cpx n
        bne -
+       lda n
        sta cur
        lda #0
        sta tmp                 ; line in the upper half
        ldx #HALF
bd_ln   lda LEVEL,x
        bmi +
        sta cur
+       lda cur
        clc
        adc #>PATS
        ldy tmp
        sta PATNO,y
        sta PATNO + HALF - 1,x
        inc tmp
        dex
        bne bd_ln

; ------------------------------------------------------------ copies with hills, clouds, sun, stars
        lda head
        asl
        asl
        sta view
        sta hp
        lda #0
        sta src
        sta dst
        lda head
        .fill 6, $4a            ; lsr: / 64
        sta view + 1
        clc
        adc #>SKYDATA
        sta hp + 1
        lda #1                  ; lines above the horizon
        sta row
hl_row  lda #HALF
        sec
        sbc row
        tax
        lda PATNO,x
        sta src + 1
        lda row
        clc
        adc #>(HILLP - $100)
        sta dst + 1
        sta PATNO,x
        ldy #159
hl_px   lda (src),y
        cmp #4
        bcs hl_put              ; a pillar
        lda (hp),y              ; height, bit 7: the dark side
        and #$7f
        cmp row
        lda #0
        bcc hl_put
        lda (hp),y
        asl
        lda #HILL / 4
        adc #0                  ; (carry: dark)
        asl
        asl
hl_put  sta (dst),y
        dey
        cpy #$ff
        bne hl_px
        inc row
        lda row
        cmp #HILLS + 1
        bne hl_row

        ldx #0
sk_row  stx row
        ldy THINGS + 2 * ROWS,x ; the line
        lda PATNO,y
        sta src + 1
        txa
        clc
        adc #>SKYP
        sta dst + 1
        sta PATNO,y
        ldy #159
-       lda (src),y
        sta (dst),y
        dey
        cpy #$ff
        bne -
        lda THINGS,x
        sta tlist
        lda THINGS + ROWS,x
        clc
        adc #>THINGS
        sta tlist + 1
        ldy #0
        lda (tlist),y
        sta cnt
        beq sk_next
sk_one  iny                     ; its place on the ring, from the left edge of the screen
        lda (tlist),y
        sec
        sbc view
        sta place
        iny
        lda (tlist),y
        sbc view + 1
        sta place + 1
        iny
        lda (tlist),y
        sta stop                ; the width for now
        iny
        lda (tlist),y
        sta colour
        iny
        lda (tlist),y
        beq +
        clc                     ; a cloud
        lda place
        adc drift
        sta place
        lda place + 1
        adc drift + 1
        sta place + 1
+       sty tmp
        lda place + 1
        and #3
        beq sk_in
        cmp #3
        bne sk_skip
        lda place               ; it begins left of the screen
        clc
        adc stop
        bcc sk_skip
        beq sk_skip
        sta stop
        ldy #0
        beq sk_px
sk_in   ldy place
        cpy #160
        bcs sk_skip
        tya
        clc
        adc stop
        bcs +
        cmp #160
        bcc sk_end
+       lda #160
sk_end  sta stop
sk_px   lda (dst),y
        cmp #4
        bcs +                   ; something nearer
        lda colour
        sta (dst),y
+       iny
        cpy stop
        bcc sk_px
sk_skip ldy tmp
        dec cnt
        bne sk_one
sk_next ldx row
        inx
        cpx #ROWS
        beq +
        jmp sk_row
+       rts

; ------------------------------------------------------------ the colour table and pattern of line X
; 23 + 640 cycles and the rts
setrow  lda tablo,x             ; 4
        sta tab                 ; 3
        lda tabhi,x             ; 4
        nop                     ; 2
        bit $00                 ; 3
        sta tab + 1             ; 3
        lda PATNO,x             ; 4
        .for b = 0, b < 160, b += 1
        sta line + (b / 4) * 39 + (b & 3) * 10 + 2      ; 4
        .next
        rts

; 16 entries, one cycle apart: cmp #$c9 (2 cycles for 2 bytes), ending in cmp $ea or cmp #$c5 and nop
        .align 256
slide   .fill 16, $c9
        .byte $c5, $ea
        jmp line

        .align 256
tablo   .for y = 0, y < LINES, y += 1
        .byte <(TABLES + y * 128)
        .next
        .align 256
classes .for x = 0, x < 256, x += 1
        .byte x & 3
        .next
tabhi   .for y = 0, y < LINES, y += 1
        .byte >(TABLES + y * 128)
        .next

; ------------------------------------------------------------ one line: 160 pixels, 4 in 63 cycles
        .align 256
line
        .for b = 0, b < 160, b += 1
        ldy PATS + b            ; 4     colour number (the page is patched)
        lda (tab),y             ; 5     the line's colour
        sta $d020               ; 4
        .if (b & 3) == 3
        nop                     ; 2
        .else
        bit $00                 ; 3
        .fi
        .next
        .cerror * - line != 40 * 39, "the code of a line changed its size"
        .fill 4, $ea            ; 8     the last pixel's width
        lda #0                  ; 2
        sta $d020               ; 4
        inc lcnt                ; 5
        ldx lcnt                ; 3
        cpx #LINES              ; 2
        beq line_x              ; 2
        jsr setrow              ; 6 + 23 + 640 + 6
lk5     #delay LINEWAIT
        jmp line                ; 3
line_x  .cerror (>line_x) != (>*), "branch"
        jmp shown

        .cerror * > TABLES, "the code overlaps the tables"
        * = LISTS
        .binary "scene_list.bin"
        .cerror * > DAY, "the lists overlap the day"
        * = DAY
        .binary "scene_day.bin"
        .cerror (<DAY) != 0, "the moods must begin a page"
        .cerror * != SKYDATA || (<SKYDATA) != 0, "the sky is not where it should be"
        .binary "scene_sky.bin"
        .cerror * > SKYP, "the sky overlaps its patterns"
