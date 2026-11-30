import SwiftUI

/// 작은 알약 버튼 (센서 줄·행 안)
struct PillButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(primary ? C.onText : C.text)
            .background((primary ? C.text : C.raised).opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
    }
}

/// 센서 줄 (AirPods·WHOOP 기기 화면처럼): 아이콘 · 이름 · 상태 점 + 한 단어 · 배터리, 오른쪽에 [영점] [연결]
/// 레오: 첫 화면 첫 줄(연결·영점·상태)은 유지 → 같은 내용, 모양만 기기 줄로
struct SensorBar: View {
    @Environment(AppModel.self) private var m

    var body: some View {
        let link = m.link
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(link.connected ? C.text : C.gray)
                    .frame(width: 40, height: 40)
                    .background(C.raised, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.simOn ? "데모 센서" : "FaceClub 센서").font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        Circle().fill(link.connected ? C.green : C.gray).frame(width: 7, height: 7)
                        Text(statusText)
                        if let b = link.battery, link.connected {
                            Image(systemName: batteryIcon(b)).foregroundStyle(b < 3.3 ? C.red : b < 3.5 ? C.gold : C.gray)
                            Text(String(format: "%.2fV", b)).monospacedDigit()
                        }
                    }
                    .font(.caption).foregroundStyle(C.gray)
                }
                Spacer(minLength: 4)
                Button("영점") { link.zero() }.buttonStyle(PillButtonStyle()).disabled(!link.connected).opacity(link.connected ? 1 : 0.4)
                Button(link.connected ? "해제" : (link.conn == .off ? "연결" : "취소")) { m.connectTapped() }
                    .buttonStyle(PillButtonStyle(primary: !link.connected))
            }
            .padding(14)
            if !link.message.isEmpty {
                Divider().overlay(C.line).padding(.leading, 66)
                Text(link.message).font(.footnote).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10).padding(.leading, 52)
            }
            if m.simOn {
                Divider().overlay(C.line).padding(.leading, 66)
                HStack(spacing: 16) {
                    Text("데모 모드").font(.footnote.weight(.semibold)).foregroundStyle(C.gold)
                    Spacer()
                    Button(m.simWave ? "멈춤" : "흔들기") { m.toggleWave() }.disabled(!link.connected)
                    Button("스윙") { m.sim?.swing(); m.simWave = false }.disabled(!link.connected)
                    Button("종료") { m.setSim(false) }.foregroundStyle(C.gray)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(C.text)
                .padding(.horizontal, 14).padding(.vertical, 10).padding(.leading, 52)
            }
        }
        .background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func batteryIcon(_ v: Float) -> String {
        v > 3.95 ? "battery.100percent" : v > 3.8 ? "battery.75percent" : v > 3.65 ? "battery.50percent" : v > 3.45 ? "battery.25percent" : "battery.0percent"
    }

    private var statusText: String {
        switch m.link.conn {
        case .off: "연결 안 됨"
        case .scanning: "찾는 중"
        case .connecting: "연결 중"
        case .connected: "연결됨"
        }
    }
}

