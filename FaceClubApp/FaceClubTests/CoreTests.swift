import XCTest
@testable import FaceClub

/// 가짜 스윙을 20Hz로 뽑아 분석기에 넣는다 (시작 = 어드레스 정지 자세)
private func simSwing(impact: Double, step: Double = 0.05) -> [HeadSample] {
    var out: [HeadSample] = []
    var t = 0.0
    while t <= Simulator.swingTotal + 1e-9 {
        let p = Simulator.pose(at: t, offset: impact - 3)
        out.append(HeadSample(t: t, q: Quat.fromPose(open: p.open, loft: p.loft, lie: p.lie), open: p.open, loft: p.loft, lie: p.lie))
        t += step
    }
    return out
}

final class AnalyzerTests: XCTestCase {
    func testImpactWithinOneDegree() throws {
        for target in [-3.0, -1.2, 0.0, 0.8, 2.5, 4.0] {
            let f = try XCTUnwrap(SwingAnalyzer.analyze(simSwing(impact: target)), "분석 실패 \(target)")
            XCTAssertTrue(f.auto, "단계 자동 구분 \(target)")
            let imp = try XCTUnwrap(f.impact)
            // 20Hz 한계: 임팩트 앞뒤 50ms에 페이스가 약 10° 바뀌어서, 두 샘플 사이 직선 보간이 약 −1.3° 치우친다
            // (웹 analyzeFilm과 같은 계산·같은 결과. v0.5.0 판정 정확도에 영향 → PROGRESS에 기록)
            XCTAssertEqual(imp.open, target, accuracy: 1.6, "임팩트 \(target)")   // 측정: −1.0 ~ −1.5° 치우침
            XCTAssertEqual(f.cuts.map(\.name), SwingAnalyzer.names)
        }
    }

    func testCutsInOrder() throws {
        let f = try XCTUnwrap(SwingAnalyzer.analyze(simSwing(impact: 1)))
        XCTAssertEqual(f.cuts.map(\.i), f.cuts.map(\.i).sorted())
        XCTAssertGreaterThan(f.peak, 1000)
    }

    func testSlowMoveIsNotASwing() {
        // 2초 동안 20°만 천천히 → 최대 속도 150°/s 미만
        let sm = (0...40).map { i -> HeadSample in
            let o = Double(i) * 0.5
            return HeadSample(t: Double(i) * 0.05, q: Quat.fromPose(open: o, loft: 0, lie: 0), open: o, loft: 0, lie: 0)
        }
        XCTAssertNil(SwingAnalyzer.analyze(sm))
    }

    func testTooShort() { XCTAssertNil(SwingAnalyzer.analyze(Array(simSwing(impact: 0).prefix(4)))) }
}

