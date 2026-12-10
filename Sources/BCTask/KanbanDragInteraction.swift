import Foundation
import BCTaskCore

/// Only a card's handle creates this gesture. Its location and the column
/// frames share the scroll view's coordinates, even after a scroll or resize.
struct KanbanDrag: Equatable {
    static let coordinateSpace = "BCTask Kanban"
    let taskID: UUID
    let location: CGPoint

    func destination(in columns: [TaskStatus: CGRect], viewport: CGRect, tasks: [TaskItem]) -> TaskStatus? {
        guard viewport.contains(location),
              let task = tasks.first(where: { $0.id == taskID && !$0.isArchived }),
              let target = columns.first(where: { $0.value.contains(location) })?.key,
              TaskStore.allowedTransitions[task.status]?.contains(target) == true
        else { return nil }
        return target
    }
}
