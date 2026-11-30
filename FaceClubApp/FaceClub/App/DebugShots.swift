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
        UserDefaults.standard.set(shot == "cuetab" || shot == "problem" ? "cue" : "rec", forKey: "main.tab")   // 기록 탭 화면들은 rec
        UserDefaults.standard.set("all", forKey: "home.verdict")
        UserDefaults.standard.set(shot == "homeopen", forKey: "debug.open")
        UserDefaults.standard.removeObject(forKey: "debug.openId")

        func swing(_ imp: Double, pred: FaceClass?) {
            if let f = Simulator.film(impact: imp) { m.link.lastFilm = f; s.record(f) }
            if let pred { s.predict(pred) }
        }
        switch shot {
        case "newexp": path = [.newExp]
        case "problem": path = [.problem("p_demo0")]
        case "flowcue": path = [.concept("cue")]
        case "flowproblem": path = [.concept("problem")]
        case "flownew": path = [.concept("new")]
        case "flowresult": path = [.concept("result")]
        case "hitwait":   // 연습 중, 아직 스윙 전
            s.createExp(text: s.lastNext?.text ?? "템포를 빠르게 해도 유지되는지 본다", parent: nil, fromDay: s.lastNext?.day)
            path = [.hit]
        case "predict", "result", "hidden", "confirm":
            s.createExp(text: s.lastNext?.text ?? "템포를 빠르게 해도 유지되는지 본다", parent: nil, fromDay: s.lastNext?.day)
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
        case "rounds":   // 11/26 실험을 오늘 다시 연습해 2회차가 있는 실험을 펼침
            if let e = s.data.exps.first(where: { $0.text.hasPrefix("왼손 등을 하늘 쪽으로 덜") }), s.resumeExp(e.id) {
                s.inHit = true
                for v in [0.4, -0.8, 1.6, -0.3, 0.9, -1.2] { swing(v, pred: .s) }
                s.inHit = false
                s.finishExp(verdict: .ok, memo: e.memo)
                UserDefaults.standard.set(e.id, forKey: "debug.openId")
                UserDefaults.standard.set(true, forKey: "debug.open")
            }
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
