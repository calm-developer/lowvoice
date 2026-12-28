import Foundation

/// 앱 이름은 app.config 한 곳에서 정하고, 빌드할 때 Info.plist 에 들어간 값을 읽는다.
enum Brand {
    private static func info(_ key: String, _ fallback: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? fallback
    }
    static var name: String { t(info("AppNameKo", "받아쓰기"), info("AppNameEn", "Dictation")) }
    /// 파일 이름이기도 하다. 파일 이름(LowVoice)과 기본 표시 이름(Low Voice)이 달라서 macOS는 번역된 이름 대신
    /// 이 이름을 보여 준다. 권한 요청 창과 시스템 설정 목록을 가리킬 때는 name 이 아니라 이것을 쓴다.
    static let slug = info("CFBundleExecutable", "Dictation")
    static let repo = info("AppRepo", "")
    static let version = info("CFBundleShortVersionString", "0")
}
