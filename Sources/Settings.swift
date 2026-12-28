import Foundation

enum Settings {
    private static let store = UserDefaults.standard

    /// 붙인 뒤 Enter까지 누른다. 확인 없이 전송되므로 기본은 꺼짐.
    static var pressEnter: Bool {
        get { store.bool(forKey: "pressEnter") }
        set { store.set(newValue, forKey: "pressEnter") }
    }

    /// 말버릇 빼기. 홀로 떨어진 「어」, 「음」만 빼므로 기본은 켜짐.
    static var removeFillers: Bool {
        get { store.object(forKey: "removeFillers") as? Bool ?? true }
        set { store.set(newValue, forKey: "removeFillers") }
    }

    static var replacements: [Replacement] {
        get { store.data(forKey: "replacements").flatMap { try? JSONDecoder().decode([Replacement].self, from: $0) } ?? [] }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "replacements") }
    }

    /// nil 이면 시스템 언어를 따른다.
    static var chosenScreenLanguage: Language? = store.string(forKey: "screenLanguage").flatMap(Language.init) {
        didSet { store.set(chosenScreenLanguage?.rawValue, forKey: "screenLanguage") }
    }
    static var screenLanguage: Language { chosenScreenLanguage ?? .system }

    static var speechLanguage: Language {
        get { store.string(forKey: "speechLanguage").flatMap(Language.init) ?? .system }
        set { store.set(newValue.rawValue, forKey: "speechLanguage") }
    }

    static var speechModel: SpeechModel {
        get { store.string(forKey: "speechModel").flatMap(SpeechModel.init) ?? .high }
        set { store.set(newValue.rawValue, forKey: "speechModel") }
    }

    /// 누르고 있는 동안만 녹음. 기본은 한 번 누르면 시작, 다시 누르면 끝.
    static var holdToTalk: Bool {
        get { store.bool(forKey: "holdToTalk") }
        set { store.set(newValue, forKey: "holdToTalk") }
    }

    /// 고른 마이크. 빠져 있을 때 보여 주려고 이름도 적어 둔다. nil 이면 Mac 기본 마이크.
    static var microphone: (id: String, name: String)? {
        get { (store.array(forKey: "microphone") as? [String]).flatMap { $0.count == 2 ? ($0[0], $0[1]) : nil } }
        set { store.set(newValue.map { [$0.id, $0.name] }, forKey: "microphone") }
    }

    static var checkUpdates: Bool {
        get { store.object(forKey: "checkUpdates") as? Bool ?? true }
        set { store.set(newValue, forKey: "checkUpdates") }
    }
    static var lastUpdateCheck: Date? {
        get { store.object(forKey: "lastUpdateCheck") as? Date }
        set { store.set(newValue, forKey: "lastUpdateCheck") }
    }

    static var theme: Theme {
        get { store.string(forKey: "theme").flatMap(Theme.init) ?? .system }
        set { store.set(newValue.rawValue, forKey: "theme") }
    }

    static var shortcut: Shortcut? {
        get {
            guard let saved = store.array(forKey: "shortcut") as? [Int], saved.count == 2 else { return nil }
            return Shortcut(key: saved[0], modifiers: saved[1])
        }
        set { store.set(newValue.map { [$0.key, $0.modifiers] }, forKey: "shortcut") }
    }
}
