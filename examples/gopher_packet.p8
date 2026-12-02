%encoding iso
%import gopher_client
%import conv

zpacket {
    const ubyte PACKET_SIZE=16
    ubyte[80] line
    ubyte[24] version
    ubyte[24] build
    ubyte[PACKET_SIZE] payload
    uword connection
    ubyte position
    ubyte size
    ubyte packet_crc
    uword deadline_start
    uword deadline_ticks
    bool notice
    bool cancelled
    bool io_error
    bool queried
    ubyte failure_stage    ; Zero after successful setup, otherwise see setup steps in fetch().
    bool command_ready

    sub send_byte(ubyte value) -> bool {
        uword start=cbm.RDTIM16()
        repeat {
            ubyte status
            bool failed
            status,failed=x16net.put_byte(value)
            if not failed { return true }
            if status!=x16net.ERR_AGAIN or cbm.RDTIM16()-start>90 { return false }
        }
    }

    sub send(uword ptr) -> bool {
        while @(ptr)!=0 {
            if not send_byte(@(ptr)) { return false }
            ptr++
        }
        return true
    }

    sub receive_byte() -> ubyte {
        while cbm.RDTIM16()-deadline_start<deadline_ticks {
            ubyte value
            bool failed
            value,failed=x16net.get_byte()
            if not failed { return value }
            if value!=x16net.ERR_AGAIN { break }
            if cbm.GETIN2()==27 { cancelled=true break }
        }
        io_error=true
        return 0
    }

    sub set_deadline(uword ticks) {
        deadline_start=cbm.RDTIM16()
        deadline_ticks=ticks
        io_error=false
    }

    sub read_line() -> bool {
        ubyte i=0
        repeat {
            ubyte c=receive_byte()
            if io_error { return false }
            if c==13 {
                if i>0 { break }
            } else if c!=10 {
                if i>=79 { return false }
                line[i]=c
                i++
            }
        }
        line[i]=0
        return true
    }

    sub prefix(uword ptr) -> bool {
        ubyte i=0
        while @(ptr)!=0 {
            if line[i]!=@(ptr) { return false }
            i++
            ptr++
        }
        position=i
        return true
    }

    sub number() -> uword {
        while line[position]==32 { position++ }
        uword n=0
        ubyte digits=0
        while line[position]>=48 and line[position]<=57 {
            if digits==3 { return 65535 }
            n=n*10+line[position]-48
            position++
            digits++
        }
        if digits==0 { return 65535 }
        return n
    }

    sub command(uword ptr) -> bool {
        if not send(ptr) or not send_byte(13) { return false }
        set_deadline(90)
        return read_line() and prefix("OK") and line[position]==0
    }

    sub identify(uword request,uword destination) {
        if not send(request) or not send_byte(13) { return }
        set_deadline(90)
        if not read_line() { return }
        void gopher.copy(destination,&line,24)
        ; Firmware revisions differ on whether they append an OK.
        set_deadline(8)
        void read_line()
    }

    ; 0=data, 1=empty, 2=wire/framing error, 3=CRC mismatch.
    sub read_packet() -> ubyte {
        while read_line() {
            if prefix("NO CARRIER") { notice=true continue }
            if line[0]!=91 { return 2 }
            position=1
            uword id=number()
            uword length=number()
            uword crc=number()
            while line[position]==32 { position++ }
            if line[position]!=93 or line[position+1]!=0 or length>PACKET_SIZE or crc>255 { return 2 }
            if length==0 {
                if crc!=0 or (id!=0 and id!=connection) { return 2 }
                return 1
            }
            if id!=connection or connection==0 { return 2 }
            size=length as ubyte
            packet_crc=crc as ubyte
            ; Read the complete frame before calculating CRC.
            for ubyte i in 0 to size-1 {
                payload[i]=receive_byte()
                if io_error { return 2 }
            }
            ubyte actual=0
            for ubyte i in 0 to size-1 {
                actual^=payload[i]
                repeat 8 {
                    bool low=(actual&1)!=0
                    actual>>=1
                    if low { actual^=$8c }
                }
            }
            if actual!=packet_crc { return 3 }
            return 0
        }
        return 2
    }

    sub poll() -> ubyte {
        if not send_byte(17) { return 2 }
        set_deadline(90)
        ubyte result=read_packet()
        if result==3 {
            if not send("ATL0") or not send_byte(13) { return 3 }
            set_deadline(90)
            result=read_packet()
            if result!=0 { return 3 }
        }
        return result
    }

    sub fetch() -> ubyte {
        failure_stage=0
        cancelled=false
        command_ready=true
        connection=0
        notice=false
        if not queried {
            identify("ATI4",&version)
            identify("ATI8",&build)
            queried=true
        }
        if cancelled { return 66 }
        ; Preserve the failing setup step for the end-of-pass journal.
        failure_stage=1
        if not command("ATX1S40=16S45=0") { return 71 }
        failure_stage=2
        if not command("AT&D") { return 71 }
        failure_stage=3
        if not command("AT&M") { return 71 }
        failure_stage=4
        if not command("ATF3") { return 71 }
        failure_stage=5
        if poll()!=1 { return 71 }
        failure_stage=0
        uword endpoint=&gopher.endpoint
        while @(endpoint)!=0 {
            ubyte ch=@(endpoint)
            if not ((ch>=48 and ch<=57) or (ch>=65 and ch<=90) or
                    (ch>=97 and ch<=122) or ch==45 or ch==46 or ch==58) { return 72 }
            endpoint++
        }
        if not send("ATC\x22") or not send(&gopher.endpoint) or not send_byte(34) or not send_byte(13) { return 72 }
        set_deadline(600)
        if not read_line() or not prefix("CONNECT ") { return 72 }
        uword id=number()
        if id==0 or id>255 or line[position]!=0 { return 72 }
        connection=id

        uword count=0
        while gopher.selector[count as ubyte]!=0 { count++ }
        ; ATT accepts exactly the requested byte count immediately after CR.
        if not send("ATT") or not send(conv.str_uw(count+2)) or not send_byte(13) { return 73 }
        command_ready=false
        if not send(&gopher.selector) or not send_byte(13) or not send_byte(10) { return 73 }
        set_deadline(90)
        if not read_line() { return 73 }
        command_ready=true
        if not prefix("OK") { return 73 }

        ubyte empty_after_close=0
        gopher.started=cbm.RDTIM16()
        gopher.last_byte=gopher.started
        gopher.scanned=0
        gopher.dot_state=0
        repeat {
            gopher.diag_carrier()
            ubyte result=poll()
            if cancelled { return 66 }
            if result>=2 { return 74+result }
            uword now=cbm.RDTIM16()
            gopher.diag_carrier()
            if result==0 {
                empty_after_close=0
                gopher.last_byte=now
                gopher.received+=size
                gopher.diag_bytes(&payload,size)
                gopher.scanned=0
                gopher.scan_terminator(&payload,size)
                if gopher.terminated { return 0 }
            } else {
                if notice or gopher.diag_dcd!=$ffff {
                    empty_after_close++
                    if empty_after_close>=3 and now-gopher.last_byte>=15 { return 69 }
                }
                while cbm.RDTIM16()==now { }
            }
            if now-gopher.last_byte>600 or now-gopher.started>2400 or gopher.received>=60000 { return 65 }
        }
    }

    sub cleanup() -> ubyte {
        ; A partial fixed-length ATT write can leave the modem waiting for raw bytes.
        if not command_ready { return 71 }
        ; Clear leftover payload after rejecting a header before parsing AT replies.
        uword start=cbm.RDTIM16()
        uword last=start
        repeat {
            ubyte value
            bool failed
            value,failed=x16net.get_byte()
            uword now=cbm.RDTIM16()
            if not failed { last=now }
            if now-last>=3 or now-start>=30 { break }
        }
        bool stopped=command("ATH")
        bool restored=command("ATF0X0S40=127S45=0")
        if stopped and restored { return 0 }
        return 71
    }
}
