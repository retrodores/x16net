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
# Include a buildable source tree beside the ready-to-run kit.
source_roots = {
    'examples': {'.p8'},
    'prog8': {'.p8'},
    'src': {'.asm'},
    'include': {'.inc'},
    'tools': {'.py', '.pl', '.sh'},
    't': {'.py', '.p8', '.md'},
    'docs': {'.md', '.gph'},
    'diagnostics/gopher': {'.json', '.md'},
}
source_paths = [root / name for name in (
    'Makefile', 'VERSION', 'LICENSE', 'README.md', 'CHANGELOG.md', 'requirements-test.txt',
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
