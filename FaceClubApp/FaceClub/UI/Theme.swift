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
    static let gray = dyn(0x8E8E93, 0x6C6C70)      // 보조 글자 (라이트 12/19: #8A8A8E → #6C6C70, 글자 대비 4.5:1)
    // 색 = 뜻 (12/19 색표, docs/design/system.md "색"). 화면은 이 뜻 이름만 쓴다. 한 색 = 한 뜻
    static let faceOpen = dyn(0xFF7A59, 0xE5532F)          // 열림: 큰 숫자, 게이지 열림 구간
    static let faceOpenText = dyn(0xFF7A59, 0xD0461F)      //   라이트 작은 글자
    static let faceSquare = dyn(0x34D399, 0x0E9F6E)        // 스퀘어 (±2°)
    static let faceSquareText = dyn(0x34D399, 0x0E7F58)
    static let faceClosed = dyn(0x5AA9FF, 0x2B7BDA)        // 닫힘
    static let impact = dyn(0xFFD60A, 0xD9A100)            // 임팩트에만 (노랑·금색은 다른 데 쓰지 않음)
    static let impactText = dyn(0xFFD60A, 0x8A6700)
    // 예전 이름 (본 앱 화면이 아직 씀, 값은 위와 같음)
    static let red = faceOpen
    static let green = faceSquare
    static let sky = faceClosed
    static let gold = impact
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
    static let row: CGFloat = 11       // 카드 안 한 줄 위아래 (본문 한 줄이면 약 44pt, Apple 최소 누름 높이) (D19)
    static let rowDense: CGFloat = 8   // 여러 줄이 빽빽한 목록 (스윙 줄, 순위 줄)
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
    // 숫자 (둥근 고정폭). 글자 크기 설정을 따라 커지되 상한을 둠 (D11: 본문만 커지고 숫자는 그대로라 어긋났음)
    static var hero: Font { .num(Scale.s(72, max: 1.25), .heavy) }    // 결과 큰 숫자
    static var gauge: Font { .num(Scale.s(60, max: 1.2), .heavy) }    // 게이지 가운데 숫자 (데모 스윙 화면, 12/19)
    static var stat: Font { .num(Scale.s(26, max: 1.5), .bold) }      // 숫자 칸 (평균 / 스퀘어 / 예측 적중)
    static var date: Font { .num(Scale.s(24, max: 1.5), .bold) }      // 날짜 머리
    static var value: Font { .num(Scale.s(15, max: 1.6), .semibold) } // 목록 줄 값
}

/// 글자 크기 설정 비율 (본문 기준). 숫자·별처럼 크기를 직접 정한 것에 씀
enum Scale {
    static func s(_ base: CGFloat, max: CGFloat = 1.6) -> CGFloat {
        min(UIFontMetrics(forTextStyle: .body).scaledValue(for: base), base * max)
    }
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
    var color: Color { switch self { case .o: C.faceOpen; case .s: C.faceSquare; case .c: C.faceClosed } }
    /// 작은 글자용 (라이트에서 조금 더 진함)
    var textColor: Color { switch self { case .o: C.faceOpenText; case .s: C.faceSquareText; case .c: C.faceClosed } }
    /// 3D 상자 안 (라이트에서도 어두운 상자라 다크 값)
    var color3D: UIColor { switch self { case .o: C3D.faceOpen; case .s: C3D.faceSquare; case .c: C3D.faceClosed } }
}

/// 3D 잔상·실시간 상자 색. 상자는 라이트에서도 늘 어둡다 (레오 12/19 "어둡게 두기") → 값 하나
enum C3D {
    static let swingBack = UIColor(hex: 0x636366)                  // 백스윙 길 (예전 주황)
    static let swingBackText = UIColor(hex: 0x8E8E93)              // 백스윙 글자 (어두운 3D 바탕 위 대비)
    static let swingDown = UIColor(white: 1, alpha: 0.85)          // 다운스윙 길 (예전 보라)
    static let swingFollow = UIColor(hex: 0xA1A1A6)                // 팔로스루 길 (임팩트~피니시, 다운스윙보다 한 단계 옅게)
    static let target = UIColor(hex: 0x8E8E93)                     // 목표 방향 점선 (예전 초록, 스퀘어와 겹쳐서)
    static let impact = UIColor(hex: 0xFFD60A)                     // 임팩트 고리·글자 (예전 #FCC41A)
    static let neutral = UIColor(white: 0.85, alpha: 1)            // 판정이 없는 표시 (토우 점, 움직이는 화살표)
    static let faceOpen = UIColor(hex: 0xFF7A59)
    static let faceSquare = UIColor(hex: 0x34D399)
    static let faceClosed = UIColor(hex: 0x5AA9FF)
    /// 페이스 화살표 = 그때의 판정색
    static func face(_ open: Double) -> UIColor { open.isFinite ? FaceClass(open).color3D : neutral }
}

extension C {
    /// 2D 그래프(라이트·다크 바탕) 위 스윙 길: 백스윙은 옅게, 다운스윙은 글자색으로
    static let swingBack = dyn(0x636366, 0xAEAEB2)
    static let swingDown = dyn(0xFFFFFF, 0x1C1C1E, alpha: 0.85)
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
            .lineLimit(1).minimumScaleFactor(0.7)   // 큰 글자 설정에서도 버튼 글자는 한 줄
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(fg)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
    }
}

extension ButtonStyle where Self == BigButtonStyle {
    static var big: BigButtonStyle { BigButtonStyle() }
    static var bigGhost: BigButtonStyle { BigButtonStyle(color: C.raised, fg: C.text) }
}

/// 입력 상자 (메모·문장)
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
