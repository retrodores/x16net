%encoding iso
%import textio
%import syslib
%import diskio

glog {
    sub overwrite() -> bool {
        txt.print("Overwrite and start fresh? (y/N) ")
        ubyte key=txt.waitkey()
        txt.nl()
        return key=='y' or key=='Y'
    }

    sub create(str name) -> bool {
        ubyte length=0
        uword cursor=name
        while @(cursor)!=0 { length++ cursor++ }
        cbm.SETNAM(length,name)
        cbm.SETLFS(12,8,12)
        void cbm.OPEN()
        if_cs { cbm.CLOSE(12) return false }
        ubyte result=diskio.status_code()
        cbm.CLOSE(12)
        return result==0 and diskio.status_code()==0
    }
}
