import Foundation

/// 쿼터니언 [w, x, y, z] (펌웨어·웹과 같은 순서)
struct Quat: Equatable {
    var w, x, y, z: Double

    static let identity = Quat(w: 1, x: 0, y: 0, z: 0)

    func mul(_ b: Quat) -> Quat {
        Quat(w: w * b.w - x * b.x - y * b.y - z * b.z,
             x: w * b.x + x * b.w + y * b.z - z * b.y,
             y: w * b.y - x * b.z + y * b.w + z * b.x,
             z: w * b.z + x * b.y - y * b.x + z * b.w)
    }

    var conj: Quat { Quat(w: w, x: -x, y: -y, z: -z) }

    var normalized: Quat {
        let n = (w * w + x * x + y * y + z * z).squareRoot()
        return n > 0 ? Quat(w: w / n, x: x / n, y: y / n, z: z / n) : .identity
    }

    func dot(_ b: Quat) -> Double { w * b.w + x * b.x + y * b.y + z * b.z }

    /// 두 자세 사이 회전각 (도)
    func angleDeg(to b: Quat) -> Double {
        let d = conj.mul(b)
        return 2 * acos(min(1, abs(d.w))) * 180 / .pi
    }

    static func slerp(_ a: Quat, _ b: Quat, _ t: Double) -> Quat {
        var d = a.dot(b)
        var bb = b
        if d < 0 { d = -d; bb = Quat(w: -b.w, x: -b.x, y: -b.y, z: -b.z) }
        if d > 0.9995 {
            return Quat(w: a.w + (bb.w - a.w) * t, x: a.x + (bb.x - a.x) * t,
                        y: a.y + (bb.y - a.y) * t, z: a.z + (bb.z - a.z) * t).normalized
        }
        let th = acos(d), s = sin(th)
        let wa = sin((1 - t) * th) / s, wb = sin(t * th) / s
        return Quat(w: wa * a.w + wb * bb.w, x: wa * a.x + wb * bb.x, y: wa * a.y + wb * bb.y, z: wa * a.z + wb * bb.z)
    }

    /// 헤드 좌표 쿼터니언 → (open, loft, lie) 도. 펌웨어 computeHeadAngles, tools/sim_axis_cal.py swing_twist_angles와 같은 식
    /// (x축 = 샤프트 둘레 트위스트 = open, 나머지 스윙의 y·z 성분 = loft·lie). fromPose의 반대
    var headAngles: (open: Double, loft: Double, lie: Double) {
        var (w, x, y, z) = (self.w, self.x, self.y, self.z)
        if w < 0 { w = -w; x = -x; y = -y; z = -z }
        let k = (w * w + x * x).squareRoot()
        let r2d = 180 / Double.pi
        guard k > 1e-9 else { return (180, .nan, .nan) }
        let open = 2 * atan2(x, w) * r2d
        let c = w / k, s0 = x / k
        let sy = c * y - s0 * z, sz = c * z + s0 * y
        let vn = (sy * sy + sz * sz).squareRoot()
        guard vn > 1e-12 else { return (open, 0, 0) }
        let ang = 2 * atan2(vn, k)
        return (open, ang * sy / vn * r2d, ang * sz / vn * r2d)
    }

    /// 시뮬레이션용: 헤드 좌표 open(샤프트 축 트위스트) 후 loft·lie 스윙 (웹 simQuat과 같음)
    static func fromPose(open: Double, loft: Double, lie: Double) -> Quat {
        let d = Double.pi / 180
        let tw = Quat(w: cos(open * d / 2), x: sin(open * d / 2), y: 0, z: 0)
        let vy = loft * d, vz = lie * d
        let a = (vy * vy + vz * vz).squareRoot()
        let sw = a < 1e-9 ? Quat.identity : Quat(w: cos(a / 2), x: 0, y: vy / a * sin(a / 2), z: vz / a * sin(a / 2))
        return sw.mul(tw)
    }
}
