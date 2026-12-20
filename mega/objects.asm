; Shots, enemies, explosions and messages in the view. Reference: place and put_objects in gen_scene.py.
;
; An object is an image of 31 columns (and an empty one) and 32 or 16 rows, scaled line by line into the patterns
; of its lines. A line whose pattern is used elsewhere too gets a copy of its own first (claim). Columns where a
; nearer pillar stands take the empty column of the image. The images lie in the RAM under the I/O area.

MSLOTS  = 16            ; all places: between two waves every one is for a sphere
SLOTS   = 9             ; places for objects: 0-2 the player's shots, 3-5 the enemies', 6, 7 saucers, 8 drone
K_SHOT  = 1             ; kinds (OKIND), 0 = empty
K_FOE   = 2
K_SAUCER = 3
K_DRONE = 4
K_BURST = 5             ; explosions: the first, the later picture
K_SMOKE = 6
K_GATE  = 7             ; its OAGE: which of two images
K_BALL  = 8             ; spheres between two waves; OAGE: 0 at the player's height, 1 above, 2 below
K_PRIZE = 9             ; something to collect: prizes.asm
VIEWH   = LINES
TEXTY   = 24            ; first line of a message in the game
GATEIMG = $5000         ; 2 * 512 bytes
POOL    = MAXP + 4 + ((SKYP - SPAREP) >> 8)     ; pages: those the pillars leave are for lines with objects
LASTLINE = 60           ; raster line at which drawing stops, so that the picture is never late
MAXW    = 63
MAXH    = 63
MAXBURST = 38
C_BLACK = 112
C_WHITE = 112 + 1       ; the colours that are the same in every mood, as colour numbers
C_YELLOW = 112 + 3
C_RED   = 112 + 9

OKIND   = $cd50         ; the objects
OAGE    = OKIND + MSLOTS ; of an explosion
OXF     = OAGE + MSLOTS  ; place: fraction, low, high
OXL     = OXF + MSLOTS
OXH     = OXL + MSLOTS
OZF     = OXH + MSLOTS
OZL     = OZF + MSLOTS
OZH     = OZL + MSLOTS
OVXL    = OZH + MSLOTS   ; steps
OVXH    = OVXL + MSLOTS
OVZL    = OVXH + MSLOTS
OVZH    = OVZL + MSLOTS
OHD     = OVZH + MSLOTS  ; heading
OTMR    = OHD + MSLOTS   ; time left
OMISC   = OTMR + MSLOTS  ; shots: 1 = it has bounced; saucers: the side they circle to
PKIND   = OMISC + MSLOTS ; those on the screen: kind
PWID    = PKIND + MSLOTS
PHEI    = PWID + MSLOTS
PTOP    = PHEI + MSLOTS
PLL     = PTOP + MSLOTS  ; left pixel, signed
PLH     = PLL + MSLOTS
PHL     = PLH + MSLOTS   ; hw
PHH     = PHL + MSLOTS
PORD    = PHH + MSLOTS   ; their order, far to near
TEXTBUF = PORD + MSLOTS  ; the message: characters
        .cerror TEXTBUF + 20 > $cf00, "too many fields"
COLT    = $0300         ; column of the image for every pixel
MINE    = $0200         ; not 0: the line has a pattern of its own

ob_n    = $15           ; objects on the screen
ob_i    = $16           ; the one at work
ob_free = $17           ; the next free page is behind this one
ob_w    = $18
ob_h    = $19
ob_m    = $1a           ; middle: lines from the horizon
ob_l    = $1b           ; 2: left
ob_k    = $1d           ; kind
ob_x    = $1e           ; first pixel - 1
ob_e    = $1f           ; last pixel
ob_st   = $20           ; 2: step
ob_ac   = $22           ; 2
ob_y    = $24           ; line
ob_c    = $25           ; lines left
ob_r    = $26           ; pillars farther away
ob_p    = $27           ; page of the image
ob_sgn  = $a5           ; not 0: below the horizon

objects ldx #VIEWH - 1
-       lda mine0,x
        sta MINE,x
        dex
        bpl -
        lda page
        sta ob_free
        jsr message
        lda gstate
        cmp #G_TITLE
        bne +
        jsr logo
