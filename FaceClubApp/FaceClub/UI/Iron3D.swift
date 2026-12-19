import SceneKit
import simd
import UIKit

// 3D 헤드 (웹 three.js 버전을 SceneKit으로). 좌표 사슬: 세계 = root · R(q) · model
//   헤드 좌표: x = s(샤프트 축, "먼저 연다"로 방향), y = l, z = n (펌웨어와 같음)
//   모델 좌표: +X 토우, +Y 위, +Z 페이스가 보는 쪽 (뒷면 −Z). 어드레스(q = 1)에서 root·model = 단위
//   세계: +X 토우(리딩 엣지), +Y 위, +Z = 토우 × 위
//   오른손은 model이 거울(det −1) → 재질을 양면으로 그린다.

struct HeadFrame {
    var up, shaftUp, faceOut, edge, zf: SIMD3<Double>
    var faceSign: Double          // 페이스가 세계 +Z(1) / −Z(−1)
    var rootM: simd_double4x4     // 헤드 좌표 → 세계
    var modelM: simd_double4x4    // 모델 → 헤드 좌표

    init(gravity g: SIMD3<Double>) {
        let down = simd_normalize(g)
        up = -down
        let h: Double = down.x >= 0 ? 1 : -1              // 오른손 +1, 왼손 −1
        shaftUp = SIMD3(-h, 0, 0)
        let toe = SIMD3<Double>(0, h, 0)
        faceOut = SIMD3(0, 0, -h)
        let target = simd_normalize(faceOut - up * simd_dot(faceOut, up))
        var e = simd_normalize(simd_cross(up, target))
        if simd_dot(e, toe) < 0 { e = -e }
        edge = e
        let wz = simd_cross(edge, up)
        faceSign = simd_dot(wz, faceOut) >= 0 ? 1 : -1
        zf = wz * faceSign
        // root = basis(edge, up, wz)의 역 = 전치 (행 = edge, up, wz)
        rootM = simd_double4x4(rows: [SIMD4(edge, 0), SIMD4(up, 0), SIMD4(wz, 0), SIMD4(0, 0, 0, 1)])
        modelM = simd_double4x4(columns: (SIMD4(edge, 0), SIMD4(up, 0), SIMD4(zf, 0), SIMD4(0, 0, 0, 1)))
    }

    /// 호젤 축 (모델 좌표)
    var shaftInModel: SIMD3<Double> { simd_normalize(SIMD3(simd_dot(shaftUp, edge), simd_dot(shaftUp, up), simd_dot(shaftUp, zf))) }
}

extension Quat {
    var simd: simd_quatd { simd_quatd(ix: x, iy: y, iz: z, r: w) }
    var matrix: simd_double4x4 { simd_double4x4(simd) }
}

func translation(_ v: SIMD3<Double>) -> simd_double4x4 {
    var m = matrix_identity_double4x4
    m.columns.3 = SIMD4(v, 1)
    return m
}

extension simd_double4x4 {
    func point(_ p: SIMD3<Double>) -> SIMD3<Double> { let r = self * SIMD4(p, 1); return SIMD3(r.x, r.y, r.z) }
    var f4: simd_float4x4 {
        simd_float4x4(columns: (SIMD4<Float>(columns.0), SIMD4<Float>(columns.1), SIMD4<Float>(columns.2), SIMD4<Float>(columns.3)))
    }
    var scn: SCNMatrix4 { SCNMatrix4(f4) }
    var rotationOnly: simd_double4x4 { var m = self; m.columns.3 = SIMD4(0, 0, 0, 1); return m }
}

extension SIMD3 where Scalar == Double {
    var scn: SCNVector3 { SCNVector3(Float(x), Float(y), Float(z)) }
}

// MARK: - 아이언 모델

enum IronModel {
    static let loft = 30.0                 // 화면용 (7번 아이언 약 30~34°)
    static let plateBack = -0.05
    static let taper = (y0: 0.12, y1: 0.60, min: 0.45)
    static let neck = (x0: -0.26, x1: -0.44, shift: 0.02)
    static let hoselBase = SIMD2<Double>(-0.44, 0.26)
    static let hoselZ = -0.02
    static let cavityOut: [SIMD2<Double>] = [[-0.30, 0.15], [0.40, 0.17], [0.45, 0.46], [0.36, 0.565], [0.17, 0.545], [-0.22, 0.405], [-0.31, 0.33]].map { SIMD2($0[0], $0[1]) }
    static let cavityIn: [SIMD2<Double>] = [[-0.25, 0.17], [0.37, 0.19], [0.41, 0.44], [0.34, 0.525], [0.17, 0.505], [-0.19, 0.38], [-0.26, 0.31]].map { SIMD2($0[0], $0[1]) }

