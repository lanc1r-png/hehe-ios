@main
struct TitleResumeTests {
    static func main() {
        precondition(TitleResumePolicy.target(previous: nil, finished: false, count: 0) == nil)
        precondition(TitleResumePolicy.target(previous: nil, finished: true, count: 8) == 0)
        precondition(TitleResumePolicy.target(previous: 3, finished: false, count: 8) == 3)
        precondition(TitleResumePolicy.target(previous: 3, finished: true, count: 8) == 4)
        precondition(TitleResumePolicy.target(previous: 7, finished: true, count: 8) == 7)
        precondition(TitleResumePolicy.target(previous: 8, finished: true, count: 8) == 0)
        print("Title resume action passed")
    }
}
