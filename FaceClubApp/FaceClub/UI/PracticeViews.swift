import AudioToolbox
import SwiftUI

// MARK: - 새 실험: 질문이 제목, 최근 숫자 셋, 지난번 메모 제안, 입력, 시작 (+ 지난 실험 이어 쓰기)

/// 큰 숫자 한 칸 (라벨 위 작게, 숫자 아래 크게) — Strava·TrackMan
struct BigStat: View {
    let label: String
    let value: String
    var color: Color = .white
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
                        HStack(spacing: 0) {
                            BigStat(label: "평균", value: Fmt.deg(rec.imps.mean), color: FaceClass(rec.imps.mean).color)
                            BigStat(label: "흩어짐", value: "±" + String(format: "%.1f°", rec.imps.sd))
                            BigStat(label: "예측 적중", value: Fmt.pct(rec.predAccuracy))
                        }
                        .cardStyle()
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    if let nx = store.lastNext, text.isEmpty {
                        NoteRow(icon: "text.quote", title: nx.text, sub: "\(Fmt.md(nx.day)) 일지에 적어 둔 것") { text = nx.text; fromDay = nx.day }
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

                let past = Array(store.data.exps.filter { $0.ended != nil }.suffix(8).reversed())
                if !past.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        MoreRow(closed: "지난 실험 문장 가져오기", open: $showPast)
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
        .navigationTitle("새 실험")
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
    @State private var showList = false

    var body: some View {
        let store = m.store, link = m.link
        let e = store.activeExp
        let sess = store.sessionSwings
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let e {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("이번 실험").font(.caption).foregroundStyle(C.gray)
                        Text(e.text).font(.headline)
                    }
                }
                if !link.headReady {
                    NoteRow(icon: link.connected ? "scope" : "dot.radiowaves.left.and.right",
                            title: link.connected ? "보정이 필요해요" : "센서가 연결되지 않았어요",
                            sub: link.connected ? "세 동작, 약 15초" : "홈에서 연결하세요", tint: C.gold) {
                        if link.connected { path.append(.calibration) }
                    }
                }
                main.frame(maxWidth: .infinity, minHeight: 300)
                if e != nil {
                    Button("실험 마치기") { path.append(.confirm) }.buttonStyle(.big)
                } else {
                    Button("연습 마치기") { store.endFree(); path = [.journal(PracticeStore.today)] }.buttonStyle(.big)
                }
                if !sess.isEmpty {
                    MoreRow(closed: "이번 스윙 \(sess.count)", open: $showList)
                    if showList {
                        if sess.contains(where: store.masked) {
                            Label("가린 결과는 " + (e != nil ? "실험을 마치면" : "연습을 마치면") + " 보여요", systemImage: "eye.slash").font(.caption).foregroundStyle(C.gray)
                        }
                        SwingListView(list: sess)
                        if link.lastFilm != nil, let last = sess.last, !store.masked(last) {
                            Button("마지막 스윙 3D") { path.append(.view3d) }.buttonStyle(.bigGhost)
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(e != nil ? "실험 중" : "자유 연습")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Text("\(sess.count)번").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(C.gray) } }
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
                if let base = store.baseSwing, base.id != s.id {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.fill").font(.caption)
                        Text("기준 대비")
                        Text(Fmt.deg(s.imp - base.imp)).font(.num(15, .semibold)).foregroundStyle(.white)
                    }
                    .font(.subheadline).foregroundStyle(C.gray).padding(.top, 20)
                    CurveChart(lines: [CurveLine(id: "b", curve: base.curve, ti: base.ti, color: Color(hex: 0x8E8E93), dashed: true),
                                       CurveLine(id: "s", curve: s.curve, ti: s.ti, color: .white)], height: 110)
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
                        groups.append(DotGroup(from: nb, to: vals.count - 1, label: again ? "\(e.roundCount)회차 \(during.count)번" : "실험 \(during.count)번"))
                        means.append(DotMean(from: nb, to: vals.count - 1, v: during.imps.mean))
                    }
                }()
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(again ? "이번 실험 · \(e.roundCount)회차" : "이번 실험").font(.caption).foregroundStyle(C.gray)
                        Text(e.text).font(.title3.weight(.bold))
                    }
                    if !during.isEmpty {
                        let md = during.imps.mean
                        HStack(spacing: 0) {
                            BigStat(label: "평균", value: Fmt.deg(md), color: FaceClass(md).color, sub: nb > 0 ? (again ? "지난 " : "전 ") + Fmt.deg(before.imps.mean) : nil)
                            BigStat(label: "흩어짐", value: "±" + String(format: "%.1f°", during.imps.sd), sub: nb > 1 ? (again ? "지난 ±" : "전 ±") + String(format: "%.1f°", before.imps.sd) : nil)
                            BigStat(label: "예측 적중", value: Fmt.pct(during.predAccuracy), sub: nb > 0 ? (again ? "지난 " : "전 ") + Fmt.pct(before.predAccuracy) : nil)
                        }
                        .cardStyle()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("스윙별 페이스 각도 (임팩트)", trailing: "흰 선 = 평균")
                        // 점을 누르면 그 스윙 3D (11/30)
                        DotsChart(vals: vals, groups: groups, means: means, height: 180,
                                  onSelect: { i in let l = before + during; if i < l.count { sheet = SwingSheet(list: l, index: i) } })
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("어땠나요?").font(.headline)
                        HStack(spacing: 8) {
                            ForEach(Verdict.allCases, id: \.self) { v in
                                Button(v.name) { verdict = verdict == v ? nil : v }
                                    .buttonStyle(BigButtonStyle(color: verdict == v ? .white : C.raised, fg: verdict == v ? .black : .white))
                            }
                        }
                        InputBox(placeholder: "느낀 점", text: $memo)
                    }
                    Button("저장") {
                        store.finishExp(verdict: verdict, memo: memo)
                        path = [.journal(PracticeStore.today)]
                    }
                    .buttonStyle(.big)
                }
                .padding(16)
                .onAppear {
                    if memo.isEmpty { memo = e.memo }
                    if verdict == nil { verdict = Verdict(rawValue: e.verdict ?? "") }   // 다시 한 실험은 지난 판단을 미리 채움
                }
            } else {
                Text("진행 중인 실험이 없어요").foregroundStyle(C.gray).padding(30)
            }
        }
        .navigationTitle("실험 결과")
        .sheet(item: $sheet) { item in SwingSheetView(item: item) { sheet = nil } }
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 일지: 실험(또는 자유 연습)마다 문장 + 그 스윙들(칩), 누르면 3D 시트 · 그날 점 흐름 · 다음에 해 볼 것
// 레오 결정 (11/29): 시안 A(시트) + C(스윙 줄)를 합침. 실험 문장을 맨 위에, 그 밑에 스윙을 쭉 나열

