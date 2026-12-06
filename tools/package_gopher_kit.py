"""Package the Gopher fixture and the matching guest builds."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
files = {
    'GDIAG.PRG': 'build/gopher_diag.prg',
    'GCOMPARE.PRG': 'build/gcompare.prg',
    'GTIMING.PRG': 'build/gtiming.prg',
    'GOPHER.PRG': 'build/gopher.prg',
    'x16net.bin': 'build/x16net.bin',
    'x16net.p8': 'prog8/x16net.p8',
    'CALYPSO/GOPHER.PRG': 'build/gopher_calypso.prg',
    'CALYPSO/NET.BIN': 'third_party/calypso/NET.BIN',
    'CALYPSO/libnet.p8': 'third_party/gillham/libnet.p8',
    'CALYPSO/lib.p8': 'third_party/gillham/lib.p8',
    'CALYPSO/GILLHAM-LICENSE': 'third_party/gillham/LICENSE',
    'CALYPSO/net-bin-source.tar.gz': 'third_party/calypso/net-bin-source.tar.gz',
    'SOCKETS/GOPHER.PRG': 'build/gopher_portable.prg',
    'SOCKETS/SPROBE.PRG': 'build/socket_probe.prg',
    'SOCKETS/sockets.bin': 'build/sockets.bin',
    'SOCKETS/x16net.bin': 'build/x16net.bin',
    'SOCKETS/NET.BIN': 'third_party/calypso/NET.BIN',
    'SOCKETS/sockets.p8': 'prog8/sockets.p8',
    'SOCKETS/sockets.inc': 'include/sockets.inc',
    'SOCKETS/net-bin-source.tar.gz': 'third_party/calypso/net-bin-source.tar.gz',
    'THIRD-PARTY.md': 'third_party/README.md',
    'fixture.json': 'diagnostics/gopher/fixture.json',
    'gopher_diag_fixture.pl': 'tools/gopher_diag_fixture.pl',
    'gopher_diag_fixture.py': 'tools/gopher_diag_fixture.py',
    'gopher_diag_decode.py': 'tools/gopher_diag_decode.py',
    'START-HERE.md': 'docs/GOPHER-HARDWARE-TEST.md',
    'LICENSE': 'LICENSE',
}
for variant in ("calypso", "sockets"):
    for program in ("gdiag", "gcompare", "gtiming"):
        files[f"{variant.upper()}/{program.upper()}.PRG"] = f"build/{variant}/{program}.prg"

# Include a buildable source tree beside the ready-to-run kit.
source_roots = {
    'examples': {'.p8'},
    'examples/calypso': {'.p8'},
    'examples/diagnostic': {'.p8'},
    'prog8': {'.p8'},
    'src': {'.asm'},
    'include': {'.inc'},
    'tools': {'.py', '.pl', '.sh'},
    't': {'.py', '.p8', '.md'},
    'docs': {'.md', '.gph'},
    'diagnostics/gopher': {'.json', '.md'},
    'diagnostics/gopher/calypso': {'.md', '.patch'},
    'third_party': {'.md'},
    'third_party/gillham': {'.p8'},
    'third_party/calypso': {'.BIN', '.gz'},
}
source_paths = [root / name for name in (
    'Makefile', 'VERSION', 'LICENSE', 'README.md', 'CHANGELOG.md', 'requirements-test.txt',
    'third_party/gillham/LICENSE', 'diagnostics/gopher/calypso/GILLHAM-LICENSE',
)]
for directory, extensions in source_roots.items():
    source_paths.extend(
        path for path in (root / directory).iterdir()
        if path.is_file() and path.suffix in extensions
    )

with ZipFile(root / 'build/X16-Gopher-Diagnostics.zip', 'w', ZIP_DEFLATED) as kit:
    for name, source in files.items():
        kit.write(root / source, name)
    for source in sorted(source_paths):
        kit.write(source, 'source/' + source.relative_to(root).as_posix())
