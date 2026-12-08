import CoreGraphics
import LaunchWheelUI
import PadrawModels
import PadrawTestSupport
import Testing

@MainActor
struct LaunchWheelPresenterTests {
    @Test("Simulated presenter returns pre-queued selections and records pick calls")
    func simulatedPresenterQueuedResults() async {
        let presenter = SimulatedLaunchWheelPresenter(
            queuedResults: [.blankSheet, nil, .clipboardImage]
        )

        let first = await presenter.pickOrigin(
            around: CGPoint(x: 100, y: 200),
            hasClipboardImage: false
        )
        let second = await presenter.pickOrigin(
            around: CGPoint(x: 300, y: 400),
            hasClipboardImage: true
        )
        let third = await presenter.pickOrigin(
            around: CGPoint(x: 500, y: 600),
            hasClipboardImage: true
        )

        #expect(first == .blankSheet)
        #expect(second == nil)
        #expect(third == .clipboardImage)
        #expect(presenter.pickCalls == [
            .init(cursorScreenPoint: CGPoint(x: 100, y: 200), hasClipboardImage: false),
            .init(cursorScreenPoint: CGPoint(x: 300, y: 400), hasClipboardImage: true),
            .init(cursorScreenPoint: CGPoint(x: 500, y: 600), hasClipboardImage: true),
        ])
    }

    @Test("Simulated presenter supports programmatic completion, hotkey release, and dismiss")
    func simulatedPresenterProgrammaticResolution() async {
        let presenter = SimulatedLaunchWheelPresenter()

        let pickTask = Task { @MainActor in
            await presenter.pickOrigin(
                around: CGPoint(x: 240, y: 360),
                hasClipboardImage: true
            )
        }

        await Task.yield()
        #expect(presenter.isPresenting)

        presenter.handleHotkeyReleased(at: CGPoint(x: 245, y: 365))
        #expect(presenter.lastHotkeyReleasePoint == CGPoint(x: 245, y: 365))

        presenter.completeSelection(.regionCapture)
        // Second completion is a safe no-op (no double-resume crash)
        presenter.completeSelection(.blankSheet)

        let result = await pickTask.value
        #expect(result == .regionCapture)
        #expect(!presenter.isPresenting)

        let dismissTask = Task { @MainActor in
            await presenter.pickOrigin(
                around: CGPoint(x: 10, y: 20),
                hasClipboardImage: false
            )
        }
        await Task.yield()
        presenter.dismiss()
        #expect(await dismissTask.value == nil)
        #expect(!presenter.isPresenting)
    }

    @Test("Simulated presenter handles re-entrant pickOrigin safely by dismissing prior call")
    func simulatedPresenterReentrancy() async {
        let presenter = SimulatedLaunchWheelPresenter()

        let firstTask = Task { @MainActor in
            await presenter.pickOrigin(
                around: CGPoint(x: 100, y: 100),
                hasClipboardImage: false
            )
        }
        await Task.yield()

        let secondTask = Task { @MainActor in
            await presenter.pickOrigin(
                around: CGPoint(x: 200, y: 200),
                hasClipboardImage: true
            )
        }
        await Task.yield()

        #expect(await firstTask.value == nil)
        #expect(presenter.isPresenting)

        presenter.completeSelection(.clipboardImage)
        #expect(await secondTask.value == .clipboardImage)
        #expect(presenter.pickCalls.count == 2)
    }

    @Test("Simulated presenter resolves nil when awaiting task is cancelled")
    func simulatedPresenterTaskCancellation() async {
        let presenter = SimulatedLaunchWheelPresenter()
        let task = Task { @MainActor in
            await presenter.pickOrigin(
                around: CGPoint(x: 400, y: 400),
                hasClipboardImage: true
            )
        }
        await Task.yield()
        #expect(presenter.isPresenting)

        task.cancel()
        let result = await task.value
        #expect(result == nil)
        #expect(!presenter.isPresenting)
    }
}
