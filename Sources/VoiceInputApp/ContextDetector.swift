import AppKit
import ApplicationServices
import VoiceCore

/// 前面アプリの情報を取る。ウィンドウタイトルの取得にはアクセシビリティ権限が必要
/// (権限がない場合はタイトルなしで判定する)。
@MainActor
enum ContextDetector {
    static func current() -> AppContext {
        guard let app = NSWorkspace.shared.frontmostApplication else { return AppContext() }
        return AppContext(
            appName: app.localizedName ?? "",
            bundleID: app.bundleIdentifier ?? "",
            windowTitle: focusedWindowTitle(pid: app.processIdentifier) ?? ""
        )
    }

    private static func focusedWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)

        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let windowRef,
              CFGetTypeID(windowRef) == AXUIElementGetTypeID()
        else { return nil }
        let window = windowRef as! AXUIElement

        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef) == .success else {
            return nil
        }
        return titleRef as? String
    }
}
