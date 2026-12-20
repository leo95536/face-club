import SwiftUI

/// 1. 연결: FaceClub 클럽 연결 상태 · 배터리. 실제 클럽이면 헤드 기준(보정)도 여기서 잡는다.
struct ConnectView: View {
    @Environment(DemoModel.self) private var m
    @Binding var path: [DemoRoute]

    var body: some View {
        let link = m.link
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.tight) {
                    Text("헤드 센서").font(T.label).foregroundStyle(C.gray)
                    Text("클럽 연결").font(T.title)
                }
                clubCard
                if !link.message.isEmpty && !m.simOn {
                    Text(link.message).font(T.sub).foregroundStyle(C.gray)
                }
                actions
            }
            .padding(Space.screen)
        }
        .navigationTitle("FaceClub")
        .navigationBarTitleDisplayMode(.large)
    }

    // MARK: - 클럽 카드

    private var clubCard: some View {
        let link = m.link
        return VStack(spacing: 0) {
            HStack(spacing: Space.inner) {
                Image(systemName: "figure.golf").font(.system(size: 28)).foregroundStyle(C.text)
                    .frame(width: 52, height: 52).background(C.raised, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: Space.tight) {
                    Text("FaceClub 클럽").font(T.cardTitle)
                    Text(m.simOn ? "시뮬레이션 (가짜 센서)" : "헤드 뒷면 센서").font(T.sub).foregroundStyle(C.gray)
                }
                Spacer()
                StatusChip(state: chipState)
            }
            .padding(.vertical, Space.row)
            Divider().overlay(C.line)
            row("배터리") {
                if let b = link.battery, link.connected {
                    HStack(spacing: 6) {
                        if BatteryLevel.low(b) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(C.text) }   // 주의 = 아이콘 + 굵게 (12/19)
                        Image(systemName: BatteryLevel.icon(b)).foregroundStyle(C.text)
                        Text("\(BatteryLevel.percent(b))%").font(T.value).fontWeight(BatteryLevel.low(b) ? .heavy : .semibold)
                        Text(String(format: "%.2fV", b)).font(T.label).monospacedDigit().foregroundStyle(C.gray)
                    }
                } else {
                    Text("—").font(T.value).foregroundStyle(C.gray)
                }
            }
            if link.connected {
                Divider().overlay(C.line)
                row("헤드 기준") { calStatus }
            }
        }
        .padding(.horizontal, Space.screen)
        .background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func row<V: View>(_ title: String, @ViewBuilder value: () -> V) -> some View {
        HStack {
            Text(title).font(T.body)
            Spacer()
            value()
        }
        .padding(.vertical, Space.row)
    }

    private var chipState: StatusChip.State {
        switch m.link.conn {
        case .connected: m.ready ? .ready : .connected
        case .scanning, .connecting: .searching
        case .off: .off
        }
    }

    /// 헤드 기준: 실제 센서는 켤 때마다 3동작 보정이 필요 (펌웨어가 보정을 저장하지 않음)
    @ViewBuilder private var calStatus: some View {
        let link = m.link
        if !link.hasHead {
            Warn("예전 펌웨어")
        } else if link.headReady && link.cal.grade != "GOOD" {
            Warn("잡힘 · 확인")
        } else if link.headReady {
            Label("잡힘", systemImage: "checkmark.circle.fill").font(T.body).foregroundStyle(C.text)
        } else if link.cal.state == .done {
            Text("어드레스에서 잠깐 멈추세요").font(T.body).foregroundStyle(C.gray)
        } else if link.cal.state.calibrating {
            Text("보정 중").font(T.body).foregroundStyle(C.text)
        } else {
            Warn("필요")
        }
    }

    // MARK: - 버튼

    @ViewBuilder private var actions: some View {
        let link = m.link
        VStack(spacing: Space.inner) {
            if link.connected && link.hasHead && !link.headReady && !m.simOn {
                calibrationGuide
            } else if link.connected && !m.simOn, let w = Self.warnText(link.cal) {
                warnCard(w)
            }
            switch link.conn {
            case .off:
                Button("클럽 연결") { m.connectClub() }.buttonStyle(.big)
                Button("클럽 없이 시뮬레이션") { m.startSim() }.buttonStyle(.bigGhost)
            case .scanning, .connecting:
                Button {} label: { HStack(spacing: 8) { ProgressView(); Text(link.conn == .scanning ? "클럽 찾는 중…" : "연결 중…") } }
                    .buttonStyle(.bigGhost).disabled(true)
                Button("취소") { m.disconnect() }.font(T.cardTitle).foregroundStyle(C.gray)
            case .connected:
                Button("스윙 보기") { path = [.swing] }.buttonStyle(.big).disabled(!m.ready).opacity(m.ready ? 1 : 0.4)
                HStack(spacing: Space.section) {
                    if link.hasHead && !m.simOn && link.cal.state == .done {   // 센서를 다시 붙였을 때 (D25)
                        Button("다시 보정") { link.send(.startCal) }.font(T.cardTitle).foregroundStyle(C.gray)
                    }
                    Button("연결 끊기") { m.disconnect() }.font(T.cardTitle).foregroundStyle(C.gray)
                }
                .padding(.top, Space.tight)
            }
        }
    }

    /// 보정은 끝났지만 펌웨어가 경고를 보낸 경우 (19b10006 둘째 바이트, 본 앱 보정 화면과 같은 뜻)
    static func warnText(_ c: CalStatus) -> String? {
        guard c.state == .done else { return nil }
        let w = c.warn
        if w.contains(.sign) { return "열기·기울이기 방향이 반대로 잡혔어요. 페이스를 \"먼저 열고\" 닫았는지 확인하고 다시 보정하세요." }
        if w.contains(.reattach) { return "센서를 다시 붙인 것 같아요 (중력 방향이 30° 넘게 달라짐). 다시 보정하세요." }
        if w.contains(.mixed) { return "열고 닫을 때 다른 방향 회전이 섞였어요. 그 동작만 하도록 다시 보정하면 더 정확해요." }
        if w.contains(.loft) { return "기울이기 검증이 10° 넘게 어긋났어요 (품질 \(String(format: "%.0f", c.quality))°). 다시 보정하면 더 정확해요." }
        return nil
    }

    private func warnCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.inner) {
            Text("헤드 기준 확인").font(T.heading)
            Text(text).font(T.sub).foregroundStyle(C.gray)
            Button("다시 보정") { m.link.send(.startCal) }.buttonStyle(.bigGhost)
        }
        .cardStyle()
    }

    /// 실제 클럽: 보정 안내 한 장 (단계 문구는 본 앱과 같은 calStepText)
    private var calibrationGuide: some View {
        let link = m.link
        return VStack(alignment: .leading, spacing: Space.inner) {
            if let step = CalMotion(link.cal.state), link.cal.state.calibrating {
                // 지금 단계: 3D 헤드가 그 동작을 1초 박자로 보여 줌 (12/20)
                Text("헤드 기준 잡기 · \(step.number)/\(CalMotion.steps.count)").font(T.label).foregroundStyle(C.gray)
                CalGuideView(step: step)
                Button("보정 취소") { link.send(.cancel) }.buttonStyle(.bigGhost)
            } else {
                Text("헤드 기준 잡기").font(T.heading)
                if link.cal.state == .fail {
                    Label(calFailText[min(Int(link.cal.reason), calFailText.count - 1)], systemImage: "exclamationmark.triangle.fill")
                        .font(T.body.weight(.semibold)).foregroundStyle(C.text)
                }
                Text("2단계, 약 10초. 아래처럼 따라 하세요.").font(T.sub).foregroundStyle(C.gray)
                CalGuideView(step: nil)          // 보정 전: 두 단계를 차례로 미리 보기
                if link.cal.state != .done {
                    Button("보정 시작") { link.send(.startCal) }.buttonStyle(.big)
                }
            }
        }
        .cardStyle()
    }
}

/// 상태 칩 (작은 둥근 알약). 색 없이: 연결됨·준비됨 = 글자색 점, 주의 = ⚠ + 굵게 (12/19 색표, 노랑은 임팩트에만)
struct StatusChip: View {
    enum State { case off, searching, connected, ready }
    let state: State

    var body: some View {
        HStack(spacing: 5) {
            switch state {
            case .off: Circle().stroke(C.gray, lineWidth: 1.5).frame(width: 7, height: 7)
            case .searching: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
            case .connected, .ready: Circle().fill(C.text).frame(width: 7, height: 7)
            }
            Text(text).font(state == .searching ? T.labelBold.weight(.heavy) : T.labelBold)
        }
        .foregroundStyle(state == .off ? C.gray : C.text)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(C.raised, in: Capsule())
    }

    private var text: String {
        switch state {
        case .off: "연결 안 됨"
        case .searching: "찾는 중"
        case .connected: "연결됨"
        case .ready: "준비됨"
        }
    }
}

/// 주의 표시: ⚠ 아이콘 + 굵은 글자 (글자색)
struct Warn: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(T.body.weight(.bold)).foregroundStyle(C.text)
    }
}
