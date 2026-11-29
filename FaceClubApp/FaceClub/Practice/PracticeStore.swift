import Foundation
import Observation

/// 연습 고리 (홈 → 새 실험 → 치는 중 → 확인 → 일지). 웹 pv* 함수와 같은 규칙.
/// 원칙: 방법을 알려주지 않는다. 실험 문장은 사용자가 쓰고, 앱은 내 데이터로 보여주기만 한다.
@Observable
final class PracticeStore {
    static let curvePoints = 40
    static let recent = 20
    static let idleMs = 10.0 * 60 * 1000

    struct Hit: Equatable {
        enum Step { case wait, predict, conf, result }
        var id: String?
        var step: Step = .wait
        var dir: FaceClass?
        var out: Reveal?
    }

    struct DayStat: Identifiable {
        var day: String
        var list: [PSwing]
        var id: String { day }
        var n: Int { list.count }
        var mean: Double { list.imps.mean }
        var sd: Double { list.imps.sd }
        var acc: Double { list.predAccuracy }
        var nPred: Int { list.filter { $0.pred != nil }.count }
    }

    var data = PData()
    var free: Double?            // 자유 연습 시작 (ms)
    var hit = Hit()
    var inHit = false            // 치는 중 화면이 열려 있는가
    private(set) var fileURL: URL
    @ObservationIgnored private var saveWork: DispatchWorkItem?

    init(fileName: String = "practice.json") {
        fileURL = Self.url(fileName)
        load()
    }

    static func url(_ name: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }

    /// 시뮬레이션 기록은 다른 파일 (실제 기록과 섞이지 않게)
    func useFile(_ name: String) {
        saveNow()
        fileURL = Self.url(name)
        free = nil
        hit = Hit()
        load()
    }

    func load() {
        if let d = try? Data(contentsOf: fileURL), let p = try? JSONDecoder().decode(PData.self, from: d) { data = p } else { data = PData() }
    }

    func save() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func saveNow() {
        saveWork?.cancel()
        if let d = try? JSONEncoder().encode(data) { try? d.write(to: fileURL, options: .atomic) }
    }

    // MARK: - 도구

