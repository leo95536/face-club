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
                .preferredColorScheme(.dark)   // 3D 장면 바탕이 어두워서 화면 전체를 어둡게 (D22)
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

    static func prepare(_ m: DemoModel, path: inout [DemoRoute]) {
        guard let shot = requested else { return }
        UserDefaults.standard.set(shot == "live" ? "live" : "ghost", forKey: "demo.view")
        switch shot {
        case "connected":
            m.startSim()
        case "swing":
            m.startSim()
            path = [.swing]
            // 시뮬레이터 → SensorLink → SwingAnalyzer 실제 길로 한 번 휘두름
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { m.fakeSwing(impact: 2.6) }
        case "live":   // 실시간 3D: 시뮬레이션은 페이스가 천천히 열리고 닫힘
            m.startSim()
            path = [.swing]
        default: break
        }
    }
}
#endif
