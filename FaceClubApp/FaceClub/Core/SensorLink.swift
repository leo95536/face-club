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
        if started && headReady { rec = [snapshot()] }   // 첫 장 = 직전 정지 자세(어드레스)
        if ended, var r = rec {
            r.append(snapshot())
            rec = nil
            if let film = SwingAnalyzer.analyze(r) {
                lastFilm = film
                onFilm?(film)
            }
        }
    }

    func handleHeadAngles(open o: Double, loft l: Double, lie e: Double) {
        open = o; loft = l; lie = e
        if cal.state == .done && !cal.warn.contains(.addrPending) && o.isFinite && !headFresh { headFresh = true }
        if headReady && !moving { addressOpen = o }   // 스윙 기록용 (직전 정지 값)
        if headReady && moving && rec != nil { rec!.append(snapshot()) }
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

    private func snapshot() -> HeadSample {
        HeadSample(t: CACurrentMediaTime(), q: q, open: open, loft: loft, lie: lie)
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
        for ch in chars {
            switch ch.uuid {
            case FCUUID.state, FCUUID.battery, FCUUID.calStatus:
                p.setNotifyValue(true, for: ch); p.readValue(for: ch)
            case FCUUID.angles, FCUUID.headQuat, FCUUID.headAngle:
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
        default: break
        }
    }
}
