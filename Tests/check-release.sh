#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app="${1:-Build/Acroball.app}"
codesign --verify --deep --strict "$app"
python3 - "$app" <<'PY'
from pathlib import Path
import base64, plistlib, subprocess, sys
app = Path(sys.argv[1])
exe = app/'Contents/MacOS/Acroball'
def run(*args):
    return subprocess.run(args, check=True, capture_output=True)
archs = set(run('lipo','-archs',exe).stdout.decode().split())
assert archs == {'arm64','x86_64'}, archs
rights = plistlib.loads(run('codesign','-d','--entitlements',':-',app).stdout)
info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
identifier = info['CFBundleIdentifier']
assert rights == {'com.apple.security.app-sandbox':True,'com.apple.security.files.user-selected.read-only':True,'com.apple.security.files.bookmarks.app-scope':True,
                  'com.apple.security.temporary-exception.mach-lookup.global-name':[identifier+'-spks', identifier+'-spki']}, rights
for key in ('SUEnableAutomaticChecks','SUAllowsAutomaticUpdates','SUAutomaticallyUpdate','SUSendsSystemProfile','SUShowReleaseNotes'):
    assert info[key] is False, key
for key in ('SUEnableInstallerLauncherService','SUEnableDownloaderService','SURequireSignedFeed','SUVerifyUpdateBeforeExtraction'):
    assert info[key] is True, key
assert info['SUFeedURL'].startswith('https://') and len(base64.b64decode(info['SUPublicEDKey'],validate=True)) == 32
framework = app/'Contents/Frameworks/Sparkle.framework'
assert set(run('lipo','-archs',framework/'Sparkle').stdout.decode().split()) == archs
assert '@rpath/Sparkle.framework/' in run('otool','-L',exe).stdout.decode()
notices = app/'Contents/Resources/ThirdPartyLicenses.txt'
assert notices.is_file() and 'EXTERNAL LICENSES' in notices.read_text(), 'Missing third-party license notices'
for helper in ('Autoupdate','Updater.app','XPCServices/Installer.xpc','XPCServices/Downloader.xpc'):
    run('codesign','--verify','--strict',framework/helper)
signature = run('codesign','-dvv',app).stderr.decode()
assert 'runtime)' in signature,signature
files = [p for p in app.rglob('*') if p.is_file() and not p.is_symlink()]
assert not any(p.suffix.lower() in {'.fig','.pdf','.swift','.dylib'} for p in files)
total = sum(p.stat().st_size for p in files)
sparkle = sum(p.stat().st_size for p in files if framework in p.parents)
print(f'Universal release: {total:,} bytes ({sparkle:,} bytes of Sparkle). Verified hardened runtime, sandbox, signed-feed settings, helpers, and read-only PDF access.')
PY
