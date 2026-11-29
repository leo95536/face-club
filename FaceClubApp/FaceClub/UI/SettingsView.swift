import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var importing = false
    @State private var confirmWipe = false
    @State private var note: String?
    @State private var exportURL: URL?

    private static let fbText = [
        "auto": "처음엔 매번 → 최근 20번 예측이 75% 맞으면 2번에 한 번, 85%면 5번에 한 번. 감이 생길수록 화면이 물러나요.",
        "every": "스윙마다 결과를 보여줘요. 처음 쓸 때·데모에 좋아요.",
        "five": "5번 치는 동안은 예측만 하고, 5번째에 다섯 개를 한꺼번에 봐요.",
        "out": "범위 안이면 조용히 넘어가고, 벗어나면 화면과 소리로 알려요.",
    ]

    var body: some View {
        @Bindable var store = m.store
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                section("결과 보여주는 빈도") {
                    Toggles(items: [("every", "매번"), ("five", "5번마다"), ("out", "범위 밖만"), ("auto", "자동")], sel: $store.data.set.fb)
                    Text(Self.fbText[store.data.set.fb] ?? "").font(.subheadline)
                    if store.data.set.fb == "out" {
                        Stepper("범위 ±\(Fmt.int(store.data.set.range))°", value: $store.data.set.range, in: 1...4, step: 1)
                    }
                    if store.data.set.fb == "auto" { Text("지금: " + store.fbLabel.replacingOccurrences(of: "자동 · ", with: "")).font(.caption).foregroundStyle(C.gray) }
                }
                section("예측할 때") {
                    Toggles(items: [(false, "방향만"), (true, "방향 + 확실/애매")], sel: $store.data.set.conf)
                }
                section("📌 기준 스윙") {
                    if let b = store.baseSwing {
                        (Text(Fmt.dayLabel(PracticeStore.day(b.t)) + " " + Fmt.hm(b.t) + " · ") + Text(Fmt.deg(b.imp)).bold().foregroundColor(FaceClass(b.imp).color))
                        if !b.memo.isEmpty { Text("“\(b.memo)”").font(.footnote).foregroundStyle(C.gray) }
                        Button("기준 해제") { store.setBase(b.id) }.buttonStyle(.bordered)
                    } else {
                        Text("없음 — 일지의 스윙 목록에서 스윙을 눌러 \"📌 기준 스윙으로\"").font(.subheadline).foregroundStyle(C.gray)
                    }
                }
                section("기록") {
                    Text("이 폰에 저장 중 · 스윙 \(store.data.swings.count)개, 실험 \(store.data.exps.count)개" + (m.simOn ? " (시뮬레이션 전용 기록)" : ""))
                        .font(.subheadline)
                    Text("웹(face_monitor.html)에서 내보낸 백업도 불러올 수 있어요.").font(.caption).foregroundStyle(C.gray)
                    HStack(spacing: 8) {
                        if let u = exportURL {
                            ShareLink(item: u) { Label("내보내기", systemImage: "square.and.arrow.up").lineLimit(1).fixedSize() }.buttonStyle(.bordered)
                        }
                        Button { importing = true } label: { Label("불러오기", systemImage: "square.and.arrow.down").lineLimit(1).fixedSize() }.buttonStyle(.bordered)
                        Spacer()
                        Button(role: .destructive) { confirmWipe = true } label: { Text("모두 지우기").lineLimit(1).fixedSize() }.buttonStyle(.bordered)
                    }
                    if let note { Text(note).font(.caption).foregroundStyle(C.gold) }
                }
                section("센서") {
                    HStack {
                        Button("모니터 · 보정 ›") { path.append(.calibration) }.buttonStyle(.bordered)
                        Button("3D · 잔상 ›") { path.append(.view3d) }.buttonStyle(.bordered)
                    }
                    Toggle("시뮬레이션 (보드 없이 써 보기)", isOn: Binding(get: { m.simOn }, set: { m.setSim($0); refreshExport() }))
                    if m.simOn {
                        Button("가짜 기록 11일치 채우기") { store.data = DemoData.make(); store.saveNow(); refreshExport() }.buttonStyle(.bordered)
                    }
                }
                section("예전 기능 (센서 Z축 각도)") {
                    HStack {
                        Button("레퍼런스 ›") { path.append(.reference) }.buttonStyle(.bordered)
                        Button("연습 8구간 ›") { path.append(.practice8) }.buttonStyle(.bordered)
                    }
                    Text("예전 펌웨어(FaceBLE01)에서도 동작해요.").font(.caption).foregroundStyle(C.gray)
                }
                Text("FaceClub \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.caption).foregroundStyle(C.gray)
            }
            .padding(16)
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
                note = "불러왔어요: 스윙 \(n.swings)개, 실험 \(n.exps)개 추가"
                refreshExport()
            } catch { note = "백업 파일을 읽지 못했어요" }
        }
        .confirmationDialog("모든 연습 기록을 지울까요? 되돌릴 수 없어요. 먼저 내보내기를 권해요.", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("모두 지우기", role: .destructive) { store.wipe(); refreshExport() }
        }
    }

    private func refreshExport() {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("faceclub-practice-\(PracticeStore.today).json")
        try? m.store.exportJSON().write(to: u, options: .atomic)
        exportURL = u
    }

    @ViewBuilder private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.caption).foregroundStyle(C.gray)
            content()
        }
        .cardStyle()
    }
}

