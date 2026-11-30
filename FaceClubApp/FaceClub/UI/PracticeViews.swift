import AudioToolbox
import SwiftUI

/// "이번 연습 (· N회차)" + 연습 문장. 연습 중·연습 결과가 같은 틀이라 한 곳에서 (레오 11/30: 단계마다 글자 크기가 달랐음)
struct PracticeHeader: View {
    let label: String
    let text: String
    init(exp: PExp) { label = exp.roundCount > 1 ? "이번 연습 · \(exp.roundCount)회차" : "이번 연습"; text = exp.text }
    private init(label: String, text: String) { self.label = label; self.text = text }
    /// 자유 연습일 때
    static var free: PracticeHeader { PracticeHeader(label: "자유 연습", text: "정하지 않고 치는 중") }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(C.gray)
            Text(text).font(.title3.weight(.bold)).multilineTextAlignment(.leading)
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
            Text(label).font(.caption).foregroundStyle(C.gray)
            Text(value).font(.num(24, .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            if let sub { Text(sub).font(.caption2).foregroundStyle(C.gray).monospacedDigit() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NewExpView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var text = ""
    @State private var fromDay: String?
    @State private var showPast = false
    @State private var empty = false

    var body: some View {
        let store = m.store
        let rec = Array(store.data.swings.suffix(PracticeStore.recent))
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("무엇을 바꿔 볼까요?").font(.title2.weight(.bold))
                if rec.count >= 3 {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("최근 \(rec.count)번")
                        StatRow(list: rec).cardStyle()   // 홈·연습 결과와 같은 세 칸 (11/30 통일)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    if let nx = store.lastNext, text.isEmpty {
                        NoteRow(icon: "text.quote", title: nx.text, sub: "\(Fmt.md(nx.day))에 적어 둔 다음에 해 볼 것") { text = nx.text; fromDay = nx.day }
                    }
                    InputBox(placeholder: empty ? "한 가지만 적어 주세요" : "예) 임팩트 직전에 왼손 등을 덜 돌린다", text: $text)
                }
                Button("시작") {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { empty = true; return }
                    store.createExp(text: t, parent: nil, fromDay: fromDay)   // 실험은 한 단계 (위아래 연결 안 만듦)
                    path.removeLast()
                    path.append(.hit)
                }
                .buttonStyle(.big)
                // 홈 버튼을 하나로 합치며 자유 연습은 여기서 (레오 11/30)
                Button("정하지 않고 치기 · 자유 연습") {
                    store.startFree()
                    path.removeLast()
                    path.append(.hit)
                }
                .buttonStyle(.bigGhost)

                let past = Array(store.data.exps.filter { $0.ended != nil }.suffix(8).reversed())
                if !past.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        MoreRow(closed: "지난 연습 가져오기", open: $showPast)
                        if showPast {
                            VStack(spacing: 0) {
                                ForEach(Array(past.enumerated()), id: \.element.id) { k, e in
                                    if k > 0 { Divider().overlay(C.line).padding(.leading, 16) }
                                    Button { text = e.text } label: { PastExpRow(exp: e) }.buttonStyle(.plain)
                                }
                            }
                            .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("새 연습")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PastExpRow: View {
    @Environment(AppModel.self) private var m
    let exp: PExp
    var body: some View {
        let n = m.store.swings(ofExp: exp.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(exp.text).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                VerdictBadge(exp: exp)
            }
            HStack(spacing: 14) {
                Text(Fmt.md(PracticeStore.day(exp.start))).font(.caption).foregroundStyle(C.gray)
                if !n.isEmpty { Stat(label: "평균", value: Fmt.deg(n.imps.mean), color: FaceClass(n.imps.mean).color) }
                Stat(label: "스윙", value: "\(n.count)")
            }
            if !exp.memo.isEmpty { Text(exp.memo).font(.caption).foregroundStyle(C.text2).lineLimit(2) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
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
            VStack(alignment: .leading, spacing: 16) {
                if let e {
                    PracticeHeader(exp: e)
                } else {
                    PracticeHeader.free   // 자유 연습도 같은 자리에 머리 (11/30)
                }
                if !link.headReady {
                    NoteRow(icon: link.connected ? "scope" : "dot.radiowaves.left.and.right",
                            title: link.connected ? "보정이 필요해요" : "센서가 연결되지 않았어요",
                            sub: link.connected ? "세 동작, 약 15초" : "홈에서 연결하세요", tint: C.gold) {
                        if link.connected { path.append(.calibration) }
                    }
                }
                main.frame(maxWidth: .infinity, minHeight: 300)
                // 이번 스윙: 홈 스윙 목록과 같은 모양, 줄을 누르면 스윙 3D (11/30)
                if !sess.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SwingRows(list: sess, onSwing: { l, i in sheet = SwingSheet(list: l, index: i) }, limit: 5)
                        // 예측을 기다리는 방금 스윙은 빼고, 진짜 가린 결과가 있을 때만
                        let waiting = store.hit.step == .predict || store.hit.step == .conf ? store.hit.id : nil
                        if sess.contains(where: { store.masked($0) && $0.id != waiting }) {
                            Label("가린 결과는 연습을 마치면 보여요", systemImage: "eye.slash").font(.caption).foregroundStyle(C.gray)
                        }
                    }
                    .cardStyle()
                }
            }
            .padding(16)
            .padding(.bottom, 80)
        }
        .navigationTitle(e != nil ? "연습 중" : "자유 연습")
        .navigationBarTitleDisplayMode(.inline)
        // 연습 마치기는 화면 아래 고정 (내용 높이와 상관없이 같은 자리, 11/30)
        .safeAreaInset(edge: .bottom) {
            Group {
                if e != nil {
                    Button("연습 마치기") { path.append(.confirm) }.buttonStyle(.big)
                } else {
                    Button("연습 마치기") { store.endFree(); m.homeFocus = "free" + PracticeStore.today; path = [] }.buttonStyle(.big)
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
            .background(LinearGradient(colors: [C.bg.opacity(0), C.bg, C.bg], startPoint: .top, endPoint: .bottom))
        }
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
                VStack(spacing: 16) {
                    Text("방금 페이스는?").font(.title2.weight(.bold)).padding(.top, 24)
                    HStack(spacing: 10) {
                        ForEach(FaceClass.allCases, id: \.self) { d in
                            Button { store.predict(d) } label: {
                                Text(d.name).font(.title3.weight(.bold)).foregroundStyle(d.color)
                                    .frame(maxWidth: .infinity).frame(height: 92)
                                    .background(d.color.opacity(hit.dir == d ? 0.32 : 0.12), in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if hit.step == .conf {
                        Text("얼마나 확실해요?").font(.subheadline).foregroundStyle(C.gray).padding(.top, 4)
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
            VStack(spacing: 14) {
                Image(systemName: "figure.golf").font(.system(size: 52, weight: .light)).foregroundStyle(C.gray).padding(.top, 56)
                Text("스윙하세요").font(.title3.weight(.semibold)).foregroundStyle(C.gray)
                if m.simOn {
                    Button("데모 스윙") { m.sim?.swing() }.buttonStyle(PillButtonStyle())
                }
            }
        }
    }
}

struct ResultView: View {
    @Environment(AppModel.self) private var m
    let s: PSwing
    let out: Reveal

    var body: some View {
        let store = m.store
        let k = FaceClass(s.imp)
        VStack(spacing: 10) {
            switch out {
            case .hidden:
                Image(systemName: "eye.slash").font(.system(size: 48, weight: .light)).foregroundStyle(C.gray).padding(.top, 36)
                Text("결과 숨김").font(.title3.weight(.semibold))
                if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
                    (Text("예측 ") + Text(p.name).foregroundColor(p.color) + Text(" 기록")).font(.subheadline).foregroundStyle(C.gray)
                }
                Text(store.fbLabel).font(.caption).foregroundStyle(C.gray).padding(.top, 8)
            case .quiet:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(C.green).padding(.top, 36)
                Text("±\(Fmt.int(store.data.set.range))° 안").font(.title3.weight(.semibold)).foregroundStyle(C.green)
                predLine(k)
            case .bundle:
                let five = Array(store.sessionSwings.suffix(5))
                let mean = five.imps.mean
                SectionHeader("최근 5번", trailing: "평균 " + Fmt.deg(mean)).padding(.top, 12)
                DotsChart(vals: five.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp) },
                          means: [DotMean(from: 0, to: five.count - 1, v: mean)], height: 140)
            case .shown, .alert:
                Text(Fmt.deg(s.imp)).font(.num(88, .heavy)).foregroundStyle(k.color)
                    .padding(.top, 20).minimumScaleFactor(0.5).lineLimit(1)
                HStack(spacing: 6) {
                    if out == .alert { Image(systemName: "bell.fill") }
                    Text(k.name)
                }
                .font(.title2.weight(.bold)).foregroundStyle(k.color)
                predLine(k)
                let base = store.baseSwing.flatMap { $0.id != s.id ? $0 : nil }
                if let base {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.fill").font(.caption)
                        Text("기준 대비")
                        Text(Fmt.deg(s.imp - base.imp)).font(.num(15, .semibold)).foregroundStyle(C.text)
                    }
                    .font(.subheadline).foregroundStyle(C.gray).padding(.top, 20)
                }
                // 스윙 3D의 곡선과 같은 그림 (11/30). 기준 스윙이 있으면 점선으로 겹침
                if let f = store.film(of: s) {
                    OpenCurve(film: f, pos: Double(f.impact?.i ?? f.samples.count - 1), base: base.flatMap { store.film(of: $0) }, title: "열림 곡선 · 임팩트 " + Fmt.deg(s.imp))
                        .padding(.top, base == nil ? 20 : 4)
                }
            }
        }
    }

    @ViewBuilder private func predLine(_ k: FaceClass) -> some View {
        if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
            if p == k {
                Label("예측 적중", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(C.green)
            } else {
                Label { Text("예측 ") + Text(p.name).foregroundColor(p.color) } icon: { Image(systemName: "xmark.circle") }
                    .font(.headline).foregroundStyle(C.gray)
            }
        }
    }
}

// MARK: - 실험 결과: 전 → 후 숫자 셋, 점 그래프, 판단·느낀 점

struct ConfirmView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var verdict: Verdict?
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
                VStack(alignment: .leading, spacing: 24) {
                    PracticeHeader(exp: e)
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
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("스윙별 페이스 각도 (임팩트)", trailing: "가로선 = 평균")
                        // 점을 누르면 그 스윙 3D (11/30)
                        DotsChart(vals: vals, groups: groups, means: means, height: 180,
                                  onSelect: { i in let l = before + during; if i < l.count { sheet = SwingSheet(list: l, index: i) } })
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("어땠나요?").font(.headline)
                        HStack(spacing: 8) {
                            ForEach(Verdict.allCases, id: \.self) { v in
                                Button(v.name) { verdict = verdict == v ? nil : v }
                                    .buttonStyle(BigButtonStyle(color: verdict == v ? C.text : C.raised, fg: verdict == v ? C.onText : C.text))
                            }
                        }
                        InputBox(placeholder: "느낀 점", text: $memo)
                    }
                    // 일지 화면을 없애며 여기로 옮김: 새 실험 화면 제안으로 이어짐 (레오 11/30)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("다음에 해 볼 것").font(.headline)
                        InputBox(placeholder: "다음 연습에서 확인할 것", text: $next)
                    }
                    Button("저장") {
                        store.finishExp(verdict: verdict, memo: memo)
                        if !next.trimmingCharacters(in: .whitespaces).isEmpty || store.data.days[PracticeStore.today]?.next != nil {
                            store.setNext(day: PracticeStore.today, next)
                        }
                        m.homeFocus = e.id   // 홈으로 가서 이 실험 카드를 펼침
                        path = []
                    }
                    .buttonStyle(.big)
                }
                .padding(16)
                .onAppear {
                    if next.isEmpty { next = store.data.days[PracticeStore.today]?.next ?? "" }
                    if memo.isEmpty { memo = e.memo }
                    if verdict == nil { verdict = Verdict(rawValue: e.verdict ?? "") }   // 다시 한 실험은 지난 판단을 미리 채움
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

