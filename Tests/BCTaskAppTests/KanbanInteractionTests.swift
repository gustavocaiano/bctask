import Testing
import Foundation
import BCTaskCore
@testable import BCTask

@Suite("Kanban status-only drag decisions")
struct KanbanInteractionTests {
    private let task = TaskItem(title: "Review", createdAt: .distantPast, updatedAt: .distantPast)
    private let viewport = CGRect(x: 0, y: 0, width: 320, height: 240)
    private let columns: [TaskStatus: CGRect] = [
        .todo: CGRect(x: 0, y: 0, width: 100, height: 600),
        .doing: CGRect(x: 110, y: 0, width: 100, height: 600),
        .done: CGRect(x: 220, y: 0, width: 100, height: 600)
    ]

    private func destination(x: CGFloat, y: CGFloat = 100) -> TaskStatus? {
        KanbanDrag(taskID: task.id, location: CGPoint(x: x, y: y))
            .destination(in: columns, viewport: viewport, tasks: [task])
    }

    @Test func crossColumnDropResolvesTheVisibleLane() {
        #expect(destination(x: 140) == .doing)
        #expect(destination(x: 250) == .done)
    }

    @Test func sameColumnDropIsANoOp() {
        #expect(destination(x: 70) == nil)
    }

    @Test func gutterIsNotADropTarget() {
        #expect(destination(x: 105) == nil)
    }

    @Test func offscreenColumnContentRejectsDrops() {
        #expect(destination(x: 140, y: 300) == nil)
    }

    @Test func aTaskRemovedDuringTheDragCannotMove() {
        let drag = KanbanDrag(taskID: task.id, location: CGPoint(x: 140, y: 100))
        #expect(drag.destination(in: columns, viewport: viewport, tasks: []) == nil)
        var archived = task
        archived.archivedAt = .now
        #expect(drag.destination(in: columns, viewport: viewport, tasks: [archived]) == nil)
    }
}
