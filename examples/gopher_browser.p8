%encoding iso
%import textio
%import syslib
%import gopher_view
%import gopher_address
%memtop $8000

; X16-only Gopher browser using the standalone x16net binary.
; Serial reference credits: David Murray's ROMTERM and TexElec's card.
; https://texelec.com/product/commander-x16-serial-network-card/
gbrowser {
    bool network_ready = false
    ubyte depth = 0
    const uword HISTORY = $a000
    const ubyte HISTORY_BANK = 3
    ubyte[128] input
    ubyte[128] location_endpoint
    const ubyte RELOAD=0
    const ubyte FOLLOW=1
    const ubyte BACK=2
    const ubyte GO=3
    uword old_target=memory("gopher_old_target",385,0)
    ubyte pending_action
    bool retry_pending
    bool retrying
    bool have_page

    sub run(bool portable) {
        void gopher.copy(&gopher.endpoint, "gopher.floodgap.com:70", 128)
        if portable and not gsockets.select_card() { return }
        gview.initialize()
        gtrace.initialize()
        if gtrace.failed { notice("Could not write GOPHER.LOG. Check that the SD card is writable.") }
        gtrace.event("MODEM INIT BEGIN")
        if not gopher.initialize() {
            trace_result("MODEM INIT FAILED status=")
            error()
            void txt.waitkey()
            shutdown()
            return
        }
        gtrace.event("MODEM INIT END")
        if portable {
            gtrace.start_record("ACTIVE BACKEND ")
            gtrace.field(gsockets.active_name())
            gtrace.finish()
        }
        network_ready = true
        gopher.selector[lsb(0)] = 0
        if not location() { shutdown() return }
        fetch(GO)
        repeat {
            ubyte key = txt.waitkey()
            when key {
                'q', 'Q' -> break
                'g', 'G' -> { if location() { fetch(GO) } }
                'r', 'R' -> retry()
                'd', 'D' -> { if gview.diagnostics(retry_pending,have_page) { retry() } }
                27 -> { gview.transfer_notice=0 gview.footer() }
                'b', 'B', 157 -> { if depth > 0 { fetch(BACK) } }
                13 -> open_item()
                else -> gview.move(key)
            }
        }
        shutdown()
    }

    sub shutdown() {
        if network_ready {
            gopher.close()
            gopher.shutdown_transport()
        }
        gtrace.event("SESSION END")
        txt.clear_screen()
        txt.iso_off()
    }

    sub input_line(ubyte maximum) -> bool {
        return edit_line(maximum,0)
    }

    sub edit_line(ubyte maximum, uword hint) -> bool {
        ubyte size = 0
        input[lsb(0)] = 0
        if hint!=0 { gview.input_echo(hint,0) }
        else { gview.input_echo(&input,size) }
        repeat {
            ubyte key = txt.waitkey()
            if key == 27 { gview.footer() return false }
            if key == 13 { return true }
            if key == 20 or key == 8 {
                if size > 0 { size-- }
            } else if key >= 32 and key <= 126 and size < maximum {
                input[lsb(size)] = key
                size++
            }
            input[lsb(size)] = 0
            if size==0 and hint!=0 { gview.input_echo(hint,0) }
            else { gview.input_echo(&input,size) }
        }
    }

    sub location() -> bool {
        repeat {
            void gaddress.split(&gopher.endpoint)
            gview.message("IP address or hostname (Enter keeps current, Esc cancels)",false)
            if not input_line(95) { return false }
            if input[0]==0 { break }
            ; Continue to accept an explicitly typed host:port shortcut.
            if gaddress.split(&input) { goto selector_prompt }
            if gaddress.valid_host(&input) {
                void gopher.copy(&gaddress.host,&input,94)
                void gopher.copy(&gaddress.port,"70",6)
                break
            }
            notice("Enter an IPv4 address or hostname.")
        }
        repeat {
            gview.message("TCP port (Enter keeps default, Esc cancels)",false)
            if not edit_line(gaddress.PORT_MAX+1,&gaddress.port) { return false }
            if input[0]==0 and gaddress.port_fits(&gaddress.port) { break }
            if gaddress.valid_port(&input) and gaddress.port_fits(&input) {
                void gopher.copy(&gaddress.port,&input,6)
                break
            }
            notice("Use port 1 to 65535. Host:port can be up to 95 characters.")
        }
selector_prompt:
        gaddress.compose(&location_endpoint)
        gview.message("Selector (Enter for root; Esc cancels):", false)
        if not input_line(127) { return false }
        void gopher.copy(&gopher.next_endpoint, &location_endpoint, 128)
        void gopher.copy(&gopher.next_selector, &input, 256)
        gopher.next_kind = '1'
        return true
    }

    sub trace_target(str stage) {
        gtrace.start_record(stage)
        gtrace.field(" endpoint=")
        gtrace.field(&gopher.endpoint)
        gtrace.field(" kind=")
        gtrace.number(gopher.kind)
        gtrace.field(" selector=")
        gtrace.field(&gopher.selector)
        gtrace.finish()
    }

    sub trace_result(str stage) {
        gtrace.start_record(stage)
        gtrace.number(gopher.status)
        gtrace.finish()
    }

    sub retry() {
        if retry_pending {
            retrying=true
            fetch(pending_action)
        } else { fetch(RELOAD) }
    }

    sub fetch(ubyte action) {
        save_target(old_target)
        if retrying { load_target(gview.attempt_target) }
        else if action==BACK { history_load() }
        else if action==GO or action==FOLLOW { gopher.use_target() }
        retrying=false
        gview.transfer_notice=0
        uword old_length=gopher.length
        bool old_truncated=gopher.truncated
        bool old_terminated=gopher.terminated
        if have_page { save_page() }
        trace_target("FETCH BEGIN")
        gview.busy("Loading... Esc cancels.")
        bool okay=gopher.fetch_page(have_page)
        save_target(gview.attempt_target)
        gview.capture_attempt()
        if not okay {
            gview.transfer_notice=error_label()
            if gopher.status==69 {
                if gopher.received==0 {
                    if have_page { gview.transfer_notice="No data received. Previous page restored." }
                    else { gview.transfer_notice="No data received." }
                }
                else if have_page { gview.transfer_notice="Incomplete response. Previous page restored." }
                else { gview.transfer_notice="Incomplete response. Showing partial page." }
            }
        }
        gview.attempt_notice=gview.transfer_notice
        retry_pending=not okay
        pending_action=action
        if okay {
            if action==FOLLOW { history_push() }
            if action==BACK { depth-- }
            if action==GO { depth=0 }
        } else if have_page {
            restore_page()
            gopher.length=old_length
            gopher.truncated=old_truncated
            gopher.terminated=old_terminated
            load_target(old_target)
            gview.refresh()
            trace_result("PREVIOUS PAGE RESTORED status=")
            gview.record_failure()
            gview.footer()
            return
        }
        have_page=okay or gopher.count>0
        gview.message("Drawing received page...",false)
        gtrace.event("DRAW BEGIN")
        gview.new_page()
        trace_result("DRAW END / FETCH END status=")
        if not okay { gview.record_failure() gview.footer() }
    }

    ; The standalone browser owns a single user RAM bank for the displayed page.
    ; Preserve the bank mapping across each copy. UART reads use unbanked RAM.
    sub save_page() {
        ubyte bank=@(0)
        @(0)=2
        sys.memcopy(gopher.page,$a000,gopher.CAPACITY)
        @(0)=bank
    }

    sub restore_page() {
        ubyte bank=@(0)
        @(0)=2
        sys.memcopy($a000,gopher.page,gopher.CAPACITY)
        @(0)=bank
        @(gopher.page+gopher.CAPACITY)=0
    }

    sub error() {
        gview.error_message(error_label(),58)
    }

    sub error_label() -> uword {
        if gsockets.card!=0 and gopher.status==4 { return "Requested network card was not detected." }
        if gsockets.card!=0 and gopher.status==64 { return "Cannot load sockets.bin or the selected card driver." }
        when gopher.status {
            2, 65 -> return "Timed out waiting for the server. Check the host and connection."
            3 -> return "Invalid host:port. Use sdf.org:70; enter the selector separately."
            4 -> return "Serial card not found. Start the emulator with -serialcard."
            5 -> return "Modem is not ready. Restart the client and check the connection."
            64 -> return "Cannot load x16net.bin. Put the matching binary beside this PRG."
            66 -> return "Transfer cancelled."
            67 -> return "Cannot create file. Choose a NEW filename; existing files are protected."
            68 -> return "Download exceeded the 1 MiB limit."
            69 -> return "Incomplete response. Press D for transfer diagnostics."
            70 -> return "Modem hangup failed. Press D for diagnostics."
            71 -> return "Could not replay WEATHER.GPH."
            else -> return "Transfer failed. Check the host, serial card and connection."
        }
    }

    sub notice(str label) {
        gview.message(label, false)
        gview.message("Press a key to continue.", true)
        void txt.waitkey()
        gview.footer()
    }

    ; Bank 2 holds the saved page. Bank 3 holds navigation history.
    sub history_push() {
        ubyte bank=@(0)
        @(0)=HISTORY_BANK
        if depth == 8 {
            uword i
            for i in 0 to 2694 { @(HISTORY+i) = @(HISTORY+i+385) }
            depth = 7
        }
        sys.memcopy(old_target, HISTORY+depth*385, 385)
        @(0)=bank
        depth++
    }

    sub history_load() {
        ubyte bank=@(0)
        @(0)=HISTORY_BANK
        load_target(HISTORY+(depth-1)*385)
        @(0)=bank
    }

    sub save_target(uword address) {
        void gopher.copy(address, &gopher.endpoint, 128)
        void gopher.copy(address+128, &gopher.selector, 256)
        @(address+384)=gopher.kind
    }

    sub load_target(uword address) {
        void gopher.copy(&gopher.endpoint, address, 128)
        void gopher.copy(&gopher.selector, address+128, 256)
        gopher.kind=@(address+384)
    }

    sub open_item() {
        if gopher.kind not in ['1', '7'] { return }
        gtrace.start_record("LINK BEGIN row=")
        gtrace.number(gview.selected+1)
        gtrace.finish()
        if not gopher.target(gview.selected) {
            gtrace.event("LINK REJECTED")
            notice("Informational, unsupported or malformed item.")
            return
        }
        if gopher.next_kind == '7' {
            gview.message("Search (Esc cancels):", false)
            if not input_line(100) { return }
            uword size = 0
            while gopher.next_selector[lsb(size)] != 0 { size++ }
            uword n = 0
            while input[lsb(n)] != 0 { n++ }
            if size+n+1 > 255 { notice("Search is too long.") return }
            gopher.next_selector[lsb(size)] = 9
            void gopher.copy(&gopher.next_selector+size+1, &input, 256-size-1)
        }
        if gopher.next_kind in ['0', '1', '7'] {
            fetch(FOLLOW)
            return
        }
        gview.message("Save as a NEW file (letters, digits, ._-; max 31; Esc cancels):", false)
        if not input_line(31) or input[lsb(0)] == 0 { gview.footer() return }
        ubyte i = 0
        while input[lsb(i)] != 0 {
            ubyte c = input[lsb(i)]
            if not (c >= 'a' and c <= 'z' or c >= 'A' and c <= 'Z' or
                    c >= '0' and c <= '9' or c in ['.', '_', '-']) {
                notice("Invalid filename.")
                return
            }
            i++
        }
        save_target(old_target)
        save_page()
        gopher.use_target()
        trace_target("DOWNLOAD BEGIN")
        gview.busy("Downloading... Esc cancels.")
        bool okay=gopher.download(&input)
        trace_result("DOWNLOAD END status=")
        if okay { notice("Download complete.") }
        else {
            error()
            gview.message("A partial file may remain. Press a key to continue.", true)
            void txt.waitkey()
        }
        load_target(old_target)
        restore_page()
        gview.invalid=true
        gview.refresh()
    }
}
