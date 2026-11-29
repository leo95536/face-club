import SwiftUI

/// 맨 위 연결 줄 [연결] [영점] ● 상태 (레오: 첫 화면 첫 줄은 그대로)
struct SensorBar: View {
    @Environment(AppModel.self) private var m

    var body: some View {
        let link = m.link
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button(link.connected ? "연결 해제" : (link.conn == .off ? "연결" : "취소")) { m.connectTapped() }
                    .buttonStyle(BigButtonStyle())
                Button("영점") { link.zero() }
                    .buttonStyle(BigButtonStyle(color: Color(hex: 0x555555)))
                    .frame(width: 84)
                    .disabled(!link.connected)
                HStack(spacing: 6) {
                    Circle().fill(link.connected ? Color(hex: 0x7CFC4C) : Color(hex: 0x666666)).frame(width: 9, height: 9)
                    Text(statusText).font(.subheadline)
                    if let b = link.battery, link.connected {
                        Text(String(format: "%.2fV", b)).font(.subheadline)
                            .foregroundStyle(b < 3.3 ? C.red : b < 3.5 ? C.gold : C.gray)
                    }
                }
                .fixedSize()
            }
            if !link.message.isEmpty {
                Text(link.message).font(.footnote).foregroundStyle(C.gray)
            }
            if m.simOn {
                HStack {
                    Text("시뮬레이션 (센서 없음)").font(.footnote.bold()).foregroundStyle(C.gold)
                    Spacer()
                    Button(m.simWave ? "멈춤" : "흔들기") { m.toggleWave() }
                        .font(.footnote.bold()).buttonStyle(.bordered).tint(C.gold)
                        .disabled(!link.connected)
                    Button("가짜 스윙") { m.sim?.swing(); m.simWave = false }
                        .font(.footnote.bold()).buttonStyle(.bordered).tint(C.gold)
                        .disabled(!link.connected)
                    Button("끝내기") { m.setSim(false) }
                        .font(.footnote.bold()).buttonStyle(.bordered).tint(C.gray)
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color(hex: 0x4D3D00).opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var statusText: String {
        switch m.link.conn {
        case .off: "미연결"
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
    @State private var sheetList: [PSwing] = []
    @State private var sheetSel: Int?
    @State private var sheetOpen = false

    enum Item { case exp(PExp, Int), free(String, [PSwing]) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("FaceClub").font(.title2.bold()).frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        Button { path.append(.view3d) } label: {
                            Label("3D", systemImage: "cube.fill").font(.subheadline.bold())
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(.white).background(C.raised, in: Capsule())
                        }
                    }
                SensorBar()
                calNote
                filterBar
                expList
            }
            .padding(16)
            .padding(.bottom, 80)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) { dock }
        .onAppear {
            #if DEBUG
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if UserDefaults.standard.bool(forKey: "debug.open") {
                    UserDefaults.standard.removeObject(forKey: "debug.open")
                    openItem = m.store.data.exps.first { $0.id == "e_demo1" }?.id ?? m.store.data.exps.last?.id
                }
            }
            #endif
        }
        .sheet(isPresented: $sheetOpen) {
            NavigationStack {
                ScrollView {
                    SwingViewer(list: sheetList, index: Binding(get: { min(sheetSel ?? 0, max(0, sheetList.count - 1)) }, set: { sheetSel = $0 }), height: 400)
                        .padding(16)
                }
                .screenBackground()
                .navigationTitle("스윙 3D")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { sheetOpen = false } } }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder private var calNote: some View {
        let link = m.link
        if !link.connected && link.conn == .off && !m.simOn {
            Button { m.startTour() } label: {
                VStack(spacing: 3) {
                    Text("센서 없이 둘러보기").font(.headline)
                    Text("가짜 기록과 가짜 스윙으로 모든 화면을 볼 수 있어요").font(.caption).foregroundStyle(C.gray)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(Color(hex: 0x4D3D00).opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(C.gold.opacity(0.6)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(C.gold)
        } else if link.connected && !link.hasHead {
            HStack {
                Text("예전 펌웨어: 연습 기록은 FaceBLE02가 필요해요").foregroundStyle(C.gold)
                Spacer()
                Button("모니터 ›") { path.append(.calibration) }.buttonStyle(.bordered)
            }
            .font(.subheadline)
        } else if link.connected && !link.headReady {
            HStack {
                Text("보정이 필요해요").foregroundStyle(C.gold)
                Spacer()
                Button("보정하기 ›") { path.append(.calibration) }.buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
    }

    /// 실험 · 날짜 [전체 | 2주 | 1달] · 그래프 · ⚙ ("날짜"는 글자만)
    private var filterBar: some View {
        HStack(spacing: 6) {
            Text("실험").font(.headline)
            Spacer(minLength: 4)
            Text("날짜").font(.footnote).foregroundStyle(C.gray)
            Toggles(items: [(0, "전체"), (14, "2주"), (30, "1달")], sel: $range)
            Button { graph.toggle() } label: {
                Image(systemName: "chart.xyaxis.line").foregroundStyle(graph ? .white : C.gray).padding(9)
                    .background(graph ? C.line : C.deep, in: Circle())
            }
            Button { path.append(.settings) } label: {
                Image(systemName: "gearshape.fill").foregroundStyle(C.gray).padding(9).background(C.deep, in: Circle())
            }
        }
    }

    @ViewBuilder private var expList: some View {
        let store = m.store
        let cut = range > 0 ? PracticeStore.day(PracticeStore.nowMs() - Double(range - 1) * 86_400_000) : ""
        let list = store.data.exps.filter { cut.isEmpty || PracticeStore.day($0.start) >= cut }
        let count = { (v: String) in list.filter { $0.verdict == v }.count }
        Toggles(items: [("all", "전체 \(list.count)"), ("ok", "좋았음 \(count("ok"))"), ("unk", "모르겠음 \(count("unk"))"), ("no", "아님 \(count("no"))")], sel: $verdict)
        if graph {
            let stats = store.dayStats(range: range)
            if !stats.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    (Text("● 하루 임팩트 평균 (띠 = 흩어짐) · ") + Text("┅ 예측이 맞은 비율").foregroundColor(C.gold))
                        .font(.caption).foregroundStyle(C.gray)
                    GrowthChart(stats: stats)
                }
                .cardStyle()
            }
        }
        let (match, items) = buildItems(list, cut: cut)
        if items.isEmpty {
            Text(store.data.swings.isEmpty && store.data.exps.isEmpty ? "아직 기록이 없어요.\n위에서 연결하고, 아래 \"새 실험\"이나 \"그냥 치기\"로 시작하세요."
                 : "이 조건에 맞는 실험이 없어요")
                .multilineTextAlignment(.center).foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
        }
        ForEach(Array(items.enumerated()), id: \.offset) { k, item in
            if case .free = item, k == 0 || { if case .exp = items[k - 1] { return true } else { return false } }() {
                Text("자유 연습").font(.caption).foregroundStyle(C.gray).padding(.top, 6)
            }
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

    private func openSheet(_ list: [PSwing], _ i: Int) { sheetList = list; sheetSel = i; sheetOpen = true }

    /// 실험 가지(판단 필터: 맞는 실험 + 이어 쓴 윗 실험은 흐리게) + 자유 연습(날짜별, 필터가 '전체'일 때만). 최근 것이 위
    private func buildItems(_ list: [PExp], cut: String) -> (Set<String>, [Item]) {
        let ids = Set(list.map(\.id))
        let match = Set(list.filter { verdict == "all" || $0.verdict == verdict }.map(\.id))
        var keep = match
        for id in match {
            var p = list.first { $0.id == id }?.parent
            var guardN = 0
            while let pid = p, ids.contains(pid), guardN < 50 {   // 부모를 따라 위로 (순환 방지)
                keep.insert(pid)
                p = list.first { $0.id == pid }?.parent
                guardN += 1
            }
        }
        let shown = list.filter { keep.contains($0.id) }
        let shownIds = Set(shown.map(\.id))
        let roots = shown.filter { $0.parent == nil || !shownIds.contains($0.parent!) }
        // 실험 가지: 가지 안에서 가장 최근 실험 기준으로 최근 가지가 위
        let branches: [(t: Double, items: [Item])] = roots.map { r in
            let f = flatten([r], in: shown, depth: 0)
            return (f.map(\.0.start).max() ?? r.start, f.map { Item.exp($0.0, $0.1) })
        }
        var items = branches.sorted { $0.t > $1.t }.flatMap(\.items)
        // 자유 연습은 맨 아래 (판단 필터가 '전체'일 때만), 최근 날이 위
        if verdict == "all" {
            var byDay: [String: [PSwing]] = [:]
            for s in m.store.data.swings where s.exp == nil { byDay[PracticeStore.day(s.t), default: []].append(s) }
            items += byDay.keys.filter { cut.isEmpty || $0 >= cut }.sorted(by: >).map { Item.free($0, byDay[$0]!) }
        }
        return (match, items)
    }

    /// 실험 가지: 이어 쓴 실험을 부모 아래에 들여 씀
    private func flatten(_ nodes: [PExp], in list: [PExp], depth: Int) -> [(PExp, Int)] {
        nodes.flatMap { e in [(e, depth)] + flatten(list.filter { $0.parent == e.id }, in: list, depth: depth + 1) }
    }

    private var dock: some View {
        HStack(spacing: 8) {
            if m.store.activeExp != nil {
                Button("실험 이어서 치기") { m.store.resetHit(); path.append(.hit) }.buttonStyle(.big)
                Button("확인") { path.append(.confirm) }.buttonStyle(.bigGhost)
            } else {
                Button("새 실험") { path.append(.newExp) }.buttonStyle(.big)
                Button("그냥 치기") { m.store.startFree(); path.append(.hit) }.buttonStyle(.bigGhost)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
        .background(LinearGradient(colors: [C.bg.opacity(0), C.bg, C.bg], startPoint: .top, endPoint: .bottom))
    }
}

/// 실험 한 줄. 누르면 메모 + 그 실험의 임팩트 흐름(점을 누르면 3D) + 그날 일지
struct ExpNode: View {
    @Environment(AppModel.self) private var m
    let exp: PExp
    let depth: Int
    let open: Bool
    let tap: () -> Void
    var onDay: (String) -> Void = { _ in }
    var onSwing: ([PSwing], Int) -> Void = { _, _ in }

    var body: some View {
        let store = m.store
        let n = store.swings(ofExp: exp.id)
        let mean = n.imps.mean
        VStack(alignment: .leading, spacing: 8) {
            Button(action: tap) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top) {
                        Text((depth > 0 ? "↳ " : "") + exp.text).font(.subheadline).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(C.gray)
                    }
                    HStack(spacing: 4) {
                        Text(Fmt.md(PracticeStore.day(exp.start)) + " · \(n.count)번" + (mean.isFinite ? " · 평균 \(Fmt.deg(mean)) · 예측 \(Fmt.pct(n.predAccuracy))" : "") + " ·")
                            .font(.caption).foregroundStyle(C.gray)
                        VerdictBadge(exp: exp)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                if !exp.memo.isEmpty { Text("“\(exp.memo)”").font(.footnote).foregroundStyle(Color(hex: 0xAAAABB)) }
                SwingFlow(list: n, onSwing: onSwing)
                Button("그날 일지 ›") { onDay(PracticeStore.day(exp.start)) }.font(.footnote).foregroundStyle(C.sky)
            }
        }
        .cardStyle()
        .padding(.leading, CGFloat(min(depth, 4)) * 16)
    }
}

/// 자유 연습 하루 한 줄. 누르면 그 스윙들의 임팩트 흐름 + 그날 일지
struct FreeNode: View {
    @Environment(AppModel.self) private var m
    let day: String
    let swings: [PSwing]
    let open: Bool
    let tap: () -> Void
    var onDay: (String) -> Void = { _ in }
    var onSwing: ([PSwing], Int) -> Void = { _, _ in }

    var body: some View {
        let v = swings.filter { !m.store.masked($0) }.imps
        VStack(alignment: .leading, spacing: 8) {
            Button(action: tap) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(Fmt.dayLabel(day)).font(.subheadline).foregroundStyle(Color(hex: 0xCCD3E0))
                        Spacer()
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(C.gray)
                    }
                    Text("\(swings.count)번" + (v.isEmpty ? "" : " · 평균 \(Fmt.deg(v.mean)) · 예측 \(Fmt.pct(swings.predAccuracy))"))
                        .font(.caption).foregroundStyle(C.gray)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                SwingFlow(list: swings, onSwing: onSwing)
                Button("그날 일지 ›") { onDay(day) }.font(.footnote).foregroundStyle(C.sky)
            }
        }
        .cardStyle()
        .background(Color.clear)
        .opacity(0.9)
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
            VStack(alignment: .leading, spacing: 4) {
                Label("임팩트 흐름 · 점을 누르면 3D", systemImage: "hand.tap").font(.caption2).foregroundStyle(C.sky)
                DotsChart(vals: list.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, masked: m.store.masked($0.element), star: $0.element.star) },
                          height: 120, onSelect: { onSwing(list, $0) })
            }
        }
    }
}
