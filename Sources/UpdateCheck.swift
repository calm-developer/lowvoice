import Foundation

/// GitHub에 올라온 최신 판 번호만 읽는다. 받거나 설치하지 않는다.
enum UpdateCheck {
    static let interval: TimeInterval = 24 * 3600

    /// 「v0.4.1」 같은 이름표가 지금 판보다 새것이면 번호만 돌려준다.
    static func newer(_ tag: String, than current: String) -> String? {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.count < 20, let new = numbers(version), let old = numbers(current) else { return nil }
        for i in 0..<max(new.count, old.count) {
            let a = i < new.count ? new[i] : 0, b = i < old.count ? old[i] : 0
            if a != b { return a > b ? version : nil }
        }
        return nil
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { $0.allSatisfy(\.isASCII) ? Int($0) : nil }
        return parts.contains { $0 == nil || $0! < 0 } ? nil : parts.compactMap { $0 }
    }

    /// 마지막으로 물어본 지 하루가 지났는지. 처음 켠 날은 묻지 않아, 그 전에 끌 수 있다.
    static func due(last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return false }
        return now.timeIntervalSince(last) >= interval || last > now   // 시계가 뒤로 간 경우
    }

    static func latestTag(repo: String, agent: String, _ done: @escaping (String?) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(agent, forHTTPHeaderField: "User-Agent")   // 앱 이름만. 버전이나 기기 정보는 넣지 않는다
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, _ in
            struct Release: Decodable { let tag_name: String }
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let tag = ok ? data.flatMap { try? JSONDecoder().decode(Release.self, from: $0) }?.tag_name : nil
            DispatchQueue.main.async { done(tag) }
        }.resume()
        session.finishTasksAndInvalidate()
    }
}
