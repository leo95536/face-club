import Charts
import SwiftUI

// MARK: - 점 흐름 (임팩트를 순서대로. 초록 띠 = ±2°)

struct DotVal: Identifiable {
    let id: Int
    let v: Double
    var masked = false
    var dim = false
    var star = false
}
struct DotGroup { let from: Int; let to: Int; let label: String }
struct DotMean { let from: Int; let to: Int; let v: Double; var label: String? }

struct DotsChart: View {
    let vals: [DotVal]
    var groups: [DotGroup] = []
    var means: [DotMean] = []
    var height: CGFloat = 170
    var axis = true
    /// 점을 눌러 스윙 고르기 (있으면 점에 흰 테두리 = 눌러지는 점)
    var selected: Int? = nil
    var onSelect: ((Int) -> Void)? = nil
    var scrub = false              // 옆으로 쓸어서도 고르기
    var headroom: CGFloat = 0      // 그래프 위 빈 띠 (안에 올린 안내가 점을 가리지 않게)

    private var lim: Double {
        max(6, ((vals.filter { !$0.masked }.map { abs($0.v) }.max() ?? 0) + 1).rounded(.up))
    }
    private var xMax: Double { Double(max(vals.count, 1)) - 0.5 }
    private var dot: CGFloat { vals.count > 40 ? 18 : vals.count > 20 ? 30 : 50 }

    var body: some View {
        let lim = lim
        Chart {
            RectangleMark(xStart: .value("x", -0.5), xEnd: .value("x", xMax), yStart: .value("y", -2), yEnd: .value("y", 2))
                .foregroundStyle(C.green.opacity(0.13))
            ForEach(Array(groups.enumerated()), id: \.offset) { k, g in
                RectangleMark(xStart: .value("x", Double(g.from) - 0.5), xEnd: .value("x", Double(g.to) + 0.5),
                              yStart: .value("y", -lim), yEnd: .value("y", lim))
                    .foregroundStyle(Color.white.opacity(k % 2 == 0 ? 0.04 : 0.001))
                    .annotation(position: .top, spacing: 2) { Text(g.label).font(.caption2).foregroundStyle(C.gray) }
            }
            RuleMark(y: .value("0", 0)).foregroundStyle(Color.white.opacity(0.12))
            if let sel = selected, sel < vals.count {
                RuleMark(x: .value("sel", Double(sel))).foregroundStyle(Color.white.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(Array(means.enumerated()), id: \.offset) { _, m in
                RuleMark(xStart: .value("x", Double(m.from) - 0.4), xEnd: .value("x", Double(m.to) + 0.4), y: .value("m", m.v))
                    .foregroundStyle(.white).lineStyle(StrokeStyle(lineWidth: 2))
                    .annotation(position: .trailing, spacing: 4) {
                        if let l = m.label { Text(l).font(.caption.bold()).foregroundStyle(.white) }
                    }
            }
            ForEach(vals) { d in
                if d.masked {
                    PointMark(x: .value("i", Double(d.id)), y: .value("v", -lim * 0.9))
                        .symbol { Circle().strokeBorder(C.gray, lineWidth: 1.5).frame(width: 8, height: 8) }
                } else if onSelect != nil {
                    let on = d.id == selected
                    let size: CGFloat = on ? 16 : (vals.count > 40 ? 8 : vals.count > 20 ? 10 : 12)
                    PointMark(x: .value("i", Double(d.id)), y: .value("v", max(-lim, min(lim, d.v))))
                        .symbol {
                            Circle().fill(FaceClass(d.v).color.opacity(d.dim ? 0.4 : 1))
                                .overlay(Circle().stroke(Color.white.opacity(on ? 1 : 0.55), lineWidth: on ? 2.5 : 1))
                                .frame(width: size, height: size)
                        }
                        .annotation(position: .top, spacing: 1) {
                            if d.star { Image(systemName: "star.fill").font(.system(size: 7)).foregroundStyle(C.gold) }
                        }
                } else {
                    PointMark(x: .value("i", Double(d.id)), y: .value("v", max(-lim, min(lim, d.v))))
                        .foregroundStyle(FaceClass(d.v).color.opacity(d.dim ? 0.4 : 1))
                        .symbolSize(dot)
                        .annotation(position: .top, spacing: 1) {
                            if d.star { Image(systemName: "star.fill").font(.system(size: 7)).foregroundStyle(C.gold) }
                        }
                }
            }
        }
        .chartXScale(domain: -0.5...xMax)
        // 위 빈 띠는 y 범위를 위로 늘려서 만듦 (눈금 글자와 점이 어긋나지 않게)
        .chartYScale(domain: -lim...(lim + (headroom > 0 ? 2 * lim * Double(headroom / max(height - headroom - 20, 40)) : 0)))
        .chartXAxis(.hidden)
        .chartOverlay { proxy in
            if onSelect != nil {
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { pick($0, proxy, geo) }
                        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { v in
                            if scrub && abs(v.translation.width) > abs(v.translation.height) { pick(v.location, proxy, geo) }
                        })
                }
            }
        }
        .chartYAxis {
            if axis {
                AxisMarks(position: .leading, values: [-lim, 0, lim]) { v in
                    AxisValueLabel { Text(Fmt.tick(v.as(Double.self) ?? 0)).font(.caption2).foregroundStyle(C.gray) }
                }
            }
        }
        .frame(height: height)
        .padding(.vertical, groups.isEmpty ? 6 : 14).padding(.horizontal, 8)
        .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
    }
}

