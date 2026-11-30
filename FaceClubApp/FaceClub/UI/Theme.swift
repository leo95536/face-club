import SwiftUI

/// 디자인 규칙 (docs/design/research.md, 11/29): iOS 회색 단계, 색은 판정·데이터에만.
/// 라이트 / 다크 둘 다 (레오 11/30: 기본은 라이트). dyn(다크, 라이트)
enum C {
    static let bg = dyn(0x000000, 0xF2F2F7)
    static let card = dyn(0x1C1C1E, 0xFFFFFF)      // 그룹 상자
    static let deep = dyn(0x141416, 0xF4F4F7)      // 그룹 안 그래프 바탕 (아주 살짝만 다름)
    static let line = dyn(0x38383A, 0xE2E2E7)      // 구분선
    static let raised = dyn(0x2C2C2E, 0xEDEDF1)    // 보조 버튼·입력·섹션 바탕
    static let sel = dyn(0x48484A, 0xFFFFFF)       // 분할 버튼 선택
    static let track = dyn(0x1C1C1E, 0xE3E3E8)     // 분할 버튼 바탕 (라이트에선 흰 상자 위에서도 보이게 회색)
    static let text = dyn(0xFFFFFF, 0x1C1C1E)      // 본문 글자 (예전 .white)
    static let onText = dyn(0x000000, 0xFFFFFF)    // 본문 색 바탕(주 버튼) 위 글자
    static let text2 = dyn(0xEBEBF5, 0x3C3C43, alpha: 0.86)
    static let gray = dyn(0x8E8E93, 0x8A8A8E)
    // 판정색: 채도를 낮춘 세 가지 (열림·스퀘어·닫힘). 라이트에선 흰 바탕에서 읽히게 조금 진하게
    static let red = dyn(0xFF7A59, 0xE5532F)
    static let green = dyn(0x34D399, 0x0E9F6E)
    static let sky = dyn(0x5AA9FF, 0x2B7BDA)
    static let gold = dyn(0xFFD60A, 0xD9A100)      // 임팩트·별
    static let blue = text                         // (예전 파란 주 버튼 자리) 주 버튼 = 본문 색
    static let okGreen = text
    static let link = dyn(0xEBEBF5, 0x3C3C43, alpha: 0.9)

    static func dyn(_ dark: UInt32, _ light: UInt32, alpha: Double = 1) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: alpha) : UIColor(hex: light, alpha: alpha) })
    }
}

/// 간격 규칙 (레오 11/30: 섹션 위아래·좌우 간격 통일). 이 값만 쓴다. docs/design/system.md
enum Space {
    static let screen: CGFloat = 16    // 화면 좌우 여백, 카드 안 좌우 여백
    static let section: CGFloat = 24   // 섹션 사이 (화면 안 큰 덩어리끼리)
    static let inner: CGFloat = 12     // 섹션 안 요소 사이
    static let tight: CGFloat = 4      // 붙어 다니는 글자 줄 사이 (라벨 ↔ 제목)
    static let card: CGFloat = 8       // 목록의 카드 사이
}

/// 글자 규칙 (레오 11/30: 디자인 시스템처럼). 이 8단계 + 숫자 4단계만 쓴다. docs/design/system.md
enum T {
    static let title = Font.title2.weight(.bold)          // 22 화면 안 큰 제목·질문 ("연습 기록", "방금 페이스는?")
    static let heading = Font.title3.weight(.bold)        // 20 주제 문장·판정 이름 (연습 머리, "스퀘어")
    static let cardTitle = Font.subheadline.weight(.semibold) // 15 카드 제목, 버튼 안 글자
    static let body = Font.subheadline                    // 15 본문, 입력
    static let sub = Font.footnote                        // 13 보조 설명, 메모 줄
    static let label = Font.caption                       // 12 머리말·섹션 머리·작은 라벨
    static let labelBold = Font.caption.weight(.semibold) // 12 판단 글자 등 강조 라벨
    static let tiny = Font.caption2                       // 11 그래프 눈금·범례
    static let tinyBold = Font.caption2.weight(.semibold) // 11 그래프 안 강조
    static let section = Font.footnote.weight(.semibold)  // 13 섹션 머리 · 토글 글자 (12/1 v2)
    static let button = Font.body.weight(.semibold)       // 17 큰 버튼 글자
    static let screen = Font.largeTitle.weight(.bold)     // 34 탭 첫 화면 큰 제목
    // 숫자 (둥근 고정폭)
    static let hero = Font.num(72, .heavy)    // 결과 큰 숫자
    static let stat = Font.num(26, .bold)     // 숫자 칸 (평균 / 스퀘어 / 예측 적중)
    static let date = Font.num(24, .bold)     // 날짜 머리
    static let value = Font.num(15, .semibold) // 목록 줄 값
}

extension UIColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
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
            Text(text).font(T.section).foregroundStyle(C.gray)
            Spacer()
            if let trailing { Text(trailing).font(T.sub).foregroundStyle(C.gray) }
        }
        .padding(.horizontal, 4)
    }
}

/// 분할 버튼 (iOS 세그먼트 모양: 둥근 사각, 선택은 밝은 회색)
struct Toggles<V: Hashable>: View {   // 값 타입 이름이 글자 규칙 T와 겹치지 않게 V
    let items: [(V, String)]
    @Binding var sel: V
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { item in
                Button { withAnimation(.snappy(duration: 0.2)) { sel = item.0 } } label: {
                    Text(item.1).font(T.section).lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(sel == item.0 ? C.text : C.gray)
                        .background(sel == item.0 ? C.sel : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .shadow(color: .black.opacity(sel == item.0 ? 0.08 : 0), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(C.track, in: RoundedRectangle(cornerRadius: 9))
    }
}

struct ToggleChip: View {
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            Text(title).font(T.section).lineLimit(1).fixedSize()
                .padding(.horizontal, 11).padding(.vertical, 8)
                .foregroundStyle(on ? C.text : C.gray)
                .background(on ? C.sel : C.card, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}

/// 주 버튼 = 흰 알약(검정 글자), 보조 = 회색 알약 (Nike·WHOOP)
struct BigButtonStyle: ButtonStyle {
    var color: Color = C.text
    var fg: Color = C.onText
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.button)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(fg)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
    }
}

extension ButtonStyle where Self == BigButtonStyle {
    static var big: BigButtonStyle { BigButtonStyle() }
    static var bigGhost: BigButtonStyle { BigButtonStyle(color: C.raised, fg: C.text) }
    static var bigGreen: BigButtonStyle { BigButtonStyle() }
}

/// 판단: 색 점 + 한 단어 (Flighty·Daylio)
extension PExp {
    /// 판단 글자와 색 (진행 중 / 좋았음 / 모르겠음 / 아님 / 판단 없음)
    var verdictLook: (String, Color) {
        if ended == nil { return ("진행 중", C.text) }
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
            Text("\(c.day ?? 0)").font(T.date)
            Text("\(c.month ?? 0)월 " + ["일", "월", "화", "수", "목", "금", "토"][(c.weekday ?? 1) - 1]).font(T.tiny).foregroundStyle(C.gray)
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
            Text(t).font(T.labelBold).foregroundStyle(c)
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
                Text(open ? "접기" : closed).font(T.cardTitle).foregroundStyle(C.link)
                Spacer()
                Image(systemName: open ? "chevron.up" : "chevron.down").font(T.section).foregroundStyle(C.gray)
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
