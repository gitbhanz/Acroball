#!/usr/bin/env python3
"""Capture real reader windows and measure an isolated copy of the release app.

Run from an interactive macOS desktop after building a universal release.
All generated documents and app copies stay in .build/Readme. Screenshots and
the aggregate benchmark record go into docs/. This never publishes anything.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import statistics
import subprocess
import tempfile
import time
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo
from urllib.parse import unquote

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path, help="Existing, verified release app bundle")
modes = parser.add_mutually_exclusive_group()
modes.add_argument("--screenshots-only", action="store_true")
modes.add_argument("--metrics-only", action="store_true")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
source = args.app.resolve()
base = root / ".build/Readme"
base.mkdir(parents=True, exist_ok=True)
work = Path(tempfile.mkdtemp(prefix="capture-", dir=base))
session_id = uuid.uuid4().hex[:10]
assets = root / "docs/assets"
fixtures = work / "Fixtures"
for path in (work, assets, fixtures):
    path.mkdir(parents=True, exist_ok=True)


def run(*command):
    return subprocess.run([str(arg) for arg in command], check=True, capture_output=True)


print("Working directory:", work, flush=True)
print(run("sh", root / "Tests/check-release.sh", source).stdout.decode(), flush=True)
source_hashes = {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                 for p in sorted((root / "Acroball").glob("*.swift"))}


def prepare(name, identifier, sandboxed):
    target = work / (name + ".app")
    run("ditto", source, target)
    plist = target / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info["CFBundleIdentifier"] = identifier
    plist.write_bytes(plistlib.dumps(info))
    if sandboxed:
        rights = plistlib.loads(run("codesign", "-d", "--entitlements", ":-", source).stdout)
        entitlement = work / (name + ".entitlements")
        entitlement.write_bytes(plistlib.dumps(rights))
        run("codesign", "--force", "--options", "runtime", "--entitlements", entitlement, "--sign", "-", target)
    return target


preview = prepare("Showcase", "app.acroball.readme-showcase-" + session_id, False)
sources = sorted(p for p in (root / "Acroball").glob("*.swift") if p.name != "Main.swift")
compile_result = subprocess.run([
    "swiftc", "-O", "-module-cache-path", str(work / "ModuleCache"),
    "-o", str(preview / "Contents/MacOS/Acroball"),
    *map(str, sources), str(root / "Tests/ReadmeShowcase.swift"),
], capture_output=True)
(work / "compile.log").write_bytes(compile_result.stdout + compile_result.stderr)
compile_result.check_returncode()
run("codesign", "--force", "--options", "runtime", "--sign", "-", preview)
print("Generating original sample PDFs" + ("..." if args.metrics_only else " and capturing the reader's own window..."), flush=True)
capture_command = [str(preview / "Contents/MacOS/Acroball"), str(fixtures), str(assets)]
if args.metrics_only:
    capture_command.append("--fixtures-only")
capture = subprocess.run(capture_command, capture_output=True)
(work / "capture.log").write_bytes(capture.stdout + capture.stderr)
print(capture.stdout.decode(), flush=True)
capture.check_returncode()
shutil.copyfile(root / "Acroball/Assets.xcassets/AppIcon.appiconset/icon-512.png", assets / "acroball-icon.png")
if args.screenshots_only:
    raise SystemExit(0)


def active_pid(target):
    executable = str(target / "Contents/MacOS/Acroball")
    rows = run("ps", "-axo", "pid=,comm=").stdout.decode().splitlines()
    matches = [int(row.strip().split(maxsplit=1)[0]) for row in rows
               if len(row.strip().split(maxsplit=1)) == 2 and row.strip().split(maxsplit=1)[1] == executable]
    return matches[0] if len(matches) == 1 else None


def sample(pid, count=5):
    readings = []
    for _ in range(count):
        rss = int(run("ps", "-o", "rss=", "-p", pid).stdout.strip()) * 1024
        readings.append(rss)
        time.sleep(1)
    return readings


sample_pdf = fixtures / "250-page reading sample.pdf"
original_binary = (source / "Contents/MacOS/Acroball").read_bytes()
runs = []
for number in range(1, 4):
    identifier = "app.acroball.readme-benchmark-" + session_id + "-" + str(number)
    target = prepare("Benchmark" + str(number), identifier, True)
    # Re-signing changes the Mach-O signature; compare executable code via UUIDs.
    original_uuids = run("dwarfdump", "--uuid", source / "Contents/MacOS/Acroball").stdout.decode().splitlines()
    copied_uuids = run("dwarfdump", "--uuid", target / "Contents/MacOS/Acroball").stdout.decode().splitlines()
    assert [line.split()[1:3] for line in original_uuids] == [line.split()[1:3] for line in copied_uuids]
    print("Measuring release app, run", number, "of 3...", flush=True)
    run("open", "-n", "-a", target, "--args", "-appearance", "light", "-rememberPlace", "NO")
    pid = None
    try:
        for _ in range(30):
            pid = active_pid(target)
            if pid is not None:
                break
            time.sleep(0.2)
        assert pid is not None, "Benchmark app did not launch"
        time.sleep(5)
        idle = sample(pid)
        run("open", "-a", target, sample_pdf)
        time.sleep(5)
        assert active_pid(target) == pid, "Opening the document restarted the benchmark app"
        reading = sample(pid)
        # The sandbox's generated recent entry confirms this document opened.
        history = Path.home() / "Library/Containers" / identifier / "Data/Library/Application Support/Acroball/Recent.plist"
        records = plistlib.loads(history.read_bytes())
        assert any(sample_pdf.name in unquote(str(record.get("url", ""))) for record in records), "Sample PDF did not open"
        runs.append({"run": number, "idle_rss_bytes": idle, "reading_250_pages_rss_bytes": reading})
    finally:
        if pid is not None and active_pid(target) == pid:
            os.kill(pid, signal.SIGTERM)

bundle_bytes = sum(p.stat().st_size for p in source.rglob("*") if p.is_file() and not p.is_symlink())
idle_all = [n for result in runs for n in result["idle_rss_bytes"]]
reading_all = [n for result in runs for n in result["reading_250_pages_rss_bytes"]]
assert all(hashlib.sha256((root / name).read_bytes()).hexdigest() == digest
           for name, digest in source_hashes.items()), "App source changed during measurement; rebuild and rerun"
results = {
    "date": datetime.now(ZoneInfo("America/Toronto")).date().isoformat(),
    "source_commit": run("git", "rev-parse", "HEAD").stdout.decode().strip(),
    "source_files_sha256": source_hashes,
    "macos": run("sw_vers", "-productVersion").stdout.decode().strip(),
    "cpu": run("sysctl", "-n", "machdep.cpu.brand_string").stdout.decode().strip(),
    "system_memory_bytes": int(run("sysctl", "-n", "hw.memsize").stdout.strip()),
    "architectures": run("lipo", "-archs", source / "Contents/MacOS/Acroball").stdout.decode().strip().split(),
    "release_executable_sha256": hashlib.sha256(original_binary).hexdigest(),
    "bundle_bytes": bundle_bytes,
    "fixture_pages": 250,
    "fixture_bytes": sample_pdf.stat().st_size,
    "fixture_sha256": hashlib.sha256(sample_pdf.read_bytes()).hexdigest(),
    "idle_rss_median_bytes": statistics.median(idle_all),
    "reading_rss_median_bytes": statistics.median(reading_all),
    "reading_rss_max_sample_bytes": max(reading_all),
    "sample_interval_seconds": 1,
    "settle_seconds": 5,
    "runs": runs,
    "notes": [
        "RSS of the main release app process, sampled with ps; includes resident shared pages.",
        "Same compiled executable UUIDs as the universal release, re-signed with isolated bundle IDs.",
        "Light appearance, default window, one generated text-only PDF, no scrolling during sampling.",
        "Steady-state samples are not lifetime peak memory or a guarantee for other documents.",
        "Screenshot capture uses a separate documentation process and is excluded from these measurements.",
    ],
}
(root / "docs/performance.json").write_text(json.dumps(results, indent=2) + "\n")
print(json.dumps({key: results[key] for key in ("cpu", "bundle_bytes", "idle_rss_median_bytes", "reading_rss_median_bytes", "reading_rss_max_sample_bytes")}), flush=True)
