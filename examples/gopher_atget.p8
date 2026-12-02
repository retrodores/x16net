%encoding iso
%import gopher_packet

zget {
    ubyte[24] header
    uword announced
    uword announced_sum
    bool pending
    bool host_tcp_modem

    sub fetch(bool probe) -> ubyte {
        header[0]=0
        announced=$ffff
        announced_sum=$ffff
        zpacket.cancelled=false
        pending=false
        if not zpacket.queried {
            zpacket.identify("ATI4",&zpacket.version)
            zpacket.identify("ATI8",&zpacket.build)
            zpacket.queried=true
        }
        ; The emulator uses libcurl, which consumes a Gopher item type.
        ; ZiModem sends the path after the first slash verbatim instead.
        host_tcp_modem=is_host_tcp_modem()
        ; R0 (set by prepare) uses CR as the response line delimiter.
        if probe {
            if not zpacket.command("ATS45=3") { return 81 }
        } else {
            if not zpacket.command("ATS45=0") { return 81 }
        }
        uword ptr=&gopher.endpoint
        while @(ptr)!=0 {
            ubyte c=@(ptr)
            if not ((c>=48 and c<=57) or c==46 or c==45 or c==58 or
                    (c>=65 and c<=90) or (c>=97 and c<=122)) { return 82 }
            ptr++
        }
        pending=true
        if not zpacket.send("AT&G\x22gopher://") or not zpacket.send(&gopher.endpoint) or
           not zpacket.send_byte(47) or (host_tcp_modem and not zpacket.send_byte(49)) or
           not zpacket.send(&gopher.selector) or
           not zpacket.send_byte(34) or not zpacket.send_byte(13) { return 82 }
        zpacket.set_deadline(1500)
        if not zpacket.read_line() { return 83 }
        void gopher.copy(&header,&zpacket.line,24)
        if zpacket.prefix("ERROR") { pending=false return 83 }
        if not zpacket.prefix("[ 0 ") { return 83 }
        announced=number()
        if announced>gopher.CAPACITY { return 83 }
        if not probe {
            announced_sum=zpacket.number()
            if announced_sum>255 { return 83 }
        }
        while zpacket.line[zpacket.position]==32 { zpacket.position++ }
        if zpacket.line[zpacket.position]!=93 or zpacket.line[zpacket.position+1]!=0 { return 83 }
        gopher.started=cbm.RDTIM16()
        gopher.last_byte=gopher.started
        if probe and announced==0 {
            ; The uncached path can announce 0 and still send bytes. Capture
            ; them through the bounded idle window, including its final reply.
            capture(gopher.CAPACITY,90)
            uword endptr=gopher.page+gopher.received
            if gopher.received>=4 and @(endptr-4)==13 and @(endptr-3)==79 and
               @(endptr-2)==75 and @(endptr-1)==13 {
                gopher.received-=4
                pending=false
            }
        } else {
            ; The cached header counts only body bytes, never the modem's
            ; trailer. Receive those bytes before treating any text as status.
            capture(announced,750)
            if gopher.received==announced {
                zpacket.set_deadline(180)
                if zpacket.read_line() {
                    if zpacket.prefix("OK") and zpacket.line[zpacket.position]==0 {
                        pending=false
                    }
                }
            }
        }
        if gopher.received>0 {
            gopher.diag_progress(gopher.received)
            gopher.diag_bytes(gopher.page,gopher.received)
            gopher.scanned=0
            gopher.dot_state=0
            gopher.scan_terminator(gopher.page,gopher.received)
        }
        void,gopher.uart_lsr,gopher.uart_msr,void=x16net.status()
        if zpacket.cancelled { return 66 }
        if pending or gopher.diag_line_status!=0 { return 85 }
        if announced==0 { return 84 }
        if not probe {
            ubyte sum=0
            uword i=0
            while i<gopher.received { sum+=@(gopher.page+i) i++ }
            if sum!=(announced_sum as ubyte) { return 86 }
        }
        return 0
    }

    sub is_host_tcp_modem() -> bool {
        str signature="X16 host TCP modem - "
        ubyte i
        for i in 0 to len(signature)-1 {
            if zpacket.version[i]!=signature[i] { return false }
        }
        return true
    }

    sub number() -> uword {
        while zpacket.line[zpacket.position]==32 { zpacket.position++ }
        uword value=0
        ubyte digits=0
        while zpacket.line[zpacket.position]>=48 and zpacket.line[zpacket.position]<=57 {
            if digits==4 { return $ffff }
            value=value*10+zpacket.line[zpacket.position]-48
            digits++
            zpacket.position++
        }
        if digits==0 { return $ffff }
        return value
    }

    sub capture(uword target,uword idle_ticks) {
        ; Batch UART reads and calculate both checksums after the last byte.
        while gopher.received<target {
            ubyte status
            uword count
            status,count,void=x16net.read(min(32,target-gopher.received) as ubyte,gopher.page+gopher.received)
            gopher.received+=count
            uword now=cbm.RDTIM16()
            if count!=0 { gopher.last_byte=now }
            if status==x16net.ERR_IOERR { gopher.diag_line_status=1 break }
            if status!=0 and status!=x16net.ERR_AGAIN { break }
            if cbm.GETIN2()==27 { zpacket.cancelled=true break }
            if now-gopher.last_byte>=idle_ticks or now-gopher.started>=900 { break }
        }
    }

    sub cleanup() -> ubyte {
        if pending {
            void zpacket.send_byte(3)
            zpacket.set_deadline(180)
            while zpacket.read_line() {
                if zpacket.prefix("OK") or zpacket.prefix("ERROR") { break }
            }
        }
        if zpacket.command("ATS45=0") { return 0 }
        return 71
    }
}
