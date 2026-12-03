# Acroball measurements

[Back to Acroball](../README.md) · [Raw results](performance.json)

These are measurements of the current reader, not targets or guarantees.

## Results

| Measurement | Result |
| --- | ---: |
| Universal app bundle, uncompressed | 1.23 MB (1,229,826 bytes) |
| Idle resident memory, median | 93.44 MB |
| Resident memory with a 250-page text PDF, median | 126.32 MB |
| Highest sampled resident memory with that PDF | 163.63 MB |
| Warm tab-selection work, median | 1.3 ms |
| Warm tab-selection work, p95 | 1.5 ms |

MB means 1,000,000 bytes. Memory figures describe the main app process's resident
set size (RSS), including resident shared pages. They are not Activity Monitor's
physical-footprint measure, total system RAM consumption, or a lifetime peak.

## Test setup

- **Date:** 2026-12-03.
- **Computer:** Apple M1, 16 GiB RAM; macOS 27.0.
- **Build:** universal arm64 + x86_64, Release, `-Osize`, built with Xcode 27.2.
- **Reader source:** [`59eb151`](https://github.com/gitbhanz/Acroball/commit/59eb151c85443f149ae45e0d1b22a48ba0ba6551). Exact source-file hashes and the release executable's SHA-256 are in the raw results.
- **PDF:** 250 generated text-only pages, 473,215 bytes. This is a synthetic workload; it contains no personal or copyrighted source documents.
- **View:** Light appearance, default 1080 × 740-point content window, one document, no scrolling during sampling.

### App size

The size is the sum of the release bundle's regular files, excluding symlink
aliases. It includes the executable and app assets for both supported CPU
architectures. It excludes this repository, documentation screenshots, sample
PDFs, tests, and build tools. It is not a compressed download size or the
filesystem's allocated-block count.

### Memory

Three fresh, sandboxed copies of the release app were launched through macOS
Launch Services. The copies have isolated bundle identifiers so the test does
not change the normal app's history or preferences. Their executable UUIDs
match the release binary; only bundle identity and ad hoc signing differ.

After a five-second settling period, `ps` sampled the main process's RSS five
times at one-second intervals. The same process then opened the generated PDF;
after another five-second settling period, five more samples were recorded.
The generated recent-file entry confirmed the document opened. Each median
combines 15 samples across the three launches. The maximum is the highest of
those 15 reading samples, not continuous peak monitoring.

These results describe a stationary text PDF in Light mode. Image-heavy scans,
multiple documents, rapid scrolling, display scale, Dark/Sepia rendering,
background system load, and OS version can change memory usage. No runtime
comparison with another reader was performed.

### Document switching

`Tests/check-reader.sh` measured 24 warm selections between a 250-page PDF and
a short rotation fixture. The timer surrounds the document-selection call;
it excludes asynchronous drawing and display refresh. This measures selection
work, not end-to-end visual latency. The suite also checked all 250 search
matches after repeated switches.

## Acrobat Reader storage context

Adobe's [official Acrobat Reader requirements](https://helpx.adobe.com/reader/desktop/system-requirements.html),
checked on 2026-12-03, list **1 GB of available disk space** for macOS. The page
was updated on 2026-11-05.

The README places that published requirement alongside Acroball's measured
**1.23 MB universal app bundle**. Required free disk space and measured bundle
files are different quantities, so this is storage context rather than an
equivalent installed-size test. It does not support a "times smaller" claim.
Acrobat Reader was not benchmarked with our test PDF; no relative memory or
speed claim is made.

## Reproduce

Build a universal release using the [development guide](DEVELOPMENT.md), then
run from the repository root in an interactive macOS desktop session:

```sh
sh Tests/check-reader.sh
sh Tests/check-release.sh .build/Release/Build/Products/Release/Acroball.app
python3 Tests/make-readme-assets.py .build/Release/Build/Products/Release/Acroball.app
```

The Python helper requires Python 3.9+, macOS 14.4+, and the full Xcode installation. It uses
only the standard library and local Apple tools. Temporary app copies and
original sample PDFs are generated under `.build/Readme`; macOS creates separate
sandbox data for the test copies. The helper checks its app PID, captures only
its own showcase window, and terminates the measured apps afterward.

Screenshots use the production reader views and an isolated demonstration
workspace. Capture runs in a separate process from the memory measurement.
The sample text and geometric cover art were created for this repository.
The helper supports `--screenshots-only` and `--metrics-only` for refreshing
one type of evidence at a time.
