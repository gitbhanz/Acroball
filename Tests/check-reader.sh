#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/Checks
swiftc -O -module-cache-path .build/Checks/ModuleCache -o .build/Checks/ReaderChecks \
  Acroball/ReadingColors.swift Acroball/PageContent.swift Acroball/PageRenderer.swift Acroball/PDFSurface.swift Acroball/DocumentSearch.swift Acroball/RecentHistory.swift Acroball/DocumentCover.swift Acroball/UpdateSession.swift Acroball/Workspace.swift Acroball/ReaderWindow.swift Tests/ReaderChecks.swift Tests/ColorChecks.swift Tests/RecentChecks.swift Tests/CoverChecks.swift
.build/Checks/ReaderChecks "$PWD/.build/Checks/Fixtures"
