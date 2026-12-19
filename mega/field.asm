; The pillar field: which pillars are in view and where, from the player's place and heading.
;
; Movement, collision, multiplication and the world are the game's own files (src/*.asm, unchanged).
; The projection is written anew: the same numbers as tools/view_ref.py (project, radius 7), but plain
; code instead of the tables and caches the game needs at 1 MHz.
;
; field makes the draw list EL .. EA1, n entries, far to near (sorted by width).

fk      = $a8           ; 3: step of a table, 16.8
fa      = $ab           ; 3: its value
dep     = $ae           ; 2: depth, 1/16 unit
lat     = $b0           ; 2: distance to the right of the line of sight
wd      = $b2           ; 2: the player's share of both
wl      = $b4           ; 2
fx      = $b6           ; cell of the window, 0..14
fz      = $b7
fend    = $b8
ax      = $b9           ; place in the cell, / 16 and rest, as table indexes
bx      = $ba
az      = $bb
bz      = $bc
nn      = $bd           ; shifts left that brought the depth into 8192..16383
gg      = $be           ; heading fraction as an angle, 1/2048
fd      = $bf           ; depth / 256
rr      = $c0           ; 2: reciprocal of the depth
c8      = $c2           ; 2: middle on the screen, 1/8 pixel
hw      = $c4           ; 2: half the width, 1/8 pixel
lft     = $c6           ; 2
rgt     = $c8           ; 2
wid     = $ca           ; 2
cutoff  = $cc           ; 2: pixels of the pillar left of the screen
uu      = $ce           ; the player's place within 16 units, 1/16 unit
vv      = $cf
found   = $d0           ; pillars in view
t24     = $d1           ; 3
kk      = $d4           ; 2: sine or cosine, 127 * 256

TL      = $c600         ; products with the sine (0..47) and the cosine (48..95): 15 cells, 16 + 16 parts
TH      = $c700
FL      = $c800         ; what was found, 32 bytes a field, like EL ..
FR      = $c820
FH      = $c840
FB      = $c860
FS      = $c880
F0      = $c8a0
F1      = $c8c0
FKL     = $c8e0         ; hw
FKH     = $c900
ORD     = $c920         ; the order, far to near
MAXF    = 32
MAXN    = 16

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

field   ldy heading
        lda sin16_lo,y
        sta kk
        lda sin16_hi,y
        sta kk + 1
        ldx #0
        jsr products
        ldy heading
        lda sin16_lo + 64,y
        sta kk
        lda sin16_hi + 64,y
        sta kk + 1
        ldx #48
        jsr products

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
        ora #16
        sta ax
        lda PZ_L
        lsr
        lsr
        lsr
        lsr
        ora #16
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
        #add16 wd, 48, az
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
        #add16 wl, 48, ax
        #sub16 wl, 0, az

        lda #0
        sta found
        sta fz
fi_row  ldx fz
        lda #7
        sec
        sbc winw,x
        sta fx
        lda #7
        clc
        adc winw,x
        sta fend
fi_cell lda PX_H
        clc
        adc fx
        sec
        sbc #7
        sta PA_CX
        lda PZ_H
        clc
        adc fz
        sec
        sbc #7
        sta PA_CZ
        jsr pillar_at
        bcc fi_next
        jsr pillar
fi_next lda fx
        cmp fend
        beq +
        inc fx
        jmp fi_cell
+       inc fz
        lda fz
        cmp #15
        bne fi_row

        ; the nearest 16 into the draw list
        lda found
        sec
        sbc #MAXN
        bcs +
        lda #0
+       sta fd                  ; so many are left out
        lda found
        sec
        sbc fd
        sta n
        beq fi_none
        ldy #0
fi_copy sty fx
        tya
        clc
        adc fd
        tax
        lda ORD,x
        tax
        .for f = 0, f < 7, f += 1
        lda FL + 32 * f,x
        sta EL + 16 * f,y
        .next
        iny
        cpy n
        bne fi_copy
fi_none rts

winw    .byte 3, 5, 6, 6, 7, 7, 7, 7, 7, 7, 7, 6, 6, 5, 3       ; a circle of 8 cells

