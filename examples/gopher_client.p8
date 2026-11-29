; Gopher protocol core shared by the demo and its emulator tests.
; RFC 1436. Wire strings use ISO/ASCII, independently of display rendering.
%import x16net
%import gopher_trace
%import diskio
%import syslib

gopher {
    const uword CAPACITY = 8192
    const uword RECEIVE_LIMIT = 60000
    uword overflow_buffer=memory("gopher_overflow", 32, 0)
    ubyte[128] endpoint
    ubyte[256] selector
    uword page = memory("gopher_page", 8193, 0)
    uword[256] lines
    uword length
    uword count
    ubyte kind = '1'
    ubyte status
    bool failed
    bool truncated
    bool terminated
    uword started
    uword last_byte
    ubyte[128] next_endpoint
    ubyte[256] next_selector
    ubyte next_kind
    uword field_end
    uword line_end
    uword received
    ubyte receive_status
    ubyte close_status
    ubyte uart_lsr
    ubyte uart_msr
    ubyte tail_size
    ubyte[4] tail_bytes
    uword carrier_lost
    bool carrier_pending
    bool drain_cutoff
    uword scanned
    ubyte dot_state

    ; Scan only newly received bytes. 0 means start of line, 1 a dot,
    ; 2 a dot followed by CR, and 3 any other position in a line.
    sub scan_terminator(uword buffer, uword size) {
        while scanned<size {
            ubyte value=@(buffer+scanned)
            scanned++
            if value==10 {
                if dot_state==1 or dot_state==2 {
                    terminated=true
                    return
                }
                dot_state=0
            } else if dot_state==0 and value=='.' {
                dot_state=1
            } else if dot_state==1 and value==13 {
                dot_state=2
            } else {
                dot_state=3
            }
        }
    }

    sub initialize() -> bool {
        if diskio.load_raw("x16net.bin", $8000) == 0 { status=64 return false }
        status, failed = x16net.init(4, $9fe0)
        if failed { return false }
        status, failed = x16net.set_timeout($80, 0)
        if failed { return false }
        status, failed = x16net.prepare()
        return not failed
    }

    sub copy(uword destination, uword source, uword capacity) -> bool {
        uword i=0
        while i<capacity-1 {
            @(destination+i)=@(source+i)
            if @(source+i)==0 { return true }
            i++
        }
        @(destination+i)=0
        return @(source+i)==0
    }

    sub put(ubyte value) -> bool {
        uword since=cbm.RDTIM16()
        repeat {
            status, failed = x16net.put_byte(value)
            if not failed { return true }
            if status!=x16net.ERR_AGAIN { return false }
            if cbm.RDTIM16()-since>1800 { status=65 return false }
            if cbm.GETIN2()==27 { status=66 return false }
        }
    }

    sub get() -> bool {
        repeat {
            if cbm.RDTIM16()-started>18000 { status=65 return false }
            if cbm.GETIN2()==27 { status=66 return false }
            status, failed = x16net.get_byte()
            if not failed {
                carrier_pending=false
                last_byte=cbm.RDTIM16()
                return true
            }
            if status==x16net.ERR_EOF {
                if end_of_carrier() { return false }
            } else if status!=x16net.ERR_AGAIN { return false }
            else { carrier_pending=false }
            if cbm.RDTIM16()-last_byte>1800 or cbm.RDTIM16()-started>18000 {
                status=65 return false
            }
            if cbm.GETIN2()==27 { status=66 return false }
        }
    }

    sub begin(bool trace_fetch) -> bool {
        if trace_fetch { gtrace.event("CONNECT BEGIN") }
        status, failed = x16net.connect(&endpoint)
        if failed { return false }
        ; Log before sending any selector bytes. From here to the end of
        ; the receive loop, the UART owns the timing and there is no file I/O.
        if trace_fetch { gtrace.event("REQUEST AND RECEIVE BEGIN") }
        carrier_pending=false
        started=cbm.RDTIM16()
        last_byte=started
        uword i=0
        while selector[lsb(i)]!=0 {
            if not put(selector[lsb(i)]) { close() return false }
            i++
        }
        if not put(13) or not put(10) { close() return false }
        return true
    }

    ; DCD can drop while the modem still has trailing UART bytes.
    ; Confirm a quiet interval and restart it whenever more data arrives.
    sub end_of_carrier() -> bool {
        if not carrier_pending {
            carrier_lost=cbm.RDTIM16()
            carrier_pending=true
            return false
        }
        return cbm.RDTIM16()-carrier_lost>=6
    }

    sub close() {
        void, void = x16net.set_timeout(3,0)
        close_status, void = x16net.disconnect()
        void, void = x16net.set_timeout($80,0)
    }

    sub fetch() -> bool {
        length=0 count=0 truncated=false terminated=false
        received=0 tail_size=0 receive_status=0 close_status=0 uart_lsr=0 uart_msr=0
        scanned=0 dot_state=0 drain_cutoff=false
        if not begin(true) { receive_status=status trace_receive("REQUEST FAILED") return false }
        uword drain_started=0
        repeat {
            uword transferred
            uword destination=page+length
            ubyte chunk=min(32,CAPACITY-length) as ubyte
            if length==CAPACITY {
                destination=overflow_buffer
                chunk=min(32,RECEIVE_LIMIT-received) as ubyte
            }
            status, transferred, failed=x16net.read(chunk,destination)
            if transferred!=0 {
                last_byte=cbm.RDTIM16()
                carrier_pending=false
                received+=transferred
                if length<CAPACITY {
                    length+=transferred
                    scan_terminator(page,length)
                    if terminated { length=scanned }
                    else if length==CAPACITY { drain_started=last_byte }
                } else {
                    truncated=true
                    scanned=0
                    scan_terminator(overflow_buffer,transferred)
                }
                record_tail(destination,transferred)
                if status==x16net.ERR_IOERR { break }
                if terminated { status=0 break }
            }
            if status==x16net.ERR_EOF {
                if end_of_carrier() { break }
            } else if status!=0 and status!=x16net.ERR_AGAIN { break }
            else { carrier_pending=false }
            if cbm.GETIN2()==27 { status=66 break }
            uword now=cbm.RDTIM16()
            if length==CAPACITY and (received==RECEIVE_LIMIT or now-drain_started>=600) {
                truncated=true
                drain_cutoff=true
                status=0
                break
            }
            if now-last_byte>1800 or now-started>18000 { status=65 break }
        }
        receive_status=status
        void, uart_lsr, uart_msr, void=x16net.status()
        trace_receive("RECEIVE END / HANGUP BEGIN")
        close()
        gtrace.start_record("HANGUP END / PARSE BEGIN close=")
        gtrace.number(close_status)
        gtrace.finish()
        index_page()
        gtrace.start_record("PARSE END rows=")
        gtrace.number(count)
        gtrace.field(" length=")
        gtrace.number(length)
        gtrace.field(" truncated=")
        gtrace.number(truncated as ubyte)
        gtrace.finish()
        if status==x16net.ERR_EOF or status==x16net.ERR_AGAIN { status=0 }
        if status==0 and close_status!=0 { status=70 }
        if status==0 and not (terminated or drain_cutoff) { status=69 }
        return status==0
    }

    sub trace_receive(str stage) {
        gtrace.start_record(stage)
        gtrace.field(" bytes=")
        gtrace.number(received)
        gtrace.field(" status=")
        gtrace.number(receive_status)
        gtrace.field(" lsr=")
        gtrace.number(uart_lsr)
        gtrace.field(" msr=")
        gtrace.number(uart_msr)
        gtrace.field(" dot=")
        gtrace.number(terminated as ubyte)
        gtrace.field(" drain_cutoff=")
        gtrace.number(drain_cutoff as ubyte)
        gtrace.field(" tail=")
        ubyte i=0
        while i<tail_size {
            gtrace.field(" ")
            gtrace.number(tail_bytes[i])
            i++
        }
        gtrace.finish()
    }

    sub replay() -> bool {
        kind='1'
        count=0 truncated=false terminated=false
        close_status=0 receive_status=0 uart_lsr=0 uart_msr=0
        length=0 received=0 scanned=0 dot_state=0 tail_size=0
        if not diskio.f_open("weather.gph") { status=71 return false }
        length=diskio.f_read(page,CAPACITY)
        diskio.f_close()
        received=length
        record_tail(page,length)
        scan_terminator(page,length)
        if terminated { length=scanned }
        index_page()
        if terminated { status=0 return true }
        status=71
        return false
    }

    sub record_tail(uword buffer, uword size) {
        if size>=4 {
            tail_size=4
            for i in 0 to 3 { tail_bytes[lsb(i)]=@(buffer+size-4+i) }
        } else {
            uword i=0
            while i<size {
                if tail_size==4 {
                    tail_bytes[0]=tail_bytes[1]
                    tail_bytes[1]=tail_bytes[2]
                    tail_bytes[2]=tail_bytes[3]
                    tail_size=3
                }
                tail_bytes[tail_size]=@(buffer+i)
                tail_size++
                i++
            }
        }
    }

    sub index_page() {
        ; Strip CR, remove dot-stuffing, and stop at the protocol terminator.
        ; Only text/menu responses come through this routine; downloads stay raw.
        uword source=0
        uword destination=0
        bool start_line=true
        while source<length {
            if start_line and @(page+source)=='.' {
                if source+1<length and @(page+source+1)=='.' { source++ }
                else if terminated and not truncated and (source+2==length or source+3==length and @(page+source+1)==13) { break }
            }
            ubyte value=@(page+source)
            source++
            if value!=13 {
                @(page+destination)=value
                destination++
                start_line=value==10
            }
        }
        length=destination
        @(page+length)=0
        if length>0 {
            lines[lsb(0)]=0 count=1
            uword i
            ubyte column=0
            for i in 0 to length-1 {
                column++
                bool next_line=@(page+i)==10
                if kind=='0' and column==80 and i+1<length and @(page+i+1)!=10 { next_line=true }
                if next_line {
                    column=0
                    if i+1<length {
                        if count<256 { lines[lsb(count)]=i+1 count++ }
                        else { truncated=true break }
                    }
                }
            }
        }
    }

    sub field(uword start, uword destination, uword capacity) -> bool {
        uword i=0
        while start<line_end and @(page+start)!=9 {
            if i>=capacity-1 or @(page+start)<32 or @(page+start)>126 { return false }
            @(destination+i)=@(page+start)
            i++ start++
        }
        @(destination+i)=0
        field_end=start
        return true
    }

    sub target(uword selected) -> bool {
        if selected>=count { return false }
        uword start=lines[lsb(selected)]
        next_kind=@(page+start)
        if next_kind not in ['0','1','7','9','5','6','g','I'] { return false }
        line_end=start
        while line_end<length and @(page+line_end)!=10 { line_end++ }
        ; Skip the display label, then validate all three location fields.
        while start<line_end and @(page+start)!=9 { start++ }
        if start==line_end { return false }
        if not field(start+1,&next_selector,256) or field_end==line_end { return false }
        if not field(field_end+1,&next_endpoint,120) or field_end==line_end { return false }
        uword host_length=0
        while next_endpoint[lsb(host_length)]!=0 { host_length++ }
        if host_length==0 { return false }
        start=field_end+1
        uword port=0
        ubyte digits=0
        while start<line_end and @(page+start)!=9 {
            ubyte ch=@(page+start)
            if ch<'0' or ch>'9' or digits==5 { return false }
            if port>6553 or port==6553 and ch>'5' { return false }
            port=port*10+(ch-'0')
            next_endpoint[lsb(host_length+1+digits)]=ch
            digits++ start++
        }
        if port==0 or digits==0 { return false }
        next_endpoint[lsb(host_length)]=':'
        next_endpoint[lsb(host_length+1+digits)]=0
        return true
    }

    sub use_target() {
        void copy(&endpoint,&next_endpoint,128)
        void copy(&selector,&next_selector,256)
        kind=next_kind
    }

    sub download(str filename) -> bool {
        if not diskio.f_open_w(filename) { status=67 return false }
        if diskio.status_code()!=0 { diskio.f_close_w() status=67 return false }
        if not begin(false) { diskio.f_close_w() return false }
        uword used=0
        long total=0
        bool success=true
        while get() {
            if total==1048576 { status=68 success=false break }
            @(page+used)=status used++ total++
            if used==512 {
                if not diskio.f_write(page,used) { status=67 success=false break }
                used=0
            }
        }
        if status!=x16net.ERR_EOF { success=false }
        if success and used!=0 {
            if not diskio.f_write(page,used) { status=67 success=false }
        }
        close()
        diskio.f_close_w()
        if success and close_status!=0 { status=70 return false }
        return success
    }
}
