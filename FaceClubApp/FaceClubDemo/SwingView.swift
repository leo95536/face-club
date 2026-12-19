import Combine
import SwiftUI

/// 2. 스윙: 휘두르면 잔상(백스윙·다운스윙 원, 임팩트 강조)과 임팩트 페이스 각 하나를 크게.
///    [잔상 | 실시간 3D]로 바꿔 볼 수 있다.
struct SwingView: View {
    @Environment(DemoModel.self) private var m
    @Binding var path: [DemoRoute]
    @AppStorage("demo.view") private var view = "ghost"
    @State private var s = DemoScene()
    @State private var resetKey = 0
    @State private var builtCount = -1
    @State private var playStart: Date?
    private let tick = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()
    static let playSec = 2.4          // 잔상 재생 길이 (실제 스윙 약 1.5초를 천천히)

    var body: some View {
        let link = m.link
        VStack(alignment: .leading, spacing: Space.inner + Space.tight) {
            if !link.connected {
                disconnected
            }
            result
            VStack(spacing: Space.inner) {
                Toggles(items: [("ghost", "잔상"), ("live", "실시간 3D")], sel: $view)
                    .frame(maxWidth: .infinity, alignment: .leading)
                panel
            }
            if m.simOn {
                Button("데모 스윙") { m.fakeSwing() }.buttonStyle(.big).disabled(link.moving).opacity(link.moving ? 0.5 : 1)
            }
        }
        .padding(.horizontal, Space.screen)
        .padding(.bottom, Space.screen)
        .navigationTitle("스윙")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { batteryChip } }
        .onAppear {
            s.setGravity(link.cal.gravity)
            rebuildIfNeeded(play: false)
            applyView()
        }
        .onDisappear { m.setWave(false) }
        .onChange(of: view) { _, _ in applyView() }
        .onChange(of: m.swingCount) { _, _ in
            view = "ghost"            // 새 스윙이 오면 결과(잔상)부터 (D24)
            rebuildIfNeeded(play: true)
            applyView()
        }
        .onReceive(tick) { _ in frameTick() }
    }

    // MARK: - 결과: 반원 게이지 (12/19 시안 10번, 7번 게이지)

    private var result: some View {
        VStack(spacing: Space.tight) {
            Text(m.link.moving ? "스윙 중…" : m.swingCount > 0 ? "임팩트 페이스" : "클럽을 휘둘러 보세요")
                .font(T.sub).foregroundStyle(C.gray)
            FaceGauge(value: m.impactOpen, missed: m.film != nil && m.impactOpen == nil)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 3D

    private var panel: some View {
        DemoSceneView(s: s)
            .id(resetKey)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: 0x0E0E10), in: RoundedRectangle(cornerRadius: 14))   // 3D 상자는 라이트에서도 어둡게 (레오 12/19)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay {
                if view == "ghost" && m.film == nil {
                    Text("휘두르면 헤드가 지나간 길이 그려져요").font(T.body).foregroundStyle(C.gray)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Group {
                    if view == "ghost" {
                        HStack(spacing: 10) {
                            (Text("━ ").foregroundColor(Color(C3D.swingBack)) + Text("백스윙"))
                            (Text("━ ").foregroundColor(Color(C3D.swingDown)) + Text("다운스윙"))
                            (Text("○ ").foregroundColor(Color(C3D.impact)) + Text("임팩트"))
                        }
                    } else if m.link.headReady {
                        Text("지금 " + Fmt.deg(m.link.open)).foregroundStyle(Color(FaceClass(m.link.open).color3D))
                    }
                }
                .font(T.tinyBold).foregroundStyle(C.gray).padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6)).padding(10)
            }
            .overlay(alignment: .bottomTrailing) {
                Text("끌어서 돌려 보기").font(T.tiny).foregroundStyle(C.gray).padding(10)
            }
            .environment(\.colorScheme, .dark)
    }

    private func applyView() {
        if view == "live" {
            s.showLive()
            m.setWave(true)          // 시뮬레이션이면 페이스가 천천히 열리고 닫힘 (실제 클럽이면 아무 일 없음)
        } else {
            m.setWave(false)
            s.showGhost()
        }
        resetKey += 1                // 손으로 돌려 놓은 시점을 처음으로
    }

    private func rebuildIfNeeded(play: Bool) {
        guard let f = m.film, builtCount != m.swingCount else { return }
        builtCount = m.swingCount
        s.buildGhost(film: f)
        playStart = play ? Date() : nil
        s.applyGhost(pos: play ? 0 : Double(f.samples.count - 1), playing: false)
    }

    private func frameTick() {
        let link = m.link
        if s.setGravity(link.cal.gravity) {   // 손 방향이 바뀌면 헤드를 다시 만들었으니 잔상도 다시
            builtCount = -1
            rebuildIfNeeded(play: false)
            applyView()
        }
        if view == "live" {
            if link.headReady { s.setLive(link.q); s.setFaceColor(link.open) }
            return
        }
        guard let f = m.film else { return }
        let last = Double(f.samples.count - 1)
        #if DEBUG
        if let fr = DemoShots.freezeAt { s.applyGhost(pos: fr * last, playing: true); return }   // 캡처용: 재생 중간에 멈춤
        #endif
        if let st = playStart {
            let u = Date().timeIntervalSince(st) / Self.playSec
            if u >= 1 {
                playStart = nil
                s.applyGhost(pos: last, playing: false)
            } else {
                s.applyGhost(pos: u * last, playing: true)
            }
        }
    }

    // MARK: - 연결

    private var disconnected: some View {
        HStack {
            VStack(alignment: .leading, spacing: Space.tight) {
                Text("클럽 연결이 끊겼어요").font(T.cardTitle)
                if !m.link.message.isEmpty { Text(m.link.message).font(T.sub).foregroundStyle(C.gray) }
            }
            Spacer()
            Button("연결") { path = [] }.font(T.cardTitle)
        }
        .cardStyle()
    }

    @ViewBuilder private var batteryChip: some View {
        if let b = m.link.battery, m.link.connected {
            let low = BatteryLevel.low(b)
            HStack(spacing: 6) {
                if low { Image(systemName: "exclamationmark.triangle.fill") } else { Circle().fill(C.text).frame(width: 7, height: 7) }
                Text("연결됨 · \(BatteryLevel.percent(b))%").monospacedDigit().fontWeight(low ? .bold : .regular)
            }
            .font(T.label)
            .foregroundStyle(C.text)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("연결됨, 배터리 \(BatteryLevel.percent(b))퍼센트" + (low ? ", 낮음" : ""))
        }
    }
}

