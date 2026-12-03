# Contributing to Acroball

Keep changes focused on the PDF reading experience. For a substantial feature
or architectural change, open an issue describing the user problem and proposed
behavior before implementation.

## Report a bug

Include your macOS version, Mac architecture, Acroball commit or version,
steps to reproduce, expected behavior, and observed behavior. For rendering
problems, mention the selected appearance, page layout, and display adjustments.

Use a small synthetic PDF or a document you have permission to share. Remove
personal information from screenshots and logs, including local file paths.

## Develop and verify

Follow the build instructions in [README.md](README.md). The app uses Apple's
system frameworks and a pinned Sparkle dependency for updates. Preserve the
package lockfile and bundled third-party notices.

- Preserve sandboxing, read-only document access, and the balance of
  security-scoped resource access.
- Keep PDF loading, rendering, search, and cover work responsive. Measure
  performance changes against the same documents and settings.
- Keep design references, generated fixtures, and research outside the shipped
  app. The `Acroball` directory is synchronized into the Xcode app target.
- Run `sh Tests/check-reader.sh` for changes to reader or display behavior.
- Build a universal release and run `sh Tests/check-release.sh` with its app
  path. See the README for the complete command.

In your pull request, explain the problem, what changed, the checks you ran,
and any remaining limitations. Include regression coverage when a behavior
change warrants it. The reader suite needs an interactive macOS desktop; say
explicitly if you could not run its window-capture checks.

## Source organization

| Path | Purpose |
| --- | --- |
| `Acroball/` | App source, entitlements, and assets |
| `Acroball.xcodeproj/` | Xcode project and shared scheme |
| `Tests/` | Local verification scripts and synthetic fixture generators |
| `.github/workflows/`, `Release/` | Signed-release publishing workflow and script |
| `.build/`, `Build/` | Ignored local build products |

Local design-reference directories and Figma files are excluded from Git and
are not required to build the app.

## License

By submitting a contribution, you agree that it may be distributed under the
project's [MIT License](LICENSE). Only contribute material you have permission
to license under those terms, and preserve any applicable attribution.
