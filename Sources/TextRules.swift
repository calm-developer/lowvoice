import Foundation

/// 자주 쓰는 말: 잘못 들리는 말 → 바꿀 말
struct Replacement: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: String
    var to: String
}

enum TextRules {
    static func apply(_ text: String, removeFillers: Bool, replacements: [Replacement]) -> String {
        replace(removeFillers ? withoutFillers(text) : text, replacements)
    }

    // MARK: 말버릇

    /// 앞뒤가 띄어쓰기, 쉼표, 마침표, 줄임표로 끊긴 말버릇만 뺀다. 「어제」, 「음악」, 「어느」는 그대로다.
    /// 다 빼서 아무것도 안 남으면(「어.」라고 대답한 경우) 원래 글을 돌려준다.
    static func withoutFillers(_ text: String) -> String {
        let word = "(?:어+|음+|으음+|u+m+|u+h+|uhm+|h+mm+)"
        let mark = "[,.…~]*"
        // 문장을 끝내는 자리(「…했어 음.」)에서는 말버릇만 빼고 마침표는 남긴다.
        var out = text.replacing("(?i)(?<=[^\\s,.?!…])[,\\s]+\(word)([.?!])(?=\\s|$)", with: "$1")
        out = out.replacing("(?i)(?<![^\\s])\(word)\(mark)(?=\\s|$)\\s*", with: "")
        out = out.replacing("\\s+([,.?!])", with: "$1").replacing(",(?=[.?!])", with: "")
            .replacing("[ \\t]{2,}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard out.contains(where: { $0.isLetter || $0.isNumber }) else { return text }
        // 문장 앞의 「Um,」을 뺐으면 새 첫 글자를 대문자로
        if text.first?.isUppercase == true, let first = out.first, first.isLowercase {
            out = first.uppercased() + out.dropFirst()
        }
        return out
    }

    // MARK: 자주 쓰는 말

    /// 단어 뒤에 붙는 조사. 이것이 붙은 말까지는 같은 말로 본다.
    private static let particles = ["으로부터", "에서부터", "이라고", "에서는", "에서도", "으로는", "으로도", "까지는", "까지도",
        "에게서", "이라는", "이랑", "부터", "까지", "에서", "에게", "한테", "으로", "하고", "라고", "라는", "처럼", "보다",
        "마다", "조차", "밖에", "이나", "이면", "이고", "에는", "에도", "만", "을", "를", "이", "가", "은", "는", "의", "에",
        "와", "과", "도", "로", "랑", "나", "요"].joined(separator: "|")

    /// 단어 단위로만 바꾼다. 「인터뷰 → 엔터」를 넣어도 「인터뷰어」는 그대로다.
    /// 긴 말부터 한 번에 바꿔서, 바꾼 결과가 다시 바뀌지 않는다.
    static func replace(_ text: String, _ rules: [Replacement]) -> String {
        let rules = rules.map { ($0.from.trimmingCharacters(in: .whitespaces), $0.to.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.0.isEmpty }.sorted { $0.0.count > $1.0.count }
        guard !rules.isEmpty else { return text }
        // 띄어쓰기는 받아쓸 때마다 달라져서 있어도 없어도 같은 말로 본다.
        let words = rules.map { rule in
            "(" + rule.0.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s*") + ")"
        }
        let pattern = "(?i)(?<![\\p{L}\\p{N}])(?:" + words.joined(separator: "|") + ")(?=(?:\(particles))?(?![\\p{L}\\p{N}]))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var out = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let index = rules.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }),
                  let range = Range(match.range, in: out) else { continue }
            out.replaceSubrange(range, with: rules[index].1)
        }
        return out
    }
}

private extension String {
    func replacing(_ pattern: String, with template: String) -> String {
        replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
}
