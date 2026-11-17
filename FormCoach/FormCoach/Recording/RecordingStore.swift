import FormCoachCore
import Foundation

nonisolated struct RecordedSet: Identifiable, Sendable {
    let summary: SetSummary
    let directory: URL
    let jsonURL: URL
    let videoURL: URL?
    let byteCount: Int64

    var id: String { summary.setId }
    var shareURLs: [URL] { [jsonURL] + (videoURL.map { [$0] } ?? []) }
}

/// Stores each set as `Documents/sets/<setId>/`, which the Files app can browse.
nonisolated struct RecordingStore: Sendable {
    /// Files carry the set ID because sharing sends them without their folder.
    static func jsonName(setId: String) -> String { "\(setId).json" }
    static func videoName(setId: String) -> String { "\(setId).mp4" }

    private var root: URL {
        URL.documentsDirectory.appending(path: "sets", directoryHint: .isDirectory)
    }

    func prepareDirectory(setId: String) throws -> URL {
        let directory = root.appending(path: setId, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func save(_ record: SetRecord, in directory: URL) throws {
        let url = directory.appending(path: Self.jsonName(setId: record.setId))
        try record.encoded().write(to: url, options: .atomic)
    }

    func loadAll() -> [RecordedSet] {
        let fileManager = FileManager.default
        let directories = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return directories
            .compactMap(load)
            .sorted { $0.summary.startedAt > $1.summary.startedAt }
    }

    func delete(_ set: RecordedSet) throws {
        try FileManager.default.removeItem(at: set.directory)
    }

    /// Removes a set folder that ended up with nothing in it, which the recordings list would never show.
    func discardIfEmpty(_ directory: URL) {
        let fileManager = FileManager.default
        if (try? fileManager.contentsOfDirectory(atPath: directory.path))?.isEmpty == true {
            try? fileManager.removeItem(at: directory)
        }
    }

    private func load(directory: URL) -> RecordedSet? {
        let setId = directory.lastPathComponent
        let jsonURL = directory.appending(path: Self.jsonName(setId: setId))
        guard let data = try? Data(contentsOf: jsonURL),
              let summary = try? SetSummary.decode(from: data)
        else { return nil }

        let candidate = directory.appending(path: Self.videoName(setId: setId))
        // A video that failed partway leaves a broken file behind, which the record marks as no video.
        let videoURL = summary.hasVideo && FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
        return RecordedSet(
            summary: summary,
            directory: directory,
            jsonURL: jsonURL,
            videoURL: videoURL,
            byteCount: Int64(data.count) + (videoURL.map(Self.fileSize) ?? 0)
        )
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        return Int64(size ?? 0)
    }
}
