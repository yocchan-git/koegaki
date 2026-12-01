import SwiftUI

@main
struct VoiceInputApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(state)
        } label: {
            Image(systemName: state.phase.symbolName)
        }

        Settings {
            SettingsView()
                .environmentObject(state)
        }
    }
}
