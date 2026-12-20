; The 64 MHz game: 160 x 122 pixels, every one in any of the 16 colours, 50 / 60 pictures a second.
; Only for the C64 Ultimate / Ultimate 64 Elite-II at 64 MHz; 64tass source (not X64 IDE).
;
; The CPU writes the background colour in step with the raster beam; the text below is the VIC's own. The lock to the raster, the delay
; macros and the 63 cycles for 8 hires pixels come from our own c64hover (mega/hires.asm, MIT).
; New here: no picture is stored. A line is one of some 60 patterns of 160 colour numbers, and
; has one of 28 tables of 128 colours (see gen_scene.py). The patterns of the next picture
; are built while the beam is outside the picture, from the top down to the horizon: a new one where a
; pillar begins or gets wider (their tops are round), then copies of them with hills, clouds, sun and stars
; for the 34 lines that show some.
;
; There are four moods, meant for different kinds of levels: day, sunset, night, dawn.
;
; Joystick in port 2: up / down walk, left / right turn (the normal game's own movement and collisions,
; src/world.asm and src/collide.asm), fire shoots. SPACE: pause. F1: another landscape. The game is in play.asm.
;
; Build:  python -I mega/gen_scene.py
;         64tass -a -q mega/scene.asm -o build/scene.prg -l build/scene.lbl

        * = $0801
        .word (+), 10
        .byte $9e
        .text "2061"
        .byte 0
+       .word 0

tab     = $60           ; 2: colour table of the line
lcnt    = $62           ; line of the picture
mood    = $63           ; 0..3
phase   = $65           ; 0..15: the picture that many cycles earlier
vec     = $66           ; 2
heading = $68           ; 0..255, the fraction is in HEAD_F
oldf1   = $6a           ; F1 the last time: 0 pressed
src     = $6e           ; 2
dst     = $70           ; 2
acc     = $73           ; 2: shade position, 8.8
step    = $75
tmp     = $78
ntsc    = $7a           ; 0 PAL, 1 NTSC
frames  = $7b           ; 2: pictures shown
work    = $7d           ; 2: raster line at which the next picture was ready (largest since up / down was pressed)
late    = $7f           ; pictures that were not ready in time
stopped = $80           ; not 0: pause
cutting = $81           ; not 0: the mood has changed, this picture may be late
gl      = $82           ; the line being made
kp      = $83           ; 2: the colours of this mood: pairs of the pillars
ks      = $85           ; 2: ... and the shares
thr     = $8a           ; 4: the dither thresholds of the line
pa      = $8e           ; first colour (low nibble)
pb      = $8f           ; second colour
share   = $90
dofs    = $91           ; place in the line's table
msrc    = $92           ; material
drift   = $93           ; 2: pixels the clouds have moved, 0..1023
dwait   = $95           ; frames until they move again
back    = $97           ; its sky or ground
view    = $98           ; 2: ring pixel at the left edge, 4 * heading with its fraction
hp      = $9a           ; 2: hills from there on
row     = $9c
tlist   = $9d           ; 2: list of the things in a line
cnt     = $9f
place   = $a0           ; 2: where one starts on the screen
stop    = $a2           ; ... and the first pixel behind it
colour  = $a3
npp     = $a4           ; 2: dot classes, so that Y = x gives the pillar's own place
level   = $02           ; line above the horizon, 72..1
pil     = $03           ; pillar being drawn
nxt     = $04           ; the next one that changes in this line
page    = $05           ; number of the pattern
rank    = $06           ; place of the pillar in the order + 1
sa      = $07           ; first and last pixel of it in this line
sb      = $08
segs    = $09           ; ... and of the piece to draw
sege    = $0a
ulft    = $0b           ; 2: its left pixel, also outside the screen
narrow  = $0d           ; pixels missing at each side
shades  = $10           ; 5: colour numbers of its shades at this distance
haspal  = $69           ; not 0: the moods have palettes of their own
uu      = $0e           ; the player's place within 16 units, 1/16 unit
vv      = $0f
joy     = $a6           ; the joystick for the game's code, 0 = pressed
ticks   = $a7           ; frames to the one without a step (NTSC)
oldkey  = $d6           ; SPACE the last time: 0 pressed

