import AppKit
import AVFoundation

// ./build.sh test-mic : 마이크를 실제로 켜서 녹음이 도중에 끊기지 않는지 본다.
// 소리는 저장하지도 받아쓰지도 않고, 들어온 길이와 크기만 찍는다. 마이크 권한이 없으면 묻지 않고 끝낸다.
guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { print("마이크 권한이 없어 시험하지 못함"); exit(2) }

var failures = 0
func check(_ ok: Bool, _ name: String) { if !ok { failures += 1 }; print(ok ? "통과" : "실패", name) }
func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

/// seconds 동안 듣는다. half 는 절반쯤에 부른다(그 엔진을 넘긴다).
func listen(_ name: String, _ device: AudioDeviceID?, seconds: Double = 2, half: ((AVAudioEngine?) -> Void)? = nil) -> (length: Double, stopped: Int) {
    let recorder = Recorder()
    var stopped = 0, signals = 0, engine: AVAudioEngine?
    let observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) {
        signals += 1; engine = $0.object as? AVAudioEngine
    }
    defer { NotificationCenter.default.removeObserver(observer) }
    do { try recorder.start(device: device, onUpdate: { _ in }, onInterrupted: { stopped += 1 }) } catch {
        print("  시작 실패", name, error.localizedDescription)
        return (0, 1)
    }
    wait(seconds / 2)
    half?(engine)
    wait(seconds / 2)
    let (pcm, meter) = recorder.stop()
    let length = Double(pcm.count) / engineRate
    print(String(format: "  %@: %.2f초 들음, 가장 큰 칸 %.0fdB, 설정 바뀜 신호 %d번, 끝내라는 신호 %d번", name, length, meter.levels.max() ?? -120, signals, stopped))
    wait(0.3)
    return (length, stopped)
}

let microphones = Microphone.all()
for (name, device) in [("Mac 기본", nil)] + microphones.map({ ($0.name, Optional($0.device)) }) {
    let r = listen(name, device)
    check(r.stopped == 0 && r.length > 1.6, "\(name)로 2초 이어 듣기")
}
if let same = microphones.first(where: { $0.device == Microphone.systemDefault }) {
    let r = listen("엔진 멈춤", same.device, seconds: 3) { engine in
        engine?.stop()      // 다른 앱이 샘플레이트를 바꾸면 macOS가 하는 일: 엔진을 멈추고 알린다
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
    }
    check(r.stopped == 0 && r.length > 2.2, "멈춘 뒤 다시 이어 듣기")

    let quiet = listen("신호 없이 멈춤", same.device, seconds: 8) { $0?.stop() }
    check(quiet.stopped == 0 && quiet.length > 4.5, "신호 없이 멈춰도 다시 이어 듣기")

    // 이 시험 안에서만 보이는 가짜 장치를 만들었다가 녹음 중에 없앤다 = 마이크를 뽑은 것
    var fake = AudioDeviceID(0)
    let parts: [String: Any] = [kAudioAggregateDeviceNameKey: "test", kAudioAggregateDeviceUIDKey: "test-\(UUID())",
                                kAudioAggregateDeviceIsPrivateKey: 1, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: same.id]]]
    if AudioHardwareCreateAggregateDevice(parts as CFDictionary, &fake) == noErr {
        wait(0.5)
        let r = listen("장치 사라짐", fake, seconds: 5) { _ in AudioHardwareDestroyAggregateDevice(fake) }
        check(r.stopped >= 1 && r.length > 1.5, "녹음 중에 빠지면 끝내고 그때까지 들은 것을 지킴")
    } else { print("  가짜 장치를 만들지 못해 빠지는 시험은 못 함") }
}
print(failures == 0 ? "마이크 시험 통과" : "\(failures)개 실패")
exit(failures == 0 ? 0 : 1)