    struct Built {
        var club: SCNNode          // 헤드 + 호젤 + 샤프트 + 그립 (모델 좌표)
        var headOnly: SCNNode      // 헤드 + 호젤 (보조 잔상용)
        var helpers: SCNNode       // 토우 점, 페이스 화살표
        var faceArrow: SCNNode     // 페이스에 수직인 화살표 (페이스 가운데에서, 로프트만큼 위로 기울어 앞쪽)
        var faceCenter: SIMD3<Double>   // 모델 좌표
        var faceNormal: SIMD3<Double>
        var gripEnd: SIMD3<Double> // 모델 좌표
        var headCenter: SIMD3<Double>
    }

    static func smooth01(_ u0: Double) -> (Double, Double) { let u = min(1, max(0, u0)); return (u * u * (3 - 2 * u), 6 * u * (1 - u)) }

    /// 웹 formHead: 두께 테이퍼 → 로프트 기울임 → 오프셋 넥. 법선은 야코비안으로 같이 바꿈
    static func form(_ p: SIMD3<Double>, _ n0: SIMD3<Double>) -> (SIMD3<Double>, SIMD3<Double>) {
        let t = tan(loft * .pi / 180)
        let (x, y) = (p.x, p.y)
        var z = p.z
        var (nx, ny, nz) = (n0.x, n0.y, n0.z)
        if z < plateBack {
            let sm = smooth01((y - taper.y0) / (taper.y1 - taper.y0))
            let f = 1 - (1 - taper.min) * sm.0
            let fp = -(1 - taper.min) * sm.1 / (taper.y1 - taper.y0)
            let hy = (z - plateBack) * fp
            z = plateBack + (z - plateBack) * f
            ny -= (hy / f) * nz
            nz /= f
        }
        ny += t * nz
        z -= t * y
        let sb = smooth01((neck.x0 - x) / (neck.x0 - neck.x1))
        let b = sb.0, bp = -sb.1 / (neck.x0 - neck.x1)
        let k = neck.shift + t * y
        z += b * k
        nx -= bp * k * nz
        ny -= b * t * nz
        let n = simd_normalize(SIMD3(nx, ny, nz))
        return (SIMD3(x, y, z), n.x.isFinite ? n : n0)
    }

    /// 헤드 옆모습 (웹 ironOutline). inset만큼 안쪽, neck = 넥이 호젤 따라 올라가는 길이
    static func outline(sh: SIMD2<Double>, inset k: Double = 0, neckLen up: Double = 0.12) -> UIBezierPath {
        let ax = sh.x, ay = sh.y, px = ay, py = -ax, hr = 0.07
        let nTop = CGPoint(x: hoselBase.x + ax * up + px * hr, y: hoselBase.y + ay * up + py * hr)
        let nBack = CGPoint(x: hoselBase.x + ax * up - px * hr, y: hoselBase.y + ay * up - py * hr)
        let s = UIBezierPath()
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        s.move(to: P(-0.40 + k, 0.03 + k))
        s.addCurve(to: P(0.36 - k, 0.025 + k), controlPoint1: P(-0.15, 0.0 + k), controlPoint2: P(0.20, 0.0 + k))
        s.addCurve(to: P(0.535 - k, 0.30), controlPoint1: P(0.47 - k, 0.04 + k), controlPoint2: P(0.53 - k, 0.12))
        s.addCurve(to: P(0.40, 0.645 - k), controlPoint1: P(0.54 - k, 0.50), controlPoint2: P(0.51 - k, 0.62 - k))
        s.addCurve(to: P(0.18, 0.62 - k), controlPoint1: P(0.33, 0.655 - k), controlPoint2: P(0.25, 0.64 - k))
        s.addLine(to: P(-0.24 + k, 0.47 - k))
        s.addCurve(to: CGPoint(x: nTop.x + k, y: nTop.y), controlPoint1: P(-0.30 + k, 0.45 - k), controlPoint2: P(-0.33 + k, 0.44))
        s.addLine(to: nBack)
        s.addCurve(to: P(-0.40 + k, 0.03 + k), controlPoint1: P(-0.53, 0.30), controlPoint2: P(-0.50, 0.08))
        s.close()
        return s
    }

