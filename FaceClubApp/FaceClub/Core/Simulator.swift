import Foundation

/// 보드 없이 앱을 써 보기 위한 가짜 센서 (웹 ?sim=1과 같은 움직임).
/// 20Hz로 SensorLink.handle*를 불러서, 실제 센서와 같은 길로 스윙이 기록된다.
final class Simulator {
    static let swingBack = 0.85, swingDown = 0.27, swingFollow = 0.43
    static var swingTotal: Double { swingBack + swingDown + swingFollow }

    private weak var link: SensorLink?
    private var timer: Timer?
    private var pose = (open: 0.0, loft: 0.0, lie: 0.0)
    private var swingStart: Date?
    private var swingOff = 0.0
    private var calGen = 0     // 보정 순서 취소용
    private var simT = 0.0
    /// 흔들기: 페이스를 계속 천천히 열고 닫음 (3D 보기용, 웹 시뮬레이션 "흔들기"와 같은 움직임)
    var wave = false {
        didSet { if !wave { pose = (0, 0, 0) } }
    }

    init(link: SensorLink) { self.link = link }

    func start() {
        guard let link else { return }
        link.simulated = true
        link.simulator = self
        link.hasHead = true
        link.conn = .connected
        link.message = ""
        link.handleBattery(3.95)
        link.handleCal(CalStatus())
        link.handleState(still: true)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.sampleStep, repeats: true) { [weak self] _ in self?.tick() }
    }
    static let sampleStep = 0.05

    func stop() {
        timer?.invalidate(); timer = nil
        calGen += 1
        link?.simulated = false
        link?.resetLink(message: "")
    }

    /// 가짜 풀스윙: 어드레스에서 0.5초 멈춘 뒤 출발. impact = 임팩트 열림 목표 (없으면 평균 +0.8°, 흩어짐 약 ±2°)
    func swing(impact: Double? = nil) {
        wave = false
        let target = impact ?? (0.8 + 2.4 * (Double.random(in: 0...1) + Double.random(in: 0...1) + Double.random(in: 0...1) - 1.5))
        swingOff = target - 3
        swingStart = Date().addingTimeInterval(0.5)
    }

    func control(_ c: ControlCommand) {
        guard let link else { return }
        switch c {
        case .startCal:
            calGen += 1
            let g = calGen
            link.handleCal(CalStatus(state: .still))
            let steps: [(Double, () -> Void)] = [
                (2, { link.handleCal(CalStatus(state: .openClose)); link.handleState(still: false) }),
                (5, { link.handleState(still: true) }),
                (6, { link.handleCal(CalStatus(state: .toe)); link.handleState(still: false) }),
                (9, { link.handleState(still: true) }),
                (10, { link.handleCal(CalStatus(state: .loft)); link.handleState(still: false) }),
                (13, { link.handleState(still: true) }),
                (14, { self.pose = (0, 0, 0); link.handleCal(CalStatus(state: .done, reason: CalWarn.addrPending.rawValue, quality: 3.2, shaftGravity: 28)) }),
                (15, { link.handleCal(CalStatus(state: .done, reason: 0, quality: 3.2, shaftGravity: 28)) }),
            ]
            for (t, f) in steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                    guard let self, self.calGen == g else { return }
                    f()
                }
            }
        case .cancel:
            calGen += 1
            link.handleCal(CalStatus(state: .fail, reason: 8))
        case .zero:
            guard link.cal.state == .done else { return }
            let c0 = link.cal
            link.handleCal(CalStatus(state: .done, reason: CalWarn.addrPending.rawValue, quality: c0.quality, shaftGravity: c0.shaftGravity))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.pose = (0, 0, 0)
                link.handleCal(CalStatus(state: .done, reason: 0, quality: c0.quality, shaftGravity: c0.shaftGravity))
            }
        }
    }

    private func tick() {
        guard let link else { return }
        simT += Self.sampleStep
        if wave && swingStart == nil {
            pose = (12 * sin(simT * 1.2), 6 * sin(simT * 0.7), 5 * sin(simT * 0.9 + 1))
        }
        if let st = swingStart {
            let t = Date().timeIntervalSince(st)
            if t < 0 {
                pose = Self.pose(at: 0, offset: swingOff)
                if link.moving { link.handleState(still: true) }
            } else if t <= Self.swingTotal + 0.05 {
                pose = Self.pose(at: t, offset: swingOff)
                if !link.moving { link.handleState(still: false) }
            } else {
                swingStart = nil
                pose = Self.pose(at: Self.swingTotal, offset: swingOff)
                sendPose()
                link.handleState(still: true)
                return
            }
        }
        sendPose()
    }

    private func sendPose() {
        guard let link else { return }
        // 센서 축 각도 (웹 sendSimPose와 같은 섞임): 예전 기능·FaceBLE01 흉내
        link.handleAngles(x: 0.2 * pose.loft, y: 0.5 * pose.open, z: 0.3 * pose.open + 0.8 * pose.lie)
        guard link.cal.state == .done, !link.cal.warn.contains(.addrPending) else { return }
        link.handleQuat(Quat.fromPose(open: pose.open, loft: pose.loft, lie: pose.lie))
        link.handleHeadAngles(open: pose.open, loft: pose.loft, lie: pose.lie)
    }

    /// 타이머 없이 가짜 스윙 한 번을 바로 분석한 결과 (둘러보기·화면 확인용)
    static func film(impact: Double) -> Film? { SwingAnalyzer.analyze(samples(impact: impact)) }

    static func samples(impact: Double) -> [HeadSample] {
        var sm: [HeadSample] = []
        var t = 0.0
        while t <= swingTotal + 1e-9 {
            let p = pose(at: t, offset: impact - 3)
            sm.append(HeadSample(t: t, q: Quat.fromPose(open: p.open, loft: p.loft, lie: p.lie), open: p.open, loft: p.loft, lie: p.lie))
            t += sampleStep
        }
        return sm
    }

    /// 오른손 기준 가짜 스윙: 톱 −200° → 임팩트 0° → 피니시 +210°. 임팩트 열림 = 3 + offset
    static func pose(at t: Double, offset: Double) -> (open: Double, loft: Double, lie: Double) {
        var p = basePose(at: t)
        p.open += offset * min(1, t / (swingBack + swingDown))
        return p
    }

    private static func basePose(at t: Double) -> (open: Double, loft: Double, lie: Double) {
        let ease = { (u: Double) in 0.5 - 0.5 * cos(Double.pi * u) }
        let B = swingBack, D = swingDown, F = swingFollow
        if t < B { let u = ease(t / B); return (30 * u, -200 * u, 6 * sin(Double.pi * t / B)) }
        if t < B + D { let u = (t - B) / D; return (30 - 27 * u * u, -200 * (1 - u * u), -4 * sin(Double.pi * u)) }
        let u = min(1, (t - B - D) / F)
        let v = 1 - (1 - u) * (1 - u)
        return (3 - 48 * v, 210 * v, 5 * sin(Double.pi * u))
    }
}
