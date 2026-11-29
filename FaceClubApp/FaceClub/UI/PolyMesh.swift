import SceneKit
import simd
import UIKit

/// 판 모양(구멍 포함)을 직접 밀어내 삼각형으로 만든다.
/// SCNShape는 정점을 렌더러 안에서만 만들어서(sources의 vectorCount = 0) 헤드 변형(formHead)을 할 수 없음 → 직접 만듦.
enum PolyMesh {
    typealias P = SIMD2<Double>

    /// 곡선을 잘게 나눠 닫힌 윤곽 목록으로
    static func contours(_ path: UIBezierPath, steps: Int = 10) -> [[P]] {
        var out: [[P]] = []
        var cur: [P] = []
        var last = P(0, 0)
        func v(_ c: CGPoint) -> P { P(Double(c.x), Double(c.y)) }
        path.cgPath.applyWithBlock { el in
            let e = el.pointee, p = e.points
            switch e.type {
            case .moveToPoint:
                if cur.count > 2 { out.append(cur) }
                cur = [v(p[0])]; last = v(p[0])
            case .addLineToPoint:
                let q = v(p[0]); cur.append(q); last = q
            case .addQuadCurveToPoint:
                let c = v(p[0]), q = v(p[1])
                for i in 1...steps { let t = Double(i) / Double(steps); cur.append((1 - t) * (1 - t) * last + 2 * (1 - t) * t * c + t * t * q) }
                last = q
            case .addCurveToPoint:
                let c1 = v(p[0]), c2 = v(p[1]), q = v(p[2])
                for i in 1...steps {
                    let t = Double(i) / Double(steps), u = 1 - t
                    cur.append(u * u * u * last + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * q)
                }
                last = q
            case .closeSubpath:
                if cur.count > 2 { out.append(cur) }
                cur = []
            @unknown default: break
            }
        }
        if cur.count > 2 { out.append(cur) }
        return out.map { c in
            var d: [P] = []
            for p in c where d.last.map({ simd_distance($0, p) > 1e-7 }) ?? true { d.append(p) }
            if let f = d.first, let l = d.last, simd_distance(f, l) < 1e-7 { d.removeLast() }
            return d
        }.filter { $0.count >= 3 }
    }

    static func area(_ c: [P]) -> Double {
        var a = 0.0
        for i in c.indices { let p = c[i], q = c[(i + 1) % c.count]; a += p.x * q.y - q.x * p.y }
        return a / 2
    }

    static func cross(_ a: P, _ b: P) -> Double { a.x * b.y - a.y * b.x }

    /// 구멍을 바깥 윤곽에 이어 붙여 하나의 다각형으로 (가장 오른쪽 점에서 +x로 쏜 선이 만나는 바깥 변의 끝점과 연결)
    static func merge(_ outer: [P], _ holes: [[P]]) -> [P] {
        var poly = outer
        for h in holes.sorted(by: { ($0.map(\.x).max() ?? 0) > ($1.map(\.x).max() ?? 0) }) {
            let mi = h.indices.max { h[$0].x < h[$1].x }!
            let M = h[mi]
            var best = Double.infinity, bi = -1
            for i in poly.indices {
                let a = poly[i], b = poly[(i + 1) % poly.count]
                guard (a.y > M.y) != (b.y > M.y) else { continue }
                let x = a.x + (M.y - a.y) * (b.x - a.x) / (b.y - a.y)
                if x >= M.x && x - M.x < best { best = x - M.x; bi = a.x > b.x ? i : (i + 1) % poly.count }
            }
            guard bi >= 0 else { continue }
            let hr = Array(h[mi...] + h[..<mi]) + [M]
            poly = Array(poly[...bi]) + hr + [poly[bi]] + Array(poly[(bi + 1)...])
        }
        return poly
    }

    static func inTri(_ p: P, _ a: P, _ b: P, _ c: P) -> Bool {
        let d1 = cross(b - a, p - a), d2 = cross(c - b, p - b), d3 = cross(a - c, p - c)
        return d1 > 1e-12 && d2 > 1e-12 && d3 > 1e-12
    }

