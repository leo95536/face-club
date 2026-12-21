import CoreBluetooth
import Foundation
import Observation
import QuartzCore

/// 센서 연결 상태 + 헤드 데이터 + 스윙 기록. 실제 BLE와 시뮬레이터가 같은 handle* 함수로 값을 넣는다.
/// CoreBluetooth 콜백은 메인 큐에서 받으므로 이 객체는 메인 스레드에서만 다룬다.
@Observable
final class SensorLink: NSObject {
    enum Conn { case off, scanning, connecting, connected }

    var conn: Conn = .off
    var battery: Float?
    var cal = CalStatus()
    var hasHead = false           // FaceBLE02 헤드 특성이 있는가
    var headFresh = false         // 보정 완료 후 헤드 데이터를 받았는가
    var open = Double.nan
    var loft = Double.nan
    var lie = Double.nan
    var q = Quat.identity
    var moving = false
    var message = ""
    // 센서 축 각도 (FaceBLE01은 이것만 있음. 예전 레퍼런스·8구간 연습도 Z를 씀)
    var axisX = Double.nan
    var axisY = Double.nan
    var currentZ = 0.0           // Z − zOffset
    @ObservationIgnored var zOffset = 0.0
    var hasAngles = false
    /// 모니터 스윙 기록 (최근 20개): 헤드 기준이면 open 차이, 아니면 Z 차이
    var monitorSwings: [(angle: Double, time: Date)] = []
    @ObservationIgnored private var addressOpen = 0.0
    @ObservationIgnored private var addressZ = 0.0
    @ObservationIgnored var onStill: ((Bool) -> Void)?       // 정지/이동 바뀔 때 (예전 기능)
    @ObservationIgnored var onZ: ((Double) -> Void)?         // Z 샘플마다 (예전 8구간 연습)
    @ObservationIgnored var onHeadSample: ((HeadSample) -> Void)?   // 헤드 샘플마다 (데모: 실기기 기록 저장)
    var lastFilm: Film?
    var simulated = false

    /// 분석이 끝난 스윙마다 호출 (연습 기록)
    @ObservationIgnored var onFilm: ((Film) -> Void)?
    @ObservationIgnored weak var simulator: Simulator?

    var headReady: Bool {
        hasHead && cal.state == .done && !cal.warn.contains(.addrPending) && headFresh
    }
    var connected: Bool { conn == .connected }

    // 스윙 기록
    @ObservationIgnored private var rec: [HeadSample]?
    /// 스윙 기록 중 (앱이 헤드 회전 속도로 정한 구간. 보드의 정지 신호와 따로)
    var swinging = false
    // 12/21 실기기: 클럽을 손에 든 채로는 보드가 "정지"(초당 3° 아래 0.5초)를 거의 안 보내서 스윙 기록이 안 끝나고 잔상이 안 나옴.
    // → 헤드 쿼터니언 속도로도 시작·끝을 잡는다 (20Hz 샘플 간격 기준, SwingAnalyzer와 같음)
    static let swingStartDps = 80.0     // 이보다 빠르면 스윙 시작
    static let swingQuietDps = 30.0     // 이보다 느린 샘플이 이어지면 끝
    static let swingQuietSec = 0.5
    // 12/22 실기기 기록: 꼭대기에서 0.8~0.9초 멈춘 스윙이 있음 → 0.5초에 끊겨 꼭대기를 새 어드레스로 잡았음.
    // 어드레스에서 120° 넘게 멀어졌는데 임팩트 전이면 2초까지 기다림 (보드 FaceBLE02와 같은 규칙)
    static let swingTopQuietSec = 2.0
    static let swingMaxSec = 8.0
    static let addressDps = 10.0        // 시작 직전 이보다 느렸던 마지막 샘플 = 어드레스
    static let jumpDps = 2500.0
    // 12/21 실기기 기록(tools/data/swings_20261221_ble.json): 진짜 스윙은 어드레스에서 멀어졌다가(170°쯤)
    // 다운스윙에서 빠르게 어드레스 근처로 돌아옴(임팩트). 피니시 뒤 클럽을 내리는 동작 등엔 이 모양이 없음.
    // → 임팩트 모양이 있어야만 스윙, 끝은 임팩트 0.8초 뒤 (전: 초당 150° 넘으면 다 스윙 → 2분에 13번, 진짜는 5번)
    static let impactFarDeg = 120.0     // 어드레스에서 이만큼 멀어진 뒤
    static let impactNearDeg = 60.0     // 이 안으로
    static let impactDps = 200.0        // 이보다 빠르게 돌아오면 임팩트
    static let afterImpactSec = 0.8
    @ObservationIgnored private var recent: [HeadSample] = []   // 최근 1초 (시작 전 어드레스를 찾으려고)
    @ObservationIgnored private var quietSec = 0.0
    @ObservationIgnored private var farDeg = 0.0
    @ObservationIgnored private var impactAt: Int?
    /// 보드가 보낸 임팩트 (12/22 D39). 앱 샘플 시각 기준으로 바꿔 둠
    @ObservationIgnored private var boardImpact: (b: BoardImpact, t: Double)?
    var lastBoardImpact: BoardImpact?
    /// 보드가 임팩트를 보내는 펌웨어인가 (그러면 보드가 임팩트를 잡은 구간만 스윙으로 침)
    var boardImpactSupported = false
    /// 샘플 시각 (테스트에서 바꿔 끼움)
    @ObservationIgnored var clock: () -> Double = { CACurrentMediaTime() }

