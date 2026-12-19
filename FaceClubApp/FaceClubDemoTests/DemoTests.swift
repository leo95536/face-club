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
        var spheres = 0
        s.scene.rootNode.enumerateHierarchy { n, _ in
            if let g = n.geometry as? SCNSphere, g.radius > 0.1 { spheres += 1 }   // 본 앱 잔상의 손 공 (반지름 0.16)
        }
        XCTAssertEqual(spheres, 0)
    }
}
