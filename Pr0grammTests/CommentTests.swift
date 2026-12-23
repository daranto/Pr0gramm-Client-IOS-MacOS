import Foundation
import Testing
@testable import Pr0gramm

private func comment(
    _ id: Int, parent: Int? = nil, _ content: String = "", by name: String = "anna", created: Int = 0, up: Int = 0
) -> ItemComment {
    ItemComment(id: id, parent: parent, content: content, created: created, up: up, down: 0, confidence: nil, name: name, mark: nil)
}

@Suite("Kommentarbaum")
struct CommentTreeTests {
    /// 1 ─ 2 ─ 3
    ///   └ 4
    /// 5
    private let comments = [
        comment(5, created: 50, up: 9),
        comment(3, parent: 2, created: 30),
        comment(4, parent: 1, created: 40, up: 7),
        comment(1, created: 10),
        comment(2, parent: 1, created: 20)
    ]

    private func flat(_ order: CommentSortOrder = .date, maxDepth: Int = 10) -> [FlatCommentDisplayItem] {
        CommentHierarchyProcessor.prepareFlatDisplayComments(from: comments, sortedBy: order, maxDepth: maxDepth)
    }

    @Test func repliesFollowTheirParent() {
        #expect(flat().map(\.id) == [1, 2, 3, 4, 5])
        #expect(flat().map(\.level) == [0, 1, 2, 1, 0])
        #expect(flat().map(\.hasChildren) == [true, true, false, false, false])
    }

    @Test func scoreSortsWithinEachLevel() {
        #expect(flat(.score).map(\.id) == [5, 1, 4, 2, 3])
    }

    @Test func maxDepthCutsDeepReplies() {
        #expect(flat(maxDepth: 1).map(\.id) == [1, 2, 4, 5])
    }

    @Test func collapsingHidesAllDescendantsOnly() {
        func visible(_ collapsed: Set<Int>) -> [Int] {
            CommentHierarchyProcessor.calculateVisibleComments(from: flat(), collapsedIDs: collapsed).map(\.id)
        }
        #expect(visible([]) == [1, 2, 3, 4, 5])
        #expect(visible([2]) == [1, 2, 4, 5])
        #expect(visible([1]) == [1, 5])
        #expect(visible([1, 2]) == [1, 5])
    }
}

@MainActor
@Suite("Kommentare durchsuchen und springen")
struct CommentNavigatorTests {
    private func navigator() -> CommentNavigator {
        let navigator = CommentNavigator()
        navigator.setComments(CommentHierarchyProcessor.prepareFlatDisplayComments(
            from: [
                comment(1, "Schöne Katze", created: 1),
                comment(2, parent: 1, "Das ist ein Hund", by: "Katzenfreund", created: 2),
                comment(3, "Nichts", created: 3),
                comment(4, "KATZE!", created: 4)
            ],
            sortedBy: .date, maxDepth: 5
        ))
        navigator.isSearching = true
        return navigator
    }

    @Test func searchIgnoresCaseAndAccentsAndFindsAuthors() {
        let navigator = navigator()
        navigator.query = "katze"
        #expect(navigator.matches == [1, 2, 4])
        navigator.query = "schone"
        #expect(navigator.matches == [1])
        navigator.query = "   "
        #expect(navigator.matches.isEmpty)
        #expect(navigator.currentMatchID == nil)
    }

    @Test func matchesWrapAround() {
        let navigator = navigator()
        navigator.query = "katze"
        #expect(navigator.currentMatchNumber == 1)
        navigator.selectPreviousMatch()
        #expect(navigator.currentMatchID == 4)
        navigator.selectNextMatch()
        #expect(navigator.currentMatchID == 1)
    }

    @Test func currentMatchSurvivesNewComments() {
        let navigator = navigator()
        navigator.query = "katze"
        navigator.selectNextMatch()
        navigator.setComments(navigator.comments.filter { $0.id != 1 })
        #expect(navigator.currentMatchID == 2)
        #expect(navigator.currentMatchNumber == 1)
    }

    @Test func closingTheSearchClearsIt() {
        let navigator = navigator()
        navigator.query = "katze"
        navigator.isSearching = false
        #expect(navigator.matches.isEmpty)
        #expect(navigator.currentMatchID == nil)
    }

    @Test func jumpsOnlyToMainComments() {
        let navigator = navigator()
        #expect(navigator.nextTopLevelID == 1)
        navigator.topLevelComment(1, hasReachedTop: true)
        #expect(navigator.nextTopLevelID == 3)
        navigator.topLevelComment(4, hasReachedTop: true)
        #expect(navigator.nextTopLevelID == nil)
        // Scrolling back up.
        navigator.topLevelComment(4, hasReachedTop: false)
        #expect(navigator.nextTopLevelID == 4)
        navigator.topLevelComment(1, hasReachedTop: false)
        #expect(navigator.nextTopLevelID == 1)
    }
}
