import SwiftUI

enum Phase { case idle, recording, transcribing, pasted, copied, failed }

enum LoginItem: Equatable { case off, on, needsApproval, failed(String) }

struct Entry: Identifiable {
    let id = UUID()
    let text: String
    let date: Date
}

/// 화면이 보는 상태. 동작은 AppDelegate가 채워 넣는다.
final class ViewModel: ObservableObject {
    static let barCount = 26

    @Published var phase = Phase.idle { didSet { if phase != .idle { face = phase } } }
    @Published private(set) var face = Phase.recording   // 막대에 보이는 것. 사라지는 동안에도 마지막 모습을 지킨다
    @Published var guide = Guide.waiting
    @Published var bars = [Float](repeating: 0, count: barCount)   // 0...1
    @Published var seconds = 0
    @Published var title = ""
    @Published var detail = ""

    @Published var history: [Entry] = []          // 메모리에만, 최근 10개
    @Published var copiedID: UUID?
    @Published var shortcut = ""
    @Published var shortcutMessage = ""
    @Published var capturingShortcut = false
    @Published var pressEnter = false { didSet { if live { Settings.pressEnter = pressEnter } } }
    @Published var microphoneAllowed = true
    @Published var pasteAllowed = true
    @Published var modelFound = true
    @Published var download = DownloadState.idle(done: 0)
    @Published var removeFillers = true { didSet { if live { Settings.removeFillers = removeFillers } } }
    @Published var replacements: [Replacement] = [] { didSet { if live { Settings.replacements = replacements } } }
    @Published var speechLanguage = Language.ko { didSet { if live { Settings.speechLanguage = speechLanguage } } }
    @Published var chosenScreenLanguage: Language? { didSet { if live { Settings.chosenScreenLanguage = chosenScreenLanguage; languageChanged() } } }   // 바뀌면 모든 화면이 다시 그려진다
    @Published private(set) var speechModel = SpeechModel.high
    @Published var otherModelFound = false        // 고르지 않은 모델이 이미 받아져 있나
    @Published var theme = Theme.system { didSet { if live { Settings.theme = theme; theme.apply() } } }
    @Published var holdToTalk = false { didSet { if live { Settings.holdToTalk = holdToTalk } } }
    @Published var microphones: [Microphone] = []
    @Published private(set) var microphone: (id: String, name: String)?   // 고른 마이크. nil 이면 Mac 기본
    @Published var microphoneNote = ""            // 고른 마이크가 없어 기본으로 녹음할 때
    @Published var loginItem = LoginItem.off
    @Published var checkUpdates = true { didSet { if live { Settings.checkUpdates = checkUpdates; checkUpdatesChanged() } } }
    @Published var newVersion: String?
    @Published var modelOpen = false

    @Published var pasteSkipped = false           // 「복사까지만 쓸게요」를 고름. 앱을 다시 켜면 또 묻는다

    var canRecord: Bool { microphoneAllowed && modelFound }
    private var live = false
    var languageChanged: () -> Void = {}

    /// 저장된 설정을 읽고, 이때부터 바꾼 값을 저장한다. 그림을 그리는 도구는 부르지 않는다.
    func loadSettings() {
        pressEnter = Settings.pressEnter
        removeFillers = Settings.removeFillers
        replacements = Settings.replacements
        speechLanguage = Settings.speechLanguage
        speechModel = Settings.speechModel
        chosenScreenLanguage = Settings.chosenScreenLanguage
        theme = Settings.theme
        holdToTalk = Settings.holdToTalk
        microphone = Settings.microphone
        checkUpdates = Settings.checkUpdates
        theme.apply()
        live = true
    }

    /// 고른 마이크가 지금 꽂혀 있으면 그것. 빠져 있으면 nil(기본 마이크로 녹음).
    var usableMicrophone: Microphone? { microphones.first { $0.id == microphone?.id } }
    var microphoneMissing: Bool { microphone != nil && usableMicrophone == nil }

    func choose(microphone id: String?) {
        microphone = microphones.first { $0.id == id }.map { ($0.id, $0.name) }
        if live { Settings.microphone = microphone }
    }

    var otherModel: SpeechModel { speechModel == .high ? .light : .high }

    /// 녹음, 받아쓰기, 내려받는 중에는 모델을 바꾸지 못한다.
    var canChangeModel: Bool {
        if phase == .recording || phase == .transcribing { return false }
        switch download { case .running, .checking: return false; default: return true }
    }

    func choose(model: SpeechModel) {
        guard canChangeModel, model != speechModel else { return }
        speechModel = model
        if live { Settings.speechModel = model }
        modelChanged()
    }

    var ready: Bool { canRecord && pasteAllowed }

    var toggle: () -> Void = {}
    var cancel: () -> Void = {}
    var askPermissions: () -> Void = {}
    var copyEntry: (Entry) -> Void = { _ in }
    var changeShortcut: () -> Void = {}
    var modelChanged: () -> Void = {}
    var startDownload: () -> Void = {}
    var pauseDownload: () -> Void = {}
    var showLicenses: () -> Void = {}
    var setLoginItem: (Bool) -> Void = { _ in }
    var openLoginSettings: () -> Void = {}
    var checkUpdatesChanged: () -> Void = {}
    var openReleases: () -> Void = {}
    var openFeedback: () -> Void = {}

    func remember(_ text: String) {
        history = Array(([Entry(text: text, date: Date())] + history).prefix(10))
    }
}

extension Guide {
    var text: String {
        switch self { case .waiting: t("듣고 있어요", "Listening"); case .closer: t("더 가까이", "Closer"); case .good: t("좋아요", "Good") }
    }
}
