import AppKit
import Carbon.HIToolbox

enum PasteResult: Equatable {
    case pasted(app: String, sent: Bool)
    case copiedOnly(reason: String)
}

enum Paster {
    static var allowed: Bool { AXIsProcessTrusted() }

    /// macOS의 허용 안내 창을 띄운다. 사용자가 버튼을 눌렀을 때만 부른다.
    static func askPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// 클립보드에 넣고 그대로 둔다. 예전 내용으로 되돌리지 않는다(되돌리다 예전 글이 붙는 일을 막는다).
    static func copy(_ text: String, to board: NSPasteboard = .general) -> Bool {
        board.clearContents()
        return board.setString(text, forType: .string) && board.string(forType: .string) == text
    }

    /// 단축키의 Control, Option 등이 모두 떼어진 뒤, 처음 그 앱이 여전히 앞에 있을 때만 Cmd+V를 보낸다.
    static func paste(into target: NSRunningApplication?, pressEnter: Bool, completion: @escaping (PasteResult) -> Void) {
        guard allowed else { return completion(.copiedOnly(reason: t("붙여넣기 허용이 꺼져 있어요", "Pasting is not allowed yet"))) }
        // 클립보드 변경이 다른 앱에 보일 시간을 조금 준다.
        whenReady(target, after: 0.1) { problem in
            if let problem { return completion(.copiedOnly(reason: problem)) }
            press(kVK_ANSI_V, .maskCommand)
            let name = target?.localizedName ?? t("앱", "the app")
            guard pressEnter else { return completion(.pasted(app: name, sent: false)) }
            // 붙인 글을 앱이 받아들일 시간을 준다. 그 사이 앱이 바뀌면 Enter는 누르지 않는다.
            whenReady(target, after: 0.35) { problem in
                if problem == nil { press(kVK_Return, []) }
                completion(.pasted(app: name, sent: problem == nil))
            }
        }
    }

    /// 키를 보내도 되는지 본다. 안 되면 이유를 넘긴다. 누르고 있는 보조 키는 3초까지 기다린다.
    private static func whenReady(_ target: NSRunningApplication?, after delay: Double, _ done: @escaping (String?) -> Void) {
        let deadline = Date().addingTimeInterval(3)
        func attempt() {
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
            if !held.isEmpty {
                if Date() > deadline { return done(t("단축키가 계속 눌려 있었어요", "The shortcut keys were still held down")) }
                return DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: attempt)
            }
            guard let target, NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier
            else { return done(t("말하는 동안 창이 바뀌었어요", "You switched windows")) }
            done(IsSecureEventInputEnabled() ? t("비밀번호 입력 중이에요", "A password field is active") : nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: attempt)
    }

    private static func press(_ key: Int, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
            if down { usleep(30_000) }
        }
    }
}
