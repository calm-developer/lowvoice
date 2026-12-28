import CryptoKit
import Foundation

/// 고를 수 있는 모델. 저장된 값이 없거나 모르는 값이면 high.
enum SpeechModel: String, CaseIterable {
    case high, light

    var name: String { self == .high ? t("고사양 (추천)", "Best (recommended)") : t("가벼운 모델", "Light") }

    var memory: String { self == .high ? "2.4GB" : "0.6GB" }   // 열려 있는 동안 GPU 쪽에 잡히는 크기. 잰 값

    var file: ModelFile { self == .high ? .high : .light }
}

struct ModelFile {
    let repo: String, commit: String, name: String, size: Int64, sha256: String

    /// 받는 곳은 여기 둘뿐. 버전(커밋)을 고정해, 배포처 파일이 바뀌어도 같은 것을 받는다.
    static let high = ModelFile(
        repo: "handy-computer/cohere-transcribe-2.0-gguf", commit: "c5ee570b152bafdede71a08da15a10526d889209",
        name: "cohere-transcribe-2.0-Q8_0.gguf", size: 2_352_361_856,
        sha256: "5541edf296d1c2eac72aa299d653ad750dc1161c8986e1a3df560c3f1507d9ca")
    static let light = ModelFile(
        repo: "handy-computer/cohere-transcribe-2.0-nano-gguf", commit: "e964315c3683c5c767418452ccce0819f455ac11",
        name: "cohere-transcribe-2.0-nano-Q8_0.gguf", size: 527_797_280,
        sha256: "2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89")

    var url: URL { URL(string: "https://huggingface.co/\(repo)/resolve/\(commit)/\(name)")! }

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Brand.slug)
    }

    /// 앱 폴더나 Hugging Face 도구가 받아 둔 곳에 온전한 크기로 있으면 그것을 쓴다.
    func find() -> URL? {
        let snapshots = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            ".cache/huggingface/hub/models--\(repo.replacingOccurrences(of: "/", with: "--"))/snapshots")
        let cached = (try? FileManager.default.contentsOfDirectory(at: snapshots, includingPropertiesForKeys: nil)) ?? []
        return ([Self.folder] + cached).map { $0.appendingPathComponent(name).resolvingSymlinksInPath() }
            .first { fileSize($0) == size }
    }
}

func fileSize(_ url: URL) -> Int64? {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)??.int64Value
}

enum DownloadState: Equatable {
    case idle(done: Int64)          // done > 0 이면 받다 만 것이 있다
    case running(done: Int64)
    case checking
    case failed(String, done: Int64)
    case finished
}

/// 큰 파일 하나를 받는다. 멈추거나 앱을 꺼도 받은 데까지 남고, 다시 누르면 이어 받는다.
/// 다 받으면 해시를 확인한 뒤에만 제자리에 놓는다.
final class Downloader: NSObject, URLSessionDataDelegate {
    private let file: ModelFile, folder: URL
    private let onChange: (DownloadState) -> Void     // 메인 스레드에서 불린다
    private let queue = OperationQueue()
    private var session: URLSession?
    private var handle: FileHandle?
    private var done: Int64 = 0
    private var lastReport = Date.distantPast
    private var problem: String?

    private var part: URL { folder.appendingPathComponent(file.name + ".part") }

    init(file: ModelFile, folder: URL, onChange: @escaping (DownloadState) -> Void) {
        self.file = file
        self.folder = folder
        self.onChange = onChange
        super.init()
        queue.maxConcurrentOperationCount = 1
    }

    var partialSize: Int64 { fileSize(part) ?? 0 }

    func start() { queue.addOperation { self.begin() } }

    func pause() {
        queue.addOperation {
            guard self.session != nil else { return }
            self.close()
            self.report(.idle(done: self.done))
        }
    }

    private func begin() {
        guard session == nil else { return }
        problem = nil
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if partialSize > file.size { try FileManager.default.removeItem(at: part) }
            if fileSize(part) == nil { FileManager.default.createFile(atPath: part.path, contents: nil) }
            done = partialSize
            if done == file.size { return verify() }
            let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage ?? 0
            let needed = file.size - done + 1_000_000_000   // 다 받고도 1GB는 남긴다
            guard free >= needed else {
                return report(.failed(t("디스크에 \(gigabytes(needed)) 가 비어 있어야 해요. 지금은 \(gigabytes(free)) 남았어요.",
                                        "You need \(gigabytes(needed)) of free disk space. You have \(gigabytes(free))."), done: done))
            }
            handle = try FileHandle(forWritingTo: part)
            try handle?.seekToEnd()
        } catch { return report(.failed(error.localizedDescription, done: done)) }
        var request = URLRequest(url: file.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        if done > 0 { request.setValue("bytes=\(done)-", forHTTPHeaderField: "Range") }
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: queue)
        self.session = session
        session.dataTask(with: request).resume()
        report(.running(done: done))
    }

    func urlSession(_ s: URLSession, dataTask _: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard s === session else { return completionHandler(.cancel) }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200, done > 0 {
            // 서버가 이어 받기를 받아 주지 않아 처음부터 온다
            do { try handle?.truncate(atOffset: 0); done = 0 } catch { problem = error.localizedDescription }
        } else if code != 200, code != 206 {
            problem = t("받는 곳에서 응답 \(code)를 보냈어요. 잠시 뒤 다시 해 주세요.", "The server answered \(code). Try again later.")
        }
        completionHandler(problem == nil ? .allow : .cancel)
    }

    func urlSession(_ s: URLSession, dataTask task: URLSessionDataTask, didReceive data: Data) {
        guard s === session else { return }
        do {
            try handle?.write(contentsOf: data)
            done += Int64(data.count)
        } catch {
            problem = t("디스크에 쓰지 못했어요: ", "Could not write to disk: ") + error.localizedDescription
            return task.cancel()
        }
        if Date().timeIntervalSince(lastReport) > 0.2 { report(.running(done: done)) }
    }

    func urlSession(_ s: URLSession, task _: URLSessionTask, didCompleteWithError error: Error?) {
        guard s === session else { return }
        close()
        if let problem { return report(.failed(problem, done: done)) }
        if let error {
            return report(.failed(t("인터넷이 끊겼어요. 받은 데까지는 남아 있어요. ", "The connection dropped. What you have so far is kept. ")
                                  + error.localizedDescription, done: done))
        }
        verify()
    }

    private func close() {
        session?.invalidateAndCancel()
        session = nil
        try? handle?.close()
        handle = nil
    }

    private func verify() {
        report(.checking)
        do {
            guard partialSize == file.size, try sha256(part) == file.sha256 else {
                try FileManager.default.removeItem(at: part)
                return report(.failed(t("받은 파일이 원본과 달라 지웠어요. 다시 받아 주세요.",
                                        "The file did not match the original, so it was removed. Please download it again."), done: 0))
            }
            let final = folder.appendingPathComponent(file.name)
            if FileManager.default.fileExists(atPath: final.path) { try FileManager.default.removeItem(at: final) }
            try FileManager.default.moveItem(at: part, to: final)
            report(.finished)
        } catch { report(.failed(error.localizedDescription, done: partialSize)) }
    }

    private func sha256(_ url: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let chunk = try input.read(upToCount: 8 << 20), !chunk.isEmpty else { return false }
            hash.update(data: chunk)
            return true
        }) {}
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func report(_ state: DownloadState) {
        lastReport = Date()
        DispatchQueue.main.async { self.onChange(state) }
    }
}

func gigabytes(_ bytes: Int64) -> String { String(format: "%.1fGB", Double(max(bytes, 0)) / 1e9) }
