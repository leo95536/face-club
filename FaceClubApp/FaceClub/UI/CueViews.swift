import SwiftUI

/// 새 목적 화면들 (docs/purpose.md, docs/flow.md, 시안 docs/flow/screens_*.png, 레오 11/30 승인)
/// 큐 탭 · 문제 화면 · 아래 탭 바 · 떠 있는 버튼

/// 별점 1~5 (0 = 아직 없음). tap이 있으면 눌러서 바꿈
struct Stars: View {
    let n: Int
    var size: CGFloat = 11
    var tap: ((Int) -> Void)? = nil
    var body: some View {
        HStack(spacing: tap == nil ? 1 : 3) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= n ? "star.fill" : "star").font(.system(size: Scale.s(size)))
                    .foregroundStyle(i <= n ? C.gold : C.line)
                    .contentShape(Rectangle())
                    .onTapGesture { tap?(i == n ? 0 : i) }   // 같은 별을 다시 누르면 지움
                    .accessibilityLabel("별 \(i)")
            }
        }
    }
}

/// 아래 탭 바 [큐 | 기록] — 이동만 (HIG). 동작은 위의 떠 있는 버튼
struct MainTabBar: View {
    @Binding var tab: String
    var body: some View {
        HStack {
            ForEach([("cue", "큐", "list.number"), ("rec", "기록", "calendar")], id: \.0) { t in
                Button { tab = t.0 } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.2).font(.system(size: 19))
                        Text(t.1).font(T.tiny)
                    }
                    .foregroundStyle(tab == t.0 ? C.text : C.gray)
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab." + t.0)
            }
        }
        .padding(.top, Space.card).padding(.bottom, 2)
        .background(C.card.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(C.line).frame(height: 0.5) }
    }
}

/// 떠 있는 버튼 (레오 11/30 B2): 상황에 따라 [새 연습] / [이어서 치기][연습 마치기] / [다시 연습하기][새 연습]
struct PracticeDock: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    /// 펼친 연습 카드가 있으면 그 큐로 다시 연습
    var resume: PExp? = nil
    /// 문제 화면에서는 그 문제로 새 연습
    var problem: String? = nil

    var body: some View {
        HStack(spacing: Space.card) {
            if m.store.activeExp != nil {
                Button("이어서 치기") { m.store.resetHit(); path.append(.hit) }.buttonStyle(.big)
                Button("연습 마치기") { path.append(.confirm) }.buttonStyle(.bigGhost)
            } else if let e = resume {
                Button { if m.store.resumeExp(e.id) { path.append(.hit) } } label: { Label("다시 연습하기", systemImage: "arrow.clockwise") }.buttonStyle(.big)
                Button("새 연습") { m.draftProblem = e.problem; path.append(.newExp) }.buttonStyle(.bigGhost)
            } else {
                // 해결된 문제는 "다시 열고 연습": 연습을 시작하면 다시 열림 (D12)
                let solved = m.store.problem(problem)?.solved != nil
                Button { m.draftProblem = problem; path.append(.newExp) } label: {
                    Label(problem == nil ? "새 연습" : solved ? "다시 열고 연습" : "이 문제로 연습", systemImage: solved ? "arrow.uturn.backward" : "plus")
                }
                .buttonStyle(.big)
            }
        }
        .padding(.horizontal, Space.screen).padding(.top, 10).padding(.bottom, Space.card)
        .background(LinearGradient(colors: [C.bg.opacity(0), C.bg, C.bg], startPoint: .top, endPoint: .bottom))
    }
}

/// 앱 첫 화면: 탭 두 개 (레오 11/30 결정 1: 큐 + 기록)
struct MainTabs: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @AppStorage("main.tab") private var tab = "cue"

    var body: some View {
        Group {
            if tab == "cue" { CueTabView(path: $path) } else { HomeView(path: $path) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { MainTabBar(tab: $tab) }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: m.homeFocus, initial: true) { _, f in
            if f != nil, tab != "rec" { tab = "rec" }   // 자유 연습을 마치면 기록 탭의 그 카드로
        }
    }
}

// MARK: - 큐 탭

