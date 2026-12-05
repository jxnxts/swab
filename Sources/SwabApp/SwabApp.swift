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
        // and `--snapshot <file>` saves a picture of it and quits.
        let arguments = CommandLine.arguments
        guard arguments.contains("--window") || arguments.contains("--snapshot") else { return }
        showPanelWindow()
        if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
            let path = arguments[flag + 1]
            Task { @MainActor in
                // Long enough for the first readings and the sizes to come in.
                try? await Task.sleep(for: .seconds(8))
                self.saveSnapshot(to: path)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.autoQuit.stop()
    }

    private func showPanelWindow() {
        let controller = NSHostingController(rootView: PanelView(model: AppModel.shared))
        let window = NSWindow(contentViewController: controller)
        window.title = SwabInfo.name
        window.styleMask = [.titled, .closable]
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
