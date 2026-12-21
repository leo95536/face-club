import Foundation
import Observation

/// 판정: +2° 초과 열림, −2° 미만 닫힘, 그 사이(±2° 안) 스퀘어.
/// 본 앱은 Practice/PracticeData.swift에 있다. 데모는 연습 기록을 넣지 않으므로 같은 규칙만 따로 둔다.
enum FaceClass: String, CaseIterable {
    case o, s, c
    init(_ v: Double) { self = v > 2 ? .o : (v < -2 ? .c : .s) }
    var name: String { switch self { case .o: "열림"; case .s: "스퀘어"; case .c: "닫힘" } }
}

/// 배터리 전압 → 대략의 남은 양 (리포 1셀, 쉬는 전압 기준). 펌웨어: 3.50V 경고, 3.30V 꺼짐
enum BatteryLevel {
    static let table: [(v: Float, p: Float)] = [
        (3.30, 0), (3.50, 10), (3.65, 20), (3.70, 30), (3.75, 40), (3.80, 50),
        (3.85, 60), (3.92, 70), (4.00, 80), (4.08, 90), (4.18, 100),
    ]
    static func percent(_ v: Float) -> Int {
        guard v.isFinite else { return 0 }
        if v <= table[0].v { return 0 }
        for k in 1..<table.count where v <= table[k].v {
            let a = table[k - 1], b = table[k]
            return Int((a.p + (b.p - a.p) * (v - a.v) / (b.v - a.v)).rounded())
        }
        return 100
    }
    static func icon(_ v: Float) -> String {
        let p = percent(v)
        return p >= 88 ? "battery.100percent" : p >= 63 ? "battery.75percent" : p >= 38 ? "battery.50percent" : p >= 13 ? "battery.25percent" : "battery.0percent"
    }
    static func low(_ v: Float) -> Bool { v < 3.5 }
}

/// 데모 앱 상태: 센서 연결(실제 또는 시뮬레이션) + 마지막 스윙
@Observable
final class DemoModel {
    let link = SensorLink()
    private(set) var sim: Simulator?
    var simOn: Bool { sim != nil }
    /// 마지막으로 분석된 스윙과 번호 (새 스윙이 오면 잔상 재생을 처음부터)
    private(set) var film: Film?
    private(set) var swingCount = 0

    init() {
        link.onFilm = { [weak self] f in self?.receive(f) }
        link.onHeadSample = { [weak self] s in self?.log.add(s) }
    }

    /// 실제 클럽 헤드 샘플을 모두 앱 Documents/rec_날짜.csv에 저장 (12/21: 스윙 기록을 맥에서 꺼내 분석)
    /// 한 줄: 시각(초), w, x, y, z, open, loft, lie — 맥에서 tools/pull_app_rec.sh로 꺼냄
    let log = SampleLog()

    func receive(_ f: Film) {
        film = f
        swingCount += 1
    }

    /// 임팩트 열림 (자동 구분이 안 된 스윙은 nil)
    var impactOpen: Double? { film?.impact?.open }

    func connectClub() {
        stopSim()
        link.connect()
    }

    /// 클럽 없이 가짜 센서로 (보정까지 끝난 상태로 시작)
    func startSim() {
        guard sim == nil else { return }
        if link.connected || link.conn != .off { link.disconnect() }
        let s = Simulator(link: link)
        sim = s
        s.start()
        link.handleCal(CalStatus(state: .done, reason: 0, quality: 3.2, shaftGravity: 28))
    }

    func stopSim() {
        guard let s = sim else { return }
        s.stop()
        sim = nil
    }

    func disconnect() {
        if simOn { stopSim() } else { link.disconnect() }
    }

    func fakeSwing(impact: Double? = nil) { sim?.swing(impact: impact) }

    func setWave(_ on: Bool) { sim?.wave = on }

    /// 클럽이 스윙을 잴 준비가 됐는가 (연결 + 헤드 기준 잡힘)
    var ready: Bool { link.connected && link.headReady }
}

final class SampleLog {
    private var buf = ""
    private var handle: FileHandle?
    private var lastFlush = 0.0
    private var t0: Double?

    func add(_ s: HeadSample) {
        if handle == nil { open() }
        let t = s.t - (t0 ?? s.t)
        if t0 == nil { t0 = s.t }
        buf += String(format: "%.3f,%.6f,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f\n", t, s.q.w, s.q.x, s.q.y, s.q.z, s.open, s.loft, s.lie)
        if s.t - lastFlush > 1 { flush(); lastFlush = s.t }
    }

    func flush() {
        guard let h = handle, !buf.isEmpty, let d = buf.data(using: .utf8) else { return }
        h.write(d)
        buf = ""
    }

    private func open() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"
        let url = dir.appendingPathComponent("rec_\(f.string(from: Date())).csv")
        FileManager.default.createFile(atPath: url.path, contents: Data("t,w,x,y,z,open,loft,lie\n".utf8))
        handle = try? FileHandle(forWritingTo: url)
        handle?.seekToEndOfFile()
    }
}
