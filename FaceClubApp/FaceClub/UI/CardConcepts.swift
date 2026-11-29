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
                VStack(spacing: 0) {
                    ForEach(Array(exps.enumerated()), id: \.element.id) { k, e in
                        if k > 0 { Divider().overlay(C.line).padding(.leading, 16) }
                        row(e)
                    }
                }
                .background(C.card, in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
        .navigationTitle("실험 카드 시안")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String {
        ["A": "A. 지금", "B": "B. 날짜 머리말", "C": "C. 판단 색 띠", "D": "D. 날짜 블록", "E": "E. 아래 줄 요약"][only] ?? only
    }
    private var note: String {
        [
            "A": "문장 굵게 + 판단 오른쪽 위, 아래 줄에 날짜와 ▾",
            "B": "맨 위 작은 날짜(회차), 문장, 오른쪽 가운데에 판단과 ▾를 세로로 (Day One·캘린더)",
            "C": "왼쪽 판단 색 세로 띠, 문장, 아래 '날짜 · 판단' 한 줄, ▾ 가운데 (Things·Linear)",
            "D": "왼쪽 큰 날짜 블록, 오른쪽 문장과 판단, ▾ (캘린더·Strava)",
            "E": "문장, 아래 줄에 판단 알약 · 날짜 · 임팩트 미니 점 · ▾ (Arccos·WHOOP)",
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
