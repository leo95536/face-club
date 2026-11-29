import SwiftUI

/// 편차 색: 1° 이내 초록, 3° 이내 노랑, 그 이상 빨강 (웹과 같음)
private func devStyle(_ d: Double) -> (Color, String) {
    let a = abs(d)
    return a <= 1 ? (C.green, "✓") : a <= 3 ? (C.gold, "⚠") : (C.red, "✗")
}

struct ReferenceView: View {
    @Environment(AppModel.self) private var m

    var body: some View {
        let L = m.legacy, link = m.link
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SensorBar()
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(0..<8, id: \.self) { i in
                            let done = (L.refActive && (i < L.refStep || (i == L.refStep && L.refPhase == .captured)) && L.reference[i] != nil)
                                || (!L.refActive && L.reference[i] != nil && (i > 0 || L.hasReference))
                            let now = L.refActive && i == L.refStep && L.refPhase != .captured
                            Circle().fill(done ? C.green : now ? C.gold : C.line).frame(width: 12, height: 12)
                        }
                    }
                    if L.refActive {
                        let z = LegacyModel.zones[L.refStep]
                        Text("\(L.refStep + 1). \(z.name)").font(.title2.bold())
                        Text("\"\(z.desc)\"").font(.subheadline).foregroundStyle(C.gray)
                        Text(refStatus).font(.headline).foregroundStyle(L.refPhase == .captured ? C.green : .white)
                        if L.refPhase == .holding { ProgressView(timerInterval: Date()...Date().addingTimeInterval(LegacyModel.holdSec), countsDown: false) { EmptyView() }.tint(C.gold) }
                    } else {
                        Text(L.refPhase == .done ? "설정 완료" : "8구간 목표 각도").font(.title2.bold())
                        Text(L.refPhase == .done ? "✓ 레퍼런스 저장 완료" : "각 포지션에서 1초 정지하면 자동으로 캡처됩니다").font(.subheadline).foregroundStyle(L.refPhase == .done ? C.green : C.gray)
                    }
                    Text("현재 Z: " + (link.connected ? Fmt.deg(link.currentZ) : "--°")).font(.title3.monospacedDigit())
                    if L.refActive {
                        HStack {
                            Button("다시") { L.refRetry() }.buttonStyle(.bigGhost)
                            Button("건너뛰기") { L.refSkip() }.buttonStyle(.bigGhost)
                            Button("중지") { L.refStop() }.buttonStyle(BigButtonStyle(color: Color(hex: 0x8B2A2A)))
                        }
                    } else {
                        Button(L.hasReference ? "레퍼런스 다시 설정" : "레퍼런스 설정 시작") { L.refStart() }.buttonStyle(.big)
                        if !L.status.isEmpty { Text(L.status).font(.footnote).foregroundStyle(C.gold) }
                    }
                }
                .cardStyle()
                VStack(alignment: .leading, spacing: 8) {
                    Text("저장된 레퍼런스").font(.caption).foregroundStyle(C.gray)
                    ForEach(0..<8, id: \.self) { i in
                        let v = L.reference[i]
                        let show = i == 0 ? L.hasReference : v != nil
                        HStack {
                            Text("\(i + 1). \(LegacyModel.zones[i].name)")
                            Spacer()
                            Text(show ? Fmt.deg(v ?? 0) : "미설정").foregroundStyle(show ? .white : C.gray).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                    Button("레퍼런스 초기화", role: .destructive) { L.resetReference() }.buttonStyle(.bordered)
                }
                .cardStyle()
            }
            .padding(16)
        }
        .navigationTitle("레퍼런스 (예전)")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { L.refStop() }
    }

    private var refStatus: String {
        let L = m.legacy
        if !m.link.connected { return "연결이 끊어졌습니다 — 다시 연결하세요" }
        switch L.refPhase {
        case .waitMove: return "다음 위치로 이동하세요"
        case .waitStill: return "위치를 잡고 정지하세요"
        case .holding: return "정지 유지 중…"
        case .captured: return "✓ 저장됨  " + Fmt.deg(L.reference[L.refStep] ?? 0)
        default: return ""
        }
    }
}

