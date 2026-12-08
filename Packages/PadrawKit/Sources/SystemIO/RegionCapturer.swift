import CoreGraphics
import Foundation
import ImageIO
import os
import PadrawDiagnostics

public nonisolated enum RegionCaptureError: Error, LocalizedError, Equatable, Sendable {
    case screenRecordingPermissionRequired
    case launchFailed(String)
    case captureFailed(exitCode: Int32, stderr: String)
    case imageDecodingFailed

    public var isPermissionError: Bool {
        switch self {
        case .screenRecordingPermissionRequired:
            return true
        case let .captureFailed(_, stderr):
            return Self.indicatesPermissionFailure(stderr: stderr)
        case .launchFailed, .imageDecodingFailed:
            return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .screenRecordingPermissionRequired:
            return Self.permissionMessage
        case let .launchFailed(reason):
            return "无法启动系统截图工具：\(reason)"
        case let .captureFailed(_, stderr):
            if Self.indicatesPermissionFailure(stderr: stderr) {
                return Self.permissionMessage
            }
            return "框选截图失败：\(stderr)"
        case .imageDecodingFailed:
            return "无法解析截图图像数据，请重试"
        }
    }

    private static let permissionMessage =
        "需要「录屏与系统录音」权限才能框选截图，请在系统设置中允许当前 Padraw 后重启"

    private static func indicatesPermissionFailure(stderr: String) -> Bool {
        let lowered = stderr.lowercased()
        return lowered.contains("could not create image")
            || lowered.contains("screen recording")
            || lowered.contains("permission")
            || lowered.contains("tcc")
            || lowered.contains("denied")
            || stderr.isEmpty
    }
}

@MainActor
public protocol RegionCapturer: AnyObject, Sendable {
    func captureInteractiveRegion() async throws -> CGImage?
}

@MainActor
public final class SystemScreenCaptureAdapter: RegionCapturer {
    private static let defaultExecutableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")

    private let executableURL: URL
    private let preflightAccess: @Sendable () -> Bool
    private let requestAccess: @Sendable () -> Void

    public init(
        executableURL: URL = URL(fileURLWithPath: "/usr/sbin/screencapture"),
        preflightAccess: (@Sendable () -> Bool)? = nil,
        requestAccess: (@Sendable () -> Void)? = nil
    ) {
        self.executableURL = executableURL
        let usesSystemTool = executableURL.standardizedFileURL.path == Self.defaultExecutableURL.path
        self.preflightAccess = preflightAccess ?? {
            usesSystemTool ? CGPreflightScreenCaptureAccess() : true
        }
        self.requestAccess = requestAccess ?? {
            if usesSystemTool {
                _ = CGRequestScreenCaptureAccess()
            }
        }
    }

    public func captureInteractiveRegion() async throws -> CGImage? {
        guard preflightAccess() else {
            PadrawLog.systemIO.warning("Screen Recording preflight denied; requesting access")
            requestAccess()
            throw RegionCaptureError.screenRecordingPermissionRequired
        }

        let tempFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("padraw-capture-\(UUID().uuidString).png", isDirectory: false)
        do {
            return try await Self.captureOffMainActor(
                executableURL: executableURL,
                outputURL: tempFileURL
            )
        } catch let error as RegionCaptureError where error.isPermissionError {
            PadrawLog.systemIO.warning("screencapture failed with permission error: \(String(describing: error), privacy: .public)")
            requestAccess()
            throw error
        }
    }

    private nonisolated static func captureOffMainActor(
        executableURL: URL,
        outputURL: URL
    ) async throws -> CGImage? {
        defer {
            try? FileManager.default.removeItem(at: outputURL)
        }

        let (exitCode, stderr) = try await runProcess(
            executableURL: executableURL,
            arguments: ["-i", "-x", outputURL.path]
        )

        try Task.checkCancellation()

        guard exitCode == 0 else {
            throw RegionCaptureError.captureFailed(exitCode: exitCode, stderr: stderr)
        }

        guard FileManager.default.fileExists(atPath: outputURL.path),
              let data = try? Data(contentsOf: outputURL),
              !data.isEmpty else {
            return nil
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw RegionCaptureError.imageDecodingFailed
        }

        return image
    }

    private nonisolated static func runProcess(
        executableURL: URL,
        arguments: [String]
    ) async throws -> (exitCode: Int32, stderr: String) {
        let processBox = CancellableProcessBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    let stderrPipe = Pipe()
                    process.executableURL = executableURL
                    process.arguments = arguments
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = stderrPipe

                    guard processBox.attach(process) else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    process.terminationHandler = { finishedProcess in
                        let wasCancelled = processBox.finish()
                        let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        if wasCancelled {
                            continuation.resume(throwing: CancellationError())
                            return
                        }
                        let stderrText = String(data: errorData, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        continuation.resume(returning: (finishedProcess.terminationStatus, stderrText))
                    }

                    do {
                        try process.run()
                        if processBox.isCancelled, process.isRunning {
                            process.terminate()
                        }
                    } catch {
                        process.terminationHandler = nil
                        _ = processBox.finish()
                        continuation.resume(
                            throwing: RegionCaptureError.launchFailed(error.localizedDescription)
                        )
                    }
                }
            }
        } onCancel: {
            processBox.cancel()
        }
    }
}

private nonisolated final class CancellableProcessBox: Sendable {
    private struct State: @unchecked Sendable {
        var process: Process?
        var isCancelled = false
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    var isCancelled: Bool {
        lock.withLock { $0.isCancelled }
    }

    func attach(_ process: Process) -> Bool {
        lock.withLock { state in
            if state.isCancelled {
                return false
            }
            state.process = process
            return true
        }
    }

    func cancel() {
        let runningProcess = lock.withLock { state -> Process? in
            state.isCancelled = true
            return state.process
        }
        if let runningProcess, runningProcess.isRunning {
            runningProcess.terminate()
        }
    }

    func finish() -> Bool {
        lock.withLock { state in
            state.process = nil
            return state.isCancelled
        }
    }
}
