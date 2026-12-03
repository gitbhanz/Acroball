#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app="${1:-Build/Acroball.app}"
codesign --verify --deep --strict "$app"
python3 - "$app" <<'PY'
from pathlib import Path
import plistlib, subprocess, sys
app = Path(sys.argv[1])
exe = app/'Contents/MacOS/Acroball'
def run(*args):
    return subprocess.run(args, check=True, capture_output=True)
archs = set(run('lipo','-archs',exe).stdout.decode().split())
assert archs == {'arm64','x86_64'}, archs
rights = plistlib.loads(run('codesign','-d','--entitlements',':-',app).stdout)
info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
expected_rights = {'com.apple.security.app-sandbox': True, 'com.apple.security.files.user-selected.read-only': True,
                   'com.apple.security.files.bookmarks.app-scope': True}
assert rights == expected_rights, rights
assert not any(key.startswith('SU') for key in info), 'Unexpected updater configuration'
assert not any(p.suffix in {'.framework', '.xpc', '.appex'} for p in app.rglob('*')), 'Unexpected embedded component'
libraries = run('otool','-arch','arm64','-L',exe).stdout.decode().splitlines()[1:]
for line in libraries:
    library = line.strip().split(' (compatibility')[0]
    assert library.startswith(('/usr/lib/', '/System/Library/')), library
signature = run('codesign','-dvv',app).stderr.decode()
assert 'runtime)' in signature,signature
files = [p for p in app.rglob('*') if p.is_file() and not p.is_symlink()]
assert not any(p.suffix.lower() in {'.fig','.pdf','.swift','.dylib'} for p in files)
total = sum(p.stat().st_size for p in files)
print(f'Universal reader: {total:,} bytes. Verified signature, hardened runtime, read-only PDF access, and system-only dependencies.')
PY
