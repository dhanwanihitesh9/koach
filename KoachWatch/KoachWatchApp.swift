import SwiftUI

@main
struct KoachWatchApp: App {
    @State private var link = PhoneLink.shared

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchRootView()
            }
            .environment(link)
            .task { link.activate() }
        }
    }
}

enum WatchTheme {
    static let accent = Color(red: 1.0, green: 0.42, blue: 0.21)
    static let accent2 = Color(red: 0.36, green: 0.42, blue: 1.0)
}
