import SwiftUI

/// FaceClub 데모 (12/31 시연용): 스윙했을 때 페이스가 어떻게 움직였는지만 보여준다.
/// 화면 두 개: 연결 → 스윙. 연습 기록(문제·큐·회차·별점·백업)은 없다.
@main
struct FaceClubDemoApp: App {
    @State private var model = DemoModel()

    var body: some Scene {
        WindowGroup {
            DemoRoot()
                .environment(model)
                // 라이트·다크는 아이폰 설정을 따름 (D28, D22 바꿈). 3D 상자만 늘 어둡게
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .tint(C.text)
        }
    }
}

enum DemoRoute: Hashable { case swing }

struct DemoRoot: View {
    @Environment(DemoModel.self) private var m
    @State private var path: [DemoRoute] = []
    @State private var prepared = false

    var body: some View {
        NavigationStack(path: $path) {
            ConnectView(path: $path)
                .screenBackground()
                .navigationDestination(for: DemoRoute.self) { r in
                    switch r {
                    case .swing: SwingView(path: $path).screenBackground()
                    }
                }
        }
        .onAppear {
            #if DEBUG
            if !prepared { prepared = true; DemoShots.prepare(m, path: &path) }
            #endif
        }
    }
}

#if DEBUG
/// 개발용 캡처: `-shot connect | connected | swing | live`로 실행
enum DemoShots {
    static var requested: String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-shot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    /// `-holdLoading`: 새 스윙 로딩 가림막에서 멈춤 (캡처용)
    static var holdLoading: Bool { ProcessInfo.processInfo.arguments.contains("-holdLoading") }

    /// `-freeze 0.6`: 잔상 재생을 그 위치(0~1)에 멈춤 (재생 중 모습 캡처용)
    static var freezeAt: Double? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-freeze"), i + 1 < a.count else { return nil }
        return Double(a[i + 1])
    }

    /// `-livePose 0,0,180`: 실시간 3D 헤드를 그 자세(open, loft, lie)로 고정 (뒤집힌 모습 캡처용)
    static var livePose: Quat? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-livePose"), i + 1 < a.count else { return nil }
        let v = a[i + 1].split(separator: ",").compactMap { Double($0) }
        guard v.count == 3 else { return nil }
        return Quat.fromPose(open: v[0], loft: v[1], lie: v[2])
    }

    static func prepare(_ m: DemoModel, path: inout [DemoRoute]) {
        guard let shot = requested else { return }
        UserDefaults.standard.set(shot == "live" ? "live" : "ghost", forKey: "demo.view")
        switch shot {
        case "cal", "calpre":   // 보정 안내 캡처: 실제 클럽에 연결된 척 (`-calStep 2` = 열고 닫기)
            let a = ProcessInfo.processInfo.arguments
            let n = a.firstIndex(of: "-calStep").flatMap { $0 + 1 < a.count ? UInt8(a[$0 + 1]) : nil } ?? 2
            m.link.conn = .connected
            m.link.hasHead = true
            m.link.battery = 3.86
            m.link.cal = CalStatus(state: shot == "cal" ? (CalState(rawValue: n) ?? .openClose) : .none)
        case "connected":
            m.startSim()
        case "swing":
            m.startSim()
            path = [.swing]
            // 시뮬레이터 → SensorLink → SwingAnalyzer 실제 길로 한 번 휘두름
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { m.fakeSwing(impact: 2.6) }
        case "replay":   // 실기기 기록(swing_record.py JSON)을 그대로 넣음: `-replay 파일 -upto 초` (그 시각까지만)
            let a = ProcessInfo.processInfo.arguments
            guard let i = a.firstIndex(of: "-replay"), i + 1 < a.count,
                  let d = try? Data(contentsOf: URL(fileURLWithPath: a[i + 1])),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let qs = obj["q"] as? [[Double]], let hs = obj["h"] as? [[Double]] else { break }
            let upto = a.firstIndex(of: "-upto").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } ?? .infinity
            let link = m.link
            link.conn = .connected; link.hasHead = true; link.battery = 3.9
            link.handleCal(CalStatus(state: .done, reason: 0, quality: 3, shaftGravity: 28))
            var t = 0.0, j = 0
            link.clock = { t }
            path = [.swing]
            for r in qs where r[0] <= upto {
                t = r[0]
                while j + 1 < hs.count && hs[j + 1][0] <= t { j += 1 }
                link.handleQuat(Quat(w: r[1], x: r[2], y: r[3], z: r[4]))
                link.handleHeadAngles(open: hs[j][1], loft: hs[j][2], lie: hs[j][3])
            }
        case "live":   // 실시간 3D: 시뮬레이션은 페이스가 천천히 열리고 닫힘
            m.startSim()
            path = [.swing]
        default: break
        }
    }
}
#endif
