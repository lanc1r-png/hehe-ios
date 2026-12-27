// The sheet owns its source identity independently of the reader's live scroll position.
struct ReaderCommentContext: Identifiable, Equatable {
    let chapterID: Int
    let pageNumbers: [Int]
    let initialPage: Int
    var id: Int { chapterID }

    init?(chapterID: Int, pageNumbers: [Int], initialPage: Int) {
        guard pageNumbers.contains(initialPage) else { return nil }
        var seen = Set<Int>()
        self.chapterID = chapterID
        self.pageNumbers = pageNumbers.filter { seen.insert($0).inserted }
        self.initialPage = initialPage
    }
}

struct ReaderCommentSelection: Equatable {
    let context: ReaderCommentContext
    private(set) var page: Int
    private(set) var wholeChapter = false

    init(context: ReaderCommentContext) {
        self.context = context
        page = context.initialPage
    }

    var postPage: Int? { wholeChapter ? nil : page }
    private var pageIndex: Int { context.pageNumbers.firstIndex(of: page) ?? 0 }
    var canGoPrevious: Bool { !wholeChapter && pageIndex > 0 }
    var canGoNext: Bool { !wholeChapter && pageIndex + 1 < context.pageNumbers.count }

    // Current first, then adjacent original source numbers in reading order.
    var prefetchPages: [Int] {
        let i = pageIndex
        let numbers = context.pageNumbers
        return [page] + (numbers.indices.contains(i + 1) ? [numbers[i + 1]] : [])
                      + (i > 0 ? [numbers[i - 1]] : [])
    }

    /// Refresh both the selected page and the reader's original counter after sending.
    var refreshPages: [Int] {
        page == context.initialPage ? [page] : [page, context.initialPage]
    }

    mutating func setWholeChapter(_ value: Bool) { wholeChapter = value }

    mutating func move(by offset: Int) {
        guard (offset == -1 && canGoPrevious) || (offset == 1 && canGoNext) else { return }
        page = context.pageNumbers[pageIndex + offset]
    }
}

/// Invalidates in-flight results and their loading flags when a cache is reset.
struct ReaderCommentGeneration {
    private(set) var ticket: UInt64 = 0

    mutating func advance() { ticket &+= 1 }
    func matches(_ candidate: UInt64) -> Bool { ticket == candidate }
}

enum ReaderCommentBatch {
    // When the preview is cancelled, the sheet takes over the same batch.
    // Success, error or a generation change must not issue another request.
    static func canTakeOver(requested: Int, next: Int?, loaded: Bool, failed: Bool) -> Bool {
        guard !failed else { return false }
        if requested == 1 { return !loaded }
        return next == requested
    }

    static func next(page: Int, added: Int, hasNext: Bool?) -> Int? {
        guard added > 0, hasNext != false else { return nil }
        return page + 1
    }
}
