import Carbon.HIToolbox
import Foundation

/// グローバルホットキー。CarbonのRegisterEventHotKeyはアクセシビリティ権限なしで使え、
/// 押した/離したの両方のイベントを受け取れる(長押しモードに必要)。
final class HotkeyManager {
    var onPress: (@MainActor () -> Void)?
    var onRelease: (@MainActor () -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var isDown = false

    /// 既定は ⌃⌥Space
    func register(
        keyCode: UInt32 = UInt32(kVK_Space),
        modifiers: UInt32 = UInt32(controlKey | optionKey)
    ) {
        unregister()

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let userData = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return noErr }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                let kind = GetEventKind(event)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        manager.handle(kind: kind)
                    }
                }
                return noErr
            },
            2,  // eventTypes の要素数
            &eventTypes,
            userData,
            &handlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x5649_4E50), id: 1)  // 'VINP'
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
        isDown = false
    }

    @MainActor
    private func handle(kind: UInt32) {
        if kind == UInt32(kEventHotKeyPressed) {
            // キーリピートで押下が連続しても1回として扱う
            guard !isDown else { return }
            isDown = true
            onPress?()
        } else if kind == UInt32(kEventHotKeyReleased) {
            guard isDown else { return }
            isDown = false
            onRelease?()
        }
    }

    deinit {
        unregister()
    }
}
