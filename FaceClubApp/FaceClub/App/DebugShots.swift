#if DEBUG
import Foundation

/// 개발용: `-shot <화면>`으로 실행하면 시뮬레이션 + 가짜 기록으로 그 화면을 연다 (스크린샷 확인용).
/// 화면: home graph exptree newexp predict result hidden confirm settings calibration
enum DebugShots {
    static var requested: String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-shot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    static func prepare(_ m: AppModel, path: inout [Route]) {
        guard let shot = requested else { return }
        m.setSim(true)
        m.link.handleCal(CalStatus(state: .done, reason: 0, quality: 3.2, shaftGravity: 28))
        m.link.handleHeadAngles(open: 0.4, loft: 0.2, lie: -0.1)
        let s = m.store
        s.data = DemoData.make()
        UserDefaults.standard.set(shot == "graph", forKey: "home.graph")
        UserDefaults.standard.set(0, forKey: "home.range")
        UserDefaults.standard.set("all", forKey: "home.kind")
        UserDefaults.standard.set(["cuetab", "cue", "empty"].contains(shot) || shot.hasPrefix("problem") ? "cue" : "rec", forKey: "main.tab")   // 기록 탭 화면들은 rec
        UserDefaults.standard.set("all", forKey: "home.verdict")
        UserDefaults.standard.set(shot == "homeopen", forKey: "debug.open")
        UserDefaults.standard.removeObject(forKey: "debug.openId")
        if shot == "homeopen" { UserDefaults.standard.set("e_demo3", forKey: "debug.openId") }   // 오늘 처음 친 큐 (회차 1개, 순위 대기)

        func swing(_ imp: Double, pred: FaceClass?) {
            if let f = Simulator.film(impact: imp) { m.link.lastFilm = f; s.record(f) }
            if let pred { s.predict(pred) }
        }
        switch shot {
        case "newexp": path = [.newExp]
        case "empty": s.data = PData(); s.saveNow()   // 첫 실행 (센서는 데모로 연결된 상태)
        case "backups": s.saveNow(); s.autoBackup(); path = [.settings, .backups]
        case "problem": path = [.problem("p_demo0")]
        case "problem1": path = [.problem("p_demo1")]   // 내 순서 + 더 좋은 큐 알림
        case "problem2": path = [.problem("p_demo2")]   // 해결된 문제 (D12)
        case "cue": path = [.problem("p_demo0"), .cue("e_demo0")]   // 큐 화면 (4회차)
        case "cue3": path = [.problem("p_demo0"), .cue("e_demo3")]   // 다음에 해 볼 것이 적힌 큐 (D15)
        case "revhidden", "revbundle", "revquiet", "revalert":   // 결과 보여주기 방식별 결과 카드 (D7)
            s.data.set.fb = shot == "revhidden" || shot == "revbundle" ? "five" : "out"
            s.createExp(text: "임팩트 직전에 왼손 등을 덜 돌린다", parent: nil, fromDay: nil, problem: "p_demo0")
            s.inHit = true
            let vals: [Double] = shot == "revbundle" ? [0.4, -1.1, 0.9, 2.6, -0.3] : [shot == "revalert" ? 3.6 : 0.7]
            for v in vals { swing(v, pred: .s) }
            s.inHit = false
            path = [.hit]
        case "confirmempty":   // 스윙 없이 연습 마치기 (D17)
            s.createExp(text: "공 뒤를 끝까지 본다", parent: nil, fromDay: nil, problem: "p_demo0")
            path = [.hit, .confirm]
        case "hitnosensor":   // 연습 중 센서 없음 (못 찾음)
            s.createExp(text: "임팩트 직전에 왼손 등을 덜 돌린다", parent: nil, fromDay: nil, problem: "p_demo0")
            m.sim?.stop()
            m.link.resetLink(message: "센서를 찾지 못했어요. 센서 전원을 확인하고 다시 연결하세요.")
            path = [.hit]
        case "hitwait":   // 연습 중, 아직 스윙 전
            s.createExp(text: s.nextNote(for: "p_demo0")?.text ?? "템포를 빠르게 해도 유지되는지 본다", parent: nil, fromDay: nil, problem: "p_demo0", fromCue: s.nextNote(for: "p_demo0")?.cue)
            path = [.hit]
        case "predict", "result", "hidden", "confirm":
            s.createExp(text: s.nextNote(for: "p_demo0")?.text ?? "템포를 빠르게 해도 유지되는지 본다", parent: nil, fromDay: nil, problem: "p_demo0", fromCue: s.nextNote(for: "p_demo0")?.cue)
            s.inHit = true
            if shot == "predict" { swing(2.7, pred: nil) }
            if shot == "result" || shot == "confirm" { swing(2.7, pred: .s) }
            if shot == "hidden" || shot == "confirm" { swing(1.9, pred: .s); swing(-0.4, pred: .s) }
            s.inHit = false
            path = shot == "confirm" ? [.hit, .confirm] : [.hit]
        case "freeopen":   // 오늘 자유 연습 펼침
            UserDefaults.standard.set("free" + PracticeStore.today, forKey: "debug.openId")
            UserDefaults.standard.set(true, forKey: "debug.open")
        case "rounds2":   // 가장 최근 실험을 같은 날 다시 연습 (회차 줄에 시각)
            if let e = s.data.exps.max(by: { $0.start < $1.start }), s.resumeExp(e.id) {
                s.inHit = true
                for v in [0.2, -0.9, 1.1] { swing(v, pred: .s) }
                s.inHit = false
                s.finishExp(verdict: .ok, memo: e.memo)
                UserDefaults.standard.set(e.id, forKey: "debug.openId")
                UserDefaults.standard.set(true, forKey: "debug.open")
            }
        case "rounds":   // 여러 날 회차가 있는 큐(드라이버 · 슬라이스 1위)를 펼침
            UserDefaults.standard.set("e_demo0", forKey: "debug.openId")
            UserDefaults.standard.set(true, forKey: "debug.open")
        case "again":   // 마친 실험을 다시 해서 2회차 실험 결과 화면
            if let e = s.data.exps.max(by: { $0.start < $1.start }), s.resumeExp(e.id) {
                s.inHit = true
                swing(0.3, pred: .s); swing(-0.6, pred: .s); swing(1.1, pred: .s)
                s.inHit = false
            }
            path = [.hit, .confirm]
        case "live3d", "ghost", "ghostback":
            swing(0.9, pred: nil)
            m.link.handleQuat(Quat.fromPose(open: 12, loft: -25, lie: 4))
            UserDefaults.standard.set(shot, forKey: "debug.3d")
            path = [.view3d]
        case "reference":
            m.legacy.reference = [0, -5.2, -12.1, -15.0, -10.5, -2.0, 8.3, 12.0]
            path = [.reference]
        case "practice8":
            m.legacy.reference = [0, -5.2, -12.1, -15.0, -10.5, -2.0, 8.3, 12.0]
            path = [.practice8]
        case "monitor":
            swing(0.9, pred: nil)
            path = [.calibration]
        case "settings": path = [.settings]
        case "calibration": path = [.calibration]
        default: break
        }
    }
}
#endif
