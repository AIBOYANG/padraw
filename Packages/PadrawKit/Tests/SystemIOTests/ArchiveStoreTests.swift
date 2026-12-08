import Foundation
import SystemIO
import Testing

@Suite("ArchiveStore")
struct ArchiveStoreTests {
    @Test("Creates missing intermediate directories and preserves exact PNG bytes")
    func createsNestedDirectoryAndSavesExactBytes() throws {
        let baseTemp = makeUniqueTempDirectory()
        defer { try? FileManager.default.removeItem(at: baseTemp) }

        let targetFolder = baseTemp
            .appendingPathComponent("Nested", isDirectory: true)
            .appendingPathComponent("PadrawArchive", isDirectory: true)
        #expect(FileManager.default.fileExists(atPath: targetFolder.path) == false)

        let store = ArchiveStore(timeZone: TimeZone(secondsFromGMT: 0)!)
        let payload = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x42])
        let timestamp = try makeUTCDate(year: 2026, month: 4, day: 5, hour: 9, minute: 8, second: 7)

        let savedURL = try store.savePNG(payload, to: targetFolder, timestamp: timestamp)

        #expect(FileManager.default.fileExists(atPath: targetFolder.path) == true)
        #expect(savedURL.deletingLastPathComponent().standardizedFileURL == targetFolder.standardizedFileURL)
        #expect(savedURL.lastPathComponent == "Padraw-20260405-090807.png")
        #expect(try Data(contentsOf: savedURL) == payload)
    }

    @Test("Disambiguates same-second collisions with sequential numeric suffixes without overwriting")
    func disambiguatesSameSecondCollisions() throws {
        let folder = makeUniqueTempDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = ArchiveStore(timeZone: TimeZone(secondsFromGMT: 0)!)
        let timestamp = try makeUTCDate(year: 2026, month: 11, day: 20, hour: 18, minute: 30, second: 45)

        let firstPayload = Data("first-png".utf8)
        let secondPayload = Data("second-png".utf8)
        let thirdPayload = Data("third-png".utf8)

        let firstURL = try store.savePNG(firstPayload, to: folder, timestamp: timestamp)
        let secondURL = try store.savePNG(secondPayload, to: folder, timestamp: timestamp)
        let thirdURL = try store.savePNG(thirdPayload, to: folder, timestamp: timestamp)

        #expect(firstURL.lastPathComponent == "Padraw-20261120-183045.png")
        #expect(secondURL.lastPathComponent == "Padraw-20261120-183045-2.png")
        #expect(thirdURL.lastPathComponent == "Padraw-20261120-183045-3.png")

        #expect(try Data(contentsOf: firstURL) == firstPayload)
        #expect(try Data(contentsOf: secondURL) == secondPayload)
        #expect(try Data(contentsOf: thirdURL) == thirdPayload)
    }

    @Test("Default initializer formats timestamped Padraw PNG filenames")
    func defaultInitializerProducesExpectedFilenamePattern() throws {
        let folder = makeUniqueTempDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = ArchiveStore()
        let savedURL = try store.savePNG(Data("png-bytes".utf8), to: folder)

        let filename = savedURL.lastPathComponent
        #expect(filename.range(of: #"^Padraw-\d{8}-\d{6}\.png$"#, options: .regularExpression) != nil)
    }
}

private func makeUniqueTempDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("PadrawArchiveTests-\(UUID().uuidString)", isDirectory: true)
}

private func makeUTCDate(
    year: Int,
    month: Int,
    day: Int,
    hour: Int,
    minute: Int,
    second: Int
) throws -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let components = DateComponents(
        year: year,
        month: month,
        day: day,
        hour: hour,
        minute: minute,
        second: second
    )
    return try #require(calendar.date(from: components))
}
