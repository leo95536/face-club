#if DEBUG
import SwiftUI

/// 실험 카드(접힌 줄) 배치 시안 5개 — 비교용 (레오 11/29). 고르면 ExpNode에 반영하고 이 파일은 지움
struct CardConceptsView: View {
    @Environment(AppModel.self) private var m
    let only: String

    private var exps: [PExp] { Array(m.store.data.exps.sorted { $0.lastStart > $1.lastStart }.prefix(4)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title3.weight(.bold))
                Text(note).font(.footnote).foregroundStyle(C.gray)
                if only.hasPrefix("g") || only.hasPrefix("v") || only.hasPrefix("r") || only.hasPrefix("b") || only.hasPrefix("l") || only.hasPrefix("t") { groupedList } else {
                VStack(spacing: 0) {
                    ForEach(Array(exps.enumerated()), id: \.element.id) { k, e in
                        if k > 0 { Divider().overlay(C.line).padding(.leading, 16) }
                        row(e)
                    }
                }
                .background(C.card, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(16)
        }
        .navigationTitle("실험 카드 시안")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String {
        ["A": "A. 지금", "B": "B. 날짜 머리말", "C": "C. 판단 색 띠", "D": "D. 날짜 블록", "E": "E. 아래 줄 요약",
         "1": "① 왼쪽 = 색 띠", "2": "② 왼쪽 = 날짜 블록", "3": "③ 왼쪽 = 날짜 블록 + 판단 색",
         "g1": "G1. 날짜 한 번 + 빈 자리", "g2": "G2. 날짜 블록 + 세로 연결선", "g3": "G3. 블록 반복, 둘째부터 흐리게",
         "v1": "V1. 점 + 글자", "v2": "V2. 알약", "v3": "V3. 카드 왼쪽 색 띠", "v4": "V4. 아이콘만",
         "r1": "R1. ▾만", "r2": "R2. 미니 점 + ▾", "r3": "R3. 평균 + ▾", "r4": "R4. 평균 + 미니 점, ▾ 없음",
         "b1": "B1. 회차 · 판단 (지금)", "b2": "B2. + 스윙 수", "b3": "B3. + 스윙 수 · 예측 적중", "b4": "B4. + 메모 첫 줄",
         "l1": "L1. 판단은 맨 아래 줄", "l2": "L2. 제목 앞 색 점", "l3": "L3. 메모 왼쪽 판단 색 띠", "l4": "L4. 제목 위 작은 머리말",
         "t1": "T1. 지금 (제목 17 · 메모 15)", "t2": "T2. 고정 크기 한 단계 작게, 줄 수 제한", "t3": "T3. 길이에 따라 줄이기", "t4": "T4. T2 + 날짜 블록 작게"][only] ?? only
    }
    private var note: String {
        [
            "A": "문장 굵게 + 판단 오른쪽 위, 아래 줄에 날짜와 ▾",
            "B": "맨 위 작은 날짜(회차), 문장, 오른쪽 가운데에 판단과 ▾를 세로로 (Day One·캘린더)",
            "C": "왼쪽 판단 색 세로 띠, 문장, 아래 '날짜 · 판단' 한 줄, ▾ 가운데 (Things·Linear)",
            "D": "왼쪽 큰 날짜 블록, 오른쪽 문장과 판단, ▾ (캘린더·Strava)",
            "E": "문장, 아래 줄에 판단 알약 · 날짜 · 임팩트 미니 점 · ▾ (Arccos·WHOOP)",
            "1": "부품 1 비교 — 나머지(문장·아래 줄·▾)는 같음. 판단은 띠 색으로, 날짜는 아래 줄",
            "2": "부품 1 비교 — 날짜가 왼쪽 주인공. 판단은 아래 줄 점+글자",
            "3": "부품 1 비교 — 날짜 블록 바탕을 판단 색으로 옅게 칠함. 날짜와 판단을 한 자리에",
            "g1": "같은 날 실험 여러 개: 첫 카드 옆에만 날짜, 나머지는 왼쪽을 비워 줄 맞춤 (캘린더 일정 목록)",
            "g2": "같은 날 실험 여러 개: 날짜 블록 아래로 선이 그날 카드들을 이음 (타임라인)",
            "g3": "같은 날 실험 여러 개: 카드마다 블록, 같은 날 두 번째부터 옅게",
            "v1": "부품 2 비교 (G1 위에서) — 아래 줄에 색 점 + 판단 글자",
            "v2": "부품 2 비교 — 아래 줄 맨 앞에 판단 색 알약 (Arccos·WHOOP)",
            "v3": "부품 2 비교 — 문장 왼쪽에 판단 색 얇은 띠, 글자 없음 (Things·Linear)",
            "v4": "부품 2 비교 — 오른쪽 ▾ 옆에 판단 아이콘 ✓ ? ✕, 글자 없음 (미리 알림·Todoist)",
            "r1": "부품 3 비교 (G1 + V1) — 오른쪽은 펼침 표시만",
            "b1": "부품 4 비교 (G1 + V1 + R1) — 아래 줄은 회차와 판단만",
            "l1": "제목 → 메모 → 맨 아래 '● 좋았음 · 스윙 8 · 2회'",
            "t1": "L4 그대로. 제목 17pt 줄 제한 없음, 메모 15pt 한 줄",
            "t2": "제목 15pt 굵게 최대 2줄(넘으면 …), 메모 13pt 한 줄. 크기는 모든 카드가 같음 (메일·메모 앱)",
            "t3": "제목이 길수록 글자를 줄임 (17→14pt). 비교용 — 카드마다 크기가 달라짐",
            "t4": "T2에 날짜 블록을 42pt로 줄이고 간격을 좁혀 문장 폭을 넓힘",
            "l2": "제목 앞에 판단 색 점(메일 안 읽음 점처럼), 글자 없음 → 메모 → '스윙 8 · 2회'",
            "l3": "제목 → 메모 왼쪽에 판단 색 띠(인용처럼) → '스윙 8 · 2회'. 메모 없으면 띠 옆에 판단 글자",
            "l4": "제목 위에 '좋았음 · 스윙 8 · 2회' 작은 머리말(판단만 색) → 제목 → 메모",
            "b2": "부품 4 비교 — 판단 뒤에 회색으로 스윙 수",
            "b3": "부품 4 비교 — 판단 뒤에 스윙 수와 예측 적중률",
            "b4": "부품 4 비교 — 판단 줄 아래에 메모 첫 줄을 회색으로 (메일·메모 앱 미리보기)",
            "r2": "부품 3 비교 — 그 실험 스윙들의 임팩트 미니 점(가운데 초록 = ±2°) + ▾ (Arccos·WHOOP)",
            "r3": "부품 3 비교 — 그 실험 평균 임팩트를 판정 색 숫자로 + ▾ (Strava·건강)",
            "r4": "부품 3 비교 — 평균 숫자 위, 미니 점 아래. ▾ 없이 카드 전체를 누름 (건강 요약 카드)",
        ][only] ?? ""
    }

    private func verdictColor(_ e: PExp) -> Color {
        switch Verdict(rawValue: e.verdict ?? "") { case .ok: C.green; case .unk: C.gold; case .no: C.red; case nil: C.gray }
    }
    private func verdictName(_ e: PExp) -> String { e.ended == nil ? "진행 중" : Verdict(rawValue: e.verdict ?? "")?.name ?? "판단 없음" }
    private var chevron: some View { Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(C.gray) }
    private func dateText(_ e: PExp) -> String {
        Fmt.dayLabel(PracticeStore.day(e.lastStart)) + (e.roundCount > 1 ? " · \(e.roundCount)회" : "")
    }

    @ViewBuilder private func row(_ e: PExp) -> some View {
        switch only {
        case "1", "2", "3":
            leftAnchorRow(e, kind: only)
        case "B":
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(dateText(e)).font(.caption.weight(.medium)).foregroundStyle(C.gray)
                    Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 8) {
                    VerdictBadge(exp: e)
                    chevron
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        case "C":
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(verdictColor(e)).frame(width: 4).frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 5) {
                    Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    (Text(dateText(e)) + Text(" · ") + Text(verdictName(e)).foregroundColor(verdictColor(e)))
                        .font(.caption).foregroundStyle(C.gray)
                }
                Spacer(minLength: 6)
                chevron
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 14)
        case "D":
            let d = Date(timeIntervalSince1970: e.lastStart / 1000)
            let c = Calendar.current.dateComponents([.month, .day, .weekday], from: d)
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text("\(c.day ?? 0)").font(.num(24, .bold))
                    Text("\(c.month ?? 0)월 " + ["일", "월", "화", "수", "목", "금", "토"][(c.weekday ?? 1) - 1]).font(.caption2).foregroundStyle(C.gray)
                }
                .frame(width: 48)
                VStack(alignment: .leading, spacing: 6) {
                    Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        VerdictBadge(exp: e)
                        if e.roundCount > 1 { Text("\(e.roundCount)회").font(.caption).foregroundStyle(C.gray) }
                    }
                }
                Spacer(minLength: 6)
                chevron
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        case "E":
            let n = m.store.swings(ofExp: e.id)
            VStack(alignment: .leading, spacing: 10) {
                Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    Text(verdictName(e)).font(.caption.weight(.semibold)).foregroundStyle(verdictColor(e))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(verdictColor(e).opacity(0.15), in: Capsule())
                    Text(dateText(e)).font(.caption).foregroundStyle(C.gray)
                    Spacer(minLength: 4)
                    MiniDots(vals: n.map(\.imp)).frame(width: 70, height: 18)
                    chevron
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        default:   // A. 지금
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    VerdictBadge(exp: e)
                }
                HStack {
                    Text(dateText(e)).font(.caption).foregroundStyle(C.gray)
                    Spacer()
                    chevron
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
    }
}

