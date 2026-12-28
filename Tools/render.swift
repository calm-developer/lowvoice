import AppKit
import SwiftUI

// ./build.sh render : 문서 그림(docs/images)과 앱 아이콘을 그리고, 글자 대비를 잰다.
// 화면에 창을 띄우지 않고, 녹음도 하지 않는다. 글은 모두 지어낸 예시다.
// 창 뒤가 비치는 유리는 화면에 떠 있어야 보여서, 여기서는 그 위의 바탕색까지만 그려진다.

func bars(_ scale: Float) -> [Float] {
    (0..<ViewModel.barCount).map { i in
        let x = Float(i)
        return scale * (0.12 + 0.8 * abs(sin(x * 0.9) * cos(x * 0.37)))
    }
}

func pill(_ phase: Phase, _ guide: Guide = .good, _ title: String = "", _ detail: String = "", pasteAllowed: Bool = true) -> some View {
    let m = ViewModel()
    m.phase = phase; m.guide = guide; m.bars = bars(guide == .good ? 1 : guide == .closer ? 0.4 : 0.08); m.seconds = guide == .waiting ? 1 : 7
    m.title = title; m.detail = detail; m.pasteAllowed = pasteAllowed
    return Pill(model: m).compositingGroup().shadow(color: .black.opacity(0.28), radius: 14, y: -6)   // 실제 앱에서는 창 그림자. cacheDisplay 는 그림자 방향을 뒤집어 그린다
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])

func bitmap<V: View>(_ view: V, light: Bool = true) -> NSBitmapImageRep {
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(origin: .zero, size: host.fittingSize)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.contentView = host
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * 2), pixelsHigh: Int(host.bounds.height * 2),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = host.bounds.size
    host.cacheDisplay(in: host.bounds, to: image)
    return image
}

func save(_ image: NSBitmapImageRep, _ path: String) {
    try! image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(path))
}

/// 말풍선 속의 작은 소리
struct Bubble: Shape {
    func path(in r: CGRect) -> Path {
        let body = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.85)
        var tail = Path()
        tail.move(to: CGPoint(x: r.minX + r.width * 0.2, y: body.maxY - r.height * 0.12))
        tail.addLine(to: CGPoint(x: r.minX + r.width * 0.18, y: r.maxY))
        tail.addLine(to: CGPoint(x: r.minX + r.width * 0.48, y: body.maxY - r.height * 0.02))
        tail.closeSubpath()
        return Path(roundedRect: body, cornerRadius: body.height * 0.46, style: .continuous).union(tail)
    }
}

struct Icon: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.185, style: .continuous)
                .fill(LinearGradient(colors: [Look.rgb(0x8EC5FF), Look.rgb(0x3B74E8)], startPoint: .top, endPoint: .bottom))
            Bubble().fill(.white.opacity(0.3)).overlay(Bubble().stroke(.white.opacity(0.95), lineWidth: size * 0.018))
                .frame(width: size * 0.56, height: size * 0.5)
            HStack(spacing: size * 0.04) {
                ForEach([0.09, 0.2, 0.13], id: \.self) { Capsule().fill(.white).frame(width: size * 0.052, height: size * $0) }
            }
            .offset(y: -size * 0.035)
        }
        .frame(width: size * 0.82, height: size * 0.82)
        .compositingGroup().shadow(color: .black.opacity(0.25), radius: size * 0.02, y: -size * 0.012)   // 위와 같은 까닭으로 음수
        .frame(width: size, height: size)
    }
}

// MARK: 글자 대비 (WCAG, 글자 4.5 이상, 표시 3 이상)

typealias RGBA = [Double]
func rgba(_ c: Color) -> RGBA { let n = NSColor(c).usingColorSpace(.sRGB)!; return [n.redComponent, n.greenComponent, n.blueComponent, n.alphaComponent] }
func over(_ top: Color, _ under: RGBA) -> RGBA { let a = rgba(top); return (0..<3).map { a[$0] * a[3] + under[$0] * (1 - a[3]) } + [1] }
func luminance(_ c: RGBA) -> Double { zip(c, [0.2126, 0.7152, 0.0722]).map { v, w in w * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) }.reduce(0, +) }
func contrast(_ text: Color, _ back: RGBA) -> Double { let a = luminance(over(text, back)), b = luminance(back); return (max(a, b) + 0.05) / (min(a, b) + 0.05) }

