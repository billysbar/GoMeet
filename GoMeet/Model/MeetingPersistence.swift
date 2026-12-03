import Foundation

/// Reads and writes today's meetings as a JSON file.
struct MeetingPersistence: Sendable {
    enum LoadResult: Equatable {
        /// File read and decoded.
        case loaded([Meeting])
        /// No file yet (first launch). Start empty; saving stays enabled.
        case missing
        /// File existed but could not be decoded. It was moved aside to the
        /// given URL; start empty with saving enabled.
        case quarantined(URL)
        /// File exists but could not be read (e.g. permissions), or a corrupt
        /// file could not be moved aside. Start empty with saving DISABLED so
        /// the unreadable data is never overwritten.
        case unreadable(String)
    }

    let fileURL: URL

    /// Debug builds (e.g. run from Xcode) use their own file, so a dev build
    /// running alongside the installed app can't overwrite its data.
    static var defaultFileName: String {
        #if DEBUG
        "meetings-debug.json"
        #else
        "meetings.json"
        #endif
    }

    static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "GoMeet", directoryHint: .isDirectory)
            .appending(path: defaultFileName, directoryHint: .notDirectory)
    }

    func load(now: Date = Date()) -> LoadResult {
        removeOldQuarantined(now: now)
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .missing
        } catch {
            return .unreadable(error.localizedDescription)
        }

        do {
            return .loaded(try Self.decoder.decode([Meeting].self, from: data))
        } catch {
            let stamp = Int(now.timeIntervalSince1970)
            let destination = fileURL.deletingLastPathComponent()
                .appending(path: "\(Self.quarantinePrefix(for: fileURL))\(stamp).json", directoryHint: .notDirectory)
            do {
                try FileManager.default.moveItem(at: fileURL, to: destination)
                return .quarantined(destination)
            } catch {
                return .unreadable("Saved meetings are corrupt and could not be moved aside: \(error.localizedDescription)")
            }
        }
    }

    /// Quarantined files hold meeting titles, so they're only kept this long.
    static let quarantineRetention: TimeInterval = 30 * 24 * 3600

    /// `meetings.corrupt-` for `meetings.json`, `meetings-debug.corrupt-` for
    /// the Debug file, so the two builds never touch each other's.
    private static func quarantinePrefix(for fileURL: URL) -> String {
        "\(fileURL.deletingPathExtension().lastPathComponent).corrupt-"
    }

    /// Deletes this file's quarantined copies older than `quarantineRetention`.
    func removeOldQuarantined(now: Date = Date()) {
        let directory = fileURL.deletingLastPathComponent()
        let prefix = Self.quarantinePrefix(for: fileURL)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(".json") {
            let stamp = name.dropFirst(prefix.count).dropLast(".json".count)
            guard let seconds = TimeInterval(stamp),
                  now.timeIntervalSince1970 - seconds > Self.quarantineRetention else { continue }
            try? FileManager.default.removeItem(at: directory.appending(path: name, directoryHint: .notDirectory))
        }
    }

    func save(_ meetings: [Meeting]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try Self.encoder.encode(meetings)
        try data.write(to: fileURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
