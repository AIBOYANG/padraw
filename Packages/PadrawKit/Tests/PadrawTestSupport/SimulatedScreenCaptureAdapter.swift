import CoreGraphics
import SystemIO

@MainActor
public final class SimulatedScreenCaptureAdapter: RegionCapturer {
    public private(set) var invocationCount: Int = 0
    public var nextResult: Result<CGImage?, any Error>

    private var queuedResults: [Result<CGImage?, any Error>] = []

    public init(nextImage: CGImage? = nil) {
        self.nextResult = .success(nextImage)
    }

    public func enqueue(_ result: Result<CGImage?, any Error>) {
        queuedResults.append(result)
    }

    public func enqueue(image: CGImage?) {
        queuedResults.append(.success(image))
    }

    public func enqueue(error: any Error) {
        queuedResults.append(.failure(error))
    }

    public func captureInteractiveRegion() async throws -> CGImage? {
        invocationCount += 1
        let outcome = queuedResults.isEmpty ? nextResult : queuedResults.removeFirst()
        return try outcome.get()
    }
}
