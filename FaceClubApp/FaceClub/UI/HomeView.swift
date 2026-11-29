import SwiftUI

/// 작은 알약 버튼 (센서 줄·행 안)
struct PillButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(primary ? .black : .white)
            .background((primary ? Color.white : C.raised).opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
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
                    .foregroundStyle(link.connected ? .white : C.gray)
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
                .font(.footnote.weight(.semibold)).foregroundStyle(.white)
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
    @State private var openItem: String?
    /// 3D 시트: 목록과 고른 번호를 한 묶음으로 넘김 (따로 넘기면 시트가 빈 목록을 먼저 읽어 앱이 죽었음, 11/29 레오 아이폰)
    @State private var sheet: SwingSheet?

    enum Item { case exp(PExp, Int), free(String, [PSwing]) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Text("FaceClub").font(.largeTitle.weight(.bold))
                    Spacer()
                    Button { path.append(.view3d) } label: { Image(systemName: "cube").roundIcon() }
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
                    openItem = UserDefaults.standard.string(forKey: "debug.openId")
                        ?? m.store.data.exps.max { $0.start < $1.start }?.id   // 맨 위(가장 최근) 실험
                }
            }
            #endif
        }
        .sheet(item: $sheet) { item in SwingSheetView(item: item) { sheet = nil } }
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

    /// 실험 · 날짜 [전체 | 2주 | 1달] · 그래프 ("날짜"는 글자만, 레오 11/29)
    private var filterBar: some View {
        HStack(spacing: 8) {
            Text("실험").font(.title2.weight(.bold))
            Spacer(minLength: 4)
            Text("날짜").font(.footnote).foregroundStyle(C.gray)
            Toggles(items: [(0, "전체"), (14, "2주"), (30, "1달")], sel: $range)
            Button { withAnimation(.snappy) { graph.toggle() } } label: {
                Image(systemName: "chart.xyaxis.line").font(.footnote.weight(.semibold))
                    .foregroundStyle(graph ? .white : C.gray).frame(width: 32, height: 30)
                    .background(graph ? C.sel : C.card, in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    @ViewBuilder private var expList: some View {
        let store = m.store
        let cut = range > 0 ? PracticeStore.day(PracticeStore.nowMs() - Double(range - 1) * 86_400_000) : ""
        let list = store.data.exps.filter { cut.isEmpty || PracticeStore.day($0.lastStart) >= cut }
        let count = { (v: String) in list.filter { $0.verdict == v }.count }
        Toggles(items: [("all", "모두 \(list.count)"), ("ok", "좋았음 \(count("ok"))"), ("unk", "모르겠음 \(count("unk"))"), ("no", "아님 \(count("no"))")], sel: $verdict)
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
        let (match, items) = buildItems(list, cut: cut)
        if items.isEmpty {
            Text(store.data.swings.isEmpty && store.data.exps.isEmpty ? "첫 실험을 시작해 보세요.\n바꿔 볼 것 하나를 적고, 쳐 보면서 느껴요."
                 : "조건에 맞는 실험이 없어요")
                .multilineTextAlignment(.center).foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
        }
        let exps = items.filter { if case .exp = $0 { return true } else { return false } }
        let frees = items.filter { if case .free = $0 { return true } else { return false } }
        if HomeDebug.free == "f3" {
            mixedDayGroups(exps + frees, match: match)
        } else {
            if !exps.isEmpty { dayGroups(exps, match: match) }
            if !frees.isEmpty {
                SectionHeader("자유 연습").padding(.top, 8)
                if HomeDebug.free == "f2" { freeCards(frees) } else { group(frees, match: match) }
            }
        }
    }

    /// 한 그룹 상자 안에 구분선으로 나눈 행들 (Apple 건강·설정)
    private func group(_ items: [Item], match: Set<String>) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { k, item in
                if k > 0 { Divider().overlay(C.line).padding(.leading, 16) }
                switch item {
                case .exp(let e, let depth):
                    ExpNode(exp: e, depth: depth, open: openItem == e.id,
                            tap: { withAnimation(.snappy) { openItem = openItem == e.id ? nil : e.id } },
                            onDay: { path.append(.journal($0)) }, onSwing: openSheet)
                        .opacity(match.contains(e.id) ? 1 : 0.4)
                case .free(let day, let sw):
                    FreeNode(day: day, swings: sw, open: openItem == "free" + day,
                             tap: { withAnimation(.snappy) { openItem = openItem == "free" + day ? nil : "free" + day } },
                             onDay: { path.append(.journal($0)) }, onSwing: openSheet)
                }
            }
        }
        .background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }

    /// 실험을 마지막으로 한 날짜별 상자 하나씩: 첫 실험 옆에만 날짜 블록, 나머지는 왼쪽을 비움 (레오 11/29 G1)
    private func dayGroups(_ items: [Item], match: Set<String>) -> some View {
        var days: [(String, [PExp])] = []
        for case .exp(let e, _) in items {
            let d = PracticeStore.day(e.lastStart)
            if days.last?.0 == d { days[days.count - 1].1.append(e) } else { days.append((d, [e])) }
        }
        return VStack(spacing: 12) {
            ForEach(days, id: \.0) { day, exps in
                VStack(spacing: 0) {
                    ForEach(Array(exps.enumerated()), id: \.element.id) { k, e in
                        if k > 0 { Divider().overlay(C.line).padding(.leading, 16 + DateBlock.size + DateBlock.gap) }
                        ExpNode(exp: e, depth: 0, open: openItem == e.id, day: k == 0 ? day : nil,
                                tap: { withAnimation(.snappy) { openItem = openItem == e.id ? nil : e.id } },
                                onDay: { path.append(.journal($0)) }, onSwing: openSheet)
                            .opacity(match.contains(e.id) ? 1 : 0.4)
                    }
                }
                .background(C.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    /// F2: 자유 연습도 날짜 블록 카드로 (날짜마다 상자 하나)
    private func freeCards(_ items: [Item]) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                if case .free(let day, let sw) = item {
                    freeNode(day, sw, block: true).background(C.card, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private func freeNode(_ day: String, _ sw: [PSwing], block: Bool) -> FreeNode {
        FreeNode(day: day, swings: sw, open: openItem == "free" + day,
                 tap: { withAnimation(.snappy) { openItem = openItem == "free" + day ? nil : "free" + day } },
                 onDay: { path.append(.journal($0)) }, onSwing: openSheet, card: true, block: block)
    }

    /// F3: 날짜 상자 하나에 그날 한 실험들 + 자유 연습을 함께 (날짜 블록은 첫 줄에만)
    private func mixedDayGroups(_ items: [Item], match: Set<String>) -> some View {
        var exps: [String: [PExp]] = [:], frees: [String: [PSwing]] = [:]
        for it in items {
            switch it {
            case .exp(let e, _): exps[PracticeStore.day(e.lastStart), default: []].append(e)
            case .free(let d, let sw): frees[d] = sw
            }
        }
        let days = Set(exps.keys).union(frees.keys).sorted(by: >)
        return VStack(spacing: 12) {
            ForEach(days, id: \.self) { day in
                let es = exps[day] ?? []
                VStack(spacing: 0) {
                    ForEach(Array(es.enumerated()), id: \.element.id) { k, e in
                        if k > 0 { Divider().overlay(C.line).padding(.leading, 16 + DateBlock.size + DateBlock.gap) }
                        ExpNode(exp: e, depth: 0, open: openItem == e.id, day: k == 0 ? day : nil,
                                tap: { withAnimation(.snappy) { openItem = openItem == e.id ? nil : e.id } },
                                onDay: { path.append(.journal($0)) }, onSwing: openSheet)
                            .opacity(match.contains(e.id) ? 1 : 0.4)
                    }
                    if let sw = frees[day] {
                        if !es.isEmpty { Divider().overlay(C.line).padding(.leading, 16 + DateBlock.size + DateBlock.gap) }
                        freeNode(day, sw, block: es.isEmpty)
                    }
                }
                .background(C.card, in: RoundedRectangle(cornerRadius: 14))
            }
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
        let shown = list.filter { verdict == "all" || $0.verdict == verdict }.sorted { $0.lastStart > $1.lastStart }
        var items = shown.map { Item.exp($0, 0) }
        if verdict == "all" {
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
                Button("실험 마치기") { path.append(.confirm) }.buttonStyle(.bigGhost)
            } else if let e = m.store.data.exps.first(where: { $0.id == openItem }) {
                // 마친 실험을 펼치면 아래 버튼이 그 실험에 맞춰 바뀜 (레오 11/29 Q4). 접으면 원래대로
                Button { if m.store.resumeExp(e.id) { path.append(.hit) } } label: { Label("다시 연습하기", systemImage: "arrow.clockwise") }.buttonStyle(.big)
                Button("새 실험") { path.append(.newExp) }.buttonStyle(.bigGhost)
            } else {
                Button("새 실험") { path.append(.newExp) }.buttonStyle(.big)
                Button("자유 연습") { m.store.startFree(); path.append(.hit) }.buttonStyle(.bigGhost)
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
    var color: Color = .white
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
    var tint: Color = .white
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(tint).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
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
        font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 36, height: 36).background(C.card, in: Circle())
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
    let tap: () -> Void
    var onDay: (String) -> Void = { _ in }
    var onSwing: ([PSwing], Int) -> Void = { _, _ in }
    @State private var pick = 0   // 고른 회차 (0 = 최근)

    var body: some View {
        let n = m.store.swings(ofExp: exp.id)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: DateBlock.gap) {
                if let day { DateBlock(day: day) } else { Color.clear.frame(width: DateBlock.size, height: 1) }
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
                Text(exp.text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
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

    @ViewBuilder private func stats(_ n: [PSwing]) -> some View {
        let imps = n.imps, mean = imps.mean
        let acc = n.contains { $0.pred != nil } ? Fmt.pct(n.predAccuracy) : "—"
        let sq = imps.filter { abs($0) <= 2 }.count
        HStack(spacing: 0) {
            BigStat(label: "평균", value: mean.isFinite ? Fmt.deg(mean) : "—", color: mean.isFinite ? FaceClass(mean).color : .white)
            BigStat(label: "스퀘어", value: imps.isEmpty ? "—" : "\(sq)/\(imps.count)", color: C.green)
            BigStat(label: "예측 적중", value: acc)
        }
    }

    /// 회차별로 나눈 스윙 (1회차 = 실험 시작, 이후 다시 연습한 시각)
    private struct Part { let k: Int; let day: String; let list: [PSwing] }
    private func parts(_ n: [PSwing]) -> [Part] {
        let starts = [exp.start] + exp.rounds
        return starts.indices.map { i in
            let end = i + 1 < starts.count ? starts[i + 1] : .infinity
            return Part(k: i + 1, day: PracticeStore.day(starts[i]), list: n.filter { $0.t >= starts[i] && $0.t < end })
        }
    }

    // 메모 → 평균 / 스퀘어 / 예측 적중 (레오 11/29 S3, 메모를 맨 위로) → 그래프 → 스윙 목록(5줄 + 모두 보기, Q4)
    @ViewBuilder private func detail(_ n: [PSwing]) -> some View {
        let ps = parts(n)
        VStack(alignment: .leading, spacing: 12) {
            ExpMemoField(exp: exp)
            if ps.count < 2 {
                stats(n)
                SwingFlow(list: n, onSwing: onSwing)
                SwingRows(list: n, onSwing: onSwing, limit: 5)
                DayLink { onDay(PracticeStore.day(exp.lastStart)) }
            } else {
                roundsSummary(n, ps)   // 회차 요약 줄 (레오 11/29 H3)
            }
        }
    }

    /// 회차 요약 줄 (날짜 · 평균 · 스퀘어), 누른 회차만 그래프·목록 (기본은 최근 회차). 위 숫자 칸은 실험 전체
    @ViewBuilder private func roundsSummary(_ n: [PSwing], _ ps: [Part]) -> some View {
        stats(n)
        let sel = pick == 0 ? ps.count : pick
        VStack(spacing: 0) {
            ForEach(ps.reversed(), id: \.k) { p in
                let imps = p.list.imps, on = p.k == sel
                if p.k != ps.count { Divider().overlay(C.line) }
                Button { withAnimation(.snappy) { pick = p.k } } label: {
                    HStack(spacing: 8) {
                        Text("\(p.k)회차").font(.subheadline.weight(.semibold))
                        Text(Fmt.dayLabel(p.day)).font(.footnote).foregroundStyle(C.gray)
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
        if let p = ps.first(where: { $0.k == sel }) {
            SwingFlow(list: p.list, onSwing: onSwing)
            SwingRows(list: p.list, onSwing: onSwing, limit: 5)
            DayLink { onDay(p.day) }
        }
    }
}

/// 자유 연습 표시 시안 (f1 지금 / f2 날짜 블록 카드 / f3 날짜 상자에 섞기) — 비교용, 결정 후 지움
enum HomeDebug {
    static var free: String {
        #if DEBUG
        UserDefaults.standard.string(forKey: "debug.free") ?? "f1"
        #else
        "f1"
        #endif
    }
}

/// 자유 연습 하루 한 행
struct FreeNode: View {
    @Environment(AppModel.self) private var m
    let day: String
    let swings: [PSwing]
    let open: Bool
    let tap: () -> Void
    var onDay: (String) -> Void = { _ in }
    var onSwing: ([PSwing], Int) -> Void = { _, _ in }
    /// 실험 카드와 같은 모양 (날짜 블록 자리 + 머리말 · 제목 · 한 줄)
    var card = false
    var block = true

    var body: some View {
        if card { cardBody } else { oldBody }
    }

    private var cardBody: some View {
        let v = swings.filter { !m.store.masked($0) }.imps
        let sq = v.filter { abs($0) <= 2 }.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: DateBlock.gap) {
                if block { DateBlock(day: day) } else { Color.clear.frame(width: DateBlock.size, height: 1) }
                Button(action: tap) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("스윙 \(swings.count)").font(.caption).foregroundStyle(C.gray)
                            Text("자유 연습").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            if !v.isEmpty {
                                (Text("평균 ") + Text(Fmt.deg(v.mean)).foregroundColor(FaceClass(v.mean).color).fontWeight(.semibold)
                                 + Text(" · 스퀘어 \(sq)/\(v.count)"))
                                    .font(.footnote).foregroundStyle(C.text2)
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
                SwingFlow(list: swings, onSwing: onSwing)
                SwingRows(list: swings, onSwing: onSwing, limit: 5)
                DayLink { onDay(day) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private var oldBody: some View {
        let v = swings.filter { !m.store.masked($0) }.imps
        return VStack(alignment: .leading, spacing: 12) {
            Button(action: tap) {
                HStack(spacing: 14) {
                    Text(Fmt.dayLabel(day)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    if !v.isEmpty { Stat(label: "평균", value: Fmt.deg(v.mean), color: FaceClass(v.mean).color) }
                    Stat(label: "스윙", value: "\(swings.count)")
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(C.gray)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                SwingFlow(list: swings, onSwing: onSwing)
                SwingRows(list: swings, onSwing: onSwing)
                DayLink { onDay(day) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}

struct DayLink: View {
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            HStack(spacing: 4) { Text("그날 일지"); Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
                .font(.footnote.weight(.semibold)).foregroundStyle(C.link)
        }
        .buttonStyle(.plain)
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
    let exp: PExp
    @State private var text: String
    @FocusState private var focused: Bool

    init(exp: PExp) { self.exp = exp; _text = State(initialValue: exp.memo) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            TextField("메모 추가", text: $text, axis: .vertical)
                .font(.subheadline).foregroundStyle(C.text2)
                .lineLimit(1...8)
                .focused($focused)
            if focused {
                Button("완료") { focused = false }.font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            } else {
                Image(systemName: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(C.gray).padding(.top, 2)
            }
        }
        .padding(12)
        .background(C.raised.opacity(focused ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: text) { _, v in m.store.setExpMemo(exp.id, v) }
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
                if !s.memo.isEmpty {
                    Text(s.memo).font(.caption).foregroundStyle(C.text2).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 70)
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
