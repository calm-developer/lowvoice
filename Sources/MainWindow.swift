import SwiftUI

enum Tab { case recent, words, settings }

/// 메뉴 막대에서 여는 창. 준비가 안 됐으면 「시작하기」, 됐으면 최근 글, 자주 쓰는 말, 설정.
struct MainWindow: View {
    static let size = CGSize(width: 500, height: 520)
    var height = size.height      // 문서 그림에서 설정 전체를 보이려고 늘린다
    @ObservedObject var model: ViewModel
    @State var tab = Tab.recent
    @Environment(\.colorScheme) private var scheme
    private var look: Look { Look(scheme) }
    @State private var from = ""
    @State private var to = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if model.ready || (model.canRecord && model.pasteSkipped) {
                tabs
                if !model.pasteAllowed { pasteBanner }
                switch tab {
                case .recent: recent
                case .words: words
                case .settings: settings
                }
            } else { setup }
        }
        .padding(24)
        .frame(width: Self.size.width, height: height, alignment: .topLeading)
        .background(Backdrop().ignoresSafeArea())
        .foregroundStyle(look.ink)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach([(Tab.recent, t("최근 글", "Recent")), (.words, t("자주 쓰는 말", "Words")), (.settings, t("설정", "Settings"))], id: \.0) { item, name in
                Button { tab = item } label: {
                    Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(tab == item ? look.ink : look.soft)
                        .frame(width: 98, height: 28)
                        .background(Capsule().fill(tab == item ? .white.opacity(look.light ? 0.85 : 0.2) : .clear)).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
        .padding(3).background(Capsule().fill(look.ink.opacity(0.08))).frame(maxWidth: .infinity)
    }

    private func small(_ text: String, _ color: Color? = nil) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(color ?? look.soft).fixedSize(horizontal: false, vertical: true)
    }

    private var pasteBanner: some View {
        HStack {
            small(t("붙여넣기가 꺼져 있어 복사까지만 돼요", "Pasting is off, so text is only copied"), look.warn)
            Spacer()
            Button(t("허용하기", "Allow"), action: model.askPermissions).buttonStyle(SoftButton())
        }
    }

    // MARK: 시작하기

    private var setup: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(t("세 가지만 준비하면\n속삭인 말이 바로 글이 돼요", "Three things to set up,\nthen your whisper becomes text"))
                .font(.system(size: 25, weight: .bold)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            step(model.modelFound, t("받아쓰기 모델", "Speech model")) { download }
            step(model.microphoneAllowed, t("마이크", "Microphone")) {
                small(t("속삭임을 듣는 데 써요. 소리는 저장하거나 보내지 않아요.",
                        "To hear you. Audio is never saved or sent anywhere."))
            }
            step(model.pasteAllowed, t("붙여넣기 (손쉬운 사용)", "Pasting (Accessibility)")) {
                small(t("쓰던 앱에 ⌘V를 대신 눌러요. 꺼져 있으면 복사까지만 돼요.",
                        "To press ⌘V for you in the app you are using. Without it, text is only copied."))
            }
            if !model.microphoneAllowed || !model.pasteAllowed {
                HStack(spacing: 16) {
                    Button(t("권한 허용하기", "Allow access"), action: model.askPermissions).buttonStyle(SoftButton(strong: model.modelFound))
                    if model.canRecord {
                        Button(t("복사까지만 쓸게요", "Just copy for now")) { model.pasteSkipped = true }
                            .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(look.soft)
                    }
                }
                small(t("macOS가 차례로 물어봐요.\n시스템 설정이 열리면 손쉬운 사용 목록에서 「\(Brand.slug)」를 켜 주세요.",
                        "macOS asks one at a time. For Accessibility, System Settings opens: turn on “\(Brand.slug)” in the list."))
            }
        }
    }

    @ViewBuilder private var download: some View {
        let total = model.speechModel.file.size
        if model.modelFound {
            small(t("준비됐어요.", "Ready."))
        } else {
            switch model.download {
            case .idle(let done) where done == 0:
                small(t("한 번만 받아요. 약 \(gigabytes(total)). 그다음부터는 인터넷 없이 돼요.",
                        "A one-time download of about \(gigabytes(total)). After that it works offline."))
                Button(t("내려받기", "Download"), action: model.startDownload).buttonStyle(SoftButton(strong: true))
            case .idle(let done):
                progress(done, t("멈춤", "Paused"))
                Button(t("이어 받기", "Resume"), action: model.startDownload).buttonStyle(SoftButton(strong: true))
            case .running(let done):
                progress(done, t("받는 중", "Downloading"))
                Button(t("멈추기", "Pause"), action: model.pauseDownload).buttonStyle(SoftButton())
            case .checking, .finished:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    small(t("파일이 온전한지 확인하고 있어요", "Checking the file"))
                }
            case .failed(let reason, _):
                small(reason, look.warn)
                Button(t("다시 해 보기", "Try again"), action: model.startDownload).buttonStyle(SoftButton(strong: true))
            }
            // 설정에서 아직 없는 모델을 골랐다가 마음이 바뀌면 돌아갈 길
            if model.otherModelFound, model.canChangeModel {
                Button(model.speechModel == .light ? t("고사양 모델로 돌아가기", "Go back to the best model")
                       : t("가벼운 모델로 돌아가기", "Go back to the light model")) { model.choose(model: model.otherModel) }
                    .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(look.soft).underline()
            }
        }
    }

    private func progress(_ done: Int64, _ state: String) -> some View {
        let total = model.speechModel.file.size
        return VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: Double(done), total: Double(total)).tint(look.good)
            small("\(state)  ·  \(gigabytes(done)) / \(gigabytes(total))  ·  "
                  + t("\(gigabytes(total - done)) 남음", "\(gigabytes(total - done)) left")).monospacedDigit()
        }
    }

    private func step(_ done: Bool, _ title: String, @ViewBuilder detail: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 20))
                .foregroundStyle(done ? look.good : look.warn).accessibilityLabel(done ? t("됨", "Done") : t("아직", "Not yet"))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 16, weight: .semibold))
                detail()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 최근 글

    @ViewBuilder private var recent: some View {
        if model.history.isEmpty {
            VStack(spacing: 0) {
                Spacer()
                Text(model.holdToTalk ? t("누른 채로 속삭이세요", "Hold and whisper") : t("누르고 속삭이세요", "Press and whisper")).font(.system(size: 30, weight: .bold))
                Text(model.holdToTalk ? t("떼면 쓰던 자리에 글이 들어가요", "Let go and your text goes where you were typing")
                    : t("다시 누르면 쓰던 자리에 글이 들어가요", "Press again and your text goes where you were typing"))
                    .font(.system(size: 15)).foregroundStyle(look.soft).padding(.top, 8)
                keys.padding(.top, 34)
                Spacer()
                HStack(spacing: 8) {
                    Image(systemName: "mic.fill").foregroundStyle(look.good)
                    Text(t("마이크는 입꼬리에서 1cm", "Mic 1 cm from the corner of your mouth")).foregroundStyle(look.soft)
                }
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 9)
                .background(Capsule().fill(look.card))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.history) { entry in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.text).font(.system(size: 14)).lineLimit(3).textSelection(.enabled)
                                Text(entry.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened)
                                    .locale(Locale(identifier: Settings.screenLanguage == .ko ? "ko_KR" : "en_US"))))
                                    .font(.system(size: 12)).foregroundStyle(look.soft)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button(model.copiedID == entry.id ? t("복사됨", "Copied") : t("복사", "Copy")) { model.copyEntry(entry) }
                                .buttonStyle(SoftButton())
                        }
                        .modifier(Card(look: look))
                    }
                }
            }
            small(t("최근 10개까지 글만 들고 있고, 앱을 끄면 사라져요.", "Keeps the last 10 texts only, until you quit."))
        }
    }

    /// 단축키를 자판 모양으로. 「⌥D」 → option, D
    private var keys: some View {
        let names: [Character: String] = ["⌃": "control", "⌥": "option", "⇧": "shift", "⌘": "command"]
        let held = model.shortcut.prefix { names[$0] != nil }
        return HStack(spacing: 10) {
            ForEach(Array(held), id: \.self) { key(String($0), names[$0]) }
            key(String(model.shortcut.dropFirst(held.count)), nil)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(model.shortcut)
    }

    private func key(_ symbol: String, _ name: String?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 3) {
            Text(symbol).font(.system(size: 28, weight: .semibold))
            if let name { Text(name).font(.system(size: 11, weight: .medium)) }
        }
        .padding(.horizontal, 10).frame(minWidth: 74, minHeight: 70)
        .background(shape.fill(Look.rgb(look.light ? 0xF6F6FB : 0x3B3C55)))
        .overlay(shape.strokeBorder(.white.opacity(look.light ? 1 : 0.22)))
        .background(shape.fill(Look.rgb(look.light ? 0xBFC3D6 : 0x12131F)).offset(y: 3))
    }

    // MARK: 자주 쓰는 말

    private var words: some View {
        VStack(alignment: .leading, spacing: 14) {
            small(t("자꾸 잘못 들리는 말을 적어 두면 저절로 바꿔요. 단어가 통째로 같을 때만 바꾸고, 「을/를」 같은 조사가 붙어도 알아봐요.",
                    "List words that are often misheard and they are fixed for you. Only whole words are replaced."))
            HStack(spacing: 8) {
                field(t("잘못 들리는 말", "Heard as"), $from)
                Image(systemName: "arrow.right").foregroundStyle(look.soft)
                field(t("바꿀 말", "Replace with"), $to)
                Button(t("추가", "Add"), action: add).buttonStyle(SoftButton(strong: canAdd)).disabled(!canAdd)
            }
            small(t("평소에도 쓰는 말은 넣지 마세요. 그 말을 쓸 때마다 바뀌어요.",
                    "Avoid everyday words. They would be replaced every time you say them."), look.warn)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.replacements) { rule in
                        HStack(spacing: 10) {
                            Text(rule.from).foregroundStyle(look.soft)
                            Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(look.soft)
                            Text(rule.to.isEmpty ? t("(지움)", "(removed)") : rule.to)
                            Spacer()
                            Button { model.replacements.removeAll { $0.id == rule.id } } label: {
                                Image(systemName: "trash").foregroundStyle(look.soft).frame(width: 28, height: 28).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help(t("지우기", "Delete")).accessibilityLabel(t("지우기", "Delete"))
                        }
                        .font(.system(size: 14)).modifier(Card(look: look, vertical: 5))
                    }
                }
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        TextField(label, text: text).textFieldStyle(.plain).font(.system(size: 14)).onSubmit(add)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(look.card))
    }

    private var canAdd: Bool { !from.trimmingCharacters(in: .whitespaces).isEmpty && from != to }

    private func add() {
        guard canAdd else { return }
        let word = from.trimmingCharacters(in: .whitespaces)
        model.replacements = [Replacement(from: word, to: to.trimmingCharacters(in: .whitespaces))]
            + model.replacements.filter { $0.from != word }
        from = ""
        to = ""
    }

    // MARK: 설정

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let version = model.newVersion {
                    row(t("새 버전 \(version)이 나왔어요", "Version \(version) is out"), t("저절로 설치하지 않아요. 보고 직접 받으세요.", "Nothing installs by itself.")) {
                        Button(t("보기", "See it"), action: model.openReleases).buttonStyle(SoftButton(strong: true))
                    }
                }
                heading(t("녹음", "Recording"))
                row(t("단축키", "Shortcut"), model.shortcutMessage.isEmpty
                    ? t("눌러서 바꿔요. 두 키면 충분해요.", "Click to change it. Two keys are enough.") : model.shortcutMessage) {
                    Button(model.capturingShortcut ? t("새 키를 누르세요", "Press new keys") : model.shortcut, action: model.changeShortcut)
                        .buttonStyle(SoftButton(strong: model.capturingShortcut))
                }
                row(t("녹음 방식", "How to record"), model.holdToTalk
                    ? t("누르고 있는 동안만 들어요. 한 키라도 떼면 끝나요.", "Records while you hold. Let go of either key to finish.")
                    : t("한 번 누르면 시작, 다시 누르면 끝나요.", "Press once to start, again to finish.")) {
                    picker($model.holdToTalk) {
                        Text(t("한 번씩 누르기", "Press twice")).tag(false)
                        Text(t("누르고 있기", "Hold")).tag(true)
                    }
                }
                row(t("마이크", "Microphone"), model.microphoneMissing
                    ? t("「\(model.microphone?.name ?? "")」가 빠져 있어서 지금은 Mac 기본 마이크로 들어요. 다시 꽂으면 돌아와요.",
                        "“\(model.microphone?.name ?? "")” is not connected, so the Mac’s default is used until it is back.")
                    : t("소리는 저장하거나 보내지 않아요.", "Audio is never saved or sent.")) {
                    picker(Binding(get: { model.microphone?.id }, set: { model.choose(microphone: $0) })) {
                        Text(t("Mac 기본 마이크", "Mac default")).tag(String?.none)
                        ForEach(model.microphones) { Text($0.name).tag(String?.some($0.id)) }
                        if model.microphoneMissing, let gone = model.microphone {
                            Text(t("\(gone.name) (빠짐)", "\(gone.name) (not connected)")).tag(String?.some(gone.id))
                        }
                    }
                }
                row(t("말하는 언어", "Spoken language"), t("속삭임 정확도는 한국어만 재 봤어요.", "So far only Korean whispering has been measured.")) {
                    picker($model.speechLanguage) { ForEach(Language.allCases, id: \.self) { Text($0.ownName).tag($0) } }
                }
                row(t("모델", "Model"), modelDetail) {
                    picker(Binding(get: { model.speechModel }, set: { model.choose(model: $0) })) {
                        ForEach(SpeechModel.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .disabled(!model.canChangeModel)
                }
                heading(t("글", "Text"))
                row(t("「어」, 「음」 빼기", "Remove “um” and “uh”"),
                    t("홀로 떨어진 것만 빼요. 「어제」, 「음악」은 그대로예요.", "Only when they stand alone.")) { toggle($model.removeFillers) }
                row(t("붙인 뒤 Enter까지 누르기", "Press Return after pasting"),
                    t("켜면 읽어 볼 틈 없이 바로 전송돼요. 잘못 알아들은 글도 그대로 나가요.",
                      "Sends right away, before you can read it, including any mistakes.")) { toggle($model.pressEnter) }
                heading(t("앱", "App"))
                row(t("화면 언어", "App language"), t("정하지 않으면 Mac 언어를 따라요.", "Follows your Mac unless you choose one.")) {
                    picker($model.chosenScreenLanguage) {
                        Text(t("Mac 언어", "Same as Mac")).tag(Language?.none)
                        ForEach(Language.allCases, id: \.self) { Text($0.ownName).tag(Language?.some($0)) }
                    }
                }
                row(t("화면 색", "Appearance"), t("막대와 이 창에 바로 적용돼요.", "Applies to the bar and this window.")) {
                    picker($model.theme) { ForEach(Theme.allCases, id: \.self) { Text($0.name).tag($0) } }
                }
                row(t("로그인할 때 켜기", "Open at login"), loginDetail) {
                    if model.loginItem == .needsApproval {
                        Button(t("설정 열기", "Open Settings"), action: model.openLoginSettings).buttonStyle(SoftButton())
                    }
                    toggle(Binding(get: { model.loginItem == .on || model.loginItem == .needsApproval }, set: { model.setLoginItem($0) }))
                }
                row(t("새 버전이 나오면 알리기", "Tell me about new versions"),
                    t("하루에 한 번까지 GitHub에서 버전 번호만 읽어요. 말한 것은 보내지 않아요.",
                      "Reads only the latest version number from GitHub, at most once a day.")) { toggle($model.checkUpdates) }
                row(t("의견 보내기", "Send feedback"),
                    t("브라우저로 GitHub를 열어요. 거기 적은 글은 누구나 볼 수 있어요. 앱은 아무것도 붙이거나 보내지 않아요.",
                      "Opens GitHub in your browser. What you post there is public. The app adds and sends nothing.")) {
                    Button(t("GitHub 열기", "Open GitHub"), action: model.openFeedback).buttonStyle(SoftButton())
                }
                HStack {
                    small("\(Brand.name) \(Brand.version)")
                    Spacer()
                    Button(t("오픈소스 고지", "Open source notices"), action: model.showLicenses)
                        .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(look.soft).underline()
                }
                .padding(.top, 8)
            }
        }
    }

    private var modelDetail: String {
        guard model.canChangeModel else { return t("녹음하거나 받아쓰는 중에는 바꿀 수 없어요.", "You can change this once recording and transcribing are done.") }
        let memory = model.speechModel.memory
        return t("속삭임은 고사양 모델이 더 잘 알아들어요.\n", "The best model understands whispers better.\n")
            + (model.modelOpen ? t("메모리 약 \(memory) 쓰는 중. 5분 안 쓰면 내려요.", "Using about \(memory) of memory. Unloads after 5 idle minutes.")
                : t("지금은 내려가 있어요. 열리면 메모리 약 \(memory).", "Not loaded now. Uses about \(memory) of memory when it is."))
    }

    private var loginDetail: String {
        switch model.loginItem {
        case .off, .on: t("Mac을 켜면 메뉴 막대에 저절로 떠요.", "Starts in the menu bar when you log in.")
        case .needsApproval: t("macOS가 막아 두었어요. 시스템 설정의 로그인 항목에서 켜 주세요.", "macOS is blocking it. Turn it on under Login Items in System Settings.")
        case .failed(let reason): t("바꾸지 못했어요: ", "Could not change it: ") + reason
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .bold)).foregroundStyle(look.soft).padding(.leading, 4).padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func picker<Value: Hashable>(_ value: Binding<Value>, @ViewBuilder options: () -> some View) -> some View {
        Picker("", selection: value, content: options).labelsHidden().frame(maxWidth: 190, alignment: .trailing).fixedSize(horizontal: true, vertical: true)
    }

    private func toggle(_ value: Binding<Bool>) -> some View {
        Toggle("", isOn: value).toggleStyle(.switch).labelsHidden().tint(look.good)
    }

    private func row(_ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .semibold))
                small(detail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .modifier(Card(look: look, vertical: 9))
    }
}

private struct Card: ViewModifier {
    var look: Look
    var vertical: CGFloat = 12
    func body(content: Content) -> some View {
        content.padding(.horizontal, 14).padding(.vertical, vertical)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(look.card))
    }
}
