; The pillar field: which pillars are in view and where, from the player's place and heading.
;
; Movement, collision, multiplication and the world are the game's own files (src/*.asm, unchanged).
; The projection is written anew: the same numbers as tools/view_ref.py, but plain code instead of the
; tables and caches the game needs at 1 MHz. Pillars are in view up to a depth of FAR; the code can do up
; to 4096 units (RADIUS 14, FAR 256).
;
; field finds the pillars in view: found, the fields FL .. FKH of each, ORD = their order, far to near.
; build (scene.asm) makes the patterns from that.

fk      = $a8           ; 4: step of a table, 24.8
fa      = $ac           ; 4: its value
dep     = $b0           ; 3: depth, 1/16 unit
lat     = $b3           ; 3: distance to the right of the line of sight
wd      = $b6           ; 2: the player's share of both
wl      = $b8           ; 2
fx      = $ba           ; cell of the window, 0 .. 2 * RADIUS
fz      = $bb
fend    = $bc
ax      = $bd           ; place in the cell, / 16 and rest, as table indexes
bx      = $be
az      = $bf
bz      = $c0
nn      = $c1           ; shifts left that brought the depth into 8192..16383
gg      = $c2           ; heading fraction as an angle, 1/2048
fd      = $c3           ; depth / 256
rr      = $c4           ; 2: reciprocal of the depth
c8      = $c6           ; 2: middle on the screen, 1/8 pixel
hw      = $c8           ; 2: half the width, 1/8 pixel
lft     = $ca           ; 2
rgt     = $cc           ; 2
wid     = $ce           ; 2
found   = $d0           ; pillars in view
t24     = $d1           ; 3
kk      = $d4           ; 2: sine or cosine, 127 * 256
cx0     = $d7           ; cell of the window's corner
cz0     = $d8
rowd    = $d9           ; depth of a row of cells, 1/64 unit, + 3
rowl    = $da           ; ... and to the right
midd    = $db           ; 2: from the player to the middle of the cell, 1/16 unit
midl    = $dd           ; 2
sgn     = $df

RADIUS  = 11            ; cells to look at: enough for FAR at the sides of the screen too
FAR     = 144           ; depth / 16 units: 9 cells
RISE    = 16            ; in the last one a pillar rises out of the mist: its height * (FAR - depth) / RISE
CELLS   = 2 * RADIUS + 1
SL      = $c600         ; cell * 256 units * sine, 1/16 unit, 24 bit
SM      = $c620
SH      = $c640
KL      = $c660         ; ... * cosine
KM      = $c680
KH      = $c6a0
QS      = $c6c0         ; both / 1024: 1/64 unit, 8 bit
QK      = $c6e0
TL      = $c700         ; place in the cell: sine: 16 units (0..15), units (16..31); the same with the cosine
TH      = $c740
OWN     = $c780         ; whose is the pixel: 0 nobody's, else the place in the order + 1
MAXF    = 48
FL      = $c900         ; the pillars found: left, right pixel on the screen
FR      = FL + MAXF
FH      = FR + MAXF     ; lines above the horizon at the sides
FE      = FH + MAXF     ; ... and how many more in the middle
FB      = FE + MAXF     ; step of the fog, * 8
FS      = FB + MAXF     ; shades a pixel, 1/256
FUL     = FS + MAXF     ; left pixel, also outside the screen
FUH     = FUL + MAXF
FWL     = FUH + MAXF    ; width
FWH     = FWL + MAXF
FKL     = FWH + MAXF    ; hw
FKH     = FKL + MAXF
ORD     = FKH + MAXF    ; the order, far to near
FRANK   = ORD + MAXF    ; place in it + 1 (the rest is for build)
NEXT    = FRANK + MAXF   ; list of the pillars that change in a line
CURL    = NEXT + MAXF   ; what is drawn already
CURR    = CURL + MAXF
        .cerror CURR + MAXF > $cd00, "too many fields"

add16   .macro                  ; \1 += table part \2, index \3
        ldx \3
        lda \1
        clc
        adc TL + \2,x
        sta \1
        lda \1 + 1
        adc TH + \2,x
        sta \1 + 1
        .endm
sub16   .macro
        ldx \3
        lda \1
        sec
        sbc TL + \2,x
        sta \1
        lda \1 + 1
        sbc TH + \2,x
        sta \1 + 1
        .endm
half16  .macro                  ; signed / 2
        lda \1 + 1
        cmp #$80
        ror \1 + 1
        ror \1
        .endm