struct CueTabView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]

    var body: some View {
        let store = m.store
        let open = store.openProblems.sorted { lastActive($0) > lastActive($1) }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                TabHeader(title: "큐", path: $path)
                GettingStarted(path: $path)   // 첫 실행: 세 단계가 끝나면 사라짐 (D5)
                ForEach(open) { p in
                    Button { path.append(.problem(p.id)) } label: { problemCard(p) }.buttonStyle(.plain)
                }
                let solved = store.solvedProblems
                if !solved.isEmpty {
                    VStack(alignment: .leading, spacing: Space.card) {
                        SectionHeader("해결됨 \(solved.count)")
                        ForEach(solved) { p in
                            Button { path.append(.problem(p.id)) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: Space.tight) {
                                        Text(p.title).font(T.cardTitle).foregroundStyle(C.gray)
                                        if let c = store.ranking(p.id).top.first {
                                            Text("1위 · " + c.exp.text).font(T.sub).foregroundStyle(C.gray).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(T.label).foregroundStyle(C.gray)
                                }
                                .cardStyle()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) { PracticeDock(path: $path) }
    }

    private func lastActive(_ p: PProblem) -> Double {
        m.store.cues(of: p.id).map(\.lastStart).max() ?? p.created
    }

    private func problemCard(_ p: PProblem) -> some View {
        let r = m.store.ranking(p.id)
        return VStack(alignment: .leading, spacing: Space.inner) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.title).font(T.heading).foregroundStyle(C.text)
                Spacer()
                Text("마지막 " + Fmt.md(PracticeStore.day(lastActive(p)))).font(T.label).foregroundStyle(C.gray)
            }
            VStack(spacing: 0) {
                ForEach(0..<Ranking.topCount, id: \.self) { i in
                    if i > 0 { Divider().overlay(C.line) }
                    if i < r.top.count { CueRow(rank: i + 1, stat: r.top[i]) } else { EmptySlot(rank: i + 1) }
                }
            }
            HStack {
                Text("순위 대기 \(r.waiting.count) · 기록 \(r.records.count)" + (r.manual ? " · 내 순서" : "")).font(T.label).foregroundStyle(C.gray)
                Spacer()
                Text("자세히").font(T.labelBold).foregroundStyle(C.link)
                Image(systemName: "chevron.right").font(T.label).foregroundStyle(C.gray)
            }
        }
        .cardStyle()
        .contentShape(Rectangle())
    }
}

/// 큐 한 줄: 순위 · 문장 · 평균 · 별점
struct CueRow: View {
    let rank: Int
    let stat: CueStat
    var body: some View {
        HStack(spacing: Space.inner) {
            Text("\(rank)").font(T.value).foregroundStyle(rank == 1 ? C.text : C.gray).frame(width: 18)
            Text(stat.exp.text).font(T.body).foregroundStyle(C.text).lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: Space.tight) {
                Text(Fmt.deg(stat.avg)).font(T.value).foregroundStyle(FaceClass(stat.avg).color).fixedSize()
                Stars(n: stat.stars, size: 9)
            }
        }
        .padding(.vertical, Space.row)
    }
}

struct EmptySlot: View {
    let rank: Int
    var body: some View {
        HStack(spacing: Space.inner) {
            Text("\(rank)").font(T.value).foregroundStyle(C.line).frame(width: 18)
            Text("빈 자리 · \(Ranking.minSwings)번 넘게 친 큐가 들어와요").font(T.sub).foregroundStyle(C.gray)
            Spacer()
        }
        .padding(.vertical, Space.row)
    }
}

// MARK: - 문제 화면

