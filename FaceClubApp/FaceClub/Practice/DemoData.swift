import Foundation

/// 시뮬레이션 전용: 3주쯤 쓴 것 같은 가짜 기록 (레오 11/30: 데모로 모든 화면을 시험해 보게). 실제 기록 파일에는 쓰지 않는다.
/// 문제 4개 (하나는 해결됨) · 큐 순위 위 3 / 순위 대기 / 기록 · 내 순서 고정 + 더 좋은 큐 알림 · 여러 날 회차 · 별점 · 메모 · 자유 연습 · ⚑ 표시 · 기준 스윙
enum DemoData {
    /// 큐: 문제, 문장, 연습한 날(며칠 전)과 그날 스윙 수, 평균·흩어짐, 별점, 메모
    private struct Cue {
        let problem: String
        let text: String
        let rounds: [(back: Int, n: Int)]
        let mean: Double
        let sd: Double
        let stars: Int?
        let memo: String
    }

    private static let cues: [Cue] = [
        // 드라이버 · 슬라이스 — 자동 순위, 위 3 꽉 참 + 순위 대기 1 + 기록 2
        Cue(problem: "p_demo0", text: "임팩트 직전에 왼손 등을 덜 돌린다", rounds: [(13, 12), (6, 11), (1, 10), (0, 6)], mean: -0.3, sd: 1.3, stars: 5,
            memo: "손목보다 몸통 회전이 먼저일 때 스퀘어가 많다"),
        Cue(problem: "p_demo0", text: "톱에서 한 박자 쉬고 내려온다", rounds: [(10, 12), (4, 11)], mean: 0.7, sd: 1.8, stars: 4,
            memo: "템포가 느려지니 손이 늦게 풀리는 느낌"),
        Cue(problem: "p_demo0", text: "그립을 평소보다 약하게 잡는다", rounds: [(8, 13)], mean: -1.0, sd: 2.0, stars: 3, memo: "약하게 잡으면 덜 덮인다"),
        Cue(problem: "p_demo0", text: "다운스윙에서 오른 팔꿈치를 몸에 붙인다", rounds: [(0, 6)], mean: 1.2, sd: 1.6, stars: nil, memo: ""),
        Cue(problem: "p_demo0", text: "임팩트에서 오른손을 덜 덮는다", rounds: [(16, 13)], mean: 2.5, sd: 2.2, stars: 2, memo: "덮지 않으려니 오히려 더 열렸다"),
        Cue(problem: "p_demo0", text: "왼발 쪽으로 체중을 먼저 옮긴다", rounds: [(18, 11)], mean: -2.9, sd: 2.4, stars: 1, memo: "체중만 신경 쓰니 닫힘"),
        // 아이언 · 푸시 — 내 순서로 고정, 평균이 더 좋은 기록 큐가 있어 알림
        Cue(problem: "p_demo1", text: "피니시에서 체중을 왼발로", rounds: [(7, 12)], mean: 1.5, sd: 1.7, stars: 5, memo: "느낌은 제일 좋음"),
        Cue(problem: "p_demo1", text: "공 왼쪽 면을 본다", rounds: [(9, 10), (3, 10)], mean: 0.5, sd: 1.4, stars: 4, memo: "보는 곳만 바꿔도 출발이 왼쪽"),
        Cue(problem: "p_demo1", text: "어드레스에서 손을 왼허벅지 앞에", rounds: [(11, 11)], mean: 1.9, sd: 1.9, stars: 4, memo: ""),
        Cue(problem: "p_demo1", text: "백스윙을 짧게", rounds: [(5, 14)], mean: 0.2, sd: 1.2, stars: 3, memo: "짧게 하니 스퀘어가 늘었다"),
        Cue(problem: "p_demo1", text: "테이크어웨이를 낮고 길게", rounds: [(1, 5)], mean: 0.9, sd: 1.5, stars: nil, memo: ""),
        // 드라이버 · 훅 — 해결됨
        Cue(problem: "p_demo2", text: "손목을 늦게 푼다", rounds: [(20, 15)], mean: -0.4, sd: 1.4, stars: 4, memo: "훅이 거의 안 나옴"),
        Cue(problem: "p_demo2", text: "그립을 조금 약하게", rounds: [(19, 12)], mean: -1.1, sd: 1.7, stars: 3, memo: ""),
        // 웨지 · 풀 — 아직 순위 대기만 (빈 자리)
        Cue(problem: "p_demo3", text: "목표 오른쪽을 본다", rounds: [(2, 7)], mean: -0.8, sd: 1.5, stars: nil, memo: ""),
    ]

    /// 자유 연습: 며칠 전, 스윙 수, 평균, 메모
    private static let frees: [(back: Int, n: Int, mean: Double, memo: String)] = [
        (20, 6, 3.4, "몸이 덜 풀려서 계속 열림"), (18, 5, 3.0, ""), (16, 7, 2.6, ""), (13, 5, 2.2, "손목이 빨랐다"),
        (11, 6, 1.9, ""), (9, 4, 1.6, ""), (8, 6, 1.4, "그립 바꾸고 첫날"), (6, 5, 1.1, ""), (4, 6, 0.9, ""),
        (2, 5, 0.7, "드라이버 느낌이 아이언에도 오는지"), (1, 4, 0.5, ""), (0, 5, 0.3, "오늘은 감이 왔다"),
    ]

