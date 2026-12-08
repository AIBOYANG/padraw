import Foundation

public nonisolated struct ArchiveStore: Sendable {
    private let timeZone: TimeZone

    public init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
    }

    public func savePNG(_ png: Data, to folder: URL, timestamp: Date = .now) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let baseName = formattedBaseName(for: timestamp)
        let destinationURL = nextAvailableURL(in: folder, baseName: baseName, fileManager: fileManager)
        try png.write(to: destinationURL, options: .atomic)
        return destinationURL
    }

    private func formattedBaseName(for timestamp: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: timestamp)
        let year = parts.year ?? 1970
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let second = parts.second ?? 0
        return String(
            format: "Padraw-%04d%02d%02d-%02d%02d%02d",
            year, month, day, hour, minute, second
        )
    }

    private func nextAvailableURL(
        in folder: URL,
        baseName: String,
        fileManager: FileManager
    ) -> URL {
        let initialURL = folder.appendingPathComponent("\(baseName).png", isDirectory: false)
        if !fileManager.fileExists(atPath: initialURL.path) {
            return initialURL
        }

        var suffix = 2
        while true {
            let candidate = folder.appendingPathComponent("\(baseName)-\(suffix).png", isDirectory: false)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            suffix += 1
        }
    }
}