+       lda #0
        sta ob_n
        sta ob_i
oo_in   ldx ob_i
        lda OKIND,x
        beq oo_next
        sta ob_k
        jsr place_it
oo_next inc ob_i
        lda ob_i
        cmp #MSLOTS
        bne oo_in
        lda ob_n
        beq oo_x
        lda #0
        sta ob_i
oo_out  ldy ob_i
        ldx PORD,y
        jsr draw_it
        bcs oo_x                ; no time left
        inc ob_i
        lda ob_i
        cmp ob_n
        bne oo_out
oo_x    lda #$35
        sta $01
        rts

; A = h8 * A / 256
ob_mul  sta MUL_B
        jsr mul_u8
        lda MUL_HI
        rts

; object X: is it on the screen, and where
place_it
        lda OXH,x
        sec
        sbc cx0
        cmp #CELLS
        bcs pl_no
        sta fx
        lda OZH,x
        sec
        sbc cz0
        cmp #CELLS
        bcs pl_no
        sta fz
        lda OXL,x
        sta PA_PX
        lda OZL,x
        sta PA_PZ
        jsr project
        bcc pl_go
pl_no   rts
pl_go   lda hw + 1
        bne +
        lda hw
        cmp #192
        bcc pl_h8
+       lda #192
pl_h8   sta MUL_A
        ldx ob_k
        cpx #K_BURST
        beq pl_bang
        cpx #K_SMOKE
        beq pl_bang
        lda sz_w - 1,x
        jsr ob_mul
        ldx ob_k
        clc
        adc sz_wa - 1,x
        sta ob_w
        lda sz_h - 1,x
        jsr ob_mul
        ldx ob_k
        clc
        adc sz_ha - 1,x
        cmp #MAXH
        bcc +
        lda #MAXH
+       sta ob_h
        jmp pl_mid
pl_bang ldx ob_i
        lda OAGE,x
        asl
        asl
        adc #64
        jsr ob_mul
        cmp #MAXBURST
        bcc +
        lda #MAXBURST
+       sta ob_w
        lsr
        lsr
        clc
        adc ob_w
        sta ob_h
pl_mid  ldx ob_k
        lda sz_m - 1,x
        jsr ob_mul
        sta ob_m
        ldy #1
        ldx ob_k
        cpx #K_SAUCER
        bcc pl_sgn
        dey
        cpx #K_BALL
        bne pl_sgn
        ldx ob_i
        lda OAGE,x
        bne +
        sta ob_m
+       lsr
        tay
pl_sgn  sty ob_sgn
        lda fd                  ; in the last cell it rises out of the mist
        cmp #FAR - RISE
        bcc pl_size
        lda #FAR
        sbc fd
        sta MUL_A
        lda ob_h
        jsr pl_part
        clc
        lda MUL_LO
        adc #RISE - 1
        sta MUL_LO
        bcc +
        inc MUL_HI
+       jsr pl_sh4
        sta ob_h
        lda ob_m
        jsr pl_part
        jsr pl_sh4
        sta ob_m
pl_size lda ob_w
        bne +
        inc ob_w
+       lda ob_h
        bne +
        inc ob_h
+       ldx #3                  ; left = c8 / 8 - w / 2
-       #half16 c8
        dex
        bne -
        lda ob_w
        lsr
        sta t24
        lda c8
        sec
        sbc t24
        sta ob_l
        lda c8 + 1
        sbc #0
        sta ob_l + 1
        bmi pl_left
        bne pl_off
        lda ob_l
        cmp #160
        bcs pl_off
        bcc pl_put
pl_left lda ob_l
        clc
        adc ob_w
        bcc pl_off              ; it ends left of the screen
        beq pl_off
pl_put  ldx ob_n
        lda ob_k
        sta PKIND,x
        lda ob_w
        sta PWID,x
        lda ob_h
        sta PHEI,x
        lsr
        sta t24
        lda #HALF
        sec
        sbc t24
        ldy ob_sgn
        beq +
        clc
        adc ob_m                ; below the horizon
        jmp pl_top
+       sec
        sbc ob_m
pl_top  sta PTOP,x
        lda ob_l
        sta PLL,x
        lda ob_l + 1
        sta PLH,x
        lda hw
        sta PHL,x
        lda hw + 1
        sta PHH,x
        ldy ob_n                ; into the order, behind equal ones