    // CoreBluetooth
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var controlChar: CBCharacteristic?
    @ObservationIgnored private var wantScan = false
    @ObservationIgnored private var scanTimeout: DispatchWorkItem?

    // MARK: - 값 받기 (BLE·시뮬레이터 공통)

    func handleState(still: Bool) {
        let wasMoving = moving
        moving = !still
        let started = !wasMoving && moving
        let ended = wasMoving && !moving
        if ended {
            let a = headReady ? open - addressOpen : currentZ - addressZ
            monitorSwings.insert((a, Date()), at: 0)
            if monitorSwings.count > 20 { monitorSwings.removeLast() }
        }
        if started || ended { onStill?(still) }
        // 스윙 시작은 헤드 속도로만 잡음 (trackSwing). 보드 "정지"가 오면 기록 중인 구간을 끝냄
        if ended, rec != nil {
            rec!.append(snapshot())
            finishSwing()
        }
    }

    private func finishSwing() {
        guard let r = rec else { return }
        // 보드 임팩트가 이 구간 안에 있으면 그 값을 씀 (보드는 300Hz, 앱은 17Hz)
        var board: (b: BoardImpact, t: Double)?
        if let bi = boardImpact, let first = r.first, let last = r.last, bi.t >= first.t - 0.1, bi.t <= last.t + 0.1 {
            board = bi
            boardImpact = nil
        }
        // 보드가 임팩트를 보내면 보드 판단을 따름 (300Hz로 샤프트·페이스를 보고 정함: 클럽을 뒤집어 돌린 동작 등은 안 보냄)
        let hadImpact = boardImpactSupported ? board != nil : impactAt != nil
        rec = nil
        swinging = false
        quietSec = 0
        impactAt = nil
        guard hadImpact else { return }          // 임팩트 모양이 없으면 스윙이 아님 (자세 바꾸기, 클럽 내리기)
        if var film = SwingAnalyzer.analyze(Self.rebased(r)) {
            if let bd = board { film = SwingAnalyzer.withBoardImpact(film, bd.b, at: bd.t) }
            lastFilm = film
            onFilm?(film)
        }
    }

    /// 스윙 첫 샘플(직전 어드레스)을 0°로 다시 잡음. 보드는 보정 직후 한 번 잡은 어드레스 기준이라
    /// 손에 든 채로는 기준이 수십~백 도 어긋나 있었음 (12/21 기록: 어드레스에서 −84°~−153°) → 스윙마다 새 기준.
    /// H_a⁻¹ H_i 는 센서→헤드 변환이 같으므로 "직전 어드레스 대비 헤드 회전"과 같다
    static func rebased(_ r: [HeadSample]) -> [HeadSample] {
        guard let a = r.first?.q.conj else { return r }
        return r.map { s in
            let q = a.mul(s.q).normalized
            let h = q.headAngles
            return HeadSample(t: s.t, q: q, open: h.open, loft: h.loft, lie: h.lie)
        }
    }

