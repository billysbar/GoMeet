import Foundation
import Testing

struct MeetingPersistenceTests {
    let directory: URL
    let persistence: MeetingPersistence

    init() {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "GoMeetTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        // Deliberately not created: save() must create it.
        persistence = MeetingPersistence(fileURL: directory.appending(path: "meetings.json"))
    }

    @Test func missingFileLoadsAsMissing() {
        #expect(persistence.load() == .missing)
    }

    @Test func roundTrip() throws {
        let meetings = [
            Meeting(title: "one", start: Date(timeIntervalSince1970: 1_700_000_000)),
            Meeting(title: "two", start: Date(timeIntervalSince1970: 1_700_003_600)),
        ]
        try persistence.save(meetings)
        #expect(persistence.load() == .loaded(meetings))
    }

    @Test func corruptFileIsQuarantined() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: persistence.fileURL)

        let result = persistence.load(now: Date(timeIntervalSince1970: 42))
        let expected = directory.appending(path: "meetings.corrupt-42.json")
        #expect(result == .quarantined(expected))
        #expect(!FileManager.default.fileExists(atPath: persistence.fileURL.path))
        #expect(try Data(contentsOf: expected) == Data("{ not json".utf8))
    }

    @Test func unreadableFileReportsUnreadable() throws {
        try persistence.save([Meeting(title: "keep me", start: Date())])
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: persistence.fileURL.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: persistence.fileURL.path)
        }
        guard case .unreadable = persistence.load() else {
            Issue.record("expected .unreadable")
            return
        }
    }
}