struct ProblemView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    let id: String
    @State private var sort = "avg"
    @State private var dragging: String?
    @State private var renaming = false
    @State private var confirmDelete = false

    var body: some View {
        let store = m.store
        if let p = store.problem(id) {
            let r = store.ranking(p.id)
            let cues = store.cues(of: p.id)
            let swings = cues.reduce(0) { $0 + store.swings(ofExp: $1.id).count }
            let top = sort == "star" ? r.top.sorted { $0.stars > $1.stars } : r.top
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    VStack(alignment: .leading, spacing: Space.tight) {
                        Text(p.solved == nil ? "문제" : "문제 · 해결됨").font(T.label).foregroundStyle(C.gray)
                        Text(p.title).font(T.title)
                        Text("큐 \(cues.count) · 스윙 \(swings)").font(T.sub).foregroundStyle(C.gray)
                    }
                    VStack(alignment: .leading, spacing: Space.inner) {
                        HStack {
                            Text("큐 \(Ranking.topCount)").font(T.cardTitle)   // "내 순서"는 오른쪽 토글에만 (중복 표시 뺌)
                            Spacer()
                            Toggles(items: [("avg", r.manual ? "내 순서" : "평균순"), ("star", "별점순")], sel: $sort)
                        }
                        VStack(spacing: Space.card) {
                            ForEach(0..<Ranking.topCount, id: \.self) { i in
                                if i < top.count { topCard(i + 1, top[i], r) } else { EmptySlot(rank: i + 1).cardStyle() }
                            }
                        }
                        if let b = r.better {
                            Label("평균이 더 좋은 큐가 있어요: \(b.exp.text) \(Fmt.deg(b.avg))", systemImage: "arrow.up.circle")
                                .font(T.sub).foregroundStyle(C.green)
                        }
                        HStack {
                            Text(sort == "star" ? "별점순은 보기만 바뀌어요" : "길게 눌러 끌면 순서를 바꿔요 ('내 순서'로 고정)").font(T.label).foregroundStyle(C.gray)
                            Spacer()
                            if r.manual {
                                Button("평균순으로 되돌리기") { store.setOrder(p.id, nil) }.font(T.labelBold).foregroundStyle(C.link)
                            }
                        }
                    }
                    // 흐름: 이 문제 큐들로 친 스윙의 날마다 평균 (기록 탭 그래프를 여기로, 12/1)
                    let days = store.dayStats(problem: p.id)
                    if days.count >= 2 {
                        VStack(alignment: .leading, spacing: Space.card) {
                            SectionHeader("흐름", trailing: "날마다 평균 · 흩어짐 · 예측 적중")
                            GrowthChart(stats: days, height: 190).cardStyle()
                        }
                    }
                    if !r.waiting.isEmpty {
                        VStack(alignment: .leading, spacing: Space.card) {
                            SectionHeader("순위 대기", trailing: "\(Ranking.minSwings)번 넘게 치면 순위에 들어가요")
                            listBox(r.waiting) { c in Text("\(c.n)/\(Ranking.minSwings)").font(T.value).foregroundStyle(C.gray) }
                        }
                    }
                    if !r.records.isEmpty {
                        VStack(alignment: .leading, spacing: Space.card) {
                            SectionHeader("기록", trailing: "순위 밖 큐")
                            listBox(r.records) { c in Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(C.gray) }
                        }
                    }
                    Button(p.solved == nil ? "이 문제 해결됨으로 표시" : "다시 열기") { store.setSolved(p.id, p.solved == nil) }
                        .buttonStyle(.bigGhost)
                }
                .padding(Space.screen)
            }
            .screenBackground()
            .navigationTitle("문제")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) { PracticeDock(path: $path, problem: p.id) }
            // ⋯ 메뉴: 이름 바꾸기 · 해결됨 · 지우기 (D6)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { renaming = true } label: { Label("이름 바꾸기", systemImage: "pencil") }
                        Button { store.setSolved(p.id, p.solved == nil) } label: {
                            Label(p.solved == nil ? "해결됨으로 표시" : "다시 열기", systemImage: p.solved == nil ? "checkmark.circle" : "arrow.uturn.backward")
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("문제 지우기", systemImage: "trash") }
                            .disabled(cues.contains { $0.ended == nil })
                    } label: { Image(systemName: "ellipsis").accessibilityLabel("문제 메뉴") }
                    .accessibilityIdentifier("problemMenu")
                }
            }
            .sheet(isPresented: $renaming) { ProblemEditSheet(problem: p) }
            .confirmationDialog("이 문제를 지울까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("문제 지우기", role: .destructive) { if store.deleteProblem(p.id) { path.removeLast() } }
            } message: {
                Text("큐 \(cues.count)개도 지워져요. 스윙 \(swings)개는 지우지 않고 자유 연습으로 남아요.")
            }
        } else {
            Text("문제를 찾을 수 없어요").foregroundStyle(C.gray)
        }
    }

    private func topValue(_ c: CueStat) -> some View {
        HStack(spacing: Space.card) {
            Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(FaceClass(c.avg).color)
            Text("스윙 \(c.n) · ±" + String(format: "%.1f°", c.sd)).font(T.label).foregroundStyle(C.gray)
        }
        .fixedSize()   // 숫자는 안 끊김
    }

    private func topCard(_ rank: Int, _ c: CueStat, _ r: Ranking) -> some View {
        HStack(alignment: .top, spacing: Space.inner) {
            Text("\(rank)").font(T.date).foregroundStyle(rank == 1 ? C.text : C.gray).frame(width: 24)
            VStack(alignment: .leading, spacing: Space.tight + 2) {
                Text(c.exp.text).font(T.cardTitle).foregroundStyle(C.text)
                // 한 줄에 안 들어가면(큰 글자 설정) 별을 아래 줄로
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.card) {
                        topValue(c)
                        Spacer(minLength: Space.card)
                        Stars(n: c.stars, size: 12) { m.store.setStars(c.id, $0 == 0 ? nil : $0) }
                    }
                    VStack(alignment: .leading, spacing: Space.tight) {
                        topValue(c)
                        Stars(n: c.stars, size: 12) { m.store.setStars(c.id, $0 == 0 ? nil : $0) }
                    }
                }
            }
            if sort == "avg" {
                Image(systemName: "line.3.horizontal").font(T.body).foregroundStyle(C.gray).padding(.top, 2)
            }
        }
        .cardStyle()
        .contentShape(Rectangle())
        .onTapGesture { path.append(.cue(c.id)) }   // 큐 화면 (12/1)
        .opacity(dragging == c.id ? 0.4 : 1)
        // 길게 눌러 끌어 놓으면 그 자리로 (레오 11/30: 카드를 위아래로 움직이기 → '내 순서')
        .draggable(c.id) { Text(c.exp.text).font(T.cardTitle).padding(Space.inner).background(C.card, in: RoundedRectangle(cornerRadius: 10)).onAppear { dragging = c.id } }
        .dropDestination(for: String.self) { items, _ in
            dragging = nil
            guard sort == "avg", let from = items.first, from != c.id else { return false }
            var ids = r.top.map(\.id)
            guard let fi = ids.firstIndex(of: from), let ti = ids.firstIndex(of: c.id) else { return false }
            ids.remove(at: fi)
            ids.insert(from, at: ti)
            withAnimation(.snappy) { m.store.setOrder(id, ids) }
            return true
        }
    }

    private func listBox<V: View>(_ list: [CueStat], @ViewBuilder trailing: @escaping (CueStat) -> V) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                if i > 0 { Divider().overlay(C.line) }
                Button { path.append(.cue(c.id)) } label: {
                    HStack(spacing: Space.inner) {
                        Text(c.exp.text).font(T.body).foregroundStyle(C.text2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        trailing(c)
                        Image(systemName: "chevron.right").font(T.label).foregroundStyle(C.gray)
                    }
                    .padding(.vertical, Space.row).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Space.screen)
        .background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }
}


