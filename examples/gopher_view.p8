; X16-only 80x60 renderer. VERA rows use a 256-byte map stride and
; two bytes per cell. Inspired by XVI2 and p8vi's incremental renderers;
; these bounded routines also move colors so selection never leaves trails.
%encoding iso
%import textio
%import syslib
%import gopher_client

gview {
    const ubyte WIDTH = 80
    const ubyte FIRST = 2
    const ubyte LAST = 57
    const ubyte HEIGHT = 56
    const ubyte NORMAL = $07
    const ubyte FOCUS = $70
    const ubyte CHROME = $0f
    uword selected
    uword top
    uword drawn_selected
    uword drawn_top
    bool invalid = true
    ubyte[80] @shared rowbuf
    ubyte column
    const ubyte ERROR_COLOR = $04
    const ubyte DIAG = $03
    const ubyte DIAG_FOCUS = $30
    uword transfer_notice
    uword attempt_notice
    uword attempt_target=memory("gopher_attempt_target",385,0)
    uword attempt_bytes
    ubyte attempt_status
    ubyte attempt_receive
    ubyte attempt_close
    ubyte attempt_lsr
    ubyte attempt_msr
    bool attempt_dot
    bool attempt_cutoff
    ubyte attempt_tail_size
    ubyte[4] attempt_tail

    sub initialize() {
        cx16.set_screen_mode(0)
        txt.iso()
        txt.color2(7, 0)
        txt.fill_screen(32, NORMAL)
        selected = 0
        top = 0
        invalid = true
        header()
        if gsockets.card!=0 { message("Initializing selected network card...",false) }
        else { message("Initializing serial card at $9FE0...",false) }
    }

    sub clear_buffer() {
        sys.memset(&rowbuf, WIDTH, 32)
        column = 0
    }

    sub append(ubyte value) {
        if column < WIDTH {
            if value < 32 or value > 126 { value = '?' }
            rowbuf[column] = value
            column++
        }
    }

    sub text(uword source) {
        uword i = 0
        while column < WIDTH and @(source+i) != 0 {
            append(@(source+i))
            i++
        }
    }

    sub number(uword value) {
        uword divisor = 10000
        bool leading = true
        repeat 5 {
            ubyte digit = (value / divisor) as ubyte
            value = value % divisor
            if digit != 0 or not leading or divisor == 1 {
                append('0'+digit)
                leading = false
            }
            divisor = divisor / 10
        }
    }

    sub header() {
        clear_buffer()
        text("X16NET GOPHER | ")
        if not gopher.terminated and not gopher.truncated and gopher.count>0 { text("[PARTIAL] ") }
        text(&gopher.endpoint)
        write_row(0, CHROME)
        clear_buffer()
        text("Arrows/j/k Move  Enter Open  N/P Page  B Back  G Go  R Reload  D Diag  Q Quit")
        write_row(1, CHROME)
    }

    sub footer() {
        if transfer_notice!=0 {
            error_message(transfer_notice,58)
            if gtrace.failed { error_message("Log write failed. D Save report  R Retry  G Go  Esc Dismiss",59) }
            else { message("R Retry request  D Diagnostics  G Go  Esc Dismiss",true) }
            return
        }
        clear_buffer()
        text("Line ")
        if gopher.count == 0 { number(0) } else { number(selected+1) }
        append('/')
        number(gopher.count)
        text("  |  56 rows")
        if gopher.truncated {
            if gopher.terminated { text("  |  Transfer complete. Preview limited to ") }
            else { text("  |  End marker not seen. Preview limited to ") }
            number(gopher.count)
            text(" rows")
        }
        else if not gopher.terminated and gopher.count > 0 { text("  |  Missing final dot") }
        write_row(58, CHROME)
        if gtrace.failed { error_message("GOPHER.LOG write failed. Check the SD card.",59) }
        else { message("Esc cancels a prompt or transfer.  Home/End: first/last line.", true) }
    }

    sub error_message(uword label, ubyte row) {
        clear_buffer()
        text("ERROR  ")
        text(label)
        write_row(row,ERROR_COLOR)
    }

    sub message(str label, bool second) {
        clear_buffer()
        text(label)
        if second { write_row(59, CHROME) } else { write_row(58, CHROME) }
    }

    sub busy(str label) {
        message(label, false)
        message("Esc cancels. The current page stays visible until the transfer finishes.", true)
    }

    sub render_row(ubyte screen_row, uword index) {
        clear_buffer()
        if index < gopher.count {
            uword position = gopher.lines[lsb(index)]
            bool menu = gopher.kind == '1' or gopher.kind == '7'
            if menu {
                append('[')
                append(@(gopher.page+position))
                text("] ")
                position++
            }
            while position < gopher.length and column < WIDTH {
                ubyte ch = @(gopher.page+position)
                if ch == 10 or menu and ch == 9 { break }
                if ch == 9 { ch = 32 }
                append(ch)
                position++
            }
        }
        write_row(screen_row, NORMAL)
    }

    sub capture_attempt() {
        attempt_bytes=gopher.received
        attempt_status=gopher.status
        attempt_receive=gopher.receive_status
        attempt_close=gopher.close_status
        attempt_lsr=gopher.uart_lsr
        attempt_msr=gopher.uart_msr
        attempt_dot=gopher.terminated
        attempt_cutoff=gopher.drain_cutoff
        attempt_tail_size=gopher.tail_size
        sys.memcopy(&attempt_tail,&gopher.tail_bytes,attempt_tail_size)
    }

    sub record_failure() {
        gtrace.start_record("TRANSFER ERROR endpoint=")
        gtrace.field(attempt_target)
        gtrace.field(" bytes=")
        gtrace.number(attempt_bytes)
        gtrace.field(" result=")
        gtrace.number(attempt_status)
        gtrace.field(" selector=")
        gtrace.field(attempt_target+128)
        gtrace.finish()
    }

    sub save_report(bool have_page) {
        ; Explicit save also retries an earlier disk error.
        gtrace.failed=false
        gtrace.start_record("DIAGNOSTIC endpoint=")
        gtrace.field(attempt_target)
        gtrace.field(" bytes=")
        gtrace.number(attempt_bytes)
        gtrace.field(" result=")
        gtrace.number(attempt_status)
        gtrace.field(" dot=")
        gtrace.number(attempt_dot as ubyte)
        gtrace.field(" kind=")
        gtrace.number(@(attempt_target+384))
        gtrace.field(" selector=")
        gtrace.field(attempt_target+128)
        gtrace.finish()
        gtrace.start_record("DIAGNOSTIC DETAILS receive=")
        gtrace.number(attempt_receive)
        gtrace.field(" hangup=")
        gtrace.number(attempt_close)
        if gsockets.card==0 {
            gtrace.field(" lsr=")
            gtrace.number(attempt_lsr)
            gtrace.field(" msr=")
            gtrace.number(attempt_msr)
        }
        gtrace.field(" drain_cutoff=")
        gtrace.number(attempt_cutoff as ubyte)
        gtrace.field(" tail=")
        ubyte i=0
        while i<attempt_tail_size {
            gtrace.field(" ")
            gtrace.number(attempt_tail[i])
            i++
        }
        gtrace.finish()
        if have_page {
            gtrace.start_record("DIAGNOSTIC DISPLAYED endpoint=")
            gtrace.field(&gopher.endpoint)
            gtrace.field(" selector=")
            gtrace.field(&gopher.selector)
            gtrace.finish()
        }
    }

    sub diagnostic_line(uword label, ubyte row, ubyte colors) {
        clear_buffer()
        if label!=0 { text(label) }
        write_row(row,colors)
    }

    sub diagnostic_address(uword address, ubyte row) {
        ; Keep the entire address or selector available even on long requests.
        repeat {
            clear_buffer()
            text(address)
            write_row(row,DIAG)
            if column<WIDTH { break }
            address+=WIDTH
            row++
        }
    }

    sub diagnostics(bool can_retry, bool have_page) -> bool {
        ubyte choice=0
        bool technical=false
        bool retry_request=false
        uword feedback=0
        ubyte feedback_color=DIAG
        clear_buffer()
        ubyte row
        for row in 0 to 59 { write_row(row,DIAG) }
        diagnostic_line("  GOPHER DIAGNOSTICS",0,DIAG_FOCUS)
        diagnostic_line("  Up/Down or J/K: Move   Enter: Select   Esc: Return to page",1,DIAG)
        diagnostic_line("Attempted endpoint",10,DIAG)
        diagnostic_address(attempt_target,11)
        diagnostic_line("Attempted selector",14,DIAG)
        if @(attempt_target+128)==0 { diagnostic_line("(root)",15,DIAG) }
        else { diagnostic_address(attempt_target+128,15) }
        diagnostic_line("Currently displayed endpoint",20,DIAG)
        if have_page {
            diagnostic_address(&gopher.endpoint,21)
            diagnostic_line("Currently displayed selector",24,DIAG)
            if gopher.selector[0]==0 { diagnostic_line("(root)",25,DIAG) }
            else { diagnostic_address(&gopher.selector,25) }
        } else { diagnostic_line("(no page)",21,DIAG) }
        clear_buffer()
        if attempt_status!=0 { text("ERROR  ") }
        text("Bytes received: ")
        number(attempt_bytes)
        text("   End marker: ")
        if attempt_dot { text("seen") } else { text("not seen") }
        text("   Result: ")
        if attempt_status!=0 { number(attempt_status) write_row(30,ERROR_COLOR) }
        else { text("OK") write_row(30,DIAG) }
        if attempt_notice!=0 { error_message(attempt_notice,29) }
        repeat {
            diagnostic_option("Transfer summary",3,choice==0)
            diagnostic_option("Technical details",4,choice==1)
            if gtrace.enabled { diagnostic_option("Save report to GOPHER.LOG",5,choice==2) }
            else { diagnostic_option("Save report (logging unavailable)",5,choice==2) }
            if can_retry { diagnostic_option("Retry request",6,choice==3) }
            else { diagnostic_option("Retry request (no failed page request)",6,choice==3) }
            diagnostic_option("Return to page",7,choice==4)
            if technical { diagnostic_details() }
            else {
                diagnostic_line(0,32,DIAG)
                diagnostic_line(0,33,DIAG)
            }
            diagnostic_line(feedback,35,feedback_color)
            ubyte key=txt.waitkey()
            when key {
                27 -> break
                17, 'j', 'J' -> { if choice<4 { choice++ } }
                145, 'k', 'K' -> { if choice>0 { choice-- } }
                13 -> {
                    feedback=0
                    feedback_color=DIAG
                    when choice {
                        0 -> technical=false
                        1 -> technical=true
                        2 -> {
                            if gtrace.enabled {
                                save_report(have_page)
                                if gtrace.failed {
                                    feedback="ERROR  Could not save GOPHER.LOG. Check the disk and try again."
                                    feedback_color=ERROR_COLOR
                                } else { feedback="Report appended to GOPHER.LOG." }
                            } else { feedback="Logging is unavailable in offline replay." }
                        }
                        3 -> {
                            if can_retry { retry_request=true }
                            else { feedback="There is no failed page request to retry." }
                        }
                        4 -> break
                    }
                    if retry_request or choice==4 { break }
                }
            }
        }
        invalid=true
        refresh()
        return retry_request
    }

    sub diagnostic_option(uword label, ubyte row, bool active) {
        if active { diagnostic_line(label,row,DIAG_FOCUS) }
        else { diagnostic_line(label,row,DIAG) }
    }

    sub diagnostic_details() {
        clear_buffer()
        text("Receive: ")
        number(attempt_receive)
        text("   Hangup: ")
        number(attempt_close)
        if gsockets.card==0 {
            text("   LSR: ")
            number(attempt_lsr)
            text("   MSR: ")
            number(attempt_msr)
        }
        text("   Drain cutoff: ")
        number(attempt_cutoff as ubyte)
        write_row(32,DIAG)
        clear_buffer()
        text("Trailing wire bytes:")
        ubyte i=0
        while i<attempt_tail_size {
            append(32)
            number(attempt_tail[i])
            i++
        }
        write_row(33,DIAG)
    }

    sub new_page() {
        selected = 0
        top = 0
        invalid = true
        refresh()
    }

    sub refresh() {
        if gopher.count == 0 { selected = 0 top = 0 }
        else {
            selected = min(selected, gopher.count-1)
            if selected < top { top = selected }
            if selected >= top+HEIGHT { top = selected-HEIGHT+1 }
            if gopher.count > HEIGHT { top = min(top, gopher.count-HEIGHT) }
            else { top = 0 }
        }
        if not invalid and selected == drawn_selected and top == drawn_top { return }
        bool scrolling=not invalid and top!=drawn_top
        if scrolling {
            gtrace.start_record("SCROLL BEGIN top=")
            gtrace.number(top+1)
            gtrace.finish()
        }
        sys.waitvsync()
        ubyte row
        ubyte delta
        if invalid {
            header()
            for row in FIRST to LAST {
                if gtrace.enabled and ((row-FIRST)&7)==0 {
                    gtrace.start_record("DRAW ROWS BEGIN screen_row=")
                    gtrace.number(row)
                    gtrace.finish()
                }
                render_row(row, top+row-FIRST)
            }
        } else {
            if drawn_selected >= drawn_top and drawn_selected < drawn_top+HEIGHT {
                color_row((FIRST+drawn_selected-drawn_top) as ubyte, NORMAL)
            }
            if top > drawn_top and top-drawn_top <= 4 {
                delta = (top-drawn_top) as ubyte
                for row in FIRST to LAST-delta { copy_row(row+delta, row) }
                for row in LAST-delta+1 to LAST { render_row(row, top+row-FIRST) }
            } else if top < drawn_top and drawn_top-top <= 4 {
                delta = (drawn_top-top) as ubyte
                row = LAST
                while row >= FIRST+delta {
                    copy_row(row-delta, row)
                    row--
                }
                for row in FIRST to FIRST+delta-1 { render_row(row, top+row-FIRST) }
            } else if top != drawn_top {
                for row in FIRST to LAST { render_row(row, top+row-FIRST) }
            }
        }
        if gopher.count > 0 {
            color_row((FIRST+selected-top) as ubyte, FOCUS)
        }
        drawn_selected = selected
        drawn_top = top
        invalid = false
        footer()
        if scrolling { gtrace.event("SCROLL END") }
    }

    sub move(ubyte key) {
        if gopher.count == 0 { return }
        when key {
            17, 'j' -> { if selected+1 < gopher.count { selected++ } }
            145, 'k' -> { if selected > 0 { selected-- } }
            'n', 'N', ' ' -> {
                selected = min(selected+HEIGHT, gopher.count-1)
                top += HEIGHT
            }
            'p', 'P' -> {
                if top >= HEIGHT { top -= HEIGHT } else { top = 0 }
                if selected >= HEIGHT { selected -= HEIGHT }
                else { selected = 0 }
            }
            19 -> selected = 0
            4 -> selected = gopher.count-1
        }
        refresh()
    }

    sub input_echo(uword source, ubyte size) {
        clear_buffer()
        text("> ")
        ubyte first = 0
        if size > 76 { first = size-76 }
        text(source+first)
        if column < WIDTH { append('_') }
        write_row(59, CHROME)
    }

    ; Complete rows never pass through CHROUT, so column 79 cannot wrap.
    asmsub write_row(ubyte row @Y, ubyte colors @A) clobbers(A, X, Y) {
        %asm {{
            sta  P8ZP_SCRATCH_B1
            stz  cx16.VERA_CTRL
            stz  cx16.VERA_ADDR_L
            tya
            clc
            adc  #>txt.VERA_TEXTMATRIX
            sta  cx16.VERA_ADDR_M
            lda  #(txt.VERA_TEXTMATRIX >> 16) | $10
            sta  cx16.VERA_ADDR_H
            ldx  #0
-           lda  p8b_gview.p8v_rowbuf,x
            sta  cx16.VERA_DATA0
            lda  P8ZP_SCRATCH_B1
            sta  cx16.VERA_DATA0
            inx
            cpx  #80
            bne  -
            rts
        }}
    }

    asmsub color_row(ubyte row @Y, ubyte colors @A) clobbers(A, X, Y) {
        %asm {{
            pha
            stz  cx16.VERA_CTRL
            lda  #1
            sta  cx16.VERA_ADDR_L
            tya
            clc
            adc  #>txt.VERA_TEXTMATRIX
            sta  cx16.VERA_ADDR_M
            lda  #(txt.VERA_TEXTMATRIX >> 16) | $20
            sta  cx16.VERA_ADDR_H
            pla
            ldx  #80
-           sta  cx16.VERA_DATA0
            dex
            bne  -
            rts
        }}
    }

    ; Copy in the caller's overlap-safe row order. Both text and colors move.
    asmsub copy_row(ubyte source @Y, ubyte destination @X) clobbers(A, X, Y) {
        %asm {{
            stz  cx16.VERA_CTRL
            stz  cx16.VERA_ADDR_L
            tya
            clc
            adc  #>txt.VERA_TEXTMATRIX
            sta  cx16.VERA_ADDR_M
            lda  #(txt.VERA_TEXTMATRIX >> 16) | $10
            sta  cx16.VERA_ADDR_H
            lda  #1
            sta  cx16.VERA_CTRL
            stz  cx16.VERA_ADDR_L
            txa
            clc
            adc  #>txt.VERA_TEXTMATRIX
            sta  cx16.VERA_ADDR_M
            lda  #(txt.VERA_TEXTMATRIX >> 16) | $10
            sta  cx16.VERA_ADDR_H
            ; Eight bytes per iteration: less branch overhead while preserving
            ; both bytes of every cell (20 * 8 = 160 bytes per visible row).
            ldx  #20
-           .rept 8
            lda  cx16.VERA_DATA0
            sta  cx16.VERA_DATA1
            .endrept
            dex
            bne  -
            stz  cx16.VERA_CTRL
            rts
        }}
    }
}
