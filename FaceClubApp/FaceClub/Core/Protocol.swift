import CoreBluetooth
import Foundation

// FaceBLE02 펌웨어와 같은 약속 (face_monitor.html과 동일)
enum FCUUID {
    static let service   = CBUUID(string: "19B10000-E8F2-537E-4F6C-D104768A1214")
    static let angles    = CBUUID(string: "19B10001-E8F2-537E-4F6C-D104768A1214")   // float32 ×3 X,Y,Z (센서 축, 예전용)
    static let state     = CBUUID(string: "19B10002-E8F2-537E-4F6C-D104768A1214")   // 1바이트: 1 정지, 0 이동
    static let battery   = CBUUID(string: "19B10003-E8F2-537E-4F6C-D104768A1214")   // float32 V
    static let headQuat  = CBUUID(string: "19B10004-E8F2-537E-4F6C-D104768A1214")   // float32 ×4 w,x,y,z (어드레스 대비)
    static let headAngle = CBUUID(string: "19B10005-E8F2-537E-4F6C-D104768A1214")   // float32 ×3 open, loft, lie
    static let calStatus = CBUUID(string: "19B10006-E8F2-537E-4F6C-D104768A1214")   // u8 상태, u8 사유, float32 ×5
    static let control   = CBUUID(string: "19B10007-E8F2-537E-4F6C-D104768A1214")   // u8 명령
    static let impact    = CBUUID(string: "19B10008-E8F2-537E-4F6C-D104768A1214")   // 20바이트, 스윙마다 (12/22 D39)
}

/// 보드가 루프 속도(약 300Hz)로 잡은 임팩트 (12/22 D39). 앱은 블루투스 17Hz라 임팩트 앞뒤 샘플 사이에 페이스가 10~25° 돎.
/// 각도는 그 스윙 직전 어드레스 기준 (헤드 좌표). 임팩트 = 꼭대기 뒤 다운스윙 면 안에서 샤프트가 어드레스 방향을 지나는 순간
struct BoardImpact: Equatable {
    var seq: UInt16
    var agoMs: Double            // 임팩트 순간부터 보낼 때까지
    var open: Double, loft: Double, lie: Double
    var shaftDeg: Double         // 그 순간 샤프트 방향과 어드레스 때 방향의 차이
    var byClosest: Bool          // 면을 지나는 순간을 못 찾아 가장 가까운 순간으로 잡음
    var speed: Double            // 그 순간 회전 속도 °/s

    /// [0..1] u16 번호(0이면 아직 없음) [2..3] u16 ms [4..15] f32 ×3 [16..17] i16 샤프트 ×100(음수 = 가장 가까운 순간) [18..19] u16 °/s
    init?(_ d: Data) {
        guard d.count >= 20 else { return nil }
        seq = d.u16(0)
        guard seq != 0 else { return nil }
        agoMs = Double(d.u16(2))
        open = Double(d.f32(4)); loft = Double(d.f32(8)); lie = Double(d.f32(12))
        let s = Int16(bitPattern: d.u16(16))
        shaftDeg = abs(Double(s)) / 100
        byClosest = s < 0
        speed = Double(d.u16(18))
        guard open.isFinite && loft.isFinite && lie.isFinite else { return nil }
    }
}

enum CalState: UInt8 {
    case none = 0, still, openClose, toe, loft, done, fail
    var calibrating: Bool { (1...4).contains(rawValue) }
}

struct CalWarn: OptionSet {
    let rawValue: UInt8
    static let mixed       = CalWarn(rawValue: 0x01)
    static let loft        = CalWarn(rawValue: 0x02)
    static let sign        = CalWarn(rawValue: 0x04)
    static let reattach    = CalWarn(rawValue: 0x08)
    static let addrPending = CalWarn(rawValue: 0x80)
}

enum ControlCommand: UInt8 {
    case startCal = 1, cancel = 2, zero = 3
}

struct CalStatus: Equatable {
    var state: CalState = .none
    var reason: UInt8 = 0
    var quality: Float = .nan
    var shaftGravity: Float = .nan
    /// 어드레스 때 중력(아래) 방향, 헤드 좌표 (x = 샤프트 s, y = l, z = 페이스 수직 n). 3D 모델 방향·손잡이(오른손/왼손)에 씀
    var gravity: SIMD3<Double> = SIMD3(sin(62 * .pi / 180), -cos(62 * .pi / 180), 0)

