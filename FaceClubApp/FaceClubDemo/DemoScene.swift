import SceneKit
import simd
import SwiftUI

/// 데모용 3D 장면: 헤드만 그린다 (손·그립·샤프트 없음 — 센서는 헤드에만 있음).
/// 본 앱 Scene3D(Swing3DView.swift)와 같은 좌표 사슬·조명·아이언 모델(IronModel)을 쓰고, 그리는 것만 줄였다.
///   실시간: 헤드 + 토우 점 + 페이스 화살표 + 바닥 격자 + 타깃 화살표
///   잔상: 백스윙 원(주황)과 다운스윙 원(보라)을 나란히, 임팩트 헤드만 진하게 + 금색 테 + 이름표
final class DemoScene {
    static let ghostDeg = 45.0          // 잔상 보는 방향: 정면에서 타깃 쪽으로 45° (본 앱 기본과 같음)
    static let liveDeg = 90.0           // 실시간 보는 방향 (본 앱 Scene3D.obliqueDeg와 같음)
    static let downShift = 2.15         // 다운스윙 원을 오른쪽으로 옮기는 거리 (헤드~회전 중심 거리 배수)
    static let extra = [2, 2, 2, 2, 5, 3, 2]   // 단계 사이 연한 헤드 수
    // 색은 Theme.swift C3D 뜻 이름만 (12/19 색표): 백스윙 회색 · 다운스윙 흰색 · 임팩트 노랑 · 목표 회색 점선 · 페이스 화살표 = 판정색

    let scene = SCNScene()
    let camera = SCNNode()
    private let root = SCNNode(), pivot = SCNNode(), modelNode = SCNNode()
    private let grid = SCNNode()
    private var targetArrow: SCNNode?
    private var frame: HeadFrame?
    private var built: IronModel.Built?
    private var frameKey = ""

    // 잔상
    private var ghost: SCNNode?
    private var tubes: [(node: SCNNode, i: Int)] = []
    private var heads: [(node: SCNNode, s: Double)] = []
    private var impactParts: [SCNNode] = []
    private var dirParts: [(node: SCNNode, s: Double)] = []   // 이동 방향 표시 (재생 위치를 지나면 보임)
    private(set) var dirArrows: [(name: String, from: SIMD3<Double>, to: SIMD3<Double>)] = []   // 테스트용: 화살표 시작·끝
    private var mover = SCNNode()
    private var samples: [Quat] = []
    private var impactS = 0.0
    private var clubMatrix: ((Quat, SIMD3<Double>) -> simd_double4x4)?
    private var centerAt: ((Double) -> SIMD3<Double>)?
    private(set) var center = SIMD3<Double>(0, 0, 0), center2 = SIMD3<Double>(0, 0, 0)

    init() {
        scene.background.contents = UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1)
        scene.lightingEnvironment.contents = IronModel.environment()
        scene.lightingEnvironment.intensity = 1.2
        let cam = SCNCamera(); cam.fieldOfView = 32; cam.zNear = 0.05; cam.zFar = 200
        camera.camera = cam
        scene.rootNode.addChildNode(camera)

        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 250
        amb.light!.color = UIColor(red: 0.81, green: 0.88, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(amb)
        let key = SCNNode(); key.light = SCNLight(); key.light!.type = .directional; key.light!.intensity = 1400
        key.light!.castsShadow = true; key.light!.shadowMode = .deferred; key.light!.shadowColor = UIColor(white: 0, alpha: 0.45)
        key.light!.shadowRadius = 4; key.light!.orthographicScale = 3
        key.simdPosition = SIMD3(-2.5, 5, 3); key.simdLook(at: .zero)
        scene.rootNode.addChildNode(key)
        let rim = SCNNode(); rim.light = SCNLight(); rim.light!.type = .directional; rim.light!.intensity = 500
        rim.light!.color = UIColor(red: 0.62, green: 0.72, blue: 1, alpha: 1)
        rim.simdPosition = SIMD3(3, 2, -4); rim.simdLook(at: .zero)
        scene.rootNode.addChildNode(rim)

        let floor = SCNNode(geometry: SCNPlane(width: 12, height: 12))
        floor.eulerAngles.x = -.pi / 2
        let fm = SCNMaterial(); fm.lightingModel = .shadowOnly; floor.geometry?.firstMaterial = fm
        scene.rootNode.addChildNode(floor)
        for i in -6...6 {
            let a = Double(i) * 0.5
            grid.addChildNode(IronModel.line(SIMD3(a, -0.002, -3), SIMD3(a, -0.002, 3), color: UIColor(white: 0.2, alpha: 1)))
            grid.addChildNode(IronModel.line(SIMD3(-3, -0.002, a), SIMD3(3, -0.002, a), color: UIColor(white: 0.2, alpha: 1)))
        }
        scene.rootNode.addChildNode(grid)
        root.addChildNode(pivot); pivot.addChildNode(modelNode)
        scene.rootNode.addChildNode(root)
    }

