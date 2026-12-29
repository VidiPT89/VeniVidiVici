import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut that reaches the app from anywhere: Control, Option, Command and V.
@MainActor
enum GlobalShortcut {
    static let label = "⌃⌥⌘V"
    /// What the shortcut does.
    static var action: (() -> Void)?
    private static var hotKey: EventHotKeyRef?
    private static var handler: EventHandlerRef?

    /// Turns the shortcut on or off. Returns false when macOS did not give it, as when another app holds it.
    @discardableResult
    static func set(enabled: Bool) -> Bool {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard enabled else { return true }
        if handler == nil {
            var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                // Hot keys arrive on the main thread.
                MainActor.assumeIsolated { GlobalShortcut.action?() }
                return noErr
            }, 1, &pressed, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x5656_5643), id: 1)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_V),
            UInt32(controlKey | optionKey | cmdKey),
            id,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
        return status == noErr
    }
}