    static func make() -> PData {
        var z: UInt64 = 20261130
        func rnd() -> Double { z = (z &* 1664525 &+ 1013904223) % 4294967296; return Double(z) / 4294967296 }
        func gauss() -> Double { (-2 * log(rnd() + 1e-9)).squareRoot() * cos(2 * .pi * rnd()) }
        let cal = Calendar.current
        func dayStart(_ back: Int, hour: Int) -> Double {
            var c = cal.dateComponents([.year, .month, .day], from: Date())
            c.hour = hour
            return cal.date(byAdding: .day, value: -back, to: cal.date(from: c)!)!.timeIntervalSince1970 * 1000
        }

        var d = PData()
        d.problems = [
            PProblem(id: "p_demo0", club: "드라이버", miss: "슬라이스", created: dayStart(18, hour: 9)),
            PProblem(id: "p_demo1", club: "아이언", miss: "푸시", created: dayStart(11, hour: 9)),
            PProblem(id: "p_demo2", club: "드라이버", miss: "훅", created: dayStart(20, hour: 9)),
            PProblem(id: "p_demo3", club: "웨지", miss: "풀", created: dayStart(2, hour: 9)),
        ]
        d.problems[2].solved = dayStart(14, hour: 20)
        d.problems[1].order = ["e_demo6", "e_demo7", "e_demo8"]   // 내 순서 (백스윙을 짧게가 평균은 더 좋음 → 알림)

        /// 스윙 하나: 3D 기록을 만들고 분석한 임팩트가 원하는 값에 오도록 한 번 맞춤 (20Hz 보간 치우침 보정)
        func swing(_ want: Double, t: Double, exp: String?, progress: Double) -> PSwing {
            var sm = Simulator.samples(impact: want)
            var f = SwingAnalyzer.analyze(sm)
            if let got = f?.impact?.open {
                sm = Simulator.samples(impact: want + (want - got))
                f = SwingAnalyzer.analyze(sm)
            }
            let imp = ((f?.impact?.open ?? want) * 10).rounded() / 10
            let cls = FaceClass(imp)
            let right = rnd() < 0.45 + 0.35 * progress
            let wrong = FaceClass.allCases.filter { $0 != cls }
            let pred: FaceClass? = rnd() < 0.88 ? (right ? cls : wrong[Int(rnd() * 2)]) : nil
            let memos = ["손목보다 몸이 먼저 돌았을 때", "끝까지 공을 봤다", "템포가 딱 맞았다"]
            return PSwing(id: "s_demo\(d.swings.count)", t: t, exp: exp, imp: imp,
                          loft: (gauss() * 20).rounded() / 10, lie: (gauss() * 15).rounded() / 10,
                          peak: (f?.peak ?? 1150).rounded(), curve: f.map(PracticeStore.curve) ?? [],
                          ti: f.flatMap { $0.impact }.map { (Double($0.i) / Double(sm.count - 1) * 100).rounded() / 100 } ?? 0.7,
                          pred: pred?.rawValue, conf: pred == nil ? nil : (rnd() < 0.6 ? "sure" : "unsure"),
                          shown: true, out: "shown", star: abs(imp) < 0.4 && rnd() < 0.35,
                          memo: abs(imp) < 0.3 && rnd() < 0.3 ? memos[Int(rnd() * 3)] : "", film: PFilm(sm))
        }

        // 큐 연습 (회차마다 그날 오후)
        for (k, c) in cues.enumerated() {
            let id = "e_demo\(k)"
            var starts: [Double] = []
            var end = 0.0
            for (ri, r) in c.rounds.enumerated() {
                var t = dayStart(r.back, hour: 19 - ri) + Double(k % 3) * 900_000   // 회차마다 시각이 달라 구분됨
                starts.append(t)
                let progress = 1 - Double(r.back) / 21
                for _ in 0..<r.n {
                    d.swings.append(swing(c.mean + c.sd * gauss(), t: t, exp: id, progress: progress))
                    t += 45_000
                }
                end = t + 60_000
            }
            var e = PExp(id: id, text: c.text, start: starts[0], ended: end, memo: c.memo, problem: c.problem, stars: c.stars)
            e.rounds = Array(starts.dropFirst())
            d.exps.append(e)
        }
        // 자유 연습 (그날 아침)
        for f in frees {
            var t = dayStart(f.back, hour: 8)
            for _ in 0..<f.n {
                var s = swing(f.mean + 2.0 * gauss(), t: t, exp: nil, progress: 1 - Double(f.back) / 21)
                s.out = "free"
                d.swings.append(s)
                t += 45_000
            }
            if !f.memo.isEmpty { d.days[PracticeStore.day(dayStart(f.back, hour: 8)), default: PDay()].memo = f.memo }
        }
        d.swings.sort { $0.t < $1.t }
        // 다음에 해 볼 것 (하나는 아직 안 씀 → 새 연습에 제안)
        d.days[PracticeStore.day(dayStart(3, hour: 8)), default: PDay()].next = "백스윙을 짧게 해도 드라이버에서 되는지"
        d.days[PracticeStore.day(dayStart(3, hour: 8))]?.used = true
        d.days[PracticeStore.day(dayStart(0, hour: 8)), default: PDay()].next = "템포를 빠르게 해도 유지되는지 본다"
        d.days[PracticeStore.day(dayStart(0, hour: 8))]?.used = false
        d.days[PracticeStore.day(dayStart(0, hour: 8))]?.nextProblem = "p_demo0"   // 드라이버 · 슬라이스 연습 뒤에 적음
        d.set.base = d.swings.last { $0.star && $0.exp != nil }?.id ?? d.swings.last { $0.star }?.id
        return d
    }
}
