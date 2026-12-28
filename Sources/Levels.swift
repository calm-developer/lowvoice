import Foundation

/// 2차 버터워스 고역 통과 필터. 조각을 이어 넣을 수 있게 상태를 들고 있다.
struct HighPass {
    private let b0, b1, a1, a2: Float
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    init(_ cutoff: Float) {
        let w = 2 * Float.pi * cutoff / Float(engineRate)
        let alpha = sin(w) / (2 * Float(0.5).squareRoot()), a0 = 1 + alpha
        b0 = (1 + cos(w)) / 2 / a0
        b1 = -(1 + cos(w)) / a0
        a1 = -2 * cos(w) / a0
        a2 = (1 - alpha) / a0
    }

    mutating func callAsFunction(_ x: Float) -> Float {
        let y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

func decibels(_ power: Float) -> Float { 10 * log10(max(power, 1e-12)) }

func percentile(_ values: [Float], _ q: Float) -> Float {
    let s = values.sorted()
    return s.isEmpty ? -120 : s[Int(q * Float(s.count - 1))]
}

enum Guide { case waiting, closer, good }

/// 소리 크기를 0.1초마다 재고, 마이크 거리와 「소리가 들어왔는지」를 판단한다.
///
/// 1kHz 위 소리만 본다. 시험 녹음에서 전체 크기로는 입 옆 1cm와 3cm가 갈리지 않았고
/// (3cm 쪽 봉우리가 오히려 컸다), 1kHz 위에서는 갈렸다.
/// 최근 2초 중 소리가 난 칸의 중간값 - 주변 소리: 1cm 4개 = 19~24dB, 3cm 4개 = 13~16dB.
struct Meter {
    static let goodMargin: Float = 18.5
    /// 주변이 더 조용하게 재져도 이 값으로 본다. 기준값을 잰 녹음의 바닥(-93~-95dB).
    static let quietestRoom: Float = -95
    /// 이만큼 주변보다 크면 소리가 들어온 것으로 본다.
    static let voiceMargin: Float = 10

    private(set) var levels: [Float] = []
    private var first = HighPass(1000), second = HighPass(1000)
    private var power: Float = 0, count = 0

    mutating func push(_ pcm: [Float]) {
        for x in pcm {
            let y = second(first(x))
            power += y * y
            count += 1
            if count == 1600 { levels.append(decibels(power / 1600)); power = 0; count = 0 }
        }
    }

    /// 마이크가 켜지는 첫 0.2초는 0으로 들어오기도 해서 뺀다.
    private var usable: ArraySlice<Float> { levels.dropFirst(2) }

    /// 주변 소리: 지금까지 가장 조용했던 10%.
    var room: Float { max(Self.quietestRoom, percentile(Array(usable), 0.1)) }

    /// 최근 2초로 판단한다.
    var guide: Guide {
        let room = room
        let voiced = usable.suffix(20).filter { $0 > room + Self.voiceMargin }
        if usable.count < 5 || voiced.count < 4 { return .waiting }
        return percentile(voiced, 0.5) - room >= Self.goodMargin ? .good : .closer
    }

    /// 주변보다 뚜렷이 큰 소리가 0.3초도 없으면 받아쓰지 않는다. 말소리인지는 따지지 않는다.
    /// 쉬지 않고 말해 「주변 소리」가 크게 재진 경우를 위해 -67dB보다 크면 무조건 통과.
    var heardSomething: Bool { levels.filter { $0 > threshold }.count >= 3 }
    private var threshold: Float { min(max(-85, room + Self.voiceMargin), -67) }

    /// 조용한 앞뒤를 뺀 구간(샘플 번호). 앞뒤로 0.5초씩 남긴다.
    /// 0~0.3초만 남기면 시험 녹음에서 첫 글자나 끝 글자가 더 틀렸다.
    var heardRange: Range<Int>? {
        guard let from = levels.firstIndex(where: { $0 > threshold }),
              let to = levels.lastIndex(where: { $0 > threshold }) else { return nil }
        return max(0, from - 5) * 1600..<(to + 6) * 1600
    }
}

/// 엔진에 넣기 전 손질: 80Hz 아래 울림을 빼고 작은 소리를 키운다.
func prepare(_ pcm: [Float]) -> [Float] {
    var filter = HighPass(80)
    let x = pcm.map { filter($0) }
    let rms = (x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))).squareRoot()
    let peak = x.reduce(0) { max($0, abs($1)) }
    guard rms > 0, peak > 0 else { return x }
    let gain = min(0.05 / rms, 0.9 / peak, 100)  // 평균 -26dB까지, 찢어지지 않게, 최대 40dB
    return x.map { $0 * gain }
}
