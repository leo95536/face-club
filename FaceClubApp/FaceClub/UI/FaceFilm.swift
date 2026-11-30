import Charts
import SwiftUI

/// ① 샤프트 끝에서 내려다본 페이스 8컷 (2D). 스윙 동작은 빼고 샤프트를 축으로 돈 양(열림)만:
///   점선 ↑ = 어드레스 때 페이스 방향, 굵은 선 = 페이스, 분홍 화살표 = 페이스가 보는 쪽. 오른쪽으로 돌면 열림(+)
struct FaceStrip: View {
    let film: Film
    let current: Int
    var onTap: ((Int) -> Void)? = nil
    static let short = ["어드", "테이크", "하프", "톱", "다운", "임팩트", "팔로", "피니시"]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("샤프트 끝에서 본 페이스 · ┆ = 어드레스 때 방향, 오른쪽으로 돌면 열림").font(.caption2).foregroundStyle(C.gray)
            HStack(spacing: 4) {
                ForEach(0..<film.cuts.count, id: \.self) { k in cell(k) }
            }
        }
    }

    private func cell(_ k: Int) -> some View {
        let c = film.cuts[k]
        let on = k == current
        return Button { onTap?(k) } label: {
            VStack(spacing: 1) {
                Canvas { ctx, size in
                    let cx = size.width / 2, cy = size.height / 2, r = min(size.width, size.height) / 2 - 2
                    let ctr = CGPoint(x: cx, y: cy)
                    var ref = Path(); ref.move(to: ctr); ref.addLine(to: CGPoint(x: cx, y: cy - r))
                    ctx.stroke(ref, with: .color(C.gray.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    let a = c.open * .pi / 180
                    let v = CGPoint(x: cos(a), y: sin(a))            // 페이스 선 (시계 방향으로 a)
                    let n = CGPoint(x: sin(a), y: -cos(a))           // 페이스가 보는 쪽
                    let L = r * 0.75
                    var face = Path()
                    face.move(to: CGPoint(x: cx - v.x * L, y: cy - v.y * L)); face.addLine(to: CGPoint(x: cx + v.x * L, y: cy + v.y * L))
                    ctx.stroke(face, with: .color(C.text), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    let tip = CGPoint(x: cx + n.x * r, y: cy + n.y * r)
                    var arrow = Path(); arrow.move(to: ctr); arrow.addLine(to: tip)
                    let pink = Color(IronModel.arrowColor)
                    ctx.stroke(arrow, with: .color(pink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    let back = CGPoint(x: -n.x * 6, y: -n.y * 6), side = CGPoint(x: -n.y * 4, y: n.x * 4)
                    var head = Path()
                    head.move(to: tip)
                    head.addLine(to: CGPoint(x: tip.x + back.x + side.x, y: tip.y + back.y + side.y))
                    head.addLine(to: CGPoint(x: tip.x + back.x - side.x, y: tip.y + back.y - side.y))
                    head.closeSubpath()
                    ctx.fill(head, with: .color(pink))
                }
                .frame(height: 40)
                Text(Self.short[min(k, 7)]).font(.system(size: 9)).foregroundStyle(on ? C.text : C.gray).lineLimit(1).minimumScaleFactor(0.7)
                Text(Fmt.deg(c.open)).font(.system(size: 10, weight: .heavy)).foregroundStyle(FaceClass(c.open).color).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(on ? C.raised : C.deep, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Color(IronModel.arrowColor) : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

/// ② 열림 곡선 (스윙 시작 → 끝). 백스윙 주황, 다운스윙 보라, 분홍 커서 = 지금 재생 중인 곳
struct OpenCurve: View {
    let film: Film
    let pos: Double
    /// 기준 스윙 (점선으로 겹침). 길이가 달라 x는 0~1로 맞춤
    var base: Film? = nil
    var title: String? = nil

    var body: some View {
        let sm = film.samples
        let iTop = film.cuts[3].i
        let opens = sm.map(\.open) + (base?.samples.map(\.open) ?? [])
        let lo = (min(-10, opens.min() ?? 0) / 10).rounded(.down) * 10, hi = (max(10, opens.max() ?? 0) / 10).rounded(.up) * 10
        let i0 = min(Int(pos), sm.count - 1), i1 = min(i0 + 1, sm.count - 1)
        let cur = sm[i0].open + (sm[i1].open - sm[i0].open) * (pos - Double(i0))
        VStack(alignment: .leading, spacing: 2) {
            Text(title ?? "열림 곡선 · 지금 " + Fmt.deg(cur)).font(.caption2).foregroundStyle(C.gray)
            let nx = { (i: Double) in i / Double(max(1, sm.count - 1)) }
            Chart {
                if let b = base {
                    let bs = b.samples
                    ForEach(0..<bs.count, id: \.self) { i in
                        LineMark(x: .value("i", Double(i) / Double(max(1, bs.count - 1))), y: .value("o", bs[i].open), series: .value("p", "base"))
                            .foregroundStyle(C.gray).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                }
                RuleMark(y: .value("0", 0)).foregroundStyle(C.text.opacity(0.2)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ForEach(0...iTop, id: \.self) { i in
                    LineMark(x: .value("i", nx(Double(i))), y: .value("o", sm[i].open), series: .value("p", "back"))
                        .foregroundStyle(Color(Scene3D.backColor)).lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                ForEach(iTop..<sm.count, id: \.self) { i in
                    LineMark(x: .value("i", nx(Double(i))), y: .value("o", sm[i].open), series: .value("p", "down"))
                        .foregroundStyle(Color(Scene3D.downColor)).lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                if let imp = film.impact {
                    PointMark(x: .value("i", nx(Double(imp.i))), y: .value("o", imp.open)).foregroundStyle(C.gold).symbolSize(40)
                }
                RuleMark(x: .value("pos", nx(pos))).foregroundStyle(Color(IronModel.arrowColor).opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("pos", nx(pos)), y: .value("o", cur)).foregroundStyle(Color(IronModel.arrowColor)).symbolSize(70)
            }
            .chartXScale(domain: 0...1)
            .chartYScale(domain: lo...hi)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [lo, 0, hi]) { v in
                    AxisValueLabel { Text(Fmt.tick(v.as(Double.self) ?? 0)).font(.caption2).foregroundStyle(C.gray) }
                }
            }
            .frame(height: 100)
            .padding(.vertical, 8)   // 위아래 눈금 글자가 제목·아래 글자와 겹치지 않게
            HStack { Text("어드레스"); Spacer(); Text("톱"); Spacer(); Text("피니시") }.font(.caption2).foregroundStyle(C.gray)
        }
        .padding(8)
        .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
    }
}