    /// 손 방향(중력)이 바뀌면 헤드를 다시 만든다 (오른손·왼손)
    @discardableResult
    func setGravity(_ g: SIMD3<Double>) -> Bool {
        let key = String(format: "%.2f,%.2f,%.2f", g.x, g.y, g.z)
        guard key != frameKey else { return false }
        frameKey = key
        let f = HeadFrame(gravity: g)
        frame = f
        modelNode.childNodes.forEach { $0.removeFromParentNode() }
        root.simdTransform = f.rootM.f4
        modelNode.simdTransform = f.modelM.f4
        let b = IronModel.build(f)
        built = b
        modelNode.addChildNode(b.headOnly.clone())
        modelNode.addChildNode(b.helpers)
        targetArrow?.removeFromParentNode()
        let ta = IronModel.dashedArrow(dir: SIMD3(0, 0, f.faceSign), len: 2.3, color: C3D.target)
        ta.simdPosition = SIMD3<Float>(0, 0.02, Float(0.3 * f.faceSign))
        scene.rootNode.addChildNode(ta)
        targetArrow = ta
        ghost?.removeFromParentNode(); ghost = nil
        faceKey = nil
        return true
    }

    private var faceKey: FaceClass?
    /// 실시간 페이스 화살표 = 지금 판정색
    func setFaceColor(_ open: Double) {
        guard open.isFinite, let arrow = built?.helpers.childNodes.last else { return }
        let k = FaceClass(open)
        guard k != faceKey else { return }
        faceKey = k
        IronModel.tint(arrow, k.color3D)
    }

    func setLive(_ q: Quat) {
        pivot.simdOrientation = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
    }

    /// 수평 방향: 정면(+X, 토우 쪽)에서 타깃 쪽으로 deg만큼 돌린 쪽
    private func clockDir(_ deg: Double) -> SIMD3<Double> {
        let a = deg * .pi / 180, fs = frame?.faceSign ?? 1
        return SIMD3(cos(a), 0, sin(a) * fs)
    }

