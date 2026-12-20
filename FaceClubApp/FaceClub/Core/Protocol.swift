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
    .still: ("어드레스 자세로 멈추세요", "2초 동안 가만히 (노란 불 계속)"),
    // 12/20 실기기: "천천히"면 초당 30° 아래라 안 세어져 "동작이 작다"가 남 (펌웨어 CAL_MOTION_MIN_DPS 30) → 1초에 한 번 왕복으로 안내
    .openClose: ("페이스를 먼저 열고, 닫으세요", "1초에 한 번 왕복, 2~3번. 끝나면 1초 멈춤 (노란 불 1번씩)"),
    .toe: ("토우를 먼저 올리고, 내리세요", "페이스는 돌리지 말고 1초에 한 번 왕복, 2~3번. 끝나면 1초 멈춤 (노란 불 2번씩)"),
    .loft: ("페이스를 먼저 하늘 쪽으로, 땅 쪽으로 기울이세요", "1초에 한 번 왕복, 2~3번. 끝나면 1초 멈춤 (노란 불 3번씩)"),
]

let calFailText = [
    "",
    "정지가 안 됐습니다. 어드레스에서 2초 이상 가만히 있어 주세요.",
    "다른 방향 회전이 많이 섞였습니다. 그 동작만 하고 페이스는 돌리지 마세요.",
    "동작이 너무 작거나 느립니다. 20° 넘게, 1초에 한 번 왕복으로 돌려 주세요.",
    "너무 빠릅니다. 천천히 돌려 주세요.",
    "토우 동작이 열기·닫기와 같은 축으로 측정됐습니다. 토우를 위아래로 들어 주세요.",
    "로프트 검증이 맞지 않습니다. 처음부터 다시 해 주세요.",
    "시간이 초과됐습니다.",
    "취소했습니다.",
]

extension Data {
    /// little-endian float32 (오프셋은 이 Data 기준)
    func f32(_ offset: Int) -> Float {
        guard count >= offset + 4 else { return .nan }
        var bits: UInt32 = 0
        withUnsafeBytes { raw in bits = raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        return Float(bitPattern: UInt32(littleEndian: bits))
    }
}
