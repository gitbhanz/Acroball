<p align="center">
  <img src="docs/assets/acroball-icon.png" width="104" alt="Acroball logo: an acrobat balancing a ball">
</p>

<h1 align="center">Acroball</h1>

<p align="center"><strong>Make room for the page.</strong><br>
A small, native PDF reader for Mac. Comfortable colors. A familiar place to return.</p>

<p align="center">
  <strong>macOS 14+</strong> &nbsp; · &nbsp; Apple silicon &amp; Intel &nbsp; · &nbsp; MIT licensed
</p>

<p align="center">
  <a href="#why-acroball">Why Acroball</a> &nbsp; · &nbsp;
  <a href="#your-page-your-light">Screenshots</a> &nbsp; · &nbsp;
  <a href="#small-app-clear-numbers">Performance</a> &nbsp; · &nbsp;
  <a href="#try-acroball">Get started</a>
</p>

![Acroball in Light mode, with three PDFs open and a two-page reading spread](docs/assets/reading-light.png)

<p align="center"><sub>A real capture of the current reader, using original sample documents.</sub></p>

## Why Acroball?

If Acrobat Reader feels like too much for everyday reading, Acroball keeps the essentials close: your documents, your page, and your reading controls.

**Lightweight by design.** The measured universal Mac app is just **1.23 MB**, built on the Mac's own PDF engine. See the [measurements below](#small-app-clear-numbers) for size, memory, and document-switching results.

**A clean UI, with room for the page.** Switch between open PDFs by their covers, collapse the sidebar, or fit one or two pages. Search selectable text and jump straight to a match.

**Open source under MIT.** Read the code, adapt the reader to your needs, or help improve it. The [source](Acroball) and [license](LICENSE) are here for everyone to inspect.

**Comfort reaches the page.** Dark and Sepia change the PDF's page colors. Adjust brightness and contrast for each document, or switch back to its original colors.

**Your place stays with you.** Switch between PDFs with their own page and zoom positions. Reopen a document at your saved reading position, and find recent files from the last 30 days.

**Local reading, without an account.** Documents are processed on your Mac, opened read-only, and never uploaded by the app. Open a PDF and start reading; there is no sign-in step.

## Your page, your light

<table>
  <tr>
    <td width="50%"><strong>Dark</strong><br>Dark paper for a quieter screen.</td>
    <td width="50%"><strong>Sepia</strong><br>Warm pages, with the sidebar tucked away.</td>
  </tr>
  <tr>
    <td><a href="docs/assets/reading-dark.png"><img src="docs/assets/reading-dark.png" alt="Acroball in Dark mode: both the interface and PDF pages use dark colors"></a></td>
    <td><a href="docs/assets/reading-sepia.png"><img src="docs/assets/reading-sepia.png" alt="Acroball in Sepia mode: warm two-page spread and compact document covers"></a></td>
  </tr>
</table>

Choose **Light, Dark, Sepia, or System**. Brightness, contrast, and the original-color override are saved separately for each PDF.

## Small app. Clear numbers.

| **1.23 MB** | **126 MB** | **1.5 ms** |
| :---: | :---: | :---: |
| Universal app bundle | Median resident RAM, 250-page sample | p95 tab-selection work |

Measured on an **Apple M1 with 16 GB RAM**, running macOS 27.0. App size is uncompressed; RAM comes from three launches with a generated text-only PDF. Tab-selection timing excludes repainting. Scans, photographs, and different Macs can produce different results.

[Measurement details and raw results →](docs/PERFORMANCE.md)

### Storage context: Acroball and Acrobat Reader

| macOS storage reference | Figure |
| --- | ---: |
| Acroball's measured universal app bundle | **1.23 MB** |
| Adobe's published available-disk-space requirement for Acrobat Reader | **1 GB** |

The Adobe figure is required free space, not a measured app bundle. This provides storage context; it is not a comparison of RAM use or speed. [Adobe's official requirements](https://helpx.adobe.com/reader/desktop/system-requirements.html) · [Measurement notes](docs/PERFORMANCE.md#acrobat-reader-storage-context).

## Try Acroball

Acroball is currently available **to build from source**. A signed installer has not been published.

1. [Download the source](https://github.com/gitbhanz/Acroball/archive/refs/heads/main.zip) or clone this repository.
2. Open `Acroball.xcodeproj` in Xcode.
3. Select **Acroball → My Mac**, then **Run**.

[Build instructions and keyboard shortcuts](docs/DEVELOPMENT.md) · [Report an issue](https://github.com/gitbhanz/Acroball/issues)

Acroball focuses on PDF reading. Editing, annotation, and OCR are outside the current feature set.

## Help shape the reader

Found a difficult PDF, a rough edge, or a reading workflow worth improving? [Open an issue](https://github.com/gitbhanz/Acroball/issues) or see the [contribution guide](CONTRIBUTING.md). Please use documents you have permission to share.

## License

[MIT](LICENSE). You can use, modify, and redistribute Acroball, including commercially. Keep the copyright and license notice with redistributed copies.