/// 임팩트 페이스 반원 게이지: −10° ~ +10° (넘으면 끝에 고정), 닫힘 · 스퀘어(±2°) · 열림 세 구간.
/// 지금 판정 구간만 진하게, 나머지 25%(라이트 20%). 흰 테 동그라미 = 지금 값, 가운데 숫자 = 판정색
struct FaceGauge: View {
    let value: Double?
    var missed = false
    @Environment(\.colorScheme) private var scheme
    static let range = 10.0

    var body: some View {
        let k = value.map { FaceClass($0) }
        VStack(spacing: Space.tight) {
            ZStack {
                Canvas { ctx, size in
                    let w = size.width, r = w * 0.4, cx = w / 2, cy = size.height - 20
                    func pt(_ v: Double) -> CGPoint {
                        let a = (180 + (min(max(v, -Self.range), Self.range) + Self.range) / (2 * Self.range) * 180) * .pi / 180
                        return CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
                    }
                    func arc(_ a: Double, _ b: Double) -> Path {
                        var p = Path(); p.move(to: pt(a))
                        for i in 1...24 { p.addLine(to: pt(a + (b - a) * Double(i) / 24)) }
                        return p
                    }
                    let faint = scheme == .dark ? 0.25 : 0.2
                    let segs: [(Double, Double, FaceClass, CGLineCap)] = [(-10, -2, .c, .round), (-2, 2, .s, .butt), (2, 10, .o, .round)]
                    for (a, b, cls, cap) in segs {
                        ctx.stroke(arc(a, b), with: .color(cls.color.opacity(k == cls ? 1 : faint)),
                                   style: StrokeStyle(lineWidth: 14, lineCap: cap))
                    }
                    if let v = value {
                        let p = pt(v)
                        let dot = Path(ellipseIn: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20))
                        ctx.fill(dot, with: .color(C.bg))
                        ctx.stroke(dot, with: .color(C.text), lineWidth: 4)
                    }
                }
                VStack(spacing: 0) {
                    Text(value.map { Fmt.deg($0) } ?? "—")
                        .font(T.gauge).foregroundStyle(k?.color ?? C.gray)
                        .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                    Text(k?.name ?? (missed ? "다시 휘둘러 보세요" : " "))
                        .font(T.cardTitle).fontWeight(.bold).foregroundStyle(k?.color ?? C.gray)
                }
                .padding(.top, 52)
            }
            .frame(width: 300, height: 170)
            HStack {
                Text("닫힘 −10°").foregroundStyle(C.faceClosed)
                Spacer()
                Text("스퀘어 ±2°").foregroundStyle(C.faceSquareText)
                Spacer()
                Text("+10° 열림").foregroundStyle(C.faceOpenText)
            }
            .font(T.label)
            .frame(width: 300)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.map { "임팩트 페이스 \(Fmt.deg($0)), \(FaceClass($0).name)" } ?? "아직 스윙 없음")
    }
}
