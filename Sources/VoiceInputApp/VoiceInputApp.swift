import SwiftUI

@main
struct VoiceInputApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(state)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: state.phase.symbolName)
                if let warning = state.recordingWarning {
                    Text(warning)
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(state)
        }
    }
}