    /// 귀 자르기 (반시계 다각형)
    static func earClip(_ p: [P]) -> [UInt32] {
        var idx = Array(p.indices), out: [UInt32] = []
        var guardN = 0
        while idx.count > 3 && guardN < 20000 {
            guardN += 1
            var cut = false
            let n = idx.count
            for k in 0..<n {
                let i0 = idx[(k + n - 1) % n], i1 = idx[k], i2 = idx[(k + 1) % n]
                let a = p[i0], b = p[i1], c = p[i2]
                if cross(b - a, c - b) <= 1e-12 { continue }
                var inside = false
                for j in idx where j != i0 && j != i1 && j != i2 {
                    let q = p[j]
                    if q == a || q == b || q == c { continue }
                    if inTri(q, a, b, c) { inside = true; break }
                }
                if inside { continue }
                out += [UInt32(i0), UInt32(i1), UInt32(i2)]
                idx.remove(at: k)
                cut = true
                break
            }
            if !cut {   // 퇴화: 남은 것은 부채꼴로 (드묾)
                for k in 1..<(idx.count - 1) { out += [UInt32(idx[0]), UInt32(idx[k]), UInt32(idx[k + 1])] }
                return out
            }
        }
        if idx.count == 3 { out += idx.map(UInt32.init) }
        return out
    }

    /// z0 ~ z1로 밀어낸 뒤 각 정점·법선에 transform 적용
    static func extrude(_ path: UIBezierPath, z0: Double, z1: Double,
                        transform: (SIMD3<Double>, SIMD3<Double>) -> (SIMD3<Double>, SIMD3<Double>)) -> SCNGeometry {
        var cs = contours(path)
        guard !cs.isEmpty else { return SCNGeometry() }
        let oi = cs.indices.max { abs(area(cs[$0])) < abs(area(cs[$1])) }!
        var outer = cs.remove(at: oi)
        if area(outer) < 0 { outer.reverse() }
        let holes = cs.map { area($0) > 0 ? Array($0.reversed()) : $0 }
        let merged = merge(outer, holes)
        let tris = earClip(merged)

        var pos: [SIMD3<Double>] = [], nor: [SIMD3<Double>] = [], idx: [UInt32] = []
        // 앞·뒤 판
        let base = UInt32(0)
        for p in merged { pos.append(SIMD3(p.x, p.y, z1)); nor.append(SIMD3(0, 0, 1)) }
        idx += tris.map { $0 + base }
        let back = UInt32(pos.count)
        for p in merged { pos.append(SIMD3(p.x, p.y, z0)); nor.append(SIMD3(0, 0, -1)) }
        for t in stride(from: 0, to: tris.count, by: 3) { idx += [tris[t] + back, tris[t + 2] + back, tris[t + 1] + back] }
        // 옆면 (바깥은 반시계, 구멍은 시계 → 변의 오른쪽이 재료 바깥)
        for c in [outer] + holes {
            let n = c.count
            let en: [P] = (0..<n).map { i in let d = c[(i + 1) % n] - c[i]; return simd_normalize(P(d.y, -d.x)) }
            for i in 0..<n {
                let j = (i + 1) % n
                let a = c[i], b = c[j], e = en[i]
                let na = simd_dot(en[(i + n - 1) % n], e) > 0.6 ? simd_normalize(en[(i + n - 1) % n] + e) : e
                let nb = simd_dot(en[j], e) > 0.6 ? simd_normalize(en[j] + e) : e
                let s = UInt32(pos.count)
                pos += [SIMD3(a.x, a.y, z0), SIMD3(b.x, b.y, z0), SIMD3(b.x, b.y, z1), SIMD3(a.x, a.y, z1)]
                nor += [SIMD3(na.x, na.y, 0), SIMD3(nb.x, nb.y, 0), SIMD3(nb.x, nb.y, 0), SIMD3(na.x, na.y, 0)]
                idx += [s, s + 1, s + 2, s, s + 2, s + 3]
            }
        }
        var vs: [SCNVector3] = [], ns: [SCNVector3] = []
        for i in pos.indices {
            let r = transform(pos[i], nor[i])
            vs.append(r.0.scn); ns.append(r.1.scn)
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }
}
