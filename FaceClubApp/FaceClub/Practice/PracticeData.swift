import Foundation

// 웹(face_monitor.html)의 백업 파일과 같은 모양. 웹에서 "파일로 내보내기"한 기록을 그대로 불러올 수 있다.
// 시각 t, start, ended는 웹처럼 1970년부터의 밀리초.

/// 스윙 한 번의 헤드 자세 기록 (20Hz). 이걸로 지난 스윙도 3D 잔상을 다시 그린다. 스윙당 약 3KB
struct PFilm: Codable, Equatable {
    var t: [Double]          // 초 (스윙 시작 0)
    var q: [Double]          // w,x,y,z 이어 붙임
    var o: [Double]          // open
    var lo: [Double]         // loft
    var li: [Double]         // lie

    init(_ sm: [HeadSample]) {
        let r = { (v: Double, d: Double) in (v * d).rounded() / d }
        let t0 = sm.first?.t ?? 0
        t = sm.map { r($0.t - t0, 1000) }
        q = sm.flatMap { [r($0.q.w, 1e5), r($0.q.x, 1e5), r($0.q.y, 1e5), r($0.q.z, 1e5)] }
        o = sm.map { r($0.open, 100) }; lo = sm.map { r($0.loft, 100) }; li = sm.map { r($0.lie, 100) }
    }

    var samples: [HeadSample] {
        t.indices.map { i in
            HeadSample(t: t[i], q: Quat(w: q[4 * i], x: q[4 * i + 1], y: q[4 * i + 2], z: q[4 * i + 3]).normalized,
                       open: o[i], loft: lo[i], lie: li[i])
        }
    }
}

struct PSwing: Codable, Identifiable, Equatable {
    var id: String
    var t: Double
    var exp: String?
    var imp: Double              // 임팩트 열림 (+ 열림, − 닫힘)
    var loft: Double?
    var lie: Double?
    var peak: Double             // 최대 회전 속도 °/s
    var curve: [Double]          // 스윙 시작~끝 열림 곡선 40점
    var ti: Double               // 곡선에서 임팩트 위치 (0~1)
    var pred: String?            // 내 예측 "o" "s" "c"
    var conf: String?            // "sure" "unsure"
    var shown: Bool              // 결과를 봤는가
    var out: String?             // shown hidden bundle quiet alert skipped free
    var star: Bool
    var memo: String
    var film: PFilm?             // 3D용 자세 기록 (웹에서 온 기록·예전 기록은 없음)

    init(id: String, t: Double, exp: String?, imp: Double, loft: Double?, lie: Double?, peak: Double, curve: [Double], ti: Double,
         pred: String? = nil, conf: String? = nil, shown: Bool = true, out: String? = nil, star: Bool = false, memo: String = "", film: PFilm? = nil) {
        self.id = id; self.t = t; self.exp = exp; self.imp = imp; self.loft = loft; self.lie = lie; self.peak = peak
        self.curve = curve; self.ti = ti; self.pred = pred; self.conf = conf; self.shown = shown; self.out = out; self.star = star; self.memo = memo
        self.film = film
    }

    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        t = try c.decode(Double.self, forKey: .t)
        exp = try c.decodeIfPresent(String.self, forKey: .exp)
        imp = try c.decode(Double.self, forKey: .imp)
        loft = try c.decodeIfPresent(Double.self, forKey: .loft)
        lie = try c.decodeIfPresent(Double.self, forKey: .lie)
        peak = try c.decodeIfPresent(Double.self, forKey: .peak) ?? 0
        curve = try c.decodeIfPresent([Double].self, forKey: .curve) ?? []
        ti = try c.decodeIfPresent(Double.self, forKey: .ti) ?? 0.7
        pred = try c.decodeIfPresent(String.self, forKey: .pred)
        conf = try c.decodeIfPresent(String.self, forKey: .conf)
        shown = try c.decodeIfPresent(Bool.self, forKey: .shown) ?? true
        out = try c.decodeIfPresent(String.self, forKey: .out)
        star = try c.decodeIfPresent(Bool.self, forKey: .star) ?? false
        memo = try c.decodeIfPresent(String.self, forKey: .memo) ?? ""
        film = try c.decodeIfPresent(PFilm.self, forKey: .film)
    }
}

