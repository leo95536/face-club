#if DEBUG
import Foundation

/// 개발용: `-shot <화면>`으로 실행하면 시뮬레이션 + 가짜 기록으로 그 화면을 연다 (스크린샷 확인용).
/// 화면: home graph exptree newexp predict result hidden confirm journal settings calibration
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
        UserDefaults.standard.set(shot == "homeopen", forKey: "debug.open")
        UserDefaults.standard.removeObject(forKey: "debug.openId")

        func swing(_ imp: Double, pred: FaceClass?) {
            if let f = Simulator.film(impact: imp) { m.link.lastFilm = f; s.record(f) }
            if let pred { s.predict(pred) }
        }
        switch shot {
        case "newexp": path = [.newExp]
        case "predict", "result", "hidden", "confirm":
            s.createExp(text: s.lastNext?.text ?? "템포를 빠르게 해도 유지되는지 본다", parent: nil, fromDay: s.lastNext?.day)
            s.inHit = true
            if shot == "predict" { swing(2.7, pred: nil) }
            if shot == "result" || shot == "confirm" { swing(2.7, pred: .s) }
            if shot == "hidden" || shot == "confirm" { swing(1.9, pred: .s); swing(-0.4, pred: .s) }
            s.inHit = false
            path = shot == "confirm" ? [.hit, .confirm] : [.hit]
        case "journal": path = [.journal(PracticeStore.today)]
        case "cardA", "cardB", "cardC", "cardD", "cardE", "card1", "card2", "card3", "cardg1", "cardg2", "cardg3", "cardv1", "cardv2", "cardv3", "cardv4", "cardr1", "cardr2", "cardr3", "cardr4", "cardb1", "cardb2", "cardb3", "cardb4", "cardl1", "cardl2", "cardl3", "cardl4", "cardt1", "cardt2", "cardt3", "cardt4":
            if let e = s.data.exps.first(where: { $0.id == "e_demo4" }) { s.resumeExp(e.id); s.finishExp(verdict: .ok, memo: e.memo) }   // 회차 표시 보이게
            path = [.concepts((shot.hasPrefix("cardg") || shot.hasPrefix("cardv") || shot.hasPrefix("cardr") || shot.hasPrefix("cardb") || shot.hasPrefix("cardl") || shot.hasPrefix("cardt")) ? String(shot.suffix(2)) : String(shot.last!))]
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
        case "journalsheet":
            UserDefaults.standard.set(true, forKey: "debug.sheet")
            path = [.journal(PracticeStore.today)]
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
