import Foundation

enum Language: String, CaseIterable {
    case ko, en

    var ownName: String { self == .ko ? "한국어" : "English" }

    static var system: Language {
        Locale.preferredLanguages.first?.hasPrefix("ko") == true ? .ko : .en
    }
}

/// 화면 글. 한국어와 영어를 나란히 적어 한쪽만 고치는 일을 막는다.
func t(_ ko: String, _ en: String) -> String { Settings.screenLanguage == .ko ? ko : en }
