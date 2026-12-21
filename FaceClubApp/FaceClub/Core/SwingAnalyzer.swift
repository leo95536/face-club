import Foundation

/// 스윙 중 받은 헤드 샘플 (20Hz)
struct HeadSample {
    var t: Double          // 초
    var q: Quat
    var open: Double, loft: Double, lie: Double
}

struct FilmCut {
    var name: String
    var i: Int
    var t: Double
    var q: Quat
    var open: Double, loft: Double, lie: Double
    var interp = false
}

struct Film {
    var cuts: [FilmCut]
    var auto: Bool
    var dur: Double
    var peak: Double          // 최대 회전 속도 °/s
    var samples: [HeadSample]
    var impactIndex: Int?     // cuts 안의 임팩트 위치 (자동 구분일 때 5)
    var board: BoardImpact?   // 보드가 잡은 임팩트로 바꿨으면 그 값

    var impact: FilmCut? { impactIndex.map { cuts[$0] } }
}

/// 회전량으로 스윙 단계를 나누고 임팩트를 찾는다 (face_monitor.html analyzeFilm과 같은 계산)
enum SwingAnalyzer {
    static let minDuration = 0.3
    static let minSamples = 6
    static let minPeakDps = 150.0
    static let sampleStep = 0.05     // 펌웨어 HEAD_SEND_MS (20Hz)
    static let names = ["어드레스", "테이크어웨이", "하프웨이백", "톱", "다운스윙", "임팩트", "팔로스루", "피니시"]