extension CardConceptsView {
    /// 부품 1(왼쪽 첫 자리)만 바꾼 줄: 오른쪽은 문장 + 아래 줄 + ▾ 로 같음
    @ViewBuilder func leftAnchorRow(_ e: PExp, kind: String) -> some View {
        let d = Date(timeIntervalSince1970: e.lastStart / 1000)
        let c = Calendar.current.dateComponents([.month, .day, .weekday], from: d)
        let vc = verdictColor(e)
        let week = ["일", "월", "화", "수", "목", "금", "토"][(c.weekday ?? 1) - 1]
        HStack(spacing: 14) {
            switch kind {
            case "1":
                RoundedRectangle(cornerRadius: 2).fill(vc).frame(width: 4).frame(maxHeight: .infinity)
            default:
                VStack(spacing: 0) {
                    Text("\(c.day ?? 0)").font(.num(22, .bold))
                    Text("\(c.month ?? 0)월 " + week).font(.caption2).foregroundStyle(kind == "3" ? vc : C.gray)
                }
                .frame(width: 50, height: 50)
                .background(kind == "3" ? vc.opacity(0.16) : C.raised, in: RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                let parts = (kind == "1" ? [Fmt.dayLabel(PracticeStore.day(e.lastStart))] : []) + (e.roundCount > 1 ? ["\(e.roundCount)회"] : [])
                HStack(spacing: 6) {
                    if !parts.isEmpty { Text(parts.joined(separator: " · ") + (kind == "2" ? "" : " ·")) }
                    if kind == "2" {
                        HStack(spacing: 4) { Circle().fill(vc).frame(width: 6, height: 6); Text(verdictName(e)).foregroundStyle(vc) }
                    } else {
                        Text(verdictName(e)).foregroundStyle(vc)
                    }
                }
                .font(.caption).foregroundStyle(C.gray)
            }
            Spacer(minLength: 6)
            chevron
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}

extension CardConceptsView {
    /// 날짜별 묶음 시안: 다시 한 실험은 마지막으로 한 날 아래
    var groupedList: some View {
        let all = m.store.data.exps.sorted { $0.lastStart > $1.lastStart }
        var days: [(String, [PExp])] = []
        for e in all {
            let d = PracticeStore.day(e.lastStart)
            if let i = days.firstIndex(where: { $0.0 == d }) { days[i].1.append(e) } else { days.append((d, [e])) }
        }
        return VStack(spacing: 12) {
            ForEach(Array(days.prefix(5).enumerated()), id: \.offset) { _, g in
                dayGroup(day: g.0, exps: g.1)
            }
        }
    }

    private var bw: CGFloat { only == "t4" ? 42 : 50 }
    private func block(_ day: String, dim: Bool = false) -> some View {
        let d = Fmt.md(day).split(separator: "/")
        let w = Fmt.dayLabel(day).suffix(3).dropFirst().dropLast()
        return VStack(spacing: 0) {
            Text(String(d.last ?? "")).font(.num(only == "t4" ? 19 : 22, .bold))
            Text("\(d.first ?? "")월 \(w)").font(.system(size: only == "t4" ? 10 : 11)).foregroundStyle(C.gray)
        }
        .frame(width: bw, height: bw)
        .background(C.raised, in: RoundedRectangle(cornerRadius: 10))
        .opacity(dim ? 0.35 : 1)
    }

    private func verdictIcon(_ e: PExp) -> String {
        if e.ended == nil { return "circle.dotted" }
        switch Verdict(rawValue: e.verdict ?? "") {
        case .ok: return "checkmark.circle.fill"
        case .unk: return "questionmark.circle.fill"
        case .no: return "xmark.circle.fill"
        case nil: return "circle.dashed"
        }
    }

    /// 판단 표시 시안(v1~v4)에 따라 카드 한 장. g1~g3는 v1 모양
    private func card(_ e: PExp) -> some View {
        Group {
            if only.hasPrefix("l") || only.hasPrefix("t") { layoutCard(e) } else { oldCard(e) }
        }
    }

    /// 제목 바로 밑 메모 + 판단 위치 시안 (l1~l4)
    private func layoutCard(_ e: PExp) -> some View {
        let vc = verdictColor(e)
        let n = m.store.swings(ofExp: e.id).count
        let meta = ["스윙 \(n)"] + (e.roundCount > 1 ? ["\(e.roundCount)회"] : [])
        let memo = e.memo.isEmpty ? nil : e.memo
        let lay = only.hasPrefix("t") ? "l4" : only
        let small = only == "t2" || only == "t4"
        let titleFont: Font = small ? .subheadline.weight(.semibold)
            : only == "t3" ? .system(size: e.text.count > 24 ? 14 : e.text.count > 16 ? 15.5 : 17, weight: .semibold)
            : .body.weight(.semibold)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if lay == "l4" {
                    (Text(verdictName(e)).foregroundColor(vc).fontWeight(.semibold) + Text(" · " + meta.joined(separator: " · ")))
                        .font(.caption).foregroundStyle(C.gray)
                }
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if lay == "l2" { Circle().fill(vc).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
                    Text(e.text).font(titleFont).multilineTextAlignment(.leading).lineLimit(small ? 2 : nil)
                }
                if lay == "l3" {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5).fill(vc).frame(width: 3)
                        Text(memo ?? verdictName(e)).font(.subheadline).foregroundStyle(memo == nil ? vc : C.text2).lineLimit(1)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                } else if let memo {
                    Text(memo).font(small ? .footnote : .subheadline).foregroundStyle(C.text2).lineLimit(1)
                        .padding(.leading, lay == "l2" ? 15 : 0)
                }
                switch lay {
                case "l1":
                    HStack(spacing: 5) {
                        Circle().fill(vc).frame(width: 6, height: 6)
                        (Text(verdictName(e)).foregroundColor(vc) + Text(" · " + meta.joined(separator: " · ")))
                    }
                    .font(.caption).foregroundStyle(C.gray).padding(.top, 2)
                case "l2", "l3":
                    Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(C.gray)
                        .padding(.leading, lay == "l2" ? 15 : 0).padding(.top, 2)
                default: EmptyView()
                }
            }
            Spacer(minLength: 6)
            chevron
        }
        .padding(.vertical, 14)
    }