    private func place(theta: Double, phi: Double, r: Double, look: SIMD3<Double>) {
        let p = look + r * SIMD3(cos(phi) * sin(theta), sin(phi), cos(phi) * cos(theta))
        camera.simdPosition = SIMD3<Float>(p)
        camera.simdLook(at: SIMD3<Float>(look), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }

    /// 실시간 보기: 잔상 숨기고 헤드를 눈높이 사선에서
    func showLive() {
        ghost?.isHidden = true
        root.isHidden = false
        grid.isHidden = false
        targetArrow?.isHidden = false
        let d = clockDir(Self.liveDeg)
        place(theta: atan2(d.x, d.z), phi: 6 * .pi / 180, r: 4.4, look: SIMD3(0, 0.3, 0))
    }

    /// 잔상 보기: 두 원이 다 들어오게 멀리서
    func showGhost() {
        ghost?.isHidden = false
        root.isHidden = true
        grid.isHidden = true
        targetArrow?.isHidden = true
        let d = clockDir(Self.ghostDeg)
        place(theta: atan2(d.x, d.z), phi: 0.08, r: 40, look: (center + center2) / 2)
    }

    // MARK: - 잔상

    /// 잔상 만들기 (그립 끝을 회전 중심으로 쓰되 그리지는 않음)
    func buildGhost(film: Film) {
        guard let f = frame, let b = built else { return }
        ghost?.removeFromParentNode()
        let g = SCNNode()
        let G = f.modelM.point(b.gripEnd), Hc = f.modelM.point(b.headCenter)
        let rootRot = f.rootM.rotationOnly
        let C = rootRot.point(G - Hc)                      // 어드레스 때 헤드가 원점에 오게
        let R0 = simd_length(Hc - G)
        let gd = clockDir(Self.ghostDeg)
        let right = SIMD3(gd.z, 0, -gd.x)                  // 잔상 시점에서 화면 오른쪽
        let C2 = C + right * (Self.downShift * R0)
        center = C; center2 = C2
        let iTop = Double(film.cuts[3].i)
        let ctrAt: (Double) -> SIMD3<Double> = { s in s > iTop ? C2 : C }
        centerAt = ctrAt
        let cm: (Quat, SIMD3<Double>) -> simd_double4x4 = { q, c in
            translation(c) * f.rootM * q.matrix * translation(-G) * f.modelM
        }
        clubMatrix = cm
        func headWorld(_ q: Quat, _ c: SIMD3<Double>) -> SIMD3<Double> { (rootRot * q.matrix).point(Hc - G) + c }

        let sm = film.samples
        samples = sm.map(\.q)
        func poseAt(_ s: Double) -> Quat {
            let i0 = min(Int(s), sm.count - 1), i1 = min(i0 + 1, sm.count - 1)
            return Quat.slerp(sm[i0].q, sm[i1].q, s - Double(i0))
        }
        heads = []; tubes = []; impactParts = []; dirParts = []; dirArrows = []

        // 단계 헤드 8개 (임팩트만 진하게) + 사이사이 연한 헤드
        for (k, c) in film.cuts.enumerated() {
            let imp = k == film.impactIndex
            let ctr = k >= 4 ? C2 : C
            let holder = SCNNode()
            holder.simdTransform = cm(c.q, ctr).f4
            holder.addChildNode(b.headOnly.clone())
            holder.opacity = imp ? 1 : 0.45
            if imp {   // 임팩트 때 페이스가 보는 쪽 = 판정색
                let fa = b.faceArrow.clone()
                IronModel.tint(fa, C3D.face(c.open))
                holder.addChildNode(fa)
            }
            g.addChildNode(holder)
            let s = imp ? (film.impact.map { Double($0.i) } ?? Double(c.i)) : Double(c.i)
            heads.append((holder, s))
            if imp {
                impactS = s
                let hp = headWorld(c.q, ctr)
                let halo = Self.halo()
                halo.simdPosition = SIMD3<Float>(hp)
                g.addChildNode(halo)
                let out = simd_length(hp - ctr) > 1e-6 ? simd_normalize(hp - ctr) : SIMD3(0, -1, 0)
                let lb = IronModel.label("임팩트", open: c.open, impact: true)
                lb.scale = SCNVector3(2.2, 2.2, 2.2)
                lb.simdPosition = SIMD3<Float>(hp + out * 2.2)
                g.addChildNode(lb)
                impactParts = [halo, lb]
            }
        }
        for k in 0..<7 {
            let a = Double(film.cuts[k].i), bI = Double(film.cuts[k + 1].i), n = Self.extra[k]
            for j in 1...n {
                let s = a + (bI - a) * Double(j) / Double(n + 1)
                if s <= a || s >= bI { continue }
                let holder = SCNNode()
                holder.simdTransform = cm(poseAt(s), ctrAt(s)).f4
                holder.addChildNode(b.headOnly.clone())
                holder.opacity = 0.18
                g.addChildNode(holder)
                heads.append((holder, s))
            }
        }
        // 헤드가 지나간 길: 백스윙 주황, 다운스윙 보라 (샘플 사이를 slerp 8등분)
        let iEnd = sm.count - 1, iTopI = max(1, min(iEnd - 1, film.cuts[3].i))
        for i in 0..<iEnd {
            let down = i >= iTopI
            let ctr = down ? C2 : C
            var pts: [SIMD3<Double>] = []
            for k in 0...8 {
                let p = headWorld(Quat.slerp(sm[i].q, sm[i + 1].q, Double(k) / 8), ctr)
                if pts.last.map({ simd_distance($0, p) > 1e-3 }) ?? true { pts.append(p) }
            }
            if let geo = IronModel.tube(pts, radius: 0.07, color: down ? C3D.swingDown : C3D.swingBack) {
                let n = SCNNode(geometry: geo)
                g.addChildNode(n)
                tubes.append((n, i))
            }
        }
        addDirection(to: g, iTop: Double(iTopI), iEnd: Double(iEnd), impact: impactS, R0: R0,
                     at: { s in headWorld(poseAt(s), ctrAt(s)) }, ctrAt: ctrAt)
        mover = SCNNode()
        mover.addChildNode(b.headOnly.clone())
        mover.isHidden = true
        g.addChildNode(mover)
        scene.rootNode.addChildNode(g)
        ghost = g
    }

    /// 재생 위치 반영. pos = 샘플 위치(0 ~ 샘플 수 − 1). playing이면 움직이는 헤드를 보임
    func applyGhost(pos: Double, playing: Bool) {
        for t in tubes { t.node.isHidden = Double(t.i) >= pos }
        for h in heads { h.node.isHidden = h.s > pos + 1e-6 }
        for p in impactParts { p.isHidden = impactS > pos + 1e-6 }
        for d in dirParts { d.node.isHidden = d.s > pos + 1e-6 }
        if playing, let cm = clubMatrix, let ca = centerAt, !samples.isEmpty {
            let i0 = min(Int(pos), samples.count - 1), i1 = min(i0 + 1, samples.count - 1)
            mover.isHidden = false
            mover.simdTransform = cm(Quat.slerp(samples[i0], samples[i1], pos - Double(i0)), ca(pos)).f4
        } else {
            mover.isHidden = true
        }
    }

    // MARK: - 이동 방향

    /// 백스윙(뒤로 올라감)·다운스윙(아래로, 오른쪽 원) 이동 방향을 잔상 위에 표시
    private func addDirection(to g: SCNNode, iTop: Double, iEnd: Double, impact: Double, R0: Double,
                              at: (Double) -> SIMD3<Double>, ctrAt: (Double) -> SIMD3<Double>) {
        // 구간을 촘촘히 샘플한 점 + 길이 누적
        func path(_ a: Double, _ b: Double) -> [(s: Double, p: SIMD3<Double>, L: Double)] {
            let n = max(8, Int((b - a) * 6))
            var out: [(Double, SIMD3<Double>, Double)] = []
            var L = 0.0
            for k in 0...n {
                let s = a + (b - a) * Double(k) / Double(n)
                let p = at(s)
                if let last = out.last { L += simd_distance(last.1, p) }
                out.append((s, p, L))
            }
            return out
        }
        let back = path(0, iTop), down = path(iTop, impact > iTop ? impact : iEnd)
        let backC = C3D.swingBack, downC = C3D.swingDown

        // 원 바깥쪽에 길과 같은 모양의 큰 곡선 화살표 + 이름, 헤드와 안 겹치게 반지름 1.45배 (D29. 길 위 작은 화살촉·끝 화살촉은 작아서 안 보임)
        func arc(_ pts: [(s: Double, p: SIMD3<Double>, L: Double)], from f0: Double, to f1: Double,
                 color: UIColor, textColor: UIColor, name: String) {
            guard let total = pts.last?.L, total > 1e-6 else { return }
            let inset = 1.45
            var sel = pts.filter { $0.L >= total * f0 && $0.L <= total * f1 }
                .map { ($0.s, ctrAt($0.s) + ($0.p - ctrAt($0.s)) * inset) }
            guard sel.count >= 3 else { return }
            let headLen = 0.26 * R0
            // 끝을 원뿔 길이만큼 줄여 관 끝이 원뿔 밑면에 닿게
            let tipP = sel.last!.1, tipS = sel.last!.0
            while sel.count > 2, simd_distance(sel[sel.count - 2].1, tipP) < headLen { sel.removeLast() }
            let baseP = sel.last!.1
        dirArrows.append((name, sel[0].1, tipP))
            let pts3 = sel.map(\.1)
            if let geo = IronModel.tube(pts3, radius: 0.045 * R0, color: color) {
                let n = SCNNode(geometry: geo); g.addChildNode(n); dirParts.append((n, tipS))
            }
            let cone = Self.cone(from: baseP, to: tipP, r: 0.12 * R0, color: color)
            g.addChildNode(cone); dirParts.append((cone, tipS))
            let mid = sel[sel.count / 2]
            let ctr = ctrAt(mid.0)
            let lb = Self.text(name, color: textColor, height: 0.26 * R0)
            lb.simdPosition = SIMD3<Float>(ctr + (mid.1 - ctr) * 1.63)
            g.addChildNode(lb); dirParts.append((lb, tipS))
        }
        arc(back, from: 0.25, to: 0.85, color: backC, textColor: C3D.swingBackText, name: "백스윙")
        arc(down, from: 0.12, to: 0.78, color: downC, textColor: downC, name: "다운스윙")
    }

    /// 원뿔 화살촉: from → to 방향. len을 주면 to 끝에서 그 길이만큼
    static func cone(from a: SIMD3<Double>, to b: SIMD3<Double>, r: Double, color: UIColor, len: Double? = nil) -> SCNNode {
        let d = simd_normalize(b - a)
        let h = len ?? simd_distance(a, b)
        let n = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: r, height: h))
        n.geometry?.firstMaterial = IronModel.unlit(color)
        let q = simd_quatd(from: SIMD3(0, 1, 0), to: d)
        n.simdOrientation = simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
        n.simdPosition = SIMD3<Float>(b - d * (h / 2))
        return n
    }

    /// 화면을 보는 글자판
    static func text(_ s: String, color: UIColor, height: Double) -> SCNNode {
        let font = UIFont.systemFont(ofSize: 34, weight: .bold)
        let sz = (s as NSString).size(withAttributes: [.font: font])
        let w = ceil(sz.width) + 8, h = ceil(sz.height) + 4
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { _ in
            (s as NSString).draw(at: CGPoint(x: 4, y: 2), withAttributes: [.font: font, .foregroundColor: color])
        }
        let plane = SCNPlane(width: height * w / h, height: height)
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = img; m.isDoubleSided = true
        m.readsFromDepthBuffer = false
        plane.firstMaterial = m
        let n = SCNNode(geometry: plane)
        n.constraints = [SCNBillboardConstraint()]
        n.renderingOrder = 9
        return n
    }

    var ghostNodeCount: Int { ghost?.childNodes.count ?? 0 }

    /// 임팩트 헤드 뒤 금색 테 (화면을 보는 판)
    static func halo() -> SCNNode {
        let s: CGFloat = 256
        let img = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { ctx in
            let c = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()
            let gold = C3D.impact
            let colors = [gold.withAlphaComponent(0.0).cgColor, gold.withAlphaComponent(0.35).cgColor, gold.withAlphaComponent(0.0).cgColor] as CFArray
            let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.45, 0.8, 1])!
            c.drawRadialGradient(grad, startCenter: CGPoint(x: s / 2, y: s / 2), startRadius: 0, endCenter: CGPoint(x: s / 2, y: s / 2), endRadius: s / 2, options: [])
            c.setStrokeColor(gold.cgColor); c.setLineWidth(6)
            c.strokeEllipse(in: CGRect(x: s * 0.2, y: s * 0.2, width: s * 0.6, height: s * 0.6))
        }
        let plane = SCNPlane(width: 3.2, height: 3.2)
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = img; m.isDoubleSided = true
        m.writesToDepthBuffer = false
        plane.firstMaterial = m
        let n = SCNNode(geometry: plane)
        n.constraints = [SCNBillboardConstraint()]
        n.renderingOrder = -1
        return n
    }
}

struct DemoSceneView: UIViewRepresentable {
    let s: DemoScene
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = s.scene
        v.pointOfView = s.camera
        v.allowsCameraControl = true
        v.antialiasingMode = .multisampling4X
        v.backgroundColor = .clear
        v.rendersContinuously = true
        return v
    }
    func updateUIView(_ v: SCNView, context: Context) {}
}
