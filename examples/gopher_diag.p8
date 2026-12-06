%encoding iso
%import textio
%import gopher_client
%import gopher_address
%import gopher_packet
%import gopher_atget
%import gopher_log
%import gopher_fixture_contract
%import diskio
%import syslib
%memtop $8000

main {
    ubyte[96] fixture
    str[] hosts = ["gopher.floodgap.com:70", "sdf.org:70", "gopher.club:70",
                   "aussies.space:70", "magical.fish:70", "hp84.com:70",
                   "hngopher.com:70", "gopher.simple-cc.org:70", "gopher.unixwire.com:70",
                   "gopher-diagnostic.invalid:70"]
    str[] routes = ["", "/groundhog", "/world/last-hit", "/phlogs/", "/users/jemarch/",
                    "/users/keydelk/", "/users/divarin1/", "/users/nm03/", "/users/plyr0/",
                    "/users/sharkess/", "", "", "", "", "", "", "", "",
                    "/fast", "/slow", "/fast", "/slow", "/fast", "/slow",
                    "/fast", "/slow", "/nodot", "/nodot", "/short", "/short",
                    "/fast", "/slow", "/groundhog", "/users/jemarch/", "/users/keydelk/", "/users/divarin1/",
                    "/menu", "/next", "/gap", "/after-gap",
                    "/menu", "/next", "/gap", "/after-gap", "/gap",
                    "/timing-fast", "/timing-close", "/timing-gap", "/timing-gap-close", "/timing-gap", "/timing-gap-close", "/timing-fast", "/timing-close", "/timing-gap-close", "/timing-gap", "/timing-close", "/timing-fast", "/fast"]
    ubyte[] servers = [0,0,0,2,2,2,2,2,2,2,3,4,5,6,7,8,9,1]
    const ubyte LIMIT=58
    const ubyte MODEM_INFO=7
    const ubyte FETCH_HEADER=8
    const ubyte STARTED=1
    const ubyte FINISHED=2
    const ubyte INTERRUPTED=3
    const ubyte SKIPPED=4
    const ubyte CANCELLED=5
    const ubyte BLOCKED=6
    ubyte[LIMIT] phases
    ubyte[LIMIT] retries
    ubyte index
    ubyte ordinal
    ubyte completed
    bool[LIMIT] passed_cases
    ubyte passed
    ubyte total
    str[] stage_names=["", "ATX1S40=16S45=0", "AT&D", "AT&M", "ATF3", "first XON poll"]
    bool local
    bool fixture_only
    bool comparison
    ubyte phase
    ubyte prepare_status
    ubyte outcome
    uword elapsed
    uword sequence
    uword log=memory("diag_log", 543, 0)
    uword record=memory("diag_record", 32, 0)
    ubyte[13] log_name
    bool identity_saved
    bool journal_exists
    bool replace_journal
    bool session_saved
    ubyte[17] append_name
    ubyte[20] create_name
    ubyte[16] transport

    sub start() {
        txt.iso()
        run()
        txt.iso_off()
    }

    asmsub comparison_only() -> ubyte @A {
        %asm {{
            lda #GDIAG_COMPARE_ONLY
            rts
        }}
    }

    asmsub alternate_transport() -> ubyte @A {
        %asm {{
            lda #GDIAG_ALTERNATE_TRANSPORT
            rts
        }}
    }

    sub run() {
        txt.print("X16 Gopher diagnostic. ESC stops after cleanup.\n")
        void gopher.copy(&transport,"TEXELEC NATIVE",16)
        if alternate_transport()!=0 {
            if not gsockets.select_card() { return }
            if alternate_transport()==1 { void gopher.copy(&transport,"CALYPSO NATIVE",16) }
            else if gsockets.card==1 { void gopher.copy(&transport,"TEXELEC SOCKETS",16) }
            else { void gopher.copy(&transport,"CALYPSO SOCKETS",16) }
        }
        txt.print(&transport)
        txt.nl()
        if comparison_only()==1 {
            if not comparison_address() { return }
            local=true
            comparison=true
        } else if diskio.f_open("fixture.cfg") {
            uword size=diskio.f_read(log,96)
            diskio.f_close()
            fixture_only=size>0 and @(log)==33
            comparison=size>0 and @(log)==64
            uword start_at=(fixture_only or comparison) as ubyte
            uword i=start_at
            while i<size and @(log+i)>32 { i++ }
            @(log+i)=0
            local=i>start_at and gopher.copy(&fixture,log+start_at,96)
            if not local { fixture_only=false comparison=false }
        }
        if comparison_only()==2 {
            if not fixture_address() { return }
            local=true
            comparison=true
        }
        gopher.wait_for_carrier=comparison_only()==2
        if comparison_only()==2 { void gopher.copy(&log_name,"timing.log",12) }
        else if comparison_only()!=0 { void gopher.copy(&log_name,"compare.log",12) }
        else { void gopher.copy(&log_name,"gdiag.log",12) }
        if gsockets.card!=0 {
            ; Keep the legacy names for native TexElec. Alternate routes
            ; prefix the filename with a letter for the selected route.
            ubyte prefix='s'
            if alternate_transport()==1 { prefix='c' }
            else if gsockets.card==1 { prefix='t' }
            ubyte shift=11
            while shift!=255 { log_name[shift+1]=log_name[shift] shift-- }
            log_name[0]=prefix
        }
        if not recover() { disk_error() return }
        tally()
        if journal_exists {
            txt.print(&log_name)
            txt.print(" exists. ")
            run_bar()
            replace_journal=glog.overwrite()
            if not replace_journal and completed==total { finished() return }
        }
        if local and not check_fixture() { return }
        if replace_journal {
            if not create_journal(true) { disk_error() return }
            sequence=0
            for index in 0 to LIMIT-1 {
                phases[index]=0
                retries[index]=0
                passed_cases[index]=false
            }
        } else if not journal_exists {
            if not create_journal(false) { disk_error() return }
        }
        tally()
        if not local { txt.print("Live servers only. See START-HERE.md for the LAN fixture.\n") }
        run_bar()
        for index in 0 to LIMIT-1 {
            if not selected(index) { continue }
            ordinal++
            phase=phases[index]
            if phase==FINISHED or phase==SKIPPED { continue }
            uword endpoint=&fixture
            if index<18 { endpoint=hosts[servers[index]] }
            if index==32 { endpoint=hosts[0] }
            if index>32 and index<36 { endpoint=hosts[2] }
            pass_heading(endpoint)
            if phase==STARTED {
                phase=INTERRUPTED
                retries[index]++
                if not save() { disk_error() return }
            }
            zpacket.failure_stage=0
            if retries[index]>=2 {
                phase=SKIPPED
                if not save() { disk_error() return }
                txt.print("Skipped after two interruptions.\n")
                completed++
                run_bar()
                continue
            }
            if retries[index]>0 { txt.print("Retry after interruption.\n") }
            prepare_status=0
            outcome=0
            elapsed=0
            gopher.diag_reset()
            gopher.received=0
            gopher.receive_status=0
            gopher.close_status=0
            gopher.count=0
            gopher.terminated=false
            gopher.uart_lsr=0
            gopher.uart_msr=0
            zget.header[0]=0
            zget.announced=$ffff
            zget.announced_sum=$ffff
            if not session_saved {
                session_saved=true
                if gsockets.card!=0 and not save_text(0,11,&transport) { disk_error() return }
                if local {
                    if not save_text(0,9,&fixture_contract.identity) { disk_error() return }
                    ubyte part=0
                    uword cursor=&fixture
                    while @(cursor)!=0 {
                        if not save_text(part,10,cursor) { disk_error() return }
                        ubyte written=0
                        while written<23 and @(cursor)!=0 { cursor++ written++ }
                        part++
                    }
                }
            }
            phase=STARTED
            if not save() { disk_error() return }
            txt.print("Pass [#...] preparing\n")
            uword mark=cbm.RDTIM16()
            if not gopher.initialize_diag() {
                prepare_status=gopher.status
                outcome=gopher.status
            } else {
                elapsed=cbm.RDTIM16()-mark
                txt.print("Pass [##..] receiving (dial and request)\n")
                mark=cbm.RDTIM16()
                void gopher.copy(&gopher.endpoint,endpoint,128)
                void gopher.copy(&gopher.selector,routes[index],256)
                if index>=40 and index<45 {
                    outcome=zget.fetch(index==44)
                    if zpacket.cancelled { outcome=66 }
                    gopher.receive_status=outcome
                    gopher.close_status=zget.cleanup()
                } else if is_packet(index) {
                    outcome=zpacket.fetch()
                    if zpacket.cancelled { outcome=66 }
                    gopher.receive_status=outcome
                    gopher.close_status=zpacket.cleanup()
                } else {
                    if not is_browser(index) { minimal() }
                    else { void gopher.fetch() }
                    outcome=gopher.status
                }
            }
            elapsed+=cbm.RDTIM16()-mark
            shutdown_pass()
            txt.print("Pass [###.] saving results\n")
            phase=FINISHED
            if prepare_status!=0 { phase=BLOCKED }
            if outcome==66 or cbm.GETIN2()==27 { phase=CANCELLED }
            if zget.header[0]!=0 {
                if not save_text(index,FETCH_HEADER,&zget.header) { disk_error() return }
            }
            if not save() { disk_error() return }
            if zpacket.queried and not identity_saved {
                if not save_text(4,MODEM_INFO,&zpacket.version) or not save_text(8,MODEM_INFO,&zpacket.build) {
                    disk_error() return
                }
                identity_saved=true
            }
            if phase==CANCELLED or phase==BLOCKED {
                if not verify_journal() { disk_error() return }
            }
            txt.print("Pass [####] recorded\n")
            stats()
            if phase==FINISHED {
                completed++
                if case_passed(index,outcome,gopher.received,gopher.diag_sum) { passed++ }
            }
            run_bar()
            if phase==CANCELLED { txt.print("Stopped. Relaunch to resume.\n") return }
            if prepare_status!=0 {
                if gsockets.card!=0 { txt.print("Check the selected card and its driver files beside the PRG, then relaunch.\n") }
                else if prepare_status==64 { txt.print("Check x16net.bin beside GDIAG.PRG, then relaunch.\n") }
                else if prepare_status==x16net.ERR_NOCARD { txt.print("Serial card not detected at $9FE0. Check the card, then relaunch.\n") }
                else { txt.print("Modem did not answer preparation. Check card/Wi-Fi, then relaunch.\n") }
                return
            }
        }
        if not verify_journal() { disk_error() return }
        finished()
    }

    sub tally() {
        total=0 completed=0 passed=0
        for ubyte which in 0 to LIMIT-1 {
            if selected(which) {
                total++
                if phases[which]==FINISHED or phases[which]==SKIPPED { completed++ }
                if passed_cases[which] { passed++ }
            }
        }
    }

    sub case_passed(ubyte which, ubyte status, uword size, uword sum) -> bool {
        if which>=45 { return status==0 and size==fixture_contract.FULL_BYTES and sum==fixture_contract.FULL_SUM }
        if which>=36 and which<=44 {
            ubyte route=(which-36)&3
            if which==44 { route=2 }
            return (status==0 or which==44 and status==84) and size==fixture_contract.compare_size[route] and sum==fixture_contract.compare_sum[route]
        }
        if which>=18 and which<32 {
            if which==28 or which==29 { return (status==0 or status==69) and size==fixture_contract.SHORT_BYTES and sum==fixture_contract.SHORT_SUM }
            if which==26 or which==27 { return (status==0 or status==69) and size==fixture_contract.NODOT_BYTES and sum==fixture_contract.NODOT_SUM }
            return status==0 and size==fixture_contract.FULL_BYTES and sum==fixture_contract.FULL_SUM
        }
        return status==0
    }

    sub check_fixture() -> bool {
        repeat {
            txt.print("Checking Gopher fixture at ")
            txt.print(&fixture) txt.nl()
            gopher.diag_reset()
            bool prepared=gopher.initialize_diag()
            bool replied=false
            if prepared {
                void gopher.copy(&gopher.endpoint,&fixture,128)
                void gopher.copy(&gopher.selector,&fixture_contract.probe,256)
                replied=gopher.fetch()
            }
            ubyte setup_result=gopher.status
            shutdown_pass()
            if replied and gopher.received==fixture_contract.PROBE_BYTES and gopher.diag_sum==fixture_contract.PROBE_SUM {
                txt.print("Fixture compatible. ") txt.print(&fixture_contract.identity) txt.nl()
                return true
            }
            if not prepared {
                if gsockets.card==0 { txt.print("Serial setup failed. Status ") }
                else { txt.print("Network setup failed. Status ") } txt.print_ub(setup_result) txt.nl() }
            else if gopher.received==0 { txt.print("No fixture reply. Check address, port and server version.\n") }
            else { txt.print("Incompatible fixture response. Use the matching server.\n") }
            txt.print("Enter/R retry, E edit, ")
            if comparison_only()==0 and not comparison and not fixture_only {
                txt.print("L live servers only, ")
            }
            txt.print("Esc quit.\n")
            repeat {
                ubyte key=txt.waitkey()
                if key==27 { return false }
                if key==13 or key=='r' or key=='R' { break }
                if key=='e' or key=='E' {
                    if not fixture_address() { return false }
                    break
                }
                if (key=='l' or key=='L') and comparison_only()==0 and not comparison and not fixture_only {
                    local=false
                    return true
                }
            }
        }
    }

    sub shutdown_pass() {
        gopher.shutdown_diag()
        ; Both TexElec paths must leave DTR low between passes.
        if gsockets.card!=2 {
            uword mark=cbm.RDTIM16()
            while cbm.RDTIM16()-mark<75 { }
        }
    }

    sub finished() {
        ubyte shared_total=0
        ubyte shared_passed=0
        ubyte modem_total=0
        ubyte modem_passed=0
        for ubyte which in 0 to LIMIT-1 {
            if not selected(which) { continue }
            if is_packet(which) or which>=40 and which<45 {
                modem_total++
                if passed_cases[which] { modem_passed++ }
            } else {
                shared_total++
                if passed_cases[which] { shared_passed++ }
            }
        }
        txt.print("Shared ") txt.print_ub(shared_passed) txt.chrout(47) txt.print_ub(shared_total) txt.print(" passed\n")
        if modem_total>0 {
            txt.print("TexElec modem ") txt.print_ub(modem_passed) txt.chrout(47) txt.print_ub(modem_total) txt.print(" passed\n")
        }
        txt.print("Finished. Return ")
        for ubyte i in 0 to 12 {
            ubyte value=log_name[i]
            if value==0 { break }
            if value>=97 and value<=122 { value-=32 }
            txt.chrout(value)
        }
        txt.nl()
    }

    sub comparison_address() -> bool {
        if not diskio.f_open("fixture.cfg") {
            txt.print("Could not open FIXTURE.CFG.\n")
        } else {
            uword size=diskio.f_read(log,128)
            diskio.f_close()
            if size>1 and size<128 and @(log)==64 {
                uword end_of_address=1
                while end_of_address<size and @(log+end_of_address)>32 { end_of_address++ }
                uword tail=end_of_address
                while tail<size and @(log+tail) in [9, 10, 13, 32] { tail++ }
                if tail==size and end_of_address<=96 {
                    @(log+end_of_address)=0
                    if gaddress.split(log+1) {
                        gaddress.compose(&fixture)
                        return true
                    }
                }
            }
            txt.print("Invalid FIXTURE.CFG. Expected @host:port.\n")
        }
        return fixture_address()
    }

    sub fixture_address() -> bool {
        ; Reuse the disk scratch buffer until the journal is opened.
        repeat {
            bool saved=gaddress.split(&fixture)
            txt.print("Fixture IP address or hostname")
            if saved {
                txt.print(" [")
                txt.print(&gaddress.host)
                txt.chrout(93)
            }
            txt.print(" (Esc cancels)\n")
            if not address_line(95) { return false }
            if @(log)==0 and saved { break }
            if gaddress.valid_host(log) {
                void gopher.copy(&gaddress.host,log,94)
                void gopher.copy(&gaddress.port,"7070",6)
                break
            }
            txt.print("Enter an IPv4 address or hostname.\n")
        }
        repeat {
            txt.print("Fixture TCP port [")
            txt.print(&gaddress.port)
            txt.print("]\n")
            if not address_line(gaddress.PORT_MAX+1) { return false }
            if @(log)==0 and gaddress.port_fits(&gaddress.port) { break }
            if gaddress.valid_port(log) and gaddress.port_fits(log) {
                void gopher.copy(&gaddress.port,log,6)
                break
            }
            txt.print("Enter a port from 1 to 65535. Host:port can be up to 95 characters.\n")
        }
        gaddress.compose(&fixture)
        return true
    }

    sub address_line(ubyte maximum) -> bool {
        ubyte size=0
        @(log)=0
        repeat {
            ubyte key=txt.waitkey()
            if key==27 { txt.nl() return false }
            if key==13 { txt.nl() return true }
            if key==20 or key==8 {
                if size>0 {
                    size--
                    txt.chrout(20)
                }
            } else if key>=32 and key<=126 and size<maximum {
                @(log+size)=key
                size++
                txt.chrout(key)
            }
            @(log+size)=0
        }
    }

    sub verify_journal() -> bool {
        uword last_saved=sequence
        sequence=0
        return recover() and sequence==last_saved
    }

    sub selected(ubyte which) -> bool {
        if comparison_only()==2 { return which>=45 and which<57 }
        if comparison { return which>=36 and which<45 and (gsockets.card==0 or which<40) }
        if which==57 { return local }
        if which>=36 or gsockets.card!=0 and is_packet(which) { return false }
        if which>=18 and which<32 { return local }
        return not fixture_only
    }

    sub is_packet(ubyte which) -> bool {
        return which>=22 and which<36 and which!=24 and which!=25 and which!=26 and which!=28
    }

    sub is_browser(ubyte which) -> bool {
        return which<18 or which==20 or which==21 or (which>=36 and which<40) or which>=45
    }

    ; Both callers have a known positive target, at most 4867 bytes.
    sub bar(uword value, uword target) {
        ubyte filled=20
        if value<target {
            ; Compute floor(20 * value / target) without overflowing a 16-bit word.
            uword fraction=0
            filled=0
            repeat 20 {
                fraction+=value
                if fraction>=target { fraction-=target filled++ }
            }
        }
        txt.chrout(91)
        for ubyte cell in 0 to 19 {
            if cell<filled { txt.chrout(35) }
            else { txt.chrout(46) }
        }
        txt.chrout(93)
    }

    sub run_bar() {
        txt.print("Recorded ")
        bar(completed,total)
        txt.spc()
        txt.print_ub(completed)
        txt.chrout(47)
        txt.print_ub(total)
        txt.print("  Passed ")
        txt.print_ub(passed)
        txt.nl()
    }

    sub pass_heading(uword endpoint) {
        txt.print("Pass ")
        txt.print_ub(ordinal)
        txt.chrout(47)
        txt.print_ub(total)
        txt.print("  case ")
        txt.print_ub(index)
        if index>=40 and index<45 { txt.print("  AT&G") }
        else if is_packet(index) { txt.print("  packet") }
        else if is_browser(index) { txt.print("  browser") }
        else { txt.print("  stream") }
        txt.print("  ")
        txt.print(endpoint)
        txt.spc()
        txt.print(routes[index])
        txt.nl()
    }

    sub stats() {
        bool fixture_case=(index>=18 and index<32) or index>=36
        uword expected=4867
        uword expected_digest=33302
        if index>=26 and index<=29 { expected=4864 expected_digest=20519 }
        if index==36 or index==40 { expected=4905 expected_digest=41599 }
        if index==38 or index==42 or index==44 { expected=4910 expected_digest=2206 }
        txt.print("Bytes ")
        txt.print_uw(gopher.received)
        if fixture_case {
            txt.chrout(47)
            txt.print_uw(expected)
        }
        txt.print("  checksum ")
        txt.print_uw(gopher.diag_sum)
        txt.print("  time ")
        txt.print_uw(elapsed/60)
        txt.chrout(46)
        txt.print_ub(((elapsed%60)/6) as ubyte)
        txt.print(" s\n")
        if phase==CANCELLED { txt.print("Cancelled") }
        else if prepare_status!=0 { txt.print("Network preparation failed") }
        else if fixture_case and (outcome==0 or outcome==69 or outcome==84) {
            txt.print("Payload ")
            bar(gopher.received,expected)
            txt.spc()
            if gopher.received==expected and gopher.diag_sum==expected_digest { txt.print("Fixture exact") }
            else if (index==28 or index==29) and gopher.received==4788 and gopher.diag_sum==53952 { txt.print("Fixture short as designed") }
            else if gopher.received<expected { txt.print("Fixture short") }
            else { txt.print("Fixture mismatch") }
        } else if index==16 and outcome==2 { txt.print("Expected dial timeout") }
        else if outcome==69 { txt.print("Closed without dot") }
        else if outcome!=0 { txt.print("Transfer failed") }
        else if gopher.terminated { txt.print("Menu terminator received") }
        else { txt.print("Transfer ended") }
        txt.print("  result ")
        txt.print_ub(outcome)
        txt.print("  hangup ")
        txt.print_ub(gopher.close_status)
        txt.nl()
        if zget.header[0]!=0 {
            txt.print("Modem header ")
            txt.print(&zget.header)
            txt.nl()
        }
        if zpacket.failure_stage!=0 {
            txt.print("Packet setup failed at ")
            txt.print(stage_names[zpacket.failure_stage])
            txt.nl()
        }
        if gopher.diag_dcd!=$ffff {
            txt.print("Carrier dropped at tick ")
            txt.print_uw(gopher.diag_dcd)
            txt.print("  bytes read afterward ")
            txt.print_uw(gopher.diag_after)
            txt.nl()
        }
    }


    sub minimal() {
        if not gopher.begin(false) { gopher.receive_status=gopher.status return }
        repeat {
            uword got
            ubyte raw
            bool err
            gopher.diag_carrier()
            raw,got,err=gopher.read_transport(32,gopher.overflow_buffer)
            if raw==x16net.ERR_IOERR { gopher.diag_line_status=1 }
            if got>0 {
                gopher.received+=got
                gopher.last_byte=cbm.RDTIM16()
                gopher.diag_progress(got)
                gopher.diag_bytes(gopher.overflow_buffer,got)
                gopher.carrier_pending=false
            }
            gopher.status=raw
            if raw==x16net.ERR_EOF {
                if gopher.end_of_carrier() { break }
            } else if raw!=0 and raw!=x16net.ERR_AGAIN { break }
            else { gopher.carrier_pending=false }
            if cbm.GETIN2()==27 { gopher.status=66 break }
            uword now=cbm.RDTIM16()
            if now-gopher.last_byte>600 or now-gopher.started>2400 or gopher.received>=60000 {
                gopher.status=65 break
            }
        }
        gopher.receive_status=gopher.status
        if gsockets.card==0 { void,gopher.uart_lsr,gopher.uart_msr,void=x16net.status() }
        gopher.close()
        if gopher.status==x16net.ERR_EOF { gopher.status=0 }
    }

    sub disk_error() {
        txt.print("SD journal error. Check the SD card, then relaunch.\n")
    }

    ; Fletcher-style checksum with two independent 8-bit accumulators.
    sub checksum(uword ptr) -> uword {
        ubyte a=0
        ubyte b=0
        for ubyte i in 0 to 29 {
            a+=@(ptr+i)
            b+=a
        }
        return mkword(b,a)
    }

    sub recover() -> bool {
        journal_exists=diskio.f_open(&log_name)
        ; f_open consumes the DOS status. An exclusive create below handles
        ; a missing file and refuses to replace an unreadable existing file.
        if not journal_exists { return true }
        uword carried=0
        uword bytes_read=0
        repeat {
            uword read=diskio.f_read(log+carried,512)
            bytes_read+=read
            if bytes_read>=6144 { diskio.f_close() return false }
            uword n=carried+read
            uword pos=0
            while pos+32<=n {
                uword ptr=log+pos
                if @(ptr)==$47 and @(ptr+1)==$44 and @(ptr+2)==$31 and
                    checksum(ptr)==mkword(@(ptr+31),@(ptr+30)) {
                    ubyte which=@(ptr+5)
                    ubyte event=@(ptr+6)
                    uword serial=mkword(@(ptr+4),@(ptr+3))
                    if (event>=MODEM_INFO and event<=11) and serial>sequence {
                        sequence=serial
                    } else if which<LIMIT and event>=STARTED and event<=BLOCKED and serial>sequence {
                        sequence=serial
                        phases[which]=event
                        passed_cases[which]=event==FINISHED and case_passed(which,@(ptr+8),mkword(@(ptr+15),@(ptr+14)),mkword(@(ptr+17),@(ptr+16)))
                        if event==INTERRUPTED { retries[which]++ }
                    }
                    pos+=32
                } else {
                    pos++
                }
            }
            if read<512 { break }
            carried=n-pos
            if carried>0 { sys.memcopy(log+pos,log,carried) }
        }
        diskio.f_close()
        if diskio.status_code()!=0 { return false }
        return true
    }

    sub store_word(ubyte offset, uword value) {
        @(record+offset)=lsb(value)
        @(record+offset+1)=msb(value)
    }

    sub save_text(ubyte query,ubyte event,uword ptr) -> bool {
        sequence++
        store_word(3,sequence)
        @(record+5)=query
        @(record+6)=event
        ubyte i=0
        while i<23 and @(ptr+i)!=0 {
            @(record+7+i)=@(ptr+i)
            i++
        }
        while i<23 {
            @(record+7+i)=0
            i++
        }
        return append_record()
    }

    sub save() -> bool {
        sequence++
        @(record)=$47
        @(record+1)=$44
        @(record+2)=$31
        store_word(3,sequence)
        @(record+5)=index
        @(record+6)=phase
        @(record+7)=prepare_status
        @(record+8)=outcome
        @(record+9)=gopher.receive_status
        @(record+10)=gopher.close_status
        @(record+11)=gopher.uart_lsr
        @(record+12)=gopher.uart_msr
        @(record+13)=gopher.terminated as ubyte
        store_word(14,gopher.received)
        store_word(16,gopher.diag_sum)
        store_word(18,gopher.diag_dcd)
        store_word(20,gopher.diag_after)
        store_word(22,gopher.diag_last)
        store_word(24,elapsed)
        store_word(26,gopher.count)
        @(record+28)=zpacket.failure_stage
        @(record+29)=gopher.diag_line_status
        return append_record()
    }

    sub dos_name(uword destination, ubyte mode) -> ubyte {
        ubyte size=0
        while log_name[size]!=0 {
            @(destination+size)=log_name[size]
            size++
        }
        @(destination+size)=44
        @(destination+size+1)=83
        @(destination+size+2)=44
        @(destination+size+3)=mode
        @(destination+size+4)=0
        return size+4
    }

    sub create_journal(bool overwrite) -> bool {
        if overwrite {
            create_name[0]=64
            create_name[1]=48
            create_name[2]=58
            void dos_name(&create_name+3,87)
        } else {
            void dos_name(&create_name,87)
        }
        return glog.create(&create_name)
    }

    sub append_record() -> bool {
        @(record)=$47
        @(record+1)=$44
        @(record+2)=$31
        store_word(30,checksum(record))
        ubyte length=dos_name(&append_name,65)
        cbm.SETNAM(length,&append_name)
        cbm.SETLFS(12,8,12)
        void cbm.OPEN()
        if_cs { cbm.CLOSE(12) return false }
        cbm.CHKOUT(12)
        if_cs { cbm.CLRCHN() cbm.CLOSE(12) return false }
        for ubyte i in 0 to 31 {
            cbm.CHROUT(@(record+i))
        }
        ubyte result=cbm.READST()
        cbm.CLRCHN()
        cbm.CLOSE(12)
        return result==0 and diskio.status_code()==0
    }
}
