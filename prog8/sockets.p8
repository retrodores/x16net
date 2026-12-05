; Portable TCP ABI v1. Load sockets.bin into unbanked RAM at $8800.
sockets {
    const ubyte TEXELEC = 1
    const ubyte CALYPSO = 2
    extsub $8800 = init(ubyte card @A) clobbers(X,Y) -> ubyte @A, bool @Pc
    extsub $8803 = shutdown() clobbers(X,Y) -> ubyte @A, bool @Pc
    extsub $8806 = connect(uword endpoint @XY) clobbers(X,Y) -> ubyte @A, bool @Pc
    extsub $8809 = disconnect() clobbers(X,Y) -> ubyte @A, bool @Pc
    extsub $880c = read(ubyte length @A, uword buffer @XY) clobbers() -> ubyte @A, uword @XY, bool @Pc
    extsub $880f = write(ubyte length @A, uword buffer @XY) clobbers() -> ubyte @A, uword @XY, bool @Pc
    extsub $8812 = backend() clobbers() -> ubyte @A
}
