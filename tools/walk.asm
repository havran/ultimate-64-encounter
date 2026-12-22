; The game with a scripted 60 s walk instead of the joystick (tools/test_walk.py): up + left and
; up + right in turn, 128 logic ticks each: the S-curve walk of docs/PERFORMANCE.md.
; -D WALK=1, 2 or 3 chooses the place it starts from.
; The game's own files stay as they are: three places are patched below.
; The meter (pass_meter, src/hud.asm) reads the port, so all passes land in its class "idle".
WALK_WINDOWS = 60       ; seconds (HUD windows of 50 logic ticks)

.if WALK == 1           ; the game's start
WALK_X = START_POS
WALK_Z = START_POS
WALK_H = 0
.elsif WALK == 2        ; walk 2 of M2.4h
WALK_X = $7a40
WALK_Z = $6b90
WALK_H = $20
.else                   ; the heavy scene of M2.4h: many near pillars
WALK_X = $cec4
WALK_Z = $96a1
WALK_H = $b7
.endif

* = $0801
.include "main.asm"

; instead of world_init (src/world.asm)
walk_init:
    lda #0
    sta PX_F
    sta PZ_F
    sta HEAD_F
    sta COLL_FLASH
    lda #WALK_H
    sta heading
    lda #<WALK_X
    sta PX_L
    lda #>WALK_X
    sta PX_H
    lda #<WALK_Z
    sta PZ_L
    lda #>WALK_Z
    sta PZ_H
    rts

; instead of joy_tick (src/input.asm): one call per logic tick
walk_tick:
    inc walk_n
    bne wt_same
    inc walk_n+1
wt_same:
    lda walk_n
    asl                     ; bit 7: the half of the S
    lda #$fa                ; up + left
    bcc wt_set
    lda #$f6                ; up + right
wt_set:
    sta joy
    rts

; instead of the first two instructions at pm_wdig: once a second, A = worst pass
walk_window:
    ora #$30
    sta MET_ROW+MET_W_COL
    lda pm_passes
    ldx walk_w
    sta walk_log,x
    inx
    stx walk_w
    cpx #WALK_WINDOWS
    beq walk_done
    jmp pm_wdig+5
walk_done:
    jmp walk_done           ; the test stops here and reads walk_log and the histogram

walk_n:
    .word $ffff             ; the first tick is number 0
walk_w:
    .byte 0
walk_log:
    .fill WALK_WINDOWS, 0
walk_end:
    .cerror walk_end > $3e00, "the walk code reaches the tables at $3e00"

* = world_init
    jmp walk_init
* = joy_tick
    jmp walk_tick
* = pm_wdig
    jmp walk_window
