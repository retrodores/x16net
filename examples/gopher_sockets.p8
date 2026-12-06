%encoding iso
%import diskio
%import textio
%import sockets

gsockets {
    uword io_byte=memory("socket_byte",1,0)
    ubyte card

    sub select_card() -> bool {
        if diskio.f_open("card.cfg") {
            uword size=diskio.f_read(io_byte,1)
            diskio.f_close()
            if size==1 and select_code(@(io_byte)) { return true }
        }
        txt.print("Network card: T TexElec, C Calypso, Esc cancel\n")
        repeat {
            ubyte key=txt.waitkey()
            if key==27 { return false }
            if select_code(key) { return true }
        }
    }

    sub select_code(ubyte key) -> bool {
        when key {
            'T','t',212 -> card=sockets.TEXELEC
            'C','c',195 -> card=sockets.CALYPSO
            else -> return false
        }
        return true
    }

    sub initialize() -> ubyte {
        uword limit=diskio.load_raw("sockets.bin",$8800)
        if limit==0 or @($8815)!=83 or @($8816)!=79 or @($8817)!=67 or @($8818)!=75 or @($8819)!=1 { return 64 }
        if card==sockets.TEXELEC {
            if diskio.load_raw("x16net.bin",$8000)==0 or @($8024)!=88 or @($8025)!=49 or @($8026)!=54 or @($8027)!=78 { return 64 }
        } else {
            ubyte bank=@(0)
            @(0)=4
            limit=diskio.load_raw("net.bin",$a000)
            bool valid=limit!=0 and @($a000)==$4c and @($a00c)==$4c
            @(0)=bank
            if not valid { return 64 }
        }
        ubyte status
        status, void=sockets.init(card)
        return status
    }

    sub active_name() -> uword {
        when sockets.backend() {
            sockets.TEXELEC -> return "TEXELEC"
            sockets.CALYPSO -> return "CALYPSO"
            else -> return "NONE"
        }
    }

    sub connect(uword endpoint) -> ubyte, bool {
        ubyte status
        bool failed
        status,failed=sockets.connect(endpoint)
        return status,failed
    }

    sub shutdown() -> ubyte, bool {
        ubyte status
        bool failed
        status,failed=sockets.shutdown()
        return status,failed
    }

    sub disconnect() -> ubyte, bool {
        ubyte status
        bool failed
        status,failed=sockets.disconnect()
        return status,failed
    }

    sub read(ubyte length, uword buffer) -> ubyte, uword, bool {
        ubyte status
        uword count
        bool failed
        status,count,failed=sockets.read(length,buffer)
        return status,count,failed
    }

    sub put(ubyte value) -> ubyte, bool {
        @(io_byte)=value
        ubyte status
        bool failed
        status, void, failed=sockets.write(1,io_byte)
        return status, failed
    }

    sub get() -> ubyte, bool {
        ubyte status
        uword size
        status, size, void=sockets.read(1,io_byte)
        if size==1 { return @(io_byte),false }
        return status,true
    }
}
