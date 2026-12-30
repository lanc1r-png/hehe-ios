#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift \
    Tests/ReaderPositionTests.swift -o "$temp/reader-tests"
"$temp/reader-tests"
swiftc Hehe/ReaderWorkPool.swift Tests/ReaderWorkPoolTests.swift -o "$temp/reader-work-tests"
"$temp/reader-work-tests"
swiftc Hehe/ReaderPagerState.swift Tests/ReaderPagerStateTests.swift -o "$temp/reader-pager-tests"
"$temp/reader-pager-tests"
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/ReaderStripGeometry.swift Tests/ReaderStripGeometryTests.swift -o "$temp/reader-strip-tests"
"$temp/reader-strip-tests"
swiftc Hehe/ReaderGesturePolicy.swift Tests/ReaderGesturePolicyTests.swift -o "$temp/reader-gesture-tests"
"$temp/reader-gesture-tests"
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift Hehe/ReaderStripGeometry.swift Hehe/ReaderAdvancedLayout.swift Tests/ReaderAdvancedLayoutTests.swift -o "$temp/reader-layout-tests"
"$temp/reader-layout-tests"
swiftc Hehe/ReaderResourcePolicy.swift Tests/ReaderResourcePolicyTests.swift -o "$temp/reader-resource-tests"
"$temp/reader-resource-tests"
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift Hehe/ReaderStripGeometry.swift Hehe/ReaderAdvancedLayout.swift Hehe/ReaderResourcePolicy.swift Tests/ReaderIntegrationTests.swift -o "$temp/reader-integration-tests"
"$temp/reader-integration-tests"
swiftc Hehe/ReaderImageFetchPolicy.swift Tests/ReaderImageFetchTests.swift -o "$temp/reader-image-fetch-tests"
"$temp/reader-image-fetch-tests"
swiftc Hehe/ReaderBookGeometry.swift Tests/ReaderBookGeometryTests.swift -o "$temp/reader-book-geometry-tests"
"$temp/reader-book-geometry-tests"
swiftc Hehe/ReaderCommentSelection.swift Tests/ReaderCommentSelectionTests.swift -o "$temp/reader-comment-tests"
"$temp/reader-comment-tests"
swiftc CorePackage/Sources/YumeCore/DesignTokens.swift Hehe/ReaderChromePolicy.swift Tests/ReaderChromePolicyTests.swift -o "$temp/reader-chrome-tests"
"$temp/reader-chrome-tests"
swiftc Hehe/MangaReaderPreferences.swift Hehe/ReaderSettingsPresentation.swift Tests/ReaderSettingsPresentationTests.swift -o "$temp/reader-settings-tests"
"$temp/reader-settings-tests"
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/MangaReaderPreferences.swift Hehe/ReaderStripGeometry.swift \
    Hehe/ReaderAdvancedLayout.swift Hehe/ReaderPagerState.swift Hehe/ReaderResourcePolicy.swift \
    Hehe/ReaderImageFetchPolicy.swift Hehe/ReaderBookGeometry.swift Hehe/ReaderCommentSelection.swift \
    CorePackage/Sources/YumeCore/DesignTokens.swift Hehe/ReaderChromePolicy.swift Hehe/ReaderSettingsPresentation.swift Tests/ReaderEngine21IntegrationTests.swift -o "$temp/reader-21-integration-tests"
"$temp/reader-21-integration-tests"
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/AnimePlaybackPolicy.swift Tests/AnimePlaybackPolicyTests.swift -o "$temp/anime-playback-tests"
"$temp/anime-playback-tests"
swiftc Hehe/TitleMetadata.swift Tests/TitleMetadataTests.swift -o "$temp/title-metadata-tests"
"$temp/title-metadata-tests"

 swiftc Hehe/CatalogFilterPolicy.swift Tests/CatalogFilterPolicyTests.swift -o "$temp/catalog-filter-tests"
"$temp/catalog-filter-tests"

swiftc Hehe/MangaOriginalImage.swift Tests/MangaOriginalImageTests.swift -o "$temp/manga-original-export-tests"
"$temp/manga-original-export-tests"

swiftc Hehe/OfflineChapterPolicy.swift Tests/OfflineChapterPolicyTests.swift -o "$temp/offline-chapter-tests"
"$temp/offline-chapter-tests"

swiftc CorePackage/Sources/YumeCore/OfflineWorkPolicy.swift Hehe/DownloadQueuePolicy.swift Tests/DownloadQueuePolicyTests.swift -o "$temp/download-queue-tests"
"$temp/download-queue-tests"

swiftc Hehe/LibraryCollectionPolicy.swift Tests/LibraryCollectionPolicyTests.swift -o "$temp/library-tests"
"$temp/library-tests"

swiftc Hehe/TitleMetadata.swift Hehe/ReleaseCalendarPolicy.swift Tests/ReleaseCalendarPolicyTests.swift -o "$temp/calendar-tests"
"$temp/calendar-tests"

swiftc CorePackage/Sources/YumeCore/DiscoveryPolicy.swift Tests/DiscoveryPolicyTests.swift -o "$temp/discovery-tests"
"$temp/discovery-tests"

