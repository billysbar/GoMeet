import Foundation

struct Meeting: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    /// Full date and time. GoMeet only keeps meetings for the current day.
    var start: Date

    init(id: UUID = UUID(), title: String, start: Date) {
        self.id = id
        self.title = title
        self.start = start
    }
}
