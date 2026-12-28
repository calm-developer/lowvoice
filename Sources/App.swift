import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = ViewModel()
    private let queue = DispatchQueue(label: "engine", qos: .userInitiated)
    private let slot = EngineSlot()      // queue 에서만 열고 내린다
    private weak var running: Engine?    // 메인에서 취소할 때만 쓴다. 강하게 잡으면 끌 때 엔진이 안 닫힌다
    private var recorder: Recorder?
    private var target: NSRunningApplication?
    private var hotKey: HotKey?, escape: HotKey?
    private var shortcut: Shortcut?
    private var hold: HoldWatch?, holdStart: Date?   // 누르고 있는 동안만 녹음할 때
    private let shortestHold = 0.3, holdTail = 0.2
    private var pill: PillWindow!
    private var window: NSWindow?
    private var status: NSStatusItem!
    private var job = 0                  // 취소하면 올려서 늦게 온 결과를 버린다
    private var hideTimer: Timer?, idleTimer: Timer?, permissionTimer: Timer?
    private var keyMonitor: Any?
    private var downloader: Downloader!
    private let maximumSeconds = 300
    private let idleSeconds: Double
    private let demo: String?

    /// demo: 마이크 대신 파일을 실제 속도로 흘려 확인한다. 클립보드와 다른 앱, 권한은 건드리지 않는다.
    init(demo: String?, idleSeconds: Double) { self.demo = demo; self.idleSeconds = idleSeconds }

    func applicationDidFinishLaunching(_: Notification) {
        model.toggle = { [weak self] in self?.toggle() }
        model.cancel = { [weak self] in self?.cancel() }
        model.askPermissions = { [weak self] in self?.askPermissions() }
        model.copyEntry = { [weak self] in self?.copy($0) }
        model.changeShortcut = { [weak self] in self?.captureShortcut() }
        model.languageChanged = { [weak self] in self?.makeMenu(); self?.window?.title = Brand.name }
        model.showLicenses = {
            if let url = Bundle.main.url(forResource: "THIRD_PARTY", withExtension: "txt") { NSWorkspace.shared.open(url) }
        }
        model.setLoginItem = { [weak self] in self?.setLoginItem($0) }
        model.openLoginSettings = { SMAppService.openSystemSettingsLoginItems() }
        model.checkUpdatesChanged = { [weak self] in self?.checkForUpdate() }
        model.openReleases = { [weak self] in self?.openReleases() }
        model.openFeedback = { NSWorkspace.shared.open(URL(string: "https://github.com/\(Brand.repo)/issues/new/choose")!) }
        model.loadSettings()
        prepareDownloader()
        model.modelChanged = { [weak self] in self?.modelChanged() }
        model.startDownload = { [weak self] in self?.downloader.start() }
        model.pauseDownload = { [weak self] in self?.downloader.pause() }
        pill = PillWindow(model: model)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setStatusIcon("waveform")
        makeMenu()
        if let demo { warmUp(); return runDemo(demo) }
        registerShortcut()
        refreshPermissions()
        model.microphones = Microphone.all()
        Microphone.onChange { [weak self] in self?.model.microphones = Microphone.all() }
        checkForUpdate()
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkForUpdate() }
        if model.modelFound { warmUp() }
        if !model.ready || model.shortcut.isEmpty { openWindow() }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool { openWindow(); return false }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        job += 1
        _ = recorder?.stop()
        running?.cancel()
        queue.sync { slot.close() }      // 엔진을 닫지 않고 끝내면 Metal 정리에서 죽는다
        return .terminateNow
    }

    // MARK: 창과 메뉴

    private func makeMenu() {
        let menu = NSMenu()
        for (title, action) in [(t("녹음 시작 / 끝", "Start / stop recording"), #selector(toggle)),
                                (t("최근 글과 설정…", "Recent texts and settings…"), #selector(openWindow)),
                                (t("\(Brand.name) 종료", "Quit \(Brand.name)"), #selector(quit))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        if let version = model.newVersion {
            menu.insertItem(withTitle: t("새 버전 \(version) 보기…", "See new version \(version)…"), action: #selector(openReleases), keyEquivalent: "", at: 2).target = self
        }
        status.menu = menu

        // 메뉴 막대 앱은 편집 메뉴가 없으면 입력칸에서 ⌘C, ⌘V가 듣지 않는다.
        let edit = NSMenu(title: t("편집", "Edit"))
        for (title, action, key) in [(t("실행 취소", "Undo"), Selector(("undo:")), "z"), (t("오려두기", "Cut"), #selector(NSText.cut(_:)), "x"),
                                     (t("복사", "Copy"), #selector(NSText.copy(_:)), "c"), (t("붙여넣기", "Paste"), #selector(NSText.paste(_:)), "v"),
                                     (t("전체 선택", "Select All"), #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let window = NSMenu(title: t("윈도우", "Window"))
        window.addItem(withTitle: t("닫기", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        for submenu in [NSMenu(), edit, window] { main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = submenu }
        NSApp.mainMenu = main
    }

    private func setStatusIcon(_ symbol: String) {
        status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: Brand.name)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: MainWindow.size),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = Brand.name
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: MainWindow(model: model))
            w.setContentSize(NSSize(width: MainWindow.size.width, height: MainWindow.size.height + w.frame.height - w.contentLayoutRect.height))
            w.delegate = self
            w.center()
            window = w
        }
        refreshPermissions()
        refreshLoginItem()
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshPermissions() }
        if CommandLine.arguments.contains("--background") { return window!.orderFrontRegardless() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_: Notification) {
        permissionTimer?.invalidate()
        endCapture()
    }

    private func show(_ phase: Phase, _ title: String = "", _ detail: String = "", hideAfter: Double? = nil) {
        hideTimer?.invalidate()
        if phase != .idle {               // 사라지는 동안에는 마지막 글을 그대로 둔다
            model.title = title
            model.detail = detail
        }
        model.phase = phase
        setStatusIcon(phase == .recording ? "waveform.circle.fill" : "waveform")
        guard phase != .idle else { return pill.leave() }
        // 마우스가 있는 화면의 아래 가운데
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            pill.appear(at: NSPoint(x: area.midX - Pill.size.width / 2, y: area.minY + 28))
        }
        if let hideAfter {
            hideTimer = .scheduledTimer(withTimeInterval: hideAfter, repeats: false) { [weak self] _ in self?.show(.idle) }
        }
    }

    // MARK: 권한

    private func refreshPermissions() {
        model.microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        model.pasteAllowed = Paster.allowed
        let found = model.speechModel.file.find() != nil, other = model.otherModel.file.find() != nil
        if model.modelFound != found { model.modelFound = found }
        if model.otherModelFound != other { model.otherModelFound = other }
    }

    /// 마이크를 먼저 묻고, 답한 뒤 붙여넣기를 묻는다. 이미 거절한 마이크는 macOS가 다시 묻지 않아 설정 화면을 연다.
    private func askPermissions() {
        let askPaste = { if !Paster.allowed { Paster.askPermission() } }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: askPaste()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async { self?.refreshPermissions(); askPaste() }
            }
        default:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }

    // MARK: 단축키

    private func registerShortcut() {
        let saved = Settings.shortcut.map { [$0] } ?? []
        for shortcut in saved + Shortcut.candidates where use(shortcut) { return }
        model.shortcutMessage = t("쓸 수 있는 단축키가 없어요. 눌러서 새로 정해 주세요.", "No shortcut is available. Click to choose one.")
    }

    private func use(_ shortcut: Shortcut) -> Bool {
        guard !shortcut.usedBySystem, let key = HotKey(shortcut, released: { [weak self] in self?.shortcutReleased() }, action: { [weak self] in self?.shortcutPressed() }) else { return false }
        hotKey = key
        self.shortcut = shortcut
        model.shortcut = shortcut.name
        return true
    }

    private func captureShortcut() {
        if model.capturingShortcut { return endCapture() }
        guard recorder == nil else { return }
        hotKey = nil                      // 지금 단축키를 다시 눌러도 녹음이 시작되지 않게
        model.capturingShortcut = true
        model.shortcutMessage = t("Control, Option, Command 중 하나와 함께 누르세요. Esc는 그만두기.",
                                   "Use Control, Option or Command with a key. Esc to cancel.")
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.captured(event)
            return nil
        }
    }

    private func captured(_ event: NSEvent) {
        if event.keyCode == 53 { return endCapture() }
        guard let shortcut = Shortcut(event) else { return }
        guard use(shortcut) else {
            model.shortcutMessage = t("\(shortcut.name)는 이미 쓰이고 있어요. 다른 키를 눌러 보세요.",
                                       "\(shortcut.name) is already taken. Try another.")
            return
        }
        Settings.shortcut = shortcut
        endCapture()
    }

    private func endCapture() {
        guard model.capturingShortcut else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        model.capturingShortcut = false
        model.shortcutMessage = ""
        if hotKey == nil { registerShortcut() }
    }

    // MARK: 마이크, 로그인할 때 켜기, 새 판

    private func refreshLoginItem() {
        switch SMAppService.mainApp.status {
        case .enabled: model.loginItem = .on
        case .requiresApproval: model.loginItem = .needsApproval
        default: model.loginItem = .off
        }
    }

    /// 사용자가 스위치를 눌렀을 때만 부른다.
    private func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refreshLoginItem()
        } catch {
            refreshLoginItem()
            if model.loginItem != .needsApproval { model.loginItem = .failed(error.localizedDescription) }
        }
    }

    private func checkForUpdate() {
        guard Settings.checkUpdates, !Brand.repo.isEmpty else {
            if model.newVersion != nil { model.newVersion = nil; makeMenu() }
            return
        }
        if Settings.lastUpdateCheck == nil { Settings.lastUpdateCheck = Date() }
        guard UpdateCheck.due(last: Settings.lastUpdateCheck) else { return }
        Settings.lastUpdateCheck = Date()       // 실패해도 하루에 한 번만 묻는다
        UpdateCheck.latestTag(repo: Brand.repo, agent: Brand.slug) { [weak self] tag in
            guard let self, Settings.checkUpdates, let tag else { return }
            self.model.newVersion = UpdateCheck.newer(tag, than: Brand.version)
            self.makeMenu()
        }
    }

    @objc private func openReleases() {
        NSWorkspace.shared.open(URL(string: "https://github.com/\(Brand.repo)/releases/latest")!)
    }

    // MARK: 녹음 → 받아쓰기 → 붙이기

    private func shortcutPressed() {
        guard model.holdToTalk, recorder == nil, model.phase != .transcribing, let shortcut else { return toggle() }
        holdStart = Date()
        begin()
        guard recorder != nil else { return holdStart = nil }
        hold = HoldWatch(isDown: { shortcut.isDown }, released: { [weak self] in self?.shortcutReleased() })
    }

    private func shortcutReleased() {
        guard let start = holdStart, let current = recorder else { return }
        endHold()
        if Date().timeIntervalSince(start) < shortestHold {
            cancel()
            return show(.failed, t("너무 짧게 눌렀어요", "That was too short"),
                        t("누르고 있는 동안 말하고, 다 말하면 떼세요", "Keep holding while you talk, then let go"), hideAfter: 3)
        }
        // 말끝에 바로 떼도 마지막 소리가 잘리지 않게 조금 더 듣는다
        DispatchQueue.main.asyncAfter(deadline: .now() + holdTail) { [weak self] in
            if let self, self.recorder === current { self.finish() }
        }
    }

    private func endHold() { hold = nil; holdStart = nil }

    @objc private func toggle() {
        if recorder != nil { finish() } else if model.phase != .transcribing { begin() }
    }

    private func begin() {
        guard demo == nil else { return }
        target = NSWorkspace.shared.frontmostApplication
        refreshPermissions()
        guard model.canRecord else { return openWindow() }
        warmUp()
        let recorder = Recorder()
        model.microphones = Microphone.all()
        model.microphoneNote = model.microphoneMissing ? t("고른 마이크가 없어 기본으로", "Using the Mac’s mic") : ""
        do {
            try recorder.start(device: model.usableMicrophone?.device, onUpdate: { [weak self] in self?.update($0) },
                               onInterrupted: { [weak self] in self?.finish() })
        } catch { return show(.failed, t("녹음하지 못했어요", "Could not record"), error.localizedDescription, hideAfter: 5) }
        self.recorder = recorder
        startScreen()
    }

    private func startScreen() {
        model.bars = Array(repeating: 0, count: ViewModel.barCount)
        model.guide = .waiting
        model.seconds = 0
        show(.recording)
        if demo == nil {
            // 단축키를 누른 채로 Esc를 누르면 보조 키가 함께 온다
            let held = holdStart == nil ? 0 : shortcut?.modifiers ?? 0
            escape = HotKey(Shortcut(key: Shortcut.escape.key, modifiers: held)) { [weak self] in self?.cancel() }
        }
    }

    private func update(_ meter: Meter) {
        guard model.phase == .recording else { return }
        let heights = meter.levels.suffix(ViewModel.barCount).map { min(1, max(0, ($0 - meter.room - 4) / 40)) }
        model.bars = Array(repeating: 0, count: ViewModel.barCount - heights.count) + heights
        model.guide = meter.guide
        model.seconds = meter.levels.count / 10
        if model.seconds >= maximumSeconds { finish() }
    }

    private func finish() {
        guard let recorder else { return }
        endHold()
        self.recorder = nil
        let (pcm, meter) = recorder.stop()
        transcribe(pcm, meter)
    }

    private func cancel() {
        job += 1
        endHold()
        _ = recorder?.stop()
        recorder = nil
        running?.cancel()
        escape = nil
        show(.idle)
        scheduleUnload()
    }

    private func transcribe(_ pcm: [Float], _ meter: Meter) {
        guard meter.heardSomething else {
            escape = nil
            scheduleUnload()
            return show(.failed, t("소리가 안 들어왔어요", "Nothing was heard"),
                        t("마이크를 입꼬리 바로 옆에 두고 다시 해 보세요", "Hold the mic right by the corner of your mouth"), hideAfter: 5)
        }
        job += 1
        let mine = job
        show(.transcribing, t("받아쓰는 중", "Transcribing"),
             model.modelOpen ? "" : t("모델을 여는 중이라 몇 초 걸려요", "Loading the model, a few seconds"))
        let language = Settings.speechLanguage.rawValue
        queue.async { [weak self] in
            guard let self, DispatchQueue.main.sync(execute: { self.job == mine }) else { return }
            let result = Result { try self.openEngine().listen(pcm, meter, language: language) }
            DispatchQueue.main.async { if self.job == mine { self.deliver(result) } }
        }
    }

    private func deliver(_ result: Result<String, Error>) {
        escape = nil
        scheduleUnload()
        switch result {
        case .failure(let error): show(.failed, t("받아쓰지 못했어요", "Could not transcribe"), error.localizedDescription, hideAfter: 6)
        case .success(let text) where text.isEmpty:
            show(.failed, t("글로 바꾸지 못했어요", "Could not make out any words"),
                 t("조금 더 가까이에서 다시 해 보세요", "Try again a little closer"), hideAfter: 5)
        case .success(let heard):
            let text = TextRules.apply(heard, removeFillers: Settings.removeFillers, replacements: Settings.replacements)
            model.remember(text)
            if demo != nil { return show(.pasted, t("시연: 붙이지 않았어요", "Demo: not pasted"), text, hideAfter: 1.8) }
            model.pasteAllowed = Paster.allowed
            guard Paster.copy(text) else {
                return show(.failed, t("복사하지 못했어요", "Could not copy"),
                            t("메뉴의 「최근 글과 설정」에 글이 남아 있어요", "Your text is kept under Recent texts in the menu"), hideAfter: 8)
            }
            let mine = job
            Paster.paste(into: target, pressEnter: Settings.pressEnter) { [weak self] outcome in
                guard let self, self.job == mine, self.recorder == nil else { return }
                switch outcome {
                case .pasted(let app, let sent):
                    self.show(.pasted, sent ? t("\(app)에 붙이고 Enter를 눌렀어요", "Pasted into \(app) and sent")
                        : t("\(app)에 붙였어요", "Pasted into \(app)"), text, hideAfter: 1.8)
                case .copiedOnly(let reason):
                    self.show(.copied, reason, t("복사해 두었어요. ⌘V를 누르세요", "Your text was copied. Press ⌘V"), hideAfter: 10)
                }
            }
        }
    }

    private func copy(_ entry: Entry) {
        guard Paster.copy(entry.text) else { return }
        model.copiedID = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.model.copiedID == entry.id { self?.model.copiedID = nil }
        }
    }

    // MARK: 모델 열고 내리기

    private func warmUp() {
        idleTimer?.invalidate()
        queue.async { [weak self] in _ = try? self?.openEngine() }
        if recorder == nil { scheduleUnload() }
    }

    /// 고른 모델의 엔진. 다른 모델이 열려 있으면 내리고 새로 연다.
    private func openEngine() throws -> Engine {
        defer {
            DispatchQueue.main.async { [weak now = slot.engine] in
                self.running = now
                self.model.modelOpen = now != nil
            }
        }
        return try slot.open(Settings.speechModel)
    }

    private func prepareDownloader() {
        let choice = model.speechModel
        downloader = Downloader(file: choice.file, folder: ModelFile.folder) { [weak self] state in
            guard let self, self.model.speechModel == choice else { return }   // 바꾸기 전 모델의 늦은 소식
            self.model.download = state
            if state == .finished { self.refreshPermissions(); self.warmUp() }
        }
        model.download = .idle(done: downloader.partialSize)
    }

    /// 설정에서 다른 모델을 골랐을 때. 받아 둔 파일은 지우지 않는다.
    private func modelChanged() {
        downloader.pause()
        prepareDownloader()
        refreshPermissions()
        model.modelOpen = false
        warmUp()        // 파일이 없으면 열려 있던 것만 내려간다
    }

    private func scheduleUnload() {
        idleTimer?.invalidate()
        idleTimer = .scheduledTimer(withTimeInterval: idleSeconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            guard self.recorder == nil, self.model.phase != .transcribing else { return self.scheduleUnload() }
            self.model.modelOpen = false
            self.queue.async { self.slot.close() }
        }
    }

    // MARK: 시연

    private func runDemo(_ path: String) {
        guard let pcm = try? loadAudio(path) else { return show(.failed, t("파일을 읽지 못했어요", "Could not read the file")) }
        startScreen()
        var meter = Meter(), at = 0
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let end = min(at + 800, pcm.count)
            meter.push(Array(pcm[at..<end]))
            at = end
            self.update(meter)
            if at == pcm.count { timer.invalidate(); self.transcribe(pcm, meter) }
        }
    }
}