// MARK: - 탭 머리 · 센서 칩 (계층 0, 레오 12/1: 센서 줄을 작게)

/// 탭 첫 화면 머리: 큰 제목 + 센서 칩 + 설정. 아래에 필요할 때만 안내 한 줄 (보정·예전 펌웨어·둘러보기)
struct TabHeader: View {
    @Environment(AppModel.self) private var m
    let title: String
    @Binding var path: [Route]
    var body: some View {
        VStack(alignment: .leading, spacing: Space.inner) {
            HStack(spacing: Space.card) {
                Text(title).font(T.screen)
                Spacer()
                SensorChip(path: $path)
                Button { path.append(.settings) } label: { Image(systemName: "gearshape").roundIcon() }.accessibilityLabel("설정")
            }
            .padding(.top, Space.tight)
            SensorNote(path: $path)
        }
    }
}

/// 센서 상태 칩: 점 · 연결 상태 · 배터리. 누르면 아래에서 센서 조작(연결·영점·데모)
struct SensorChip: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var open = false
    var body: some View {
        let link = m.link
        Button { open = true } label: {
            HStack(spacing: 6) {
                Circle().fill(link.connected ? C.green : (link.conn == .off ? C.gray : C.gold)).frame(width: 7, height: 7)
                Text(m.simOn ? "데모" : (link.connected ? "센서" : (link.conn == .off ? "센서 연결" : "연결 중"))).font(T.labelBold)
                if let b = link.battery, link.connected { Text(String(format: "%.1fV", b)).font(T.label).monospacedDigit().foregroundStyle(b < 3.5 ? C.gold : C.gray) }
            }
            .foregroundStyle(C.text)
            .padding(.horizontal, 12).frame(height: 36)
            .background(C.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sensorChip")
        .sheet(isPresented: $open) {
            VStack(alignment: .leading, spacing: Space.inner) {
                Text("센서").font(T.title)
                SensorBar()
                SensorNote(path: $path)
                Spacer(minLength: 0)
            }
            .padding(Space.screen)
            .padding(.top, Space.card)
            .presentationDetents([.height(m.simOn ? 250 : 240)])
            .presentationDragIndicator(.visible)
            .presentationBackground(C.bg)
        }
    }
}

/// 센서 안내 한 줄 (필요할 때만): 둘러보기 · 예전 펌웨어 · 보정 필요
struct SensorNote: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    var body: some View {
        let link = m.link
        if link.connected && !link.hasHead {   // 둘러보기는 큐 탭 "시작하기" 카드로 옮김 (D5)
            NoteRow(icon: "exclamationmark.circle", title: "예전 펌웨어", sub: "연습 기록은 FaceBLE02가 필요해요", tint: C.gold) { path.append(.calibration) }
        } else if link.connected && !link.headReady {
            NoteRow(icon: "scope", title: "보정이 필요해요", sub: "세 동작, 약 15초", tint: C.gold) { path.append(.calibration) }
        }
    }
}

