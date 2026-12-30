"""Integration contracts between the local store, UI, app routes and XcodeGen."""
from pathlib import Path
import re
root = Path(__file__).resolve().parents[1]
def read(file):
    return (root / file).read_text(encoding="utf-8")

project = read("project.yml")
app, ext = project.split("\n  DownloadActivityExtension:\n")
assert app.count("CFBundleDocumentTypes:") == 1
assert app.index("yume-widget") < app.index("yume-connect")
for package in ["SwiftSoup", "libmobi-swift", "libarchive-for-swift", "djvu-swift"]:
    assert "- package: " + package in app and package not in ext
    assert re.search(r"\n  " + re.escape(package) + r":\n    url: https://github.com/\S+\n    revision: [a-f0-9]{40}\n", app)
model = read("Hehe/LocalVolume.swift")
decoder = read("Hehe/LocalDecoder.swift")
for suffix in re.findall(r'"([a-z0-9]+)"', model.split("static let formats =")[1].splitlines()[0]):
    assert '"' + suffix + '"' in decoder, suffix
shelf = read("Hehe/LocalShelf.swift")
assert '.contextMenu { actions(book) }' in shelf and 'Menu { actions(book) }' in shelf
assert ".photosPicker(" in shelf and "replaceCover(nil" in shelf
assert "LocalShelf()" in read("Hehe/SavedDownloadsView.swift")
assert "LocalBooks.shared.add([url])" in read("Hehe/App.swift")
assert "LocalBooks.shared.load()" in read("Hehe/OfflineLibraryShortcut.swift")
assert "LocalBooks" not in read("Hehe/EcosystemSync.swift")
archive = read("Hehe/LocalArchive.swift")
assert "LocalFiles.safePath" in archive and "archive_read_extract(" not in archive
assert "appendingPathComponent(key)" not in archive
for path in (root / "Hehe").glob("Local*.swift"):
    for api in ("URLSession.", "WKWebView(", "EcosystemSync.shared", "ConnectPublisher.shared"):
        assert api not in path.read_text(), (path,api)
reader = read("Hehe/LocalReader.swift")
assert "NovelReaderView(localBook: book)" in reader
assert "LocalPDFReader(book: book)" in reader
native = read("Hehe/LocalPDFReader.swift")
assert "view.document = doc" in native and "PDFView" in native
assert "setBounds(target, for: .cropBox)" in native
assert ".write(to:" not in native and ".write(toFile:" not in native
assert "LocalTextLayout.filename" in read("Hehe/LocalDocument.swift")
assert 'stage.appendingPathComponent("source." + format)' in read("Hehe/LocalDocument.swift")
assert "LocalNovelContent.blocks" in read("Hehe/App.swift")
assert "book.textLayoutVersion == 2" in read("Hehe/LocalNovelContent.swift")
assert "LocalPDFReflow.blocks" in read("Hehe/App.swift")
assert "VNRecognizeTextRequest" in read("Hehe/LocalPDFReflow.swift")
assert "pdf-reflow-v1" in read("Hehe/LocalPDFReflow.swift")
assert "LocalPDFSplitReader(book: book)" in native
assert "LocalPDFReflowPolicy.slices" in read("Hehe/LocalPDFSplitReader.swift")
assert "LocalBookSearchSheet(book: book)" in read("Hehe/App.swift")
assert "LocalMarksSheet(book: book" in read("Hehe/App.swift")
assert "importLegacy(migrated)" in read("Hehe/LocalMarksSheet.swift")
assert "migratedLegacyMarks" in read("Hehe/LocalVolume.swift")
assert "LocalSearchRanges.find" in read("Hehe/LocalNovelIndex.swift")
print("Local Library integration checks passed")
