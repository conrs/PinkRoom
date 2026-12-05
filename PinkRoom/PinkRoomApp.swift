import SwiftUI

@main
struct PinkRoomApp: App {
    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(Theme.primary)
                .preferredColorScheme(.dark)
        }
    }
}
