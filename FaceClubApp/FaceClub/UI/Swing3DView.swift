import SceneKit
import simd
import SwiftUI

/// 3D 장면: 실시간 헤드 + 잔상 (레오 아이디어 11/29: 그립 끝을 한 점(손)에 고정하고 8컷 클럽을 겹쳐 그림)
final class Scene3D {
    enum View { case oblique, golfer, top, front }
    /// 기본 시점 (레오 11/29): 골퍼를 정면에서 보던 관찰자가 높이는 그대로, 오른쪽(타깃 쪽)으로 옆걸음해서 봄.
    /// 각도 = 정면에서 타깃 쪽으로 돌린 양. 위아래 각도는 바꾸지 않음
    /// 실시간: 처음 30°(1시)에서 레오 요청으로 3배 → 90°. 잔상: 스윙 원이 옆으로 납작해지지 않게 30°
    static let obliqueDeg = 90.0
    /// 잔상 보는 방향 (정면 0° · 사선 45° · 옆 90°). 레오: 더 옆으로 → 기본 사선 45°
    /// (옆 90°는 스윙 원이 선처럼 납작해짐 → 버튼으로 고름)
    var ghostDeg = 45.0
    /// 잔상에 무엇을 보일지: 페이스만 · 둘 다(중요 단계에만 화살표) · 화살표만(길 따라 일정 간격)
    enum Show: String, CaseIterable { case faces = "페이스", both = "둘 다", arrows = "화살표" }
    var show = Show.both
    enum GhostMode: String, CaseIterable { case all = "전체", back = "백스윙", down = "다운스윙" }
    static let stepSec = 0.7
    static let downShift = 2.15                       // '전체'에서 다운스윙 손을 오른쪽으로 옮기는 거리 (클럽 길이 배수)
    static let extra = [2, 2, 2, 2, 5, 3, 2]          // 단계 사이 보조 헤드 수
    static let backColor = UIColor(red: 1, green: 0.66, blue: 0.30, alpha: 1)   // #ffa94d
    static let downColor = UIColor(red: 0.69, green: 0.59, blue: 0.99, alpha: 1) // #b197fc

    let scene = SCNScene()
    let camera = SCNNode()
    private let root = SCNNode(), pivot = SCNNode(), modelNode = SCNNode()
    private var built: IronModel.Built?
    private var frame: HeadFrame?
    private var frameKey = ""
    private let grid = SCNNode()
    private var targetArrow: SCNNode?

    // 잔상
    private var ghost: SCNNode?
    private var ghostKey = ""
    private var clubs: [SCNNode] = [], labels: [SCNNode] = [], arrows: [SCNNode] = []
    private var moverArrow = SCNNode(), moverClub = SCNNode()
    private var trail: [(node: SCNNode, s: Double)] = []     // 화살표만 보기: 길 따라 일정 간격
    private var minors: [(node: SCNNode, s: Double)] = []
    private var tubes: [(node: SCNNode, i: Int, phase: Int)] = []   // 샘플 구간 i, phase 0 백 1 다운
    private var mover = SCNNode()
    private var hand1 = SCNNode(), hand2: SCNNode?
    private(set) var center = SIMD3<Double>(0, 0, 0), center2 = SIMD3<Double>(0, 0, 0)
    private var clubMatrix: ((Quat, SIMD3<Double>) -> simd_double4x4)?
    private var centerAt: ((Double) -> SIMD3<Double>)?

    init() {
        scene.background.contents = UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1)   // 거의 검정 (디자인 규칙)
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