struct JournalView: View {
    @Environment(AppModel.self) private var m
    let day: String
    @Binding var path: [Route]
    @State private var next = ""
    @State private var showSwings = false
    @State private var sel: Int?
    @State private var sheetOpen = false

    var body: some View {
        let store = m.store
        let list = store.swings(onDay: day)
        let visible = list.filter { !store.masked($0) }.imps
        // 그날의 묶음: 실험별 + 자유 연습 (순서대로)
        var groups: [(key: String, from: Int, to: Int)] = []
        for (i, s) in list.enumerated() {
            let key = s.exp ?? "free"
            if let last = groups.last, last.key == key { groups[groups.count - 1].to = i } else { groups.append((key, i, i)) }
        }
        var exps: [String] = []
        for g in groups where g.key != "free" && !exps.contains(g.key) { exps.append(g.key) }
        let selIndex = Binding<Int>(get: { min(sel ?? 0, max(0, list.count - 1)) }, set: { sel = $0 })
        func open(_ i: Int) { sel = i; sheetOpen = true }

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if list.isEmpty {
                    Text("이날은 기록이 없어요").foregroundStyle(C.gray).frame(maxWidth: .infinity).padding(.vertical, 30)
                } else {
                    HStack(spacing: 0) {
                        BigStat(label: "스윙", value: "\(list.count)")
                        BigStat(label: "평균", value: visible.isEmpty ? "—" : Fmt.deg(visible.mean), color: visible.isEmpty ? .white : FaceClass(visible.mean).color)
                        BigStat(label: "예측 적중", value: Fmt.pct(list.filter { !store.masked($0) }.predAccuracy))
                    }
                    .cardStyle()
                }
                if JournalDebug.kind == "j3" {
                    j3Body(list, groups)
                } else {
                // 실험이 맨 위, 자유 연습은 아래 (레오 11/29). 칩 번호는 그날 순서 그대로
                ForEach(Array((groups.filter { $0.key != "free" } + groups.filter { $0.key == "free" }).enumerated()), id: \.offset) { _, g in
                    let sw = Array(list[g.from...g.to])
                    if JournalDebug.kind == "j2" {
                        j2Card(g.key, sw, from: g.from, open: open)
                    } else {
                    VStack(alignment: .leading, spacing: 10) {
                        let v = sw.filter { !store.masked($0) }.imps
                        if g.key != "free", let e = store.exp(g.key) {
                            HStack {
                                Text("실험 \((exps.firstIndex(of: g.key) ?? 0) + 1)").font(.caption.weight(.semibold)).foregroundStyle(C.gray)
                                Spacer()
                                VerdictBadge(exp: e)
                            }
                            Text(e.text).font(.headline).multilineTextAlignment(.leading)
                            if !e.memo.isEmpty { Text(e.memo).font(.subheadline).foregroundStyle(C.text2) }
                        } else {
                            Text("자유 연습").font(.headline)
                        }
                        HStack(spacing: 14) {
                            Stat(label: "스윙", value: "\(sw.count)")
                            if !v.isEmpty { Stat(label: "평균", value: Fmt.deg(v.mean), color: FaceClass(v.mean).color) }
                            Spacer()
                            Label("눌러서 3D", systemImage: "hand.tap").font(.caption2).foregroundStyle(C.gray)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 6)], spacing: 6) {
                            ForEach(g.from...g.to, id: \.self) { i in
                                SwingChip(n: i + 1, s: list[i], masked: store.masked(list[i])) { open(i) }
                            }
                        }
                    }
                    .cardStyle()
                    }
                }
                }
                if !list.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("임팩트 흐름")
                        DotsChart(vals: list.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, masked: store.masked($0.element)) },
                                  groups: groups.map { DotGroup(from: $0.from, to: $0.to, label: $0.key == "free" ? "자유" : "실험 \((exps.firstIndex(of: $0.key) ?? 0) + 1)") },
                                  height: 170, selected: sheetOpen ? sel : nil, onSelect: { open($0) })
                    }
                    if JournalDebug.kind == "j1" {
                        VStack(alignment: .leading, spacing: 0) {
                            MoreRow(closed: "모든 스윙", open: $showSwings)
                            if showSwings { SwingListView(list: list) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader("다음에 해 볼 것")
                    InputBox(placeholder: "다음 연습에서 확인할 것", text: $next)
                        .onChange(of: next) { _, v in store.setNext(day: day, v) }
                }
                Button("완료") { path = [] }.buttonStyle(.big)
            }
            .padding(16)
        }
        .navigationTitle(Fmt.dayLabel(day))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            next = store.data.days[day]?.next ?? ""
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "debug.sheet") {
                UserDefaults.standard.removeObject(forKey: "debug.sheet")
                open(max(0, list.count - 4))
            }
            #endif
        }
        .sheet(isPresented: $sheetOpen) {
            NavigationStack {
                ScrollView { SwingViewer(list: list, index: selIndex, height: 400).padding(16) }
                    .screenBackground()
                    .navigationTitle(Fmt.dayLabel(day))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { sheetOpen = false } } }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }
}

