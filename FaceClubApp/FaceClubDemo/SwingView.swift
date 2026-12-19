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
        VStack(alignment: .leading, spacing: Space.section) {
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
                Button("가짜 스윙") { m.fakeSwing() }.buttonStyle(.bigGhost).disabled(link.moving)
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

    // MARK: - 결과 숫자

    private var result: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(m.link.moving ? "스윙 중…" : m.swingCount > 0 ? "임팩트 페이스" : "클럽을 휘둘러 보세요")
                .font(T.label).foregroundStyle(C.gray)
            if let o = m.impactOpen {
                let k = FaceClass(o)
                HStack(alignment: .firstTextBaseline, spacing: Space.inner) {
                    Text(Fmt.deg(o)).font(T.hero).foregroundStyle(k.color).contentTransition(.numericText())
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(k.name).font(T.heading).foregroundStyle(k.color)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text(m.film == nil ? "—" : "다시 휘둘러 보세요").font(m.film == nil ? T.hero : T.heading).foregroundStyle(C.gray)
            }
            Text("열림 +, 닫힘 −, ±2° 안은 스퀘어").font(T.sub).foregroundStyle(C.gray)
        }
    }

    // MARK: - 3D

    private var panel: some View {
        DemoSceneView(s: s)
            .id(resetKey)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                if view == "ghost" && m.film == nil {
                    Text("휘두르면 헤드가 지나간 길이 그려져요").font(T.body).foregroundStyle(C.gray)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Group {
                    if view == "ghost" {
                        HStack(spacing: 10) {
                            Text("━ 백스윙").foregroundStyle(Color(DemoScene.backColor))
                            Text("━ 다운스윙").foregroundStyle(Color(DemoScene.downColor))
                            Text("◯ 임팩트").foregroundStyle(Color(DemoScene.gold))
                        }
                    } else if m.link.headReady {
                        Text("지금 " + Fmt.deg(m.link.open)).foregroundStyle(FaceClass(m.link.open).color)
                    }
                }
                .font(T.tinyBold).padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6)).padding(10)
            }
            .overlay(alignment: .bottomTrailing) {
                Text("끌어서 돌려 보기").font(T.tiny).foregroundStyle(C.gray).padding(10)
            }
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
            if link.headReady { s.setLive(link.q) }
            return
        }
        guard let f = m.film else { return }
        let last = Double(f.samples.count - 1)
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
            HStack(spacing: 4) {
                Image(systemName: BatteryLevel.icon(b))
                Text("\(BatteryLevel.percent(b))%").monospacedDigit()
            }
            .font(T.label)
            .foregroundStyle(BatteryLevel.low(b) ? C.gold : C.gray)
            .accessibilityLabel("배터리 \(BatteryLevel.percent(b))퍼센트")
        }
    }
}