LINES   = 122           ; of the view
HALF    = 72
TOPLINE = 78            ; raster line of the first picture line
LINECYC = 3969          ; CPU cycles of a PAL line: 63 * 63 (NTSC 65 * 63: 126 = 18 delay rounds more)
X0WAIT  = 1030          ; from the start of line TOPLINE (about) to the slide
LINEWAIT = LINECYC - 2520 - 704 - 10
HUDTOP  = 203           ; first raster line of the text under it (it ends in 3 mod 8)
MOODS   = 4
MATS    = 25            ; pillar materials
HILL    = 4 * (1 + MATS) ; colour numbers behind those: hills lit, dark, clouds, sun, stars, one each; the last 16: palette
STARS   = 2 * MATS + 5  ; places in the record of a mood (pairs, shares, hills .. sun, then these)
SKY     = 2 * MATS + 6  ; sky, ground, mist, haze, low sky, mist in it, middle of the sky
KEYLEN  = 64
HILLS   = 12            ; lines with hills
MIST    = 6             ; lines of mist between them and the horizon
ROWS    = 22            ; lines with clouds, sun, stars

TABLES  = $2000         ; the colours of the lines, 128 bytes each: 7 kinds of background * 4 rows of the dots
KINDS   = 7
SCREEN  = $4400         ; the text below the view: 3 of its rows are seen (VIC bank 1)
BLIPS   = SCREEN + $180 ; sprites: points on the radar
CHARSET = $4800
SPAREP  = $5600         ; 18 more pages for patterns; before that the images come from here
IMG     = $d000         ; the images of the objects (RAM under the I/O area)
COLS    = 31            ; their empty column
SKYP    = $6800         ; the patterns of lines with clouds, sun, stars, a page each
DAY     = $8000
SKYDATA = DAY + MOODS * KEYLEN   ; a page boundary: hills, ring of 1024 + 160
SPACEREC = SKYDATA + 1184 ; the fifth mood: between two waves
THINGS  = SKYDATA + $500 ; low, high bytes of the lists (from here), the lines, the lists
HEADL   = $cd00         ; line above the horizon -> first pillar that changes there, $ff none
PATNO   = $cf00         ; page of the pattern of every line
HILLP   = $a800         ; the patterns of the lines with hills, from the horizon up
MAXP    = 46            ; patterns of pillars, pages: pgs
EMPTY   = $e000         ; the first one: nothing but sky or ground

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
        ldx #2
-       sta 0,x
        inx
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
        jsr lead                ; a text screen until the Ultimate runs at 64 MHz
        inc haspal
        jsr setpal              ; palettes of our own?
        bcc +
        dec haspal               ; no: the moods for the normal colours
        ldx #0
-       lda oldmoods,x
        sta DAY,x
        inx
        bne -
        ldx #KEYLEN - 1
-       lda oldmoods + 256,x
        sta SPACEREC,x
        dex
        bpl -
+
        ldx #0                  ; the images to their place, the panel stays where it is
        ldy #16
        lda #$34
        sta $01
-       lda SPAREP,x
im_to   sta IMG,x
        inx
        bne -
        inc im_to - 1
        inc im_to + 2
        dey
        bne -
        lda #$35
        sta $01
        jsr hud_init
        jsr mul_init
        jsr quiet
        ldx #159
-       txa
        and #3
        sta EMPTY,x
        dex
        cpx #$ff
        bne -
        jsr newmood
        jsr totitle
        jsr field
        jsr build
        jsr objects
        jmp frame

; ------------------------------------------------------------ one picture
        .align 256              ; the delay loops may not cross a page
frame   ldx #15                 ; the points on the radar move now, when nobody sees them
-       lda spx,x
        sta $d000,x
        dex
        bpl -
        lda spon
        sta $d015
        ; The text rows go on until the picture: three empty ones. Then bad lines, which stop the CPU for a moment,
        ; are kept away: the vertical scroll never matches the line (from c64hover, mega/engine.asm)
-       lda $d011
        bmi -
        lda $d012
        cmp #TOPLINE - 7
        bne -
        lda #$18 | (TOPLINE & 7)
        sta $d011
        .cerror (TOPLINE & 7) == 4 || (TOPLINE & 7) == 5, "the scroll values do not fit"
        .cerror ((TOPLINE + LINES - 1) & 7) == 3 || ((TOPLINE + LINES) & 7) == 4, "the scroll values do not fit"
        lda #>slide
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
        lda #$1c
        sta $d011
