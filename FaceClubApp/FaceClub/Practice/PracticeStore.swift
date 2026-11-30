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
        if let d = try? Data(contentsOf: fileURL), let p = try? JSONDecoder().decode(PData.self, from: d) {
            data = p
            if data.v < 2 { migrateToProblems(backup: d) }
            if data.swings.contains(where: { $0.film != nil }) { saveNow() }   // 자세 기록을 스윙별 파일로 옮김 (D18)
            autoBackup()
        } else { data = PData() }
    }

    // MARK: - 백업 · 되돌리기 (D10: 하루 한 번 자동, 7일치)

    static let keepBackups = 7
    struct Backup: Identifiable {
        let url: URL
        let date: Date
        let kind: String        // auto · before-v2 · before-restore
        let swings: Int
        let problems: Int
        var id: URL { url }
    }

    private var stem: String { fileURL.deletingPathExtension().lastPathComponent }
    private var dir: URL { fileURL.deletingLastPathComponent() }

    /// 오늘 자동 백업이 없으면 지금 기록을 저장, 7개 넘으면 오래된 것부터 지움
    func autoBackup() {
        guard !data.swings.isEmpty || !data.exps.isEmpty else { return }
        let today = dir.appendingPathComponent(stem + "-auto-" + Self.today + ".json")
        if !FileManager.default.fileExists(atPath: today.path), let d = try? JSONEncoder().encode(data) {
            try? d.write(to: today, options: .atomic)
        }
        let autos = backups().filter { $0.kind == "auto" }
        for b in autos.dropFirst(Self.keepBackups) { try? FileManager.default.removeItem(at: b.url) }
    }

    /// 이 기록 파일의 백업들 (최근이 위)
    func backups() -> [Backup] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.compactMap { u -> Backup? in
            let n = u.deletingPathExtension().lastPathComponent
            guard n.hasPrefix(stem + "-"), u.pathExtension == "json" else { return nil }
            let rest = String(n.dropFirst(stem.count + 1))
            let kind = rest.hasPrefix("auto-") ? "auto" : rest.hasPrefix("before-v2") ? "before-v2" : rest.hasPrefix("before-restore") ? "before-restore" : ""
            guard !kind.isEmpty, let d = try? Data(contentsOf: u), let p = try? JSONDecoder().decode(PData.self, from: d) else { return nil }
            let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return Backup(url: u, date: date, kind: kind, swings: p.swings.count, problems: p.problems.count)
        }
        .sorted { $0.date > $1.date }
    }

    /// 백업으로 되돌리기. 되돌리기 전 지금 기록을 먼저 백업 (되돌리기도 되돌릴 수 있게)
    @discardableResult
    func restore(_ b: Backup) -> Bool {
        guard let d = try? Data(contentsOf: b.url), let p = try? JSONDecoder().decode(PData.self, from: d) else { return false }
        if let now = try? JSONEncoder().encode(data) {
            let stamp = String(Int(Self.nowMs() / 1000))
            try? now.write(to: dir.appendingPathComponent(stem + "-before-restore-" + stamp + ".json"), options: .atomic)
        }
        data = p
        free = nil
        hit = Hit()
        if data.v < 2 { migrateToProblems(backup: nil) } else { saveNow() }
        return true
    }

    /// 예전(v1) 기록 → 문제·큐 구조 (레오 11/30 결정 13): 예전 연습은 문제가 없으니 자유 연습으로.
    /// 연습 문장·판단·메모는 그날 자유 연습 메모로 남기고, 옮기기 전 파일을 백업해 둔다
    func migrateToProblems(backup: Data?) {
        if let b = backup, !data.exps.isEmpty {
            let name = fileURL.deletingPathExtension().lastPathComponent + "-before-v2-" + Self.day(Self.nowMs()) + ".json"
            try? b.write(to: fileURL.deletingLastPathComponent().appendingPathComponent(name), options: .atomic)
        }
        for e in data.exps where e.problem == nil {
            let days = Set(data.swings.filter { $0.exp == e.id }.map { Self.day($0.t) }).sorted()
            var line = "연습: " + e.text
            if let v = Verdict(rawValue: e.verdict ?? "") { line += " (" + v.name + ")" }
            if !e.memo.isEmpty { line += " — " + e.memo }
            for d in (days.isEmpty ? [Self.day(e.start)] : days) {
                let old = data.days[d]?.memo ?? ""
                data.days[d, default: PDay()].memo = old.isEmpty ? line : old + "\n" + line
            }
            for i in data.swings.indices where data.swings[i].exp == e.id { data.swings[i].exp = nil }
        }
        data.exps.removeAll { $0.problem == nil }
        data.v = 2
        saveNow()
    }

    func save() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func saveNow() {
        saveWork?.cancel()
        spillFilms()
        if let d = try? JSONEncoder().encode(data) { try? d.write(to: fileURL, options: .atomic) }
    }

    // MARK: - 스윙 자세 기록(3D)은 스윙마다 따로 파일 (D18)
    // 본 파일에 다 넣으면 5,000스윙에 36MB → 스윙마다 저장이 느리고 백업도 무거움. 본 파일엔 숫자만, 3D는 볼 때 읽음.

    var filmDir: URL { fileURL.deletingLastPathComponent().appendingPathComponent(stem + "-films", isDirectory: true) }
    private func filmURL(_ id: String) -> URL { filmDir.appendingPathComponent(id + ".json") }

    /// 본 기록 안에 들어 있는 자세 기록을 파일로 빼냄 (새 스윙 · 예전 파일 · 불러오기 · 데모)
    private func spillFilms() {
        guard data.swings.contains(where: { $0.film != nil }) else { return }
        try? FileManager.default.createDirectory(at: filmDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        for i in data.swings.indices {
            guard let f = data.swings[i].film else { continue }
            let u = filmURL(data.swings[i].id)
            if (try? enc.encode(f).write(to: u, options: .atomic)) != nil { data.swings[i].film = nil }
        }
    }

    /// 그 스윙의 자세 기록 (본 기록 안 또는 파일)
    func storedFilm(_ s: PSwing) -> PFilm? {
        if let f = s.film { return f }
        guard let d = try? Data(contentsOf: filmURL(s.id)) else { return nil }
        return try? JSONDecoder().decode(PFilm.self, from: d)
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
        guard let pf = storedFilm(s), let f = SwingAnalyzer.analyze(pf.samples) else { return nil }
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

    // MARK: - 문제 · 큐 순위 (docs/purpose.md)

    func problem(_ id: String?) -> PProblem? { id.flatMap { i in data.problems.first { $0.id == i } } }
    var openProblems: [PProblem] { data.problems.filter { $0.solved == nil } }
    var solvedProblems: [PProblem] { data.problems.filter { $0.solved != nil } }

    /// 같은 이름이 있으면 그걸 돌려줌
    @discardableResult
    func addProblem(club: String, miss: String, custom: String? = nil) -> String {
        let c = custom?.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = PProblem(id: Self.newId("p"), club: club, miss: miss, custom: (c?.isEmpty ?? true) ? nil : c, created: Self.nowMs())
        if let same = data.problems.first(where: { $0.title == p.title }) { return same.id }
        data.problems.append(p)
        save()
        return p.id
    }

    func cues(of problem: String) -> [PExp] { data.exps.filter { $0.problem == problem } }

    func stat(_ e: PExp) -> CueStat {
        let v = swings(ofExp: e.id).imps
        return CueStat(exp: e, n: v.count, avg: v.isEmpty ? .nan : v.mean, sd: v.sd)
    }

    /// 순위: 10번 이상인 큐를 평균(0°에 가까운 순) → 흩어짐 순. 사용자가 순서를 정했으면 그 순서가 먼저 (결정 21)
    /// excluding: 이 스윙들은 빼고 계산 (연습 결과 화면에서 "이번 회차 전" 순위)
    func ranking(_ problemId: String, excluding: Set<String> = []) -> Ranking {
        let all = cues(of: problemId).map { e -> CueStat in
            let v = swings(ofExp: e.id).filter { !excluding.contains($0.id) }.imps
            return CueStat(exp: e, n: v.count, avg: v.isEmpty ? .nan : v.mean, sd: v.sd)
        }
        let eligible = all.filter(\.ranked)
        let auto = eligible.sorted(by: Ranking.byAverage)
        var r = Ranking()
        r.waiting = all.filter { !$0.ranked }.sorted { $0.n > $1.n }
        if let order = problem(problemId)?.order {
            r.manual = true
            let byId = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })
            r.top = Array(order.compactMap { byId[$0] }.prefix(Ranking.topCount))
            if r.top.count < Ranking.topCount {   // 빈 자리는 평균 순으로 채움
                r.top += auto.filter { c in !r.top.contains { $0.id == c.id } }.prefix(Ranking.topCount - r.top.count)
            }
            let worst = r.top.map { abs($0.avg) }.max() ?? .infinity
            r.records = auto.filter { c in !r.top.contains { $0.id == c.id } }
            r.better = r.records.first { abs($0.avg) < worst }
        } else {
            r.top = Array(auto.prefix(Ranking.topCount))
            r.records = Array(auto.dropFirst(Ranking.topCount))
        }
        return r
    }

    /// 이 큐의 순위 (위 3개 안이면 1~3, 아니면 nil)
    func rank(of cueId: String, in r: Ranking) -> Int? { r.top.firstIndex { $0.id == cueId }.map { $0 + 1 } }

    /// 끌어서 정한 순서로 고정 (결정 21). nil = 평균순으로 되돌리기
    func setOrder(_ problemId: String, _ ids: [String]?) {
        guard let i = data.problems.firstIndex(where: { $0.id == problemId }) else { return }
        data.problems[i].order = ids
        save()
    }

    func setSolved(_ problemId: String, _ on: Bool) {
        guard let i = data.problems.firstIndex(where: { $0.id == problemId }) else { return }
        data.problems[i].solved = on ? Self.nowMs() : nil
        save()
    }

    // MARK: - 큐 · 문제 고치기 (D6: 지워도 스윙은 남김 → 자유 연습으로)

    func renameCue(_ id: String, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = data.exps.firstIndex(where: { $0.id == id }) else { return }
        data.exps[i].text = t
        save()
    }

    /// 다른 문제로 옮김 (한 큐 = 한 문제). 옛 문제의 내 순서에서 빠짐
    func moveCue(_ id: String, to problem: String) {
        guard let i = data.exps.firstIndex(where: { $0.id == id }), self.problem(problem) != nil else { return }
        dropFromOrders(id)
        data.exps[i].problem = problem
        save()
    }

    /// 큐를 지움: 그 큐 스윙은 자유 연습으로 남기고, 문장은 그날 메모에 한 줄 남김. 진행 중인 큐는 못 지움
    @discardableResult
    func deleteCue(_ id: String) -> Bool {
        guard let e = exp(id), e.ended != nil else { return false }
        let days = Set(swings(ofExp: id).map { Self.day($0.t) })
        for d in days {
            let old = data.days[d]?.memo ?? ""
            let line = "지운 큐: " + e.text
            data.days[d, default: PDay()].memo = old.isEmpty ? line : old + "\n" + line
        }
        for i in data.swings.indices where data.swings[i].exp == id { data.swings[i].exp = nil }
        dropFromOrders(id)
        data.exps.removeAll { $0.id == id }
        save()
        return true
    }

    /// 이름 바꾸기. 같은 이름의 문제가 이미 있으면 false
    @discardableResult
    func updateProblem(_ id: String, club: String, miss: String, custom: String?) -> Bool {
        guard let i = data.problems.firstIndex(where: { $0.id == id }) else { return false }
        var p = data.problems[i]
        let c = custom?.trimmingCharacters(in: .whitespacesAndNewlines)
        p.club = club; p.miss = miss; p.custom = (c?.isEmpty ?? true) ? nil : c
        if data.problems.contains(where: { $0.id != id && $0.title == p.title }) { return false }
        data.problems[i] = p
        save()
        return true
    }

    /// 문제를 지움: 큐들은 지우고(스윙은 자유 연습으로) 문제도 지움. 진행 중인 큐가 있으면 못 지움
    @discardableResult
    func deleteProblem(_ id: String) -> Bool {
        let cs = cues(of: id)
        guard !cs.contains(where: { $0.ended == nil }) else { return false }
        for c in cs { deleteCue(c.id) }
        data.problems.removeAll { $0.id == id }
        save()
        return true
    }

    private func dropFromOrders(_ cueId: String) {
        for i in data.problems.indices where data.problems[i].order?.contains(cueId) == true {
            data.problems[i].order?.removeAll { $0 == cueId }
            if data.problems[i].order?.isEmpty == true { data.problems[i].order = nil }
        }
    }

    func setStars(_ cueId: String, _ n: Int?) {
        guard let i = data.exps.firstIndex(where: { $0.id == cueId }) else { return }
        data.exps[i].stars = n.map { max(1, min(5, $0)) }
        save()
    }

    // MARK: - 큐 연습 (예전 이름 "실험")

    func createExp(text: String, parent: String?, fromDay: String?, problem: String? = nil, fromCue: String? = nil) {
        let now = Self.nowMs()
        for i in data.exps.indices where data.exps[i].ended == nil { data.exps[i].ended = now }   // 끝나지 않은 실험은 판단 없이 닫음
        data.exps.append(PExp(id: Self.newId("e"), text: text, start: now, parent: parent, problem: problem))
        if let d = fromDay { data.days[d, default: PDay()].used = true }
        if let c = fromCue, let i = data.exps.firstIndex(where: { $0.id == c }) { data.exps[i].nextUsed = true }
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

    /// 스윙 없이 마친 회차는 기록하지 않음 (D17): 처음 친 큐면 큐째, 다시 한 큐면 이번 회차만 지움. 돌아갈 문제 id
    @discardableResult
    func dropEmptyRound() -> String? {
        guard let e = activeExp, let i = data.exps.firstIndex(where: { $0.id == e.id }) else { return nil }
        let all = swings(ofExp: e.id)
        guard !all.contains(where: { $0.t >= e.roundStart }) else { return nil }
        if all.isEmpty {
            data.exps.remove(at: i)
            for k in data.problems.indices { data.problems[k].order?.removeAll { $0 == e.id } }
        } else {
            if !data.exps[i].rounds.isEmpty { data.exps[i].rounds.removeLast() }
            data.exps[i].ended = all.map(\.t).max()
        }
        hit = Hit()
        save()
        return e.problem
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

    /// 새 연습 화면에 제안하는 "다음에 해 볼 것"
    struct NextNote: Equatable {
        let text: String
        let day: String
        /// 큐에 적은 것이면 그 큐 (아니면 예전처럼 날짜에 적은 것)
        let cue: String?
    }

    /// 이 문제로 새 연습할 때 제안할 것: 이 문제 큐에 적은 것 + 날짜에 적은 예전 것(문제가 같거나 없는 것) 중 가장 최근, 아직 안 쓴 것
    func nextNote(for problem: String?) -> NextNote? {
        var all: [(t: Double, n: NextNote)] = []
        for e in data.exps where e.problem != nil && e.problem == problem {
            if let n = e.next, !n.isEmpty, e.nextUsed != true {
                let t = e.ended ?? e.lastStart
                all.append((t, NextNote(text: n, day: Self.day(t), cue: e.id)))
            }
        }
        for (d, day) in data.days {
            guard let n = day.next, !n.isEmpty, day.used != true, day.nextProblem == nil || day.nextProblem == problem else { continue }
            all.append((Fmt.date(d).timeIntervalSince1970 * 1000, NextNote(text: n, day: d, cue: nil)))
        }
        return all.max { $0.t < $1.t }?.n
    }

    func setCueNext(_ id: String, _ text: String) {
        guard let i = data.exps.firstIndex(where: { $0.id == id }) else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        data.exps[i].next = t.isEmpty ? nil : t
        data.exps[i].nextUsed = nil
        save()
    }

    func setNext(day: String, _ text: String, problem: String? = nil) {
        data.days[day, default: PDay()].next = text.trimmingCharacters(in: .whitespacesAndNewlines)
        data.days[day]?.nextProblem = problem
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
    /// 스윙 메모 (입력 중이라 앞뒤 공백은 그대로 저장)
    func setSwingMemo(_ id: String, _ m: String) { if let i = idx(id) { data.swings[i].memo = m; save() } }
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

    /// 한 문제의 큐들로 친 스윙을 날마다 묶음 (문제 화면 "흐름")
    func dayStats(problem: String) -> [DayStat] {
        let ids = Set(cues(of: problem).map(\.id))
        var by: [String: [PSwing]] = [:]
        for s in data.swings where s.exp.map(ids.contains) ?? false { by[Self.day(s.t), default: []].append(s) }
        return by.keys.sorted().map { DayStat(day: $0, list: by[$0]!) }
    }

    // MARK: - 백업

    /// 내보내기는 자세 기록까지 한 파일에 (다른 폰·웹에서 그대로 열리게)
    func exportJSON() -> Data {
        var out = data
        for i in out.swings.indices where out.swings[i].film == nil { out.swings[i].film = storedFilm(out.swings[i]) }
        return (try? JSONEncoder().encode(out)) ?? Data()
    }

    /// 웹이나 앱의 백업을 합침 (같은 id는 건너뜀). 돌려주는 값: 추가된 스윙 수, 실험 수
    func importJSON(_ d: Data) throws -> (swings: Int, exps: Int) {
        var p = try JSONDecoder().decode(PData.self, from: d)
        if p.v < 2 {   // 웹·예전 백업: 문제 없는 연습은 자유 연습으로 (불러오는 쪽에서 옮김)
            let tmp = PracticeStore(fileName: "import-tmp-\(UUID().uuidString).json")
            tmp.data = p
            tmp.migrateToProblems(backup: nil)
            p = tmp.data
            try? FileManager.default.removeItem(at: tmp.fileURL)
        }
        // 같은 이름의 문제는 하나로 (다른 폰에서 따로 만든 "드라이버 · 슬라이스"가 둘이 되지 않게, D20)
        var remap: [String: String] = [:]
        for q in p.problems where !data.problems.contains(where: { $0.id == q.id }) {
            if let same = data.problems.first(where: { $0.title == q.title }) { remap[q.id] = same.id }
        }
        for i in p.exps.indices { if let old = p.exps[i].problem, let new = remap[old] { p.exps[i].problem = new } }
        let haveP = Set(data.problems.map(\.id))
        data.problems += p.problems.filter { !haveP.contains($0.id) && remap[$0.id] == nil }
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
        try? FileManager.default.removeItem(at: filmDir)   // 스윙별 3D 파일도 (D18)
        filmCache = [:]
        save()
    }
}