    private func oldCard(_ e: PExp) -> some View {
        let vc = verdictColor(e)
        let style = only.hasPrefix("v") ? only : "v1"
        let right = only.hasPrefix("r") ? only : "r1"
        let imps = m.store.swings(ofExp: e.id).map(\.imp)
        let avg = imps.isEmpty ? nil : imps.reduce(0, +) / Double(imps.count)
        let round = e.roundCount > 1 ? "\(e.roundCount)회" : nil
        return HStack(spacing: 10) {
            if style == "v3" { RoundedRectangle(cornerRadius: 1.5).fill(vc).frame(width: 3).frame(maxHeight: .infinity).padding(.vertical, 2) }
            VStack(alignment: .leading, spacing: 6) {
                Text(e.text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                switch style {
                case "v2":
                    HStack(spacing: 8) {
                        Text(verdictName(e)).font(.caption.weight(.semibold)).foregroundStyle(vc)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(vc.opacity(0.15), in: Capsule())
                        if let round { Text(round).font(.caption).foregroundStyle(C.gray) }
                    }
                case "v3", "v4":
                    if let round { Text(round).font(.caption).foregroundStyle(C.gray) }
                default:
                    let sw = m.store.swings(ofExp: e.id)
                    HStack(spacing: 6) {
                        if let round { Text(round + " ·").foregroundStyle(C.gray) }
                        Circle().fill(vc).frame(width: 6, height: 6)
                        Text(verdictName(e)).foregroundStyle(vc)
                        if only == "b2" || only == "b3" { Text("· 스윙 \(sw.count)").foregroundStyle(C.gray) }
                        if only == "b3", sw.contains(where: { $0.pred != nil }) { Text("· 적중 " + Fmt.pct(sw.predAccuracy)).foregroundStyle(C.gray) }
                    }
                    .font(.caption)
                    if only == "b4", !e.memo.isEmpty {
                        Text(e.memo).font(.caption).foregroundStyle(C.gray).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 6)
            if style == "v4" { Image(systemName: verdictIcon(e)).font(.title3).foregroundStyle(vc) }
            switch right {
            case "r2":
                MiniDots(vals: imps).frame(width: 56, height: 22)
                chevron
            case "r3":
                if let avg { Text(Fmt.deg(avg)).font(.num(17, .semibold)).foregroundStyle(FaceClass(avg).color) }
                chevron
            case "r4":
                VStack(alignment: .trailing, spacing: 4) {
                    if let avg { Text(Fmt.deg(avg)).font(.num(17, .semibold)).foregroundStyle(FaceClass(avg).color) }
                    MiniDots(vals: imps).frame(width: 56, height: 16)
                }
            default:
                chevron
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 14)
    }

    @ViewBuilder private func dayGroup(day: String, exps: [PExp]) -> some View {
        switch only {
        case "g2":
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 6) {
                    block(day)
                    if exps.count > 1 { Rectangle().fill(C.line).frame(width: 2).frame(maxHeight: .infinity) }
                }
                .padding(.top, 14)
                VStack(spacing: 0) {
                    ForEach(Array(exps.enumerated()), id: \.element.id) { k, e in
                        if k > 0 { Divider().overlay(C.line) }
                        card(e)
                    }
                }
            }
            .padding(.horizontal, 16)
            .background(C.card, in: RoundedRectangle(cornerRadius: 14))
        case "g3":
            VStack(spacing: 0) {
                ForEach(Array(exps.enumerated()), id: \.element.id) { k, e in
                    if k > 0 { Divider().overlay(C.line).padding(.leading, 64) }
                    HStack(spacing: 14) { block(day, dim: k > 0); card(e) }
                }
            }
            .padding(.horizontal, 16)
            .background(C.card, in: RoundedRectangle(cornerRadius: 14))
        default:   // g1
            VStack(spacing: 0) {
                ForEach(Array(exps.enumerated()), id: \.element.id) { k, e in
                    if k > 0 { Divider().overlay(C.line).padding(.leading, bw + (only == "t4" ? 12 : 14)) }
                    HStack(alignment: .top, spacing: only == "t4" ? 12 : 14) {
                        if k == 0 { block(day).padding(.top, 12) } else { Color.clear.frame(width: bw, height: 1) }
                        card(e)
                    }
                }
            }
            .padding(.horizontal, 16)
            .background(C.card, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// 임팩트 미니 점 (−6~+6°, 가운데 ±2° 띠)
struct MiniDots: View {
    let vals: [Double]
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let y = { (v: Double) in CGFloat((6 - max(-6, min(6, v))) / 12) * h }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(C.green.opacity(0.18)).frame(height: y(-2) - y(2)).offset(y: y(2))
                ForEach(Array(vals.enumerated()), id: \.offset) { i, v in
                    Circle().fill(FaceClass(v).color).frame(width: 4, height: 4)
                        .offset(x: vals.count <= 1 ? w / 2 : CGFloat(i) / CGFloat(vals.count - 1) * (w - 4), y: y(v) - 2)
                }
            }
        }
    }
}
#endif