extension DotsChart {
    fileprivate func pick(_ loc: CGPoint, _ proxy: ChartProxy, _ geo: GeometryProxy) {
        guard let pf = proxy.plotFrame else { return }
        let x = loc.x - geo[pf].origin.x
        guard let v: Double = proxy.value(atX: x) else { return }
        let i = max(0, min(vals.count - 1, Int(v.rounded())))
        if i != selected || !scrub { onSelect?(i) }
    }
}

// MARK: - 성장 그래프 (⑦ H4): 하루 평균 점 + 흩어짐 띠 + 예측 맞은 비율 점선

struct GrowthChart: View {
    let stats: [PracticeStore.DayStat]
    var height: CGFloat = 230

    var body: some View {
        let lim = max(6, (stats.map { abs($0.mean) + $0.sd }.max() ?? 0).rounded(.up))
        let accY = { (a: Double) in -lim + 2 * lim * a }
        let step = max(1, Int((Double(stats.count) / 6).rounded(.up)))
        Chart {
            RectangleMark(xStart: .value("x", -0.5), xEnd: .value("x", Double(stats.count) - 0.5), yStart: .value("y", -2), yEnd: .value("y", 2))
                .foregroundStyle(C.green.opacity(0.13))
            ForEach(Array(stats.enumerated()), id: \.offset) { i, s in
                if stats.count == 1 {
                    RectangleMark(x: .value("i", Double(i)), yStart: .value("lo", s.mean - s.sd), yEnd: .value("hi", s.mean + s.sd), width: 20)
                        .foregroundStyle(Color.white.opacity(0.18))
                } else {
                    AreaMark(x: .value("i", Double(i)), yStart: .value("lo", s.mean - s.sd), yEnd: .value("hi", s.mean + s.sd))
                        .foregroundStyle(Color.white.opacity(0.16))
                }
            }
            ForEach(Array(stats.enumerated()).filter { $0.element.nPred >= 3 }, id: \.offset) { i, s in
                LineMark(x: .value("i", Double(i)), y: .value("acc", accY(s.acc)), series: .value("s", "acc"))
                    .foregroundStyle(C.gold).lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
            ForEach(Array(stats.enumerated()), id: \.offset) { i, s in
                PointMark(x: .value("i", Double(i)), y: .value("m", s.mean))
                    .foregroundStyle(FaceClass(s.mean).color).symbolSize(70)
            }
        }
        .chartXScale(domain: -0.5...(Double(max(stats.count, 1)) - 0.5))
        .chartYScale(domain: -lim...lim)
        .chartXAxis {
            AxisMarks(values: Array(stride(from: 0, to: stats.count, by: step)).map(Double.init)) { v in
                AxisValueLabel {
                    let i = Int(v.as(Double.self) ?? 0)
                    if i < stats.count { Text(Fmt.md(stats[i].day)).font(.caption2).foregroundStyle(C.gray) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [-lim, 0, lim]) { v in
                AxisValueLabel { Text(Fmt.tick(v.as(Double.self) ?? 0)).font(.caption2).foregroundStyle(C.gray) }
            }
            AxisMarks(position: .trailing, values: [-lim, 0, lim]) { v in
                AxisValueLabel {
                    let y = v.as(Double.self) ?? 0
                    Text(y > 0 ? "100%" : y < 0 ? "0%" : "50%").font(.caption2).foregroundStyle(C.gold)
                }
            }
        }
        .frame(height: height)
        .padding(10)
        .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 열림 곡선 (스윙 시작 → 끝, 세로 점선 = 임팩트)

struct CurveLine: Identifiable {
    let id: String
    let curve: [Double]
    let ti: Double
    let color: Color
    var dashed = false
}

struct CurveChart: View {
    let lines: [CurveLine]
    var height: CGFloat = 150

    var body: some View {
        let all = lines.flatMap(\.curve)
        let lo = ((min(-10, all.min() ?? 0)) / 10).rounded(.down) * 10
        let hi = ((max(10, all.max() ?? 0)) / 10).rounded(.up) * 10
        Chart {
            RectangleMark(xStart: .value("x", 0), xEnd: .value("x", 1), yStart: .value("y", -2), yEnd: .value("y", 2))
                .foregroundStyle(C.green.opacity(0.13))
            ForEach(lines) { l in
                ForEach(Array(l.curve.enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("u", Double(i) / Double(max(1, l.curve.count - 1))), y: .value("v", v), series: .value("s", l.id))
                        .foregroundStyle(l.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: l.dashed ? [5, 4] : []))
                }
                RuleMark(x: .value("ti", l.ti))
                    .foregroundStyle(l.color.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
        }
        .chartXScale(domain: 0...1)
        .chartYScale(domain: lo...hi)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: [lo, 0, hi]) { v in
                AxisValueLabel { Text(Fmt.tick(v.as(Double.self) ?? 0)).font(.caption2).foregroundStyle(C.gray) }
            }
        }
        .frame(height: height)
        .overlay(alignment: .bottom) {
            HStack { Text("어드레스"); Spacer(); Text("피니시") }.font(.caption2).foregroundStyle(C.gray).offset(y: 12).padding(.leading, 30)
        }
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 20)
        .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
    }
}
