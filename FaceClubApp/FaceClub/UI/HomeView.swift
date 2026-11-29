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
struct HomeView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @AppStorage("home.tab") private var tab = "date"
    @AppStorage("home.range") private var range = 30
    @AppStorage("home.graph") private var graph = false
    @State private var openExp: String?
    @AppStorage("home.verdict") private var verdict = "all"     // 실험 탭 판단 필터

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
                if tab == "date" { dateList } else { expTree }
            }
            .padding(16)
            .padding(.bottom, 80)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) { dock }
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

    private var filterBar: some View {
        HStack(spacing: 6) {
            Toggles(items: [("date", "날짜"), ("exp", "실험")], sel: $tab)
            Toggles(items: [(14, "2주"), (30, "1달"), (0, "전체")], sel: $range)
            if tab == "date" { ToggleChip(title: "그래프", on: $graph) }
            Spacer(minLength: 0)
            Button { path.append(.settings) } label: {
                Image(systemName: "gearshape.fill").foregroundStyle(C.gray).padding(9).background(C.deep, in: Circle())
            }
        }
    }

    @ViewBuilder private var dateList: some View {
        let stats = m.store.dayStats(range: range)
        if stats.isEmpty {
            Text(m.store.data.swings.isEmpty ? "아직 기록이 없어요.\n위에서 연결하고, 아래 \"그냥 치기\"로 시작하세요." : "이 기간에는 기록이 없어요")
                .multilineTextAlignment(.center).foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
        } else {
            if graph {
                VStack(alignment: .leading, spacing: 6) {
                    (Text("● 하루 임팩트 평균 (띠 = 흩어짐) · ") + Text("┅ 예측이 맞은 비율").foregroundColor(C.gold))
                        .font(.caption).foregroundStyle(C.gray)
                    GrowthChart(stats: stats)
                }
                .cardStyle()
            }
            ForEach(stats.reversed()) { s in
                Button { path.append(.journal(s.day)) } label: { DayCard(stat: s) }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var expTree: some View {
        let store = m.store
        let cut = range > 0 ? PracticeStore.day(PracticeStore.nowMs() - Double(range - 1) * 86_400_000) : ""
        let list = store.data.exps.filter { cut.isEmpty || PracticeStore.day($0.start) >= cut }
        let count = { (v: String) in list.filter { $0.verdict == v }.count }
        Toggles(items: [("all", "전체 \(list.count)"), ("ok", "좋았음 \(count("ok"))"), ("unk", "모르겠음 \(count("unk"))"), ("no", "아님 \(count("no"))")], sel: $verdict)
        if list.isEmpty {
            Text(store.data.exps.isEmpty ? "아직 실험이 없어요.\n아래 \"새 실험\"으로 시작하세요." : "이 기간에는 실험이 없어요")
                .multilineTextAlignment(.center).foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
        } else {
            let (match, shown) = filtered(list)
            let shownIds = Set(shown.map(\.id))
            let roots = shown.filter { $0.parent == nil || !shownIds.contains($0.parent!) }
            if shown.isEmpty {
                Text("이 판단의 실험이 없어요").foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
            }
            ForEach(flatten(roots.reversed(), in: shown, depth: 0), id: \.0.id) { e, depth in
                ExpNode(exp: e, depth: depth, open: openExp == e.id) { openExp = openExp == e.id ? nil : e.id }
                    .opacity(match.contains(e.id) ? 1 : 0.4)
            }
        }
    }

    /// 판단 필터: 맞는 실험 + 그 실험이 이어 쓴 윗 실험들(흐리게 남겨 가지 모양을 지킴)
    private func filtered(_ list: [PExp]) -> (match: Set<String>, shown: [PExp]) {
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
        return (match, list.filter { keep.contains($0.id) })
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

struct DayCard: View {
    @Environment(AppModel.self) private var m
    let stat: PracticeStore.DayStat

    var body: some View {
        let store = m.store
        var ids: [String] = []
        for s in stat.list { if let e = s.exp, !ids.contains(e) { ids.append(e) } }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Fmt.dayLabel(stat.day)).font(.headline)
                Spacer()
                Text("스윙 \(stat.n)번").font(.subheadline).foregroundStyle(C.gray)
            }
            ForEach(ids.prefix(3), id: \.self) { id in
                if let e = store.exp(id) {
                    HStack(alignment: .top) {
                        Text(e.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                        VerdictBadge(exp: e)
                    }
                }
            }
            if ids.count > 3 { Text("외 실험 \(ids.count - 3)개").font(.caption).foregroundStyle(C.gray) }
            if ids.isEmpty { Text("자유 연습").font(.subheadline).foregroundStyle(C.gray) }
            (Text("임팩트 ") + Text(Fmt.deg(stat.mean)).bold().foregroundColor(FaceClass(stat.mean).color)
                + Text(" ±\(String(format: "%.1f", stat.sd)) · 예측 \(Fmt.pct(stat.acc))"))
                .font(.subheadline).foregroundStyle(C.gray)
            DotsChart(vals: stat.list.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, masked: store.masked($0.element)) },
                      height: 40, axis: false)
        }
        .cardStyle()
        .contentShape(Rectangle())
    }
}

struct ExpNode: View {
    @Environment(AppModel.self) private var m
    let exp: PExp
    let depth: Int
    let open: Bool
    let tap: () -> Void

    var body: some View {
        let n = m.store.swings(ofExp: exp.id)
        let mean = n.imps.mean
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 5) {
                Text((depth > 0 ? "↳ " : "") + exp.text).font(.subheadline).multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Text(Fmt.md(PracticeStore.day(exp.start)) + " · \(n.count)번" + (mean.isFinite ? " · 평균 \(Fmt.deg(mean)) · 예측 \(Fmt.pct(n.predAccuracy))" : "") + " ·")
                        .font(.caption).foregroundStyle(C.gray)
                    VerdictBadge(exp: exp)
                }
                if open && !exp.memo.isEmpty {
                    Text("“\(exp.memo)”").font(.footnote).foregroundStyle(Color(hex: 0xAAAABB))
                }
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
        .padding(.leading, CGFloat(min(depth, 4)) * 16)
    }
}