    /// 손 방향(중력)이 바뀌면 모델을 다시 만든다
    func setGravity(_ g: SIMD3<Double>) {
        let key = String(format: "%.2f,%.2f,%.2f", g.x, g.y, g.z)
        guard key != frameKey else { return }
        frameKey = key
        let f = HeadFrame(gravity: g)
        frame = f
        modelNode.childNodes.forEach { $0.removeFromParentNode() }
        root.simdTransform = (f.rootM).f4
        modelNode.simdTransform = (f.modelM).f4    // 오른손이면 거울
        let b = IronModel.build(f)
        built = b
        modelNode.addChildNode(b.club)
        modelNode.addChildNode(b.helpers)
        targetArrow?.removeFromParentNode()
        let ta = IronModel.arrow(dir: SIMD3(0, 0, f.faceSign), len: 2.3, color: UIColor(red: 0.32, green: 0.81, blue: 0.40, alpha: 1))
        ta.simdPosition = SIMD3<Float>(0, 0.02, Float(0.3 * f.faceSign))
        scene.rootNode.addChildNode(ta)
        targetArrow = ta
        ghostKey = ""
    }

    func setHelpers(_ on: Bool) { grid.isHidden = !on; targetArrow?.isHidden = !on; built?.helpers.isHidden = !on }

    func setLive(_ q: Quat) {
        pivot.simdOrientation = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
    }