    static func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }
    static func newId(_ p: String) -> String { p + String(Int(nowMs()), radix: 36) + String(Int.random(in: 0..<1_679_616), radix: 36) }
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func day(_ ms: Double) -> String { dayFmt.string(from: Date(timeIntervalSince1970: ms / 1000)) }
    static var today: String { day(nowMs()) }

    func swing(_ id: String?) -> PSwing? { id.flatMap { i in data.swings.first { $0.id == i } } }
    func exp(_ id: String?) -> PExp? { id.flatMap { i in data.exps.first { $0.id == i } } }
    var activeExp: PExp? { data.exps.last { $0.ended == nil } }
    func swings(ofExp id: String) -> [PSwing] { data.swings.filter { $0.exp == id } }
    func swings(onDay d: String) -> [PSwing] { data.swings.filter { Self.day($0.t) == d } }

    /// 지금 회차의 스윙 (다시 하기로 이어 간 실험은 이번 회차만)
    var sessionSwings: [PSwing] {
        if let e = activeExp { return swings(ofExp: e.id).filter { $0.t >= e.roundStart } }
        if let f = free { return data.swings.filter { $0.exp == nil && $0.t >= f } }
        return []
    }

    /// 결과를 숨긴 스윙은 그 실험(또는 자유 연습)이 끝날 때까지 값을 가린다
    func masked(_ s: PSwing) -> Bool {
        if s.shown { return false }
        if let e = s.exp { return exp(e).map { $0.ended == nil && s.t >= $0.roundStart } ?? false }   // 지난 회차는 이미 공개됨
        if let f = free { return s.t >= f }
        return false
    }

    var baseSwing: PSwing? { swing(data.set.base) }

    /// 그 스윙의 3D용 분석 (자세 기록이 있을 때). 같은 스윙은 다시 계산하지 않음
    @ObservationIgnored private var filmCache: [String: Film] = [:]
    func film(of s: PSwing) -> Film? {
        if let f = filmCache[s.id] { return f }
        guard let pf = s.film, let f = SwingAnalyzer.analyze(pf.samples) else { return nil }
        filmCache[s.id] = f
        return f
    }

    // MARK: - 피드백 빈도 (⑧ 레오 결정: 자동 기본 + 설정)

    func autoLevel() -> (lv: Int, acc: Double, n: Int) {
        let p = Array(data.swings.filter { $0.pred != nil }.suffix(Self.recent))
        let a = p.predAccuracy
        if p.count < 10 { return (1, a, p.count) }
        return (a >= 0.85 ? 5 : a >= 0.75 ? 2 : 1, a, p.count)
    }

    /// k = 이번 세션에서 몇 번째 스윙인가 (1부터)
    func decide(_ s: PSwing, k: Int) -> Reveal {
        switch data.set.fb {
        case "every": return .shown
        case "five": return k % 5 == 0 ? .bundle : .hidden
        case "out": return abs(s.imp) > data.set.range ? .alert : .quiet
        default: return (k - 1) % autoLevel().lv == 0 ? .shown : .hidden   // 첫 스윙은 보여주고 그다음부터 줄임
        }
    }

    var fbLabel: String {
        switch data.set.fb {
        case "every": return "매번 공개"
        case "five": return "5번마다 모아서 공개"
        case "out": return "±\(Fmt.int(data.set.range))° 밖일 때만 공개"
        default:
            let a = autoLevel()
            return (a.lv == 1 ? "매번 공개" : "\(a.lv)번에 한 번 공개") + (a.n >= 10 ? " · 적중률 \(Fmt.pct(a.acc))" : " · 예측 \(a.n)/10 뒤 자동 조절")
        }
    }

    // MARK: - 스윙 기록

    static func curve(_ f: Film) -> [Double] {
        let sm = f.samples, n = sm.count
        return (0..<curvePoints).map { i in
            let x = Double(n - 1) * Double(i) / Double(curvePoints - 1)
            let j = min(n - 2, Int(x)), u = x - Double(j)
            return ((sm[j].open + (sm[j + 1].open - sm[j].open) * u) * 10).rounded() / 10
        }
    }

    /// 분석이 끝난 스윙마다 (치는 중이면 예측부터 묻고, 아니면 그냥 기록)
    func record(_ f: Film) {
        guard let c = f.impact, c.open.isFinite else { return }
        if let id = hit.id, hit.step != .result, let i = idx(id), data.swings[i].out == nil {
            data.swings[i].shown = false; data.swings[i].out = "skipped"   // 예측 안 하고 다음 스윙
        }
        let r1 = { (v: Double) -> Double? in v.isFinite ? (v * 10).rounded() / 10 : nil }
        var s = PSwing(id: Self.newId("s"), t: Self.nowMs(), exp: activeExp?.id, imp: r1(c.open) ?? 0, loft: r1(c.loft), lie: r1(c.lie),
                       peak: f.peak.rounded(), curve: Self.curve(f),
                       ti: (max(0, min(1, Double(c.i) / Double(f.samples.count - 1))) * 100).rounded() / 100,
                       out: inHit ? nil : "free")
        s.film = PFilm(f.samples)
        if inHit { s.shown = false; hit = Hit(id: s.id, step: .predict) }
        data.swings.append(s)
        save()
    }

    private func idx(_ id: String) -> Int? { data.swings.firstIndex { $0.id == id } }

    func predict(_ d: FaceClass) {
        hit.dir = d
        if let i = hit.id.flatMap(idx) { data.swings[i].pred = d.rawValue }
        if data.set.conf { hit.step = .conf } else { reveal() }
    }

    func confirmConf(_ c: String) {
        if let i = hit.id.flatMap(idx) { data.swings[i].conf = c }
        reveal()
    }

    /// 결과를 보여줄지 정함. 돌려준 값이 alert면 화면에서 소리·진동
    @discardableResult
    func reveal() -> Reveal? {
        guard let id = hit.id, let i = idx(id) else { return nil }
        let sess = sessionSwings
        let k = (sess.firstIndex { $0.id == id } ?? sess.count - 1) + 1
        let out = decide(data.swings[i], k: k)
        data.swings[i].out = out.rawValue
        data.swings[i].shown = out != .hidden
        if out == .bundle {
            for s in sess.suffix(5) { if let j = idx(s.id) { data.swings[j].shown = true } }
        }
        hit.step = .result
        hit.out = out
        save()
        return out
    }

    func resetHit() { hit = Hit() }

    // MARK: - 실험

    func createExp(text: String, parent: String?, fromDay: String?) {
        let now = Self.nowMs()
        for i in data.exps.indices where data.exps[i].ended == nil { data.exps[i].ended = now }   // 끝나지 않은 실험은 판단 없이 닫음
        data.exps.append(PExp(id: Self.newId("e"), text: text, start: now, parent: parent))
        if let d = fromDay { data.days[d, default: PDay()].used = true }
        free = nil
        hit = Hit()
        save()
    }

    /// 마친 실험을 다시 하기: 진행 중인 실험이 없을 때만 (다른 실험을 판단 없이 닫지 않으려고)
    @discardableResult
    func resumeExp(_ id: String) -> Bool {
        guard activeExp == nil, let i = data.exps.firstIndex(where: { $0.id == id }), data.exps[i].ended != nil else { return false }
        data.exps[i].ended = nil
        data.exps[i].rounds.append(Self.nowMs())
        free = nil
        hit = Hit()
        save()
        return true
    }

    func finishExp(verdict: Verdict?, memo: String) {
        guard let e = activeExp, let i = data.exps.firstIndex(where: { $0.id == e.id }) else { return }
        data.exps[i].ended = Self.nowMs()
        data.exps[i].verdict = verdict?.rawValue
        data.exps[i].memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        hit = Hit()
        save()
    }

    func startFree() { free = Self.nowMs(); hit = Hit() }
    func endFree() { free = nil; hit = Hit() }

    /// 지난 일지의 "다음에 해 볼 것" 중 아직 안 쓴 것
    var lastNext: (day: String, text: String)? {
        for d in data.days.keys.sorted(by: >) {
            if let n = data.days[d]?.next, !n.isEmpty, data.days[d]?.used != true { return (d, n) }
        }
        return nil
    }

    func setNext(day: String, _ text: String) {
        data.days[day, default: PDay()].next = text.trimmingCharacters(in: .whitespacesAndNewlines)
        data.days[day]?.used = false
        save()
    }

    /// 그날 자유 연습 메모 (입력 중이라 앞뒤 공백은 그대로 저장)
    func setFreeMemo(day: String, _ memo: String) {
        data.days[day, default: PDay()].memo = memo
        save()
    }

    /// 실험 메모를 그 자리에서 고침 (입력 중이라 앞뒤 공백은 그대로 저장)
    func setExpMemo(_ id: String, _ memo: String) {
        guard let i = data.exps.firstIndex(where: { $0.id == id }) else { return }
        data.exps[i].memo = memo
        save()
    }

    func toggleStar(_ id: String) { if let i = idx(id) { data.swings[i].star.toggle(); save() } }
    func setMemo(_ id: String, _ m: String) { if let i = idx(id) { data.swings[i].memo = m.trimmingCharacters(in: .whitespacesAndNewlines); save() } }
    func setBase(_ id: String?) { data.set.base = (data.set.base == id) ? nil : id; save() }

    // MARK: - 히스토리

    func dayStats(range: Int) -> [DayStat] {
        var by: [String: [PSwing]] = [:]
        for s in data.swings { by[Self.day(s.t), default: []].append(s) }
        var days = by.keys.sorted()
        if range > 0 {
            let cut = Self.day(Self.nowMs() - Double(range - 1) * 86_400_000)
            days = days.filter { $0 >= cut }
        }
        return days.map { DayStat(day: $0, list: by[$0]!) }
    }

    // MARK: - 백업

    func exportJSON() -> Data { (try? JSONEncoder().encode(data)) ?? Data() }

    /// 웹이나 앱의 백업을 합침 (같은 id는 건너뜀). 돌려주는 값: 추가된 스윙 수, 실험 수
    func importJSON(_ d: Data) throws -> (swings: Int, exps: Int) {
        let p = try JSONDecoder().decode(PData.self, from: d)
        let haveS = Set(data.swings.map(\.id)), haveE = Set(data.exps.map(\.id))
        let ns = p.swings.filter { !haveS.contains($0.id) }, ne = p.exps.filter { !haveE.contains($0.id) }
        data.swings = (data.swings + ns).sorted { $0.t < $1.t }
        data.exps = (data.exps + ne).sorted { $0.start < $1.start }
        data.days = p.days.merging(data.days) { _, mine in mine }
        save()
        return (ns.count, ne.count)
    }

    func wipe() {
        let set = data.set
        data = PData()
        data.set = set
        data.set.base = nil
        free = nil
        hit = Hit()
        save()
    }
}
