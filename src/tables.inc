; Lookup tables.

; View screen row start addresses, for VIEW_A; add back_off (0 or 4) to the
; high byte for VIEW_B. The HUD screen at SCREEN is written with fixed addresses.
row_lo:
    .byte <(VIEW_A+0*40), <(VIEW_A+1*40), <(VIEW_A+2*40), <(VIEW_A+3*40), <(VIEW_A+4*40)
    .byte <(VIEW_A+5*40), <(VIEW_A+6*40), <(VIEW_A+7*40), <(VIEW_A+8*40), <(VIEW_A+9*40)
    .byte <(VIEW_A+10*40), <(VIEW_A+11*40), <(VIEW_A+12*40), <(VIEW_A+13*40), <(VIEW_A+14*40)
    .byte <(VIEW_A+15*40), <(VIEW_A+16*40), <(VIEW_A+17*40), <(VIEW_A+18*40), <(VIEW_A+19*40)
    .byte <(VIEW_A+20*40), <(VIEW_A+21*40), <(VIEW_A+22*40), <(VIEW_A+23*40), <(VIEW_A+24*40)
row_hi:
    .byte >(VIEW_A+0*40), >(VIEW_A+1*40), >(VIEW_A+2*40), >(VIEW_A+3*40), >(VIEW_A+4*40)
    .byte >(VIEW_A+5*40), >(VIEW_A+6*40), >(VIEW_A+7*40), >(VIEW_A+8*40), >(VIEW_A+9*40)
    .byte >(VIEW_A+10*40), >(VIEW_A+11*40), >(VIEW_A+12*40), >(VIEW_A+13*40), >(VIEW_A+14*40)
    .byte >(VIEW_A+15*40), >(VIEW_A+16*40), >(VIEW_A+17*40), >(VIEW_A+18*40), >(VIEW_A+19*40)
    .byte >(VIEW_A+20*40), >(VIEW_A+21*40), >(VIEW_A+22*40), >(VIEW_A+23*40), >(VIEW_A+24*40)

; The M0 pillar ring was removed in M1.3: the draw list comes from
; build_view (src/project.asm); its tables are in src/viewtab.inc.
