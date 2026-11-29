%encoding iso
%import syslib
%import diskio
%import conv

; Each checkpoint is a complete append and CLOSE, so resetting the X16
; preserves the last completed record. Only the browser enables this.
gtrace {
    const ubyte CHANNEL = 12
    str filename = "gopher.log"
    str append_name = "gopher.log,S,A"
    bool enabled
    bool failed
    bool opened
    uword size
    uword buffer=memory("gopher_trace_record", 512, 0)

    sub initialize() {
        enabled=true
        if diskio.f_open(filename) {
            diskio.f_close()
        } else if diskio.f_open_w(filename) {
            diskio.f_close_w()
        } else {
            failed=true
            return
        }
        event("--- GOPHER TRACE SESSION 1 ---")
    }

    sub start_record(str stage) {
        if not enabled or failed { return }
        size=0
        opened=true
        field(stage)
    }

    sub field(uword source) {
        if not opened { return }
        while size<510 and @(source)!=0 {
            ubyte value=@(source)
            ; Internal stage labels can use the PETSCII uppercase range.
            if value>=193 and value<=218 { value-=128 }
            if value<32 or value>126 { value='?' }
            @(buffer+size)=value
            size++
            source++
        }
    }

    sub number(uword value) {
        if opened { field(conv.str_uw(value)) }
    }

    sub finish() {
        if not opened { return }
        opened=false
        @(buffer+size)=13
        @(buffer+size+1)=10
        size+=2
        cbm.SETNAM(14,append_name)
        cbm.SETLFS(CHANNEL,8,CHANNEL)
        void cbm.OPEN()
        if_cs {
            cbm.CLOSE(CHANNEL)
            failed=true
            return
        }
        cbm.CHKOUT(CHANNEL)
        if_cs {
            cbm.CLRCHN()
            cbm.CLOSE(CHANNEL)
            failed=true
            return
        }
        uword sent=0
        while sent<size {
            uword count
            bool carry
            ubyte chunk=min(255,size-sent) as ubyte
            carry, count=cx16.MCIOUT(chunk,buffer+sent,false)
            if carry or count==0 or count>chunk { failed=true break }
            sent+=count
        }
        ubyte write_status=cbm.READST()
        cbm.CLRCHN()
        cbm.CLOSE(CHANNEL)
        if write_status!=0 or diskio.status_code()!=0 { failed=true }
    }

    sub event(str stage) {
        start_record(stage)
        finish()
    }
}
