import SwiftUI

@main
@MainActor
struct AlTartoryEVApp: App {
    init() { StationLang.install() }
    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(\.layoutDirection, StationLang.direction)
        }
    }
}