add24   .macro                  ; \1 += table \2, index \3
        ldx \3
        lda \1
        clc
        adc \2,x
        sta \1
        lda \1 + 1
        adc \2 + $20,x
        sta \1 + 1
        lda \1 + 2
        adc \2 + $40,x
        sta \1 + 2
        .endm
sub24   .macro
        ldx \3
        lda \1
        sec
        sbc \2,x
        sta \1
        lda \1 + 1
        sbc \2 + $20,x
        sta \1 + 1
        lda \1 + 2
        sbc \2 + $40,x
        sta \1 + 2
        .endm
ext24   .macro                  ; the third byte of a signed word
        lda \1 + 1
        ora #$7f
        bmi +
        lda #0
+       sta \1 + 2
        .endm

field   ldy heading
        lda sin16_lo,y
        sta kk
        lda sin16_hi,y
        sta kk + 1
        ldx #0
        ldy #0
        jsr products
        ldy heading
        lda sin16_lo + 64,y
        sta kk
        lda sin16_hi + 64,y
        sta kk + 1
        ldx #KL - SL
        ldy #32
        jsr products
        ldx #CELLS - 1
-       lda SH,x
        lsr
        sta t24
        lda SM,x
        ror
        lsr t24
        ror
        sta QS,x
        lda KH,x
        lsr
        sta t24
        lda KM,x
        ror
        lsr t24
        ror
        sta QK,x
        dex
        bpl -

        lda HEAD_F              ; ((f * 201 >> 8) + 2) >> 2
        sta MUL_A
        lda #201
        sta MUL_B
        jsr mul_u8
        lda MUL_HI
        clc
        adc #2
        lsr
        lsr
        sta gg

        ; the player's share
        lda PX_L
        asl
        asl
        asl
        asl
        sta uu
        lda PX_F
        lsr
        lsr
        lsr
        lsr
        ora uu
        sta uu
        lda PZ_L
        asl
        asl
        asl
        asl
        sta vv
        lda PZ_F
        lsr
        lsr
        lsr
        lsr
        ora vv
        sta vv
        lda PX_L
        lsr
        lsr
        lsr
        lsr
        sta ax
        lda PZ_L
        lsr
        lsr
        lsr
        lsr
        sta az
        jsr clear24             ; u * sin + v * cos
        ldx heading
        lda uu
        ldy sin_table,x
        jsr add_prod
        lda vv
        ldy cos_table,x
        jsr add_prod
        jsr round7
        sta wd + 1
        sty wd
        #add16 wd, 0, ax
        #add16 wd, 32, az
        jsr clear24             ; u * cos - v * sin
        ldx heading
        lda uu
        ldy cos_table,x
        jsr add_prod
        lda sin_table,x
        eor #$ff
        clc
        adc #1
        tay
        lda vv
        jsr add_prod
        jsr round7
        sta wl + 1
        sty wl
        #add16 wl, 32, ax
        #sub16 wl, 0, az

        lda TL + 8              ; the middle of a cell
        clc
        adc TL + 32 + 8
        sta midd
        lda TH + 8
        adc TH + 32 + 8
        sta midd + 1
        lda midd
        sec
        sbc wd
        sta midd
        lda midd + 1
        sbc wd + 1
        sta midd + 1
        lda TL + 32 + 8
        sec
        sbc TL + 8
        sta midl
        lda TH + 32 + 8
        sbc TH + 8
        sta midl + 1
        lda midl
        sec
        sbc wl
        sta midl
        lda midl + 1
        sbc wl + 1
        sta midl + 1

        lda PX_H
        sec
        sbc #RADIUS
        sta cx0
        lda PZ_H
        sec
        sbc #RADIUS
        sta cz0
        lda #0
        sta found
        sta fz
        lda mood                ; no pillars between two waves
        cmp #SPACE
        bne fi_row
        rts
fi_row  ldy fz                  ; the row's share of depth and distance to the right
        lda midd + 1
        ora #$7f
        bmi +
        lda #0
+       sta t24 + 2
        lda midd
        clc
        adc KL,y                ; (only for the carry)
        lda midd + 1
        adc KM,y
        sta rowd
        lda t24 + 2
        adc KH,y
        lsr
        ror rowd
        lsr
        ror rowd
        lda rowd
        clc
        adc #3
        sta rowd
        lda midl + 1
        ora #$7f
        bmi +
        lda #0
