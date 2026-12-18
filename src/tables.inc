; Lookup tables.

; screen row start addresses
row_lo:
    .byte <(SCREEN+0*40), <(SCREEN+1*40), <(SCREEN+2*40), <(SCREEN+3*40), <(SCREEN+4*40)
    .byte <(SCREEN+5*40), <(SCREEN+6*40), <(SCREEN+7*40), <(SCREEN+8*40), <(SCREEN+9*40)
    .byte <(SCREEN+10*40), <(SCREEN+11*40), <(SCREEN+12*40), <(SCREEN+13*40), <(SCREEN+14*40)
    .byte <(SCREEN+15*40), <(SCREEN+16*40), <(SCREEN+17*40), <(SCREEN+18*40), <(SCREEN+19*40)
    .byte <(SCREEN+20*40), <(SCREEN+21*40), <(SCREEN+22*40), <(SCREEN+23*40), <(SCREEN+24*40)
row_hi:
    .byte >(SCREEN+0*40), >(SCREEN+1*40), >(SCREEN+2*40), >(SCREEN+3*40), >(SCREEN+4*40)
    .byte >(SCREEN+5*40), >(SCREEN+6*40), >(SCREEN+7*40), >(SCREEN+8*40), >(SCREEN+9*40)
    .byte >(SCREEN+10*40), >(SCREEN+11*40), >(SCREEN+12*40), >(SCREEN+13*40), >(SCREEN+14*40)
    .byte >(SCREEN+15*40), >(SCREEN+16*40), >(SCREEN+17*40), >(SCREEN+18*40), >(SCREEN+19*40)
    .byte >(SCREEN+20*40), >(SCREEN+21*40), >(SCREEN+22*40), >(SCREEN+23*40), >(SCREEN+24*40)

; M0 pillar ring, far to near: heading angle (256 = full turn), half height
; in rows (1..9), width in columns, colour (far ones dark grey: depth cue).
PILLAR_COUNT = 8
pillar_angle:
    .byte $10, $38, $60, $90, $b8, $d8, $f0, $28
pillar_half:
    .byte 2, 2, 3, 3, 4, 5, 7, 9
pillar_width:
    .byte 1, 1, 1, 2, 2, 3, 4, 5
pillar_color:
    .byte 11, 11, 11, 12, 12, 0, 0, 0