    func place(theta: Double, phi: Double, r: Double, look: SIMD3<Double>) {
        let p = look + r * SIMD3(cos(phi) * sin(theta), sin(phi), cos(phi) * cos(theta))
        camera.simdPosition = SIMD3<Float>(p)
        camera.simdLook(at: SIMD3<Float>(look), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }

    /// 수평 방향: 정면(+X, 토우 쪽)에서 타깃 쪽으로 deg만큼 돌린 쪽
    func clockDir(_ deg: Double) -> SIMD3<Double> {
        let a = deg * .pi / 180, fs = frame?.faceSign ?? 1
        return SIMD3(cos(a), 0, sin(a) * fs)
    }

    /// 시점 프리셋 (골퍼·위·정면은 웹 presetOrbit과 같은 위치)
    func preset(_ v: View) {
        let fs = frame?.faceSign ?? 1
        if v == .oblique {
            let d = clockDir(Self.obliqueDeg)
            place(theta: atan2(d.x, d.z), phi: 6 * .pi / 180, r: 4.4, look: SIMD3(0, 0.3, 0))   // 눈높이 (헤드 높이에서 살짝만 위)
            return
        }
        let d: SIMD3<Double> = v == .top ? SIMD3(-0.02, 1, 0) : v == .front ? SIMD3(0, 1.2, 5 * fs) : SIMD3(-2.2, 5.5, -0.6 * fs)
        let r = v == .top ? 5.2 : simd_length(d) * 0.82
        place(theta: atan2(d.x, d.z), phi: atan2(d.y, (d.x * d.x + d.z * d.z).squareRoot()), r: r, look: SIMD3(0, 0.3, 0))
    }

    // MARK: - 잔상

    func showGhost(_ on: Bool) { ghost?.isHidden = !on; root.isHidden = on }

    func buildGhost(film: Film, mode: GhostMode, id: String = "") {
        guard let f = frame, let b = built else { return }
        let key = id + "|" + film.cuts.map { String(format: "%.2f", $0.t) }.joined(separator: ",") + "|" + frameKey + "|" + mode.rawValue + "|\(ghostDeg)"
        guard key != ghostKey else { return }
        ghostKey = key
        ghost?.removeFromParentNode()
        let g = SCNNode()
        let G = f.modelM.point(b.gripEnd), Hc = f.modelM.point(b.headCenter)
        let rootRot = f.rootM.rotationOnly
        let C = rootRot.point(G - Hc)                    // 어드레스 때 헤드가 원점에 오도록 손 위치
        let R0 = simd_length(Hc - G)
        let shifted = mode == .all
        let gd = clockDir(ghostDeg)
        let right = SIMD3(gd.z, 0, -gd.x)                               // 잔상 시점에서 화면 오른쪽 (정면이면 세계 −Z)
        let C2 = shifted ? C + right * (Self.downShift * R0) : C
        center = C; center2 = C2
        let iTopCut = Double(film.cuts[3].i)
        let ctrAt: (Double) -> SIMD3<Double> = { s in shifted && s > iTopCut ? C2 : C }
        centerAt = ctrAt
        let cm: (Quat, SIMD3<Double>) -> simd_double4x4 = { q, c in
            translation(c) * f.rootM * q.matrix * translation(-G) * f.modelM
        }
        clubMatrix = cm
        func headWorld(_ q: Quat, _ c: SIMD3<Double>) -> SIMD3<Double> { (rootRot * q.matrix).point(Hc - G) + c }

        clubs = []; labels = []; minors = []; tubes = []; arrows = []; trail = []
        for (k, c) in film.cuts.enumerated() {
            let imp = k == film.impactIndex
            let holder = SCNNode()
            let ctr = k >= 4 ? C2 : C
            holder.simdTransform = (cm(c.q, ctr)).f4
            holder.addChildNode(b.club.clone())
            let fa = b.faceArrow.clone()      // 페이스가 가리키는 쪽
            holder.addChildNode(fa)
            arrows.append(fa)
            holder.opacity = imp ? 1 : 0.35 + 0.06 * CGFloat(k)
            g.addChildNode(holder)
            clubs.append(holder)
            let hp = headWorld(c.q, ctr)
            let out = simd_length(hp - ctr) > 1e-6 ? simd_normalize(hp - ctr) : SIMD3(0, 1, 0)
            let lb = IronModel.label(c.name, open: c.open, impact: imp)
            let ls = shifted ? 2.0 : 1.3                    // 멀리서 보는 '전체'는 글자를 크게
            lb.scale = SCNVector3(Float(ls), Float(ls), Float(ls))
            lb.simdPosition = SIMD3<Float>(hp + out * 0.9 * ls)
            g.addChildNode(lb)
            labels.append(lb)
        }
        let sm = film.samples
        func poseAt(_ s: Double) -> Quat {
            let i0 = min(Int(s), sm.count - 1), i1 = min(i0 + 1, sm.count - 1)
            return Quat.slerp(sm[i0].q, sm[i1].q, s - Double(i0))
        }
        func minor(_ q: Quat, _ ctr: SIMD3<Double>, s: Double, opacity: CGFloat) {
            let grp = SCNNode()
            let holder = SCNNode()
            holder.simdTransform = (cm(q, ctr)).f4
            holder.addChildNode(b.headOnly.clone())
            grp.addChildNode(holder)
            grp.addChildNode(IronModel.line(ctr, headWorld(q, ctr), color: UIColor(red: 0.67, green: 0.71, blue: 0.78, alpha: 1)))
            grp.opacity = opacity
            g.addChildNode(grp)
            minors.append((grp, s))
        }
        if shifted { minor(film.cuts[3].q, C2, s: iTopCut + 1e-3, opacity: 0.3) }   // 오른쪽 원의 출발점: 연한 톱 헤드
        for k in 0..<7 {
            let a = Double(film.cuts[k].i), bI = Double(film.cuts[k + 1].i), n = Self.extra[k]
            for j in 1...n {
                let s = a + (bI - a) * Double(j) / Double(n + 1)
                if s <= a || s >= bI { continue }
                minor(poseAt(s), ctrAt(s), s: s, opacity: 0.22)
            }
        }
        // 헤드가 지나간 길: 백스윙 주황, 다운스윙 보라. 샘플 사이를 slerp 8등분 → 부드러운 관. 구간마다 따로(지나간 만큼만 보이게)
        let iEnd = sm.count - 1, iTop = max(1, min(iEnd - 1, film.cuts[3].i))
        for i in 0..<iEnd {
            let down = i >= iTop
            let ctr = down && shifted ? C2 : C
            var pts: [SIMD3<Double>] = []
            for k in 0...8 {
                let p = headWorld(Quat.slerp(sm[i].q, sm[i + 1].q, Double(k) / 8), ctr)
                if pts.last.map({ simd_distance($0, p) > 1e-3 }) ?? true { pts.append(p) }
            }
            if let geo = IronModel.tube(pts, radius: 0.05, color: down ? Self.downColor : Self.backColor) {
                let n = SCNNode(geometry: geo)
                g.addChildNode(n)
                tubes.append((n, i, down ? 1 : 0))
            }
        }
        mover = SCNNode(); moverClub = b.club.clone(); mover.addChildNode(moverClub); mover.isHidden = true
        moverArrow = b.faceArrow.clone(); mover.addChildNode(moverArrow)
        // 화살표만 보기: 헤드가 지나간 길을 따라 약 1.3 간격으로 페이스 수직 화살표 (손 위치가 바뀌는 톱에서 간격 다시 셈)
        var walked = 1e9, lastP: SIMD3<Double>?, lastC: SIMD3<Double>?
        for k in 0...(iEnd * 4) {
            let sv = Double(k) / 4
            let q = poseAt(sv), ctr = ctrAt(sv)
            let M = cm(q, ctr)
            let p = M.point(b.faceCenter)
            if let lp = lastP, lastC == ctr { walked += simd_distance(lp, p) } else { walked = 1e9 }
            lastP = p; lastC = ctr
            guard walked >= 1.3 else { continue }
            walked = 0
            let dir = simd_normalize(M.rotationOnly.point(b.faceNormal))
            let a = IronModel.arrow(dir: dir, len: 2.0, color: IronModel.arrowColor, thick: 3.6)
            a.simdPosition = SIMD3<Float>(p)
            a.isHidden = true
            g.addChildNode(a)
            trail.append((a, sv))
        }
        g.addChildNode(mover)
        let handMat = IronModel.material(UIColor(white: 0.18, alpha: 1), metal: 0, rough: 0.6)
        hand1 = SCNNode(geometry: SCNSphere(radius: 0.16)); hand1.geometry?.firstMaterial = handMat; hand1.simdPosition = SIMD3<Float>(C)
        g.addChildNode(hand1)
        if shifted {
            let h2 = SCNNode(geometry: SCNSphere(radius: 0.16)); h2.geometry?.firstMaterial = handMat; h2.simdPosition = SIMD3<Float>(C2)
            g.addChildNode(h2); hand2 = h2
        } else { hand2 = nil }
        scene.rootNode.addChildNode(g)
        ghost = g
    }

    static func range(_ m: GhostMode) -> ClosedRange<Int> { m == .back ? 0...3 : m == .down ? 3...7 : 0...7 }

    /// 단계 진행 반영. shown = 보이는 마지막 단계, pos = 샘플 위치(지나간 길), mover = 움직이는 클럽 (재생 중)
    func applyGhost(film: Film, mode: GhostMode, shown: Int, pos: Double, moverQ: Quat?, moverS: Double) {
        let r = Self.range(mode)
        let faces = show != .arrows
        for (k, c) in clubs.enumerated() { c.isHidden = !(k <= shown && r.contains(k)) }
        for (k, l) in labels.enumerated() { l.isHidden = !(k <= shown && r.contains(k)) }
        // 페이스만 보기·화살표만 보기에서는 클럽 몸통/단계 화살표를 나눠서 숨김
        for c in clubs { c.childNodes.first?.isHidden = !faces }
        for a in arrows { a.isHidden = show != .both }
        moverClub.isHidden = !faces
        moverArrow.isHidden = show == .faces
        let sLo = Double(film.cuts[r.lowerBound].i), sHi = Double(film.cuts[r.upperBound].i)
        for m in minors { m.node.isHidden = !faces || !(m.s <= pos + 1e-6 && m.s >= sLo && m.s <= sHi) }
        for t in trail { t.node.isHidden = show != .arrows || !(t.s <= pos + 1e-6 && t.s >= sLo && t.s <= sHi) }
        hand2?.isHidden = pos <= Double(film.cuts[3].i)
        hand1.isHidden = mode == .down && hand2 != nil
        for t in tubes {
            let off = (t.phase == 0 && mode == .down) || (t.phase == 1 && mode == .back)
            t.node.isHidden = off || Double(t.i) >= pos
        }
        if let q = moverQ, let cm = clubMatrix, let ca = centerAt {
            mover.isHidden = false
            mover.simdTransform = cm(q, ca(moverS)).f4
        } else { mover.isHidden = true }
    }

    /// 잔상 시점: 기본 사선(1시)에서 스윙면을 봄
    func ghostCamera(mode: GhostMode) {
        let wide = mode == .all
        let look = wide ? (center + center2) / 2 : (mode == .down ? center2 : center)
        let d = clockDir(ghostDeg)
        place(theta: atan2(d.x, d.z), phi: 0.08, r: wide ? 46 : 25, look: look)   // 세로 화면이라 웹(34·19)보다 멀리
    }
}

struct SceneKitView: UIViewRepresentable {
    let s: Scene3D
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

/// 스윙 한 번의 잔상 (그립 끝 고정, 단계별 재생). 3D 화면·일지의 스윙 보기에서 같이 씀
struct GhostPanel: View {
    @Environment(AppModel.self) private var m
    let film: Film
    let id: String
    var height: CGFloat = 400
    /// 한 화면용: 잔상/헤드 고정은 3D 안 왼쪽 위, 방향·표시는 "보기" 메뉴, 8컷/곡선은 하나만 (레오 11/30 시안)
    var compact = false
    @AppStorage("ghost.face") private var faceView = "strip"
    @State private var s = Scene3D()
    @State private var mode = Scene3D.GhostMode.all
    @State private var step = 7
    @State private var playStart: Date?
    @State private var shown = 7
    @State private var resetKey = 0
    @AppStorage("ghost.show") private var showRaw = Scene3D.Show.both.rawValue
    @AppStorage("ghost.deg") private var viewDeg = 45.0
    /// ③ 헤드 고정: 스윙 움직임은 빼고 페이스 회전(열림)만 제자리에서 재생
    @AppStorage("ghost.lens") private var lens = "swing"
    @State private var pos = 0.0
    private let tick = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 10) {
            if !compact {
                Toggles(items: [("swing", "스윙 잔상"), ("head", "헤드 고정")], sel: $lens)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            SceneKitView(s: s)
                .id(resetKey)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(C.deep, in: RoundedRectangle(cornerRadius: 12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    let c = film.cuts[min(shown, 7)]
                    VStack(alignment: .leading, spacing: 6) {
                        if compact {
                            Toggles(items: [("swing", "잔상"), ("head", "헤드 고정")], sel: $lens).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text((compact ? "" : (lens == "head" ? "헤드 고정 · " : "잔상 · ")) + "\(min(shown, 7) + 1)/8").bold()
                            (Text(c.name + " ") + Text(Fmt.deg(c.open)).foregroundColor(FaceClass(c.open).color))
                        }
                        .font(.caption).padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .padding(10)
                }
                .overlay(alignment: .topTrailing) {
                    if compact && lens == "swing" {
                        Menu {
                            Picker("방향", selection: $viewDeg) { Text("정면").tag(0.0); Text("사선").tag(45.0); Text("옆").tag(90.0) }
                            Picker("표시", selection: $showRaw) { ForEach(Scene3D.Show.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) } }
                        } label: {
                            Label("보기", systemImage: "slider.horizontal.3").font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule())
                        }
                        .padding(10)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if compact {
                        HStack(spacing: 8) {
                            Text("━ 백스윙").foregroundStyle(Color(Scene3D.backColor))
                            Text("━ 다운스윙").foregroundStyle(Color(Scene3D.downColor))
                            Text("➜ 페이스").foregroundStyle(Color(IronModel.arrowColor))
                        }
                        .font(.caption2).padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6)).padding(10)
                    }
                }
            HStack(spacing: 8) {
                Toggles(items: Scene3D.GhostMode.allCases.map { ($0, $0.rawValue) }, sel: $mode)
                Spacer()
                Button { playStart = nil; step = max(Scene3D.range(mode).lowerBound, step - 1) } label: { Image(systemName: "backward.frame.fill") }
                    .buttonStyle(.bordered)
                Button { startPlay() } label: { Image(systemName: "play.fill") }.buttonStyle(PillButtonStyle(primary: true))
                Button { playStart = nil; step = min(Scene3D.range(mode).upperBound, step + 1) } label: { Image(systemName: "forward.frame.fill") }
                    .buttonStyle(.bordered)
            }
            if lens == "swing" && !compact {
                HStack(spacing: 6) {
                    Toggles(items: [(0.0, "정면"), (45.0, "사선"), (90.0, "옆")], sel: $viewDeg)
                    Spacer()
                    Toggles(items: Scene3D.Show.allCases.map { ($0.rawValue, $0.rawValue) }, sel: $showRaw)
                }
            }
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    Toggles(items: [("strip", "8컷"), ("curve", "곡선")], sel: $faceView).fixedSize()
                    if faceView == "curve" { OpenCurve(film: film, pos: pos) }
                    else { FaceStrip(film: film, current: min(shown, 7)) { k in playStart = nil; step = k } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
            HStack(spacing: 10) {
                Text("━ 백스윙").foregroundStyle(Color(Scene3D.backColor))
                Text("━ 다운스윙").foregroundStyle(Color(Scene3D.downColor))
                Text("➜ 페이스 방향").foregroundStyle(Color(IronModel.arrowColor))
                Spacer()
                Text("임팩트 " + (film.impact.map { Fmt.deg($0.open) } ?? "—")).bold()
            }
            .font(.caption)
            FaceStrip(film: film, current: min(shown, 7)) { k in playStart = nil; step = k }
            OpenCurve(film: film, pos: pos)
            }
        }
        .onAppear { s.show = Scene3D.Show(rawValue: showRaw) ?? .both; s.ghostDeg = viewDeg; rebuild(); startPlay() }
        .onChange(of: showRaw) { _, v in s.show = Scene3D.Show(rawValue: v) ?? .both }
        .onChange(of: viewDeg) { _, d in s.ghostDeg = d; rebuild(); resetKey += 1 }
        .onChange(of: id) { _, _ in rebuild(); startPlay(); resetKey += 1 }
        .onChange(of: mode) { _, _ in rebuild(); startPlay(); resetKey += 1 }
        .onChange(of: lens) { _, _ in rebuild(); startPlay(); resetKey += 1 }
        .onReceive(tick) { _ in frameTick() }
    }