/// 홈 = 히스토리 (레오 11/29): 연결 줄 → 토글 필터 → 날짜별 카드, 아래 [새 실험 | 그냥 치기]
/// 홈 = 실험 목록 (레오 11/29): 연결 줄 → "실험 · 날짜 [전체|2주|1달]" → 판단 필터 → 실험 가지(+ 자유 연습), 아래 [새 실험 | 그냥 치기]
/// 실험을 누르면 메모 밑에 그 실험의 임팩트 흐름이 펼쳐지고, 점을 누르면 3D
struct HomeView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @AppStorage("home.range") private var range = 0
    @AppStorage("home.graph") private var graph = false
    @AppStorage("home.verdict") private var verdict = "all"
    /// 보기: 전체 / 연습 / 자유 연습 (레오 11/30)
    @AppStorage("home.kind") private var kind = "all"
    /// 토글 줄 정리 시안 (f1 보기 한 줄 + 연습일 때만 판단 / f2 칩 한 줄 / f3 필터 메뉴) — 비교용, 결정 후 지움
    private var filterKind: String {
        #if DEBUG
        UserDefaults.standard.string(forKey: "debug.filters") ?? "f1"
        #else
        "f1"
        #endif
    }
    /// 펼친 카드들 (펼친 순서). 다른 카드를 펼쳐도 앞 카드는 그대로라 화면이 튀지 않음 (레오 11/30)
    @State private var opened: [String] = []
    /// 3D 시트: 목록과 고른 번호를 한 묶음으로 넘김 (따로 넘기면 시트가 빈 목록을 먼저 읽어 앱이 죽었음, 11/29 레오 아이폰)
    @State private var sheet: SwingSheet?

    enum Item { case exp(PExp, Int), free(String, [PSwing]) }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Text("FaceClub").font(.largeTitle.weight(.bold))
                    Spacer()
                    Button { path.append(.settings) } label: { Image(systemName: "gearshape").roundIcon() }
                }
                .padding(.top, 4)
                VStack(spacing: 10) {
                    SensorBar()
                    calNote
                }
                VStack(alignment: .leading, spacing: 12) {
                    filterBar
                    expList
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 90)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) { dock }
        .onAppear {
            #if DEBUG
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if UserDefaults.standard.bool(forKey: "debug.open") {
                    UserDefaults.standard.removeObject(forKey: "debug.open")
                    if let id = UserDefaults.standard.string(forKey: "debug.openId")
                        ?? m.store.data.exps.max(by: { $0.start < $1.start })?.id { opened = [id] }   // 맨 위(가장 최근) 실험
                }
            }
            #endif
        }
        .sheet(item: $sheet) { item in SwingSheetView(item: item) { sheet = nil } }
        .onChange(of: m.homeFocus, initial: true) { _, f in
            // 일지에서 누른 카드를 펼치고 그 자리로 (11/30 J3)
            guard let f else { return }
            m.homeFocus = nil
            verdict = "all"
            withAnimation(.snappy) { opened.removeAll { $0 == f }; opened.append(f) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { proxy.scrollTo(f, anchor: .top) } }
        }
        }
    }

    @ViewBuilder private var calNote: some View {
        let link = m.link
        if !link.connected && link.conn == .off && !m.simOn {
            NoteRow(icon: "play.circle", title: "센서 없이 둘러보기", sub: "데모 기록으로 모든 화면 보기") { m.startTour() }
        } else if link.connected && !link.hasHead {
            NoteRow(icon: "exclamationmark.circle", title: "예전 펌웨어", sub: "연습 기록은 FaceBLE02가 필요해요", tint: C.gold) { path.append(.calibration) }
        } else if link.connected && !link.headReady {
            NoteRow(icon: "scope", title: "보정이 필요해요", sub: "세 동작, 약 15초", tint: C.gold) { path.append(.calibration) }
        }
    }

    /// 연습 기록 · [전체 | 2주 | 1달] · 그래프 ("날짜" 글자는 뺌: 기간인 게 보여서, 레오 11/29)
    private var filterBar: some View {
        HStack(spacing: 8) {
            Text("연습 기록").font(.title2.weight(.bold))   // 실험 + 자유 연습을 함께 담아서 (레오 11/29)
            Spacer(minLength: 4)
            if filterKind == "f3" { filterMenu } else {
                Toggles(items: [(0, "모든 날"), (14, "2주"), (30, "1달")], sel: $range)
            }
            Button { withAnimation(.snappy) { graph.toggle() } } label: {
                Image(systemName: "chart.xyaxis.line").font(.footnote.weight(.semibold))
                    .foregroundStyle(graph ? C.text : C.gray).frame(width: 32, height: 30)
                    .background(graph ? C.sel : C.track, in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    @ViewBuilder private var expList: some View {
        let store = m.store
        let cut = range > 0 ? PracticeStore.day(PracticeStore.nowMs() - Double(range - 1) * 86_400_000) : ""
        let list = store.data.exps.filter { cut.isEmpty || PracticeStore.day($0.lastStart) >= cut }
        let count = { (v: String) in list.filter { $0.verdict == v }.count }
        switch filterKind {
        case "f2":   // 칩 한 줄: 판단을 고르면 연습만
            let sel = Binding<String>(get: { kind == "exp" && verdict != "all" ? verdict : kind },
                                      set: { v in if ["ok", "unk", "no"].contains(v) { kind = "exp"; verdict = v } else { kind = v; verdict = "all" } })
            ScrollView(.horizontal, showsIndicators: false) {
                Toggles(items: [("all", "전체"), ("exp", "연습"), ("free", "자유 연습"), ("ok", "좋았음 \(count("ok"))"), ("unk", "모르겠음 \(count("unk"))"), ("no", "아님 \(count("no"))")], sel: sel)
            }
        case "f3":
            if kind != "all" || verdict != "all" || range != 0 {   // 고른 필터만 한 줄로
                Text(filterSummary).font(.footnote).foregroundStyle(C.gray)
            }
        default:   // f1: 보기 한 줄, 판단은 "연습"을 골랐을 때만
            Toggles(items: [("all", "전체"), ("exp", "연습"), ("free", "자유 연습")], sel: $kind)
            if kind == "exp" {
                Toggles(items: [("all", "모두"), ("ok", "좋았음 \(count("ok"))"), ("unk", "모르겠음 \(count("unk"))"), ("no", "아님 \(count("no"))")], sel: $verdict)
            }
        }
        if graph {
            let stats = store.dayStats(range: range)
            if !stats.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        Text("하루 평균").font(.footnote.weight(.semibold))
                        Label("흩어짐", systemImage: "square.fill").foregroundStyle(C.gray)
                        Label("적중률", systemImage: "line.diagonal").foregroundStyle(C.gold)
                    }
                    .font(.caption).labelStyle(.titleAndIcon)
                    GrowthChart(stats: stats)
                }
                .cardStyle()
            }
        }
        let (match, all) = buildItems(list, cut: cut)
        let items = kind == "all" ? all : all.filter {
            if case .free = $0 { return kind == "free" } else { return kind == "exp" }
        }
        if items.isEmpty {
            Text(store.data.swings.isEmpty && store.data.exps.isEmpty ? "첫 연습을 시작해 보세요.\n바꿔 볼 것 하나를 적고, 쳐 보면서 느껴요."
                 : "조건에 맞는 연습이 없어요")
                .multilineTextAlignment(.center).foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
        }
        dayGroups(items, match: match)   // 날짜 상자 하나 = 그날 한 실험들 + 자유 연습 (레오 11/29 F3)
    }

    private func freeNode(_ day: String, _ sw: [PSwing], block: Bool) -> FreeNode {
        FreeNode(day: day, swings: sw, open: opened.contains("free" + day),
                 tap: { toggle("free" + day) },
                 onSwing: openSheet, block: block, gutter: false)
    }

    /// 날짜마다: 날짜 머리 → 그날 연습 카드들 → 자유 연습 카드 (카드마다 따로, 레오 11/30). 연습은 마지막으로 한 날 기준
    private func dayGroups(_ items: [Item], match: Set<String>) -> some View {
        var exps: [String: [PExp]] = [:], frees: [String: [PSwing]] = [:]
        for it in items {
            switch it {
            case .exp(let e, _): exps[PracticeStore.day(e.lastStart), default: []].append(e)
            case .free(let d, let sw): frees[d] = sw
            }
        }
        let days = Set(exps.keys).union(frees.keys).sorted(by: >)
        return VStack(alignment: .leading, spacing: 22) {
            ForEach(days, id: \.self) { day in
                VStack(alignment: .leading, spacing: 8) {
                    DayHeader(day: day)
                    ForEach(exps[day] ?? []) { e in
                        ExpNode(exp: e, depth: 0, open: opened.contains(e.id), gutter: false,
                                tap: { toggle(e.id) },
                                onSwing: openSheet)
                            .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                            .opacity(match.contains(e.id) ? 1 : 0.4)
                            .id(e.id)
                    }
                    if let sw = frees[day] {
                        freeNode(day, sw, block: false)
                            .background(C.card.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(C.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            .id("free" + day)
                    }
                }
            }
        }
    }

    /// f3: 오른쪽 위 필터 메뉴 (보기 · 판단 · 기간)
    private var filterMenu: some View {
        Menu {
            Picker("보기", selection: $kind) { Text("전체").tag("all"); Text("연습").tag("exp"); Text("자유 연습").tag("free") }
            if kind == "exp" {
                Picker("판단", selection: $verdict) { Text("모두").tag("all"); Text("좋았음").tag("ok"); Text("모르겠음").tag("unk"); Text("아님").tag("no") }
            }
            Picker("기간", selection: $range) { Text("모든 날").tag(0); Text("2주").tag(14); Text("1달").tag(30) }
        } label: {
            Label("필터", systemImage: "line.3.horizontal.decrease").font(.footnote.weight(.semibold)).foregroundStyle(C.text)
                .padding(.horizontal, 10).frame(height: 30).background(C.track, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private var filterSummary: String {
        var p: [String] = []
        if kind == "exp" { p.append("연습") } else if kind == "free" { p.append("자유 연습") }
        if kind == "exp", let v = Verdict(rawValue: verdict) { p.append(v.name) }
        if range > 0 { p.append(range == 14 ? "2주" : "1달") }
        return p.joined(separator: " · ")
    }

    private func toggle(_ id: String) {
        withAnimation(.snappy) {
            if let i = opened.firstIndex(of: id) { opened.remove(at: i) } else { opened.append(id) }
        }
    }

    private func openSheet(_ list: [PSwing], _ i: Int) {
        guard !list.isEmpty else { return }
        sheet = SwingSheet(list: list, index: max(0, min(i, list.count - 1)))
    }

    /// 실험 가지(판단 필터: 맞는 실험 + 이어 쓴 윗 실험은 흐리게) + 자유 연습(날짜별, 필터가 '전체'일 때만). 최근 것이 위
    /// 실험은 한 단계로만 (레오 11/29: 위아래 실험으로 나누지 않음). 판단 필터에 맞는 실험만, 최근이 위
    /// + 자유 연습(날짜별, 필터가 '모두'일 때만)
    private func buildItems(_ list: [PExp], cut: String) -> (Set<String>, [Item]) {
        let v = kind == "exp" ? verdict : "all"   // 판단은 "연습" 보기에서만 (11/30)
        let shown = list.filter { v == "all" || $0.verdict == v }.sorted { $0.lastStart > $1.lastStart }
        var items = shown.map { Item.exp($0, 0) }
        if v == "all" {
            var byDay: [String: [PSwing]] = [:]
            for s in m.store.data.swings where s.exp == nil { byDay[PracticeStore.day(s.t), default: []].append(s) }
            items += byDay.keys.filter { cut.isEmpty || $0 >= cut }.sorted(by: >).map { Item.free($0, byDay[$0]!) }
        }
        return (Set(shown.map(\.id)), items)
    }

    private var dock: some View {
        HStack(spacing: 8) {
            if m.store.activeExp != nil {
                Button("이어서 치기") { m.store.resetHit(); path.append(.hit) }.buttonStyle(.big)
                Button("연습 마치기") { path.append(.confirm) }.buttonStyle(.bigGhost)
            } else if let last = opened.last, let e = m.store.data.exps.first(where: { $0.id == last }) {   // 마지막으로 펼친 게 실험일 때
                // 마친 실험을 펼치면 아래 버튼이 그 실험에 맞춰 바뀜 (레오 11/29 Q4). 접으면 원래대로
                Button { if m.store.resumeExp(e.id) { path.append(.hit) } } label: { Label("다시 연습하기", systemImage: "arrow.clockwise") }.buttonStyle(.big)
                Button("새 연습") { path.append(.newExp) }.buttonStyle(.bigGhost)
            } else {
                // 새 연습 하나로 (자유 연습은 새 연습 화면에서 고름, 레오 11/30)
                Button("새 연습") { path.append(.newExp) }.buttonStyle(.big)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
        .background(LinearGradient(colors: [C.bg.opacity(0), C.bg, C.bg], startPoint: .top, endPoint: .bottom))
    }
}

/// 숫자 한 쌍 (라벨 작게 회색 + 값 둥근 고정폭)
struct Stat: View {
    let label: String
    let value: String
    var color: Color = C.text
    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(C.gray)
            Text(value).font(.num(14, .semibold)).foregroundStyle(color)
        }
        .fixedSize()
    }
}

/// 안내 한 줄 (아이콘 · 제목 · 부제 · ›)
struct NoteRow: View {
    let icon: String
    let title: String
    let sub: String
    var tint: Color = C.text
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(tint).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(C.text)
                    Text(sub).font(.caption).foregroundStyle(C.gray)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(C.gray)
            }
            .padding(14).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

extension Image {
    /// 제목 옆 둥근 아이콘 버튼
    func roundIcon() -> some View {
        font(.system(size: 16, weight: .semibold)).foregroundStyle(C.text).frame(width: 36, height: 36).background(C.card, in: Circle())
    }
}

/// 실험 한 행. 누르면 메모 + 그 실험의 임팩트 흐름(점을 누르면 3D) + 그날 일지
/// 실험 한 장: 머리말(판단 · 스윙 · 회차) → 제목(최대 2줄) → 메모 한 줄, 오른쪽 ▾ (레오 11/29 G1 + L4 + T2)
struct ExpNode: View {
    @Environment(AppModel.self) private var m
    let exp: PExp
    let depth: Int
    let open: Bool
    /// 그날 첫 실험이면 날짜 블록, 아니면 빈 자리
    var day: String? = nil
    /// false면 날짜 블록 자리 없이 카드 전체 폭 (카드마다 따로일 때)
    var gutter = true
    let tap: () -> Void
    var onSwing: ([PSwing], Int) -> Void = { _, _ in }
    @State private var pick = 0   // 고른 회차 (0 = 최근)

    var body: some View {
        let n = m.store.swings(ofExp: exp.id)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: DateBlock.gap) {
                if let day { DateBlock(day: day) } else if gutter { Color.clear.frame(width: DateBlock.size, height: 1) }
                Button(action: tap) { header(n) }.buttonStyle(.plain)
            }
            if open { detail(n) }   // 펼친 내용은 상자 전체 폭 (레오 11/29 X1)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private func header(_ n: [PSwing]) -> some View {
        let (vt, vc) = exp.verdictLook
        let meta = ["스윙 \(n.count)"] + (exp.roundCount > 1 ? ["\(exp.roundCount)회"] : [])
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                (Text(vt).foregroundColor(vc).fontWeight(.semibold) + Text(" · " + meta.joined(separator: " · ")))
                    .font(.caption).foregroundStyle(C.gray)
                Text(exp.text).font(.subheadline.weight(.semibold)).foregroundStyle(C.text)
                    .multilineTextAlignment(.leading).lineLimit(2)
                if !open && !exp.memo.isEmpty {   // 펼치면 아래 메모 칸에서 전부 보이고 고침
                    Text(exp.memo).font(.footnote).foregroundStyle(C.text2).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(C.gray)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func stats(_ n: [PSwing]) -> some View { StatRow(list: n) }
}

/// 펼친 카드 섹션 구분: 섹션마다 옅은 바탕 블록 + 넓은 간격 (레오 11/30 B). 메모 칸은 원래 바탕 그대로
private struct DetailSection: ViewModifier {
    let first: Bool
    let plain: Bool
    func body(content: Content) -> some View {
        Group {
            if plain { content }
            else { content.padding(12).background(C.raised.opacity(0.4), in: RoundedRectangle(cornerRadius: 12)) }
        }
        .padding(.top, first ? 0 : 14)
    }
}

extension View {
    func detailSection(first: Bool = false, plain: Bool = false) -> some View { modifier(DetailSection(first: first, plain: plain)) }
}

/// 평균 / 스퀘어(±2° 안) / 예측 적중 — 실험·자유 연습 공통
struct StatRow: View {
    let list: [PSwing]
    var body: some View {
        let n = list
        let imps = n.imps, mean = imps.mean
        let acc = n.contains { $0.pred != nil } ? Fmt.pct(n.predAccuracy) : "—"
        let sq = imps.filter { abs($0) <= 2 }.count
        HStack(spacing: 0) {
            BigStat(label: "평균", value: mean.isFinite ? Fmt.deg(mean) : "—", color: mean.isFinite ? FaceClass(mean).color : C.text)
            BigStat(label: "스퀘어", value: imps.isEmpty ? "—" : "\(sq)/\(imps.count)", color: C.green)
            BigStat(label: "예측 적중", value: acc)
        }
    }
}

extension ExpNode {

    /// 회차별로 나눈 스윙 (1회차 = 실험 시작, 이후 다시 연습한 시각)
    private struct Part { let k: Int; let day: String; let start: Double; let list: [PSwing] }
    private func parts(_ n: [PSwing]) -> [Part] {
        let starts = [exp.start] + exp.rounds
        return starts.indices.map { i in
            let end = i + 1 < starts.count ? starts[i + 1] : .infinity
            return Part(k: i + 1, day: PracticeStore.day(starts[i]), start: starts[i], list: n.filter { $0.t >= starts[i] && $0.t < end })
        }
    }

    // 메모 → 평균 / 스퀘어 / 예측 적중 (레오 11/29 S3, 메모를 맨 위로) → 그래프 → 스윙 목록(5줄 + 모두 보기, Q4)
    @ViewBuilder private func detail(_ n: [PSwing]) -> some View {
        let ps = parts(n)
        VStack(alignment: .leading, spacing: 0) {
            ExpMemoField(exp: exp).detailSection(first: true, plain: true)
            if ps.count < 2 {
                stats(n).detailSection()
                SwingFlow(list: n, onSwing: onSwing).detailSection()
                SwingRows(list: n, onSwing: onSwing, limit: 5).detailSection()
            } else {
                roundsSummary(n, ps)   // 회차 요약 줄 (레오 11/29 H3)
            }
        }
    }

    /// 회차 요약 줄 (날짜 · 평균 · 스퀘어), 누른 회차만 그래프·목록 (기본은 최근 회차). 위 숫자 칸은 실험 전체
    @ViewBuilder private func roundsSummary(_ n: [PSwing], _ ps: [Part]) -> some View {
        stats(n).detailSection()
        let sel = pick == 0 ? ps.count : pick
        VStack(spacing: 0) {
            ForEach(ps.reversed(), id: \.k) { p in
                let imps = p.list.imps, on = p.k == sel
                if p.k != ps.count { Divider().overlay(C.line) }
                Button { withAnimation(.snappy) { pick = p.k } } label: {
                    HStack(spacing: 8) {
                        Text("\(p.k)회차").font(.subheadline.weight(.semibold))
                        // 같은 날 회차가 둘 이상이면 시작 시각도 (11/30)
                        Text(Fmt.dayLabel(p.day) + (ps.filter { $0.day == p.day }.count > 1 ? " " + Fmt.hm(p.start) : ""))
                            .font(.footnote).foregroundStyle(C.gray)
                        Spacer()
                        if !imps.isEmpty {
                            Text(Fmt.deg(imps.mean)).font(.num(15, .semibold)).foregroundStyle(FaceClass(imps.mean).color)
                            Text("\(imps.filter { abs($0) <= 2 }.count)/\(imps.count)").font(.footnote.monospacedDigit()).foregroundStyle(C.gray)
                        }
                        Image(systemName: on ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(C.gray)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 11)
                    .background(on ? C.raised : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(C.bg.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .detailSection()
        if let p = ps.first(where: { $0.k == sel }) {
            SwingFlow(list: p.list, onSwing: onSwing).detailSection()
            SwingRows(list: p.list, onSwing: onSwing, limit: 5).detailSection()
        }
    }
}

/// 날짜 머리: "30  11월 · 월요일" (카드 위, 레오 11/30)
struct DayHeader: View {
    let day: String
    var body: some View {
        let d = Fmt.date(day)
        let c = Calendar.current.dateComponents([.month, .day, .weekday], from: d)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(c.day ?? 0)").font(.num(24, .bold)).foregroundStyle(C.text)
            Text("\(c.month ?? 0)월 · " + ["일", "월", "화", "수", "목", "금", "토"][(c.weekday ?? 1) - 1] + "요일").font(.footnote.weight(.medium)).foregroundStyle(C.gray)
        }
        .padding(.leading, 4)
    }
}

/// 자유 연습 하루 한 행
struct FreeNode: View {
    @Environment(AppModel.self) private var m
    let day: String
    let swings: [PSwing]
    let open: Bool
    let tap: () -> Void
    var onSwing: ([PSwing], Int) -> Void = { _, _ in }
    /// 그날 첫 줄이면 날짜 블록, 아니면 빈 자리 (실험 카드와 같은 모양)
    var block = true
    var gutter = true

    // 실험 카드와 같은 형태: 머리말 → 제목 → 메모 / 펼치면 메모 칸 → 숫자 → 그래프 → 스윙 목록 (레오 11/30)
    var body: some View {
        let memo = m.store.data.days[day]?.memo ?? ""
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: DateBlock.gap) {
                if block { DateBlock(day: day) } else if gutter { Color.clear.frame(width: DateBlock.size, height: 1) }
                Button(action: tap) {
                    HStack(spacing: 10) {
                        Image(systemName: "figure.golf").font(.subheadline).foregroundStyle(C.gray)
                            .frame(width: 32, height: 32).background(C.raised, in: Circle())   // 연습 카드와 구분 (11/30)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("스윙 \(swings.count)").font(.caption).foregroundStyle(C.gray)
                            Text("자유 연습").font(.subheadline.weight(.semibold)).foregroundStyle(C.text)
                            if !open && !memo.isEmpty {
                                Text(memo).font(.footnote).foregroundStyle(C.text2).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 6)
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(C.gray)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ExpMemoField(freeDay: day, initial: memo).detailSection(first: true, plain: true)
                    StatRow(list: swings).detailSection()
                    SwingFlow(list: swings, onSwing: onSwing).detailSection()
                    SwingRows(list: swings, onSwing: onSwing, limit: 5).detailSection()
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}

/// 임팩트 흐름 (순서대로 점). 점을 누르면 그 스윙 3D
struct SwingFlow: View {
    @Environment(AppModel.self) private var m
    let list: [PSwing]
    let onSwing: ([PSwing], Int) -> Void

    var body: some View {
        if list.isEmpty {
            Text("아직 스윙이 없어요").font(.caption).foregroundStyle(C.gray)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                (Text("스윙별 페이스 각도").fontWeight(.semibold) + Text(" (임팩트)")).font(.caption).foregroundStyle(C.gray)
                    .accessibilityIdentifier("swingFlowTitle")
                DotsChart(vals: list.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, masked: m.store.masked($0.element), star: $0.element.star) },
                          height: 140, onSelect: { onSwing(list, $0) }, headroom: 24)
                    .overlay(alignment: .topTrailing) {   // 레오 11/29: 그래프 안 오른쪽 위
                        Label("눌러서 3D", systemImage: "hand.tap").font(.caption2).foregroundStyle(C.gray)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(C.bg.opacity(0.55), in: Capsule())
                            .padding(6)
                            .allowsHitTesting(false)
                    }
            }
        }
    }
}

/// 3D 시트에 넘기는 묶음
struct SwingSheet: Identifiable {
    let id = UUID()
    let list: [PSwing]
    let index: Int
}

struct SwingSheetView: View {
    let item: SwingSheet
    let close: () -> Void
    @State private var index: Int

    init(item: SwingSheet, close: @escaping () -> Void) {
        self.item = item; self.close = close
        _index = State(initialValue: item.index)
    }

    var body: some View {
        NavigationStack {
            ScrollView { SwingViewer(list: item.list, index: $index, height: 400).padding(16) }
                .screenBackground()
                .navigationTitle("스윙 3D")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기", action: close) } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// 실험 메모: 그 자리에서 바로 고침 (누르면 입력, 고치는 대로 저장)
struct ExpMemoField: View {
    @Environment(AppModel.self) private var m
    private let save: (PracticeStore, String) -> Void
    @State private var text: String
    @FocusState private var focused: Bool

    init(exp: PExp) { let id = exp.id; save = { $0.setExpMemo(id, $1) }; _text = State(initialValue: exp.memo) }
    /// 그날 자유 연습 메모
    init(freeDay day: String, initial: String) { save = { $0.setFreeMemo(day: day, $1) }; _text = State(initialValue: initial) }
    /// 스윙 하나 메모 (스윙 3D 화면)
    init(swingId id: String, initial: String) { save = { $0.setSwingMemo(id, $1) }; _text = State(initialValue: initial); placeholder = "이 스윙 메모"; axId = "swingMemo" }
    private var placeholder = "메모 추가"
    private var axId = "memo"

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            TextField(placeholder, text: $text, axis: .vertical)
                .accessibilityIdentifier(axId)
                .font(.subheadline).foregroundStyle(C.text2)
                .lineLimit(1...8)
                .focused($focused)
            if focused {
                Button("완료") { focused = false }.font(.subheadline.weight(.semibold)).foregroundStyle(C.text)
            } else {
                Image(systemName: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(C.gray).padding(.top, 2)
            }
        }
        .padding(12)
        .background(C.raised.opacity(focused ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: text) { _, v in save(m.store, v) }
    }
}

/// 범위 막대: −6°~+6°, 가운데 ±2° 초록 구간, 점 = 이 스윙 (TrackMan·Blast처럼 좋은 구간을 보여줌)
struct ImpactGauge: View {
    let v: Double
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let x = { (d: Double) in CGFloat((max(-6, min(6, d)) + 6) / 12) * w }
            ZStack(alignment: .leading) {
                Capsule().fill(C.raised).frame(height: 4)
                Rectangle().fill(C.green.opacity(0.35)).frame(width: x(2) - x(-2), height: 4).offset(x: x(-2))
                Rectangle().fill(C.gray.opacity(0.6)).frame(width: 1, height: h).offset(x: x(0))
                Circle().fill(FaceClass(v).color).frame(width: 9, height: 9).offset(x: x(v) - 4.5)
            }
            .frame(height: h)
        }
    }
}

/// 스윙 한 줄씩: 번호 · 시각 · 예측 ✓✗ · ★ · 범위 막대 · 임팩트 · ›  (누르면 3D). 메모가 있으면 아래 회색 한 줄
struct SwingRows: View {
    @Environment(AppModel.self) private var m
    let list: [PSwing]
    let onSwing: ([PSwing], Int) -> Void
    /// 처음엔 이만큼만 (nil = 전부). 나머지는 "모두 보기"
    var limit: Int? = nil
    @State private var all = false

    var body: some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                // 스윙 수는 머리말에, "눌러서 3D"는 그래프 안에 있어 빼고 제목만 (레오 11/29: 중복 빼기)
                Text("스윙 목록").font(.caption.weight(.semibold)).foregroundStyle(C.gray)
                    .padding(.bottom, 4)
                let shown = all || limit == nil ? list.count : min(list.count, limit!)
                ForEach(Array(list.prefix(shown).enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider().overlay(C.line) }
                    row(i, s)
                }
                if shown < list.count || (all && limit != nil && list.count > limit!) {
                    Divider().overlay(C.line)
                    Button { withAnimation(.snappy) { all.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text(all ? "접기" : "모두 보기 (\(list.count))")
                            Image(systemName: all ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold))
                        }
                        .font(.footnote.weight(.semibold)).foregroundStyle(C.link)
                        .frame(maxWidth: .infinity).padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ i: Int, _ s: PSwing) -> some View {
        let masked = m.store.masked(s)
        let k = FaceClass(s.imp)
        let pred = s.pred.flatMap(FaceClass.init(rawValue:))
        return Button { onSwing(list, i) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.num(13, .medium)).foregroundStyle(C.gray).frame(width: 22, alignment: .leading)
                    Text(Fmt.hm(s.t)).font(.caption).monospacedDigit().foregroundStyle(C.gray).frame(width: 38, alignment: .leading)
                    Group {
                        if masked || pred == nil { Color.clear }
                        else if pred == k { Image(systemName: "checkmark").foregroundStyle(C.green) }
                        else { Image(systemName: "xmark").foregroundStyle(C.gray) }
                    }
                    .font(.caption.weight(.bold)).frame(width: 14)
                    if s.star { Image(systemName: "star.fill").font(.caption2).foregroundStyle(C.gold) }
                    Spacer(minLength: 6)
                    if masked {
                        Image(systemName: "eye.slash").font(.footnote).foregroundStyle(C.gray)
                    } else {
                        ImpactGauge(v: s.imp).frame(width: 64, height: 12)
                        Text(Fmt.deg(s.imp)).font(.num(15, .semibold)).foregroundStyle(k.color).frame(width: 56, alignment: .trailing)
                    }
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(C.gray)
                }
                if !s.memo.isEmpty {   // 스윙 메모: 말풍선 아이콘으로 메모인 걸 표시 (11/30)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: "text.bubble").font(.caption2).foregroundStyle(C.gray)
                        Text(s.memo).font(.caption).foregroundStyle(C.text2).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 32)
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
