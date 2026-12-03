%encoding iso
%import textio
%import gopher_view
%memtop $8000

main {
    sub start() {
        gview.initialize()
        void gopher.copy(&gopher.endpoint,"Offline weather menu",128)
        if not gopher.replay() {
            gview.message("Could not read WEATHER.GPH. Press any key.",false)
            void txt.waitkey()
        } else {
            void gopher.copy(gview.attempt_target,"Offline replay",128)
            void gopher.copy(gview.attempt_target+128,"WEATHER.GPH",256)
            @(gview.attempt_target+384)=gopher.kind
            gview.capture_attempt()
            gview.new_page()
            repeat {
                ubyte key=txt.waitkey()
                when key {
                    'q', 'Q' -> break
                    'd', 'D' -> void gview.diagnostics(false,true)
                    else -> gview.move(key)
                }
            }
        }
        txt.clear_screen()
        txt.iso_off()
    }
}