/// 보정 + 실시간 각도 + 마지막 스윙 8컷 (웹 모니터 화면의 핵심만)
struct CalibrationView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]

    var body: some View {
        let link = m.link
        let c = link.cal
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SensorBar()
                // 실시간 큰 숫자 (예전 펌웨어면 센서 Z)
                let legacyZ = link.connected && !link.hasHead
                VStack(spacing: 4) {
                    Text(legacyZ ? "FACE ANGLE (센서 Z)" : "FACE OPEN (헤드 기준)").font(.caption).foregroundStyle(C.gray)
                    Text(legacyZ ? Fmt.deg(link.currentZ) : link.headReady ? Fmt.deg(link.open) : "--")
                        .font(.system(size: 64, weight: .black, design: .rounded))
                        .foregroundStyle(legacyZ ? FaceClass(link.currentZ).color : link.headReady ? FaceClass(link.open).color : C.gray)
                    if legacyZ {
                        Text("X \(Fmt.deg(link.axisX)) · Y \(Fmt.deg(link.axisY))").font(.subheadline).foregroundStyle(C.gray)
                    }
                    if link.headReady {
                        Text("로프트 \(Fmt.deg(link.loft)) · 라이 \(Fmt.deg(link.lie))").font(.subheadline).foregroundStyle(C.gray)
                        Text(link.moving ? "이동" : "정지").font(.caption.bold())
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background((link.moving ? C.gold : C.green).opacity(0.2), in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity)
                .cardStyle()

                if link.connected && link.hasHead { calCard(c) }

                if !link.monitorSwings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("스윙 기록 (최근 20개, 직전 정지 자세 대비)").font(.caption).foregroundStyle(C.gray)
                        ForEach(Array(link.monitorSwings.enumerated()), id: \.offset) { i, s in
                            HStack {
                                Text("#\(link.monitorSwings.count - i)").foregroundStyle(C.gray)
                                Text(Fmt.deg(s.angle)).bold().foregroundStyle(FaceClass(s.angle).color)
                                Text(FaceClass(s.angle).name).foregroundStyle(FaceClass(s.angle).color)
                                Spacer()
                                Text(s.time, format: .dateTime.hour().minute().second()).foregroundStyle(C.gray)
                            }
                            .font(.subheadline)
                        }
                    }
                    .cardStyle()
                }
                if let f = link.lastFilm {
                    Button("3D · 잔상으로 보기 ›") { path.append(.view3d) }.buttonStyle(.bigGhost)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("마지막 스윙 · 최대 회전 \(Fmt.int(f.peak))°/s" + (f.auto ? "" : " (단계 자동 구분 실패)"))
                            .font(.caption).foregroundStyle(f.peak >= 1900 ? C.red : C.gray)
                        ForEach(Array(f.cuts.enumerated()), id: \.offset) { i, cut in
                            HStack {
                                Text(cut.name).font(.subheadline.weight(i == f.impactIndex ? .heavy : .regular))
                                Spacer()
                                Text(Fmt.deg(cut.open)).font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(FaceClass(cut.open).color)
                            }
                        }
                    }
                    .cardStyle()
                }
            }
            .padding(16)
        }
        .navigationTitle("모니터 · 보정")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private func calCard(_ c: CalStatus) -> some View {
        let link = m.link
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(1...4, id: \.self) { st in
                    let done = c.state == .done || (c.state.calibrating && Int(c.state.rawValue) > st)
                    let now = c.state.calibrating && Int(c.state.rawValue) == st
                    Text(["멈춤", "열기·닫기", "토우", "로프트"][st - 1]).font(.caption.bold())
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(now ? .black : done ? C.green : C.gray)
                        .background(now ? C.gold : done ? C.green.opacity(0.18) : C.deep, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if c.state.calibrating, let t = calStepText[c.state] {
                Text(t.0).font(.title3.bold())
                Text(t.1).font(.subheadline).foregroundStyle(C.gray)
                Button("취소") { link.send(.cancel) }.buttonStyle(.bigGhost)
            } else if c.state == .done {
                HStack {
                    Text("보정 완료").font(.title3.bold())
                    Text(c.grade).font(.caption.weight(.black)).padding(.horizontal, 8).padding(.vertical, 3)
                        .background((c.grade == "GOOD" ? C.green : C.gold).opacity(0.25), in: Capsule())
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("품질 \(c.quality.isFinite ? String(format: "%.1f", c.quality) : "--")° (10° 이내 GOOD, 20° 이내 WARN)")
                    Text("샤프트-중력 \(c.shaftGravity.isFinite ? String(format: "%.0f", c.shaftGravity) : "--")° (오른손 약 28°, 왼손 약 152°)")
                    if c.warn.contains(.mixed) { Text("⚠ 보정 동작에 다른 방향 회전이 조금 섞였습니다.") }
                    if c.warn.contains(.loft) { Text("⚠ 로프트 검증 오차가 큽니다 (10~20°).") }
                    if c.warn.contains(.sign) { Text("⚠ 로프트 동작이 반대로 측정됐습니다. 페이스를 먼저 열었는지, 먼저 하늘 쪽으로 기울였는지 확인하세요.") }
                    if c.warn.contains(.reattach) { Text("⚠ 보정 때와 장착 방향이 달라 보입니다 (중력 30° 이상 차이). 다시 보정하세요.") }
                    if c.warn.contains(.addrPending) { Text("어드레스 자세로 멈추면 기준(0°)을 잡습니다.") }
                }
                .font(.footnote).foregroundStyle(C.gray)
                Button("다시 보정") { link.send(.startCal) }.buttonStyle(.bigGhost)
            } else if c.state == .fail {
                Text("보정 실패").font(.title3.bold()).foregroundStyle(C.red)
                Text(Int(c.reason) < calFailText.count ? calFailText[Int(c.reason)] : "사유 코드 \(c.reason)").font(.subheadline).foregroundStyle(C.gray)
                Button("다시 보정") { link.send(.startCal) }.buttonStyle(.big)
            } else {
                Text("보정이 필요해요").font(.title3.bold())
                Text("클럽에 붙인 방향을 앱이 알도록 세 동작을 합니다: 어드레스에서 멈춤 → 페이스 열고 닫기 → 토우 올리고 내리기 → 로프트 기울이기.")
                    .font(.subheadline).foregroundStyle(C.gray)
                Button("보정 시작") { link.send(.startCal) }.buttonStyle(.big)
            }
        }
        .cardStyle()
    }
}
