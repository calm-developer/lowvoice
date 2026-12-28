import AppKit

// 시험용 명령줄
//   --file a.wav b.wav        받아써서 「경로<탭>글」로 출력. 글 손질(말버릇, 바꿀 말)은 하지 않는다
//   --lang ko|en              --file 과 함께, 말하는 언어 (기본 ko)
//   --model high|light        --file 과 함께, 쓸 모델 (기본 high. 설정에서 고른 것과 상관없다)
//   --demo a.wav [--idle 초]   마이크 대신 파일로 화면 확인 (복사, 붙이기 안 함)
//   --background              켤 때 창이 앞 앱의 초점을 가져오지 않음
let arguments = Array(CommandLine.arguments.dropFirst())

func value(_ flag: String) -> String? {
    arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
}

func transcribeFiles(_ paths: [String], language: String, model: String) throws {
    guard let model = SpeechModel(rawValue: model) else { throw AppError(t("--model 은 high 나 light 예요", "--model takes high or light")) }
    guard let url = model.file.find() else { throw AppError(t("모델 파일이 없어요", "The model file is missing")) }
    var start = Date()
    func lap() -> String { defer { start = Date() }; return String(format: "%.2fs", -start.timeIntervalSinceNow) }
    let engine = try Engine(model: url)
    fputs("load \(lap())\n", stderr)
    for path in paths {
        let pcm = try loadAudio(path)
        var meter = Meter()
        meter.push(pcm)
        guard meter.heardSomething else { print("\(path)\t"); fputs("silent: \(path)\n", stderr); continue }
        start = Date()
        let text = try engine.listen(pcm, meter, language: language)
        fputs(String(format: "%.1fs audio, ", Double(pcm.count) / engineRate) + lap() + "\n", stderr)
        print("\(path)\t\(text)")
    }
}

if let at = arguments.firstIndex(of: "--file") {
    let paths = arguments[(at + 1)...].prefix { !$0.hasPrefix("--") }
    do { try transcribeFiles(Array(paths), language: value("--lang") ?? "ko", model: arguments.contains("--model") ? value("--model") ?? "" : "high") } catch {
        fputs("\(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate(demo: value("--demo"), idleSeconds: value("--idle").flatMap(Double.init) ?? 300)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
