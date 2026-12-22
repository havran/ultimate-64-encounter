; Root file of the 64tass build (build.py): the start address, which main.asm leaves to the
; assembler's settings, and the whole game.
* = $0801
.include "main.asm"
