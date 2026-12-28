import AVFoundation

/// 마이크 소리를 16kHz로 바꿔 메모리에만 쌓는다. 파일은 만들지 않는다.
final class Recorder {
    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var pcm: [Float] = []
    private var meter = Meter()
    private var lastSound = Date()          // 소리 조각이 마지막으로 온 때
    private var resampler: Resampler?
    private var opened: AVAudioFormat?
    private var observer: NSObjectProtocol?
    private var watchdog: Timer?
    private var restarts = 0
    private var chosen: AudioDeviceID?
    private var onUpdate: (Meter) -> Void = { _ in }
    private var onInterrupted: () -> Void = {}

    /// 지금 듣고 있는 장치. 이것이 빠졌을 때만 녹음을 끝낸다.
    private var device: AudioDeviceID?

    /// device 가 nil 이면 Mac 기본 마이크. onUpdate, onInterrupted 는 메인 스레드에서 불린다.
    func start(device: AudioDeviceID?, onUpdate: @escaping (Meter) -> Void, onInterrupted: @escaping () -> Void) throws {
        chosen = device
        self.onUpdate = onUpdate
        self.onInterrupted = onInterrupted
        do { try open() } catch { _ = stop(); throw error }
        lastSound = Date().addingTimeInterval(2)     // 처음 켜질 때는 조금 더 기다린다
        watchdog = .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let device = self.device, !Microphone.isConnected(device) { return self.onInterrupted() }
            if Date().timeIntervalSince(self.lock.withLock { self.lastSound }) > 1.5 { self.reopen() }
        }
    }

    func stop() -> (pcm: [Float], meter: Meter) {
        watchdog?.invalidate()
        watchdog = nil
        onUpdate = { _ in }
        onInterrupted = {}
        close()
        return lock.withLock { (pcm, meter) }
    }

    private func open() throws {
        device = chosen ?? Microphone.systemDefault
        let input = engine.inputNode
        if let chosen {
            do { try input.auAudioUnit.setDeviceID(chosen) } catch {
                throw AppError(t("고른 마이크를 켜지 못했어요: ", "Could not use the chosen microphone: ") + error.localizedDescription)
            }
        }
        // 장치를 바꾼 뒤에는 출력 쪽에 예전 장치의 형식이 남아 있어, 실제 장치의 형식을 읽는다
        let format = chosen == nil ? input.outputFormat(forBus: 0) : input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AppError(t("마이크를 찾지 못했어요", "No microphone found")) }
        opened = input.inputFormat(forBus: 0)
        let resampler = try Resampler(from: format)
        self.resampler = resampler
        input.installTap(onBus: 0, bufferSize: 2400, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let chunk = resampler.push(buffer)
            let snapshot = self.lock.withLock { () -> Meter in
                self.pcm += chunk
                self.meter.push(chunk)
                self.lastSound = Date()
                return self.meter
            }
            DispatchQueue.main.async { [weak self] in self?.onUpdate(snapshot) }
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.configurationChanged() }
        engine.prepare()
        do { try engine.start() } catch {
            throw AppError(t("마이크를 켜지 못했어요: ", "Could not start the microphone: ") + error.localizedDescription)
        }
    }

    private func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        let tail = resampler?.finish() ?? []
        resampler = nil
        lock.withLock { pcm += tail; meter.push(tail) }
    }

    /// 이 신호는 장치를 직접 고르기만 해도 온다. 엔진이 같은 형식으로 돌고 있으면 그대로 듣는다.
    private func configurationChanged() {
        if engine.isRunning, engine.inputNode.inputFormat(forBus: 0) == opened { return }
        reopen()
    }

    /// 다른 앱이 샘플레이트를 바꾸는 등으로 멈췄을 때 이어 듣는다. 장치가 빠졌거나 거듭 안 되면 끝낸다.
    private func reopen() {
        restarts += 1
        guard restarts <= 5, let device, Microphone.isConnected(device) else { return onInterrupted() }
        close()
        engine = AVAudioEngine()
        lock.withLock { lastSound = Date() }
        do { try open() } catch { onInterrupted() }
    }
}
