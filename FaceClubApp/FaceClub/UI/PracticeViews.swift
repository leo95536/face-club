import AudioToolbox
import SwiftUI

// MARK: - 새 실험: 최근 한 줄, "다음에 해 볼 것" 제안, 입력, 시작 (+ 지난 실험 이어 쓰기, 접힘)

struct NewExpView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var text = ""
    @State private var parent: String?
    @State private var fromDay: String?
    @State private var showPast = false
    @State private var empty = false

    var body: some View {
        let store = m.store
        let rec = Array(store.data.swings.suffix(PracticeStore.recent))
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if rec.count >= 3 {
                    let mean = rec.imps.mean
                    (Text("최근 \(rec.count)번 평균 ") + Text(Fmt.deg(mean)).bold().foregroundColor(FaceClass(mean).color)
                        + Text(" · 흩어짐 ±\(String(format: "%.1f", rec.imps.sd))°"))
                        .foregroundStyle(C.gray)
                }
                if let nx = store.lastNext, text.isEmpty {
                    Button { text = nx.text; fromDay = nx.day } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(Fmt.md(nx.day)) 일지의 \"다음에 해 볼 것\"").font(.caption).foregroundStyle(C.gray)
                            Text(nx.text).foregroundStyle(C.gold).multilineTextAlignment(.leading)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
                InputBox(placeholder: empty ? "바꿔 볼 것 한 가지를 적어 주세요" : "이번에 바꿔 볼 것 한 가지", text: $text)
                if let p = store.exp(parent) {
                    Text("이어 쓰는 실험: " + p.text).font(.caption).foregroundStyle(C.gray)
                }
                Button("시작") {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { empty = true; return }
                    store.createExp(text: t, parent: parent, fromDay: fromDay)
                    path.removeLast()
                    path.append(.hit)
                }
                .buttonStyle(.big)

                let past = Array(store.data.exps.filter { $0.ended != nil }.suffix(8).reversed())
                if !past.isEmpty {
                    MoreRow(closed: "지난 실험에서 이어 쓰기 ›", open: $showPast)
                    if showPast {
                        ForEach(past) { e in
                            Button { text = e.text; parent = e.id } label: { PastExpRow(exp: e) }.buttonStyle(.plain)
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
        VStack(alignment: .leading, spacing: 4) {
            Text(exp.text).font(.subheadline).multilineTextAlignment(.leading)
            HStack(spacing: 4) {
                Text(Fmt.md(PracticeStore.day(exp.start)) + " · \(n.count)번" + (n.isEmpty ? "" : " · 평균 \(Fmt.deg(n.imps.mean))") + " ·")
                    .font(.caption).foregroundStyle(C.gray)
                VerdictBadge(exp: exp)
            }
            if !exp.memo.isEmpty { Text("“\(exp.memo)”").font(.caption).foregroundStyle(Color(hex: 0xAAAABB)) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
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
            VStack(alignment: .leading, spacing: 12) {
                if let e { Text(e.text).font(.headline) }
                if !link.headReady {
                    HStack {
                        Text(link.connected ? "보정이 필요해요" : "센서 연결 안 됨").foregroundStyle(C.gold)
                        Spacer()
                        if link.connected { Button("보정하기 ›") { path.append(.calibration) }.buttonStyle(.bordered) }
                    }
                    .font(.subheadline)
                }
                main.frame(maxWidth: .infinity, minHeight: 280)
                if e != nil {
                    Button("끝내고 확인") { path.append(.confirm) }.buttonStyle(.bigGreen)
                } else {
                    Button("끝내기") { store.endFree(); path = [.journal(PracticeStore.today)] }.buttonStyle(.bigGreen)
                }
                if !sess.isEmpty {
                    MoreRow(closed: "이번 기록 \(sess.count)개 ›", open: $showList)
                    if showList {
                        if sess.contains(where: store.masked) {
                            Text("🙈 숨긴 결과는 " + (e != nil ? "확인할 때" : "끝낼 때") + " 공개").font(.caption).foregroundStyle(C.gray)
                        }
                        SwingListView(list: sess)
                        if link.lastFilm != nil, let last = sess.last, !store.masked(last) {
                            Button("마지막 스윙 3D 잔상") { path.append(.view3d) }.buttonStyle(.bigGhost)
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle((e != nil ? "실험" : "자유 연습") + " · \(sess.count)번")
        .navigationBarTitleDisplayMode(.inline)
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
                VStack(spacing: 14) {
                    Text("방금 페이스는?").font(.title3.bold()).padding(.top, 20)
                    HStack(spacing: 8) {
                        ForEach(FaceClass.allCases, id: \.self) { d in
                            Button { store.predict(d) } label: {
                                Text(d.name).font(.title3.weight(.black)).foregroundStyle(d.color)
                                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                                    .background(hit.dir == d ? C.raised : C.deep, in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(hit.dir == d ? .white : C.line, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if hit.step == .conf {
                        HStack(spacing: 8) {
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
            VStack(spacing: 16) {
                Text("스윙하세요").font(.title.weight(.heavy)).foregroundStyle(Color(hex: 0x667788)).padding(.top, 60)
                if m.simOn {
                    Button("가짜 스윙") { m.sim?.swing() }.buttonStyle(.bordered).tint(C.gold)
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
        VStack(spacing: 8) {
            switch out {
            case .hidden:
                Text("🙈").font(.system(size: 56)).padding(.top, 20)
                Text("이번엔 숨김").font(.title3.bold()).foregroundStyle(Color(hex: 0xAAAABB))
                if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
                    (Text("예측 ") + Text(p.name).foregroundColor(p.color) + Text(" 기록함")).font(.headline).foregroundStyle(C.gray)
                }
                Text(store.fbLabel).font(.caption).foregroundStyle(C.gray).padding(.top, 6)
            case .quiet:
                Text("✓").font(.system(size: 56, weight: .black)).foregroundStyle(C.green).padding(.top, 20)
                Text("±\(Fmt.int(store.data.set.range))° 안").font(.title3.bold()).foregroundStyle(C.green)
                predLine(k)
            case .bundle:
                let five = Array(store.sessionSwings.suffix(5))
                let mean = five.imps.mean
                Text("최근 5번").font(.caption).foregroundStyle(C.gray).frame(maxWidth: .infinity, alignment: .leading)
                DotsChart(vals: five.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp) },
                          means: [DotMean(from: 0, to: five.count - 1, v: mean, label: "평균 " + Fmt.deg(mean))], height: 140)
            case .shown, .alert:
                Text(Fmt.deg(s.imp)).font(.system(size: 76, weight: .black, design: .rounded)).foregroundStyle(k.color)
                    .padding(.top, 12).minimumScaleFactor(0.5).lineLimit(1)
                Text(k.name + (out == .alert ? " 🔔" : "")).font(.title2.weight(.heavy)).foregroundStyle(k.color)
                predLine(k)
                if let base = store.baseSwing, base.id != s.id {
                    (Text("📌 기준 대비 ") + Text(Fmt.deg(s.imp - base.imp)).bold().foregroundColor(.white))
                        .font(.subheadline).foregroundStyle(C.gray).padding(.top, 12)
                    CurveChart(lines: [CurveLine(id: "b", curve: base.curve, ti: base.ti, color: Color(hex: 0xAAAABB), dashed: true),
                                       CurveLine(id: "s", curve: s.curve, ti: s.ti, color: Color(hex: 0xFFA94D))], height: 110)
                }
            }
        }
    }

    @ViewBuilder private func predLine(_ k: FaceClass) -> some View {
        if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
            if p == k {
                Text("예측 맞음 ✓").font(.headline).foregroundStyle(C.green)
            } else {
                (Text("예측 ") + Text(p.name).foregroundColor(p.color)).font(.headline).foregroundStyle(C.gray)
            }
        }
    }
}

// MARK: - 확인: 실험 전/중 점 그래프, 평균 변화, 판단·느낀 점

struct ConfirmView: View {
    @Environment(AppModel.self) private var m
    @Binding var path: [Route]
    @State private var verdict: Verdict?
    @State private var memo = ""

    var body: some View {
        let store = m.store
        ScrollView {
            if let e = store.activeExp {
                let during = store.swings(ofExp: e.id)
                let before = Array(store.data.swings.filter { $0.t < e.start }.suffix(PracticeStore.recent))
                let nb = before.count
                let vals = before.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, dim: true) }
                    + during.enumerated().map { DotVal(id: nb + $0.offset, v: $0.element.imp) }
                var groups: [DotGroup] = [], means: [DotMean] = []
                let _ = {
                    if nb > 0 { groups.append(DotGroup(from: 0, to: nb - 1, label: "전 \(nb)번")); means.append(DotMean(from: 0, to: nb - 1, v: before.imps.mean)) }
                    if !during.isEmpty {
                        groups.append(DotGroup(from: nb, to: vals.count - 1, label: "실험 \(during.count)번"))
                        means.append(DotMean(from: nb, to: vals.count - 1, v: during.imps.mean))
                    }
                }()
                VStack(alignment: .leading, spacing: 12) {
                    Text(e.text).font(.headline)
                    DotsChart(vals: vals, groups: groups, means: means, height: 180)
                    if !during.isEmpty {
                        let md = during.imps.mean
                        VStack(spacing: 3) {
                            (Text("평균 " + (nb > 0 ? Fmt.deg(before.imps.mean) + " → " : "")) + Text(Fmt.deg(md)).bold().foregroundColor(FaceClass(md).color))
                                .foregroundStyle(C.gray)
                            Text("흩어짐 " + (nb > 1 ? "±" + String(format: "%.1f", before.imps.sd) + " → " : "") + "±" + String(format: "%.1f", during.imps.sd) + "°"
                                 + " · 예측 맞음 " + (nb > 0 ? Fmt.pct(before.predAccuracy) + " → " : "") + Fmt.pct(during.predAccuracy))
                                .font(.caption).foregroundStyle(C.gray)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    HStack(spacing: 8) {
                        ForEach(Verdict.allCases, id: \.self) { v in
                            Button(v.name) { verdict = verdict == v ? nil : v }
                                .buttonStyle(BigButtonStyle(color: verdict == v ? C.blue : C.raised, fg: .white))
                        }
                    }
                    InputBox(placeholder: "느낀 점 (내 말로)", text: $memo)
                    Button("저장") {
                        store.finishExp(verdict: verdict, memo: memo)
                        path = [.journal(PracticeStore.today)]
                    }
                    .buttonStyle(.big)
                }
                .padding(16)
                .onAppear { if memo.isEmpty { memo = e.memo } }
            } else {
                Text("진행 중인 실험이 없어요.").foregroundStyle(C.gray).padding(30)
            }
        }
        .navigationTitle("확인")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 일지: 그날 점 흐름, 한 줄, 실험별 판단·메모, 스윙 목록(접힘), 다음에 해 볼 것

struct JournalView: View {
    @Environment(AppModel.self) private var m
    let day: String
    @Binding var path: [Route]
    @State private var next = ""
    @State private var showSwings = false
    // 스윙 3D 보기 시안 (11/29 비교용): A 점 → 시트, B 그래프 아래 패널, C 스윙 줄 + 패널
    @AppStorage("journal.concept") private var concept = "B"
    @State private var sel: Int?
    @State private var sheetOpen = false

    var body: some View {
        let store = m.store
        let list = store.swings(onDay: day)
        let visible = list.filter { !store.masked($0) }.imps
        // 그날의 묶음: 실험별 + 자유 연습
        var groups: [(key: String, from: Int, to: Int)] = []
        for (i, s) in list.enumerated() {
            let key = s.exp ?? "free"
            if let last = groups.last, last.key == key { groups[groups.count - 1].to = i } else { groups.append((key, i, i)) }
        }
        var exps: [String] = []
        for g in groups where g.key != "free" && !exps.contains(g.key) { exps.append(g.key) }

        let selIndex = Binding<Int>(get: { min(sel ?? list.count - 1, max(0, list.count - 1)) }, set: { sel = $0 })
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("시안 (비교용)").font(.caption).foregroundStyle(C.gold)
                    Toggles(items: [("A", "A 시트"), ("B", "B 패널"), ("C", "C 스윙 줄")], sel: $concept)
                }
                DotsChart(vals: list.enumerated().map { DotVal(id: $0.offset, v: $0.element.imp, masked: store.masked($0.element)) },
                          groups: groups.map { DotGroup(from: $0.from, to: $0.to, label: $0.key == "free" ? "자유" : "실험 \((exps.firstIndex(of: $0.key) ?? 0) + 1)") },
                          height: 190,
                          selected: list.isEmpty ? nil : (concept == "A" ? sel : selIndex.wrappedValue),
                          onSelect: list.isEmpty ? nil : { i in sel = i; if concept == "A" { sheetOpen = true } },
                          scrub: concept == "B")
                if !list.isEmpty {
                    Label(concept == "A" ? "점을 누르면 그 스윙을 3D로 봐요" : concept == "B" ? "점을 누르거나 옆으로 쓸어서 스윙을 골라요" : "아래 스윙을 눌러 골라요 (점도 눌러져요)",
                          systemImage: "hand.tap").font(.caption).foregroundStyle(C.sky)
                }
                if concept == "C" && !list.isEmpty {
                    ScrollViewReader { sp in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                                    let on = i == selIndex.wrappedValue
                                    let masked = store.masked(s)
                                    Button { sel = i } label: {
                                        VStack(spacing: 2) {
                                            Text("#\(i + 1)").font(.caption2).foregroundStyle(C.gray)
                                            Text(masked ? "🙈" : Fmt.deg(s.imp)).font(.caption.weight(.heavy)).foregroundStyle(masked ? C.gray : FaceClass(s.imp).color)
                                        }
                                        .frame(width: 58).padding(.vertical, 7)
                                        .background(on ? C.raised : C.deep, in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? .white : .clear, lineWidth: 1.5))
                                    }
                                    .buttonStyle(.plain).id(i)
                                }
                            }
                        }
                        .onChange(of: sel) { _, v in if let v { withAnimation { sp.scrollTo(v, anchor: .center) } } }
                        .onAppear { sp.scrollTo(selIndex.wrappedValue, anchor: .center) }
                    }
                }
                if concept != "A" && !list.isEmpty {
                    SwingViewer(list: list, index: selIndex, height: 300)
                }
                (Text("\(list.count)번") + (visible.isEmpty ? Text("") : Text(" · 평균 ") + Text(Fmt.deg(visible.mean)).bold().foregroundColor(FaceClass(visible.mean).color)))
                    .foregroundStyle(C.gray).frame(maxWidth: .infinity)
                ForEach(Array(exps.enumerated()), id: \.offset) { i, id in
                    if let e = store.exp(id) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                (Text("실험 \(i + 1) ").bold() + Text(e.text))
                                if !e.memo.isEmpty { Text("“\(e.memo)”").font(.footnote).foregroundStyle(Color(hex: 0xAAAABB)) }
                            }
                            Spacer()
                            VerdictBadge(exp: e)
                        }
                        .padding(.vertical, 8)
                        Divider().overlay(C.line)
                    }
                }
                MoreRow(closed: "스윙 \(list.count)개 ›", open: $showSwings)
                if showSwings {
                    Text("★ 잘된 것 · 눌러서 메모·📌 기준 · 체크하면 곡선 겹치기").font(.caption).foregroundStyle(C.gray)
                    SwingListView(list: list)
                }
                Text("다음에 해 볼 것").font(.subheadline).foregroundStyle(C.gold).padding(.top, 8)
                InputBox(placeholder: "다음에 확인해 보고 싶은 것", text: $next)
                    .onChange(of: next) { _, v in store.setNext(day: day, v) }
                Button("홈으로") { path = [] }.buttonStyle(.big)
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
                sel = max(0, list.count - 4); sheetOpen = true
            }
            #endif
        }
        .sheet(isPresented: $sheetOpen) {
            NavigationStack {
                ScrollView { SwingViewer(list: list, index: selIndex, height: 420).padding(16) }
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
            Toggles(items: [("all", "전체 \(list.count)"), ("star", "★ \(list.filter(\.star).count)"), ("memo", "메모 \(list.filter { !$0.memo.isEmpty }.count)")], sel: $filter)
                .padding(.bottom, 8)
            if !chk.isEmpty {
                let base = store.baseSwing
                CurveChart(lines: chk.enumerated().map { CurveLine(id: $0.element.id, curve: $0.element.curve, ti: $0.element.ti, color: Self.colors[$0.offset % 4]) }
                           + (base.map { [CurveLine(id: "base", curve: $0.curve, ti: $0.ti, color: Color(hex: 0xAAAABB), dashed: true)] } ?? []))
                HStack {
                    ForEach(Array(chk.enumerated()), id: \.offset) { i, s in
                        Text("━ \(Fmt.hm(s.t)) \(Fmt.deg(s.imp))").foregroundStyle(Self.colors[i % 4])
                    }
                    if base != nil { Text("┅ 📌").foregroundStyle(C.gray) }
                    Spacer()
                    Button("지우기") { checked = [] }.foregroundStyle(C.sky)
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
                Text(isBase ? "📌" : "#\(n)").font(.caption).foregroundStyle(Color(hex: 0x778899)).frame(width: 30, alignment: .leading)
                Text(Fmt.hm(s.t)).font(.caption).foregroundStyle(C.gray).frame(width: 40, alignment: .leading)
                Text(pred?.name ?? "·").font(.subheadline).foregroundStyle(pred?.color ?? Color(hex: 0x556677)).frame(width: 48, alignment: .leading)
                Spacer()
                if masked {
                    Text("🙈")
                } else {
                    Text(Fmt.deg(s.imp)).font(.subheadline.weight(.heavy)).foregroundStyle(k.color)
                    if let p = pred { Text(p == k ? "✓" : "✗").foregroundStyle(p == k ? C.green : Color(hex: 0x667788)) }
                }
                Button { store.toggleStar(s.id) } label: {
                    Image(systemName: "star.fill").foregroundStyle(s.star ? C.gold : Color(hex: 0x444455))
                }
                .buttonStyle(.plain)
                Button {
                    if let i = checked.firstIndex(of: s.id) { checked.remove(at: i) } else { checked.append(s.id); if checked.count > 4 { checked.removeFirst() } }
                } label: {
                    Image(systemName: checked.contains(s.id) ? "checkmark.square.fill" : "square").foregroundStyle(masked ? .clear : C.sky)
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
                        Button(isBase ? "📌 기준 해제" : "📌 기준 스윙으로") { store.setBase(s.id) }.buttonStyle(.bordered)
                    }
                    Spacer()
                    Text("최대 회전 \(Fmt.int(s.peak))°/s" + (s.peak >= 1900 ? " (센서 한계 근처)" : "")).font(.caption).foregroundStyle(s.peak >= 1900 ? C.red : C.gray)
                }
                .padding(.leading, 30)
            } else if !s.memo.isEmpty {
                Text(s.memo).font(.footnote).padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(C.deep, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(alignment: .leading) { Rectangle().fill(C.gold).frame(width: 3) }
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
        TextField("이 스윙에서 느낀 것 (메모)", text: $text)
            .padding(8).background(C.deep, in: RoundedRectangle(cornerRadius: 8))
            .padding(.leading, 30)
            .onChange(of: text) { _, v in m.store.setMemo(id, v) }
    }
}
