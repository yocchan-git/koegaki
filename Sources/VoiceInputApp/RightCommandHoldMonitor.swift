import AppKit

/// 右⌘キーの単独長押しを検出する。押している間だけ録音し、離すと入力する。
/// グローバルなキー監視はアクセシビリティ権限が必要。未許可の間はイベントが届かないだけで、落ちない。
/// 自アプリのウィンドウ(設定画面など)にはグローバル監視が届かないので、ローカル監視も付ける。
@MainActor
final class RightCommandHoldMonitor {
    /// 押された。録音を始めたら true を返す(AppStateが無視する状態なら false)
    var onPress: (@MainActor () -> Bool)?
    /// 押し続けたまま離された(録音を止めて処理する)
    var onRelease: (@MainActor () -> Void)?
    /// 他のキーが一緒に押された(⌘Cなど)。録音を取り消す
    var onCancel: (@MainActor () -> Void)?

    private static let rightCommandKeyCode: UInt16 = 54  // kVK_RightCommand
    /// デバイス依存フラグ(IOKitのNX_DEVICELCMDKEYMASK)。左⌘が押されているか見るのに使う
    private static let leftCommandDeviceMask: UInt = 0x08

    nonisolated(unsafe) private var globalMonitor: Any?
    nonisolated(unsafe) private var localMonitor: Any?
    /// 右⌘の押下を受け付けて録音中か
    private var isHolding = false

    func start() {
        stop()
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let input = Input(event)
            MainActor.assumeIsolated { self?.handle(input) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let input = Input(event)
            MainActor.assumeIsolated { self?.handle(input) }
            return event
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        isHolding = false
    }

    deinit {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }

    /// NSEventから必要な値だけ取り出したもの(Sendableにしてアクターをまたぐ)
    private struct Input: Sendable {
        let isKeyDown: Bool
        let keyCode: UInt16
        let flags: NSEvent.ModifierFlags  // デバイス非依存
        let rawFlags: UInt

        init(_ event: NSEvent) {
            isKeyDown = event.type == .keyDown
            keyCode = event.keyCode
            flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            rawFlags = event.modifierFlags.rawValue
        }
    }

    private func handle(_ input: Input) {
        if input.isKeyDown {
            // 右⌘を押している間に何かキーが押された → ⌘Cなどのショートカットとみなして取り消す
            cancelIfHolding()
            return
        }

        guard input.keyCode == Self.rightCommandKeyCode else {
            // 右⌘を押している間に別の修飾キーが動いた
            cancelIfHolding()
            return
        }

        if input.flags.contains(.command) {
            guard !isHolding else { return }
            // 他の修飾キー(左⌘を含む)が押されていたら対象外
            let others: NSEvent.ModifierFlags = [.shift, .control, .option, .function]
            let leftCommandDown = input.rawFlags & Self.leftCommandDeviceMask != 0
            guard input.flags.intersection(others).isEmpty, !leftCommandDown else { return }
            isHolding = onPress?() ?? false
        } else {
            guard isHolding else { return }
            isHolding = false
            onRelease?()
        }
    }

    private func cancelIfHolding() {
        guard isHolding else { return }
        isHolding = false
        onCancel?()
    }
}