    private func rebuild() {
        s.setGravity(m.link.cal.gravity)
        s.buildGhost(film: film, mode: mode, id: id)
        if lens == "head" {
            s.showGhost(false)            // 실시간 헤드 노드를 쓰고, 페이스를 마주 보는 시점
            s.setHelpers(true)
            s.preset(.oblique)
        } else {
            s.showGhost(true)
            s.ghostCamera(mode: mode)
        }
    }

    private func startPlay() { playStart = Date(); step = Scene3D.range(mode).lowerBound }

    private func frameTick() {
        let r = Scene3D.range(mode), cuts = film.cuts, sm = film.samples
        var sh = max(r.lowerBound, min(r.upperBound, step))
        var pos = Double(cuts[sh].i)
        var mq: Quat?, ms = 0.0
        if let st = playStart {
            let p = Date().timeIntervalSince(st) / Scene3D.stepSec
            let k = r.lowerBound + Int(p), f = p - floor(p)
            if k >= r.upperBound {
                playStart = nil; step = r.upperBound; sh = r.upperBound
                pos = r.upperBound == 7 ? Double(sm.count - 1) : Double(cuts[r.upperBound].i)
            } else {
                sh = k
                let sv = Double(cuts[k].i) + Double(cuts[k + 1].i - cuts[k].i) * f
                let i0 = min(Int(sv), sm.count - 1), i1 = min(i0 + 1, sm.count - 1)
                mq = Quat.slerp(sm[i0].q, sm[i1].q, sv - Double(i0))
                ms = sv
                pos = sv
            }
        } else if sh == 7 { pos = Double(sm.count - 1) }
        if shown != sh { shown = sh }
        if abs(self.pos - pos) > 0.02 { self.pos = pos }
        if lens == "head" {
            // 열림만 (로프트·라이 = 스윙 동작이 섞여 있어 뺌)
            let i0 = min(Int(pos), sm.count - 1), i1 = min(i0 + 1, sm.count - 1)
            let o = sm[i0].open + (sm[i1].open - sm[i0].open) * (pos - Double(i0))
            s.setLive(Quat.fromPose(open: o, loft: 0, lie: 0))
        } else {
            s.applyGhost(film: film, mode: mode, shown: sh, pos: pos, moverQ: mq, moverS: ms)
        }
    }
}