struct Practice8View: View {
    @Environment(AppModel.self) private var m

    var body: some View {
        let L = m.legacy
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SensorBar()
                VStack(alignment: .leading, spacing: 8) {
                    Text("집중 구간").font(.caption).foregroundStyle(C.gray)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        Button("전체") { L.focus = Set(0..<8) }.buttonStyle(chip(L.focus.count == 8))
                        ForEach(0..<8, id: \.self) { i in
                            Button(LegacyModel.short[i]) {
                                if L.focus.contains(i) { if L.focus.count > 1 { L.focus.remove(i) } } else { L.focus.insert(i) }
                            }
                            .buttonStyle(chip(L.focus.contains(i) && L.focus.count < 8))
                        }
                    }
                }
                .cardStyle()
                if !L.hasReference {
                    Text("레퍼런스가 없어요. 설정 → 예전 기능 → 레퍼런스에서 먼저 8구간을 잡으세요. (편차 없이 실측만 보여요)")
                        .font(.footnote).foregroundStyle(C.gold)
                }
                if let s = L.swings.indices.contains(L.selected) ? L.swings[L.selected] : nil {
                    result(s)
                } else {
                    Text(L.status.isEmpty ? "스윙하세요… (대기 중)" : L.status).foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
                }
                if !L.swings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("연습 기록 (최근 20개)").font(.caption).foregroundStyle(C.gray)
                        ForEach(Array(L.swings.enumerated()), id: \.element.id) { k, s in
                            Button { L.selected = k } label: {
                                HStack {
                                    Text("#\(s.num)").foregroundStyle(C.gray)
                                    Text(L.avgDeviation(s.results).map { "평균 ±" + String(format: "%.1f", $0) + "°" } ?? "—")
                                    Spacer()
                                    Text(s.time, format: .dateTime.hour().minute().second()).foregroundStyle(C.gray)
                                }
                                .font(.subheadline)
                                .padding(.vertical, 6)
                                .background(k == L.selected ? C.raised : .clear)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .cardStyle()
                }
            }
            .padding(16)
        }
        .navigationTitle("연습 8구간 (예전)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { L.practiceOn = true }
        .onDisappear { L.practiceOn = false }
    }

    private func chip(_ on: Bool) -> BigButtonStyle { BigButtonStyle(color: on ? C.blue : C.deep, fg: on ? .white : C.gray) }

    private func result(_ s: LegacyModel.Swing) -> some View {
        let L = m.legacy
        return VStack(alignment: .leading, spacing: 6) {
            Text("스윙 #\(s.num) 결과").font(.headline)
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("구간").gridColumnAlignment(.leading); Text("목표"); Text("실측"); Text("편차")
                }
                .font(.caption).foregroundStyle(C.gray)
                ForEach(0..<8, id: \.self) { i in
                    let r = s.results[i]
                    let on = L.focus.contains(i)
                    GridRow {
                        Text(LegacyModel.zones[i].name).gridColumnAlignment(.leading)
                        Text(r.target.map(Fmt.deg) ?? "—")
                        Text(i == 0 ? "0.0°" : Fmt.deg(r.actual))
                        if let d = r.deviation {
                            let st = devStyle(d)
                            Text(Fmt.deg(d) + " " + st.1).foregroundStyle(st.0)
                        } else { Text("—") }
                    }
                    .font(.subheadline.monospacedDigit())
                    .opacity(on ? 1 : 0.35)
                }
            }
            if let a = L.avgDeviation(s.results) {
                Text("평균 편차: ±" + String(format: "%.1f", a) + "°").font(.headline).padding(.top, 4)
            }
        }
        .cardStyle()
    }
}
