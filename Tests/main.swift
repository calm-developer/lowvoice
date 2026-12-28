import Foundation

// ./build.sh test
var failures = 0
func check(_ got: String, _ want: String) {
    if got != want { failures += 1; print("틀림\n  나온 것: \(got)\n  맞는 것: \(want)") }
}
for (input, want) in [
    ("어, 이 버튼 색을, 음, 조금만 더 진하게 바꿔 줘.", "이 버튼 색을, 조금만 더 진하게 바꿔 줘."),
    ("음... 그러니까 어 파일 목록부터 보여 줘.", "그러니까 파일 목록부터 보여 줘."),
    ("어제 만든 음악 파일은 어디에 있어? 어느 폴더야?", "어제 만든 음악 파일은 어디에 있어? 어느 폴더야?"),
    ("음이 낮고 어가 빠졌어. 음식도 음료도 좋아.", "음이 낮고 어가 빠졌어. 음식도 음료도 좋아."),
    ("그건 됐어 음.", "그건 됐어."),
    ("어.", "어."), ("음", "음"), ("", ""),
    ("「어」라는 글자를 지워 줘.", "「어」라는 글자를 지워 줘."),
    ("Um, can you, uh, open the file and, um, run the tests again?", "Can you, open the file and, run the tests again?"),
    ("The umbrella is in the Uhuru museum. Hmm.", "The umbrella is in the Uhuru museum."),
    ("버전 1.2, 어 1.3으로 올려 줘.", "버전 1.2, 1.3으로 올려 줘."),
] { check(TextRules.withoutFillers(input), want) }

let rules = [("깃합", "깃허브"), ("클로드 코도", "클로드 코드"), ("배표", "배포"), ("깃허브", "GITHUB"), ("cloud code", "Claude Code"), ("c++", "C++"), ("", "x")]
    .map { Replacement(from: $0.0, to: $0.1) }
for (input, want) in [
    ("깃합을 열고 클로드코도로 고쳐.", "깃허브을 열고 클로드 코드로 고쳐."),
    ("배표소에서 배표했다. 재배표", "배표소에서 배표했다. 재배표"),
    ("배표는 깃합, 배표!", "배포는 깃허브, 배포!"),
    ("Open Cloud Code with C++ and cloud codes.", "Open Claude Code with C++ and cloud codes."),
    ("$1 \\1", "$1 \\1"),
] { check(TextRules.replace(input, rules), want) }
check(TextRules.replace("가격", [Replacement(from: "가격", to: "$1\\0")]), "$1\\0")
check(TextRules.apply("음, 배표 해 줘.", removeFillers: false, replacements: rules), "음, 배포 해 줘.")

for (tag, now, want) in [("v0.4.2", "0.4.1", "0.4.2"), ("0.10.0", "0.9.9", "0.10.0"), ("v1", "0.9", "1"), ("v0.4.1", "0.4.1", ""), ("v0.4", "0.4.0", ""),
                         ("v0.3.9", "0.4.0", ""), ("v0.5.0-beta", "0.4.0", ""), ("", "0.4.0", ""), ("v9..1", "0.4.0", ""), ("../../x", "0.4.0", ""), ("v-1", "0.4.0", "")] {
    check(UpdateCheck.newer(tag, than: now) ?? "", want)
}
let now = Date()
for (last, want) in [(nil, false), (now.addingTimeInterval(-3600), false), (now.addingTimeInterval(-90000), true), (now.addingTimeInterval(9e6), true)] as [(Date?, Bool)] {
    check("\(UpdateCheck.due(last: last, now: now))", "\(want)")
}
print(failures == 0 ? "글 손질과 판 번호 시험 통과" : "\(failures)개 틀림")
exit(failures == 0 ? 0 : 1)