/// 3D 화면: 실시간 헤드 / 마지막 스윙 잔상
struct Swing3DView: View {
    @Environment(AppModel.self) private var m
    @State private var s = Scene3D()
    @State private var ghostOn = false
    @State private var view = Scene3D.View.oblique
    @State private var helpers = true
    @State private var resetKey = 0
    private let tick = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        let link = m.link
        let film = link.lastFilm
        ScrollView {
        VStack(spacing: 10) {
            HStack {
                Toggles(items: [(false, "실시간"), (true, "잔상")], sel: $ghostOn)
                    .disabled(film == nil)
                Spacer()
                if m.simOn {
                    Button(m.simWave ? "멈춤" : "흔들기") { m.toggleWave() }.font(.footnote.bold()).buttonStyle(.bordered).tint(C.gold)
                    Button("가짜 스윙") { m.sim?.swing(); m.simWave = false }.font(.footnote.bold()).buttonStyle(.bordered).tint(C.gold)
                }
            }
            if ghostOn, let film {
                GhostPanel(film: film, id: "last-\(film.dur)")
            } else {
                SceneKitView(s: s)
                    .id(resetKey)
                    .frame(maxWidth: .infinity)
                    .frame(height: 400)
                    .background(C.deep, in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) { liveInfo.padding(10) }
                HStack(spacing: 6) {
                    Toggles(items: [(Scene3D.View.oblique, "사선"), (.golfer, "골퍼"), (.top, "위"), (.front, "정면")], sel: $view)
                    ToggleChip(title: "보조선", on: $helpers)
                    Spacer()
                }
                Text(film == nil ? "스윙을 하면 잔상을 볼 수 있어요" : "끌어서 돌려 볼 수 있어요").font(.caption).foregroundStyle(C.gray)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        }
        .scrollDisabled(!ghostOn)        // 실시간 3D는 손가락으로 돌려야 하니 스크롤 끔
        .navigationTitle("3D")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            s.setGravity(link.cal.gravity)
            s.preset(view)
            #if DEBUG
            if let d = UserDefaults.standard.string(forKey: "debug.3d") {
                UserDefaults.standard.removeObject(forKey: "debug.3d")
                if d == "ghost" || d == "ghostback" { ghostOn = true }
            }
            #endif
            if m.simOn && !m.simWave && !ghostOn { m.toggleWave() }   // 둘러보기: 들어오면 페이스가 돌아가게
        }
        .onChange(of: view) { _, v in s.preset(v); resetKey += 1 }
        .onChange(of: helpers) { _, h in s.setHelpers(h) }
        .onChange(of: ghostOn) { _, on in if !on { s.preset(view); resetKey += 1 } }
        .onReceive(tick) { _ in
            s.setGravity(link.cal.gravity)
            if !ghostOn && link.headReady { s.setLive(link.q) }
        }
    }

    @ViewBuilder private var liveInfo: some View {
        if m.link.headReady {
            VStack(alignment: .leading, spacing: 2) {
                Text("열림 " + Fmt.deg(m.link.open)).bold().foregroundStyle(FaceClass(m.link.open).color)
                Text("로프트 \(Fmt.deg(m.link.loft)) · 라이 \(Fmt.deg(m.link.lie))").foregroundStyle(C.gray)
            }
            .font(.caption).padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        } else {
            Text(m.link.connected ? "보정 후에 움직입니다" : "연결하세요").font(.caption).foregroundStyle(C.gray)
                .padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