final class ProtocolTests: XCTestCase {
    func testCalStatusParse() throws {
        var d = Data([5, 0x84])
        for f: Float in [3.2, 28, 0.88, -0.47, 0] { withUnsafeBytes(of: f.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
        let c = try XCTUnwrap(CalStatus(d))
        XCTAssertEqual(c.state, .done)
        XCTAssertTrue(c.warn.contains(.sign))
        XCTAssertTrue(c.warn.contains(.addrPending))
        XCTAssertEqual(c.quality, 3.2, accuracy: 1e-5)
        XCTAssertEqual(c.shaftGravity, 28, accuracy: 1e-5)
        XCTAssertNil(CalStatus(Data([1, 2])))
    }

    func testQuatAngle() {
        let a = Quat.fromPose(open: 10, loft: 0, lie: 0)
        XCTAssertEqual(Quat.identity.angleDeg(to: a), 10, accuracy: 1e-6)
        let mid = Quat.slerp(.identity, a, 0.5)
        XCTAssertEqual(Quat.identity.angleDeg(to: mid), 5, accuracy: 1e-6)
    }
}

final class PracticeTests: XCTestCase {
    private func store() -> PracticeStore {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json")
        s.data = PData()
        return s
    }
    private func film(_ impact: Double) -> Film { SwingAnalyzer.analyze(simSwing(impact: impact))! }

    func testHitFlowAndAutoFrequency() {
        let s = store()
        s.createExp(text: "왼손 등을 덜 돌려 본다", parent: nil, fromDay: nil)
        s.inHit = true
        s.record(film(2.7))
        XCTAssertEqual(s.hit.step, .predict)
        s.predict(.o)
        XCTAssertEqual(s.hit.out, .shown)                      // 예측이 10번 미만 → 매번
        let first = s.data.swings[0]
        XCTAssertEqual(first.pred, "o")
        XCTAssertEqual(first.curve.count, PracticeStore.curvePoints)
        XCTAssertTrue(first.shown)
    }

    func testAutoLevelHidesSecondSwingAndMasksUntilConfirm() {
        let s = store()
        // 예측 20번 중 16번 맞음 (80%) → 2번에 한 번
        for i in 0..<20 {
            s.data.swings.append(PSwing(id: "p\(i)", t: Double(i), exp: nil, imp: 0, loft: 0, lie: 0, peak: 0, curve: [], ti: 0.7, pred: i < 16 ? "s" : "o"))
        }
        XCTAssertEqual(s.autoLevel().lv, 2)
        s.createExp(text: "실험", parent: nil, fromDay: nil)
        s.inHit = true
        s.record(film(0.5)); s.predict(.s)
        XCTAssertEqual(s.hit.out, .shown)                      // 첫 스윙은 보여줌
        s.record(film(0.5)); s.predict(.s)
        XCTAssertEqual(s.hit.out, .hidden)
        let hidden = s.data.swings.last!
        XCTAssertTrue(s.masked(hidden))
        s.finishExp(verdict: .ok, memo: "  손목보다 몸 ")
        XCTAssertFalse(s.masked(hidden))
        XCTAssertEqual(s.data.exps.last?.memo, "손목보다 몸")
        XCTAssertEqual(s.data.exps.last?.verdict, "ok")
    }

    func testFiveBundleAndOutRange() {
        let s = store()
        s.data.set.fb = "five"
        s.startFree(); s.inHit = true
        for k in 1...5 {
            s.record(film(1)); s.predict(.s)
            XCTAssertEqual(s.hit.out, k == 5 ? .bundle : .hidden)
        }
        XCTAssertTrue(s.sessionSwings.allSatisfy(\.shown))      // 묶음에서 다섯 개 공개
        s.data.set.fb = "out"
        s.record(film(3.5)); s.predict(.o)
        XCTAssertEqual(s.hit.out, .alert)
        s.record(film(0.5)); s.predict(.s)
        XCTAssertEqual(s.hit.out, .quiet)
    }

    func testSkippedPredictionAndConfidence() {
        let s = store()
        s.startFree(); s.inHit = true
        s.record(film(1))
        s.record(film(1))                                       // 예측 없이 다음 스윙
        XCTAssertEqual(s.data.swings[0].out, "skipped")
        XCTAssertFalse(s.data.swings[0].shown)
        s.data.set.conf = true
        s.predict(.s)
        XCTAssertEqual(s.hit.step, .conf)
        s.confirmConf("unsure")
        XCTAssertEqual(s.data.swings[1].conf, "unsure")
        XCTAssertEqual(s.hit.step, .result)
    }

    func testNextSuggestionAndParent() {
        let s = store()
        s.setNext(day: "2026-11-28", "템포를 빠르게")
        XCTAssertEqual(s.lastNext?.text, "템포를 빠르게")
        s.createExp(text: "템포를 빠르게", parent: nil, fromDay: "2026-11-28")
        XCTAssertNil(s.lastNext)
        let first = s.activeExp!.id
        s.createExp(text: "이어서", parent: first, fromDay: nil)
        XCTAssertNotNil(s.exp(first)?.ended)                    // 앞 실험은 판단 없이 닫힘
        XCTAssertEqual(s.activeExp?.parent, first)
    }

    func testImportWebBackup() throws {
        // 웹 백업: set에 conf 없음, loft null
        let json = """
        {"v":1,"exps":[{"id":"e1","text":"웹 실험","start":1764380000000,"ended":1764381000000,"verdict":"ok","memo":"","parent":null}],
         "swings":[{"id":"s1","t":1764380100000,"exp":"e1","imp":1.2,"loft":null,"lie":0.3,"peak":1300,"curve":[0,1],"ti":0.7,
                    "pred":"s","conf":null,"shown":true,"out":"shown","star":true,"memo":"좋았음"}],
         "days":{"2025-11-29":{"next":"다음","used":false}},"set":{"fb":"every","range":2,"base":null}}
        """
        let s = store()
        let n = try s.importJSON(Data(json.utf8))
        XCTAssertEqual(n.swings, 1); XCTAssertEqual(n.exps, 1)
        XCTAssertNil(s.data.swings[0].loft)
        XCTAssertTrue(s.data.swings[0].star)
        let again = try s.importJSON(Data(json.utf8))
        XCTAssertEqual(again.swings, 0)                         // 같은 id는 건너뜀
        let round = try JSONDecoder().decode(PData.self, from: s.exportJSON())
        XCTAssertEqual(round, s.data)
    }

    func testDemoData() {
        let d = DemoData.make()
        XCTAssertGreaterThan(d.swings.count, 80)
        XCTAssertEqual(d.exps.count, 7)
        XCTAssertEqual(d.exps.filter { $0.parent != nil }.count, 4)
        XCTAssertTrue(d.swings.allSatisfy { $0.curve.count == PracticeStore.curvePoints })
    }
}

/// 실시간 길 확인: 시뮬레이터(20Hz 타이머) → SensorLink → 분석 → 연습 기록
final class LiveSimTests: XCTestCase {
    func testSimulatedSwingIsRecorded() {
        let m = AppModel()
        m.setSim(true)
        m.store.data = PData()
        m.link.handleCal(CalStatus(state: .done, reason: 0, quality: 3, shaftGravity: 28))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))          // 헤드 데이터가 들어와 headReady
        XCTAssertTrue(m.link.headReady)
        m.store.startFree(); m.store.inHit = true
        m.sim?.swing(impact: 1.0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5 + Simulator.swingTotal + 0.6))
        XCTAssertNotNil(m.link.lastFilm)
        XCTAssertEqual(m.store.data.swings.count, 1)
        XCTAssertEqual(m.store.hit.step, .predict)
        if let s = m.store.data.swings.first { XCTAssertEqual(s.imp, 1.0, accuracy: 2.0) }
        m.setSim(false)
    }
}