pl_ins  cpy #0
        beq pl_in
        ldx PORD - 1,y
        lda hw
        cmp PHL,x
        lda hw + 1
        sbc PHH,x
        bcs pl_in
        txa
        sta PORD,y
        dey
        jmp pl_ins
pl_in   lda ob_n
        sta PORD,y
        inc ob_n
pl_off  rts

pl_part sta MUL_B
        jmp mul_u8
pl_sh4  lda MUL_LO
        .for b = 0, b < 4, b += 1
        lsr MUL_HI
        ror
        .next
        rts

; the kinds: half the width of a pillar there * these / 256, + a constant (SIZES in gen_scene.py)
sz_w    .byte 16, 16, 84, 40, 64, 64, 56, 44, 26
sz_wa   .byte 1, 1, 0, 1, 0, 0, 0, 1, 1
sz_h    .byte 32, 32, 64, 50, 0, 0, 84, 84, 48
sz_ha   .byte 2, 2, 0, 1, 0, 0, 0, 2, 1
sz_m    .byte 64, 8, 20, 10, 20, 20, 0, 52, 0   ; below the horizon, from the saucer on above it
sz_img  .byte (>IMG), (>IMG) + 2, (>IMG) + 4, (>IMG2), (>IMG) + 8, (>IMG) + 12, >GATEIMG, BALLPG, (>GATEIMG) + 2
sz_rows .byte 1, 1, 0, 1, 0, 0, 1, 0, 1          ; 16 rows

; number X of those on the screen; carry set: no time left
draw_it ldy #0                  ; how many pillars are farther away
-       cpy found
        beq +
        stx ob_r
        ldx ORD,y
        lda FKL,x
        ldx ob_r
        cmp PHL,x
        sta ob_r
        stx tmp
        ldx ORD,y
        lda FKH,x
        ldx tmp
        sbc PHH,x
        bcs +
        iny
        bne -
+       iny
        sty ob_r                ; OWN below this: nothing nearer
        lda PKIND,x
        tay
        lda sz_img - 1,y
        sta ob_p
        ldy PWID,x              ; the columns
        lda STXL,y
        sta ob_st
        lda STXH,y
        sta ob_st + 1
        lsr
        sta ob_ac + 1
        lda ob_st
        ror
        sta ob_ac
        lda PLL,x
        sta ob_l
        clc
        adc PWID,x
        sta ob_e
        lda PLH,x
        bmi dw_cut
        lda ob_l
        tay
        lda ob_e
        bcs dw_wide             ; (carry of the sum: more than 255)
        cmp #160
        bcc dw_cols
dw_wide lda #160
        sta ob_e
        bne dw_cols
dw_cut  ldy ob_l                ; it begins left of the screen: skip those columns
-       lda ob_ac
        clc
        adc ob_st
        sta ob_ac
        lda ob_ac + 1
        adc ob_st + 1
        sta ob_ac + 1
        iny
        bne -
dw_cols sty ob_x                ; first pixel; ob_e: the one behind the last
        dec ob_x
        lda #0
        sta ob_c                ; visible columns
dw_col  lda OWN,y
        cmp ob_r
        lda #COLS
        bcs +
        lda ob_ac + 1
        inc ob_c
+       sta COLT,y
        lda ob_ac
        clc
        adc ob_st
        sta ob_ac
        lda ob_ac + 1
        adc ob_st + 1
        sta ob_ac + 1
        iny
        cpy ob_e
        bne dw_col
        dec ob_e
        lda ob_c
        bne +
        clc                     ; all behind pillars
        rts
+       lda ob_x
        sta dw_end + 1
        ldy PHEI,x              ; the lines
        sty ob_c
        lda STYL,y
        sta ob_st
        lda STYH,y
        sta ob_st + 1
        ldy PKIND,x
        lda sz_rows - 1,y
        beq +
        lsr ob_st + 1
        ror ob_st
+       lda ob_st + 1
        lsr
        sta ob_ac + 1
        lda ob_st
        ror
        sta ob_ac
        lda PTOP,x
        sta ob_y