lk4     #longdelay LINECYC + X0WAIT - 6
        jmp (vec)

; after the last line
shown   lda #$1b                ; the text goes on: at HUDTOP, where it stopped
        sta $d011
        inc frames
        bne +
        inc frames + 1
+       jsr control
        jsr drifting
        jsr field
        jsr build
        jsr objects
        lda cutting
        bne sh_cut
        ; how long that took: the raster line now, counted from the picture's end
        lda $d011
        asl
        lda $d012
        bcs late1               ; line 256 and on
        cmp #TOPLINE + LINES
        bcs early               ; still under the picture, above line 256
        cmp #TOPLINE - 7        ; the top of the next frame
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

; ------------------------------------------------------------ keyboard and joystick
control lda #$7f                ; SPACE: pause, or go on
        jsr key
        cmp oldkey
        sta oldkey
        beq +
        cmp #0
        bne +
        lda gstate              ; at the title: start
        cmp #G_TITLE
        bne ct_stop
        jsr newgame
        jmp +
ct_stop lda #1
        eor stopped
        sta stopped
        jsr hush
        lda #0                  ; the counters start again
        sta work
        sta work + 1
        sta late
        jsr say
+       lda #$fe                ; F1: another landscape
        jsr key
        cmp oldf1
        sta oldf1
        beq +
        cmp #0
        bne +
        lda mood
        cmp #SPACE
        beq +
        jsr nextmood
+       lda stopped
        bne ct_x
        lda $dc00
        ora #$e0
        sta joy
        lda ntsc                ; 50 ticks a second: five in six frames on NTSC
        beq +
        dec ticks
        bpl +
        lda #5
        sta ticks
ct_x    rts
+       jmp play

; A = 0: the key of column 4 in row A (bits) of the keyboard is pressed
key     ldx #$ff                ; all rows driven now; for the joystick only the upper ones
        stx $dc02
        sta $dc00
        ldx #40                 ; (time for the keyboard's lines)
-       dex
        bne -
        lda $dc01
        and #$10
        ldx #$ff
        stx $dc00
        ldx #$e0
        stx $dc02
        ldx #40
-       dex
        bne -
        rts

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
nextmood ldx mood
        inx
        txa
        and #MOODS - 1
        sta mood
newmood lda #$0b                ; dark until the next picture begins
        sta $d011
        lda #$ff                ; (colour 10 has to be set again for a ball)
        sta pcolour
        lda haspal
        beq +
        jsr setpal
+       ldy #POOL - 1
        lda mood
        cmp #SPACE
        bne +
        ldy #POOL - 1 - 4       ; (the spheres' image is in the last pages)
        lda #<SPACEREC
        ldx #>SPACEREC
        bne nm_rec
+       lsr
        ror
        ror                     ; * 64, carry clear
        and #$c0
        ldx #>DAY
nm_rec  sty poolend
        sta kp
        stx kp + 1
        clc
        adc #MATS
        sta ks
        txa
        adc #0
        sta ks + 1
        inc cutting
        lda #4 * KINDS - 1
        sta gl
gl_line lda gl
        lsr
        tax
        lda #0
        ror
        sta dst
        txa
        clc
        adc #>TABLES
        sta dst + 1
        lda gl
        and #3
        asl
        asl
        tax
        .for b = 0, b < 4, b += 1
        lda bayer + b,x
        sta thr + b
        .next
        lda gl
        lsr
        lsr
        clc
        adc #SKY
        tay
        lda (kp),y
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
        sta (dst),y
        inc dofs
        inc msrc
        lda msrc
        cmp #STARS + 1
        bne -
        ldx #15                 ; the palette itself, for objects and text
-       txa
        ldy haspal
        bne +
        lda plain,x
+       ldy gl_to,x
        sta (dst),y
        dex
        bpl -
        dec gl
        lda gl
        bmi +
        jmp gl_line
+       rts

same4   .for b = 0, b < 4, b += 1
        sta (dst),y
        iny
        .next
        rts

gl_to   .for c = 0, c < 16, c += 1
        .byte 112 + c
        .next
plain   .byte 0, 1, 14, 7, 14, 6, 3, 13, 5, 2, 9, 11, 11, 12, 15, 1    ; (PLAIN in gen_scene.py)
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
build   ldx #HALF
        lda #$ff
