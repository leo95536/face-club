import CoreBluetooth
import SceneKit
import XCTest
@testable import FaceClubDemo

final class DemoTests: XCTestCase {
    func testFaceClassBoundaries() {
        XCTAssertEqual(FaceClass(2.0), .s)
        XCTAssertEqual(FaceClass(-2.0), .s)
        XCTAssertEqual(FaceClass(2.1), .o)
        XCTAssertEqual(FaceClass(-2.1), .c)
    }

    func testBatteryPercent() {
        XCTAssertEqual(BatteryLevel.percent(3.2), 0)
        XCTAssertEqual(BatteryLevel.percent(3.30), 0)
        XCTAssertEqual(BatteryLevel.percent(3.50), 10)
        XCTAssertEqual(BatteryLevel.percent(3.80), 50)
        XCTAssertEqual(BatteryLevel.percent(4.25), 100)
        XCTAssertTrue(BatteryLevel.low(3.45))
        XCTAssertFalse(BatteryLevel.low(3.87))
    }

    /// 시뮬레이터 → SensorLink → SwingAnalyzer → DemoModel 실제 길 (타이머로 20Hz)
    func testSimSwingReachesModel() {
        let m = DemoModel()
        m.startSim()
        XCTAssertTrue(m.link.connected)
        XCTAssertNotNil(m.link.battery)
        let ran = expectation(description: "swing")
        // 시뮬레이터가 보정 후 헤드 값을 한 번 보내야 headReady
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            XCTAssertTrue(m.ready)
            m.fakeSwing(impact: -4.5)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { ran.fulfill() }
        wait(for: [ran], timeout: 5)
        XCTAssertEqual(m.swingCount, 1)
        let o = try? XCTUnwrap(m.impactOpen)
        XCTAssertNotNil(o)
        if let o {
            XCTAssertEqual(o, -4.5, accuracy: 2.0)   // 20Hz 타이머 흔들림 (본 앱 실시간 길 테스트와 같은 허용)
            XCTAssertEqual(FaceClass(o), .c)
        }
        m.disconnect()
        XCTAssertFalse(m.link.connected)
        XCTAssertFalse(m.simOn)
    }

    /// 잔상은 헤드만: 그립 끝(회전 중심)에 손 공을 두지 않음
    func testGhostHasNoHands() throws {
        let s = DemoScene()
        s.setGravity(CalStatus().gravity)
        let f = try XCTUnwrap(Simulator.film(impact: 1.0))
        s.buildGhost(film: f)
        XCTAssertGreaterThan(s.ghostNodeCount, 20)
        // 이동 방향 화살표: 백스윙은 위로, 다운스윙은 아래로
        XCTAssertEqual(s.dirArrows.map(\.name), ["백스윙", "다운스윙", "팔로스루"])
        XCTAssertGreaterThan(s.dirArrows[0].to.y, s.dirArrows[0].from.y)
        XCTAssertLessThan(s.dirArrows[1].to.y, s.dirArrows[1].from.y)
        // 다운스윙 원은 닫히지 않음: 피니시 끝이 탑과 50° 넘게 떨어짐
        XCTAssertGreaterThanOrEqual(s.downGapDeg, DemoScene.minDownGap)
        XCTAssertLessThan(s.ghostEnd, Double(f.samples.count - 1))
        print("[test] 탑과 틈 \(s.downGapDeg), 끝 \(s.ghostEnd) / \(f.samples.count - 1)")
        var spheres = 0
        s.scene.rootNode.enumerateHierarchy { n, _ in
            if let g = n.geometry as? SCNSphere, g.radius > 0.1 { spheres += 1 }   // 본 앱 잔상의 손 공 (반지름 0.16)
        }
        XCTAssertEqual(spheres, 0)
    }

    // MARK: - 펌웨어가 보낸 바이트 그대로 (v0.4.0 보정 결과를 데모 앱이 그대로 쓰는지)

    /// tools/fw_host_check.py가 FaceBLE02.ino(C++)를 맥에서 돌려 보낸 값을 적은 파일을 그대로 SensorLink에 넣는다.
    /// 첫 줄: "# chk <10° 열기 확인 ms> <그때 펌웨어 open> ..." · 나머지: "<ms> <특성 끝 두 자리> <16진수>"
    private func replay(_ name: String, until: (Int, Double) -> Int = { chk, _ in chk }) throws -> (DemoModel, Double) {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("fixtures/\(name).txt")
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        let head = lines[0].split(separator: " ")
        let chk = Int(head[2])!, fwOpen = Double(head[3])!
        let end = until(chk, fwOpen)
        let m = DemoModel()
        m.link.conn = .connected            // 실제 연결에서는 특성을 찾으며 정해지는 값
        m.link.hasHead = true
        for l in lines.dropFirst() {
            let p = l.split(separator: " ")
            guard p.count == 3, let ms = Int(p[0]), ms <= end else { continue }
            var d = Data(); var i = p[2].startIndex
            while i < p[2].endIndex { let j = p[2].index(i, offsetBy: 2); d.append(UInt8(p[2][i..<j], radix: 16)!); i = j }
            m.link.receive(CBUUID(string: "19B100\(p[1])-E8F2-537E-4F6C-D104768A1214"), d)
        }
        return (m, fwOpen)
    }

