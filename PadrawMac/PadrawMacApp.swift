import AppKit
import PadrawDesign
import PadrawSession
import SettingsUI
import SwiftUI
import SystemIO

@main
struct PadrawMacApp: App {
    @NSApplicationDelegateAdaptor(PadrawAppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            SettingsPopoverHostView(container: appDelegate.container)
        } label: {
            MenuBarStatusLabel(session: appDelegate.container.session)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct SettingsPopoverHostView: View {
    let container: PadrawAppContainer

    var body: some View {
        @Bindable var settingsStore = container.settings

        SettingsPopoverView(
            settings: $settingsStore.settings,
            archiveFolderExpandedPath: settingsStore.archiveFolderURL.path,
            hotkeyErrorMessage: container.hotkeyErrorMessage,
            actions: container.popoverActions()
        )
    }
}

private struct MenuBarStatusLabel: View {
    let session: SketchSessionController

    private var isDrawing: Bool {
        if case .drawing = session.phase {
            return true
        }
        return false
    }

    var body: some View {
        Label {
            Text("Padraw")
        } icon: {
            Image(nsImage: isDrawing ? Self.drawingIcon : Self.idleIcon)
        }
        .labelStyle(.iconOnly)
        .accessibilityLabel("Padraw")
    }

    private static let idleIcon = makeFixedWidthSymbol("pencil.and.scribble")
    private static let drawingIcon = makeFixedWidthSymbol("pencil.tip.crop.circle")

    /// Renders both menu-bar symbols into identical fixed-width template images so switching
    /// drawing states never shifts neighboring menu-bar icons horizontally.
    private static func makeFixedWidthSymbol(_ systemName: String) -> NSImage {
        let canvasSize = NSSize(width: 22, height: 18)
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
        let baseSymbol = NSImage(systemSymbolName: systemName, accessibilityDescription: "Padraw")?
            .withSymbolConfiguration(config)

        let image = NSImage(size: canvasSize, flipped: false) { rect in
            guard let baseSymbol else { return false }
            let symbolSize = baseSymbol.size
            let drawRect = NSRect(
                x: ((rect.width - symbolSize.width) / 2).rounded(),
                y: ((rect.height - symbolSize.height) / 2).rounded(),
                width: symbolSize.width,
                height: symbolSize.height
            )
            baseSymbol.draw(
                in: drawRect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            return true
        }
        image.isTemplate = true
        return image
    }
}

@MainActor
final class PadrawAppDelegate: NSObject, NSApplicationDelegate {
    let container = PadrawAppContainer()

    func applicationDidFinishLaunching(_ notification: Notification) {
        container.start()
    }
}