struct PExp: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var start: Double
    var ended: Double?
    var verdict: String?         // "ok" "unk" "no"
    var memo: String
    var parent: String?
    /// 다시 하기로 이어 간 회차들의 시작 시각 (1회차는 start). 레오 11/29: 같은 실험을 여러 번 반복
    var rounds: [Double] = []
    /// 이 큐가 속한 문제 (docs/purpose.md: 문제 → 큐). 한 큐는 한 문제에만
    var problem: String?
    /// 내 별점 1~5 (예전 판단 좋았음·모르겠음·아님 대신, 레오 11/30)
    var stars: Int?
    /// 이 큐 연습을 마치며 적은 "다음에 해 볼 것" (D14: 날짜 대신 큐에. 같은 날 두 문제를 해도 안 덮임)
    var next: String?
    /// 그 "다음에 해 볼 것"으로 새 큐를 시작했으면 true (다시 제안하지 않음)
    var nextUsed: Bool?

    init(id: String, text: String, start: Double, ended: Double? = nil, verdict: String? = nil, memo: String = "", parent: String? = nil,
         problem: String? = nil, stars: Int? = nil) {
        self.id = id; self.text = text; self.start = start; self.ended = ended; self.verdict = verdict; self.memo = memo; self.parent = parent
        self.problem = problem; self.stars = stars
    }

    /// 지금(마지막) 회차 시작
    var roundStart: Double { rounds.last ?? start }
    /// 회차 수
    var roundCount: Int { rounds.count + 1 }
    /// 마지막으로 시작한 때 (목록 정렬용)
    var lastStart: Double { roundStart }

    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        start = try c.decode(Double.self, forKey: .start)
        ended = try c.decodeIfPresent(Double.self, forKey: .ended)
        verdict = try c.decodeIfPresent(String.self, forKey: .verdict)
        memo = try c.decodeIfPresent(String.self, forKey: .memo) ?? ""
        parent = try c.decodeIfPresent(String.self, forKey: .parent)
        rounds = try c.decodeIfPresent([Double].self, forKey: .rounds) ?? []
        problem = try c.decodeIfPresent(String.self, forKey: .problem)
        stars = try c.decodeIfPresent(Int.self, forKey: .stars)
        next = try c.decodeIfPresent(String.self, forKey: .next)
        nextUsed = try c.decodeIfPresent(Bool.self, forKey: .nextUsed)
    }
}

/// 고치려는 문제 (예: 드라이버 · 슬라이스). 큐는 문제마다 순위를 매긴다 (docs/purpose.md)
struct PProblem: Codable, Identifiable, Equatable {
    var id: String
    var club: String             // 드라이버 · 우드 · 아이언 · 웨지 (직접 적으면 빈칸)
    var miss: String             // 슬라이스 · 훅 · 푸시 · 풀
    var custom: String?          // 목록에 없어 직접 적은 이름
    var created: Double
    var solved: Double?          // 해결됨으로 정한 때 (다시 열면 nil)
    /// 사용자가 직접 정한 순서 (큐 id). nil이면 평균으로 자동 (레오 11/30 결정 21: 직접 바꾸면 고정)
    var order: [String]?

    static let clubs = ["드라이버", "우드", "아이언", "웨지"]
    static let misses = ["슬라이스", "훅", "푸시", "풀"]

    init(id: String, club: String, miss: String, custom: String? = nil, created: Double) {
        self.id = id; self.club = club; self.miss = miss; self.custom = custom; self.created = created
    }

    var title: String {
        if let c = custom, !c.isEmpty { return c }
        return club + " · " + miss
    }
}

struct PDay: Codable, Equatable {
    var next: String?
    var used: Bool?
    /// "다음에 해 볼 것"을 적은 연습의 문제 (D13). nil = 예전 기록 · 어디서나. 12/1부터 새로 적는 것은 큐에 (PExp.next, D14)
    var nextProblem: String?
    /// 그날 자유 연습 메모 (실험 메모와 같은 자리, 레오 11/30)
    var memo: String?
}

