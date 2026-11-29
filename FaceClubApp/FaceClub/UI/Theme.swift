import SwiftUI

/// 웹 화면과 같은 색
enum C {
    static let bg = Color(hex: 0x1A1A2E)
    static let card = Color(hex: 0x16213E)
    static let deep = Color(hex: 0x0F1629)
    static let line = Color(hex: 0x2C3A63)
    static let raised = Color(hex: 0x22305A)
    static let blue = Color(hex: 0x2B65FF)
    static let green = Color(hex: 0x51CF66)
    static let red = Color(hex: 0xFF6B6B)
    static let sky = Color(hex: 0x4DABF7)
    static let gold = Color(hex: 0xFCC419)
    static let gray = Color(hex: 0x8A94A8)
    static let okGreen = Color(hex: 0x2B8A3E)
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
    private static func date(_ day: String) -> Date { parse.date(from: day) ?? Date() }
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

/// 캡슐 토글 묶음 (웹 .pv-tg)
struct Toggles<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var sel: T
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { item in
                Button { sel = item.0 } label: {
                    Text(item.1).font(.footnote.weight(.bold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(sel == item.0 ? .white : C.gray)
                        .background(sel == item.0 ? C.line : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(C.deep, in: Capsule())
    }
}

struct ToggleChip: View {
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            Text(title).font(.footnote.weight(.bold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 11).padding(.vertical, 9)
                .foregroundStyle(on ? .white : C.gray)
                .background(on ? C.line : C.deep, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct BigButtonStyle: ButtonStyle {
    var color: Color = C.blue
    var fg: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.heavy))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(fg)
            .background(color.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 12))
    }
}

extension ButtonStyle where Self == BigButtonStyle {
    static var big: BigButtonStyle { BigButtonStyle() }
    static var bigGhost: BigButtonStyle { BigButtonStyle(color: C.raised, fg: Color(hex: 0xCCD3E0)) }
    static var bigGreen: BigButtonStyle { BigButtonStyle(color: C.okGreen) }
}

struct VerdictBadge: View {
    let exp: PExp
    var body: some View {
        let (t, c): (String, Color) = {
            if exp.ended == nil { return ("진행 중", C.sky) }
            switch Verdict(rawValue: exp.verdict ?? "") {
            case .ok: return ("좋았음", C.green)
            case .unk: return ("모르겠음", C.gold)
            case .no: return ("아님", C.red)
            case nil: return ("판단 안 함", C.gray)
            }
        }()
        Text(t).font(.caption.weight(.heavy))
            .padding(.horizontal, 9).padding(.vertical, 3)
            .foregroundStyle(c)
            .background(c.opacity(0.18), in: Capsule())
    }
}

/// 접힌 목록 열기 줄 ("스윙 N개 ›")
struct MoreRow: View {
    let closed: String
    @Binding var open: Bool
    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            Text(open ? "접기 ▴" : closed).font(.subheadline).foregroundStyle(C.sky)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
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
            .padding(12)
            .background(C.deep, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(C.line))
    }
}

extension View {
    func cardStyle() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading).background(C.card, in: RoundedRectangle(cornerRadius: 14))
    }
    func screenBackground() -> some View { background(C.bg.ignoresSafeArea()) }
}
