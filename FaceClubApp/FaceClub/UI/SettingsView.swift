import SwiftUI
import UniformTypeIdentifiers

/// 설정 한 행 (아이콘 · 제목 · 오른쪽 값 · ›) — iOS 설정
struct SettingsRow<Trailing: View>: View {
    let icon: String
    let title: String
    var tint: Color = C.text
    var chevron = true
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint).frame(width: 28)
            Text(title).foregroundStyle(tint == C.red ? C.red : C.text)
            Spacer()
            trailing()
            if chevron { Image(systemName: "chevron.right").font(T.section).foregroundStyle(C.gray) }
        }
        .padding(.horizontal, Space.screen).padding(.vertical, Space.row)
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(icon: String, title: String, tint: Color = C.text, chevron: Bool = true) {
        self.init(icon: icon, title: title, tint: tint, chevron: chevron) { EmptyView() }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var importing = false
    @State private var confirmWipe = false
    @State private var note: String?
    @State private var exportURL: URL?

    private static let fbText = [
        "auto": "예측이 잘 맞을수록 결과를 덜 보여줘요. 적중률 75%면 2번에 한 번, 85%면 5번에 한 번.",
        "every": "스윙마다 결과를 보여줘요.",
        "five": "다섯 번 예측만 하고, 다섯 번째에 모아서 보여줘요.",
        "out": "범위 안이면 조용히, 벗어나면 소리와 함께 보여줘요.",
    ]

    @AppStorage("appearance") private var appearance = "light"

    var body: some View {
        @Bindable var store = m.store
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {   // 섹션 사이 규칙 (docs/design/system.md)
                group("화면") {   // 기본 라이트 (레오 11/30)
                    Toggles(items: [("light", "라이트"), ("dark", "다크"), ("system", "시스템")], sel: $appearance)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.screen)
                }
                group("결과 보여주기") {   // 예전 "결과 공개" (12/1 말 정리)
                    VStack(alignment: .leading, spacing: Space.inner) {
                        Toggles(items: [("auto", "자동"), ("every", "매번"), ("five", "5번마다"), ("out", "범위 밖만")], sel: $store.data.set.fb)
                        Text(Self.fbText[store.data.set.fb] ?? "").font(T.sub).foregroundStyle(C.gray)
                        if store.data.set.fb == "out" {
                            Stepper("범위 ±\(Fmt.int(store.data.set.range))°", value: $store.data.set.range, in: 1...4, step: 1)
                        }
                        if store.data.set.fb == "auto" {
                            HStack { Text("지금").foregroundStyle(C.gray); Text(store.fbLabel) }.font(T.sub)
                        }
                    }
                    .padding(Space.screen)
                }
                group("예측", footer: "\"방금 페이스는?\"에 답할 때 확실 / 애매도 고르게 해요. 예측 적중률은 결과를 얼마나 자주 보여줄지(자동)에 쓰여요.") {
                    HStack {
                        Text("확신도도 묻기")
                        Spacer()
                        Toggle("", isOn: $store.data.set.conf).labelsHidden().tint(C.green)
                    }
                    .padding(.horizontal, Space.screen).padding(.vertical, Space.row)
                }
                group("기준 스윙", footer: "스윙 3D에서 📌로 고른 스윙이에요. 연습 중 결과에 '기준 대비' 각도와 점선 곡선으로 비교돼요.") {
                    if let b = store.baseSwing {
                        HStack(spacing: 12) {
                            Image(systemName: "pin.fill").font(.system(size: 15, weight: .semibold)).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.dayLabel(PracticeStore.day(b.t)) + " " + Fmt.hm(b.t))
                                if !b.memo.isEmpty { Text(b.memo).font(T.label).foregroundStyle(C.gray) }
                            }
                            Spacer()
                            Text(Fmt.deg(b.imp)).font(T.value).foregroundStyle(FaceClass(b.imp).color)
                        }
                        .padding(.horizontal, Space.screen).padding(.vertical, Space.row)
                        divider
                        Button { store.setBase(b.id) } label: { SettingsRow(icon: "pin.slash", title: "기준 해제", chevron: false) }.buttonStyle(.plain)
                    } else {
                        Text("스윙 3D 화면에서 고를 수 있어요").font(T.body).foregroundStyle(C.gray).padding(Space.screen)
                    }
                }
                group("기록", footer: m.simOn ? "데모 기록은 실제 기록과 따로 저장돼요" : "앱을 지우면 기록도 지워져요. 가끔 내보내 두세요.") {
                    SettingsRow(icon: "internaldrive", title: "이 폰", chevron: false) {
                        Text("스윙 \(store.data.swings.count) · 큐 \(store.data.exps.count) · 문제 \(store.data.problems.count)").foregroundStyle(C.gray).monospacedDigit()
                    }
                    divider
                    if let u = exportURL {
                        ShareLink(item: u) { SettingsRow(icon: "square.and.arrow.up", title: "내보내기") }.buttonStyle(.plain)
                        divider
                    }
                    Button { importing = true } label: { SettingsRow(icon: "square.and.arrow.down", title: "불러오기 (웹 백업도 가능)") }.buttonStyle(.plain)
                    divider
                    Button { path.append(.backups) } label: { SettingsRow(icon: "clock.arrow.circlepath", title: "백업에서 되돌리기") }.buttonStyle(.plain)
                    divider
                    Button { confirmWipe = true } label: { SettingsRow(icon: "trash", title: "모두 지우기", tint: C.red, chevron: false) }.buttonStyle(.plain)
                }
                if let note { Text(note).font(T.sub).foregroundStyle(C.gold).padding(.horizontal, 4) }
                group("센서") {
                    Button { path.append(.calibration) } label: { SettingsRow(icon: "scope", title: "모니터 · 보정") }.buttonStyle(.plain)
                    divider
                    Button { path.append(.view3d) } label: { SettingsRow(icon: "cube", title: "3D") }.buttonStyle(.plain)
                    divider
                    HStack(spacing: 12) {
                        Image(systemName: "play.circle").font(.system(size: 15, weight: .semibold)).frame(width: 28)
                        Text("데모 모드")
                        Spacer()
                        Toggle("", isOn: Binding(get: { m.simOn }, set: { m.setSim($0); refreshExport() })).labelsHidden().tint(C.green)
                    }
                    .padding(.horizontal, Space.screen).padding(.vertical, Space.row)
                    if m.simOn {
                        divider
                        Button { store.data = DemoData.make(); store.saveNow(); refreshExport() } label: {
                            SettingsRow(icon: "tray.full", title: "데모 기록 채우기", chevron: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                group("예전 기능", footer: "센서 Z축 각도를 써요. 예전 펌웨어(FaceBLE01)에서도 동작해요.") {
                    Button { path.append(.reference) } label: { SettingsRow(icon: "list.number", title: "레퍼런스") }.buttonStyle(.plain)
                    divider
                    Button { path.append(.practice8) } label: { SettingsRow(icon: "square.grid.3x3", title: "연습 8구간") }.buttonStyle(.plain)
                }
                Text("FaceClub \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(T.sub).foregroundStyle(C.gray).frame(maxWidth: .infinity)
            }
            .padding(Space.screen)
        }
        .navigationTitle("설정")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refreshExport)
        .onChange(of: store.data.set) { _, _ in store.save() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            guard case .success(let url) = r else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            do {
                let n = try store.importJSON(Data(contentsOf: url))
                note = "불러왔어요 · 스윙 \(n.swings), 연습 \(n.exps)"
                refreshExport()
            } catch { note = "백업 파일을 읽지 못했어요" }
        }
        .confirmationDialog("모든 연습 기록을 지울까요? 되돌릴 수 없어요.", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("모두 지우기", role: .destructive) { store.wipe(); refreshExport() }
        }
    }

    private var divider: some View { Divider().overlay(C.line).padding(.leading, 56) }

    private func refreshExport() {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("faceclub-practice-\(PracticeStore.today).json")
        try? m.store.exportJSON().write(to: u, options: .atomic)
        exportURL = u
    }

    /// 섹션 = 머리말 + 그룹 상자 (+ 아래 설명)
    @ViewBuilder private func group(_ title: String, footer: String? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title)
            VStack(alignment: .leading, spacing: 0) { content() }
                .background(C.card, in: RoundedRectangle(cornerRadius: 14))
            if let footer { Text(footer).font(T.sub).foregroundStyle(C.gray).padding(.horizontal, 4) }
        }
    }
}

