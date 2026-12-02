; The transport takes a single IPv4 address or hostname and a decimal port.
%encoding iso
%import gopher_client

gaddress {
    const ubyte HOST_MAX=93
    const ubyte PORT_MAX=5
    ubyte[94] host
    ubyte[6] port

    sub valid_host(uword source) -> bool {
        ubyte size=0
        while @(source+size)!=0 {
            ubyte value=@(source+size)
            if not (value in ['.', '-'] or value>='a' and value<='z' or
                    value>='A' and value<='Z' or value>='0' and value<='9') { return false }
            if size==HOST_MAX { return false }
            size++
        }
        return size>0
    }

    sub valid_port(uword source) -> bool {
        ubyte size=0
        uword value=0
        while @(source+size)!=0 {
            ubyte digit=@(source+size)
            if size==PORT_MAX or digit<'0' or digit>'9' { return false }
            if value>6553 or value==6553 and digit>'5' { return false }
            value=value*10+digit-'0'
            size++
        }
        return value>0
    }

    sub port_fits(uword source) -> bool {
        ubyte size=0
        while host[size]!=0 { size++ }
        size++
        while @(source)!=0 {
            size++
            source++
        }
        return size<=95
    }

    sub split(uword source) -> bool {
        ubyte i=0
        while @(source+i)!=0 and @(source+i)!=':' {
            if i==HOST_MAX { return false }
            host[i]=@(source+i)
            i++
        }
        host[i]=0
        if @(source+i)!=':' or not valid_host(&host) { return false }
        if not valid_port(source+i+1) or not port_fits(source+i+1) { return false }
        return gopher.copy(&port,source+i+1,6)
    }

    sub compose(uword destination) {
        ubyte size=0
        while host[size]!=0 {
            @(destination+size)=host[size]
            size++
        }
        @(destination+size)=':'
        void gopher.copy(destination+size+1,&port,6)
    }
}
