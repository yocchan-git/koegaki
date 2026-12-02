import AppKit

/// AppKitのイベント(koegaki:// のURLなど)の受け口
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// App.init より後、最初に使われたときに作る(移行を先に済ませてから設定フォルダを開くため)
    @MainActor
    lazy var state: AppState = {
        Migration.runOnce()
        return AppState()
    }()

    /// 自動アップデート(Sparkle)。最初に使われたときに作る
    @MainActor
    lazy var updater = Updater()

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 起動時に作って、自動チェックを始める
        _ = updater
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string)
        else { return }
        MainActor.assumeIsolated { state.handleURL(url) }
    }
}