func measure() {
    for look in [Look(.light), Look(.dark)] {
        // 막대는 뒤가 새까맣거나 새하얄 때, 창은 바탕 그림에서 가장 불리한 색일 때
        let pill = [[0.0, 0, 0, 1], [1.0, 1, 1, 1]].map { over(look.tint.opacity(GlassCapsule.tintOpacity), $0) }
        let sky = (look.light ? [0xA3C6F6, 0xE7E2F8] : [0x1F4478, 0x4A3F78, 0x1B2740]).map { rgba(Look.rgb($0)) }
        let cards = sky + sky.map { over(look.card, $0) }
        for (place, backs) in [("막대", pill), ("창", cards)] {
            let worst = { (c: Color) in String(format: "%.1f", backs.map { contrast(c, $0) }.min()!) }
            print(look.light ? "밝음" : "어두움", place, "글자", worst(look.ink), "작은 글자", worst(look.soft), "좋아요", worst(look.good), "더 가까이", worst(look.warn))
        }
        print(look.light ? "밝음" : "어두움", "강조 단추", String(format: "%.1f", contrast(look.onAccent, rgba(look.good))))
    }
}

_ = NSApplication.shared
measure()
for language in Language.allCases {
    Settings.chosenScreenLanguage = language   // 이 도구의 설정에만 저장된다
    let code = language.rawValue
    let text = t("어제 만든 화면에서 버튼 글자만 조금 키워 줘. 나머지는 그대로 두고.", "Make the button text a bit bigger and leave everything else as it is.")
    for light in [true, false] {
        let end = light ? "\(code).png" : "\(code).dark.png"
        func shoot(_ view: some View, _ name: String) { save(bitmap(view, light: light), "\(name).\(end)") }
        shoot(VStack(spacing: 14) {
            pill(.recording, .waiting)
            pill(.recording, .closer)
            pill(.recording, .good)
            pill(.transcribing, .good, t("받아쓰는 중", "Transcribing"))
            pill(.pasted, .good, t("Terminal에 붙였어요", "Pasted into Terminal"), text)
            pill(.failed, .good, t("소리가 안 들어왔어요", "Nothing was heard"),
                 t("마이크를 입꼬리 바로 옆에 두고 다시 해 보세요", "Hold the mic right by the corner of your mouth"))
            pill(.copied, .good, t("말하는 동안 창이 바뀌었어요", "You switched windows"),
                 t("복사해 두었어요. ⌘V를 누르세요", "Your text was copied. Press ⌘V"))
            pill(.copied, .good, t("붙여넣기 허용이 꺼져 있어요", "Pasting is not allowed yet"),
                 t("복사해 두었어요. ⌘V를 누르세요", "Your text was copied. Press ⌘V"), pasteAllowed: false)
        }.padding(28).background(Color(white: light ? 0.82 : 0.2)), "pill")

        let m = ViewModel()
        m.shortcut = "⌥D"; m.speechLanguage = language
        m.modelFound = false; m.microphoneAllowed = false; m.pasteAllowed = false
        shoot(MainWindow(model: m), "setup")
        m.download = .running(done: 912_000_000)
        m.microphoneAllowed = true
        shoot(MainWindow(model: m), "download")
        m.download = .failed(t("인터넷이 끊겼어요. 받은 데까지는 남아 있어요. ", "The connection dropped. What you have so far is kept. "), done: 912_000_000)
        shoot(MainWindow(model: m), "download-failed")
        m.download = .idle(done: 0)
        m.choose(model: .light)       // 고사양이 있는데 가벼운 모델을 고른 때
        m.otherModelFound = true
        shoot(MainWindow(model: m), "download-light")
        m.choose(model: .high)
        m.modelFound = true
        shoot(MainWindow(model: m), "paste-left")
        m.pasteAllowed = true
        shoot(MainWindow(model: m), "ready")
        m.remember(t("네, 그 방향으로 진행해 주세요.", "Yes, go ahead with that."))
        m.remember(t("지금 고친 파일 목록을 보여 주고, 시험을 돌린 다음에 실패한 것만 따로 정리해 줘. 고치는 것은 내가 보고 나서 정할게. 끝나면 짧게 알려 줘. 급한 것부터 순서대로 적어 주면 좋겠어.",
                     "Show me the files you changed, run the tests, and list only the ones that failed. I will decide what to fix after I have looked at them. Keep it short and put the urgent ones first please."))
        m.remember(text)
        shoot(MainWindow(model: m), "recent")
        m.replacements = [Replacement(from: t("클로드 코도", "cloud code"), to: t("클로드 코드", "Claude Code")),
                          Replacement(from: t("깃 허브", "get hub"), to: "GitHub")]
        shoot(MainWindow(model: m, tab: .words), "words")
        m.modelOpen = true
        m.microphones = [Microphone(id: "a", name: "USB-C Earphones", device: 1)]
        m.choose(microphone: "a")
        shoot(MainWindow(model: m, tab: .settings), "settings")
        shoot(MainWindow(height: 1140, model: m, tab: .settings), "settings-all")
        m.choose(model: .light)
        m.phase = .recording          // 녹음 중에는 고르는 칸이 잠긴다
        shoot(MainWindow(height: 1140, model: m, tab: .settings), "settings-locked")
    }
}
save(bitmap(Icon(size: 512)), "icon.png")
