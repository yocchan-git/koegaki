import AppKit

/// 右⌘または右⌥キーの単独長押しを検出する。押している間だけ録音し、離すと入力する。
/// グローバルなキー監視はアクセシビリティ権限が必要。未許可の間はイベントが届かないだけで、落ちない。
/// 自アプリのウィンドウ(設定画面など)にはグローバル監視が届かないので、ローカル監視も付ける。
@MainActor
final class RightModifierHoldMonitor {
    /// 押された。録音を始めたら true を返す(AppStateが無視する状態なら false)
    var onPress: (@MainActor () -> Bool)?
    /// 押し続けたまま離された(録音を止めて処理する)
    var onRelease: (@MainActor () -> Void)?
    /// 他のキーが一緒に押された(⌘Cなど)。録音を取り消す
    var onCancel: (@MainActor () -> Void)?

    /// 監視するキーの定義
    private struct Spec {
        let keyCode: UInt16
        /// デバイス非依存の修飾フラグ(押されている間オンになる)
        let flag: NSEvent.ModifierFlags
        /// 反対側(左)のキーのデバイス依存フラグ。押されていたら対象外にする
        let otherSideDeviceMask: UInt

        init(_ key: Prefs.RecordingKey) {
            switch key {
            case .rightCommand:
                keyCode = 54  // kVK_RightCommand
                flag = .command
                otherSideDeviceMask = 0x08  // NX_DEVICELCMDKEYMASK(右は0x10)
            case .rightOption:
                keyCode = 61  // kVK_RightOption
                flag = .option
                otherSideDeviceMask = 0x20  // NX_DEVICELALTKEYMASK(右は0x40)
            }
        }
    }

    /// 監視するキー。変更すると、すぐ切り替わる(録音中なら取り消す)
    var key: Prefs.RecordingKey = Prefs.defaultRecordingKey {
        didSet {
            guard key != oldValue else { return }
            let wasStarted = globalMonitor != nil
            cancelIfHolding()
            if wasStarted { start() }
        }
    }

    nonisolated(unsafe) private var globalMonitor: Any?
    nonisolated(unsafe) private var localMonitor: Any?
    /// 押下を受け付けて録音中か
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
            // 押している間に何かキーが押された → ⌘Cなどのショートカットとみなして取り消す
            cancelIfHolding()
            return
        }

        let spec = Spec(key)
        guard input.keyCode == spec.keyCode else {
            // 押している間に別の修飾キーが動いた
            cancelIfHolding()
            return
        }

        if input.flags.contains(spec.flag) {
            guard !isHolding else { return }
            // 他の修飾キー(反対側の同じキーを含む)が押されていたら対象外
            let others = NSEvent.ModifierFlags([.shift, .control, .option, .command, .function]).subtracting(spec.flag)
            let otherSideDown = input.rawFlags & spec.otherSideDeviceMask != 0
            guard input.flags.intersection(others).isEmpty, !otherSideDown else { return }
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
