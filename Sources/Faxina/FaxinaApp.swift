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
                if model.showPercent {
                    Text("\(Int(model.memory.usedFraction * 100))%")
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