/// 그날 일지 시안 (j1 지금 / j2 홈 카드 모양 / j3 하루 것만 + 한 줄 요약) — 비교용, 결정 후 지움
enum JournalDebug {
    static var kind: String {
        #if DEBUG
        UserDefaults.standard.string(forKey: "debug.journal") ?? "j1"
        #else
        "j1"
        #endif
    }
}

extension JournalView {
    /// J2: 홈 카드와 같은 머리말 · 제목 · 메모 + 스윙 목록
    func j2Card(_ key: String, _ sw: [PSwing], from: Int, open: @escaping (Int) -> Void) -> some View {
        let store = m.store
        let v = sw.filter { !store.masked($0) }.imps
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if key != "free", let e = store.exp(key) {
                    let (vt, vc) = e.verdictLook
                    (Text(vt).foregroundColor(vc).fontWeight(.semibold) + Text(" · 스윙 \(sw.count)")).font(.caption).foregroundStyle(C.gray)
                    Text(e.text).font(.subheadline.weight(.semibold)).lineLimit(2)
                    if !e.memo.isEmpty { Text(e.memo).font(.footnote).foregroundStyle(C.text2).lineLimit(1) }
                } else {
                    Text("스윙 \(sw.count)").font(.caption).foregroundStyle(C.gray)
                    Text("자유 연습").font(.subheadline.weight(.semibold))
                    if !v.isEmpty {
                        (Text("평균 ") + Text(Fmt.deg(v.mean)).foregroundColor(FaceClass(v.mean).color).fontWeight(.semibold)).font(.footnote).foregroundStyle(C.text2)
                    }
                }
            }
            SwingRows(list: sw, onSwing: { _, i in open(from + i) }, limit: 5)
        }
        .cardStyle()
    }

    /// J3: 하루 것만. 그날 한 것은 한 줄 요약 (누르면 홈의 그 카드로)
    @ViewBuilder func j3Body(_ list: [PSwing], _ groups: [(key: String, from: Int, to: Int)]) -> some View {
        let store = m.store
        var keys: [String] = []
        let _ = { for g in groups where !keys.contains(g.key) { keys.append(g.key) } }()
        let ordered = keys.filter { $0 != "free" } + keys.filter { $0 == "free" }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("이날 한 것")
            VStack(spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { k, key in
                    let sw = list.filter { ($0.exp ?? "free") == key }
                    let v = sw.filter { !store.masked($0) }.imps
                    if k > 0 { Divider().overlay(C.line).padding(.leading, 14) }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            if key != "free", let e = store.exp(key) {
                                let (vt, vc) = e.verdictLook
                                (Text(vt).foregroundColor(vc).fontWeight(.semibold) + Text(" · 스윙 \(sw.count)")).font(.caption).foregroundStyle(C.gray)
                                Text(e.text).font(.subheadline.weight(.semibold)).lineLimit(1)
                            } else {
                                Text("스윙 \(sw.count)").font(.caption).foregroundStyle(C.gray)
                                Text("자유 연습").font(.subheadline.weight(.semibold))
                            }
                        }
                        Spacer(minLength: 6)
                        if !v.isEmpty { Text(Fmt.deg(v.mean)).font(.num(15, .semibold)).foregroundStyle(FaceClass(v.mean).color) }
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(C.gray)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                }
            }
            .background(C.card, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// 스윙 칩: 몇 번째, 임팩트 각도(판정 색), 예측 맞음 ✓, ★. 눌러서 3D
struct SwingChip: View {
    let n: Int
    let s: PSwing
    let masked: Bool
    let tap: () -> Void

    var body: some View {
        let k = FaceClass(s.imp)
        let pred = s.pred.flatMap(FaceClass.init(rawValue:))
        Button(action: tap) {
            VStack(spacing: 3) {
                Text("\(n)").font(.caption2.weight(.medium)).foregroundStyle(C.gray).monospacedDigit()
                if masked {
                    Image(systemName: "eye.slash").font(.footnote).foregroundStyle(C.gray).frame(height: 18)
                } else {
                    Text(Fmt.deg(s.imp)).font(.num(15, .semibold)).foregroundStyle(k.color).lineLimit(1).minimumScaleFactor(0.7)
                }
                Group {
                    if masked || pred == nil { Text(" ") }
                    else if pred == k { Image(systemName: "checkmark").foregroundStyle(C.green) }
                    else { Image(systemName: "xmark").foregroundStyle(C.gray) }
                }
                .font(.system(size: 9, weight: .bold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 7)
            .background(masked ? C.raised : k.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topTrailing) { if s.star { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(C.gold).padding(4) } }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 스윙 목록 (④ R1 + 필터, ⑤ 곡선 겹치기, 📌 기준)

struct SwingListView: View {
    @Environment(AppModel.self) private var m
    let list: [PSwing]
    @State private var filter = "all"
    @State private var checked: [String] = []
    @State private var openRow: String?
    private static let colors: [Color] = [Color(hex: 0xFFA94D), Color(hex: 0xB197FC), Color(hex: 0x63E6BE), Color(hex: 0xF783AC)]

    var body: some View {
        let store = m.store
        let numbered = list.enumerated().map { (n: $0.offset + 1, s: $0.element) }
        let shown = numbered.filter { filter == "all" || (filter == "star" && $0.s.star) || (filter == "memo" && !$0.s.memo.isEmpty) }
        let chk = checked.compactMap { id in list.first { $0.id == id } }.filter { !store.masked($0) }
        VStack(alignment: .leading, spacing: 0) {
            Toggles(items: [("all", "모두 \(list.count)"), ("star", "별표 \(list.filter(\.star).count)"), ("memo", "메모 \(list.filter { !$0.memo.isEmpty }.count)")], sel: $filter)
                .padding(.bottom, 8)
            if !chk.isEmpty {
                let base = store.baseSwing
                CurveChart(lines: chk.enumerated().map { CurveLine(id: $0.element.id, curve: $0.element.curve, ti: $0.element.ti, color: Self.colors[$0.offset % 4]) }
                           + (base.map { [CurveLine(id: "base", curve: $0.curve, ti: $0.ti, color: Color(hex: 0xAAAABB), dashed: true)] } ?? []))
                HStack {
                    ForEach(Array(chk.enumerated()), id: \.offset) { i, s in
                        Text("━ \(Fmt.hm(s.t)) \(Fmt.deg(s.imp))").foregroundStyle(Self.colors[i % 4])
                    }
                    if base != nil { Text("┅ 기준").foregroundStyle(C.gray) }
                    Spacer()
                    Button("지우기") { checked = [] }.foregroundStyle(C.link)
                }
                .font(.caption).padding(.vertical, 6)
            }
            if shown.isEmpty {
                Text(list.isEmpty ? "아직 스윙이 없어요" : "해당하는 스윙이 없어요").font(.subheadline).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            ForEach(shown.reversed(), id: \.s.id) { item in
                row(item.n, item.s)
                Divider().overlay(C.line)
            }
        }
    }

    @ViewBuilder private func row(_ n: Int, _ s: PSwing) -> some View {
        let store = m.store
        let masked = store.masked(s)
        let isBase = store.data.set.base == s.id
        let k = FaceClass(s.imp)
        let pred = s.pred.flatMap(FaceClass.init(rawValue:))
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Group { if isBase { Image(systemName: "pin.fill").foregroundStyle(.white) } else { Text("\(n)").monospacedDigit() } }
                    .font(.caption).foregroundStyle(C.gray).frame(width: 30, alignment: .leading)
                Text(Fmt.hm(s.t)).font(.caption).foregroundStyle(C.gray).frame(width: 40, alignment: .leading)
                Text(pred.map { "예측 " + $0.name } ?? "").font(.caption).foregroundStyle(C.gray).frame(width: 70, alignment: .leading)
                Spacer()
                if masked {
                    Image(systemName: "eye.slash").foregroundStyle(C.gray)
                } else {
                    if let p = pred { Image(systemName: p == k ? "checkmark" : "xmark").font(.caption.weight(.bold)).foregroundStyle(p == k ? C.green : C.gray) }
                    Text(Fmt.deg(s.imp)).font(.num(16, .semibold)).foregroundStyle(k.color)
                }
                Button { store.toggleStar(s.id) } label: {
                    Image(systemName: s.star ? "star.fill" : "star").foregroundStyle(s.star ? C.gold : C.gray)
                }
                .buttonStyle(.plain)
                Button {
                    if let i = checked.firstIndex(of: s.id) { checked.remove(at: i) } else { checked.append(s.id); if checked.count > 4 { checked.removeFirst() } }
                } label: {
                    Image(systemName: checked.contains(s.id) ? "chart.xyaxis.line" : "chart.xyaxis.line").foregroundStyle(masked ? .clear : checked.contains(s.id) ? .white : C.line)
                }
                .buttonStyle(.plain)
                .disabled(masked)
            }
            .contentShape(Rectangle())
            .onTapGesture { openRow = openRow == s.id ? nil : s.id }
            if openRow == s.id {
                MemoField(id: s.id, initial: s.memo)
                HStack {
                    if !masked {
                        Button { store.setBase(s.id) } label: { Label(isBase ? "기준 해제" : "기준으로", systemImage: isBase ? "pin.slash" : "pin") }.buttonStyle(PillButtonStyle())
                    }
                    Spacer()
                    Text("최대 회전 \(Fmt.int(s.peak))°/s" + (s.peak >= 1900 ? " (센서 한계 근처)" : "")).font(.caption).foregroundStyle(s.peak >= 1900 ? C.red : C.gray)
                }
                .padding(.leading, 30)
            } else if !s.memo.isEmpty {
                Text(s.memo).font(.footnote).foregroundStyle(C.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 30)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct MemoField: View {
    @Environment(AppModel.self) private var m
    let id: String
    @State private var text: String
    init(id: String, initial: String) { self.id = id; _text = State(initialValue: initial) }
    var body: some View {
        TextField("이 스윙 메모", text: $text)
            .padding(10).background(C.raised, in: RoundedRectangle(cornerRadius: 10))
            .padding(.leading, 30)
            .onChange(of: text) { _, v in m.store.setMemo(id, v) }
    }
}
