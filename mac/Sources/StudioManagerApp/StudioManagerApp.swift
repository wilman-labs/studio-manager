import SwiftUI
import StudioManagerKit
import StudioManagerUI

@main
struct StudioManagerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("Studio Manager", systemImage: "camera.aperture") {
            RootView()
                .environmentObject(model)
                .task { await model.start() }
        }
        // A panel rather than a menu: the grid needs real layout, and a menu
        // would collapse it into rows of text.
        .menuBarExtraStyle(.window)
    }
}

