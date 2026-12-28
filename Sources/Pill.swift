import AppKit
import SwiftUI

/// 화면 아래에 뜨는 막대. 녹음을 시작하면 나오고 글을 붙이면 사라진다.
struct Pill: View {
    static let size = CGSize(width: 440, height: 76)
    @ObservedObject var model: ViewModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    private var look: Look { Look(scheme) }

    var body: some View {
        HStack(spacing: 14) { content }
            .padding(.leading, 22).padding(.trailing, 18)
            .frame(width: Self.size.width, height: Self.size.height)
            .background(GlassCapsule())
            .animation(still ? nil : .easeOut(duration: 0.18), value: model.face)
            .animation(still ? nil : .easeOut(duration: 0.18), value: model.guide)
    }

    @ViewBuilder private var content: some View {
        switch model.face {
        case .idle: EmptyView()
        case .recording:
            let color = look.color(model.guide)
            icon(model.guide == .closer ? "arrow.right.to.line.circle.fill" : "mic.circle.fill", color)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.guide.text).font(.system(size: 18, weight: .semibold)).foregroundStyle(look.ink)
                if !model.microphoneNote.isEmpty {
                    Text(model.microphoneNote).font(.system(size: 11, weight: .medium)).foregroundStyle(look.soft)
                }
            }
            .fixedSize()
            Bars(values: model.bars, color: color).frame(minWidth: 100, maxWidth: .infinity)
            Text(String(format: "%d:%02d", model.seconds / 60, model.seconds % 60))
                .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(look.soft)
            HStack(spacing: 8) {
                round("checkmark", t("끝내고 붙이기", "Finish and paste"), action: model.toggle)
                round("xmark", t("취소 (Esc)", "Cancel (Esc)"), action: model.cancel)
            }
        case .transcribing:
            Ring(color: look.ink)
            words
            round("xmark", t("취소 (Esc)", "Cancel (Esc)"), action: model.cancel)
        case .pasted:
            icon("checkmark.circle.fill", look.good)
            words
        case .copied:
            icon("doc.on.clipboard.fill", look.warn)
            words
            if !model.pasteAllowed {
                Button(t("허용하기", "Allow"), action: model.askPermissions).buttonStyle(SoftButton())
            }
            round("xmark", t("닫기", "Close"), action: model.cancel)
        case .failed:
            icon("exclamationmark.circle.fill", look.warn)
            words
            round("xmark", t("닫기", "Close"), action: model.cancel)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(model.title).font(.system(size: 17, weight: .bold)).foregroundStyle(look.ink)
            if !model.detail.isEmpty {
                Text(model.detail).font(.system(size: 13)).foregroundStyle(look.soft)
            }
        }
        .lineLimit(1).truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 26)).foregroundStyle(color).accessibilityHidden(true)
    }

    private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(look.ink)
                .frame(width: 30, height: 30).background(Circle().fill(look.ink.opacity(0.12))).contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

/// 소리 크기. 오래된 것일수록 흐리다.
private struct Bars: View {
    var values: [Float]
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(values.indices, id: \.self) { i in
                Capsule().fill(color.opacity(0.35 + 0.65 * Double(i) / Double(values.count)))
                    .frame(minWidth: 2, maxWidth: 3.5).frame(height: 4 + 34 * CGFloat(values[i]))
            }
        }
        .frame(height: 40)
        .animation(still ? nil : .linear(duration: 0.1), value: values)
        .accessibilityHidden(true)
    }
}

/// 받아쓰는 동안 도는 고리. 동작 줄이기를 켜면 멈춰 있다.
private struct Ring: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(paused: still)) { time in
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: 3)
                Circle().trim(from: 0, to: 0.3).stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(still ? -90 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
            }
        }
        .frame(width: 22, height: 22).accessibilityHidden(true)
    }
}

/// 막대가 들어 있는 창. 앞 앱의 입력칸에서 초점을 가져오지 않는다.
final class PillWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private var leaving = true

    init(model: ViewModel) {
        super.init(contentRect: NSRect(origin: .zero, size: Pill.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        contentView = NSHostingView(rootView: Pill(model: model))
    }

    /// 이미 떠 있으면 자리를 지킨다. 사라지는 중이면 다시 올라온다.
    func appear(at place: NSPoint) {
        guard leaving else { return }
        leaving = false
        ignoresMouseEvents = false
        if !isVisible {
            alphaValue = 0
            setFrameOrigin(NSPoint(x: place.x, y: place.y - 14))
            orderFrontRegardless()
        }
        move(to: place, alpha: 1, seconds: 0.22)
    }

    func leave() {
        guard !leaving else { return }
        leaving = true
        ignoresMouseEvents = true             // 사라지는 막대의 단추가 눌리지 않게
        move(to: NSPoint(x: frame.minX, y: frame.minY - 10), alpha: 0, seconds: 0.2) { [weak self] in
            if let self, self.leaving { self.orderOut(nil) }
        }
    }

    private func move(to place: NSPoint, alpha: CGFloat, seconds: Double, then done: @escaping () -> Void = {}) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = still ? 0 : seconds
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = alpha
            animator().setFrame(NSRect(origin: place, size: frame.size), display: true)
        }, completionHandler: done)
    }
}
