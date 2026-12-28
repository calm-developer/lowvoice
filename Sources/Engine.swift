import Foundation

/// 엔진이 앉는 자리 하나. 다른 모델을 열 때는 먼저 내려서, 둘이 한꺼번에 메모리에 있지 않게 한다.
final class EngineSlot {
    private(set) var engine: Engine?
    private var opened: SpeechModel?

    func open(_ wanted: SpeechModel) throws -> Engine {
        if let engine, opened == wanted { return engine }
        close()
        guard let url = wanted.file.find() else { throw AppError(t("모델 파일이 없어요", "The model file is missing")) }
        let new = try Engine(model: url)
        engine = new
        opened = wanted
        return new
    }

    func close() { engine = nil; opened = nil }
}

/// transcribe.cpp 를 감싼 얇은 층. 한 번에 한 스레드에서만 부른다(TranscribeQueue 참고).
final class Engine {
    private var session: OpaquePointer?
    private var cancelled = false
    private let lock = NSLock()

    init(model: URL) throws {
        transcribe_log_set({ level, msg, _ in
            guard ProcessInfo.processInfo.environment["ENGINE_LOG"] != nil, let msg else { return }
            fputs(String(cString: msg), stderr)
        }, nil)
        let status = transcribe_open(model.path, nil, nil, &session)
        guard status == TRANSCRIBE_OK, session != nil else {
            throw AppError(t("모델을 열지 못했어요: ", "Could not open the model: ") + Self.describe(status))
        }
        transcribe_set_abort_callback(session, { data in
            Unmanaged<Engine>.fromOpaque(data!).takeUnretainedValue().isCancelled
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit { transcribe_close(session) }

    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }

    func transcribe(_ pcm: [Float], language: String) throws -> String {
        lock.withLock { cancelled = false }
        var params = transcribe_run_params()
        transcribe_run_params_init(&params)
        params.timestamps = TRANSCRIBE_TIMESTAMPS_NONE
        let status = language.withCString { code in
            params.language = code
            return transcribe_run(session, pcm, Int32(pcm.count), &params)
        }
        // 너무 길어 끝이 잘린 경우에는 받아 적은 데까지라도 돌려준다.
        guard status == TRANSCRIBE_OK || status == TRANSCRIBE_ERR_OUTPUT_TRUNCATED else {
            throw AppError(t("받아쓰지 못했어요: ", "Could not transcribe: ") + Self.describe(status))
        }
        return String(cString: transcribe_full_text(session)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 녹음 하나를 받아쓴다. 결과가 비면 조용한 앞뒤를 잘라 한 번만 더 해 본다.
    /// 앞이 3초쯤 조용한 속삭임에서 빈 결과가 나왔고, 자르면 글이 나왔다(틀린 말이 섞일 수 있다).
    func listen(_ pcm: [Float], _ meter: Meter, language: String) throws -> String {
        let text = try transcribe(prepare(pcm), language: language)
        guard text.isEmpty, !isCancelled, let range = meter.heardRange?.clamped(to: 0..<pcm.count), range.count < pcm.count else { return text }
        return try transcribe(prepare(Array(pcm[range])), language: language)
    }

    private static func describe(_ status: transcribe_status) -> String {
        String(cString: transcribe_status_string(Int32(status.rawValue)))
    }
}
