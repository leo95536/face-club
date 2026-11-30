#if DEBUG
import SwiftUI

/// 새 목적(문제 → 큐 → 순위) 화면 시안 — 가짜 데이터로 그림 (레오 11/30). 결정 후 실제 화면으로 옮기고 이 파일은 지움
/// docs/flow.md · docs/flow/flow.png
private struct MockCue: Identifiable {
    let id = UUID()
    let text: String
    let avg: Double
    let sd: Double
    let n: Int
    let stars: Int
}

private struct MockProblem: Identifiable {
    let id = UUID()
    let club: String
    let miss: String
    let top: [MockCue]
    let waiting: [MockCue]
    let records: [MockCue]
    let last: String
    var title: String { "\(club) · \(miss)" }
}

private enum Mock {
    static let slice = MockProblem(club: "드라이버", miss: "슬라이스", top: [
        MockCue(text: "임팩트 직전에 왼손 등을 덜 돌린다", avg: -0.3, sd: 1.2, n: 24, stars: 4),
        MockCue(text: "톱에서 한 박자 쉬고 내려온다", avg: 0.6, sd: 1.8, n: 15, stars: 5),
        MockCue(text: "그립을 평소보다 약하게 잡는다", avg: -0.9, sd: 2.1, n: 12, stars: 3),
    ], waiting: [
        MockCue(text: "오른 팔꿈치를 몸에 붙인다", avg: 1.4, sd: 1.5, n: 4, stars: 0),
    ], records: [
        MockCue(text: "다운스윙 중간부터 왼손 등을 덜 돌린다", avg: 2.1, sd: 2.4, n: 13, stars: 2),
        MockCue(text: "임팩트에서 오른손을 덜 덮는다", avg: -2.6, sd: 2.0, n: 11, stars: 1),
    ], last: "11/30")
    static let push = MockProblem(club: "아이언", miss: "푸시", top: [
        MockCue(text: "공 왼쪽 면을 본다", avg: 0.4, sd: 1.4, n: 18, stars: 4),
        MockCue(text: "피니시에서 체중을 왼발로", avg: 1.1, sd: 1.9, n: 10, stars: 3),
    ], waiting: [
        MockCue(text: "백스윙을 짧게", avg: -0.5, sd: 1.0, n: 6, stars: 0),
    ], records: [], last: "11/28")
    static let hook = MockProblem(club: "웨지", miss: "훅", top: [
        MockCue(text: "손목을 늦게 푼다", avg: 0.2, sd: 1.1, n: 20, stars: 4),
    ], waiting: [], records: [], last: "11/20")
}

/// 별점 (1~5), 0이면 아직 없음
private struct MockStars: View {
    let n: Int
    var size: CGFloat = 11
    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= n ? "star.fill" : "star").font(.system(size: size)).foregroundStyle(i <= n ? C.gold : C.line)
            }
        }
    }
}