    static func analyze(_ sm: [HeadSample]) -> Film? {
        let n = sm.count
        guard n >= minSamples else { return nil }
        let dur = sm[n - 1].t - sm[0].t
        guard dur >= minDuration else { return nil }

        // 속도는 수신 시각이 아니라 전송 간격(50ms) 기준. 알림이 몰려 와도 튀지 않게. 3샘플 이동평균
        var step = [0.0], cum = [0.0]
        for i in 1..<n {
            let a = sm[i - 1].q.angleDeg(to: sm[i].q)
            step.append(a)
            cum.append(cum[i - 1] + a)
        }
        var speed = [Double](repeating: 0, count: n)
        for i in 1..<n {
            let lo = max(1, i - 1), hi = min(n - 1, i + 1)
            var sum = 0.0
            for k in lo...hi { sum += step[k] }
            speed[i] = sum / Double(hi - lo + 1) / sampleStep
        }
        let peak = speed.max() ?? 0
        guard peak >= minPeakDps else { return nil }   // 천천히 자세만 바꾼 것은 스윙이 아님

        func idxAtCum(_ c: Double) -> Int {
            var best = 0
            for i in 0..<n where abs(cum[i] - c) < abs(cum[best] - c) { best = i }
            return best
        }
        // 임팩트: 가장 빠른 순간 앞뒤 2샘플 중 어드레스 자세에 가장 가까운 샘플
        let iPeak = speed.firstIndex(of: peak) ?? 0
        var iImp = iPeak
        let lo = max(1, iPeak - 2), hi = min(n - 2, iPeak + 2)
        if lo <= hi {
            for i in lo...hi where sm[0].q.angleDeg(to: sm[i].q) < sm[0].q.angleDeg(to: sm[iImp].q) { iImp = i }
        }
        // 12/21 실기기: 가장 빠른 순간과 임팩트가 2샘플 넘게 떨어지기도 함 (어드레스와 53°·73° 샘플을 고름)
        // → 백스윙으로 120° 넘게 멀어진 뒤 어드레스에 가장 가까워진 샘플 (90° 안일 때만)
        let dist = sm.map { sm[0].q.angleDeg(to: $0.q) }
        if let iFar = dist.firstIndex(where: { $0 >= 120 }), iFar < n - 2 {
            var best = iFar
            for i in iFar...(n - 2) where dist[i] < dist[best] { best = i }
            if dist[best] < 90 { iImp = best }
        }
        // 톱: 임팩트 전, 백스윙이 어느 정도 진행된 뒤 회전이 가장 느린 곳
        var iTop = -1
        if iImp > 1 {
            for i in 1..<iImp {
                if cum[i] < 0.15 * cum[iImp] { continue }
                if iTop < 0 || speed[i] < speed[iTop] { iTop = i }
            }
        }
        let auto = iTop > 0 && cum[iTop] >= 25 && speed[iTop] < 0.5 * peak && iImp - iTop >= 1

        var idx: [Int]
        if auto {
            idx = [0, idxAtCum(cum[iTop] / 3), idxAtCum(cum[iTop] * 2 / 3), iTop,
                   idxAtCum((cum[iTop] + cum[iImp]) / 2), iImp,
                   idxAtCum((cum[iImp] + cum[n - 1]) / 2), n - 1]
            for k in 1..<idx.count { idx[k] = max(idx[k], idx[k - 1]) }   // 순서 유지
        } else {
            idx = (0..<8).map { k in
                let tt = sm[0].t + dur * Double(k) / 7
                var best = 0
                for i in 0..<n where abs(sm[i].t - tt) < abs(sm[best].t - tt) { best = i }
                return best
            }
        }
        var cuts = idx.enumerated().map { k, i in
            FilmCut(name: auto ? names[k] : "\(k + 1)/8", i: i, t: sm[i].t - sm[0].t, q: sm[i].q,
                    open: sm[i].open, loft: sm[i].loft, lie: sm[i].lie)
        }
        // 임팩트 보간: 이웃 샘플 사이를 slerp로 훑어 어드레스 자세에 가장 가까워지는 순간의 값을 선형 보간
        if auto {
            var best: (d: Double, a: HeadSample, b: HeadSample, u: Double, q: Quat)?
            for pr in [(iImp - 1, iImp), (iImp, iImp + 1)] where pr.0 >= 0 && pr.1 < n {
                let a = sm[pr.0], b = sm[pr.1]
                for k in 0...50 {
                    let u = Double(k) / 50
                    let qq = Quat.slerp(a.q, b.q, u)
                    let d = sm[0].q.angleDeg(to: qq)
                    if best == nil || d < best!.d { best = (d, a, b, u, qq) }
                }
            }
            if let b = best {
                let L = { (x: Double, y: Double) in x + (y - x) * b.u }
                cuts[5].q = b.q
                cuts[5].t = L(b.a.t, b.b.t) - sm[0].t
                cuts[5].open = L(b.a.open, b.b.open)
                cuts[5].loft = L(b.a.loft, b.b.loft)
                cuts[5].lie = L(b.a.lie, b.b.lie)
                cuts[5].interp = true
            }
        }
        return Film(cuts: cuts, auto: auto, dur: dur, peak: peak, samples: sm, impactIndex: auto ? 5 : nil)
    }

    /// 보드가 300Hz로 잡은 임팩트로 임팩트 장면을 바꿈 (12/22 D39). t: 앱 샘플 시각 기준 임팩트 순간
    /// 자동 구분이면 6번째 장면(임팩트)을, 아니면 시각이 가장 가까운 장면을 임팩트로
    static func withBoardImpact(_ film: Film, _ b: BoardImpact, at t: Double) -> Film {
        var f = film
        let sm = f.samples
        guard !sm.isEmpty else { return f }
        var i = 0
        for k in 0..<sm.count where abs(sm[k].t - t) < abs(sm[i].t - t) { i = k }
        let k: Int
        if let ki = f.impactIndex {
            k = ki
            let lo = ki > 0 ? f.cuts[ki - 1].i : 0
            let hi = ki + 1 < f.cuts.count ? f.cuts[ki + 1].i : sm.count - 1
            i = min(max(i, lo), hi)
        } else {
            var best = 0
            for c in 0..<f.cuts.count where abs(f.cuts[c].i - i) < abs(f.cuts[best].i - i) { best = c }
            k = best
            f.impactIndex = k
        }
        f.cuts[k] = FilmCut(name: f.auto ? names[5] : "임팩트", i: i, t: t - sm[0].t,
                            q: Quat.fromPose(open: b.open, loft: b.loft, lie: b.lie),
                            open: b.open, loft: b.loft, lie: b.lie, interp: true)
        f.board = b
        return f
    }
}
