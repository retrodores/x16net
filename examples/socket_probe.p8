%encoding iso
%memtop $8000
%import gopher_client
%import gopher_address
%import textio

main {
    ubyte[128] config
    ubyte[256] buffer
    uword count
    uword checksum

    sub start() {
        gtrace.initialize()
        if not gsockets.select_card() { return }
        ubyte status=gsockets.initialize()
        gtrace.start_record("ACTIVE BACKEND ")
        gtrace.field(gsockets.active_name())
        gtrace.field(" INIT STATUS ")
        gtrace.number(status)
        gtrace.finish()
        if status!=0 {
            txt.print("Network card or driver initialization failed.\n")
            return
        }
        if not address() {
            gtrace.event("FAIL INVALID FIXTURE.CFG")
            void,void=sockets.shutdown()
            return
        }
        bool first=exchange(40,52824)
        bool second=first and exchange(40,52824)
        void gopher.copy(&gopher.selector,"/timing-gap-close",256)
        bool delayed=second and exchange(4867,33302)
        if delayed { gtrace.event("PASS 40 BYTES CHECKSUM 52824, DELAYED RESPONSE AND RECONNECT PASS") }
        else { gtrace.event("FAIL FIXTURE TRANSFER") }
        void,void=sockets.shutdown()
    }

    sub address() -> bool {
        if not diskio.f_open("fixture.cfg") { return false }
        uword size=diskio.f_read(&config,127)
        diskio.f_close()
        if size<2 or config[0]!=64 { return false }
        ubyte end=1
        while end<size and config[end]>32 { end++ }
        config[end]=0
        if not gaddress.split(&config+1) { return false }
        gaddress.compose(&gopher.endpoint)
        void gopher.copy(&gopher.selector,"/x16net-fixture",256)
        return true
    }

    sub exchange(uword expected, uword expected_checksum) -> bool {
        count=0
        checksum=0
        if not gopher.begin(false) { return false }
        uword start=cbm.RDTIM16()
        bool eof=false
        while cbm.RDTIM16()-start<600 and count<=expected {
            ubyte status
            uword size
            status,size,void=sockets.read(17,&buffer)
            if status>1 and status!=6 { break }
            ubyte i=0
            while i<size {
                checksum=(checksum<<1 | checksum>>15)+buffer[i]
                i++
            }
            count+=size
            if size>0 or status!=6 { gopher.carrier_pending=false }
            if status==6 and gopher.end_of_carrier() { eof=true break }
        }
        gopher.close()
        gtrace.start_record("FIXTURE bytes=")
        gtrace.number(count)
        gtrace.field(" checksum=")
        gtrace.number(checksum)
        gtrace.finish()
        return eof and gopher.close_status==0 and count==expected and checksum==expected_checksum
    }
}