    /// 헤드 샘플마다: 회전 속도로 스윙 시작·끝 (보드 정지 신호가 안 와도 끝남)
    private func trackSwing(_ s: HeadSample) {
        let dt = SwingAnalyzer.sampleStep
        let prev = recent.last
        recent.append(s)
        if recent.count > Int(1.0 / dt) { recent.removeFirst() }
        guard let p = prev else { return }
        let spd = p.q.angleDeg(to: s.q) / dt
        if rec == nil {
            // 센서 한계(초당 2,000°)보다 빠른 한 번의 건너뜀은 움직임이 아님 (시뮬레이터가 자세를 되돌릴 때 등) → 거기서 새로 시작
            if spd > Self.jumpDps { recent = [s]; return }
            guard spd >= Self.swingStartDps else { return }
            var k = recent.count - 2
            while k > 0 && recent[k - 1].q.angleDeg(to: recent[k].q) / dt >= Self.addressDps { k -= 1 }
            rec = Array(recent[k...])
            quietSec = 0
            farDeg = 0
            impactAt = nil
            swinging = true
            return
        }
        rec!.append(s)
        quietSec = spd < Self.swingQuietDps ? quietSec + dt : 0
        let d = rec![0].q.angleDeg(to: s.q)
        farDeg = max(farDeg, d)
        if impactAt == nil && farDeg >= Self.impactFarDeg && d <= Self.impactNearDeg && spd >= Self.impactDps { impactAt = rec!.count - 1 }
        let afterImpact = impactAt.map { Double(rec!.count - 1 - $0) * dt } ?? 0
        let quietNeed = farDeg >= Self.impactFarDeg && impactAt == nil ? Self.swingTopQuietSec : Self.swingQuietSec
        if quietSec >= quietNeed || afterImpact >= Self.afterImpactSec || Double(rec!.count) * dt > Self.swingMaxSec { finishSwing() }
    }

    func handleHeadAngles(open o: Double, loft l: Double, lie e: Double) {
        open = o; loft = l; lie = e
        if !simulated, let f = onHeadSample { f(snapshot()) }
        if cal.state == .done && !cal.warn.contains(.addrPending) && o.isFinite && !headFresh { headFresh = true }
        if headReady && !moving { addressOpen = o }   // 스윙 기록용 (직전 정지 값)
        if headReady { trackSwing(snapshot()) } else { recent.removeAll() }
    }

    func handleAngles(x: Double, y: Double, z: Double) {
        hasAngles = true
        axisX = x; axisY = y
        currentZ = z - zOffset
        if !moving { addressZ = currentZ }
        onZ?(currentZ)
    }

    /// 영점: 새 펌웨어면 보드에 명령, 아니면 Z를 앱에서 0으로
    func zero() {
        zOffset += currentZ
        currentZ = 0
        addressZ = 0
        if hasHead && cal.state == .done { send(.zero) }
    }

    func handleQuat(_ quat: Quat) { q = quat }

    func handleCal(_ c: CalStatus) {
        cal = c
        if c.state != .done || c.warn.contains(.addrPending) { headFresh = false }
    }

    func handleBattery(_ v: Float) { battery = v }

    func handleBoardImpact(_ b: BoardImpact) {
        guard b.seq != lastBoardImpact?.seq else { return }      // 다시 연결하며 읽은 같은 값
        lastBoardImpact = b
        boardImpact = (b, clock() - b.agoMs / 1000)
    }

    private func snapshot() -> HeadSample {
        HeadSample(t: clock(), q: q, open: open, loft: loft, lie: lie)
    }

    // MARK: - 명령

    func send(_ c: ControlCommand) {
        if simulated { simulator?.control(c); return }
        guard let p = peripheral, let ch = controlChar, connected else { return }
        p.writeValue(Data([c.rawValue]), for: ch, type: .withResponse)
    }

