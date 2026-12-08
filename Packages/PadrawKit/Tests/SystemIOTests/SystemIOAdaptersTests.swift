import CoreGraphics
import Foundation
import ImageIO
import os
import PadrawModels
import PadrawTestSupport
import SystemIO
import Testing
import UniformTypeIdentifiers

@Suite("SystemIO Adapters")
struct SystemIOAdaptersTests {
    @Test("SimulatedHotkeyAdapter tracks registration lifecycle and delivers press/release events")
    func simulatedHotkeyTracksRegistrationAndDeliversEvents() throws {
        let adapter = SimulatedHotkeyAdapter()
        let monitor: any HotkeyMonitor = adapter

        var received: [HotkeyPhase] = []
        monitor.onEvent = { phase in
            received.append(phase)
        }

        let initialCombo = KeyCombo.defaultHotkey
        try monitor.register(initialCombo)
        #expect(adapter.registeredCombo == initialCombo)

        let pressPoint = CGPoint(x: 320, y: 480)
        let releasePoint = CGPoint(x: 410, y: 520)
        adapter.simulatePress(at: pressPoint)
        adapter.simulateRelease(at: releasePoint)

        #expect(received == [
            .pressed(cursorScreenPoint: pressPoint),
            .released(cursorScreenPoint: releasePoint),
        ])

        let updatedCombo = KeyCombo(keyCode: 2, carbonModifiers: KeyCombo.commandModifier)
        try monitor.register(updatedCombo)
        #expect(adapter.registeredCombo == updatedCombo)

        monitor.unregister()
        #expect(adapter.registeredCombo == nil)
    }

    @Test("SimulatedHotkeyAdapter surfaces configured registration error without changing registered combo")
    func simulatedHotkeySurfacesRegistrationError() throws {
        struct StubError: Error, Equatable {}

        let adapter = SimulatedHotkeyAdapter()
        try adapter.register(.defaultHotkey)

        adapter.registrationError = StubError()
        let newCombo = KeyCombo(keyCode: 0, carbonModifiers: KeyCombo.controlModifier)

        #expect(throws: StubError.self) {
            try adapter.register(newCombo)
        }
        #expect(adapter.registeredCombo == .defaultHotkey)
    }

    @Test("SimulatedScreenCaptureAdapter records invocations and serves queued images, cancellations, and errors")
    func simulatedScreenCaptureServesQueuedResults() async throws {
        struct CaptureFailure: Error, Equatable {}

        let firstImage = try makeSolidCGImage(width: 40, height: 30)
        let fallbackImage = try makeSolidCGImage(width: 12, height: 12)

        let adapter = SimulatedScreenCaptureAdapter(nextImage: fallbackImage)
        let capturer: any RegionCapturer = adapter

        adapter.enqueue(image: firstImage)
        adapter.enqueue(image: nil)
        adapter.enqueue(error: CaptureFailure())

        let result1 = try await capturer.captureInteractiveRegion()
        #expect(result1?.width == 40)
        #expect(result1?.height == 30)
        #expect(adapter.invocationCount == 1)

        let result2 = try await capturer.captureInteractiveRegion()
        #expect(result2 == nil)
        #expect(adapter.invocationCount == 2)

        await #expect(throws: CaptureFailure.self) {
            _ = try await capturer.captureInteractiveRegion()
        }
        #expect(adapter.invocationCount == 3)

        let result4 = try await capturer.captureInteractiveRegion()
        #expect(result4?.width == 12)
        #expect(result4?.height == 12)
        #expect(adapter.invocationCount == 4)
    }

    @Test("SystemScreenCaptureAdapter returns nil when process exits cleanly without writing an image")
    func systemScreenCaptureReturnsNilOnCancel() async throws {
        let adapter = SystemScreenCaptureAdapter(
            executableURL: URL(fileURLWithPath: "/usr/bin/true")
        )
        let image = try await adapter.captureInteractiveRegion()
        #expect(image == nil)
    }

    @Test("SystemScreenCaptureAdapter throws captureFailed when process exits with non-zero status")
    func systemScreenCaptureThrowsOnProcessFailure() async {
        let adapter = SystemScreenCaptureAdapter(
            executableURL: URL(fileURLWithPath: "/usr/bin/false")
        )
        await #expect(throws: RegionCaptureError.captureFailed(exitCode: 1, stderr: "")) {
            _ = try await adapter.captureInteractiveRegion()
        }
    }

    @Test("SystemScreenCaptureAdapter decodes captured PNG and cleans up temp file")
    func systemScreenCaptureDecodesPNGAndCleansUpTempFile() async throws {
        let scratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PadrawCaptureTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratchDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratchDir) }

        let fixturePNGURL = scratchDir.appendingPathComponent("fixture.png")
        let recordedPathURL = scratchDir.appendingPathComponent("captured-path.txt")
        let scriptURL = scratchDir.appendingPathComponent("fake-screencapture.sh")

        let fixturePNG = try makeSolidPNGData(width: 22, height: 14)
        try fixturePNG.write(to: fixturePNGURL)

        let script = """
        #!/bin/sh
        if [ "$1" != "-i" ] || [ "$2" != "-x" ]; then
          echo "unexpected args: $@" >&2
          exit 2
        fi
        printf "%s" "$3" > "\(recordedPathURL.path)"
        cp "\(fixturePNGURL.path)" "$3"
        """
        try Data(script.utf8).write(to: scriptURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let adapter = SystemScreenCaptureAdapter(executableURL: scriptURL)
        let capturedImage = try await adapter.captureInteractiveRegion()

        let image = try #require(capturedImage)
        #expect(image.width == 22)
        #expect(image.height == 14)

        let tempPath = try String(contentsOf: recordedPathURL, encoding: .utf8)
        #expect(!tempPath.isEmpty)
        #expect(FileManager.default.fileExists(atPath: tempPath) == false)
    }

    @Test("SystemScreenCaptureAdapter terminates running process when capture Task is cancelled")
    func systemScreenCaptureTerminatesRunningProcessOnTaskCancellation() async throws {
        let scratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PadrawCaptureCancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratchDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratchDir) }

        let pidFileURL = scratchDir.appendingPathComponent("child.pid")
        let scriptURL = scratchDir.appendingPathComponent("blocking-capture.sh")
        let script = """
        #!/bin/sh
        echo $$ > "\(pidFileURL.path)"
        exec /bin/sleep 30
        """
        try Data(script.utf8).write(to: scriptURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let adapter = SystemScreenCaptureAdapter(executableURL: scriptURL)
        let captureTask = Task {
            try await adapter.captureInteractiveRegion()
        }

        // Wait for the child process to launch and write its PID
        var pid: pid_t?
        for _ in 0..<100 {
            if let text = try? String(contentsOf: pidFileURL, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
               let parsed = pid_t(text) {
                pid = parsed
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let childPID = try #require(pid)

        captureTask.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await captureTask.value
        }

        // Confirm child process is no longer alive
        #expect(kill(childPID, 0) != 0)
    }

    @Test("SystemScreenCaptureAdapter requests Screen Recording permission when preflight fails")
    func systemScreenCapturePreflightFailureRequestsAccess() async {
        let requested = OSAllocatedUnfairLock(initialState: false)
        let adapter = SystemScreenCaptureAdapter(
            executableURL: URL(fileURLWithPath: "/usr/bin/true"),
            preflightAccess: { false },
            requestAccess: { requested.withLock { $0 = true } }
        )
        await #expect(throws: RegionCaptureError.screenRecordingPermissionRequired) {
            _ = try await adapter.captureInteractiveRegion()
        }
        #expect(requested.withLock { $0 })
    }

    @Test("RegionCaptureError provides clear Chinese LocalizedError descriptions")
    func regionCaptureErrorLocalizedDescriptions() {
        let preflightErr = RegionCaptureError.screenRecordingPermissionRequired
        #expect(preflightErr.isPermissionError)
        #expect(preflightErr.localizedDescription.contains("录屏与系统录音"))

        let displayErr = RegionCaptureError.captureFailed(exitCode: 1, stderr: "could not create image from display")
        #expect(displayErr.isPermissionError)
        #expect(displayErr.localizedDescription.contains("录屏与系统录音"))
        #expect(!displayErr.localizedDescription.contains("RegionCaptureError"))

        let rectErr = RegionCaptureError.captureFailed(exitCode: 1, stderr: "screencapture: capture error could not create image from rect")
        #expect(rectErr.isPermissionError)
        #expect(rectErr.localizedDescription.contains("录屏与系统录音"))

        let emptyStderrErr = RegionCaptureError.captureFailed(exitCode: 1, stderr: "")
        #expect(emptyStderrErr.isPermissionError)
        #expect(emptyStderrErr.localizedDescription.contains("录屏与系统录音"))

        let otherErr = RegionCaptureError.captureFailed(exitCode: 2, stderr: "disk full")
        #expect(!otherErr.isPermissionError)
        #expect(otherErr.localizedDescription == "框选截图失败：disk full")

        let decodeErr = RegionCaptureError.imageDecodingFailed
        #expect(!decodeErr.isPermissionError)
        #expect(decodeErr.localizedDescription == "无法解析截图图像数据，请重试")
    }
}

private func makeSolidPNGData(width: Int, height: Int) throws -> Data {
    let image = try makeSolidCGImage(width: width, height: height)
    let data = NSMutableData()
    let destination = try #require(
        CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

private func makeSolidCGImage(width: Int, height: Int) throws -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(red: 0.1, green: 0.7, blue: 0.3, alpha: 1.0)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
}
