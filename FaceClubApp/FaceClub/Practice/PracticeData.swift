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

    init(id: String, text: String, start: Double, ended: Double? = nil, verdict: String? = nil, memo: String = "", parent: String? = nil) {
        self.id = id; self.text = text; self.start = start; self.ended = ended; self.verdict = verdict; self.memo = memo; self.parent = parent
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
    }
}

struct PDay: Codable, Equatable {
    var next: String?
    var used: Bool?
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
    var v = 1
    var exps: [PExp] = []
    var swings: [PSwing] = []
    var days: [String: PDay] = [:]
    var set = PSet()

    init() {}
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 1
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
