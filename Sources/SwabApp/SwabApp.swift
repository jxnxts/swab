import AppKit
import SwabCore
import SwiftUI

@main
struct SwabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.menuSymbol)
                if let text = model.menuText {
                    Text(text).monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // For working on the panel: `SwabApp --window` shows it in a plain window,
        // and `--snapshot <file>` saves a picture of it and quits. With either,
        // `--settings` opens the settings page, `--confirm-clean` the question
        // before deleting, and `--dark` or `--light` picks the appearance.
        // Preferences can be set for one run the usual macOS way, for example
        // `-language pt-BR -openSection autoQuit`.
        let arguments = CommandLine.arguments
        let snapshot = arguments.firstIndex(of: "--snapshot").flatMap { flag in
            arguments.count > flag + 1 ? arguments[flag + 1] : nil
        }
        guard arguments.contains("--window") || snapshot != nil else { return }
        if arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        showPanelWindow(
            settings: arguments.contains("--settings"), confirmingClean: arguments.contains("--confirm-clean"),
            likeTheMenuBarPanel: snapshot != nil)
        if let snapshot {
            Task { @MainActor in
                // Long enough for the first readings and the sizes to come in.
                try? await Task.sleep(for: .seconds(8))
                self.saveSnapshot(to: snapshot)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.autoQuit.stop()
    }

    private func showPanelWindow(settings: Bool, confirmingClean: Bool, likeTheMenuBarPanel: Bool) {
        // The menu bar gives the panel its background and rounded corners. A plain
        // window does not, and a picture without them is text on nothing.
        let controller = NSHostingController(rootView: PanelView(
            model: AppModel.shared, showingSettings: settings, confirmingClean: confirmingClean)
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: likeTheMenuBarPanel ? Space.radius : 0)))
        let window: NSWindow
        if likeTheMenuBarPanel {
            // The menu bar panel takes the keyboard without making Swab the app in
            // front, so the app you were using still counts as in use. A picture
            // of the panel has to show the same thing.
            let panel = NSPanel(
                contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.hidesOnDeactivate = false
            panel.contentViewController = controller
            panel.setContentSize(controller.view.fittingSize)
            window = panel
        } else {
            window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable]
        }
        window.title = SwabInfo.name
        window.center()
        window.makeKeyAndOrderFront(nil)
        if !likeTheMenuBarPanel { NSApp.activate(ignoringOtherApps: true) }
        self.window = window
    }

    private func saveSnapshot(to path: String) {
        guard let view = window?.contentView else { return }
        let size = view.bounds.size
        // Two pixels per point, so the picture is sharp whatever screen took it.
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
