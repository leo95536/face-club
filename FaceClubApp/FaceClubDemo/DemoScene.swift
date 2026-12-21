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
    private final class DirArrow {
        let pts: [(s: Double, p: SIMD3<Double>)]
        let color: UIColor, R0: Double
        let tube: SCNNode, cone: SCNNode, label: SCNNode
        var shownEnd = -1.0
        init(pts: [(s: Double, p: SIMD3<Double>)], color: UIColor, R0: Double, tube: SCNNode, cone: SCNNode, label: SCNNode) {
            self.pts = pts; self.color = color; self.R0 = R0; self.tube = tube; self.cone = cone; self.label = label
        }
    }
    private var arrows: [DirArrow] = []
    private(set) var dirArrows: [(name: String, from: SIMD3<Double>, to: SIMD3<Double>)] = []   // 테스트용: 화살표 시작·끝
    private var mover = SCNNode()
    private var samples: [Quat] = []
    private var impactS = 0.0
    private var clubMatrix: ((Quat, SIMD3<Double>) -> simd_double4x4)?
    private var centerAt: ((Double) -> SIMD3<Double>)?
    private(set) var center = SIMD3<Double>(0, 0, 0), center2 = SIMD3<Double>(0, 0, 0)

    // 재생: 화면 새로 그리는 주기(CADisplayLink)에 맞춰 메인 스레드에서 (예전 30Hz 타이머는 화면 60Hz와 어긋나 끊겨 보임)
    weak var view: SCNView?
    private var displayLink: CADisplayLink?
    private var playT0: CFTimeInterval?
    private var playSec = 2.4
    private var playToken = 0
    private(set) var isPlaying = false
    static let minDownGap = 50.0        // 피니시 끝과 다운스윙 시작(탑) 사이에 남기는 최소 각도 (0이면 원이 닫힘)
    private(set) var ghostEnd = 0.0      // 잔상을 그리는 마지막 샘플 위치 (피니시를 여기서 끊음)
    private(set) var downGapDeg = 0.0    // 피니시 끝과 탑 사이 각도 (테스트용)
    #if DEBUG
    private var lastStep: CFTimeInterval = 0, maxGap = 0.0, steps = 0, loadT0: CFTimeInterval = 0
    #endif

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
        let head = b.headOnly.clone()
        modelNode.addChildNode(head)
        modelNode.addChildNode(b.helpers)
        // 실시간 보기에서 헤드가 어떻게 돌아도 땅 아래로 안 들어가는 높이 = 회전 중심에서 헤드 가장 먼 곳까지 (12/21)
        let bs = head.boundingSphere
        liveLift = Float(simd_length(head.simdConvertPosition(SIMD3<Float>(bs.center), to: modelNode)) + Float(bs.radius)) + 0.05
        targetArrow?.removeFromParentNode()
        let ta = IronModel.dashedArrow(dir: SIMD3(0, 0, f.faceSign), len: 2.3, color: C3D.target)
        ta.simdPosition = SIMD3<Float>(0, 0.02, Float(0.3 * f.faceSign))
        scene.rootNode.addChildNode(ta)
        targetArrow = ta
        ghost?.removeFromParentNode(); ghost = nil
        faceKey = nil
        return true
    }

    private var liveLift: Float = 0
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
        built?.helpers.childNodes.last?.isHidden = false
        root.isHidden = false
        grid.isHidden = false
        targetArrow?.isHidden = false
        // 레오 12/21: 위아래가 뒤집히면 헤드가 땅에 가려짐 → 헤드를 땅 위로 띄워서 돌림 (그림자·타깃 화살표는 땅에)
        root.simdPosition = SIMD3(0, liveLift, 0)
        let d = clockDir(Self.liveDeg)
        place(theta: atan2(d.x, d.z), phi: 6 * .pi / 180, r: 4.4 + 1.6 * Double(liveLift), look: SIMD3(0, 0.3 + 0.8 * Double(liveLift), 0))
    }

    /// 보정 안내용 보는 방향: 열고 닫기는 페이스 앞 비스듬히 위에서, 토우는 페이스 정면에서, 기울이기는 토우 끝에서
    enum GuideView { case front, top, side }
    func showGuide(_ v: GuideView) {
        ghost?.isHidden = true
        root.simdPosition = .zero
        root.isHidden = false
        grid.isHidden = false
        targetArrow?.isHidden = true
        let look = SIMD3<Double>(0, 0.62, 0)   // 헤드를 아래쪽에 (위에 박자 글자)
        // 토우 단계는 페이스 정면에서 봐서 페이스 화살표가 화면 위로 솟아 보임 → "하늘 보기"로 헷갈려 숨김
        built?.helpers.childNodes.last?.isHidden = v == .front
        switch v {
        case .front:
            let d = clockDir(90); place(theta: atan2(d.x, d.z), phi: 4 * .pi / 180, r: 3.6, look: look)
        case .top:      // 페이스 앞 비스듬히 위에서: 열고 닫을 때 페이스 화살표가 크게 쓸림 (12/20 각도 4안 캡처 비교)
            let d = clockDir(135); place(theta: atan2(d.x, d.z), phi: 35 * .pi / 180, r: 3.6, look: look)
        case .side:
            let d = clockDir(0); place(theta: atan2(d.x, d.z), phi: 4 * .pi / 180, r: 3.6, look: look)
        }
    }

    /// 잔상 보기: 두 원이 다 들어오게 멀리서
    func showGhost() {
        ghost?.isHidden = false
        root.simdPosition = .zero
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
        let C3 = C2   // 팔로스루도 다운스윙 원에 이어서 (세 번째 원으로 떼는 안은 D33에서 버림. 값만 바꾸면 다시 뗄 수 있음)
        center = C; center2 = C2
        let iTop = Double(film.cuts[3].i)
        let impS = film.impact.map { Double($0.i) } ?? Double(film.samples.count)   // 임팩트를 못 찾으면 팔로스루 없이 다운스윙만
        // 구간: 0 백스윙(어드레스~탑) · 1 다운스윙(탑~임팩트) · 2 팔로스루(임팩트~피니시)
        let phase: (Double) -> Int = { s in s <= iTop ? 0 : s <= impS + 1e-9 ? 1 : 2 }
        let ctrAt: (Double) -> SIMD3<Double> = { s in [C, C2, C3][phase(s)] }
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
        // 다운스윙 원이 닫히지 않게: 반 바퀴 넘게 돈 뒤 피니시가 탑(시작) 쪽으로 minGap보다 가까워지면 거기서 끊음 (D32)
        let iEnd = sm.count - 1, iTopI = max(1, min(iEnd - 1, film.cuts[3].i))
        let gapFrom = C3 == C2 ? iTopI : min(iEnd - 1, Int(impS))    // 마지막 원이 시작하는 샘플
        let v0 = simd_normalize(headWorld(sm[gapFrom].q, C3) - C3)
        func ang(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { acos(max(-1, min(1, simd_dot(a, b)))) * 180 / .pi }
        var endI = iEnd, far = 0.0
        if gapFrom + 1 <= iEnd {
            for i in (gapFrom + 1)...iEnd {
                let d = ang(v0, simd_normalize(headWorld(sm[i].q, C3) - C3))
                far = max(far, d)
                if far > 150, d < Self.minDownGap { endI = i - 1; break }
            }
        }
        // 샘플 사이(endI ~ endI+1)에서 정확히 minGap이 되는 곳을 반으로 나눠 찾기 → 틈이 샘플 간격에 따라 들쭉날쭉하지 않게
        var endS = Double(endI)
        if endI < iEnd {
            var lo = 0.0, hi = 1.0
            for _ in 0..<20 {
                let m = (lo + hi) / 2
                let d = ang(v0, simd_normalize(headWorld(Quat.slerp(sm[endI].q, sm[endI + 1].q, m), C3) - C3))
                if d >= Self.minDownGap { lo = m } else { hi = m }
            }
            endS += lo
        }
        downGapDeg = ang(v0, simd_normalize(headWorld(Quat.slerp(sm[endI].q, sm[min(endI + 1, iEnd)].q, endS - Double(endI)), C3) - C3))
        ghostEnd = endS
        heads = []; tubes = []; impactParts = []; dirParts = []; dirArrows = []; arrows = []

        // 단계 헤드 8개 (임팩트만 진하게) + 사이사이 연한 헤드
        for (k, c) in film.cuts.enumerated() where Double(c.i) <= ghostEnd || k == film.impactIndex {
            let imp = k == film.impactIndex
            let ctr = imp ? C2 : ctrAt(Double(c.i))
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
                if s <= a || s >= bI || s > ghostEnd { continue }
                let holder = SCNNode()
                holder.simdTransform = cm(poseAt(s), ctrAt(s)).f4
                holder.addChildNode(b.headOnly.clone())
                holder.opacity = 0.18
                g.addChildNode(holder)
                heads.append((holder, s))
            }
        }
        // 헤드가 지나간 길: 구간마다 색 (샘플 사이를 slerp 8등분, 구간이 바뀌는 곳에서 관을 나눔)
        let pathColor = [C3D.swingBack, C3D.swingDown, C3D.swingFollow]
        for i in 0..<Int(ghostEnd.rounded(.up)) {
            let span = min(1, ghostEnd - Double(i))          // 마지막 칸은 끊는 곳까지만
            var groups: [(ph: Int, pts: [SIMD3<Double>])] = []
            for k in 0...8 {
                let u = Double(k) / 8 * span, sv = Double(i) + u
                let ph = phase(sv)
                let p = headWorld(Quat.slerp(sm[i].q, sm[i + 1].q, u), [C, C2, C3][ph])
                if groups.last?.ph != ph {
                    // 같은 원 안에서 구간이 바뀌면 이어지게 앞 점을 하나 가져옴
                    if let last = groups.last, [C, C2, C3][last.ph] == [C, C2, C3][ph], let lp = last.pts.last {
                        groups.append((ph, [lp]))
                    } else { groups.append((ph, [])) }
                }
                if groups[groups.count - 1].pts.last.map({ simd_distance($0, p) > 1e-3 }) ?? true { groups[groups.count - 1].pts.append(p) }
            }
            for gr in groups {
                if let geo = IronModel.tube(gr.pts, radius: 0.07, color: pathColor[gr.ph]) {
                    let n = SCNNode(geometry: geo)
                    g.addChildNode(n)
                    tubes.append((n, i))
                }
            }
        }
        addDirection(to: g, iTop: Double(iTopI), iEnd: ghostEnd, impact: impS, R0: R0,
                     at: { s in headWorld(poseAt(s), ctrAt(s)) }, ctrAt: ctrAt)
        mover = SCNNode()
        mover.addChildNode(b.headOnly.clone())
        mover.isHidden = true
        g.addChildNode(mover)
        scene.rootNode.addChildNode(g)
        ghost = g
        for a in arrows { updateArrow(a, pos: .infinity) }   // 화살표 모양을 미리 한 번 만들어 둠 (준비 대상에 들어가게)
    }

    /// 새 스윙 재생: 잔상을 미리 그래픽 준비(prepare)해 두고, 최소 minWait초 로딩을 준 뒤 살짝 나타나며 재생.
    /// 첫 스윙 때 재질·그림자 계산(셰이더)을 처음 만드느라 끊기던 것을 로딩 시간 안에 끝냄.
    func playGhost(sec: Double, minWait: Double, onStart: @escaping () -> Void) {
        guard let g = ghost, !samples.isEmpty else { onStart(); return }
        let last = ghostEnd
        stopPlay()
        playToken += 1
        let token = playToken, t0 = CACurrentMediaTime()
        #if DEBUG
        loadT0 = t0
        #endif
        isPlaying = true
        // 로딩 동안 화면은 가림막(SwingView)이 덮고, 밑에서는 다 그려진 모습 + 움직이는 헤드를 실제로 그려 둠
        // → 처음 쓰는 재질·투명 처리까지 이때 다 준비됨 (prepare만으로는 아이폰 첫 실행에서 69ms 끊김이 남았음)
        applyGhost(pos: last, playing: false)
        mover.isHidden = false
        let go: () -> Void = { [weak self] in
            guard let self, self.playToken == token else { return }
            let wait = max(0, minWait - (CACurrentMediaTime() - t0))
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.playToken == token else { return }
                self.applyGhost(pos: 0, playing: true)      // 준비 끝: 처음 모습에서 (가림막이 걷히며 나타남)
                self.playSec = sec
                self.playT0 = CACurrentMediaTime()
                #if DEBUG
                NSLog("%@", String(format: "[play] 로딩 %.0fms", (self.playT0! - self.loadT0) * 1000))
                self.lastStep = self.playT0!; self.maxGap = 0; self.steps = 0
                #endif
                let l = CADisplayLink(target: LinkProxy { [weak self] in self?.step(last: last) }, selector: #selector(LinkProxy.fire))
                l.add(to: .main, forMode: .common)
                self.displayLink = l
                onStart()
            }
        }
        if let v = view {
            v.prepare([g]) { _ in DispatchQueue.main.async(execute: go) }
        } else {
            go()
        }
    }

    /// 재생 멈춤 (끝 모습으로)
    func stopPlay() {
        playToken += 1
        displayLink?.invalidate(); displayLink = nil
        playT0 = nil
        isPlaying = false
    }

    private func step(last: Double) {
        guard let t0 = playT0 else { return }
        let u = (CACurrentMediaTime() - t0) / playSec
        #if DEBUG
        let now = CACurrentMediaTime(); if now - lastStep > 0.04 { NSLog("%@", String(format: "[play] 끊김 %.0fms u=%.2f", (now - lastStep) * 1000, u)) }; maxGap = max(maxGap, now - lastStep); lastStep = now; steps += 1
        if u >= 1 { NSLog("%@", String(format: "[play] 프레임 %d개, 가장 긴 간격 %.1fms", steps, maxGap * 1000)) }
        #endif
        if u >= 1 {
            stopPlay()
            applyGhost(pos: last, playing: false)
        } else {
            applyGhost(pos: u * last, playing: true)
        }
    }

    /// 재생 위치 반영. pos = 샘플 위치(0 ~ 샘플 수 − 1). playing이면 움직이는 헤드를 보임
    func applyGhost(pos: Double, playing: Bool) {
        for t in tubes { t.node.isHidden = Double(t.i) >= pos }
        for h in heads { h.node.isHidden = h.s > pos + 1e-6 }
        for p in impactParts { p.isHidden = impactS > pos + 1e-6 }
        for d in dirParts { d.node.isHidden = d.s > pos + 1e-6 }
        for a in arrows { updateArrow(a, pos: pos) }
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
        let follow = impact > iTop && iEnd > impact + 1 ? path(impact + 1e-6, iEnd) : []
        let backC = C3D.swingBack, downC = C3D.swingDown

        // 원 바깥쪽(반지름 1.45배, 헤드와 안 겹치게)에 길과 같은 모양의 큰 곡선 화살표 + 이름 (D29)
        // 재생 중에는 헤드를 따라 자라고, 꼬리 쪽은 바탕색으로 옅어지며 가늘어짐 (혜성 꼬리, D30)
        func arc(_ pts: [(s: Double, p: SIMD3<Double>, L: Double)], from f0: Double, to f1: Double,
                 color: UIColor, textColor: UIColor, name: String, labelAt: Double = 1.63) {
            guard let total = pts.last?.L, total > 1e-6 else { return }
            let inset = 1.45
            let sel = pts.filter { $0.L >= total * f0 && $0.L <= total * f1 }
                .map { (s: $0.s, p: ctrAt($0.s) + ($0.p - ctrAt($0.s)) * inset) }
            guard sel.count >= 3 else { return }
            let tube = SCNNode(), cone = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.12 * R0, height: Self.headLen(R0)))
            cone.geometry?.firstMaterial = IronModel.unlit(color)
            let coneHolder = SCNNode(); coneHolder.addChildNode(cone)
            let mid = sel[sel.count / 2]
            let ctr = ctrAt(mid.s)
            let lb = Self.text(name, color: textColor, height: 0.26 * R0)
            lb.simdPosition = SIMD3<Float>(ctr + (mid.p - ctr) * labelAt)
            for n in [tube, coneHolder, lb] { g.addChildNode(n) }
            dirArrows.append((name, sel[0].p, sel.last!.p))
            arrows.append(DirArrow(pts: sel, color: color, R0: R0, tube: tube, cone: coneHolder, label: lb))
        }
        arc(back, from: 0.25, to: 0.85, color: backC, textColor: C3D.swingBackText, name: "백스윙")
        arc(down, from: 0.12, to: 0.78, color: downC, textColor: downC, name: "다운스윙")
        if !follow.isEmpty {
            arc(follow, from: 0.15, to: 0.8, color: C3D.swingFollow, textColor: C3D.swingFollow, name: "팔로스루", labelAt: 0.2)   // 바깥은 상자 오른쪽 끝에 잘려서 원 안쪽에
        }
    }

    static func headLen(_ R0: Double) -> Double { 0.26 * R0 }
    static let bg = SIMD3<Double>(0.055, 0.055, 0.063)   // 3D 상자 바탕 (꼬리가 이 색으로 옅어짐)

    /// 재생 위치까지 화살표를 그림: 앞은 원뿔, 몸통은 꼬리로 갈수록 가늘고 옅게
    private func updateArrow(_ a: DirArrow, pos: Double) {
        let first = a.pts[0].s, last = a.pts[a.pts.count - 1].s
        let end = min(pos, last)
        if abs(end - a.shownEnd) < 1e-4 { return }
        a.shownEnd = end
        a.label.isHidden = pos < last - 1e-6
        // 보이는 점들 + 재생 위치의 앞점
        var vis = a.pts.filter { $0.s < end }.map(\.p)
        if end > first, let j = a.pts.firstIndex(where: { $0.s >= end }), j > 0 {
            let p0 = a.pts[j - 1], p1 = a.pts[j]
            let u = (end - p0.s) / max(1e-9, p1.s - p0.s)
            vis.append(p0.p + (p1.p - p0.p) * u)
        } else if end >= last { vis = a.pts.map(\.p) }
        let hl = Self.headLen(a.R0)
        var L = 0.0
        for i in vis.indices.dropFirst() { L += simd_distance(vis[i - 1], vis[i]) }
        guard vis.count >= 2, L > hl * 1.3 else { a.tube.isHidden = true; a.cone.isHidden = true; return }
        let tip = vis.last!
        var body = vis
        while body.count > 2, simd_distance(body[body.count - 2], tip) < hl { body.removeLast() }
        let base = body.last!
        a.cone.simdTransform = Self.cone(from: base, to: tip, r: 0, color: .clear, len: hl).simdTransform
        a.cone.isHidden = false
        var rgb = SIMD3<Double>(0, 0, 0); var cr: CGFloat = 0, cg: CGFloat = 0, cb: CGFloat = 0, ca: CGFloat = 0
        a.color.getRed(&cr, green: &cg, blue: &cb, alpha: &ca)
        rgb = SIMD3(Double(cr), Double(cg), Double(cb)) * Double(ca) + Self.bg * (1 - Double(ca))
        a.tube.geometry = Self.comet(body, r: 0.045 * a.R0, color: rgb)
        a.tube.isHidden = false
    }

    /// 혜성 꼬리 관: 앞(끝 점)은 굵고 진하게, 꼬리(첫 점)는 가늘고 바탕색에 가깝게
    static func comet(_ pts: [SIMD3<Double>], r: Double, color: SIMD3<Double>, radial: Int = 12) -> SCNGeometry? {
        guard pts.count >= 2 else { return nil }
        var cum = [0.0]
        for i in pts.indices.dropFirst() { cum.append(cum[i - 1] + simd_distance(pts[i - 1], pts[i])) }
        let total = max(cum.last!, 1e-9)
        var vs: [SCNVector3] = [], ns: [SCNVector3] = [], cs: [Float] = [], idx: [UInt32] = []
        var t0 = simd_normalize(pts[1] - pts[0])
        var nrm = simd_normalize(simd_cross(t0, abs(t0.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
        for i in pts.indices {
            let t = simd_normalize(pts[min(i + 1, pts.count - 1)] - pts[max(i - 1, 0)])
            if i > 0 {
                let axis = simd_cross(t0, t)
                if simd_length(axis) > 1e-9 {
                    nrm = simd_act(simd_quatd(angle: acos(max(-1, min(1, simd_dot(t0, t)))), axis: simd_normalize(axis)), nrm)
                }
            }
            t0 = t
            let bin = simd_cross(t, nrm)
            let u = cum[i] / total                       // 0 꼬리 → 1 앞
            let rad = r * (0.3 + 0.7 * u)
            let k = 0.08 + 0.92 * pow(u, 1.4)            // 꼬리는 거의 바탕색
            let c = bg + (color - bg) * k
            for j in 0...radial {
                let th = Double(j) / Double(radial) * 2 * .pi
                let d = nrm * cos(th) + bin * sin(th)
                vs.append((pts[i] + d * rad).scn); ns.append(d.scn)
                cs += [Float(c.x), Float(c.y), Float(c.z)]
            }
        }
        for i in 0..<(pts.count - 1) {
            for j in 0..<radial {
                let a = UInt32(i * (radial + 1) + j), b = a + UInt32(radial + 1)
                idx += [a, b, a + 1, a + 1, b, b + 1]
            }
        }
        let cdata = cs.withUnsafeBufferPointer { Data(buffer: $0) }
        let csrc = SCNGeometrySource(data: cdata, semantic: .color, vectorCount: vs.count, usesFloatComponents: true,
                                     componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns), csrc],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.firstMaterial = IronModel.unlit(.white)
        return g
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

/// CADisplayLink가 붙잡는 작은 대상 (장면을 붙잡지 않게)
private final class LinkProxy: NSObject {
    let f: () -> Void
    init(_ f: @escaping () -> Void) { self.f = f }
    @objc func fire() { f() }
}

struct DemoSceneView: UIViewRepresentable {
    let s: DemoScene
    var resetKey = 0          // 바뀌면 손으로 돌려 놓은 시점을 처음으로 (뷰를 새로 만들지 않음 — 새로 만들면 첫 화면이 끊김)
    final class Coordinator { var key = 0 }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        s.view = v
        context.coordinator.key = resetKey
        v.scene = s.scene
        v.pointOfView = s.camera
        v.allowsCameraControl = true
        v.antialiasingMode = .multisampling4X
        v.backgroundColor = .clear
        v.rendersContinuously = true
        return v
    }
    func updateUIView(_ v: SCNView, context: Context) {
        if context.coordinator.key != resetKey {
            context.coordinator.key = resetKey
            v.pointOfView = s.camera
        }
    }
}