// MARK: - 큐 화면 (레오 12/1: 큐를 누르면 그 큐의 기록 · 그래프 · 메모, 이 큐로 연습)

struct CueDetailView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    let id: String
    @State private var sheet: SwingSheet?
    @State private var editing = false
    @State private var newText = ""
    @State private var confirmDelete = false

    var body: some View {
        let store = m.store
        if let e = store.exp(id) {
            let p = store.problem(e.problem)
            let r = p.map { store.ranking($0.id) }
            let st = store.stat(e)
            let place: String = {
                guard let r else { return "" }
                if let k = store.rank(of: e.id, in: r) { return "\(k)위" }
                return st.ranked ? "기록" : "순위 대기 \(st.n)/\(Ranking.minSwings)"
            }()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    // 1. 머리: 소속 → 이름 → 숫자 요약
                    VStack(alignment: .leading, spacing: Space.tight) {
                        Text(([p?.title, place].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · ")).font(T.label).foregroundStyle(C.gray)
                        Text(e.text).font(T.heading)
                        Text("스윙 \(st.n) · \(e.roundCount)회 · 마지막 " + Fmt.md(PracticeStore.day(e.lastStart))).font(T.sub).foregroundStyle(C.gray)
                    }
                    // 2. 내 별점
                    HStack {
                        Text("내 별점").font(T.cardTitle)
                        Spacer()
                        Stars(n: e.stars ?? 0, size: 22) { store.setStars(e.id, $0 == 0 ? nil : $0) }
                    }
                    .cardStyle()
                    // 2-1. 다음에 해 볼 것 (D15: 큐에 저장되니 큐 화면에서 보고 고침. 새 연습 화면에 제안됨)
                    VStack(alignment: .leading, spacing: Space.inner) {
                        HStack {
                            Text("다음에 해 볼 것").font(T.cardTitle)
                            Spacer()
                            if e.nextUsed == true { Text("새 큐로 시작함").font(T.label).foregroundStyle(C.gray) }
                        }
                        ExpMemoField(nextOf: e)
                    }
                    .cardStyle()
                    // 3. 기록 탭 카드를 펼친 것과 같은 내용 (메모 · 숫자 · 회차 · 그래프 · 스윙 목록)
                    ExpNode(exp: e, open: true, showHeader: false, tap: {}, onSwing: { l, i in sheet = SwingSheet(list: l, index: i) })
                        .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(Space.screen)
            }
            .screenBackground()
            .navigationTitle("큐")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) { PracticeDock(path: $path, resume: e.ended == nil ? nil : e) }
            .sheet(item: $sheet) { item in SwingSheetView(item: item) { sheet = nil } }
            // ⋯ 메뉴: 문장 고치기 · 다른 문제로 옮기기 · 지우기 (D6, 미리 알림·메모 앱의 상세 화면 메뉴)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { newText = e.text; editing = true } label: { Label("문장 고치기", systemImage: "pencil") }
                        let others = store.openProblems.filter { $0.id != e.problem }
                        if !others.isEmpty {
                            Menu {
                                ForEach(others) { p in Button(p.title) { store.moveCue(e.id, to: p.id) } }
                            } label: { Label("다른 문제로 옮기기", systemImage: "arrow.right.arrow.left") }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("큐 지우기", systemImage: "trash") }
                            .disabled(e.ended == nil)
                    } label: { Image(systemName: "ellipsis").accessibilityLabel("큐 메뉴") }
                    .accessibilityIdentifier("cueMenu")
                }
            }
            .alert("문장 고치기", isPresented: $editing) {
                TextField("큐", text: $newText)
                Button("저장") { store.renameCue(e.id, newText) }
                Button("취소", role: .cancel) {}
            }
            .confirmationDialog("이 큐를 지울까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("큐 지우기", role: .destructive) { if store.deleteCue(e.id) { path.removeLast() } }
            } message: {
                Text("스윙 \(st.n)개는 지우지 않고 자유 연습으로 남아요.")
            }
        } else {
            Text("큐를 찾을 수 없어요").foregroundStyle(C.gray)
        }
    }
}


