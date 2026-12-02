import AppKit
import Sparkle

/// Sparkle による自動アップデート。
/// `SUPublicEDKey` が空の開発用ビルドでは、アップデータを起動せず、確認はできない(落ちない)。
/// App Sandbox は使わないので、`SUEnableInstallerLauncherService` などの設定は不要。
@MainActor
final class Updater {
    private let controller: SPUStandardUpdaterController
    let isConfigured: Bool

    init() {
        let key = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        isConfigured = !key.isEmpty
        // 鍵が空のまま起動すると Sparkle が起動時にエラーを出すため、鍵があるときだけ開始する。
        // 開始すると、自動チェックの許可を初回起動時に尋ねる(Sparkleの既定)
        controller = SPUStandardUpdaterController(
            startingUpdater: isConfigured,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }

    var canCheckForUpdates: Bool { isConfigured && controller.updater.canCheckForUpdates }

    func checkForUpdates() {
        guard isConfigured else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}
