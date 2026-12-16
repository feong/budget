import SwiftUI

@main
struct LeaveABiteApp: App {
    @State private var budget = Budget()

    var body: some Scene {
        WindowGroup {
            CanvasView()
                .environment(budget)
        }
    }
}
