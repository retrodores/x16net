; Single-stream TCP adapter. Independent of the vendor binary implementations.
.cpu "65c02"
* = $8800
    jmp init
    jmp shutdown
    jmp connect
    jmp disconnect
    jmp read
    jmp write
    jmp backend
    .byte $53,$4f,$43,$4b,1,0,7
    .word finish-$8800

TEXELEC = 1
CALYPSO = 2
AGAIN = 1
TIMEOUT = 2
BAD_ARGUMENT = 3
NOCARD = 4
STATE = 5
EOF_CODE = 6
IOERR = 7
CALYPSO_BANK = 4

init:
    ldx active
    bne unavailable
    cmp #TEXELEC
    beq texelec_init
    cmp #CALYPSO
    bne badarg
    jsr calypso_identity
    cmp #$42
    bne no_card
    lda #CALYPSO
    bra initialized
texelec_init:
    lda #4
    ldx #$e0
    ldy #$9f
    jsr $8000
    bcs init_failed
    lda #$80
    ldx #0
    ldy #0
    jsr $8015
    jsr $8018
    bcc +
    pha
    jsr $8003
    pla
    sec
    rts
+   lda #TEXELEC
initialized:
    sta active
ok:
    lda #0
    clc
    rts
init_failed:
    rts
badarg:
    lda #BAD_ARGUMENT
    bra error
no_card:
    lda #NOCARD
    bra error
unavailable:
    lda #STATE
error:
    sec
    rts
backend:
    lda active
    clc
    rts

shutdown:
    lda active
    beq ok
    cmp #TEXELEC
    bne +
    jsr $8003
    bra cleared
+   lda connected
    beq ok_clear
    jsr disconnect
    bra cleared
ok_clear:
    jsr ok
cleared:
    stz active
    stz connected
    rts

; XY is a NUL-terminated hostname:port in unbanked RAM.
connect:
    lda active
    beq unavailable
    cmp #TEXELEC
    bne +
    jmp $801b
+   lda connected
    bne unavailable
    stx source+1
    sty source+2
    stz host_length
    stz port
    stz port+1
    ldx #0
-   jsr source
    cmp #$3a
    beq parse_port
    cmp #$21
    bcc badarg
    sta host,x
    inx
    cpx #94
    bcc -
    bra badarg
parse_port:
    cpx #0
    beq badarg
    stx host_length
    inx
    ldy #0
port_digit:
    jsr source
    beq port_done
    sec
    sbc #$30
    cmp #10
    bcs badarg
    pha
    lda port
    sta twice
    lda port+1
    sta twice+1
    asl twice
    rol twice+1
    bcs invalid_digit
    asl port
    rol port+1
    bcs invalid_digit
    asl port
    rol port+1
    bcs invalid_digit
    asl port
    rol port+1
    bcs invalid_digit
    lda port
    adc twice
    sta port
    lda port+1
    adc twice+1
    sta port+1
    bcs invalid_digit
    pla
    adc port
    sta port
    bcc +
    inc port+1
    beq badarg
+   inx
    iny
    cpy #6
    bcc port_digit
    bra badarg
invalid_digit:
    pla
    bra badarg
port_done:
    lda port
    ora port+1
    beq badarg
    jsr enter_driver
    lda #<host
    sta $04
    lda #>host
    sta $05
    lda host_length
    sta $06
    jsr $a00f
    lda $15
    bne connect_error
    lda $14
    cmp #4
    bne connect_error
    ldx #4
-   stz $04,x
    inx
    cpx #24
    bne -
    lda #4
    sta $14
    lda #1
    sta $16
    lda port
    sta $17
    lda port+1
    sta $18
    jsr $a000
    lda $04
    bne connect_error
    jsr leave_driver
    jsr $ffde
    sta start
connect_wait:
    jsr calypso_poll
    and #6
    cmp #2
    beq connect_ok
    cmp #4
    beq connect_refused
    jsr $ffde
    sec
    sbc start
    cmp #180
    bcc connect_wait
    jsr close_calypso
    lda #TIMEOUT
    bra error
connect_refused:
    jsr close_calypso
    lda #IOERR
    bra error