    func testFirmwareBytesCalibratedOpen() throws {
        var opens: [Double] = []
        for name in ["fw_ble_turn0", "fw_ble_turn90"] {
            let (m, fwOpen) = try replay(name)
            let link = m.link
            XCTAssertEqual(link.cal.state, .done, name)
            XCTAssertEqual(link.cal.grade, "GOOD", name)
            XCTAssertTrue(m.ready, name)                                  // 데모: 연결 + 헤드 기준 잡힘 → [스윙 보기]
            XCTAssertNil(ConnectView.warnText(link.cal), name)
            XCTAssertEqual(link.open, fwOpen, accuracy: 0.1, name)        // 펌웨어 계산값이 그대로 화면 값
            XCTAssertEqual(link.open, 10, accuracy: 0.5, name)            // 페이스 10° 열기 (시뮬레이션 기준 ±0.5°)
            // 3D가 쓰는 쿼터니언도 같은 열림: 헤드 좌표 x(샤프트) 둘레 트위스트
            let tw = 2 * atan2(link.q.x, link.q.w) * 180 / .pi
            XCTAssertEqual(tw, link.open, accuracy: 0.5, name)
            // 오른손: 어드레스 중력으로 3D 헤드 방향을 정함 (HeadFrame: down.x ≥ 0 → 오른손)
            XCTAssertGreaterThan(link.cal.gravity.x, 0, name)
            let s = DemoScene()
            XCTAssertTrue(s.setGravity(link.cal.gravity))
            opens.append(link.open)
        }
        XCTAssertEqual(opens[0], opens[1], accuracy: 0.5)                 // 센서를 90° 돌려 붙여도 같은 값
    }

    /// 12/22 D39: 레오 실기록 7스윙을 펌웨어(맥 컴파일, 300Hz)에 넣고 보낸 바이트 그대로 → 앱 잔상의 임팩트 = 보드가 잡은 값
    /// (fixtures/fw_ble_impact.txt, tools/sim_impact.py가 만듦)
    func testFirmwareImpactBytesBecomeFilmImpact() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("fixtures/fw_ble_impact.txt")
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        let head = lines[0].split(separator: " ")
        let want = head.dropFirst(3).map { Double($0)! }
        XCTAssertEqual(want.count, Int(head[2])!)
        let m = DemoModel()
        m.link.conn = .connected
        m.link.hasHead = true
        var now = 0.0
        m.link.clock = { now }
        var films: [Film] = []
        let prev = m.link.onFilm
        m.link.onFilm = { films.append($0); prev?($0) }
        for l in lines.dropFirst() {
            let p = l.split(separator: " ")
            guard p.count == 3, let ms = Int(p[0]) else { continue }
            now = Double(ms) / 1000
            var d = Data(); var i = p[2].startIndex
            while i < p[2].endIndex { let j = p[2].index(i, offsetBy: 2); d.append(UInt8(p[2][i..<j], radix: 16)!); i = j }
            m.link.receive(CBUUID(string: "19B100\(p[1])-E8F2-537E-4F6C-D104768A1214"), d)
        }
        XCTAssertEqual(films.count, want.count)
        for (f, w) in zip(films, want) {
            XCTAssertNotNil(f.board, "보드 임팩트가 이 스윙에 안 붙음")
            XCTAssertEqual(f.impact?.open ?? 999, w, accuracy: 1e-3)
        }
        XCTAssertEqual(films.compactMap { $0.board?.seq }, (1...UInt16(want.count)).map { $0 })
        XCTAssertEqual(m.impactOpen ?? 999, want.last ?? 0, accuracy: 1e-3)      // 화면 게이지 값
    }

    func testWarnTexts() {
        XCTAssertNotNil(ConnectView.warnText(CalStatus(state: .done, reason: CalWarn.sign.rawValue, quality: 2, shaftGravity: 152)))
        XCTAssertNotNil(ConnectView.warnText(CalStatus(state: .done, reason: CalWarn.reattach.rawValue, quality: 2, shaftGravity: 28)))
        XCTAssertNil(ConnectView.warnText(CalStatus(state: .done, reason: CalWarn.addrPending.rawValue, quality: 2, shaftGravity: 28)))
        XCTAssertNil(ConnectView.warnText(CalStatus(state: .openClose)))
    }
}
