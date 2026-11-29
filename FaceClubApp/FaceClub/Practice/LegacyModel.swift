import Foundation
import Observation

/// 예전 기능 (웹 "레퍼런스"·"연습(8구간)" 탭과 같은 동작). 센서 Z축 각도를 쓴다 → FaceBLE01에서도 동작.
/// 레퍼런스: 8구간 자세마다 1초 멈추면 Z를 저장. 연습: 스윙 시간을 8등분해 구간 중앙의 Z와 목표를 비교.
@Observable
final class LegacyModel {
    static let zones: [(name: String, desc: String)] = [
        ("어드레스", "셋업 자세를 잡고 정지하세요 (기준점 0°)"),
        ("테이크어웨이", "클럽이 지면과 평행한 위치에서 정지하세요"),
        ("하프웨이백", "백스윙 중간, 샤프트 수직에서 정지하세요"),
        ("톱", "백스윙 최고점에서 정지하세요"),
        ("다운스윙", "다운스윙 중간, 샤프트 수직에서 정지하세요"),
        ("임팩트", "볼 타격 위치에서 정지하세요"),
        ("팔로스루", "임팩트 후 샤프트 수직에서 정지하세요"),
        ("피니시", "스윙 완료 자세에서 정지하세요"),
    ]
    static let holdSec = 1.0, advanceSec = 2.0, sampleSec = 0.095, maxSwings = 20

    enum RefPhase { case idle, waitStill, holding, captured, waitMove, done }

    struct ZoneResult { var target: Double?; var actual: Double; var deviation: Double? }
    struct Swing: Identifiable { var id: Int { num }; var num: Int; var time: Date; var results: [ZoneResult] }

    var reference: [Double?] = Array(repeating: nil, count: 8) { didSet { saveRef() } }
    var focus: Set<Int> = Set(0..<8) { didSet { UserDefaults.standard.set(Array(focus).sorted(), forKey: "faceclub_focus") } }
    var refActive = false
    var refStep = 0
    var refPhase = RefPhase.idle
    var swings: [Swing] = []
    var selected = 0
    var practiceOn = false        // 8구간 연습 화면이 열려 있을 때만 기록
    var status = ""

    @ObservationIgnored weak var link: SensorLink?
    @ObservationIgnored private var holdWork: DispatchWorkItem?
    @ObservationIgnored private var advanceWork: DispatchWorkItem?
    @ObservationIgnored private var movedSinceCapture = false
    @ObservationIgnored private var traj: [(t: Double, z: Double)] = []
    @ObservationIgnored private var recording = false
    @ObservationIgnored private var lastSample = 0.0
    @ObservationIgnored private var count = 0

    init() {
        if let d = UserDefaults.standard.data(forKey: "faceclub_reference"), let r = try? JSONDecoder().decode([Double?].self, from: d), r.count == 8 { reference = r }
        if let f = UserDefaults.standard.array(forKey: "faceclub_focus") as? [Int] { focus = Set(f) }
    }

    static let short = ["어드레스", "테이크", "하프백", "톱", "다운", "임팩트", "팔로", "피니시"]

    var hasReference: Bool { reference.dropFirst().contains { $0 != nil } }

    private func saveRef() {
        if let d = try? JSONEncoder().encode(reference) { UserDefaults.standard.set(d, forKey: "faceclub_reference") }
    }

    // MARK: 센서에서

    func onStill(_ still: Bool) {
        // 연습 기록
        if practiceOn {
            if !still { traj = []; recording = true; lastSample = 0 }
            else if recording { recording = false; analyze() }
        }
        // 레퍼런스
        guard refActive else { return }
        if !still {
            switch refPhase {
            case .holding: holdWork?.cancel(); refPhase = .waitStill
            case .waitMove: refPhase = .waitStill
            case .captured: movedSinceCapture = true
            default: break
            }
        } else if refPhase == .waitStill { startHold() }
    }

    func onZ(_ z: Double) {
        guard recording else { return }
        let now = Date().timeIntervalSince1970
        if now - lastSample >= Self.sampleSec { traj.append((now, z)); lastSample = now }
    }

    // MARK: 레퍼런스

    func refStart() {
        guard link?.connected == true else { status = "먼저 기기를 연결하세요"; return }
        clearTimers()
        refActive = true
        refStep = 0
        reference = Array(repeating: nil, count: 8)
        arm()
    }

    func refStop() { clearTimers(); refActive = false; refPhase = .idle }

    func refRetry() {
        guard refActive else { return }
        clearTimers()
        if refStep > 0 { reference[refStep] = nil }
        refPhase = link?.moving == true ? .waitStill : .waitMove
    }

    func refSkip() {
        guard refActive else { return }
        clearTimers()
        if refStep > 0 { reference[refStep] = nil }
        movedSinceCapture = false
        next()
    }

    func resetReference() { refStop(); reference = Array(repeating: nil, count: 8) }

    private func arm() {
        refPhase = .waitStill
        if link?.moving == false && link?.connected == true { startHold() }
    }

    private func startHold() {
        holdWork?.cancel()
        refPhase = .holding
        let w = DispatchWorkItem { [weak self] in self?.capture() }
        holdWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdSec, execute: w)
    }

    private func capture() {
        guard let link else { return }
        if refStep == 0 {
            link.zero()            // 어드레스 = 영점
            reference[0] = 0
        } else {
            reference[refStep] = (link.currentZ * 10).rounded() / 10
        }
        refPhase = .captured
        movedSinceCapture = false
        let w = DispatchWorkItem { [weak self] in self?.next() }
        advanceWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.advanceSec, execute: w)
    }

    private func next() {
        clearTimers()
        refStep += 1
        if refStep >= 8 { refActive = false; refPhase = .done; return }
        // 같은 자리에서 바로 다시 캡처되지 않게, 캡처 뒤 한 번 움직였어야 무장
        if movedSinceCapture || link?.moving == true { arm() } else { refPhase = .waitMove }
    }

    private func clearTimers() { holdWork?.cancel(); advanceWork?.cancel(); holdWork = nil; advanceWork = nil }

    // MARK: 8구간 연습

    /// 스윙 시간을 8등분, 구간 중앙 시점의 Z (어드레스는 0)
    static func analyze(_ traj: [(t: Double, z: Double)], reference: [Double?]) -> [ZoneResult]? {
        guard traj.count >= 8 else { return nil }
        let t0 = traj[0].t, dur = traj[traj.count - 1].t - t0
        return (0..<8).map { i in
            var actual = 0.0
            if i > 0 {
                let tt = t0 + dur * (Double(i) + 0.5) / 8
                actual = traj.min { abs($0.t - tt) < abs($1.t - tt) }!.z
            }
            let target = i == 0 ? 0 : reference[i]
            return ZoneResult(target: target, actual: actual, deviation: i > 0 ? target.map { actual - $0 } : nil)
        }
    }

    private func analyze() {
        guard let r = Self.analyze(traj, reference: reference) else { status = "스윙이 너무 짧습니다 — 다시 스윙하세요"; return }
        status = ""
        count += 1
        swings.insert(Swing(num: count, time: Date(), results: r), at: 0)
        if swings.count > Self.maxSwings { swings.removeLast() }
        selected = 0
    }

    func avgDeviation(_ r: [ZoneResult]) -> Double? {
        let d = r.enumerated().compactMap { i, x in focus.contains(i) ? x.deviation.map(abs) : nil }
        return d.isEmpty ? nil : d.reduce(0, +) / Double(d.count)
    }
}