connect_error:
    jsr leave_driver
    lda #IOERR
    bra error
connect_ok:
    inc connected
    jmp ok
source:
    lda $ffff,x
    rts

disconnect:
    lda active
    cmp #TEXELEC
    bne +
    jmp $801e
+   cmp #CALYPSO
    bne unavailable
    lda connected
    beq already_closed
    jsr close_calypso
already_closed:
    stz connected
    jmp ok

close_calypso:
    jsr enter_driver
    stz $04
    jsr $a003
    jmp leave_driver

read:
    pha
    lda active
    cmp #TEXELEC
    bne +
    pla
    jmp $800c
+   lda #9
    bra transfer
write:
    pha
    lda active
    cmp #TEXELEC
    bne +
    pla
    jmp $800f
+   lda #6
transfer:
    sta transfer_call+1
    pla
    sta requested
    cmp #1
    bcs +
    ; Calypso's release-9 receive implementation is only used in <=255 chunks.
    lda #255
+   sta amount
    stx buffer
    sty buffer+1
    cpy #2
    bcc transfer_badarg
    txa
    clc
    adc amount
    tya
    adc #0
    cmp #$80
    bcs transfer_badarg
    lda connected
    beq transfer_state
    jsr calypso_poll
    ldx transfer_call+1
    cpx #9
    bne require_connected
    lsr a
    bcs call_transfer
    asl a
require_connected:
    and #2
    beq transfer_eof
    cpx #9
    beq transfer_again
call_transfer:
    jsr enter_driver
    stz $04
    lda amount
    sta $05
    stz $06
    lda buffer
    sta $07
    lda buffer+1
    sta $08
transfer_call:
    jsr $a009
    lda $04
    ldx $05
    ldy $06
    jsr leave_driver
    cmp #0
    bne transfer_ioerr
    cpy #0
    bne transfer_ioerr
    cpx amount
    beq +
    bcs transfer_ioerr
+   cpx requested
    beq transfer_ok
    lda #AGAIN
    sec
    rts
transfer_ok:
    jmp ok
transfer_badarg:
    lda #BAD_ARGUMENT
    bra no_bytes
transfer_state:
    lda #STATE
    bra no_bytes
transfer_eof:
    lda #EOF_CODE
    bra no_bytes
transfer_again:
    lda #AGAIN
    bra no_bytes
transfer_ioerr:
    lda #IOERR
no_bytes:
    ldx #0
    ldy #0
    sec
    rts

; Firmware release 9 exposes a fixed signature at shared-buffer offset 9.
calypso_identity:
    php
    sei
    lda #1
    sta $9f3f
    stz $9f3f
    lda #2
    jsr spi_byte
    lda #9
    jsr spi_byte
    lda #0
    jsr spi_byte
    lda #0
    jsr spi_byte
    ldx #1
    stx $9f3f
    plp
    rts
spi_byte:
    sta $9f3e
    ; More than the 10 SPI clocks required at 8 MHz.
    .rept 8
        nop
    .endrept
    lda $9f3e
    rts

calypso_poll:
    jsr enter_driver
    jsr $a00c
    lda $04
    jmp leave_driver

; Save the caller's bank, IRQ-enable flag, and all scratch touched by NET.BIN.
enter_driver:
    php
    pla
    sta saved_flags
    sei
    lda $00
    sta saved_bank
    lda #CALYPSO_BANK
    sta $00
    ldx #25
-   lda $02,x
    sta saved_zp,x
    dex
    bpl -
    rts
leave_driver:
    pha
    phx
    ldx #25
-   lda saved_zp,x
    sta $02,x
    dex
    bpl -
    lda saved_bank
    sta $00
    lda saved_flags
    pha
    plp
    plx
    pla
    rts

active: .byte 0
connected: .byte 0
saved_bank: .byte 0
saved_flags: .byte 0
saved_zp: .fill 26,0
host: .fill 94,0
host_length: .byte 0
port: .word 0
twice: .word 0
start: .byte 0
requested: .byte 0
amount: .byte 0
buffer: .word 0
finish:
.cerror finish > $a000, "sockets.bin exceeds its reserved range"