-       sta HEADL,x
        dex
        bne -
        ldx #160
        lda #0
-       sta OWN - 1,x
        dex
        bne -
        ldy #0                  ; every pillar into the list of the line where its top is
bd_in   cpy found
        beq bd_go
        ldx ORD,y
        iny
        tya
        sta FRANK,x
        sty tmp
        lda #$ff
        sta CURL,x
        lda FH,x
        clc
        adc FE,x
        cmp #HALF + 1
        bcc +
        lda #HALF
+       tay
        lda HEADL,y
        sta NEXT,x
        txa
        sta HEADL,y
        ldy tmp
        jmp bd_in
bd_go   lda #0
        sta src
        sta dst
        sta page
        lda #HALF
        sta level
bd_lev  ldx level
        lda HEADL,x
        bmi bd_same
        sta pil
        ldx page                ; something changes: a new pattern from the one above
        cpx #MAXP - 1
        bcs bd_one              ; (no room: it changes a line too early)
        lda pgs,x
        sta src + 1
        inx
        stx page
        lda pgs,x
        sta dst + 1
        jsr copy160
bd_one  ldx pil
        lda NEXT,x
        sta nxt
        jsr draw
        ldx pil
        lda level
        cmp FH,x
        beq bd_nx
        bcc bd_nx
        tay                     ; still in its round top: again in the next line
        dey
        lda HEADL,y
        sta NEXT,x
        txa
        sta HEADL,y
bd_nx   lda nxt
        sta pil
        bpl bd_one
bd_same lda #HALF
        sec
        sbc level
        tay
        ldx page
        lda pgs,x
        sta PATNO,y
        ldx level
        sta PATNO + HALF - 1,x
        dec level
        bne bd_lev
        jmp skies

pgs     .for b = $e0, b < $100, b += 1
        .byte b
        .next
        .for b = $b8, b < $c6, b += 1
        .byte b
        .next
        .cerror * - pgs != MAXP, "another number of pages"
        .for b = >SPAREP, b < >SKYP, b += 1     ; only for lines with objects
        .byte b
        .next
        .for b = 4, b < 8, b += 1
        .byte b
        .next
        .cerror * - pgs != POOL, "another number of pages"

; pillar X in line `level`: what it has more than in the line above
draw    lda FRANK,x
        sta rank
        lda FS,x
        sta step
        ldy FB,x
        .for s = 0, s < 5, s += 1
        lda MATT + s,y
        sta shades + s
        .next
        lda FUL,x
        sta ulft
        lda FUH,x
        sta ulft + 1
        lda #0                  ; the dots stick to the pillar: class = x - left
        sec
        sbc ulft
        and #3
        sta npp
        lda #>classes
        sta npp + 1
        lda level
        sec
        sbc FH,x
        bne dr_top
        lda FL,x
        sta sa
        lda FR,x
        sta sb
        jmp dr_have
dr_top  sta tmp                 ; in the round top
        lda FE,x
        asl
        asl
        asl
        asl
        ora tmp
        tay
        lda INST,y
        sta MUL_A
        lda FWL,x
        sta MUL_B
        jsr mul_u8
        lda MUL_HI
        sta narrow
        lda ulft
        clc
        adc narrow
        sta sa
        lda ulft + 1
        adc #0
        bmi dr_l0
        bne dr_no
        lda sa
        cmp #160
        bcs dr_no
        bcc dr_r
dr_l0   lda #0
        sta sa
dr_r    lda ulft
        clc
        adc FWL,x
        sta sb
        lda ulft + 1
        adc FWH,x
        sta tmp
        lda sb
        clc
        sbc narrow              ; (one more)
        sta sb
        lda tmp
        sbc #0
        bmi dr_no
        bne dr_r159
        lda sb
        cmp #160
        bcc dr_chk
dr_r159 lda #159
        sta sb
dr_chk  lda sb
        cmp sa
        bcs dr_have
dr_no   rts
dr_have lda CURL,x
        cmp #$ff
        beq dr_all
        sta sege                ; the piece at the left
        lda sa
        cmp sege
        bcs +
        sta segs
        dec sege
        jsr piece
+       ldx pil                 ; ... at the right
        lda sb
        cmp CURR,x
        beq dr_end
        bcc dr_end
        sta sege
        lda CURR,x
        clc
        adc #1
        sta segs
        jsr piece
        jmp dr_end
