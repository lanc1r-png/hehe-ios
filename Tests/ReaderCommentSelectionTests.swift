@main
struct ReaderCommentSelectionTests {
    static func main() {
        precondition(ReaderCommentBatch.canTakeOver(requested: 1, next: nil, loaded: false, failed: false))
        precondition(!ReaderCommentBatch.canTakeOver(requested: 1, next: nil, loaded: true, failed: false))
        precondition(!ReaderCommentBatch.canTakeOver(requested: 1, next: nil, loaded: false, failed: true))
        precondition(ReaderCommentBatch.canTakeOver(requested: 3, next: 3, loaded: true, failed: false))
        precondition(!ReaderCommentBatch.canTakeOver(requested: 3, next: 4, loaded: true, failed: false))
        precondition(ReaderCommentBatch.next(page: 1, added: 2, hasNext: true) == 2)
        precondition(ReaderCommentBatch.next(page: 2, added: 1, hasNext: nil) == 3)
        precondition(ReaderCommentBatch.next(page: 3, added: 0, hasNext: true) == nil)
        precondition(ReaderCommentBatch.next(page: 4, added: 5, hasNext: false) == nil)
        precondition(ReaderCommentContext(chapterID: 1, pageNumbers: [], initialPage: 1) == nil)
        precondition(ReaderCommentContext(chapterID: 1, pageNumbers: [2, 8], initialPage: 3) == nil)
        var livePages = [2, 8, 8, 4, 17]
        let frozen = ReaderCommentContext(chapterID: 41, pageNumbers: livePages, initialPage: 8)!
        livePages = [1, 2, 3]
        let next = ReaderCommentContext(chapterID: 42, pageNumbers: livePages, initialPage: 2)!
        precondition(frozen.id != next.id)
        precondition(frozen.pageNumbers == [2, 8, 4, 17])
        var selection = ReaderCommentSelection(context: frozen)
        precondition(selection.postPage == 8 && selection.prefetchPages == [8, 4, 2])
        selection.setWholeChapter(true)
        precondition(selection.postPage == nil && !selection.canGoPrevious && !selection.canGoNext)
        selection.move(by: 1)
        selection.setWholeChapter(false)
        precondition(selection.postPage == 8 && selection.context.chapterID == 41)
        selection.move(by: -1)
        precondition(selection.postPage == 2 && !selection.canGoPrevious && selection.prefetchPages == [2, 8])
        selection.move(by: -1)
        selection.move(by: Int.max)
        precondition(selection.postPage == 2)
        for expected in [8, 4, 17] {
            selection.move(by: 1)
            precondition(selection.postPage == expected)
        }
        selection.move(by: 1)
        precondition(selection.postPage == 17 && !selection.canGoNext && selection.prefetchPages == [17, 4])
        let single = ReaderCommentSelection(context: ReaderCommentContext(chapterID: 43, pageNumbers: [0], initialPage: 0)!)
        precondition(single.postPage == 0 && !single.canGoPrevious && !single.canGoNext && single.prefetchPages == [0])
        print("ReaderCommentSelectionTests passed")
    }
}
