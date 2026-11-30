import Foundation

/// 시뮬레이션 전용: 11일치 가짜 기록 (웹 ?demo=practice와 같은 내용). 실제 기록 파일에는 쓰지 않는다.
enum DemoData {
    static func make() -> PData {
        var z: UInt64 = 20261129
        func rnd() -> Double { z = (z &* 1664525 &+ 1013904223) % 4294967296; return Double(z) / 4294967296 }
        func gauss() -> Double { (-2 * log(rnd() + 1e-9)).squareRoot() * cos(2 * .pi * rnd()) }
        let total = Simulator.swingTotal, ti = (Simulator.swingBack + Simulator.swingDown) / total
        func curve(_ imp: Double) -> [Double] {
            (0..<PracticeStore.curvePoints).map { i in
                let t = total * Double(i) / Double(PracticeStore.curvePoints - 1)
                return (Simulator.pose(at: t, offset: imp - 3).open * 10).rounded() / 10
            }
        }
        let exps: [(back: Int, text: String, verdict: String, memo: String, parent: Int?)] = [
            (9, "임팩트에서 오른손을 덜 덮는다", "no", "덮지 않으려니 오히려 더 열렸다", nil),
            (7, "다운스윙 중간부터 왼손 등을 덜 돌린다", "unk", "될 때도 있고 안 될 때도", nil),
            (6, "그립을 평소보다 약하게 잡는다", "no", "", nil),
            (6, "백스윙 톱에서 한 박자 쉬고 내려온다", "unk", "템포가 느려지니 닫히는 느낌", 1),
            (3, "왼손 등을 하늘 쪽으로 덜 돌리는 걸 임팩트 직전에만", "ok", "임팩트 직전에만 신경 쓰니 스퀘어가 많아짐", 1),
            (1, "톱에서 쉬는 것 + 임팩트 직전 왼손 등", "ok", "둘 다 하니 흩어짐이 줄었다", 4),
            (0, "임팩트 직전에 왼손 등을 하늘 쪽으로 덜 돌려 본다", "ok", "오늘은 감이 왔다. 손목보다 몸통 회전이 먼저일 때 잘 됨", 4),
        ]
        var d = PData()
        // 문제 두 개 (docs/purpose.md). 큐 k → 문제
        d.problems = [PProblem(id: "p_demo0", club: "드라이버", miss: "슬라이스", created: 0),
                      PProblem(id: "p_demo1", club: "아이언", miss: "푸시", created: 0)]
        let problemOf = [0: "p_demo0", 1: "p_demo0", 2: "p_demo1", 3: "p_demo0", 4: "p_demo0", 5: "p_demo1", 6: "p_demo0"]
        let starsOf = ["ok": 4, "unk": 3, "no": 2]
        var ids = [Int: String]()
        let cal = Calendar.current
        for back in stride(from: 10, through: 0, by: -1) where ![8, 5, 2].contains(back) {
            var comp = cal.dateComponents([.year, .month, .day], from: Date())
            comp.hour = 10
            let day0 = cal.date(byAdding: .day, value: -back, to: cal.date(from: comp)!)!
            let prog = 1 - Double(back) / 10, mu = 3.6 - 2.9 * prog, sdv = 2.8 - 1.2 * prog, acc = 0.42 + 0.33 * prog
            var t = day0.timeIntervalSince1970 * 1000
            var blocks: [(k: Int?, n: Int)] = [(nil, 4 + Int(rnd() * 4))]
            for (k, e) in exps.enumerated() where e.back == back { blocks.append((k, 8 + Int(rnd() * 8))) }
            for b in blocks {
                var eid: String?
                if let k = b.k {
                    let e = exps[k]
                    eid = "e_demo\(k)"; ids[k] = eid
                    d.exps.append(PExp(id: eid!, text: e.text, start: t, ended: t + Double(b.n) * 45000 + 60000, verdict: e.verdict, memo: e.memo,
                                       parent: e.parent.flatMap { ids[$0] }, problem: problemOf[k], stars: starsOf[e.verdict]))
                }
                for _ in 0..<b.n {
                    let want = mu - (b.k != nil ? 0.6 * prog : 0) + sdv * gauss()
                    let sm = Simulator.samples(impact: want)
                    let f = SwingAnalyzer.analyze(sm)
                    let imp = ((f?.impact?.open ?? want) * 10).rounded() / 10
                    let cls = FaceClass(imp)
                    let right = rnd() < acc
                    let wrong = FaceClass.allCases.filter { $0 != cls }
                    let pred: FaceClass? = rnd() < 0.85 ? (right ? cls : wrong[Int(rnd() * 2)]) : nil
                    d.swings.append(PSwing(id: "s_demo\(d.swings.count)", t: t, exp: eid, imp: imp,
                                           loft: (gauss() * 20).rounded() / 10, lie: (gauss() * 15).rounded() / 10,
                                           peak: (f?.peak ?? 1150).rounded(), curve: f.map(PracticeStore.curve) ?? curve(imp),
                                           ti: f.flatMap { $0.impact }.map { (Double($0.i) / Double(sm.count - 1) * 100).rounded() / 100 } ?? (ti * 100).rounded() / 100,
                                           pred: pred?.rawValue, conf: pred == nil ? nil : (rnd() < 0.6 ? "sure" : "unsure"),
                                           shown: true, out: "shown", star: abs(imp) < 0.6 && rnd() < 0.5,
                                           memo: abs(imp) < 0.3 && rnd() < 0.5 ? "손목보다 몸이 먼저 돌았을 때" : "", film: PFilm(sm)))
                    t += 45000
                }
                t += 120000
            }
            let key = PracticeStore.day(day0.timeIntervalSince1970 * 1000)
            if back == 1 { d.days[key] = PDay(next: "임팩트 직전에 왼손 등을 하늘 쪽으로 덜 돌려 본다", used: true) }
            if back == 0 { d.days[key] = PDay(next: "템포를 빠르게 해도 유지되는지 본다", used: false) }
        }
        d.set.base = d.swings.last { $0.star }?.id
        return d
    }
}
