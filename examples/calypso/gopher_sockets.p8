; Direct Calypso transport for the shared browser. Calls Gillham's libnet
; bindings with the release-9 argument block temporarily in zero page.
%encoding iso
%import libnet
%import diskio
%import syslib

gsockets {
    ubyte card
    bool connected
    ubyte[24] @shared args
    ubyte[26] @shared saved_zp
    ubyte @shared saved_bank
    ubyte @shared saved_flags
    uword io_byte=memory("calypso_byte",1,0)
    ubyte[94] host

    sub select_card() -> bool {
        card=2
        return true
    }

    sub active_name() -> uword {
        return "CALYPSO"
    }

    sub initialize() -> ubyte {
        if not card_present() { return 4 }
        ubyte bank=@(0)
        @(0)=4
        uword limit=diskio.load_raw("net.bin",$a000)
        bool valid=limit==$a652 and @($a000)==$4c and @($a00f)==$4c
        @(0)=bank
        if not valid { return 64 }
        connected=false
        return 0
    }

    sub connect(uword endpoint) -> ubyte, bool {
        if connected { return 5,true }
        ubyte size=0
        while @(endpoint+size)!=58 {
            if @(endpoint+size)==0 or size==93 { return 3,true }
            host[size]=@(endpoint+size)
            size++
        }
        if size==0 { return 3,true }
        uword port=0
        uword cursor=endpoint+size+1
        while @(cursor)!=0 {
            ubyte digit=@(cursor)
            if digit<48 or digit>57 or port>6553 or port==6553 and digit>53 { return 3,true }
            port=port*10+digit-48
            cursor++
        }
        if port==0 { return 3,true }

        args[0]=lsb(&host)
        args[1]=msb(&host)
        args[2]=size
        enter_driver()
        net.net_gethostbyname()
        leave_driver()
        if args[16]!=4 or args[17]!=0 { return 7,true }
        sys.memset(&args+4,20,0)
        args[16]=4
        args[18]=1
        args[19]=lsb(port)
        args[20]=msb(port)
        enter_driver()
        net.net_open()
        leave_driver()
        if args[0]!=0 { return 7,true }
        connected=true
        uword start=cbm.RDTIM16()
        while cbm.RDTIM16()-start<180 {
            ubyte state=poll()
            if state&2!=0 { return 0,false }
            if state&4!=0 { void,void=disconnect() return 7,true }
        }
        void,void=disconnect()
        return 2,true
    }

    sub poll() -> ubyte {
        enter_driver()
        net.net_poll()
        leave_driver()
        return args[0]
    }

    sub disconnect() -> ubyte, bool {
        if connected {
            args[0]=0
            enter_driver()
            net.net_close()
            leave_driver()
            connected=false
        }
        return 0,false
    }

    sub shutdown() -> ubyte, bool {
        void,void=disconnect()
        return 0,false
    }

    sub put(ubyte value) -> ubyte, bool {
        if not connected { return 5,true }
        if poll()&2==0 { return 6,true }
        @(io_byte)=value
        transfer_args(1,io_byte)
        enter_driver()
        net.net_send()
        leave_driver()
        if args[0]!=0 { return 7,true }
        if args[1]!=1 { return 1,true }
        return 0,false
    }

    sub get() -> ubyte, bool {
        ubyte status
        uword size
        status,size,void=read(1,io_byte)
        if size==1 { return @(io_byte),false }
        return status,true
    }

    sub read(ubyte length, uword buffer) -> ubyte, uword, bool {
        if not connected { return 5,0,true }
        ubyte state=poll()
        if state&1==0 {
            if state&2!=0 { return 1,0,true }
            return 6,0,true
        }
        ubyte amount=length
        if amount==0 { amount=255 }
        transfer_args(amount,buffer)
        enter_driver()
        net.net_recv()
        leave_driver()
        if args[0]!=0 or args[2]!=0 or args[1]>amount { return 7,0,true }
        if args[1]!=length { return 1,args[1] as uword,true }
        return 0,args[1] as uword,false
    }

    sub transfer_args(ubyte size, uword buffer) {
        args[0]=0
        args[1]=size
        args[2]=0
        args[3]=lsb(buffer)
        args[4]=msb(buffer)
    }

    asmsub card_present() clobbers(X,Y) -> bool @A {
        %asm {{
            php
            sei
            lda #1
            sta $9f3f
            stz $9f3f
            lda #2
            jsr transfer
            lda #9
            jsr transfer
            lda #0
            jsr transfer
            lda #0
            jsr transfer
            ldx #1
            stx $9f3f
            cmp #$42
            beq present
            dex
present     txa
            plp
            rts
transfer    sta $9f3e
            .rept 8
                nop
            .endrept
            lda $9f3e
            rts
        }}
    }

    asmsub enter_driver() clobbers(A,X,Y) {
        %asm {{
            php
            sei
            pla
            sta p8v_saved_flags
            lda $00
            sta p8v_saved_bank
            lda #4
            sta $00
            ldx #25
-           lda $02,x
            sta p8v_saved_zp,x
            dex
            bpl -
            ldx #23
-           lda p8v_args,x
            sta $04,x
            dex
            bpl -
            rts
        }}
    }

    asmsub leave_driver() clobbers(A,X,Y) {
        %asm {{
            ldx #23
-           lda $04,x
            sta p8v_args,x
            dex
            bpl -
            ldx #25
-           lda p8v_saved_zp,x
            sta $02,x
            dex
            bpl -
            lda p8v_saved_bank
            sta $00
            lda p8v_saved_flags
            pha
            plp
            rts
        }}
    }
}
