#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift \
    Tests/ReaderPositionTests.swift -o "$temp/reader-tests"
"$temp/reader-tests"
swiftc Hehe/ReaderWorkPool.swift Tests/ReaderWorkPoolTests.swift -o "$temp/reader-work-tests"
"$temp/reader-work-tests"
swiftc Hehe/ReaderPagerState.swift Tests/ReaderPagerStateTests.swift -o "$temp/reader-pager-tests"
"$temp/reader-pager-tests"
