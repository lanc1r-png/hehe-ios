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
swiftc Hehe/ReadingPosition.swift Hehe/ReaderStripGeometry.swift Tests/ReaderStripGeometryTests.swift -o "$temp/reader-strip-tests"
"$temp/reader-strip-tests"
swiftc Hehe/ReaderGesturePolicy.swift Tests/ReaderGesturePolicyTests.swift -o "$temp/reader-gesture-tests"
"$temp/reader-gesture-tests"
swiftc Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift Hehe/ReaderStripGeometry.swift Hehe/ReaderAdvancedLayout.swift Tests/ReaderAdvancedLayoutTests.swift -o "$temp/reader-layout-tests"
"$temp/reader-layout-tests"
swiftc Hehe/ReaderResourcePolicy.swift Tests/ReaderResourcePolicyTests.swift -o "$temp/reader-resource-tests"
"$temp/reader-resource-tests"
swiftc Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift Hehe/ReaderStripGeometry.swift Hehe/ReaderAdvancedLayout.swift Hehe/ReaderResourcePolicy.swift Tests/ReaderIntegrationTests.swift -o "$temp/reader-integration-tests"
"$temp/reader-integration-tests"
swiftc Hehe/ReaderImageFetchPolicy.swift Tests/ReaderImageFetchTests.swift -o "$temp/reader-image-fetch-tests"
"$temp/reader-image-fetch-tests"