dw_row  ldx ob_y
        cpx #VIEWH
        bcs dw_done
        lda #$35                ; is there time for one more line?
        sta $01
        lda $d011
        bmi +
        lda $d012
        cmp #TOPLINE + LINES
        bcs +
        cmp #LASTLINE
        bcs dw_late
+       lda #$34                ; the images are under the I/O area
        sta $01
        lda MINE,x
        bne +
        jsr claim
        bcs dw_next
+       lda PATNO,x
        sta dw_put + 2
        lda ob_ac + 1           ; row of the image * 32
        lsr
        lsr
        lsr
        clc
        adc ob_p
        sta dw_get + 2
        lda ob_ac + 1
        asl
        asl
        asl
        asl
        asl
        sta dw_get + 1
        ldy ob_e
dw_px   ldx COLT,y
dw_get  lda $ffff,x
        beq +
dw_put  sta $ff00,y
+       dey
dw_end  cpy #0
        bne dw_px
dw_next lda ob_ac
        clc
        adc ob_st
        sta ob_ac
        lda ob_ac + 1
        adc ob_st + 1
        sta ob_ac + 1
        inc ob_y
        dec ob_c
        bne dw_row
dw_done lda #$35
        sta $01
        clc
        rts
dw_late sec
        rts

; a pattern of its own for line X; carry set: there is none left. Keeps X
claim   ldy ob_free
        cpy poolend
        bcs +
        iny
        sty ob_free
        lda PATNO,x
        sta src + 1
        lda pgs,y
        sta dst + 1
        sta PATNO,x
        sta MINE,x
        stx ob_h
        jsr copy160
        ldx ob_h
        clc
+       rts

; the message in TEXTBUF, textlen characters, colour textcol
message lda textlen
        bne +
        rts
+
        asl                     ; its place: 80 - 5 * length / 2
        asl
        adc textlen
        lsr
        sta ob_x
        lda #80
        sec
        sbc ob_x
        sta ob_x
        lda #0
        sta ob_c
ms_row  lda ob_c
        clc
        adc msgtop
        tax
        lda MINE,x
        bne +
        jsr claim
        bcs ms_next
+       lda PATNO,x
        sta dst + 1
        lda #0
        sta dst
        lda ob_c                ; its shadow first, two lines lower and a pixel to the right
        sec
        sbc #2
        bcc +
        tay
        lda #C_BLACK
        ldx ob_x
        inx
        jsr ms_line
+       ldy ob_c
        cpy #14
        bcs ms_next
        lda textcol
        ldx ob_x
        jsr ms_line
ms_next inc ob_c
        lda ob_c
        cmp #16
        bne ms_row
        lda #0
        sta src
        rts

; line Y of the letters from pixel X, colour A
ms_line sta ob_i
        stx ob_e
        tya
        lsr
        tax
        lda fontlo,x
        sta src
        lda fonthi,x
        sta src + 1
        ldx #0
ms_char ldy TEXTBUF,x
        lda (src),y
        ldy ob_e
        asl
        asl
        asl
        asl
        sta ob_h
        .for b = 0, b < 4, b += 1
        asl ob_h
        bcc +
        lda ob_i
        sta (dst),y
+       iny
        .next
        iny
        sty ob_e
        inx
        cpx textlen
        bne ms_char
        rts

textlen .byte 0
poolend .byte 0                 ; the last page for lines
msgtop   .byte TEXTY
textcol .byte C_WHITE
fontlo  .for r = 0, r < 7, r += 1
        .byte <(FONT + 37 * r)
        .next
fonthi  .for r = 0, r < 7, r += 1
        .byte >(FONT + 37 * r)
        .next
FONT    .binary "scene_font.bin"        ; 7 rows of 0-9, A-Z, space: 4 bits

mine0   .for y = 0, y < VIEWH, y += 1   ; lines that have patterns of their own already: hills, clouds, stars
        .byte (y >= HALF - MIST - HILLS && y < HALF - MIST) || (y >= 10 && y < 26) || y == 3 || y == 6 || y == 29 || y == 33 || y == 38 || y == 43
        .next

        .align 256
STXL    .binary "scene_obj.bin"         ; steps in the image for a width, a height
STXH    = STXL + 64
STYL    = STXL + 128
STYH    = STXL + 192