    static func roundedPoly(_ pts: [SIMD2<Double>], r: Double) -> UIBezierPath {
        let p = UIBezierPath()
        let n = pts.count
        for i in 0..<n {
            let a = pts[(i + n - 1) % n], b = pts[i], c = pts[(i + 1) % n]
            let d1 = simd_distance(a, b), d2 = simd_distance(b, c)
            let rr = min(r, d1 / 2, d2 / 2)
            let p1 = b + (a - b) * rr / d1, p2 = b + (c - b) * rr / d2
            if i == 0 { p.move(to: CGPoint(x: p1.x, y: p1.y)) } else { p.addLine(to: CGPoint(x: p1.x, y: p1.y)) }
            p.addQuadCurve(to: CGPoint(x: p2.x, y: p2.y), controlPoint: CGPoint(x: b.x, y: b.y))
        }
        p.close()
        return p
    }

    static func material(_ color: UIColor, metal: CGFloat, rough: CGFloat, clearcoat: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = metal
        m.roughness.contents = rough
        if clearcoat > 0 { m.clearCoat.contents = clearcoat; m.clearCoatRoughness.contents = 0.06 }
        m.isDoubleSided = true
        return m
    }

    /// 판 모양을 z0 ~ z0+depth로 밀어낸 뒤 formHead 변형 (chamfer는 쓰지 않음: 직접 만든 메시)
    static func extrude(_ path: UIBezierPath, depth: Double, z0: Double, chamfer: Double, mat: SCNMaterial) -> SCNNode {
        let g = PolyMesh.extrude(path, z0: z0, z1: z0 + depth) { p, n in form(p, n) }
        g.materials = [mat]
        let node = SCNNode(geometry: g)
        node.castsShadow = true
        return node
    }