    var warn: CalWarn { CalWarn(rawValue: reason) }

    init(state: CalState = .none, reason: UInt8 = 0, quality: Float = .nan, shaftGravity: Float = .nan) {
        self.state = state; self.reason = reason; self.quality = quality; self.shaftGravity = shaftGravity
    }

    /// 22바이트: [상태, 사유, 품질°, 샤프트-중력°, g.x, g.y, g.z]
    init?(_ d: Data) {
        guard d.count >= 10 else { return nil }
        state = CalState(rawValue: d[d.startIndex]) ?? .none
        reason = d[d.startIndex + 1]
        quality = d.f32(2)
        shaftGravity = d.f32(6)
        if d.count >= 22 {
            let g = SIMD3(Double(d.f32(10)), Double(d.f32(14)), Double(d.f32(18)))
            if g.x.isFinite && g.y.isFinite && g.z.isFinite && (g.x * g.x + g.y * g.y + g.z * g.z) > 0.01 { gravity = g }
        }
    }

    static func == (a: CalStatus, b: CalStatus) -> Bool {
        a.state == b.state && a.reason == b.reason &&
            (a.quality == b.quality || (a.quality.isNaN && b.quality.isNaN)) &&
            (a.shaftGravity == b.shaftGravity || (a.shaftGravity.isNaN && b.shaftGravity.isNaN))
    }

    /// GOOD: 품질 10° 이내이고 경고 없음
    var grade: String {
        if state == .fail { return "FAIL" }
        if !quality.isFinite || quality > 10 || warn.contains(.mixed) || warn.contains(.loft) { return "WARN" }
        return "GOOD"
    }
}

let calStepText: [CalState: (String, String)] = [
    // 12/21 D35: 보정은 두 단계뿐 (펌웨어가 토우 축을 중력으로 계산). 빠르기 상관없음, 덜 하면 실패 없이 기다림
    .still: ("어드레스 자세로 멈추세요", "손으로 잡은 채 1.5초 가만히 (노란 불 계속)"),
    .openClose: ("페이스를 먼저 열고, 닫으세요", "2~3번 왕복, 빠르기는 상관없어요. 끝나면 멈추세요 (노란 불 1번씩)"),
    .toe: ("토우를 먼저 올리고, 내리세요", "페이스는 돌리지 말고 1초에 한 번 왕복, 2~3번. 끝나면 1초 멈춤 (노란 불 2번씩)"),
    .loft: ("페이스를 먼저 하늘 쪽으로, 땅 쪽으로 기울이세요", "1초에 한 번 왕복, 2~3번. 끝나면 1초 멈춤 (노란 불 3번씩)"),
]

let calFailText = [
    "",
    "멈춤이 안 됐습니다. 어드레스에서 1.5초 가만히 있어 주세요.",
    "클럽이 같이 흔들렸습니다. 샤프트를 축으로 페이스만 돌려 주세요.",
    "동작이 작았습니다. 페이스를 15° 넘게, 2~3번 열고 닫아 주세요.",
    "너무 빠릅니다. 천천히 돌려 주세요.",
    "샤프트가 거의 수직으로 측정됐습니다. 클럽 바닥을 땅에 대고 어드레스 자세에서 해 주세요.",
    "로프트 검증이 맞지 않습니다. 처음부터 다시 해 주세요.",
    "시간이 초과됐습니다.",
    "취소했습니다.",
]

extension Data {
    /// little-endian uint16 (오프셋은 이 Data 기준)
    func u16(_ offset: Int) -> UInt16 {
        guard count >= offset + 2 else { return 0 }
        var v: UInt16 = 0
        withUnsafeBytes { raw in v = raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self) }
        return UInt16(littleEndian: v)
    }

    /// little-endian float32 (오프셋은 이 Data 기준)
    func f32(_ offset: Int) -> Float {
        guard count >= offset + 4 else { return .nan }
        var bits: UInt32 = 0
        withUnsafeBytes { raw in bits = raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        return Float(bitPattern: UInt32(littleEndian: bits))
    }
}
