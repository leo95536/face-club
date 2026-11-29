import SwiftUI

/// 디자인 규칙 (docs/design/research.md, 11/29): 검정 바탕 + iOS 다크 회색 단계, 색은 판정·데이터에만
enum C {
    static let bg = Color(hex: 0x000000)
    static let card = Color(hex: 0x1C1C1E)      // 그룹 상자
    static let deep = Color(hex: 0x141416)      // 그룹 안 그래프 바탕 (아주 살짝만 다름)
    static let line = Color(hex: 0x38383A)      // 구분선
    static let raised = Color(hex: 0x2C2C2E)    // 보조 버튼·입력
    static let sel = Color(hex: 0x48484A)       // 분할 버튼 선택
    static let text2 = Color(hex: 0xEBEBF5, alpha: 0.86)
    static let gray = Color(hex: 0x8E8E93)
    // 판정색: 채도를 낮춘 세 가지 (열림·스퀘어·닫힘)
    static let red = Color(hex: 0xFF7A59)
    static let green = Color(hex: 0x34D399)
    static let sky = Color(hex: 0x5AA9FF)
    static let gold = Color(hex: 0xFFD60A)      // 임팩트·별
    static let blue = Color.white               // (예전 파란 주 버튼 자리) 이제 주 버튼은 흰색
    static let okGreen = Color.white
    static let link = Color(hex: 0xEBEBF5, alpha: 0.9)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

extension FaceClass {
    var color: Color { switch self { case .o: C.red; case .s: C.green; case .c: C.sky } }
}

enum Fmt {
    /// +1.2° / −0.8° / 0.0°
    static func deg(_ v: Double) -> String {
        guard v.isFinite else { return "--" }
        let sign = v > 0.05 ? "+" : (v < -0.05 ? "−" : "")
        return sign + String(format: "%.1f°", abs(v))
    }
    static func pct(_ a: Double) -> String { a.isFinite ? "\(Int((a * 100).rounded()))%" : "—" }
    static func int(_ v: Double) -> String { String(Int(v.rounded())) }
    static func tick(_ v: Double) -> String { (v > 0 ? "+" : v < 0 ? "−" : "") + "\(Int(abs(v)))°" }

    private static let parse: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func date(_ day: String) -> Date { parse.date(from: day) ?? Date() }
    /// 11/29
    static func md(_ day: String) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date(day))
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }
    /// 11/29 (일)
    static func dayLabel(_ day: String) -> String {
        let w = Calendar.current.component(.weekday, from: date(day))
        return md(day) + " (" + ["일", "월", "화", "수", "목", "금", "토"][w - 1] + ")"
    }
    /// 10:14
    static func hm(_ ms: Double) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: ms / 1000))
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

// MARK: - 작은 부품

extension Font {
    /// 주인공 숫자: 둥근 + 고정폭 숫자 (Apple 운동·Flighty)
    static func num(_ size: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: size, weight: w, design: .rounded).monospacedDigit() }
}

/// 섹션 머리말: 작은 회색 명사 (Apple 건강)
struct SectionHeader: View {
    let text: String
    var trailing: String? = nil
    init(_ text: String, trailing: String? = nil) { self.text = text; self.trailing = trailing }
    var body: some View {
        HStack {
            Text(text).font(.footnote.weight(.semibold)).foregroundStyle(C.gray)
            Spacer()
            if let trailing { Text(trailing).font(.footnote).foregroundStyle(C.gray) }
        }
        .padding(.horizontal, 4)
    }
}

/// 분할 버튼 (iOS 세그먼트 모양: 둥근 사각, 선택은 밝은 회색)
struct Toggles<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var sel: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { item in
                Button { withAnimation(.snappy(duration: 0.2)) { sel = item.0 } } label: {
                    Text(item.1).font(.footnote.weight(.semibold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(sel == item.0 ? .white : C.gray)
                        .background(sel == item.0 ? C.sel : .clear, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(C.card, in: RoundedRectangle(cornerRadius: 9))
    }
}

struct ToggleChip: View {
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 11).padding(.vertical, 8)
                .foregroundStyle(on ? .white : C.gray)
                .background(on ? C.sel : C.card, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}

/// 주 버튼 = 흰 알약(검정 글자), 보조 = 회색 알약 (Nike·WHOOP)
struct BigButtonStyle: ButtonStyle {
    var color: Color = .white
    var fg: Color = .black
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(fg)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
    }
}

extension ButtonStyle where Self == BigButtonStyle {
    static var big: BigButtonStyle { BigButtonStyle() }
    static var bigGhost: BigButtonStyle { BigButtonStyle(color: C.raised, fg: .white) }
    static var bigGreen: BigButtonStyle { BigButtonStyle() }
}

/// 판단: 색 점 + 한 단어 (Flighty·Daylio)
extension PExp {
    /// 판단 글자와 색 (진행 중 / 좋았음 / 모르겠음 / 아님 / 판단 없음)
    var verdictLook: (String, Color) {
        if ended == nil { return ("진행 중", .white) }
        switch Verdict(rawValue: verdict ?? "") {
        case .ok: return ("좋았음", C.green)
        case .unk: return ("모르겠음", C.gold)
        case .no: return ("아님", C.red)
        case nil: return ("판단 없음", C.gray)
        }
    }
}

/// 날짜 블록: 큰 일 + "11월 일" (실험 목록 왼쪽, 레오 11/29 G1)
struct DateBlock: View {
    let day: String
    var body: some View {
        let d = Fmt.date(day)
        let c = Calendar.current.dateComponents([.month, .day, .weekday], from: d)
        VStack(spacing: 0) {
            Text("\(c.day ?? 0)").font(.num(22, .bold))
            Text("\(c.month ?? 0)월 " + ["일", "월", "화", "수", "목", "금", "토"][(c.weekday ?? 1) - 1]).font(.system(size: 11)).foregroundStyle(C.gray)
        }
        .frame(width: DateBlock.size, height: DateBlock.size)
        .background(C.raised, in: RoundedRectangle(cornerRadius: 10))
    }
    static let size: CGFloat = 50
    static let gap: CGFloat = 14
}

struct VerdictBadge: View {
    let exp: PExp
    var body: some View {
        let (t, c) = exp.verdictLook
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text(t).font(.caption.weight(.semibold)).foregroundStyle(c)
        }
        .fixedSize()
    }
}

/// 접힌 목록 열기 줄
struct MoreRow: View {
    let closed: String
    @Binding var open: Bool
    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            HStack {
                Text(open ? "접기" : closed).font(.subheadline.weight(.semibold)).foregroundStyle(C.link)
                Spacer()
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(C.gray)
            }
            .padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct InputBox: View {
    let placeholder: String
    @Binding var text: String
    var lines: ClosedRange<Int> = 2...6
    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(lines)
            .padding(14)
            .background(C.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

extension View {
    func cardStyle() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }
    func screenBackground() -> some View { background(C.bg.ignoresSafeArea()) }
}