    /// 회전체 (profile: [(반지름, 높이)]), +Y 축
    static func lathe(_ profile: [(Double, Double)], mat: SCNMaterial, seg: Int = 40) -> SCNGeometry {
        var vs: [SCNVector3] = [], ns: [SCNVector3] = [], idx: [UInt32] = []
        let m = profile.count
        for (j, p) in profile.enumerated() {
            let a = profile[max(0, j - 1)], b = profile[min(m - 1, j + 1)]
            let dr = b.0 - a.0, dy = b.1 - a.1
            var nr = dy, ny = -dr                     // 옆면 법선 (r, y)
            let l = (nr * nr + ny * ny).squareRoot()
            if l > 0 { nr /= l; ny /= l } else { nr = 1; ny = 0 }
            for k in 0...seg {
                let th = Double(k) / Double(seg) * 2 * .pi
                vs.append(SCNVector3(Float(p.0 * cos(th)), Float(p.1), Float(p.0 * sin(th))))
                ns.append(SCNVector3(Float(nr * cos(th)), Float(ny), Float(nr * sin(th))))
            }
        }
        for j in 0..<(m - 1) {
            for k in 0..<seg {
                let a = UInt32(j * (seg + 1) + k), b = a + UInt32(seg + 1)
                idx += [a, b, a + 1, a + 1, b, b + 1]
            }
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.materials = [mat]
        return g
    }

    static func build(_ f: HeadFrame) -> Built {
        let tl = tan(loft * .pi / 180)
        let chrome = material(.white, metal: 1, rough: 0.12)
        let satin = material(UIColor(white: 0.83, alpha: 1), metal: 1, rough: 0.38)
        let brushed = material(UIColor(white: 0.74, alpha: 1), metal: 1, rough: 0.3)
        let face = material(UIColor(white: 0.78, alpha: 1), metal: 1, rough: 0.45)
        let black = material(UIColor(white: 0.05, alpha: 1), metal: 0.4, rough: 0.18, clearcoat: 1)
        let ferrule = material(UIColor(white: 0.03, alpha: 1), metal: 0.1, rough: 0.25, clearcoat: 0.8)
        let accent = material(UIColor(red: 1, green: 0.57, blue: 0.17, alpha: 1), metal: 0.3, rough: 0.35)
        let gripMat = material(UIColor(white: 0.11, alpha: 1), metal: 0, rough: 0.85)

        let sh = f.shaftInModel
        let sh2 = simd_normalize(SIMD2(sh.x, sh.y))
        let head = SCNNode()
        head.addChildNode(extrude(outline(sh: sh2), depth: 0.05, z0: -0.05, chamfer: 0.012, mat: chrome))
        let rim = outline(sh: sh2); rim.append(roundedPoly(cavityOut, r: 0.06))
        head.addChildNode(extrude(rim, depth: 0.075, z0: -0.125, chamfer: 0.016, mat: chrome))
        let step = roundedPoly(cavityOut, r: 0.06); step.append(roundedPoly(cavityIn, r: 0.05))
        head.addChildNode(extrude(step, depth: 0.03, z0: -0.08, chamfer: 0.006, mat: satin))
        let bar = UIBezierPath()
        bar.move(to: CGPoint(x: -0.39, y: 0.04))
        bar.addCurve(to: CGPoint(x: 0.36, y: 0.035), controlPoint1: CGPoint(x: -0.15, y: 0.012), controlPoint2: CGPoint(x: 0.20, y: 0.012))
        bar.addCurve(to: CGPoint(x: 0.51, y: 0.22), controlPoint1: CGPoint(x: 0.46, y: 0.05), controlPoint2: CGPoint(x: 0.51, y: 0.12))
        bar.addLine(to: CGPoint(x: -0.40, y: 0.17)); bar.close()
        head.addChildNode(extrude(bar, depth: 0.15, z0: -0.20, chamfer: 0.02, mat: chrome))
        head.addChildNode(extrude(roundedPoly([[-0.17, 0.30], [0.36, 0.40], [0.37, 0.47], [-0.19, 0.36]].map { SIMD2($0[0], $0[1]) }, r: 0.03), depth: 0.028, z0: -0.085, chamfer: 0.005, mat: brushed))
        head.addChildNode(extrude(roundedPoly([[-0.20, 0.19], [0.36, 0.205], [0.37, 0.37], [-0.21, 0.255]].map { SIMD2($0[0], $0[1]) }, r: 0.035), depth: 0.03, z0: -0.085, chamfer: 0.006, mat: black))
        head.addChildNode(extrude(outline(sh: sh2, inset: 0.013), depth: 0.003, z0: 0.012, chamfer: 0, mat: face))   // 페이스 판
        // 주황 표시 (뒷면임을 알아보게)
        let dot = SCNNode(geometry: SCNCylinder(radius: 0.018, height: 0.003)); dot.geometry?.materials = [accent]
        let dz = -0.05 - 0.075 * (1 - (1 - taper.min) * smooth01((0.29 - taper.y0) / (taper.y1 - taper.y0)).0) - 0.002 - tl * 0.29
        dot.position = SCNVector3(0.31, 0.29, Float(dz))
        dot.eulerAngles = SCNVector3(Float(.pi / 2 - loft * .pi / 180), 0, 0)
        head.addChildNode(dot)

        // 호젤 · 페럴 · 샤프트 · 그립 (샤프트 축 방향)
        let base = SIMD3(hoselBase.x, hoselBase.y, hoselZ)
        let rot = simd_quatd(from: SIMD3(0, 1, 0), to: sh)
        func latheNode(_ prof: [(Double, Double)], _ mat: SCNMaterial, at start: SIMD3<Double>) -> (SCNNode, SIMD3<Double>) {
            let n = SCNNode(geometry: lathe(prof, mat: mat))
            n.simdOrientation = simd_quatf(ix: Float(rot.imag.x), iy: Float(rot.imag.y), iz: Float(rot.imag.z), r: Float(rot.real))
            n.simdPosition = SIMD3<Float>(start)
            n.castsShadow = true
            return (n, start + sh * prof.last!.1)
        }
        let (hosel, hoselTop) = latheNode([(0, -0.16), (0.075, -0.16), (0.112, -0.06), (0.104, 0.06), (0.09, 0.16), (0.076, 0.28), (0.065, 0.48), (0.058, 0.66), (0, 0.66)], chrome, at: base)
        head.addChildNode(hosel)
        let (fer, ferTop) = latheNode([(0, 0), (0.058, 0), (0.054, 0.06), (0.044, 0.20), (0, 0.20)], ferrule, at: hoselTop)
        let (shaft, shaftEnd) = latheNode([(0, 0), (0.034, 0), (0.033, 1.2), (0.031, 3.2), (0, 3.2)], chrome, at: ferTop)
        let gripStart = shaftEnd - sh * 0.95
        let (grip, _) = latheNode([(0, 0), (0.045, 0), (0.047, 0.15), (0.052, 0.85), (0.056, 0.97), (0.05, 1.0), (0, 1.0)], gripMat, at: gripStart)

        let club = SCNNode()
        club.addChildNode(head)
        for n in [fer, shaft, grip] { club.addChildNode(n) }
        // 보조 표시: 토우 점, 페이스 방향 화살표 (모델과 함께 돎)
        let helpers = SCNNode()
        let toe = SCNNode(geometry: SCNSphere(radius: 0.026)); toe.geometry?.firstMaterial = unlit(C3D.neutral)   // 금색은 임팩트에만 (12/19)
        toe.simdPosition = SIMD3<Float>(0.575, 0.34, Float(-0.05 - tl * 0.34))
        helpers.addChildNode(toe)
        // 페이스 법선: 페이스 면 z' = z − tan(loft)·y 이므로 법선 ∝ (0, tan(loft), 1)
        let faceNormal = simd_normalize(SIMD3<Double>(0, tl, 1))
        func faceArrowNode(len: Double, thick: Double = 1) -> SCNNode {
            let a = arrow(dir: faceNormal, len: len, color: arrowColor, thick: thick)
            a.simdPosition = SIMD3<Float>(0.03, 0.30, Float(0.016 - tl * 0.30))    // 페이스 판 앞면 가운데
            return a
        }
        helpers.addChildNode(faceArrowNode(len: 1.5, thick: 2.4))

        // 잔상용 화살표는 멀리서 보므로 굵고 길게
        return Built(club: club, headOnly: head, helpers: helpers, faceArrow: faceArrowNode(len: 3.2, thick: 5),
                     faceCenter: SIMD3(0.03, 0.30, 0.016 - tl * 0.30), faceNormal: faceNormal, gripEnd: gripStart + sh * 1.0,
                     headCenter: SIMD3(0.03, 0.30, -0.025 - tl * 0.30))
    }

    /// 페이스 수직 화살표 기본색 (판정이 정해지기 전). 판정이 있으면 tint(_:_:)로 그때 판정색 (12/19 색표, 예전 분홍)
    static let arrowColor = C3D.neutral

    /// 노드 안 모든 도형을 한 색으로. clone()은 도형·재질을 같이 쓰므로 바꿀 때 복사해서 다른 노드에 번지지 않게
    static func tint(_ node: SCNNode, _ c: UIColor) {
        node.enumerateHierarchy { n, _ in
            guard let g = n.geometry else { return }
            if (g.firstMaterial?.diffuse.contents as? UIColor) == c { return }
            let g2 = g.copy() as! SCNGeometry
            g2.materials = [unlit(c)]
            n.geometry = g2
        }
    }

    /// 점선 화살표 (목표 방향). 짧은 원기둥 여러 개 + 원뿔
    static func dashedArrow(dir: SIMD3<Double>, len: Double, color: UIColor, dash: Double = 0.14, gap: Double = 0.1) -> SCNNode {
        let g = SCNNode()
        let headLen = 0.16
        var y = 0.0
        while y + dash <= len - headLen {
            let seg = SCNNode(geometry: SCNCylinder(radius: 0.014, height: dash))
            seg.geometry?.firstMaterial = unlit(color)
            seg.position.y = Float(y + dash / 2)
            g.addChildNode(seg)
            y += dash + gap
        }
        let tip = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.05, height: headLen))
        tip.geometry?.firstMaterial = unlit(color)
        tip.position.y = Float(len - headLen / 2)
        g.addChildNode(tip)
        let q = simd_quatd(from: SIMD3(0, 1, 0), to: simd_normalize(dir))
        g.simdOrientation = simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
        return g
    }

    static func unlit(_ c: UIColor) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = c; m.isDoubleSided = true; return m
    }

    /// 굵은 화살표 (원기둥 + 원뿔)
    static func arrow(dir: SIMD3<Double>, len: Double, color: UIColor, thick: Double = 1) -> SCNNode {
        let g = SCNNode()
        let headLen = 0.16 * thick
        let body = SCNNode(geometry: SCNCylinder(radius: 0.016 * thick, height: len - headLen))
        body.position.y = Float((len - headLen) / 2)
        let tip = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.05 * thick, height: headLen))
        tip.position.y = Float(len - headLen / 2)
        body.geometry?.firstMaterial = unlit(color); tip.geometry?.firstMaterial = unlit(color)
        g.addChildNode(body); g.addChildNode(tip)
        let q = simd_quatd(from: SIMD3(0, 1, 0), to: simd_normalize(dir))
        g.simdOrientation = simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
        return g
    }

    /// 점들을 지나는 관 (병렬 이동 프레임)
    static func tube(_ pts: [SIMD3<Double>], radius: Double, color: UIColor, radial: Int = 10) -> SCNGeometry? {
        guard pts.count >= 2 else { return nil }
        var vs: [SCNVector3] = [], ns: [SCNVector3] = [], idx: [UInt32] = []
        var t0 = simd_normalize(pts[1] - pts[0])
        var nrm = simd_normalize(simd_cross(t0, abs(t0.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
        for i in pts.indices {
            let t = simd_normalize(pts[min(i + 1, pts.count - 1)] - pts[max(i - 1, 0)])
            if i > 0 {
                let axis = simd_cross(t0, t)
                if simd_length(axis) > 1e-9 {
                    let ang = acos(max(-1, min(1, simd_dot(t0, t))))
                    nrm = simd_act(simd_quatd(angle: ang, axis: simd_normalize(axis)), nrm)
                }
            }
            t0 = t
            let bin = simd_cross(t, nrm)
            for k in 0...radial {
                let th = Double(k) / Double(radial) * 2 * .pi
                let d = nrm * cos(th) + bin * sin(th)
                vs.append((pts[i] + d * radius).scn); ns.append(d.scn)
            }
        }
        for i in 0..<(pts.count - 1) {
            for k in 0..<radial {
                let a = UInt32(i * (radial + 1) + k), b = a + UInt32(radial + 1)
                idx += [a, b, a + 1, a + 1, b, b + 1]
            }
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.firstMaterial = unlit(color)
        return g
    }

    static func line(_ a: SIMD3<Double>, _ b: SIMD3<Double>, color: UIColor) -> SCNNode {
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: [a.scn, b.scn])], elements: [SCNGeometryElement(indices: [UInt32(0), 1], primitiveType: .line)])
        g.firstMaterial = unlit(color)
        return SCNNode(geometry: g)
    }

    /// 금속 반사용 스튜디오 환경 (어두운 배경 + 큰 흰 조명판)
    static func environment() -> UIImage {
        let size = CGSize(width: 1024, height: 512)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let g = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()
            let grad = CGGradient(colorsSpace: cs, colors: [UIColor(white: 0.35, alpha: 1).cgColor, UIColor(white: 0.08, alpha: 1).cgColor, UIColor(white: 0.03, alpha: 1).cgColor] as CFArray, locations: [0, 0.5, 1])!
            g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            UIColor(white: 1, alpha: 0.95).setFill()
            g.fill(CGRect(x: 380, y: 30, width: 300, height: 90))          // 위 조명판
            UIColor(white: 0.9, alpha: 0.8).setFill()
            g.fill(CGRect(x: 60, y: 170, width: 120, height: 160))         // 옆 조명판
            g.fill(CGRect(x: 760, y: 190, width: 90, height: 120))
        }
    }

    /// 잔상 구간 이름표 (이름 + open)
    static func label(_ name: String, open: Double, impact: Bool) -> SCNNode {
        let w: CGFloat = 220, h: CGFloat = 96
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { _ in
            let p = NSMutableParagraphStyle(); p.alignment = .center
            let c = C3D.face(open)
            (name as NSString).draw(in: CGRect(x: 0, y: 4, width: w, height: 40), withAttributes: [
                .font: UIFont.systemFont(ofSize: impact ? 34 : 28, weight: impact ? .bold : .regular),
                .foregroundColor: impact ? C3D.impact : UIColor(white: 0.85, alpha: 1), .paragraphStyle: p])
            (Fmt.deg(open) as NSString).draw(in: CGRect(x: 0, y: 46, width: w, height: 46), withAttributes: [
                .font: UIFont.systemFont(ofSize: impact ? 38 : 30, weight: .heavy), .foregroundColor: c, .paragraphStyle: p])
        }
        let plane = SCNPlane(width: impact ? 1.7 : 1.4, height: impact ? 0.74 : 0.61)
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = img; m.isDoubleSided = true
        m.readsFromDepthBuffer = false
        plane.firstMaterial = m
        let n = SCNNode(geometry: plane)
        n.constraints = [SCNBillboardConstraint()]
        n.renderingOrder = 10
        return n
    }
}
