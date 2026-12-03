import Foundation
import Testing

final class MeetingPersistenceTests {
    let directory: URL
    let persistence: MeetingPersistence

    init() {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "GoMeetTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        // Deliberately not created: save() must create it.
        persistence = MeetingPersistence(fileURL: directory.appending(path: "meetings.json"))
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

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

    @Test func debugFileQuarantinesUnderItsOwnName() throws {
        let debug = MeetingPersistence(fileURL: directory.appending(path: "meetings-debug.json"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: debug.fileURL)
        #expect(debug.load(now: Date(timeIntervalSince1970: 42)) == .quarantined(directory.appending(path: "meetings-debug.corrupt-42.json")))
    }

    @Test func oldQuarantinedFilesAreDeletedOnLoad() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 100 * 24 * 3600)
        let old = directory.appending(path: "meetings.corrupt-\(Int(now.timeIntervalSince1970) - 31 * 24 * 3600).json")
        let recent = directory.appending(path: "meetings.corrupt-\(Int(now.timeIntervalSince1970) - 24 * 3600).json")
        let other = directory.appending(path: "meetings-debug.corrupt-1.json")  // another build's: untouched
        for url in [old, recent, other] { try Data("x".utf8).write(to: url) }

        _ = persistence.load(now: now)

        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: recent.path))
        #expect(FileManager.default.fileExists(atPath: other.path))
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