+       sta t24 + 2
        lda midl
        sec
        sbc SL,y
        lda midl + 1
        sbc SM,y
        sta rowl
        lda t24 + 2
        sbc SH,y
        lsr
        ror rowl
        lsr
        ror rowl
        lda #RADIUS
        clc
        adc winw,y
        sta fend
        lda #RADIUS
        sec
        sbc winw,y
        sta fx
        clc                     ; pillars are only in cells with an even sum
        adc cx0
        clc
        adc cz0
        clc
        adc fz
        lsr
        bcc fi_cell
        inc fx
fi_cell ldx fx
        lda QS,x
        clc
        adc rowd
        bmi fi_next             ; behind the player
        tay
        lda QK,x
        clc
        adc rowl
        bpl +
        eor #$ff
+       cmp LIMT,y
        beq +
        bcs fi_next             ; outside at the side
+       txa
        clc
        adc cx0
        sta PA_CX
        lda fz
        clc
        adc cz0
        sta PA_CZ
        jsr pillar_at
        bcc fi_next
        jsr pillar
fi_next lda fx
        clc
        adc #2
        sta fx
        cmp fend
        bcc fi_cell
        beq fi_cell
        inc fz
        lda fz
        cmp #CELLS
        beq +
        jmp fi_row
+       rts

winw    .byte 4, 6, 7, 8, 9, 10, 10, 11, 11, 11, 11, 11, 11, 11, 11, 11, 10, 10, 9, 8, 7, 6, 4       ; a circle of 12 cells
        .cerror * - winw != CELLS, "another radius"