/// 떠 있는 버튼 + 탭 바 (B2)
private struct TabDock: View {
    let tab: String
    var label = "새 연습"
    var body: some View {
        VStack(spacing: 0) {
            Button { } label: { Label(label, systemImage: "plus") }.buttonStyle(.big)
                .padding(.horizontal, Space.screen).padding(.bottom, Space.card)
            HStack {
                ForEach([("q", "큐", "list.number"), ("r", "기록", "calendar")], id: \.0) { t in
                    VStack(spacing: 3) {
                        Image(systemName: t.2).font(.system(size: 19))
                        Text(t.1).font(T.tiny)
                    }
                    .foregroundStyle(tab == t.0 ? C.text : C.gray)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, Space.card).padding(.bottom, 2)
            .background(C.card.shadow(.drop(color: .black.opacity(0.06), radius: 0, y: -0.5)))
        }
        .background(LinearGradient(colors: [C.bg.opacity(0), C.bg], startPoint: .top, endPoint: .center))
    }
}

struct FlowConceptView: View {
    let screen: String
    var body: some View {
        switch screen {
        case "problem": ProblemScreen()
        case "new": NewPracticeScreen()
        case "result": ResultScreen()
        default: CueTab()
        }
    }
}

// MARK: - 1. 큐 탭
private struct CueTab: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                HStack {
                    Text("큐").font(.largeTitle.weight(.bold))
                    Spacer()
                    Image(systemName: "gearshape").roundIcon()
                }
                ForEach([Mock.slice, Mock.push]) { p in problemCard(p) }
                VStack(alignment: .leading, spacing: Space.card) {
                    SectionHeader("해결됨 1")
                    HStack {
                        VStack(alignment: .leading, spacing: Space.tight) {
                            Text(Mock.hook.title).font(T.cardTitle).foregroundStyle(C.gray)
                            Text("1위 · " + Mock.hook.top[0].text).font(T.sub).foregroundStyle(C.gray).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(T.label).foregroundStyle(C.gray)
                    }
                    .cardStyle()
                }
            }
            .padding(Space.screen)
            .padding(.bottom, 140)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) { TabDock(tab: "q") }
    }

    private func problemCard(_ p: MockProblem) -> some View {
        VStack(alignment: .leading, spacing: Space.inner) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.title).font(T.heading)
                Spacer()
                Text("마지막 " + p.last).font(T.label).foregroundStyle(C.gray)
            }
            VStack(spacing: 0) {
                ForEach(Array(p.top.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Divider().overlay(C.line) }
                    cueRow(i + 1, c)
                }
                if p.top.count < 3 {
                    Divider().overlay(C.line)
                    HStack(spacing: Space.inner) {
                        Text("\(p.top.count + 1)").font(T.value).foregroundStyle(C.line).frame(width: 18)
                        Text("빈 자리 · 10번 넘게 친 큐가 들어와요").font(T.sub).foregroundStyle(C.gray)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                }
            }
            HStack {
                Text("순위 대기 \(p.waiting.count) · 기록 \(p.records.count)").font(T.label).foregroundStyle(C.gray)
                Spacer()
                Text("자세히").font(T.labelBold).foregroundStyle(C.link)
                Image(systemName: "chevron.right").font(T.label).foregroundStyle(C.gray)
            }
        }
        .cardStyle()
    }

    private func cueRow(_ rank: Int, _ c: MockCue) -> some View {
        HStack(spacing: Space.inner) {
            Text("\(rank)").font(T.value).foregroundStyle(rank == 1 ? C.text : C.gray).frame(width: 18)
            Text(c.text).font(T.body).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: Space.tight) {
                Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(FaceClass(c.avg).color)
                MockStars(n: c.stars, size: 9)
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: - 2. 문제 화면
private struct ProblemScreen: View {
    @State private var sort = "avg"
    var body: some View {
        let p = Mock.slice
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.tight) {
                    Text("문제").font(T.label).foregroundStyle(C.gray)
                    Text(p.title).font(T.title)
                    Text("큐 \(p.top.count + p.waiting.count + p.records.count) · 스윙 79 · 마지막 \(p.last)").font(T.sub).foregroundStyle(C.gray)
                }
                VStack(alignment: .leading, spacing: Space.inner) {
                    HStack {
                        Text("큐 3").font(T.cardTitle)
                        Spacer()
                        Toggles(items: [("avg", "평균순"), ("star", "별점순")], sel: $sort)
                    }
                    VStack(spacing: Space.card) {
                        ForEach(Array(p.top.enumerated()), id: \.element.id) { i, c in topCard(i + 1, c) }
                    }
                    Text("끌어서 순서를 바꾸면 '내 순서'로 고정돼요").font(T.label).foregroundStyle(C.gray)
                }
                VStack(alignment: .leading, spacing: Space.card) {
                    SectionHeader("순위 대기", trailing: "10번 넘게 치면 순위에 들어가요")
                    VStack(spacing: 0) {
                        ForEach(p.waiting) { c in
                            HStack(spacing: Space.inner) {
                                Text(c.text).font(T.body).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(c.n)/10").font(T.value).foregroundStyle(C.gray)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                    .padding(.horizontal, Space.screen)
                    .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                }
                VStack(alignment: .leading, spacing: Space.card) {
                    SectionHeader("기록", trailing: "순위 밖 큐")
                    VStack(spacing: 0) {
                        ForEach(Array(p.records.enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Divider().overlay(C.line) }
                            HStack(spacing: Space.inner) {
                                Text(c.text).font(T.body).foregroundStyle(C.text2).frame(maxWidth: .infinity, alignment: .leading)
                                Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(C.gray)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                    .padding(.horizontal, Space.screen)
                    .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                }
                Button("이 문제 해결됨으로 표시") { }.buttonStyle(.bigGhost)
            }
            .padding(Space.screen)
            .padding(.bottom, 80)
        }
        .screenBackground()
        .navigationTitle("문제")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { } label: { Label("이 문제로 연습", systemImage: "plus") }.buttonStyle(.big)
                .padding(.horizontal, Space.screen).padding(.top, 10).padding(.bottom, 4)
                .background(LinearGradient(colors: [C.bg.opacity(0), C.bg], startPoint: .top, endPoint: .center))
        }
    }

    private func topCard(_ rank: Int, _ c: MockCue) -> some View {
        HStack(alignment: .top, spacing: Space.inner) {
            Text("\(rank)").font(T.date).foregroundStyle(rank == 1 ? C.text : C.gray).frame(width: 24)
            VStack(alignment: .leading, spacing: Space.tight + 2) {
                Text(c.text).font(T.cardTitle)
                HStack(spacing: Space.card) {
                    Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(FaceClass(c.avg).color)
                    Text("스윙 \(c.n) · ±" + String(format: "%.1f°", c.sd)).font(T.label).foregroundStyle(C.gray)
                    Spacer()
                    MockStars(n: c.stars)
                }
            }
            Image(systemName: "line.3.horizontal").font(T.body).foregroundStyle(C.line).padding(.top, 2)
        }
        .cardStyle()
    }
}

// MARK: - 3. 새 연습 (문제 → 큐)
private struct NewPracticeScreen: View {
    @State private var club = "드라이버"
    @State private var miss = "슬라이스"
    @State private var pick = 0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.inner) {
                    Text("어떤 문제를 고칠까요?").font(T.title)
                    HStack(spacing: Space.card) {
                        ForEach([Mock.slice, Mock.push]) { p in
                            Text(p.title).font(T.labelBold)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(p.title == "\(club) · \(miss)" ? C.onText : C.text)
                                .background(p.title == "\(club) · \(miss)" ? C.text : C.card, in: Capsule())
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.card) {
                        Text("또는 새로").font(T.label).foregroundStyle(C.gray)
                        Toggles(items: ["드라이버", "우드", "아이언", "웨지"].map { ($0, $0) }, sel: $club)
                        Toggles(items: ["슬라이스", "훅", "푸시", "풀"].map { ($0, $0) }, sel: $miss)
                        Text("목록에 없으면 직접 적기").font(T.sub).foregroundStyle(C.link)
                    }
                }
                VStack(alignment: .leading, spacing: Space.inner) {
                    Text("이번엔 무엇에 집중해 볼까요?").font(T.title)
                    VStack(spacing: 0) {
                        ForEach(Array((Mock.slice.top + Mock.slice.waiting).enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Divider().overlay(C.line) }
                            HStack(spacing: Space.inner) {
                                Image(systemName: pick == i ? "largecircle.fill.circle" : "circle").foregroundStyle(pick == i ? C.text : C.line)
                                Text(c.text).font(T.body).frame(maxWidth: .infinity, alignment: .leading)
                                Text(i < 3 ? "\(i + 1)위" : "\(c.n)/10").font(T.label).foregroundStyle(C.gray)
                            }
                            .padding(.vertical, 11)
                        }
                    }
                    .padding(.horizontal, Space.screen)
                    .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                    InputBox(placeholder: "새 큐 적기  예) 임팩트 직전에 왼손 등을 덜 돌린다", text: .constant(""))
                }
                VStack(spacing: Space.inner) {
                    Button("시작") { }.buttonStyle(.big)
                    Button("정하지 않고 치기 · 자유 연습") { }.buttonStyle(.bigGhost)
                }
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("새 연습")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 4. 연습 결과 (순위 · 별점)
private struct ResultScreen: View {
    @State private var stars = 4
    var body: some View {
        let p = Mock.slice
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.tight) {
                    Text(p.title + " · 이번 연습 · 2회차").font(T.label).foregroundStyle(C.gray)
                    Text(p.top[1].text).font(T.heading)
                }
                // 순위 변화
                VStack(alignment: .leading, spacing: Space.inner) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.card) {
                        Text("2위").font(T.stat)
                        Label("1칸 올라감", systemImage: "arrow.up").font(T.labelBold).foregroundStyle(C.green)
                        Spacer()
                        Text("평균 " + Fmt.deg(p.top[1].avg) + " · 스윙 \(p.top[1].n)").font(T.label).foregroundStyle(C.gray)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(p.top.enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Divider().overlay(C.line) }
                            HStack(spacing: Space.inner) {
                                Text("\(i + 1)").font(T.value).foregroundStyle(C.gray).frame(width: 18)
                                Text(c.text).font(i == 1 ? T.cardTitle : T.body).foregroundStyle(i == 1 ? C.text : C.text2).lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(Fmt.deg(c.avg)).font(T.value).foregroundStyle(FaceClass(c.avg).color)
                            }
                            .padding(.vertical, 9)
                            .padding(.horizontal, 10)
                            .background(i == 1 ? C.raised : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .cardStyle()
                HStack(spacing: 0) {
                    BigStat(label: "이번 평균", value: "+0.3°", color: C.green, sub: "지난 +0.8°")
                    BigStat(label: "스퀘어", value: "5/6", color: C.green, sub: "지난 7/9")
                    BigStat(label: "예측 적중", value: "83%", sub: "지난 67%")
                }
                .cardStyle()
                VStack(alignment: .leading, spacing: Space.inner) {
                    Text("이 큐, 어땠나요?").font(T.title)
                    HStack(spacing: Space.inner) {
                        ForEach(1...5, id: \.self) { i in
                            Image(systemName: i <= stars ? "star.fill" : "star").font(.system(size: 30))
                                .foregroundStyle(i <= stars ? C.gold : C.line)
                                .onTapGesture { stars = i }
                        }
                    }
                    InputBox(placeholder: "느낌 메모", text: .constant("톱에서 쉬니까 손이 늦게 풀리는 느낌"))
                }
                VStack(alignment: .leading, spacing: Space.inner) {
                    Text("다음에 해 볼 것").font(T.title)
                    InputBox(placeholder: "다음 연습에서 확인할 것", text: .constant(""))
                }
                Button("저장") { }.buttonStyle(.big)
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("연습 결과")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