    func connect() {
        guard !simulated else { return }
        message = "센서 찾는 중…"
        wantScan = true
        conn = .scanning
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)   // 켜지면 didUpdateState에서 스캔
        } else if central?.state == .poweredOn {
            startScan()
        }
    }

    func disconnect() {
        wantScan = false
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        if simulated { simulator?.stop() }
        resetLink(message: "연결을 끊었습니다")
    }

    func resetLink(message m: String) {
        conn = .off
        peripheral = nil
        controlChar = nil
        headFresh = false
        moving = false
        rec = nil
        swinging = false
        impactAt = nil
        boardImpact = nil
        boardImpactSupported = false
        recent.removeAll()
        battery = nil
        message = m
    }

    private func startScan() {
        central?.scanForPeripherals(withServices: [FCUUID.service])
        scanTimeout?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.conn == .scanning else { return }
            self.central?.stopScan()
            self.conn = .off
            self.message = "센서를 찾지 못했어요. 센서 전원을 확인하고 다시 연결하세요."
        }
        scanTimeout = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: w)
    }
}

extension SensorLink: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: if wantScan { startScan() }
        case .unauthorized: conn = .off; message = "블루투스 권한이 없어요. 설정 → FaceClub에서 블루투스를 허용하세요."
        case .poweredOff: conn = .off; message = "블루투스가 꺼져 있어요."
        default: break
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        c.stopScan()
        scanTimeout?.cancel()
        peripheral = p
        p.delegate = self
        conn = .connecting
        message = "연결 중…"
        c.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([FCUUID.service])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        resetLink(message: "연결하지 못했어요: \(error?.localizedDescription ?? "")")
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard conn != .off else { return }
        resetLink(message: "연결이 끊어졌습니다. 다시 연결하세요.")
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == FCUUID.service }) else {
            resetLink(message: "FaceClub 서비스를 찾지 못했어요"); return
        }
        p.discoverCharacteristics(nil, for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        let chars = s.characteristics ?? []
        hasHead = chars.contains { $0.uuid == FCUUID.headAngle }
        boardImpactSupported = chars.contains { $0.uuid == FCUUID.impact }
        for ch in chars {
            switch ch.uuid {
            case FCUUID.state, FCUUID.battery, FCUUID.calStatus:
                p.setNotifyValue(true, for: ch); p.readValue(for: ch)
            case FCUUID.angles, FCUUID.headQuat, FCUUID.headAngle, FCUUID.impact:
                p.setNotifyValue(true, for: ch)
            case FCUUID.control:
                controlChar = ch
            default: break
            }
        }
        conn = .connected
        message = hasHead ? "" : "예전 펌웨어(FaceBLE01): 센서 Z축 각도만 보여요. 연습 기록은 FaceBLE02가 필요해요."
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let d = ch.value else { return }
        receive(ch.uuid, d)
    }

    /// 특성 값 하나를 읽어 handle*로 넘김 (펌웨어가 보낸 바이트를 그대로 넣어 테스트할 수 있게 따로 둠)
    func receive(_ uuid: CBUUID, _ d: Data) {
        switch uuid {
        case FCUUID.state: if let b = d.first { handleState(still: b == 1) }
        case FCUUID.angles: handleAngles(x: Double(d.f32(0)), y: Double(d.f32(4)), z: Double(d.f32(8)))
        case FCUUID.battery: handleBattery(d.f32(0))
        case FCUUID.headQuat:
            handleQuat(Quat(w: Double(d.f32(0)), x: Double(d.f32(4)), y: Double(d.f32(8)), z: Double(d.f32(12))))
        case FCUUID.headAngle:
            handleHeadAngles(open: Double(d.f32(0)), loft: Double(d.f32(4)), lie: Double(d.f32(8)))
        case FCUUID.calStatus: if let c = CalStatus(d) { handleCal(c) }
        case FCUUID.impact:
            boardImpactSupported = true
            if let b = BoardImpact(d) { handleBoardImpact(b) }
        default: break
        }
    }
}