; products of kk: cell r (-RADIUS..RADIUS): r * 32 kk for the table SL + X, 16 units: 2 kk, units: kk / 8 for TL + Y
; (all / 256, rounded down one by one like the game's tables)
products
        sty sgn
        jsr factor
        ldy #5
-       asl fk
        rol fk + 1
        rol fk + 2
        rol fk + 3
        dey
        bne -
        sty fa
        sty fa + 1
        sty fa + 2
        sty fa + 3
        ldy #RADIUS
-       lda fa
        sec
        sbc fk
        sta fa
        lda fa + 1
        sbc fk + 1
        sta fa + 1
        lda fa + 2
        sbc fk + 2
        sta fa + 2
        lda fa + 3
        sbc fk + 3
        sta fa + 3
        dey
        bne -
        ldy #CELLS
-       lda fa + 1
        sta SL,x
        lda fa + 2
        sta SM,x
        lda fa + 3
        sta SH,x
        jsr onward
        inx
        dey
        bne -
        ldx sgn
        jsr factor
        asl fk
        rol fk + 1
        rol fk + 2
        rol fk + 3
        jsr fill
        jsr factor
        ldy #3
-       #half16 fk
        dey
        bne -
fill    lda #0
        sta fa
        sta fa + 1
        sta fa + 2
        ldy #16
-       lda fa + 1
        sta TL,x
        lda fa + 2
        sta TH,x
        jsr onward
        inx
        dey
        bne -
        rts

onward  lda fa
        clc
        adc fk
        sta fa
        lda fa + 1
        adc fk + 1
        sta fa + 1
        lda fa + 2
        adc fk + 2
        sta fa + 2
        lda fa + 3
        adc fk + 3
        sta fa + 3
        rts

factor  lda kk
        sta fk
        lda kk + 1
        sta fk + 1
        ora #$7f
        bmi +
        lda #0
+       sta fk + 2
        sta fk + 3
        rts

clear24 lda #0
        sta t24
        sta t24 + 1
        sta t24 + 2
        rts

; t24 += A (unsigned) * Y (signed); keeps X
add_prod
        sta MUL_A
        sty MUL_B
        jsr mul_us
        lda t24
        clc
        adc MUL_LO
        sta t24
        lda t24 + 1
        adc MUL_HI
        sta t24 + 1
        lda MUL_HI
        ora #$7f
        bmi +
        lda #0
+       adc t24 + 2
        sta t24 + 2
        rts

; A, Y = high, low of (t24 + 16) / 128
round7  lda t24
        clc
        adc #16
        sta t24
        bcc +
        inc t24 + 1
        bne +
        inc t24 + 2
+       asl t24
        rol t24 + 1
        rol t24 + 2
        ldy t24 + 1
        lda t24 + 2
        rts

; MUL_HI:MUL_LO = MUL_A (unsigned) * MUL_B (signed); also used by the game's update_player
mul_us  jsr mul_u8
        lda MUL_B
        bpl +
        lda MUL_HI
        sec
        sbc MUL_A
        sta MUL_HI
+       rts

; ------------------------------------------------------------ a point: cell fx, fz of the window, place PA_PX, PA_PZ in it
; -> c8, its middle on the screen (1/8 pixel), hw, half the width of a pillar there, fd; carry set: not in view
project lda PA_PX
        lsr
        lsr
        lsr
        lsr
        sta ax
        lda PA_PX
        and #15
        ora #16
        sta bx
        lda PA_PZ
        lsr
        lsr
        lsr
        lsr
        sta az
        lda PA_PZ
        and #15
        ora #16
        sta bz
        lda #0
        sec
        sbc wd
        sta dep
        lda #0
        sbc wd + 1
        sta dep + 1
        #add16 dep, 0, ax
        #add16 dep, 0, bx
        #add16 dep, 32, az
        #add16 dep, 32, bz
        #ext24 dep
        #add24 dep, SL, fx
        #add24 dep, KL, fz
        lda dep + 2             ; behind the player or more than 4096 units away
        bne pi_out
        lda dep + 1
        cmp #FAR
        bcs pi_out
        cmp #2
        bcs +
pi_out  sec                     ; too close, or hidden in the mist
        rts
+       sta fd
        lda #0
        sec
        sbc wl
        sta lat
        lda #0
        sbc wl + 1
        sta lat + 1
        #add16 lat, 32, ax
        #add16 lat, 32, bx
        #sub16 lat, 0, az
        #sub16 lat, 0, bz
        #ext24 lat
        #add24 lat, KL, fx
        #sub24 lat, SL, fz
        lda #0
        sta nn
        lda dep + 1
        bpl +
        dec nn                  ; more than 2048 units: both / 2, so that they fit 16 bits
        lsr dep + 1
        ror dep
        lda lat + 2
        lsr
        ror lat + 1
        ror lat
+       lda dep + 1             ; far outside at the side: |lat| > depth / 2 + depth / 8 + 5
        lsr
        sta t24
        lsr
        lsr
        clc
        adc t24
        adc #5
        sta t24
        lda lat + 1             ; (the choice of the cells keeps it in 16 bits)
        bpl +
        eor #$ff
+       cmp t24
        beq +
        bcc +
        sec
        rts
+
        lda dep + 1             ; depth into 8192..16383
        cmp #64
        bcc pi_up
        jsr halve
        jmp pi_turn
pi_up   cmp #32
        bcs pi_turn
        jsr double
        lda dep + 1
        bcc pi_up               ; (always: lat was shifted before, see double)
pi_turn lda gg                  ; turn by the heading's fraction
        bne +
        jmp pi_rcp
+       lda dep
        asl
        lda dep + 1
        rol                     ; depth / 128, 64..127
        sta t24
        clc
        adc gg
        tax
        lda t24
        sec
        sbc gg
        tay
        lda RQL,x               ; depth * angle
        sec
        sbc RQL,y
        sta fa
        lda RQH,x
        sbc RQH,y
        sta fa + 1
        lda lat + 1             ; lat / 256, at most 77
        bmi +
        cmp #78
        bcc pi_l
        lda #77
        bne pi_l
+       cmp #256 - 77
        bcs pi_l
        lda #256 - 77
pi_l    sta t24
        clc
        adc gg
        tax
        lda t24
        sec
        sbc gg
        tay
        lda RDL,x               ; lat * angle
        sec
        sbc RDL,y
        sta fk
        lda RDH,x
        sbc RDH,y
        sta fk + 1
        lda dep
        clc
        adc fk
        sta dep
        lda dep + 1
        adc fk + 1
        sta dep + 1
        lda lat
        sec
        sbc fa
        sta lat
        lda lat + 1
        sbc fa + 1
        sta lat + 1
        lda dep + 1             ; back into the range
        cmp #64
        bcc +
        jsr halve
        jmp pi_rcp
+       cmp #32
        bcs pi_rcp
        lda nn
        cmp #4
        bne +
        sec
        rts
+       jsr double
pi_rcp  lda dep + 1             ; 1 / depth
        and #31
        sta t24
        lda dep
        asl
        rol t24
        asl
        rol t24
        asl
        rol t24
        ldx t24
        lda RCPL,x
        sta rr
        lda RCPH,x
        sta rr + 1

        lda lat + 1             ; c8 = lat * r / 65536
        sta sgn
        bpl +
        lda #0
        sec
        sbc lat
        sta lat
        lda #0
        sbc lat + 1
        sta lat + 1
+       lda lat + 1
        sta MUL_A
        lda rr
        sta MUL_B
        jsr mul_u8
        lda MUL_LO
        clc
        adc #128
        sta t24
        lda MUL_HI
        adc #0
        sta t24 + 1
        lda lat
        sta MUL_A
        lda rr + 1
        sta MUL_B
        jsr mul_u8
        lda MUL_LO
        clc
        adc t24
        lda MUL_HI
        adc t24 + 1
        sta c8
        lda #0
        sta c8 + 1
        lda lat + 1
        sta MUL_A
        jsr mul_u8
        lda MUL_LO
        clc
        adc c8
        sta c8
        lda MUL_HI
        adc #0
        sta c8 + 1
        bit sgn
        bpl +
        lda #0
        sec
        sbc c8
        sta c8
        lda #0
        sbc c8 + 1
        sta c8 + 1
+
        lda rr                  ; hw = 5 r >> (9 - nn)
        sta hw
        lda rr + 1
        sta hw + 1
        asl hw
        rol hw + 1
        asl hw
        rol hw + 1
        lda hw
        clc
        adc rr
        sta hw
        lda hw + 1
        adc rr + 1
        sta hw + 1
        lda #9
        sec
        sbc nn
        tax
-       lsr hw + 1
        ror hw
        dex
        bne -

        lda c8
        clc
        adc #<644
        sta c8
        lda c8 + 1
        adc #>644
        sta c8 + 1
        clc
pi_gone rts

; ------------------------------------------------------------ one pillar, the same
pillar  jsr project
        bcs pi_gone
        lda c8                  ; left and right edge
        sec
        sbc hw
        sta lft
        lda c8 + 1
        sbc hw + 1
        sta lft + 1
        lda c8
        clc
        adc hw
        sta rgt
        lda c8 + 1
        adc hw + 1
        sta rgt + 1
        ldx #3
-       #half16 lft
        #half16 rgt
        dex
        bne -
        lda rgt                 ; (right is the first pixel behind it here)
        sec
        sbc lft
        sta wid
        lda rgt + 1
        sbc lft + 1
        sta wid + 1
        lda rgt + 1
        bmi pi_no
        ora rgt
        beq pi_no
        ldx found
        cpx #MAXF
        bcs pi_no
        lda lft + 1
        bmi pi_cut
        bne pi_no
        lda lft
        cmp #160
        bcc pi_left
pi_no   rts
pi_cut  lda #0
pi_left sta FL,x
        lda rgt + 1
        bne +
        lda rgt
        cmp #161
        bcc pi_rig
+       lda #160
pi_rig  sec
        sbc #1
        sta FR,x
        lda lft
        sta FUL,x
        lda lft + 1
        sta FUH,x
        lda wid
        sta FWL,x
        lda wid + 1
        sta FWH,x

        lda #0                  ; half height (hw + 1) / 2, at most 72
        sta FE,x
        lda hw
        clc
        adc #1
        sta t24
        lda hw + 1
        adc #0
        lsr
        bne +
        lda t24
        ror
        cmp #72
        bcs +
        sta FH,x
        ldy hw                  ; the middle of a round pillar is nearer than its sides
        lda EXTT,y
        sta FE,x
        jmp pi_fog
+       lda #72
        sta FH,x
pi_fog  ldy fd
        lda FOGT,y
        sta FB,x
        cpy #FAR - RISE
        bcc pi_high
        lda #FAR
        sbc fd
        sta MUL_A
        lda FH,x
        sta MUL_B
        jsr mul_u8              ; at most 16 * 15
        lda MUL_LO
        clc
        adc #RISE - 1
        lsr
        lsr
        lsr
        lsr
        ldx found
        sta FH,x
pi_high
        ldy wid                 ; shades a pixel
        lda wid + 1
        beq +
        lda STEPT + 256,y
        jmp pi_step
+       lda STEPT,y
pi_step sta FS,x
        lda hw
        sta FKL,x
        lda hw + 1
        sta FKH,x

        ldy found               ; into its place
pi_ins  cpy #0
        beq pi_put
        ldx ORD - 1,y
        lda hw
        cmp FKL,x
        lda hw + 1
        sbc FKH,x
        bcs pi_put
        txa
        sta ORD,y
        dey
        jmp pi_ins
pi_put  lda found
        sta ORD,y
        inc found
        rts

halve   #half16 dep
        #half16 lat
        dec nn
        rts

; carry clear afterwards
double  asl lat
        rol lat + 1
        asl dep
        rol dep + 1
        inc nn
        clc
        rts

        .include "../src/math.asm"
        .include "../src/world.asm"
        .include "../src/collide.asm"
        .include "../src/sintab.inc"
        .include "../src/sin16tab.inc"
        .include "../src/hashtab.inc"
        .include "../src/colltab.inc"