struct PSet: Codable, Equatable {
    var fb = "auto"              // every five out auto
    var range = 2.0              // "범위 밖만"의 범위 ±°
    var base: String?            // 📌 기준 스윙 id
    var conf = false             // 예측할 때 확신도도 묻기

    init() {}
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        fb = try c.decodeIfPresent(String.self, forKey: .fb) ?? "auto"
        range = try c.decodeIfPresent(Double.self, forKey: .range) ?? 2
        base = try c.decodeIfPresent(String.self, forKey: .base)
        conf = try c.decodeIfPresent(Bool.self, forKey: .conf) ?? false
    }
}

struct PData: Codable, Equatable {
    /// 2 = 문제·큐 구조 (11/30). 1이면 불러올 때 예전 연습을 자유 연습으로 옮김
    var v = 2
    var problems: [PProblem] = []
    var exps: [PExp] = []
    var swings: [PSwing] = []
    var days: [String: PDay] = [:]
    var set = PSet()

    init() {}
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 1
        problems = try c.decodeIfPresent([PProblem].self, forKey: .problems) ?? []
        exps = try c.decodeIfPresent([PExp].self, forKey: .exps) ?? []
        swings = try c.decodeIfPresent([PSwing].self, forKey: .swings) ?? []
        days = try c.decodeIfPresent([String: PDay].self, forKey: .days) ?? [:]
        set = try c.decodeIfPresent(PSet.self, forKey: .set) ?? PSet()
    }
}

/// 판정: + 2° 초과 열림, − 2° 미만 닫힘, 그 사이 스퀘어
enum FaceClass: String, CaseIterable {
    case o, s, c
    init(_ v: Double) { self = v > 2 ? .o : (v < -2 ? .c : .s) }
    var name: String { switch self { case .o: "열림"; case .s: "스퀘어"; case .c: "닫힘" } }
}

enum Verdict: String, CaseIterable {
    case ok, unk, no
    var name: String { switch self { case .ok: "좋았음"; case .unk: "모르겠음"; case .no: "아님" } }
}

/// 결과를 어떻게 보여줬나 (⑧ 피드백 빈도)
enum Reveal: String { case shown, hidden, bundle, quiet, alert }

extension Array where Element == Double {
    var mean: Double { isEmpty ? .nan : reduce(0, +) / Double(count) }
    var sd: Double {
        guard count > 1 else { return 0 }
        let m = mean
        return (map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(count - 1)).squareRoot()
    }
}

extension Array where Element == PSwing {
    /// 예측이 맞은 비율 (예측한 스윙만)
    var predAccuracy: Double {
        let p = filter { $0.pred != nil }
        guard !p.isEmpty else { return .nan }
        return Double(p.filter { $0.pred == FaceClass($0.imp).rawValue }.count) / Double(p.count)
    }
    var imps: [Double] { map(\.imp) }
}

/// 큐 하나의 결과 (모든 회차 스윙 합산, 레오 11/30 결정 14)
struct CueStat: Identifiable, Equatable {
    let exp: PExp
    let n: Int
    let avg: Double
    let sd: Double
    var id: String { exp.id }
    var stars: Int { exp.stars ?? 0 }
    /// 순위에 들어갈 수 있나 (10번 이상)
    var ranked: Bool { n >= Ranking.minSwings }
}

/// 문제 하나의 큐 순위: 위 3개 · 순위 대기(10번 미만) · 기록(순위 밖)
struct Ranking: Equatable {
    static let minSwings = 10
    static let topCount = 3
    var top: [CueStat] = []
    var waiting: [CueStat] = []
    var records: [CueStat] = []
    /// "내 순서"로 고정됐을 때, 평균이 위 3개 중 가장 나쁜 것보다 좋은 기록 큐 (알림용)
    var better: CueStat?
    var manual = false

    /// 평균이 0°에 가까운 순, 같으면 흩어짐이 작은 순 (docs/purpose.md 순위 규칙)
    static func byAverage(_ a: CueStat, _ b: CueStat) -> Bool {
        let x = abs(a.avg), y = abs(b.avg)
        if abs(x - y) > 0.0001 { return x < y }
        return a.sd < b.sd
    }
}
