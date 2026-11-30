import AudioToolbox
import SwiftUI

/// 연습 결과 맨 위 순위 카드: "2위 ↑1칸" + 위 3개 중 이 큐 강조 (시안 docs/flow/screens_new_result.png)
struct RankChange: View {
    @Environment(AppModel.self) private var m
    let cue: PExp
    let problem: String
    /// 이번 회차 스윙 (빼고 계산하면 "연습 전" 순위)
    let round: Set<String>

    var body: some View {
        let store = m.store
        let now = store.ranking(problem), before = store.ranking(problem, excluding: round)
        let rn = store.rank(of: cue.id, in: now), rb = store.rank(of: cue.id, in: before)
        let st = store.stat(cue)
        VStack(alignment: .leading, spacing: Space.inner) {
            HStack(alignment: .firstTextBaseline, spacing: Space.card) {
                if let rn {
                    Text("\(rn)위").font(T.stat)
                    if let rb, rb != rn {
                        Label(rb > rn ? "\(rb - rn)칸 올라감" : "\(rn - rb)칸 내려감", systemImage: rb > rn ? "arrow.up" : "arrow.down")
                            .font(T.labelBold).foregroundStyle(rb > rn ? C.green : C.red)
                    } else if rb == nil {
                        Label("새로 들어옴", systemImage: "sparkles").font(T.labelBold).foregroundStyle(C.green)
                    } else {
                        Text("그대로").font(T.labelBold).foregroundStyle(C.gray)
                    }
                } else if !st.ranked {
                    Text("순위 대기").font(T.heading).fixedSize()
                    Text("\(Ranking.minSwings)번까지 \(Ranking.minSwings - st.n)번").font(T.labelBold).foregroundStyle(C.gray)
                } else {
                    Text("기록").font(T.heading).fixedSize()
                    Text("순위 밖").font(T.labelBold).foregroundStyle(C.gray)
                }
                Spacer(minLength: Space.card)
                Text("평균 " + Fmt.deg(st.avg) + " · 스윙 \(st.n)").font(T.label).foregroundStyle(C.gray).multilineTextAlignment(.trailing)
            }
            VStack(spacing: 0) {
                ForEach(Array(now.top.enumerated()), id: \.element.id) { i, c in
                    let me = c.id == cue.id
                    HStack(spacing: Space.inner) {
                        Text("\(i + 1)").font(T.value).foregroundStyle(C.gray).frame(width: 18)
                        Text(c.exp.text).font(me ? T.cardTitle : T.body).foregroundStyle(me ? C.text : C.text2).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(FaceClass(c.avg).color)
                    }
                    .padding(.vertical, Space.rowDense).padding(.horizontal, 10)
                    .background(me ? C.raised : .clear, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .cardStyle()
    }
}

/// "이번 연습 (· N회차)" + 연습 문장. 연습 중·연습 결과가 같은 틀이라 한 곳에서 (레오 11/30: 단계마다 글자 크기가 달랐음)
struct PracticeHeader: View {
    let label: String
    let text: String
    init(exp: PExp, problem: String? = nil) {
        label = ([problem].compactMap { $0 } + [exp.roundCount > 1 ? "이번 연습 · \(exp.roundCount)회차" : "이번 연습"]).joined(separator: " · ")
        text = exp.text
    }
    private init(label: String, text: String) { self.label = label; self.text = text }
    /// 자유 연습일 때
    static var free: PracticeHeader { PracticeHeader(label: "자유 연습", text: "정하지 않고 치는 중") }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(label).font(T.label).foregroundStyle(C.gray)
            Text(text).font(T.heading).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 새 실험: 질문이 제목, 최근 숫자 셋, 지난번 메모 제안, 입력, 시작 (+ 지난 실험 이어 쓰기)

/// 큰 숫자 한 칸 (라벨 위 작게, 숫자 아래 크게) — Strava·TrackMan
struct BigStat: View {
    let label: String
    let value: String
    var color: Color = C.text
    var sub: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(T.label).foregroundStyle(C.gray)
            Text(value).font(T.stat).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)   // 칸 폭 안에서 줄어들게 (큰 글자 설정에서 옆 칸과 겹쳤음)
            if let sub { Text(sub).font(T.tiny).foregroundStyle(C.gray).monospacedDigit() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 새 연습: 문제 고르기 + 큐 고르기/적기 한 화면 (레오 11/30 결정 23, 시안 docs/flow/screens_new_result.png)
struct NewExpView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    /// 고른 문제 (있는 문제 id). nil이면 아래 클럽 × 증상 또는 직접 적은 새 문제
    @State private var problemId: String?
    @State private var club = PProblem.clubs[0]
    @State private var miss = PProblem.misses[0]
    @State private var custom = ""
    @State private var showCustom = false
    /// 고른 큐 (있는 큐 id). nil이면 새 큐 글
    @State private var cueId: String?
    @State private var text = ""
    @State private var fromNote: PracticeStore.NextNote?
    @State private var empty = false
    @State private var ready = false

    var body: some View {
        let store = m.store
        let open = store.openProblems.sorted { last($0) > last($1) }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                // ① 문제
                VStack(alignment: .leading, spacing: Space.inner) {
                    Text("어떤 문제를 고칠까요?").font(T.title)
                    if !open.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.card) {
                                ForEach(open) { p in
                                    let on = problemId == p.id
                                    Button { choose(p) } label: {
                                        Text(p.title).font(T.labelBold)
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .foregroundStyle(on ? C.onText : C.text)
                                            .background(on ? C.text : C.card, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.card) {
                        Text(open.isEmpty ? "클럽과 증상" : "또는 새로").font(T.label).foregroundStyle(C.gray)
                        Toggles(items: PProblem.clubs.map { ($0, $0) }, sel: Binding(get: { club }, set: { club = $0; pickNew() }))
                        Toggles(items: PProblem.misses.map { ($0, $0) }, sel: Binding(get: { miss }, set: { miss = $0; pickNew() }))
                        if let p = store.problem(problemId), p.solved != nil {   // D12
                            Label("해결됨으로 표시한 문제예요 · 시작하면 다시 열려요", systemImage: "arrow.uturn.backward")
                                .font(T.sub).foregroundStyle(C.gray)
                                .accessibilityIdentifier("reopenNote")
                        }
                        if showCustom {
                            InputBox(placeholder: "문제 이름 직접 적기  예) 아이언 생크", text: $custom, lines: 1...2)
                                .onChange(of: custom) { _, _ in pickNew() }
                        } else {
                            Button("목록에 없으면 직접 적기") { showCustom = true; problemId = nil }.font(T.sub).foregroundStyle(C.link)
                        }
                    }
                }
                // ② 큐
                VStack(alignment: .leading, spacing: Space.inner) {
                    Text("이번엔 무엇에 집중해 볼까요?").font(T.title)   // 레오 11/30
                    if let pid = problemId {
                        let r = store.ranking(pid)
                        let list = r.top + r.waiting + r.records
                        if !list.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                                    if i > 0 { Divider().overlay(C.line) }
                                    Button { cueId = cueId == c.id ? nil : c.id; text = "" } label: {
                                        HStack(spacing: Space.inner) {
                                            Image(systemName: cueId == c.id ? "largecircle.fill.circle" : "circle").foregroundStyle(cueId == c.id ? C.text : C.line)
                                            Text(c.exp.text).font(T.body).foregroundStyle(C.text).multilineTextAlignment(.leading)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Text(store.rank(of: c.id, in: r).map { "\($0)위" } ?? (c.ranked ? "기록" : "\(c.n)/\(Ranking.minSwings)"))
                                                .font(T.label).foregroundStyle(C.gray)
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
                    if let nx = store.nextNote(for: problemId), text.isEmpty, cueId == nil {
                        NoteRow(icon: "text.quote", title: nx.text, sub: "\(Fmt.md(nx.day))에 적어 둔 다음에 해 볼 것") { text = nx.text; fromNote = nx }
                    }
                    InputBox(placeholder: empty ? "큐를 고르거나 한 가지만 적어 주세요" : "새 큐 적기  예) 임팩트 직전에 왼손 등을 덜 돌린다", text: $text)
                        .onChange(of: text) { _, t in if !t.isEmpty { cueId = nil } }
                }
                VStack(spacing: Space.inner) {
                    Button("시작") { start() }.buttonStyle(.big)
                    Button("정하지 않고 치기 · 자유 연습") {   // 자유 연습은 문제·큐 없이 (결정 4)
                        store.startFree()
                        path.removeLast()
                        path.append(.hit)
                    }
                    .buttonStyle(.bigGhost)
                }
            }
            .padding(Space.screen)
        }
        .navigationTitle("새 연습")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !ready else { return }
            ready = true
            // 문제 화면에서 왔으면 그 문제, 아니면 최근 문제
            if let p = m.store.problem(m.draftProblem) ?? open.first { choose(p) }
            m.draftProblem = nil
        }
    }

    private func last(_ p: PProblem) -> Double { m.store.cues(of: p.id).map(\.lastStart).max() ?? p.created }

    /// 있는 문제를 고르면 아래 클럽·증상도 그 문제로 맞춤
    private func choose(_ p: PProblem) {
        problemId = p.id; cueId = nil
        if p.custom == nil { club = p.club; miss = p.miss; showCustom = false } else { showCustom = true; custom = p.custom ?? "" }
    }

    /// 클럽 × 증상(또는 직접 적은 이름)이 있는 문제면 그걸, 아니면 새 문제로
    private func pickNew() {
        let title = showCustom && !custom.trimmingCharacters(in: .whitespaces).isEmpty ? custom.trimmingCharacters(in: .whitespaces) : club + " · " + miss
        problemId = m.store.data.problems.first { $0.title == title }?.id
        cueId = nil
    }

    private func start() {
        let store = m.store
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (cueId.flatMap(store.exp) != nil) || !t.isEmpty else { empty = true; return }
        // 해결된 문제로 연습하면 다시 연다 (다시 생겼다는 뜻, D12)
        if let p = store.problem(problemId), p.solved != nil { store.setSolved(p.id, false) }
        if let id = cueId, store.exp(id) != nil {
            if store.activeExp?.id == id || store.resumeExp(id) { path.removeLast(); path.append(.hit) }   // 고른 큐로 새 회차
            return
        }
        guard !t.isEmpty else { empty = true; return }
        let pid = problemId ?? store.addProblem(club: club, miss: miss, custom: showCustom ? custom : nil)
        let note = fromNote?.text == t ? fromNote : nil   // 제안을 고친 뒤 시작해도 제안은 쓴 것으로
        store.createExp(text: t, parent: nil, fromDay: note?.cue == nil ? note?.day : nil, problem: pid, fromCue: note?.cue)
        path.removeLast()
        path.append(.hit)
    }
}

// MARK: - 치는 중: 방금 페이스는? → 큰 숫자 (빈도 설정에 따라 숨김·묶음·범위 밖만)

struct HitView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var sheet: SwingSheet?

    var body: some View {
        let store = m.store, link = m.link
        let e = store.activeExp
        let sess = store.sessionSwings
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                if let e {
                    PracticeHeader(exp: e, problem: store.problem(e.problem)?.title)
                } else {
                    PracticeHeader.free   // 자유 연습도 같은 자리에 머리 (11/30)
                }
                if !link.headReady {   // 센서 끊김·보정 필요: 누르면 바로 다시 연결 / 보정 (탭 구조라 "홈에서"는 뺌, 12/1)
                    NoteRow(icon: link.connected ? "scope" : "dot.radiowaves.left.and.right",
                            title: link.connected ? "보정이 필요해요" : (link.conn == .off ? "센서가 연결되지 않았어요" : "센서 연결 중…"),
                            // 끊긴 이유(못 찾음 · 블루투스 꺼짐 · 끊어짐)가 있으면 그대로, 없으면 할 일만 (한 번도 연결 안 했는데 "끊겼어요"라고 하지 않게)
                            sub: link.connected ? "세 동작, 약 15초" : (link.conn == .off ? (link.message.isEmpty || link.message == "연결을 끊었습니다" ? "눌러서 연결" : link.message) : "잠시만요"), tint: C.gold) {
                        if link.connected { path.append(.calibration) } else if link.conn == .off { m.connectTapped() }
                    }
                }
                main.frame(maxWidth: .infinity)   // 위에서부터 차례로 (임의 여백 없이, 11/30 간격 규칙)
                if e != nil {
                    Button("연습 마치기") { path.append(.confirm) }.buttonStyle(.big)
                } else {
                    Button("연습 마치기") { store.endFree(); m.homeFocus = "free" + PracticeStore.today; path = [] }.buttonStyle(.big)
                }
                // 이번 스윙: 홈 스윙 목록과 같은 모양, 줄을 누르면 스윙 3D (11/30)
                if !sess.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SwingRows(list: sess, onSwing: { l, i in sheet = SwingSheet(list: l, index: i) }, limit: 5)
                        // 예측을 기다리는 방금 스윙은 빼고, 진짜 가린 결과가 있을 때만
                        let waiting = store.hit.step == .predict || store.hit.step == .conf ? store.hit.id : nil
                        if sess.contains(where: { store.masked($0) && $0.id != waiting }) {
                            Label("가린 결과는 연습을 마치면 보여요", systemImage: "eye.slash").font(T.label).foregroundStyle(C.gray)
                        }
                    }
                    .cardStyle()
                }
            }
            .padding(Space.screen)
        }
        .navigationTitle(e != nil ? "연습 중" : "자유 연습")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet) { item in SwingSheetView(item: item) { sheet = nil } }
        .onAppear { store.inHit = true; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { store.inHit = false; UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: store.hit) { old, new in
            guard new.step == .result, old.step != .result else { return }
            if new.out == .alert {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                AudioServicesPlaySystemSound(1057)
            } else {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    @ViewBuilder private var main: some View {
        let store = m.store
        let hit = store.hit
        if let s = store.swing(hit.id), hit.step != .wait {
            if hit.step == .predict || hit.step == .conf {
                VStack(spacing: Space.inner) {
                    Text("방금 페이스는?").font(T.title)
                    HStack(spacing: 10) {
                        ForEach(FaceClass.allCases, id: \.self) { d in
                            Button { store.predict(d) } label: {
                                Text(d.name).font(T.heading).foregroundStyle(d.color)
                                    .frame(maxWidth: .infinity).frame(height: 92)
                                    .background(d.color.opacity(hit.dir == d ? 0.32 : 0.12), in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if hit.step == .conf {
                        Text("얼마나 확실해요?").font(T.body).foregroundStyle(C.gray)
                        HStack(spacing: 10) {
                            ForEach([("sure", "확실"), ("unsure", "애매")], id: \.0) { c in
                                Button(c.1) { store.confirmConf(c.0) }.buttonStyle(.bigGhost)
                            }
                        }
                    }
                }
            } else {
                ResultView(s: s, out: hit.out ?? .shown)
            }
        } else {
            VStack(spacing: Space.inner) {
                Image(systemName: "figure.golf").font(.system(size: 52, weight: .light)).foregroundStyle(C.gray)
                // 센서가 준비 안 됐으면 "스윙하세요" 대신 무엇을 기다리는지 (위 안내 줄과 같이)
                Text(m.link.headReady ? "스윙하세요" : "센서가 준비되면 시작해요").font(T.heading).foregroundStyle(C.gray)
                if m.simOn && m.link.headReady {
                    Button("데모 스윙") { m.sim?.swing() }.buttonStyle(PillButtonStyle())
                }
            }
        }
    }
}

/// 결과 카드 한 틀 (D7): 공개 방식 칩 → 큰 자리(높이 고정) → 판정 줄 → 예측 줄 → 자세히. 방식이 바뀌어도 화면이 안 흔들림
struct ResultView: View {
    @Environment(AppModel.self) private var m
    let s: PSwing
    let out: Reveal
    private static let mainHeight: CGFloat = 88

    var body: some View {
        let store = m.store
        let k = FaceClass(s.imp)
        let five = Array(store.sessionSwings.suffix(5))
        let fiveMean = five.imps.mean
        VStack(spacing: Space.inner) {
            // 1. 공개 방식 칩 (결과 보여주기 설정이 지금 무엇을 했는지)
            HStack(spacing: 6) {
                Image(systemName: chipIcon)
                Text(chipText(store))
            }
            .font(T.labelBold).foregroundStyle(C.gray)
            .padding(.horizontal, 10).frame(height: 26)
            .background(C.card, in: Capsule())
            // 2. 큰 자리 (높이 고정)
            Group {
                switch out {
                case .shown, .alert:
                    Text(Fmt.deg(s.imp)).font(T.hero).foregroundStyle(k.color).minimumScaleFactor(0.5).lineLimit(1)
                case .hidden:
                    Image(systemName: "eye.slash").font(.system(size: 52, weight: .light)).foregroundStyle(C.gray)
                case .quiet:
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(C.green)
                case .bundle:
                    Text(fiveMean.isFinite ? Fmt.deg(fiveMean) : "—").font(T.hero).foregroundStyle(fiveMean.isFinite ? FaceClass(fiveMean).color : C.gray)
                        .minimumScaleFactor(0.5).lineLimit(1)
                }
            }
            .frame(height: Self.mainHeight)
            // 3. 판정 줄
            Group {
                switch out {
                case .shown, .alert: HStack(spacing: 6) { if out == .alert { Image(systemName: "bell.fill") }; Text(k.name) }.foregroundStyle(k.color)
                case .hidden: Text("결과 숨김").foregroundStyle(C.text)
                case .quiet: Text("±\(Fmt.int(store.data.set.range))° 안").foregroundStyle(C.green)
                case .bundle: Text("최근 \(five.count)번 평균").foregroundStyle(C.text)
                }
            }
            .font(T.heading)
            // 4. 예측 줄 — 숨긴 결과는 맞았는지 말하면 결과가 드러나서 "무엇을 예측했나"만
            if out == .hidden {
                if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
                    (Text("예측 ") + Text(p.name).foregroundColor(p.color) + Text(" 기록")).font(T.cardTitle).foregroundStyle(C.gray)
                }
            } else {
                predLine(k)
            }
            // 5. 자세히
            switch out {
            case .shown, .alert:
                let base = store.baseSwing.flatMap { $0.id != s.id ? $0 : nil }
                if let base {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.fill").font(T.label)
                        Text("기준 대비")
                        Text(Fmt.deg(s.imp - base.imp)).font(T.value).foregroundStyle(C.text)
                    }
                    .font(T.body).foregroundStyle(C.gray)
                }
                // 스윙 3D의 곡선과 같은 그림 (11/30). 기준 스윙이 있으면 점선으로 겹침
                if let f = store.film(of: s) {
                    OpenCurve(film: f, pos: Double(f.impact?.i ?? f.samples.count - 1), base: base.flatMap { store.film(of: $0) }, title: "열림 곡선 · 임팩트 " + Fmt.deg(s.imp))
                }
            case .bundle:
                DotsChart(vals: five.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp) },
                          means: [DotMean(from: 0, to: max(0, five.count - 1), v: fiveMean)], height: 140)
            case .hidden, .quiet:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var chipIcon: String {
        switch out { case .shown: "eye"; case .hidden: "eye.slash"; case .quiet: "speaker.slash"; case .alert: "bell"; case .bundle: "square.stack" }
    }

    private func chipText(_ store: PracticeStore) -> String {
        switch out {
        case .shown: return store.fbLabel
        case .hidden: return store.fbLabel
        case .quiet: return "범위 안이라 조용히"
        case .alert: return "범위 밖이라 알림"
        case .bundle: return "5번마다 모아서 공개"
        }
    }

    @ViewBuilder private func predLine(_ k: FaceClass) -> some View {
        if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
            if p == k {
                Label("예측 적중", systemImage: "checkmark.circle.fill").font(T.cardTitle).foregroundStyle(C.green)
            } else {
                Label { Text("예측 ") + Text(p.name).foregroundColor(p.color) } icon: { Image(systemName: "xmark.circle") }
                    .font(T.cardTitle).foregroundStyle(C.gray)
            }
        }
    }
}

// MARK: - 실험 결과: 전 → 후 숫자 셋, 점 그래프, 판단·느낀 점

struct ConfirmView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var stars = 0          // 판단 대신 별점 (레오 11/30 결정 11)
    @State private var memo = ""
    @State private var sheet: SwingSheet?
    @State private var next = ""

    var body: some View {
        let store = m.store
        ScrollView {
            if let e = store.activeExp {
                // 이번 회차 vs (다시 한 실험이면) 지난 회차들, (처음이면) 실험 전 20번
                let all = store.swings(ofExp: e.id)
                let during = all.filter { $0.t >= e.roundStart }
                let again = e.roundCount > 1
                let before = again ? all.filter { $0.t < e.roundStart } : Array(store.data.swings.filter { $0.t < e.start }.suffix(PracticeStore.recent))
                let nb = before.count
                let vals = before.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, dim: true) }
                    + during.enumerated().map { DotVal(id: nb + $0.offset, v: $0.element.imp) }
                var groups: [DotGroup] = [], means: [DotMean] = []
                let _ = {
                    if nb > 0 { groups.append(DotGroup(from: 0, to: nb - 1, label: again ? "지난 회차 \(nb)번" : "전 \(nb)번")); means.append(DotMean(from: 0, to: nb - 1, v: before.imps.mean)) }
                    if !during.isEmpty {
                        groups.append(DotGroup(from: nb, to: vals.count - 1, label: again ? "\(e.roundCount)회차 \(during.count)번" : "이번 \(during.count)번"))
                        means.append(DotMean(from: nb, to: vals.count - 1, v: during.imps.mean))
                    }
                }()
                VStack(alignment: .leading, spacing: Space.section) {
                    PracticeHeader(exp: e, problem: store.problem(e.problem)?.title)
                    if during.isEmpty {
                        // 스윙 없이 마침: 빈 큐·빈 회차를 남기지 않음 (D17)
                        VStack(alignment: .leading, spacing: Space.tight) {
                            Text("이번엔 스윙이 없어요").font(T.title)
                            Text(all.isEmpty ? "이 큐는 저장하지 않고 닫아요." : "이번 회차는 기록하지 않고, 지난 회차는 그대로 둬요.")
                                .font(T.sub).foregroundStyle(C.gray)
                        }
                        VStack(spacing: Space.inner) {
                            Button("기록 없이 닫기") {
                                let pid = store.dropEmptyRound()
                                path = pid.map { [.problem($0)] } ?? []
                            }
                            .buttonStyle(.big)
                            Button("계속 치기") { path.removeLast() }.buttonStyle(.bigGhost)
                        }
                    } else {
                    if let pid = e.problem { RankChange(cue: e, problem: pid, round: Set(during.map(\.id))) }
                    if !during.isEmpty {
                        let md = during.imps.mean
                        HStack(spacing: 0) {
                            BigStat(label: "평균", value: Fmt.deg(md), color: FaceClass(md).color, sub: nb > 0 ? (again ? "지난 " : "전 ") + Fmt.deg(before.imps.mean) : nil)
                            // 홈 카드와 같은 세 칸: 평균 / 스퀘어(±2° 안) / 예측 적중 (11/30 통일)
                            let sq = { (l: [PSwing]) in "\(l.imps.filter { abs($0) <= 2 }.count)/\(l.count)" }
                            BigStat(label: "스퀘어", value: sq(during), color: C.green, sub: nb > 0 ? (again ? "지난 " : "전 ") + sq(before) : nil)
                            BigStat(label: "예측 적중", value: Fmt.pct(during.predAccuracy), sub: nb > 0 ? (again ? "지난 " : "전 ") + Fmt.pct(before.predAccuracy) : nil)
                        }
                        .cardStyle()
                    }
                    VStack(alignment: .leading, spacing: Space.card) {
                        SectionHeader("스윙별 페이스 각도 (임팩트)", trailing: "가로선 = 평균")
                        // 점을 누르면 그 스윙 3D (11/30)
                        DotsChart(vals: vals, groups: groups, means: means, height: 180,
                                  onSelect: { i in let l = before + during; if i < l.count { sheet = SwingSheet(list: l, index: i) } })
                    }
                    // 이 큐, 어땠나요? 별점 + 느낌 메모 (판단 대신, 결정 7·11). 나중에 문제 화면에서도 고칠 수 있음
                    VStack(alignment: .leading, spacing: Space.inner) {
                        Text("이 큐, 어땠나요?").font(T.title)
                        Stars(n: stars, size: 30) { stars = $0 }
                        InputBox(placeholder: "느낌 메모", text: $memo)
                    }
                    // 일지 화면을 없애며 여기로 옮김: 새 연습 화면 제안으로 이어짐 (레오 11/30)
                    VStack(alignment: .leading, spacing: Space.inner) {
                        Text("다음에 해 볼 것").font(T.title)
                        InputBox(placeholder: "다음 연습에서 확인할 것", text: $next)
                    }
                    Button("저장") {
                        store.finishExp(verdict: nil, memo: memo)
                        store.setStars(e.id, stars == 0 ? nil : stars)
                        store.setCueNext(e.id, next)   // 큐에 저장 (D14)
                        if let pid = e.problem {
                            path = [.problem(pid)]   // 그 문제 화면으로 (흐름도)
                        } else {
                            m.homeFocus = e.id
                            path = []
                        }
                    }
                    .buttonStyle(.big)
                    }
                }
                .padding(Space.screen)
                .onAppear {
                    if next.isEmpty { next = e.next ?? "" }   // 이 큐에 전에 적은 것 (다른 연습 것을 가져오지 않음)
                    if memo.isEmpty { memo = e.memo }
                    if stars == 0 { stars = e.stars ?? 0 }   // 다시 한 큐는 지난 별점을 미리 채움
                }
            } else {
                Text("진행 중인 연습이 없어요").foregroundStyle(C.gray).padding(30)
            }
        }
        .navigationTitle("연습 결과")
        .sheet(item: $sheet) { item in SwingSheetView(item: item) { sheet = nil } }
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 일지: 실험(또는 자유 연습)마다 문장 + 그 스윙들(칩), 누르면 3D 시트 · 그날 점 흐름 · 다음에 해 볼 것
// 레오 결정 (11/29): 시안 A(시트) + C(스윙 줄)를 합침. 실험 문장을 맨 위에, 그 밑에 스윙을 쭉 나열

// MARK: - 스윙 목록 (④ R1 + 필터, ⑤ 곡선 겹치기, 📌 기준)

