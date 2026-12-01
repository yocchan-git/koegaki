import AppKit
import ApplicationServices

/// 結果を前面アプリに入力する。
/// クリップボードに入れて ⌘V を送る方式(日本語入力のIMEと干渉しにくく、どのアプリでも動く)。
/// ⌘Vの送信にはアクセシビリティ権限が必要。
@MainActor
enum Paster {
    nonisolated static var isTrusted: Bool { AXIsProcessTrusted() }

    static func promptForAccessibility() {
        // kAXTrustedCheckOptionPrompt の値
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func paste(_ text: String, restoreClipboard: Bool) async {
        let pasteboard = NSPasteboard.general
        let saved = restoreClipboard ? snapshot(pasteboard) : nil

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        // 長押しモードの直後は ⌃⌥ がまだ押されていることがあるので、離されるまで少し待つ
        await waitForModifierRelease()
        try? await Task.sleep(for: .milliseconds(50))

        guard isTrusted else {
            // 権限がない場合はクリップボードに残したままにして、手動で貼り付けてもらう
            NSSound.beep()
            return
        }
        sendCommandV()

        guard let saved else { return }
        // 貼り付け先アプリがクリップボードを読み終わるのを待ってから戻す
        try? await Task.sleep(for: .milliseconds(600))
        pasteboard.clearContents()
        if !saved.isEmpty {
            pasteboard.writeObjects(saved)
        }
    }

    private static func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }
    }

    private static func waitForModifierRelease() async {
        let watched: NSEvent.ModifierFlags = [.control, .option, .command, .shift]
        for _ in 0..<20 {  // 最大1秒
            if NSEvent.modifierFlags.intersection(watched).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9  // kVK_ANSI_V(JISキーボードでも同じ位置)
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