dr_all  lda sa
        sta segs
        lda sb
        sta sege
        jsr piece
dr_end  ldx pil
        lda sa
        sta CURL,x
        lda sb
        sta CURR,x
        rts

; the pixels segs .. sege of pillar pil, where nothing nearer is
piece   lda segs
        sec
        sbc ulft
        sta MUL_A
        lda #0
        sbc ulft + 1
        sta tmp
        lda step
        sta MUL_B
        jsr mul_u8
        lda MUL_LO
        sta acc
        lda MUL_HI
        ldy tmp
        beq +
        clc
        adc step
+       sta acc + 1
        ldx pil
        lda FWH,x
        bne pc_go
        ldy FWL,x
        cpy #5
        bcs pc_go
        lda SHADEL,y            ; a narrow one shows its middle shades
        clc
        adc acc
        sta acc
        lda SHADEH,y
        adc acc + 1
        sta acc + 1
pc_go   ldy segs
pc_px   lda OWN,y
        cmp rank
        bcs pc_next
        lda rank
        sta OWN,y
        lda acc + 1
        cmp #4
        bcc +
        lda #4
+       tax
        lda shades,x
        ora (npp),y
        sta (dst),y
pc_next lda acc
        clc
        adc step
        sta acc
        bcc +
        inc acc + 1
+       cpy sege
        beq +
        iny
        bne pc_px
+       rts

; 160 bytes from page src + 1 to page dst + 1
copy160 lda src + 1
        .for b = 0, b < 8, b += 1
        sta cp_pair + 6 * b + 2
        .next
        lda dst + 1
        .for b = 0, b < 8, b += 1
        sta cp_pair + 6 * b + 5
        .next
        ldx #152
cp_pair .for b = 0, b < 8, b += 1
        lda $ff00 + b,x
        sta $ff00 + b,x
        .next
        txa
        sec
        sbc #8
        tax
        bcs cp_pair
        rts

; ------------------------------------------------------------ copies with hills, clouds, sun, stars
skies   lda HEAD_F              ; heading * 4 + fraction / 64
        sta view
        lda heading
        sta view + 1
        lda #0
        .for b = 0, b < 2, b += 1
        asl view
        rol view + 1
        rol
        .next
        ldx view + 1            ; now in A, view + 1
        stx view
        stx hp
        sta view + 1
        clc
        adc #>SKYDATA
        sta hp + 1
        lda #1                  ; lines above the mist
        sta row
hl_row  lda #HALF - MIST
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
        jsr copy160
        inc row
        lda row
        cmp #HILLS + 1
        bne hl_row
        lda mood                ; no hills between two waves
        cmp #SPACE
        bne +
        jmp hl_done
+       ldy #159                ; every column from its height down
hl_col  lda (hp),y              ; height, bit 7: the dark side
        asl
        tax                     ; 2 * height
        lda #HILL
        adc #0                  ; (carry: dark)
        sta colour
        lda OWN,y
        bne hl_own
        lda hl_free,x           ; no pillar here
        sta vec
        lda hl_free + 1,x
        sta vec + 1
        lda colour
        jmp (vec)
hl_own  stx tmp
        tax
        lda ORD - 1,x
        tax
        lda FH,x
        cmp #MIST + HILLS
        bcs hl_next             ; the pillar hides the hill
        ldx tmp
        lda hl_test,x
        sta vec
        lda hl_test + 1,x
        sta vec + 1
        jmp (vec)
hl_plain
        .for r = HILLS - 1, r >= 0, r -= 1
        sta HILLP + 256 * r,y
        .next
hl_next dey
        cpy #$ff
        beq +
        jmp hl_col
+       jmp hl_done
hl_low  .for r = HILLS - 1, r >= 0, r -= 1
        lda HILLP + 256 * r,y
        cmp #4
        bcs +
        lda colour
        sta HILLP + 256 * r,y
+
        .next
        jmp hl_next
hl_free .for h = 0, h <= HILLS, h += 1
        .word hl_plain + 3 * (HILLS - h)
        .next
hl_test .for h = 0, h <= HILLS, h += 1
        .word hl_low + 12 * (HILLS - h)
        .next
        .cerror hl_next - hl_plain != 3 * HILLS || hl_free - hl_low != 12 * HILLS + 3, "another size"

