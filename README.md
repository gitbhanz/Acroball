# Acroball

A native PDF reader for macOS, built with SwiftUI, AppKit, and PDFKit.

Acroball focuses on reading: switch between documents, fit one page or a
two-page spread to the window, and adjust the page appearance for comfortable
reading.

## Features

- Open multiple PDFs through the file picker, drag and drop, or Finder.
- Switch documents from a sidebar or compact cover rail.
- Fit a single page or two adjacent pages, zoom, and jump to a page.
- Search selectable PDF text and move between matches.
- Choose System, Light, Dark, or Sepia appearance.
- Save brightness, contrast, and original-color settings for each PDF.
- Remember reading positions, with an option to turn this off.
- Reopen recent documents from the last 30 days, or clear the recent list.

Acroball is a reader. It does not provide PDF editing, annotation, or OCR.

## Build and run

The app targets macOS 14 or later on Apple silicon and Intel Macs. Building
requires the full Xcode installation and its macOS SDK. This checkout was
validated with Xcode 27.2.

Open `Acroball.xcodeproj`, select the **Acroball** scheme and **My Mac**, then
choose **Product > Run**. Acroball builds with Apple’s system frameworks.

To build a universal release from the repository root:

```sh
xcodebuild -project Acroball.xcodeproj \
  -scheme Acroball \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath .build/Release \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO build
```

The app is produced at `.build/Release/Build/Products/Release/Acroball.app`.
These settings use ad hoc signing for local development. This source release
does not include an Apple-notarized installer.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Open PDFs | Command-O |
| Close the current document | Command-W |
| Find text | Command-F |
| Next / previous match | Command-G / Shift-Command-G |
| Fit one page / two pages | Command-1 / Command-2 |
| Zoom in / out | Command-= / Command-- |
| Next / previous document | Control-Tab / Shift-Control-Tab |
| Toggle sidebar | Control-Command-S |
| Toggle page thumbnails | Option-Command-T |
| Settings | Command-, |

## Local data and permissions

Acroball processes PDFs on your Mac. The app is sandboxed with read-only access
to files you select and permission to retain security-scoped bookmarks.

Reading preferences and positions are stored locally. Recent history stores
file locations and access bookmarks locally so you can reopen a document.
Use the trash button in the **Recent** sidebar to clear that history; this
does not delete your PDFs. Turning off **Remember reading position** controls
saved positions separately from the recent list.

Opening an external link in a PDF can launch another app, such as your browser.
That app's network activity and privacy settings are separate from Acroball.

## Verification

Run the reader checks from the repository root:

```sh
sh Tests/check-reader.sh
```

The suite generates synthetic PDFs under `.build/Checks/Fixtures` and covers
page fitting, rotation, document switching, search, saved positions, reading
colors, recent history, and document covers. It also reports document-switch
timing. The composited-window color checks require macOS 14.4 or later and an
interactive desktop session; they capture only the test process's own window.

After building the universal release above, run:

```sh
sh Tests/check-release.sh .build/Release/Build/Products/Release/Acroball.app
```

This checks both CPU architectures, the signature, hardened runtime, expected
sandbox entitlements, excluded source/fixture files, and the bundle's file size.
It does not establish Developer ID signing or notarization.

## Contributing

Bug reports and focused pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md)
for build checks and information to include in a report. Use a synthetic or
publicly shareable PDF when reporting a document-specific issue.

## License

Acroball's own code is available under the [MIT License](LICENSE), including permission
for commercial use. Please retain the license and copyright notice when
redistributing the software.
