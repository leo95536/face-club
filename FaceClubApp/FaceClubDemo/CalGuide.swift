import Combine
import SwiftUI

/// 보정 동작 안내: 3D 헤드가 그 단계 동작을 실제 속도(1초에 한 번 왕복)로 보여 주고,
/// 아래 글자가 같은 박자로 "열기 → 닫기"와 횟수를 짚는다. (레오 12/20 "안내 문구를 이해하기 어려움 → 애니로")
/// 동작 방향은 펌웨어 보정과 같은 헤드 좌표(Quat.fromPose: open = 샤프트 축, lie = 토우, loft = 기울이기).
enum CalMotion: Int, CaseIterable {
    case still = 1, openClose, toe, loft

    init?(_ s: CalState) { self.init(rawValue: Int(s.rawValue)) }
    /// 12/21 D35부터 보정은 이 두 단계뿐 (토우·기울이기는 옛 펌웨어용으로만 남김)
    static let steps: [CalMotion] = [.still, .openClose]

    var number: Int { rawValue }
    var title: String {
        switch self {
        case .still: "손 떼고 가만히"
        case .openClose: "페이스 열었다 닫기"
        case .toe: "토우 들었다 내리기"
        case .loft: "페이스 하늘·땅으로 기울이기"
        }
    }
    /// 한 줄 요령 (박자·하지 말 것)
    var tip: String {
        switch self {
        case .still: "어드레스 자세로 잡은 채 가만히 (손으로 잡아도 돼요)"
        case .openClose: "2~3번 왕복 → 멈추면 끝. 빠르기는 상관없어요"
        case .toe: "페이스는 돌리지 말고, 1초에 한 번 왕복 × 3 → 1초 멈춤"
        case .loft: "1초에 한 번 왕복 × 3 → 1초 멈춤"
        }
    }
    /// 먼저 / 나중 (왕복의 앞·뒤 절반)
    var words: (String, String) {
        switch self {
        case .still: ("가만히", "가만히")
        case .openClose: ("열기", "닫기")
        case .toe: ("토우 올리기", "내리기")
        case .loft: ("하늘 쪽", "땅 쪽")
        }
    }
    var led: String {
        switch self {
        case .still: "노란 불 계속"
        case .openClose: "노란 불 1번씩"
        case .toe: "노란 불 2번씩"
        case .loft: "노란 불 3번씩"
        }
    }
    var view: DemoScene.GuideView {
        switch self {
        case .still, .toe: .front
        case .openClose: .top
        case .loft: .side
        }
    }

    static let cycle = 1.0, reps = 3, pause = 1.2, stillHold = 1.5
    var loopSec: Double { self == .still ? Self.stillHold + 1.0 : Double(Self.reps) * Self.cycle + Self.pause }

    /// t초(이 단계 시작부터)의 모습: 각도와 박자 표시
    func frame(_ t: Double) -> (open: Double, loft: Double, lie: Double, word: String, count: Int, progress: Double) {
        let u = t.truncatingRemainder(dividingBy: loopSec)
        if self == .still { return (0, 0, 0, u < Self.stillHold ? "가만히" : "통과", 0, min(u / Self.stillHold, 1)) }
        let moveSec = Double(Self.reps) * Self.cycle
        guard u < moveSec else { return (0, 0, 0, "멈춤", Self.reps, 1) }
        let k = Int(u / Self.cycle) + 1, ph = u.truncatingRemainder(dividingBy: Self.cycle) / Self.cycle
        let v = sin(2 * .pi * ph)                       // 먼저 + 쪽 (열기·토우 올리기·하늘 쪽)
        let w = ph < 0.5 ? words.0 : words.1
        switch self {
        case .openClose: return (20 * v, 0, 0, w, k, u / moveSec)
        case .toe: return (0, 0, Self.toeSign * 14 * v, w, k, u / moveSec)
        case .loft: return (0, Self.loftSign * 14 * v, 0, w, k, u / moveSec)
        case .still: return (0, 0, 0, w, 0, 0)
        }
    }
    static let toeSign = -1.0    // 화면에서 토우가 먼저 올라가는 쪽 (캡처로 확인)
    static let loftSign = 1.0   // 화면에서 페이스가 먼저 하늘을 보는 쪽 (캡처로 확인)
}

/// 보정 카드 안의 동작 그림. step이 nil이면 두 단계를 차례로 미리 보여 줌 (보정 시작 전)
struct CalGuideView: View {
    let step: CalMotion?
    @State private var s = DemoScene()
    @State private var t0 = Date()
    @State private var now = Date()
    @State private var shown: CalMotion = .still
    private let tick = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    /// 미리 보기: 단계마다 한 바퀴씩
    private func current() -> (CalMotion, Double) {
        let t = now.timeIntervalSince(t0)
        if let step { return (step, t) }
        var r = t.truncatingRemainder(dividingBy: CalMotion.steps.reduce(0) { $0 + $1.loopSec })
        for m in CalMotion.steps {
            if r < m.loopSec { return (m, r) }
            r -= m.loopSec
        }
        return (.still, 0)
    }

    var body: some View {
        let (m, t) = current()
        let f = m.frame(t)
        VStack(alignment: .leading, spacing: Space.inner) {
            HStack(alignment: .firstTextBaseline, spacing: Space.tight) {
                Text("\(m.number)").font(T.cardTitle).monospacedDigit()
                    .frame(width: 24, height: 24).background(C.raised, in: Circle())
                Text(m.title).font(T.heading)
                Spacer()
                if step == nil { Text("미리 보기").font(T.label).foregroundStyle(C.gray) }
            }
            ZStack(alignment: .top) {
                DemoSceneView(s: s)
                    .frame(height: 210)
                    .background(Color(hex: 0x0E0E10), in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .allowsHitTesting(false)
                beat(m, f)
                    .padding(Space.inner)
            }
            .environment(\.colorScheme, .dark)
            Text(m.tip).font(T.sub).foregroundStyle(C.gray)
            Text("보드 불빛: \(m.led)").font(T.label).foregroundStyle(C.gray)
        }
        .onAppear {
            s.setGravity(CalStatus().gravity)
            s.showGuide(m.view)
            shown = m
        }
        .onChange(of: step) { _, _ in t0 = Date() }
        .onReceive(tick) { d in
            now = d
            let (m2, t2) = current()
            if m2 != shown { shown = m2; s.showGuide(m2.view) }
            let g = m2.frame(t2)
            s.setLive(Quat.fromPose(open: g.open, loft: g.loft, lie: g.lie))
        }
    }

    /// 박자: 큰 낱말(지금 할 동작) + 횟수 점 3개 (멈춤·가만히는 진행 막대)
    private func beat(_ m: CalMotion, _ f: (open: Double, loft: Double, lie: Double, word: String, count: Int, progress: Double)) -> some View {
        VStack(spacing: 6) {
            Text(f.word).font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
                .contentTransition(.identity)
            if m == .still {
                ProgressView(value: f.progress).tint(.white).frame(width: 120)
            } else {
                HStack(spacing: 8) {
                    ForEach(1...CalMotion.reps, id: \.self) { i in
                        Circle().fill(i <= f.count ? Color.white : Color.white.opacity(0.25)).frame(width: 9, height: 9)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }
}
