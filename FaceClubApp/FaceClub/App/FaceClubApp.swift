import SwiftUI

@main
struct FaceClubApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = "light"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "system" ? nil : .light)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)   // 그 이상은 숫자 칸·그래프가 깨짐 (D11)   // 기본 라이트 (레오 11/30)
                .tint(C.blue)
        }
        .onChange(of: phase) { _, p in if p != .active { model.store.saveNow() } }
    }
}

/// 센서 + 연습 기록 + 시뮬레이션 묶음
@Observable
final class AppModel {
    let link = SensorLink()
    let store = PracticeStore()
    let legacy = LegacyModel()
    private(set) var sim: Simulator?
    private(set) var simOn = false
    var simWave = false
    /// 일지에서 누른 실험(또는 "free"+날짜)을 홈에서 펼치고 그 자리로 (11/30 J3)
    var homeFocus: String?
    /// 새 연습 화면에 미리 골라 둘 문제 (문제 화면 [이 문제로 연습] 등)
    var draftProblem: String?

    func toggleWave() { simWave.toggle(); sim?.wave = simWave }

    init() {
        link.onFilm = { [weak self] f in self?.store.record(f) }
        legacy.link = link
        link.onStill = { [weak self] still in self?.legacy.onStill(still) }
        link.onZ = { [weak self] z in self?.legacy.onZ(z) }
    }

    /// 보드 없이 써 보기. 시뮬레이션 기록은 다른 파일에 쌓인다.
    func setSim(_ on: Bool) {
        guard on != simOn else { return }
        if on {
            link.disconnect()
            store.useFile("practice_sim.json")
            // 데모 기록이 비어 있으면 3주치로 채움 (레오 11/30: 데모로 모든 화면을 시험)
            if store.data.problems.isEmpty { store.data = DemoData.make(); store.saveNow() }
            let s = Simulator(link: link)
            sim = s
            simOn = true
            s.start()
        } else {
            sim?.stop()
            sim = nil
            simOn = false
            simWave = false
            store.useFile("practice.json")
        }
    }

    /// 센서 없이 둘러보기: 시뮬레이션 + 보정 완료 + 가짜 기록 11일치 + 가짜 스윙 1번(3D 잔상용)
    func startTour() {
        setSim(true)
        link.handleCal(CalStatus(state: .done, reason: 0, quality: 3.2, shaftGravity: 28))
        store.data = DemoData.make()
        store.saveNow()
        link.lastFilm = Simulator.film(impact: 0.9)
    }

    func connectTapped() {
        if simOn {
            if link.connected { sim?.stop() } else { sim?.start() }
        } else {
            link.connected || link.conn != .off ? link.disconnect() : link.connect()
        }
    }
}

enum Route: Hashable {
    case newExp, hit, confirm, settings, calibration, view3d, reference, practice8, problem(String), cue(String), backups
}

struct RootView: View {
    @Environment(AppModel.self) private var m
    @State private var path: [Route] = []
    @State private var prepared = false

    var body: some View {
        NavigationStack(path: $path) {
            MainTabs(path: $path)
                .navigationDestination(for: Route.self) { r in
                    Group {
                        switch r {
                        case .newExp: NewExpView(path: $path)
                        case .hit: HitView(path: $path)
                        case .confirm: ConfirmView(path: $path)
                        case .settings: SettingsView(path: $path)
                        case .calibration: CalibrationView(path: $path)
                        case .view3d: Swing3DView()
                        case .reference: ReferenceView()
                        case .practice8: Practice8View()
                        case .problem(let id): ProblemView(path: $path, id: id)
                        case .cue(let id): CueDetailView(path: $path, id: id)
                        case .backups: BackupView(path: $path)
                        }
                    }
                    .screenBackground()
                    .toolbarBackground(C.bg, for: .navigationBar)
                }
        }
        .onAppear {
            #if DEBUG
            if !prepared { prepared = true; DebugShots.prepare(m, path: &path) }
            #endif
        }
    }
}
