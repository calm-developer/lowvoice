import AppKit

// ./build.sh test-model : 모델 고르기와 저장을 본다. 화면, 마이크, 인터넷을 쓰지 않는다.
// 설정은 이 시험 도구의 것이라 앱 설정을 건드리지 않는다.
_ = NSApplication.shared      // 화면 색 설정이 찾는다. 창은 띄우지 않는다
var failures = 0
func check(_ ok: Bool, _ name: String) { if !ok { failures += 1 }; print(ok ? "통과" : "실패", name) }

let store = UserDefaults.standard, key = "speechModel"
guard Bundle.main.bundleIdentifier == nil else { print("앱 안에서는 돌리지 않는다"); exit(1) }
defer { store.removeObject(forKey: key) }
func fresh() -> ViewModel { let m = ViewModel(); m.loadSettings(); return m }

store.removeObject(forKey: key)
check(fresh().speechModel == .high, "저장된 값이 없으면(옛 설정) 고사양")
store.set("huge", forKey: key)
check(fresh().speechModel == .high, "모르는 값이면 고사양")

store.removeObject(forKey: key)
var m = fresh(), changes = 0
m.modelChanged = { changes += 1 }
m.choose(model: .high)
check(changes == 0 && store.object(forKey: key) == nil, "같은 것을 고르면 아무 일도 없음")
m.choose(model: .light)
check(changes == 1 && m.speechModel == .light && fresh().speechModel == .light, "고른 것이 저장되고 다시 켜도 남음")

func blocked(_ name: String, _ set: (ViewModel) -> Void) {
    let m = fresh()
    set(m)
    m.choose(model: m.otherModel)
    check(!m.canChangeModel && m.speechModel == .light && Settings.speechModel == .light, "\(name)에는 못 바꿈")
}
blocked("녹음 중") { $0.phase = .recording }
blocked("받아쓰는 중") { $0.phase = .transcribing }
blocked("내려받는 중") { $0.download = .running(done: 1) }
blocked("받은 파일 확인 중") { $0.download = .checking }
for (name, state) in [("멈춘 뒤", DownloadState.idle(done: 1)), ("실패한 뒤", .failed("x", done: 1)), ("다 받은 뒤", .finished)] {
    let m = fresh()
    m.download = state
    check(m.canChangeModel, "내려받기를 \(name)에는 바꿀 수 있음")
}
m = fresh()
m.phase = .pasted
m.choose(model: .high)
check(m.speechModel == .high && Settings.speechModel == .high, "고사양으로 되돌리기")

let files = SpeechModel.allCases.map(\.file)
check(Set(files.map(\.name)).count == 2 && Set(files.map(\.sha256)).count == 2, "두 모델은 파일 이름과 해시가 다름")
for f in files {
    check(f.url.absoluteString.hasSuffix("/resolve/\(f.commit)/\(f.name)") && f.commit.count == 40 && f.sha256.count == 64, "\(f.name) 주소가 커밋에 고정됨")
}

// 받아 둔 모델이 둘 다 있으면 한 자리에서 번갈아 열어 본다. 없으면 건너뛴다.
if files.allSatisfy({ $0.find() != nil }) {
    let slot = EngineSlot()
    do {
        for wanted in [SpeechModel.high, .light, .high, .light] {
            weak let old = slot.engine
            let new = try slot.open(wanted)
            check(old == nil && slot.engine === new, "\(wanted.rawValue) 열기, 앞의 것은 내려감")
            _ = try new.transcribe([Float](repeating: 0, count: 16000), language: "ko")
            let again = try slot.open(wanted)
            check(again === new, "\(wanted.rawValue) 다시 부르면 그대로 씀")
        }
    } catch { check(false, "엔진 바꾸기: \(error.localizedDescription)") }
    slot.close()
    check(slot.engine == nil, "내리기")
} else { print("건너뜀 엔진 바꾸기: 두 모델이 다 있지 않음") }

store.removeObject(forKey: key)
print(failures == 0 ? "모델 시험 통과" : "\(failures)개 실패")
exit(failures == 0 ? 0 : 1)
