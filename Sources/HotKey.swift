import AppKit
import Carbon.HIToolbox

struct Shortcut: Equatable {
    let key: Int, modifiers: Int   // Carbon 값

    static let escape = Shortcut(key: kVK_Escape, modifiers: 0)
    /// 저장된 단축키가 없을 때 위에서부터 보고, macOS가 쓰거나 다른 앱이 독점한 것은 건너뛴다.
    /// 다른 앱이 보통 방식으로 쓰는 것은 macOS가 알려 주지 않는다.
    /// ⌥Space 는 다른 앱이, ⌃⌥Space 는 macOS 입력 소스 바꾸기가 자주 써서 뺐다.
    static let candidates = [
        Shortcut(key: kVK_ANSI_D, modifiers: optionKey),
        Shortcut(key: kVK_ANSI_F, modifiers: optionKey),
        Shortcut(key: kVK_ANSI_D, modifiers: controlKey | optionKey),
    ]

    init(key: Int, modifiers: Int) { self.key = key; self.modifiers = modifiers }

    /// 누른 키를 단축키로. 보조 키 없이 글자만 누른 것은 받지 않는다(그 글자를 못 치게 되므로).
    init?(_ event: NSEvent) {
        var modifiers = 0
        if event.modifierFlags.contains(.control) { modifiers |= controlKey }
        if event.modifierFlags.contains(.option) { modifiers |= optionKey }
        if event.modifierFlags.contains(.command) { modifiers |= cmdKey }
        let strong = modifiers != 0
        if event.modifierFlags.contains(.shift) { modifiers |= shiftKey }
        guard strong || Self.functionKeys[Int(event.keyCode)] != nil else { return nil }
        self.init(key: Int(event.keyCode), modifiers: modifiers)
    }

    var name: String {
        (modifiers & controlKey != 0 ? "⌃" : "") + (modifiers & optionKey != 0 ? "⌥" : "")
            + (modifiers & shiftKey != 0 ? "⇧" : "") + (modifiers & cmdKey != 0 ? "⌘" : "") + keyName
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]
    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Escape: "Esc", kVK_Delete: "Delete",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]

    /// 한글 입력 중에도 영문 글자로 보이게 영문 자판 기준으로 바꾼다.
    private var keyName: String {
        if let name = Self.namedKeys[key] ?? Self.functionKeys[key] { return name }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return t("키 ", "Key ") + "\(key)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { bytes in
            _ = UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key),
                               UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars)
        }
        return length > 0 ? String(utf16CodeUnits: chars, count: length).uppercased() : t("키 ", "Key ") + "\(key)"
    }

    var isDown: Bool {
        let flags = CGEventSource.flagsState(.hidSystemState)
        let held: [(Int, CGEventFlags)] = [(controlKey, .maskControl), (optionKey, .maskAlternate), (shiftKey, .maskShift), (cmdKey, .maskCommand)]
        return CGEventSource.keyState(.hidSystemState, key: CGKeyCode(key)) && held.allSatisfy { modifiers & $0.0 == 0 || flags.contains($0.1) }
    }

    var usedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let items = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return items.contains {
            ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && ($0[kHISymbolicHotKeyCode as String] as? Int) == key
                && ($0[kHISymbolicHotKeyModifiers as String] as? Int) == modifiers
        }
    }
}

/// Carbon 전역 단축키. 손쉬운 사용 권한이 필요 없다. 객체가 살아 있는 동안만 동작한다.
/// 독점으로 등록해, 같은 키를 쓰는 앱 둘이 한 번에 켜지지 않게 한다.
final class HotKey {
    private static var actions: [UInt32: (pressed: () -> Void, released: () -> Void)] = [:]
    private static var nextID: UInt32 = 1
    private static var installed = false
    private var ref: EventHotKeyRef?
    private let id: UInt32

    init?(_ shortcut: Shortcut, released: @escaping () -> Void = {}, action: @escaping () -> Void) {
        id = Self.nextID
        Self.nextID += 1
        Self.install()
        let status = RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.modifiers),
                                         EventHotKeyID(signature: 0x5748_5350, id: id),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr else { return nil }
        Self.actions[id] = (action, released)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        Self.actions[id] = nil
    }

    private static func install() {
        guard !installed else { return }
        installed = true
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let action = HotKey.actions[id.id]
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async { released ? action?.released() : action?.pressed() }
            return noErr
        }, types.count, types, nil, nil)
    }
}

/// 누르고 있는 단축키를 지켜보다가, 두 키 중 하나라도 떼면 한 번 알린다.
/// macOS의 「뗐다」 신호는 글자 키 기준이라 Option만 먼저 뗀 것은 직접 봐야 한다.
final class HoldWatch {
    private var timer: Timer?

    init(isDown: @escaping () -> Bool, released: @escaping () -> Void) {
        var seen = false            // 키보드가 아닌 것이 보낸 단축키는 눌린 상태로 안 보인다. 그때는 macOS 신호만 믿는다
        timer = .scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            if isDown() { seen = true } else if seen { timer.invalidate(); released() }
        }
    }

    deinit { timer?.invalidate() }
}