; products of kk for the table from X on: cell r (-7..7): r * 32 kk, 16 units: 2 kk, unit: kk / 8
; (all / 256, rounded down one by one like the game's tables)
products
        lda kk
        sta fk
        lda kk + 1
        sta fk + 1
        jsr sign
        ldy #5
-       asl fk
        rol fk + 1
        rol fk + 2
        dey
        bne -
        lda fk                  ; from -7 * 32 kk = 32 kk - 256 kk
        sta fa
        lda fk + 1
        sec
        sbc kk
        sta fa + 1
        lda fk + 2
        sbc kk + 1
        sta fa + 2
        ldy #15
        jsr fill
        inx
        lda kk
        sta fk
        lda kk + 1
        sta fk + 1
        jsr sign
        asl fk
        rol fk + 1
        rol fk + 2
        jsr fill0
        lda kk
        sta fk
        lda kk + 1
        sta fk + 1
        jsr sign
        ldy #3
-       #half16 fk
        dey
        bne -
fill0   lda #0
        sta fa
        sta fa + 1
        sta fa + 2
        ldy #16
fill    lda fa + 1
        sta TL,x
        lda fa + 2
        sta TH,x
        lda fa
        clc
        adc fk
        sta fa
        lda fa + 1
        adc fk + 1
        sta fa + 1
        lda fa + 2
        adc fk + 2
        sta fa + 2
        inx
        dey
        bne fill
        rts

sign    lda kk + 1
        ora #$7f
        bmi +
        lda #0
+       sta fk + 2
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

; ------------------------------------------------------------ one pillar, cell fx, fz, place PA_PX, PA_PZ
pillar  lda PA_PX
        lsr
        lsr
        lsr
        lsr
        ora #16
        sta ax
        lda PA_PX
        and #15
        ora #32
        sta bx
        lda PA_PZ
        lsr
        lsr
        lsr
        lsr
        ora #16
        sta az
        lda PA_PZ
        and #15
        ora #32
        sta bz
        lda #0
        sec
        sbc wd
        sta dep
        lda #0
        sbc wd + 1
        sta dep + 1
        #add16 dep, 0, fx
        #add16 dep, 0, ax
        #add16 dep, 0, bx
        #add16 dep, 48, fz
        #add16 dep, 48, az
        #add16 dep, 48, bz
        lda dep + 1
        bmi pi_out              ; behind the player
        cmp #2
        bcs +
pi_out  rts                     ; too close
+       sta fd
        lda #0
        sec
        sbc wl
        sta lat
        lda #0
        sbc wl + 1
        sta lat + 1
        #add16 lat, 48, fx
        #add16 lat, 48, ax
        #add16 lat, 48, bx
        #sub16 lat, 0, fz
        #sub16 lat, 0, az
        #sub16 lat, 0, bz
        lda fd                  ; far outside at the side: |lat| > depth / 2 + depth / 8 + 5
        lsr
        sta t24
        lsr
        lsr
        clc
        adc t24
        adc #5
        sta t24
        lda lat + 1
        bpl +
        eor #$ff
+       cmp t24
        beq +
        bcc +
        rts
+
        lda #0                  ; depth into 8192..16383
        sta nn
        lda dep + 1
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
        sta cutoff              ; (its sign)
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
        bit cutoff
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

        lda c8                  ; left and right edge
        clc
        adc #<644
        sta c8
        lda c8 + 1
        adc #>644
        sta c8 + 1
        lda c8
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
        lda #0
        sta cutoff
        sta cutoff + 1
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
        sec
        sbc lft
        sta cutoff
        lda #0
        sbc lft + 1
        sta cutoff + 1
        lda #0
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

        lda hw                  ; half height (hw + 1) / 2, at most 72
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
        bcc pi_half
+       lda #72
pi_half sta FH,x
        lda cutoff              ; the dots stick to the pillar
        and #3
        ldy fd
        ora FOGT,y
        sta FB,x
        ldy wid                 ; shades a pixel
        lda wid + 1
        beq +
        lda STEPT + 256,y
        jmp pi_step
+       lda STEPT,y
pi_step sta FS,x
        sta MUL_A
        lda cutoff
        sta MUL_B
        jsr mul_u8
        lda MUL_LO
        sta F0,x
        lda MUL_HI
        ldy cutoff + 1
        beq +
        clc
        adc FS,x
+       sta F1,x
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