hl_done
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
        jsr copy160
        ldx row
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
rowkind = binary("scene_rows.bin")      ; number of every line's table
tablo   .for y = 0, y < LINES, y += 1
        .byte <(TABLES + rowkind[y] * 128)
        .next
        .align 256
classes .for x = 0, x < 256, x += 1
        .byte x & 3
        .next
tabhi   .for y = 0, y < LINES, y += 1
        .byte >(TABLES + rowkind[y] * 128)
        .next

; ------------------------------------------------------------ one line: 160 pixels, 4 in 63 cycles
        .align 256
line
        .for b = 0, b < 160, b += 1
        ldy EMPTY + b           ; 4     colour number (the page is patched)
        lda (tab),y             ; 5     the line's colour
        sta $d021               ; 4
        .if (b & 3) == 3
        nop                     ; 2
        .else
        bit $00                 ; 3
        .fi
        .next
        .cerror * - line != 40 * 39, "the code of a line changed its size"
        .fill 4, $ea            ; 8     the last pixel's width
        lda #0                  ; 2
        sta $d021               ; 4
        inc lcnt                ; 5
        ldx lcnt                ; 3
        txa                     ; 2     the scroll stays away from the lines to come
        and #7                  ; 2
        eor #$1c                ; 2
        sta $d011               ; 4
        cpx #LINES              ; 2
        beq line_x              ; 2
        jsr setrow              ; 6 + 23 + 640 + 6
lk5     #delay LINEWAIT
        jmp line                ; 3
line_x  .cerror (>line_x) != (>*), "branch"
        jmp shown

        .include "sound.asm"
        .cerror * > TABLES, "the code overlaps the tables"
        * = TABLES              ; used once, before the tables are made
        .include "lead.asm"
oldmoods .binary "scene_old.bin"
        .cerror * > TABLES + KINDS * 4 * 128, "the first screen is too long"
        * = TABLES + KINDS * 4 * 128
        .include "objects.asm"
        .include "play.asm"
        .include "gate.asm"
gend
        .cerror * > SCREEN, "the game's code is too long"
        * = SCREEN
        .fill 360, 36
        * = BLIPS
        .binary "scene_hud.bin", 69 * 8, 192
        * = CHARSET
        .binary "scene_hud.bin", 0, 69 * 8
        .include "title.asm"
MATT    .binary "scene_mat.bin"         ; 8 * step of the fog + shade -> colour number
        .cerror * > GATEIMG, "no room for the title"
        * = GATEIMG
        .binary "scene_gate.bin"
        .fill 512, 0            ; its second image: gate2img
BALL    .binary "scene_ball.bin"
        .include "gate2.asm"
        .include "howl.asm"
gend2
        .cerror * > SPAREP, "no room for the spheres"
        * = SPAREP
        .binary "scene_img.bin", 0, 4096
        .include "prizes.asm"
        .include "steer.asm"
        * = SKYP + 256 * ROWS
        .include "palette.asm"
        .cerror * > DAY - 1, "no room for the palettes"
        * = DAY - 1
        .byte 0                 ; the VIC shows this byte while it has no text: nothing
        * = DAY
        .binary "scene_day.bin"
        .cerror (<DAY) != 0, "the moods must begin a page"
        .cerror * != SKYDATA || (<SKYDATA) != 0, "the sky is not where it should be"
        .binary "scene_sky.bin"

        ; tables of the projection, see gen_scene.py
RCPL    .binary "scene_math.bin"
RCPH    = RCPL + 256
RQL     = RCPL + 512
RQH     = RCPL + 768
RDL     = RCPL + 1024
RDH     = RCPL + 1280
STEPT   = RCPL + 1536           ; 512 widths
FOGT    = RCPL + 2048           ; 256 distances
LIMT    = RCPL + 2304           ; 128 distances
EXTT    = RCPL + 2432           ; 144 half widths
INST    = RCPL + 2576           ; 16 x 16: rows of the round top
SHADEL  = RCPL + 2832           ; 5 widths
SHADEH  = RCPL + 2837
        .cerror * != RCPL + 2842, "scene_math.bin has another size"
        .include "field.asm"
sin_table = sin_src
hash_table = hash_src
coll_recip = coll_src
        .align 256
IMG2    .binary "scene_img.bin", 4096
        .cerror * > HILLP, "the field overlaps the patterns of the hills"
