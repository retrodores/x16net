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
    'fixture.json': 'diagnostics/gopher/fixture.json',
    'gopher_diag_fixture.pl': 'tools/gopher_diag_fixture.pl',
    'gopher_diag_fixture.py': 'tools/gopher_diag_fixture.py',
    'gopher_diag_decode.py': 'tools/gopher_diag_decode.py',
    'START-HERE.md': 'docs/GOPHER-HARDWARE-TEST.md',
    'LICENSE': 'LICENSE',
}
with ZipFile(root / 'build/X16-Gopher-Diagnostics.zip', 'w', ZIP_DEFLATED) as kit:
    for name, source in files.items():
        kit.write(root / source, name)
