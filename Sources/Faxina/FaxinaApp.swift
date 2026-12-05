import FaxinaCore
import SwiftUI


@main
struct FaxinaApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: model.menuSymbol)
                if let text = model.menuText {
                    Text(text).monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