// MARK: - 시작하기 (첫 실행, D5: Apple 피트니스 설정 카드 · Notion 시작하기 체크리스트 참고)

/// 앱의 고리(문제 → 큐 → 10번 → 순위)를 세 단계로. 다 끝나면 안 보임
struct GettingStarted: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]

    private struct Step { let title: String; let sub: String; let done: Bool; let action: String; let run: () -> Void }

    var body: some View {
        let s = m.store
        let steps = [
            Step(title: "센서 연결", sub: "클럽 헤드 센서를 켜고 연결해요", done: m.link.connected || !s.data.swings.isEmpty,
                 action: "연결", run: { m.connectTapped() }),
            Step(title: "고칠 문제 정하기", sub: "예) 드라이버 · 슬라이스", done: !s.data.problems.isEmpty,
                 action: "새 연습", run: { path.append(.newExp) }),
            Step(title: "큐 하나로 \(Ranking.minSwings)번 치기", sub: "\(Ranking.minSwings)번이 넘으면 그 큐가 순위에 들어가요", done: s.data.exps.contains { s.stat($0).ranked },
                 action: "연습", run: { path.append(.newExp) }),
        ]
        let next = steps.firstIndex { !$0.done }
        if let next {
            VStack(alignment: .leading, spacing: Space.inner) {
                HStack(alignment: .firstTextBaseline) {
                    Text("시작하기").font(T.heading)
                    Spacer()
                    Text("\(steps.filter(\.done).count)/\(steps.count)").font(T.value).foregroundStyle(C.gray)
                }
                Text("잘 됐던 감각을 큐로 남기고, 페이스로 확인해요.").font(T.sub).foregroundStyle(C.gray)
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, st in
                        if i > 0 { Divider().overlay(C.line).padding(.leading, 36) }
                        HStack(spacing: Space.inner) {
                            ZStack {
                                Circle().fill(st.done ? C.green : (i == next ? C.text : C.raised)).frame(width: 24, height: 24)
                                if st.done { Image(systemName: "checkmark").font(T.tinyBold).foregroundStyle(C.onText) }
                                else { Text("\(i + 1)").font(T.tinyBold).foregroundStyle(i == next ? C.onText : C.gray) }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(st.title).font(T.cardTitle).foregroundStyle(st.done ? C.gray : C.text).strikethrough(st.done, color: C.gray)
                                if !st.done { Text(st.sub).font(T.label).foregroundStyle(C.gray) }
                            }
                            Spacer(minLength: 4)
                            if i == next {
                                Button(st.action, action: st.run).buttonStyle(PillButtonStyle(primary: true))
                            }
                        }
                        .padding(.vertical, Space.row)
                    }
                }
                if !m.simOn {
                    Button { m.startTour() } label: {
                        Label("센서 없이 데모 기록으로 둘러보기", systemImage: "play.circle").font(T.sub)
                    }
                    .foregroundStyle(C.link)
                }
            }
            .cardStyle()
        }
    }
}


/// 문제 이름 바꾸기: 클럽 × 증상 또는 직접 이름 (새 연습 화면과 같은 고르기, D6)
struct ProblemEditSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    let problem: PProblem
    @State private var club = ""
    @State private var miss = ""
    @State private var custom = ""
    @State private var clash = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.card) {
                    SectionHeader("클럽과 증상")
                    Toggles(items: PProblem.clubs.map { ($0, $0) }, sel: $club)
                    Toggles(items: PProblem.misses.map { ($0, $0) }, sel: $miss)
                }
                VStack(alignment: .leading, spacing: Space.card) {
                    SectionHeader("또는 직접 적기")
                    InputBox(placeholder: "예) 아이언 생크", text: $custom, lines: 1...2)
                }
                if clash { Text("같은 이름의 문제가 이미 있어요").font(T.sub).foregroundStyle(C.red) }
                Spacer()
            }
            .padding(Space.screen)
            .screenBackground()
            .navigationTitle("이름 바꾸기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        if m.store.updateProblem(problem.id, club: club, miss: miss, custom: custom) { dismiss() } else { clash = true }
                    }
                }
            }
        }
        .onAppear { club = problem.club; miss = problem.miss; custom = problem.custom ?? "" }
        .presentationDetents([.medium])
    }
}