swiftc Shared/YumeWidgetData.swift Tests/YumeWidgetTests.swift -o "$temp/widget-tests"
"$temp/widget-tests"

swiftc Hehe/UniversalSearchPolicy.swift Tests/UniversalSearchTests.swift -o "$temp/universal-search-tests"
"$temp/universal-search-tests"

swiftc Hehe/ReaderMagnifierPolicy.swift Tests/ReaderMagnifierPolicyTests.swift -o "$temp/magnifier-tests"
"$temp/magnifier-tests"

swiftc Hehe/MangaReaderPreferences.swift Hehe/ReaderVisionPolicy.swift Tests/ReaderVisionPolicyTests.swift -o "$temp/vision-tests"
"$temp/vision-tests"

swiftc CorePackage/Sources/YumeCore/SmartNetworkPolicy.swift Hehe/SmartNetworkEngine.swift Tests/SmartNetworkEngineTests.swift -o "$temp/smart-network-tests"
"$temp/smart-network-tests"

swiftc Hehe/DataSafetyPolicy.swift Tests/DataSafetyPolicyTests.swift -o "$temp/data-safety-tests"
"$temp/data-safety-tests"

swiftc Hehe/SessionContextPolicy.swift Tests/SessionContextPolicyTests.swift -o "$temp/session-context-tests"
"$temp/session-context-tests"

swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/NovelAnchorPolicy.swift Tests/NovelAnchorPolicyTests.swift -o "$temp/novel-anchor-tests"
"$temp/novel-anchor-tests"

swiftc Hehe/ReaderWorkPool.swift Tests/ReaderThumbnailPolicyTests.swift -o "$temp/reader-thumbnail-tests"
"$temp/reader-thumbnail-tests"

swiftc Hehe/SessionContextPolicy.swift Hehe/ProfileScope.swift Tests/ProfileScopeTests.swift -o "$temp/profile-scope-tests"
"$temp/profile-scope-tests"

swiftc Hehe/CoverRequestPolicy.swift Tests/CoverRequestTests.swift -o "$temp/cover-request-tests"
"$temp/cover-request-tests"

swiftc Hehe/StorageIO.swift Tests/StorageIOTests.swift -o "$temp/storage-io-tests"
"$temp/storage-io-tests"

swiftc Hehe/ScreenProjections.swift Tests/ScreenProjectionTests.swift -o "$temp/screen-projection-tests"
"$temp/screen-projection-tests"

swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift CorePackage/Sources/YumeCore/WatchProgress.swift Hehe/AnimePlaybackPolicy.swift Hehe/WatchProgressStore.swift Tests/WatchProgressTests.swift -o "$temp/watch-progress-tests"
"$temp/watch-progress-tests"

swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/ReadPosStore.swift Hehe/SessionContextPolicy.swift Tests/ReleaseContinuityTests.swift -o "$temp/release-continuity"
"$temp/release-continuity"

swiftc CorePackage/Sources/YumeCore/DesignTokens.swift Hehe/DesignPolicy.swift Tests/DesignPolicyTests.swift -o "$temp/design-policy"
"$temp/design-policy"
swiftc Hehe/HomeFeedPolicy.swift Tests/HomeFeedTests.swift -o "$temp/home-tests"
"$temp/home-tests"
swiftc CorePackage/Sources/YumeCore/MediaContinuityPolicy.swift Hehe/ReadingPosition.swift Hehe/LibraryPosition.swift Tests/LibraryPositionTests.swift -o "$temp/library-position"
"$temp/library-position"
swiftc Hehe/TitleResumePolicy.swift Tests/TitleResumeTests.swift -o "$temp/title-resume"
"$temp/title-resume"
swiftc Hehe/VisitLog.swift Tests/VisitLogTests.swift -o "$temp/visits"
"$temp/visits"
swiftc Hehe/MonthDays.swift Tests/MonthDaysTests.swift -o "$temp/month-days"
"$temp/month-days"
swiftc Hehe/PrivacyRules.swift Tests/PrivacyTests.swift -o "$temp/privacy"
"$temp/privacy"
swiftc Hehe/PrivacyRules.swift Hehe/SettingsLayout.swift Tests/SettingsLayoutTests.swift -o "$temp/settings-layout"
"$temp/settings-layout"
swiftc Hehe/LibraryUpdatePolicy.swift Tests/LibraryUpdatePolicyTests.swift -o "$temp/library-updates"
"$temp/library-updates"

# Shared Foundation-only package
swift test --package-path .

# Read-only Nino Telegram Connect adapter contract
(cd Tools/YumeConnect && python3 -m unittest -v)

swiftc Hehe/LocalVolume.swift Hehe/LocalBookText.swift Hehe/LocalTextLayout.swift Hehe/LocalPDFCropPolicy.swift Hehe/LocalPDFReflowPolicy.swift Hehe/LocalSearchRanges.swift Tests/LocalVolumeTests.swift -o "$temp/local-volume"
"$temp/local-volume"
python3 Tests/test-local-library.py