struct CalibrationView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]

    var body: some View {
        let link = m.link
        let c = link.cal
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                SensorBar()
                // 실시간 큰 숫자 (예전 펌웨어면 센서 Z)
                let legacyZ = link.connected && !link.hasHead
                VStack(spacing: 4) {
                    Text(legacyZ ? "페이스 각도 · 센서 Z" : "열림 · 헤드 기준").font(T.label).foregroundStyle(C.gray)
                    Text(legacyZ ? Fmt.deg(link.currentZ) : link.headReady ? Fmt.deg(link.open) : "--")
                        .font(T.hero)
                        .foregroundStyle(legacyZ ? FaceClass(link.currentZ).color : link.headReady ? FaceClass(link.open).color : C.gray)
                    if legacyZ {
                        Text("X \(Fmt.deg(link.axisX)) · Y \(Fmt.deg(link.axisY))").font(T.body).foregroundStyle(C.gray)
                    }
                    if link.headReady {
                        Text("로프트 \(Fmt.deg(link.loft)) · 라이 \(Fmt.deg(link.lie))").font(T.body).foregroundStyle(C.gray)
                        Text(link.moving ? "이동" : "정지").font(T.labelBold)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background((link.moving ? C.gold : C.green).opacity(0.2), in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity)
                .cardStyle()

                if link.connected && link.hasHead { calCard(c) }

                if !link.monitorSwings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader("최근 스윙", trailing: "직전 멈춤 대비")
                        ForEach(Array(link.monitorSwings.enumerated()), id: \.offset) { i, s in
                            HStack {
                                Text("#\(link.monitorSwings.count - i)").foregroundStyle(C.gray)
                                Text(Fmt.deg(s.angle)).bold().foregroundStyle(FaceClass(s.angle).color)
                                Text(FaceClass(s.angle).name).foregroundStyle(FaceClass(s.angle).color)
                                Spacer()
                                Text(s.time, format: .dateTime.hour().minute().second()).foregroundStyle(C.gray)
                            }
                            .font(T.body)
                        }
                    }
                    .cardStyle()
                }
                if let f = link.lastFilm {
                    Button("3D로 보기") { path.append(.view3d) }.buttonStyle(.bigGhost)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("마지막 스윙 · 최대 \(Fmt.int(f.peak))°/s" + (f.auto ? "" : " · 단계 구분 실패"))
                            .font(T.label).foregroundStyle(f.peak >= 1900 ? C.red : C.gray)
                        ForEach(Array(f.cuts.enumerated()), id: \.offset) { i, cut in
                            HStack {
                                Text(cut.name).font(i == f.impactIndex ? T.cardTitle : T.body)
                                Spacer()
                                Text(Fmt.deg(cut.open)).font(T.body.monospacedDigit().weight(.bold)).foregroundStyle(FaceClass(cut.open).color)
                            }
                        }
                    }
                    .cardStyle()
                }
            }
            .padding(Space.screen)
        }
        .navigationTitle("모니터 · 보정")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private func calCard(_ c: CalStatus) -> some View {
        let link = m.link
        VStack(alignment: .leading, spacing: Space.inner) {
            HStack(spacing: 6) {
                ForEach(1...2, id: \.self) { st in      // 12/21 D35: 멈춤 → 열기·닫기 두 단계
                    let done = c.state == .done || (c.state.calibrating && Int(c.state.rawValue) > st)
                    let now = c.state.calibrating && Int(c.state.rawValue) == st
                    Text(["멈춤", "열기·닫기"][st - 1]).font(T.labelBold)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(now ? .black : done ? C.green : C.gray)
                        .background(now ? C.gold : done ? C.green.opacity(0.18) : C.deep, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if c.state.calibrating, let t = calStepText[c.state] {
                Text(t.0).font(T.heading)
                Text(t.1).font(T.body).foregroundStyle(C.gray)
                Button("취소") { link.send(.cancel) }.buttonStyle(.bigGhost)
            } else if c.state == .done {
                HStack {
                    Text("보정 완료").font(T.heading)
                    Text(c.grade).font(T.labelBold).padding(.horizontal, 8).padding(.vertical, 3)
                        .background((c.grade == "GOOD" ? C.green : C.gold).opacity(0.25), in: Capsule())
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("축 흔들림 \(c.quality.isFinite ? String(format: "%.1f", c.quality) : "--")° (10° 이내 GOOD)")
                    Text("샤프트-중력 \(c.shaftGravity.isFinite ? String(format: "%.0f", c.shaftGravity) : "--")° (오른손 약 28°, 왼손 약 152°)")
                    if c.warn.contains(.mixed) { Text("⚠ 보정 동작에 다른 방향 회전이 조금 섞였습니다.") }
                    if c.warn.contains(.loft) { Text("⚠ 로프트 검증 오차가 큽니다 (10~20°).") }
                    if c.warn.contains(.sign) { Text("⚠ 로프트 동작이 반대로 측정됐습니다. 페이스를 먼저 열었는지, 먼저 하늘 쪽으로 기울였는지 확인하세요.") }
                    if c.warn.contains(.reattach) { Text("⚠ 보정 때와 장착 방향이 달라 보입니다 (중력 30° 이상 차이). 다시 보정하세요.") }
                    if c.warn.contains(.addrPending) { Text("어드레스 자세로 멈추면 기준(0°)을 잡습니다.") }
                }
                .font(T.sub).foregroundStyle(C.gray)
                Button("다시 보정") { link.send(.startCal) }.buttonStyle(.bigGhost)
            } else if c.state == .fail {
                Text("보정 실패").font(T.heading).foregroundStyle(C.red)
                Text(Int(c.reason) < calFailText.count ? calFailText[Int(c.reason)] : "사유 코드 \(c.reason)").font(T.body).foregroundStyle(C.gray)
                Button("다시 보정") { link.send(.startCal) }.buttonStyle(.big)
            } else {
                Text("보정이 필요해요").font(T.heading)
                Text("클럽에 붙인 방향을 앱이 알도록 세 동작을 합니다: 어드레스에서 멈춤 → 페이스 열고 닫기 → 토우 올리고 내리기 → 로프트 기울이기.")
                    .font(T.body).foregroundStyle(C.gray)
                Button("보정 시작") { link.send(.startCal) }.buttonStyle(.big)
            }
        }
        .cardStyle()
    }
}


/// 백업에서 되돌리기 (D10): 하루 한 번 자동 7일치 · 새 구조 옮기기 전 · 되돌리기 전
struct BackupView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var pick: PracticeStore.Backup?
    @State private var done = false

    private static let kindName = ["auto": "자동 백업", "before-v2": "새 구조로 옮기기 전", "before-restore": "되돌리기 전"]

    var body: some View {
        let list = m.store.backups()
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.tight) {
                    Text("설정 · 기록").font(T.label).foregroundStyle(C.gray)
                    Text("백업에서 되돌리기").font(T.title)
                    Text("하루 한 번 자동으로 \(PracticeStore.keepBackups)일치를 남겨요. 되돌리면 지금 기록도 먼저 백업돼요.").font(T.sub).foregroundStyle(C.gray)
                }
                if list.isEmpty {
                    Text("아직 백업이 없어요").font(T.body).foregroundStyle(C.gray).cardStyle()
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, b in
                            if i > 0 { Divider().overlay(C.line) }
                            HStack(spacing: Space.inner) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Fmt.dayLabel(PracticeStore.day(b.date.timeIntervalSince1970 * 1000)) + " " + Fmt.hm(b.date.timeIntervalSince1970 * 1000)).font(T.cardTitle)
                                    Text((Self.kindName[b.kind] ?? b.kind) + " · 스윙 \(b.swings) · 문제 \(b.problems)").font(T.label).foregroundStyle(C.gray)
                                }
                                Spacer()
                                Button("되돌리기") { pick = b }.buttonStyle(PillButtonStyle())
                            }
                            .padding(.vertical, Space.row)
                        }
                    }
                    .padding(.horizontal, Space.screen)
                    .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                }
                if done { Label("되돌렸어요", systemImage: "checkmark.circle.fill").font(T.cardTitle).foregroundStyle(C.green) }
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("백업")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("이 백업으로 되돌릴까요?", isPresented: Binding(get: { pick != nil }, set: { if !$0 { pick = nil } }), titleVisibility: .visible) {
            Button("되돌리기", role: .destructive) { if let b = pick, m.store.restore(b) { done = true }; pick = nil }
        } message: {
            Text("지금 기록(스윙 \(m.store.data.swings.count))은 먼저 백업돼서 다시 돌아올 수 있어요.")
        }
    }
}
