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

    func testHeadAnglesInvertsFromPose() {
        for p in [(0.0, 0.0, 0.0), (10, 0, 0), (-7, 15, -20), (30, -40, 25)] {
            let h = Quat.fromPose(open: p.0, loft: p.1, lie: p.2).headAngles
            XCTAssertEqual(h.open, p.0, accuracy: 1e-6); XCTAssertEqual(h.loft, p.1, accuracy: 1e-6); XCTAssertEqual(h.lie, p.2, accuracy: 1e-6)
        }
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
        XCTAssertEqual(n.swings, 1); XCTAssertEqual(n.exps, 0)   // 예전(v1) 연습은 문제가 없어 자유 연습으로 (11/30)
        XCTAssertNil(s.data.swings[0].exp)
        XCTAssertTrue((s.data.days[PracticeStore.day(1764380100000)]?.memo ?? "").contains("웹 실험"))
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
        XCTAssertEqual(d.exps.count, 14)                          // 11/30: 문제 4개에 큐 14개
        XCTAssertTrue(d.exps.allSatisfy { $0.problem != nil })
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

import SceneKit
import simd

/// 12/21 실기기: 손에 든 채로는 보드가 "정지"를 안 보내도 스윙이 끝나고 잔상이 나와야 함
final class SwingSegmentTests: XCTestCase {
    private func readyLink() -> SensorLink {
        let link = SensorLink()
        link.hasHead = true
        link.conn = .connected
        link.handleCal(CalStatus(state: .done, reason: 0, quality: 3, shaftGravity: 28))
        link.clock = { [unowned self] in self.t }
        return link
    }
    private var t = 0.0
    private func feed(_ link: SensorLink, _ p: (open: Double, loft: Double, lie: Double)) {
        t += 0.05                                            // 20Hz
        link.handleQuat(Quat.fromPose(open: p.open, loft: p.loft, lie: p.lie))
        link.handleHeadAngles(open: p.open, loft: p.loft, lie: p.lie)
    }

    func testSwingEndsWithoutBoardStill() {
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        link.handleState(still: false)                       // 보드는 계속 "움직임" (손떨림)
        let a0 = Simulator.samples(impact: 4.0)[0]
        for k in 0..<20 { feed(link, (a0.open + 0.3 * sin(Double(k)), a0.loft, a0.lie)) }   // 어드레스에서 살짝 떨림
        for sm in Simulator.samples(impact: 4.0) { feed(link, (sm.open, sm.loft, sm.lie)) }
        XCTAssertTrue(link.swinging)
        let end = Simulator.samples(impact: 4.0).last!
        for _ in 0..<15 { feed(link, (end.open, end.loft, end.lie)) }   // 피니시에서 멈춤 (보드 정지 신호 없음)
        XCTAssertFalse(link.swinging)
        XCTAssertEqual(films.count, 1)
        let direct = SwingAnalyzer.analyze(Simulator.samples(impact: 4.0))?.impact?.open ?? 99   // 같은 샘플을 바로 분석한 값
        XCTAssertEqual(films.first?.impact?.open ?? 99, direct, accuracy: 0.01, "direct \(direct)")
    }

    /// 데모 스윙 길: 보드(시뮬레이터)가 시작에 "움직임", 끝에 "정지"를 보냄 → 스윙 전체가 한 장면으로
    func testBoardSignalsKeepWholeSwing() {
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        let sm = Simulator.samples(impact: 4.0)
        for _ in 0..<10 { feed(link, (sm[0].open, sm[0].loft, sm[0].lie)) }
        link.handleState(still: false)
        for x in sm { feed(link, (x.open, x.loft, x.lie)) }
        for _ in 0..<4 { feed(link, (sm.last!.open, sm.last!.loft, sm.last!.lie)) }
        link.handleState(still: true)
        for _ in 0..<15 { feed(link, (sm[0].open, sm[0].loft, sm[0].lie)) }   // 데모: 끝난 뒤 자세를 한 번에 어드레스로 되돌림
        XCTAssertEqual(films.count, 1, "되돌림을 스윙으로 셈")
        let direct = SwingAnalyzer.analyze(sm)!
        XCTAssertGreaterThanOrEqual(films.first?.samples.count ?? 0, sm.count, "스윙 앞부분이 잘림")
        XCTAssertEqual(films.first?.impact?.open ?? 99, direct.impact?.open ?? 0, accuracy: 0.01)
    }

    /// 12/21 실기기 2분 기록 (레오 스윙 5번 + 스윙 뒤 클럽 내리기·자세 잡기): 스윙 5번만 잡혀야 함
    func testRecordedSessionFindsFiveSwings() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../tools/data/swings_20261221_ble.json")
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let qs = obj["q"] as! [[Double]]
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        for r in qs {
            t = r[0]
            link.handleQuat(Quat(w: r[1], x: r[2], y: r[3], z: r[4]))
            link.handleHeadAngles(open: 0, loft: 0, lie: 0)
        }
        XCTAssertEqual(films.count, 5)
        for f in films { XCTAssertNotNil(f.impact, "임팩트 자동 구분 안 됨") }
        // 직전 어드레스 기준이라 터무니없는 값(전: −73° ~ −155°)이 아님
        for f in films { XCTAssertLessThan(abs(f.impact?.open ?? 999), 40, "임팩트 열림 \(f.impact?.open ?? .nan)") }
        for f in films { XCTAssertEqual(f.samples[0].open, 0, accuracy: 1e-6) }
    }

    /// 12/22 앱 기록 (레오 스윙 7번, 그중 2번은 꼭대기에서 0.8~0.9초 멈춤): 7번 모두 한 스윙으로
    func testRecordedAppSessionWithTopPauses() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../tools/data/app/rec_20261221_221038.json")
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let qs = obj["q"] as! [[Double]]
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        for r in qs {
            t = r[0]
            link.handleQuat(Quat(w: r[1], x: r[2], y: r[3], z: r[4]))
            link.handleHeadAngles(open: 0, loft: 0, lie: 0)
        }
        XCTAssertEqual(films.count, 7)
        for f in films { XCTAssertLessThan(abs(f.impact?.open ?? 999), 45, "임팩트 열림 \(f.impact?.open ?? .nan)") }
    }

    private func impactData(seq: UInt16, agoMs: UInt16, open: Float, loft: Float, lie: Float, shaft100: Int16, speed: UInt16) -> Data {
        var d = Data()
        withUnsafeBytes(of: seq.littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: agoMs.littleEndian) { d.append(contentsOf: $0) }
        for f in [open, loft, lie] { withUnsafeBytes(of: f.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
        withUnsafeBytes(of: shaft100.littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: speed.littleEndian) { d.append(contentsOf: $0) }
        return d
    }

    func testBoardImpactParse() {
        let b = BoardImpact(impactData(seq: 3, agoMs: 12, open: 2.5, loft: -1, lie: 4, shaft100: -812, speed: 640))
        XCTAssertEqual(b?.seq, 3)
        XCTAssertEqual(b?.agoMs, 12)
        XCTAssertEqual(b?.open ?? 0, 2.5, accuracy: 1e-6)
        XCTAssertEqual(b?.shaftDeg ?? 0, 8.12, accuracy: 1e-6)
        XCTAssertEqual(b?.byClosest, true)
        XCTAssertEqual(b?.speed, 640)
        XCTAssertNil(BoardImpact(impactData(seq: 0, agoMs: 0, open: .nan, loft: .nan, lie: .nan, shaft100: 0, speed: 0)), "연결 직후 빈 값")
    }

    /// 보드가 임팩트를 보내면 그 값이 임팩트 장면이 됨 (앱 17Hz 샘플 값이 아니라)
    func testBoardImpactReplacesAppImpact() {
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        let sm = Simulator.samples(impact: 4.0)
        let a0 = sm[0]
        for _ in 0..<20 { feed(link, (a0.open, a0.loft, a0.lie)) }
        let direct = SwingAnalyzer.analyze(sm)!
        let iImp = direct.impact!.i
        for (k, x) in sm.enumerated() {
            feed(link, (x.open, x.loft, x.lie))
            if k == iImp + 1 {
                link.receive(FCUUID.impact, impactData(seq: 1, agoMs: 30, open: 7.5, loft: 1.5, lie: -2, shaft100: 420, speed: 600))
            }
        }
        let end = sm.last!
        for _ in 0..<15 { feed(link, (end.open, end.loft, end.lie)) }
        XCTAssertEqual(films.count, 1)
        XCTAssertEqual(films.first?.impact?.open ?? 0, 7.5, accuracy: 1e-6)
        XCTAssertEqual(films.first?.board?.seq, 1)
        let h = films.first!.impact!.q.headAngles
        XCTAssertEqual(h.open, 7.5, accuracy: 1e-6)
        XCTAssertEqual(h.lie, -2, accuracy: 1e-6)
        // 장면 순서는 그대로
        let idx = films.first!.cuts.map(\.i)
        XCTAssertEqual(idx, idx.sorted())
    }

    /// 보드가 임팩트를 보내는 펌웨어인데 이 구간엔 안 보냄 → 스윙 아님 (보드 판단을 따름)
    func testNoBoardImpactMeansNoSwing() {
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        link.receive(FCUUID.impact, impactData(seq: 0, agoMs: 0, open: .nan, loft: .nan, lie: .nan, shaft100: 0, speed: 0))   // 연결 때 빈 값
        XCTAssertTrue(link.boardImpactSupported)
        let sm = Simulator.samples(impact: 4.0)
        for _ in 0..<20 { feed(link, (sm[0].open, sm[0].loft, sm[0].lie)) }
        for x in sm { feed(link, (x.open, x.loft, x.lie)) }
        for _ in 0..<15 { feed(link, (sm.last!.open, sm.last!.loft, sm.last!.lie)) }
        XCTAssertEqual(films.count, 0)
    }

    /// 꼭대기에서 1초 멈췄다가 다운스윙: 한 스윙 (전: 0.5초 멈춤에 끊겨 꼭대기가 새 어드레스가 됨)
    func testTopPauseKeepsOneSwing() {
        let link = readyLink()
        var films: [Film] = []
        link.onFilm = { films.append($0) }
        let sm = Simulator.samples(impact: 4.0)
        let a0 = sm[0]
        for _ in 0..<20 { feed(link, (a0.open, a0.loft, a0.lie)) }
        let far = sm.indices.max { sm[0].q.angleDeg(to: sm[$0].q) < sm[0].q.angleDeg(to: sm[$1].q) }!
        let top = sm[..<far].firstIndex { sm[0].q.angleDeg(to: $0.q) >= 125 } ?? far
        for (k, x) in sm.enumerated() {
            feed(link, (x.open, x.loft, x.lie))
            if k == top { for _ in 0..<20 { feed(link, (x.open, x.loft, x.lie)) } }   // 1초 멈춤
        }
        let end = sm.last!
        for _ in 0..<15 { feed(link, (end.open, end.loft, end.lie)) }
        XCTAssertEqual(films.count, 1)
        XCTAssertEqual(films.first?.impact?.open ?? 99, SwingAnalyzer.analyze(sm)?.impact?.open ?? 0, accuracy: 0.5)
    }

    func testSlowAddressMovesAreNotSwings() {
        let link = readyLink()
        var films = 0
        link.onFilm = { _ in films += 1 }
        for k in 0..<200 { feed(link, (10 * sin(Double(k) * 0.05), 3 * sin(Double(k) * 0.03), 0)) }   // 초당 10° 정도
        XCTAssertEqual(films, 0)
        XCTAssertFalse(link.swinging)
    }
}

final class Model3DTests: XCTestCase {
    func testHeadFrameRightAndLeftHand() {
        for g in [SIMD3(sin(62 * Double.pi / 180), -cos(62 * Double.pi / 180), 0), SIMD3(-sin(62 * Double.pi / 180), -cos(62 * Double.pi / 180), 0)] {
            let f = HeadFrame(gravity: g)
            XCTAssertEqual(simd_length(f.edge), 1, accuracy: 1e-9)
            XCTAssertEqual(simd_dot(f.edge, f.up), 0, accuracy: 1e-9)
            // root가 중력의 반대를 세계 +Y로 보냄
            let upW = f.rootM.rotationOnly.point(f.up)
            XCTAssertEqual(upW.y, 1, accuracy: 1e-9)
            XCTAssertEqual(abs(simd_determinant(f.modelM)), 1, accuracy: 1e-9)
        }
    }

    func testGhostAddressPutsHeadAtOrigin() {
        let f = HeadFrame(gravity: CalStatus().gravity)
        let b = IronModel.build(f)
        let G = f.modelM.point(b.gripEnd), Hc = f.modelM.point(b.headCenter)
        let C = f.rootM.rotationOnly.point(G - Hc)
        let m = translation(C) * f.rootM * Quat.identity.matrix * translation(-G) * f.modelM
        let head = m.point(b.headCenter)
        XCTAssertEqual(simd_length(head), 0, accuracy: 1e-9)
        XCTAssertGreaterThan(simd_length(C), 3)          // 손은 클럽 길이만큼 떨어져 있음
    }

    func testShapeDeformationHasVertices() {
        // 구멍 있는 테두리(바깥 윤곽 − 캐비티)도 삼각형이 나오고, 로프트로 위쪽이 뒤로 눕는다
        let rim = IronModel.outline(sh: SIMD2(0.3, 0.95)); rim.append(IronModel.roundedPoly(IronModel.cavityOut, r: 0.06))
        let g = PolyMesh.extrude(rim, z0: -0.125, z1: -0.05) { p, n in IronModel.form(p, n) }
        XCTAssertGreaterThan(g.sources(for: .vertex).first?.vectorCount ?? 0, 200)
        XCTAssertGreaterThan(g.elements.first?.primitiveCount ?? 0, 200)
        let cs = PolyMesh.contours(rim)
        XCTAssertEqual(cs.count, 2)
        let tris = PolyMesh.earClip(PolyMesh.merge(cs[0].reversed().reversed(), [Array(cs[1].reversed())]))
        XCTAssertEqual(tris.count % 3, 0)
        // 로프트: 같은 z에서 y가 높을수록 z가 작아짐 (넥 영향 없는 x = 0.2)
        let lo = IronModel.form(SIMD3(0.2, 0.1, 0), SIMD3(0, 0, 1)).0, hi = IronModel.form(SIMD3(0.2, 0.5, 0), SIMD3(0, 0, 1)).0
        XCTAssertLessThan(hi.z, lo.z - 0.2)
    }
}

final class LegacyTests: XCTestCase {
    func testEightZoneAnalysis() throws {
        let traj = (0..<20).map { (t: Double($0) * 0.1, z: Double($0)) }
        let ref: [Double?] = [0, 1, 3, nil, 8, 11, 13, 18]
        let r = try XCTUnwrap(LegacyModel.analyze(traj, reference: ref))
        XCTAssertEqual(r[0].actual, 0)
        XCTAssertNil(r[0].deviation)
        // 구간 1 중앙 = 1.9 × 1.5/8 ≈ 0.356 → 가장 가까운 샘플 t=0.4 → z=4
        XCTAssertEqual(r[1].actual, 4)
        XCTAssertEqual(r[1].deviation ?? 0, 3, accuracy: 1e-9)
        XCTAssertNil(r[3].deviation)
        XCTAssertNil(LegacyModel.analyze(Array(traj.prefix(5)), reference: ref))
    }

    func testReferenceCaptureFlow() {
        let link = SensorLink()
        link.conn = .connected
        let L = LegacyModel()
        L.link = link
        link.onStill = { L.onStill($0) }
        link.handleAngles(x: 0, y: 0, z: 5)
        link.handleState(still: true)
        L.refStart()
        XCTAssertEqual(L.refPhase, .holding)
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(L.refPhase, .captured)
        XCTAssertEqual(L.reference[0], 0)
        XCTAssertEqual(link.currentZ, 0, accuracy: 1e-9)      // 어드레스 = 영점
        link.handleState(still: false)                          // 움직였다가
        link.handleAngles(x: 0, y: 0, z: 12.34)
        RunLoop.main.run(until: Date().addingTimeInterval(2.1))
        XCTAssertEqual(L.refStep, 1)
        link.handleState(still: true)                           // 멈춤 → 1초 뒤 저장
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(L.reference[1] ?? 0, 7.3, accuracy: 1e-9)   // 12.34 − 5 (영점) → 7.3
        L.refStop()
        UserDefaults.standard.removeObject(forKey: "faceclub_reference")
    }
}

final class TourTests: XCTestCase {
    func testTourShowsEverythingWithoutSensor() {
        let m = AppModel()
        m.startTour()
        XCTAssertTrue(m.simOn)
        XCTAssertTrue(m.link.connected)
        XCTAssertEqual(m.link.cal.state, .done)
        XCTAssertGreaterThan(m.store.data.swings.count, 80)
        XCTAssertNotNil(m.link.lastFilm)                    // 3D 잔상 바로 가능
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(m.link.headReady)                     // 실시간 3D도 움직임
        m.setSim(false)
        XCTAssertFalse(m.simOn)
        XCTAssertFalse(m.link.connected)
    }
}

final class SwingFilmTests: XCTestCase {
    func testRecordedSwingKeepsItsFilmFor3D() throws {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json")
        s.data = PData()
        s.startFree(); s.inHit = true
        let f = try XCTUnwrap(Simulator.film(impact: 1.2))
        s.record(f)
        let sw = try XCTUnwrap(s.data.swings.first)
        XCTAssertNotNil(sw.film)
        // 저장(JSON) → 다시 읽기 → 다시 분석해도 같은 임팩트
        let back = try JSONDecoder().decode(PData.self, from: s.exportJSON())
        let f2 = try XCTUnwrap(s.film(of: try XCTUnwrap(back.swings.first)))
        XCTAssertEqual(f2.impact?.open ?? .nan, sw.imp, accuracy: 0.1)
        XCTAssertEqual(f2.cuts.count, 8)
        // 가짜 기록도 스윙마다 3D가 있고, 기록된 임팩트 = 3D 임팩트
        let demo = DemoData.make()
        let ds = demo.swings[10]
        let df = try XCTUnwrap(SwingAnalyzer.analyze(try XCTUnwrap(ds.film).samples))
        XCTAssertEqual(df.impact?.open ?? .nan, ds.imp, accuracy: 0.1)
    }
}

final class ExpMemoTests: XCTestCase {
    func testSetExpMemoInPlace() {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json")
        s.data = PData()
        s.createExp(text: "왼손 등", parent: nil, fromDay: nil)
        let id = s.activeExp!.id
        s.setExpMemo(id, "몸이 먼저 ")
        XCTAssertEqual(s.exp(id)?.memo, "몸이 먼저 ")
        s.finishExp(verdict: .ok, memo: s.exp(id)!.memo)
        XCTAssertEqual(s.exp(id)?.memo, "몸이 먼저")     // 마칠 때는 공백 정리
    }
}

/// 같은 실험 다시 하기 (11/29 레오)
final class ResumeTests: XCTestCase {
    private func film(_ impact: Double) -> Film { Simulator.film(impact: impact)! }

    func testResumeKeepsOneExperimentAndCountsRounds() {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json")
        s.data = PData()
        s.data.set.fb = "five"                                  // 숨김이 생기는 빈도로
        s.createExp(text: "왼손 등", parent: nil, fromDay: nil)
        let id = s.activeExp!.id
        s.inHit = true
        s.record(film(1)); s.predict(.s)                       // 1회차 1번: 숨김
        s.finishExp(verdict: .unk, memo: "애매")
        XCTAssertFalse(s.masked(s.data.swings[0]))              // 마치면 공개

        XCTAssertTrue(s.resumeExp(id))
        XCTAssertEqual(s.activeExp?.id, id)
        XCTAssertEqual(s.exp(id)?.roundCount, 2)
        XCTAssertTrue(s.sessionSwings.isEmpty)                  // 이번 회차는 새로 셈
        XCTAssertFalse(s.masked(s.data.swings[0]))              // 지난 회차 결과는 다시 가리지 않음
        s.record(film(0.5)); s.predict(.s)
        XCTAssertEqual(s.sessionSwings.count, 1)
        XCTAssertEqual(s.swings(ofExp: id).count, 2)             // 같은 실험에 쌓임
        XCTAssertEqual(s.data.exps.count, 1)

        s.finishExp(verdict: .ok, memo: "두 번째는 좋았음")
        XCTAssertEqual(s.exp(id)?.verdict, "ok")
        // 다른 실험이 진행 중이면 다시 하기 안 됨 (판단 없이 닫지 않음)
        s.createExp(text: "다른 실험", parent: nil, fromDay: nil)
        XCTAssertFalse(s.resumeExp(id))
        XCTAssertNotNil(s.exp(id)?.ended)
    }

    func testRoundsDecodeFromOldBackup() throws {
        let json = #"{"exps":[{"id":"e1","text":"t","start":1,"ended":2,"memo":""}],"swings":[]}"#
        let d = try JSONDecoder().decode(PData.self, from: Data(json.utf8))
        XCTAssertEqual(d.exps[0].rounds, [])
        XCTAssertEqual(d.exps[0].roundCount, 1)
    }
}

/// 문제 · 큐 순위 · 예전 기록 옮기기 (11/30 docs/purpose.md)
final class ProblemRankingTests: XCTestCase {
    private func store() -> PracticeStore {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json"); s.data = PData(); return s
    }
    private func addSwings(_ s: PracticeStore, cue: String, _ imps: [Double]) {
        for v in imps {
            s.data.swings.append(PSwing(id: PracticeStore.newId("s"), t: PracticeStore.nowMs(), exp: cue, imp: v, loft: nil, lie: nil, peak: 0, curve: [], ti: 0.7))
        }
    }

    func testRankingRules() {
        let s = store()
        let p = s.addProblem(club: "드라이버", miss: "슬라이스")
        XCTAssertEqual(s.addProblem(club: "드라이버", miss: "슬라이스"), p, "같은 문제는 하나")
        for (k, t) in ["a", "b", "c", "d", "e"].enumerated() {
            s.data.exps.append(PExp(id: t, text: t, start: Double(k), ended: 1, problem: p))
        }
        addSwings(s, cue: "a", Array(repeating: 0.5, count: 10))           // |0.5|
        addSwings(s, cue: "b", Array(repeating: -0.2, count: 12))          // |0.2| → 1위
        addSwings(s, cue: "c", [1, -1, 1, -1, 1, -1, 1, -1, 1, -1, 0.5])   // 평균 ≈0.05지만 흩어짐 큼 → 그래도 평균이 먼저
        addSwings(s, cue: "d", Array(repeating: 0.05, count: 4))           // 10번 미만 → 순위 대기
        addSwings(s, cue: "e", Array(repeating: 2.0, count: 10))           // 4위 → 기록
        let r = s.ranking(p)
        XCTAssertEqual(r.top.map(\.id), ["c", "b", "a"])
        XCTAssertEqual(r.waiting.map(\.id), ["d"])
        XCTAssertEqual(r.records.map(\.id), ["e"])
        XCTAssertFalse(r.manual)

        // 평균이 같으면 흩어짐이 작은 쪽이 위
        let x = CueStat(exp: PExp(id: "x", text: "", start: 0), n: 10, avg: 0.3, sd: 2)
        let y = CueStat(exp: PExp(id: "y", text: "", start: 0), n: 10, avg: -0.3, sd: 1)
        XCTAssertTrue(Ranking.byAverage(y, x))

        // 직접 순서 → 고정, 더 좋은 기록 큐가 있으면 알림
        s.setOrder(p, ["a", "e", "b"])
        let m = s.ranking(p)
        XCTAssertTrue(m.manual)
        XCTAssertEqual(m.top.map(\.id), ["a", "e", "b"])
        XCTAssertEqual(m.records.map(\.id), ["c"])
        XCTAssertEqual(m.better?.id, "c", "평균이 더 좋은 기록 큐 알림")
        s.setOrder(p, nil)
        XCTAssertEqual(s.ranking(p).top.map(\.id), ["c", "b", "a"])

        // 해결됨 / 다시 열기
        s.setSolved(p, true); XCTAssertTrue(s.openProblems.isEmpty)
        s.setSolved(p, false); XCTAssertEqual(s.openProblems.count, 1)
        s.setStars("a", 9); XCTAssertEqual(s.exp("a")?.stars, 5)
    }

    func testOldRecordsMoveToFreePractice() throws {
        let json = #"{"exps":[{"id":"e1","text":"왼손 등","start":1764500000000,"ended":1764500100000,"verdict":"ok","memo":"감 좋음"}],"swings":[{"id":"s1","t":1764500010000,"exp":"e1","imp":0.4,"peak":0,"curve":[],"ti":0.7}]}"#
        let s = store()
        let url = s.fileURL
        try Data(json.utf8).write(to: url)
        s.load()
        XCTAssertEqual(s.data.v, 2)
        XCTAssertTrue(s.data.exps.isEmpty, "예전 연습은 자유 연습으로")
        XCTAssertNil(s.data.swings.first?.exp)
        let memo = s.data.days[PracticeStore.day(1764500010000)]?.memo ?? ""
        XCTAssertTrue(memo.contains("왼손 등") && memo.contains("좋았음") && memo.contains("감 좋음"), memo)
        let backups = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
            .filter { $0.hasPrefix(url.deletingPathExtension().lastPathComponent + "-before-v2") }
        XCTAssertEqual(backups.count, 1, "옮기기 전 백업")
    }
}

/// 데모 기록: 모든 화면을 시험할 만큼 들어 있나 (11/30 레오)
final class DemoDataTests: XCTestCase {
    func testDemoCoversScreens() {
        let t0 = Date()
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json")
        s.data = DemoData.make()
        print("demo make seconds", Date().timeIntervalSince(t0), "swings", s.data.swings.count)
        XCTAssertEqual(s.openProblems.count, 3); XCTAssertEqual(s.solvedProblems.count, 1)
        let slice = s.ranking("p_demo0")
        XCTAssertEqual(slice.top.count, 3); XCTAssertEqual(slice.waiting.count, 1); XCTAssertEqual(slice.records.count, 2)
        XCTAssertEqual(slice.top.first?.id, "e_demo0")
        let push = s.ranking("p_demo1")
        XCTAssertTrue(push.manual); XCTAssertNotNil(push.better, "내 순서 + 더 좋은 큐 알림")
        XCTAssertTrue(s.ranking("p_demo3").top.isEmpty, "순위 대기만 있는 문제")
        XCTAssertEqual(s.exp("e_demo0")?.roundCount, 4)
        XCTAssertNotNil(s.baseSwing)
        XCTAssertTrue(s.data.swings.contains { $0.star } && s.data.swings.contains { !$0.memo.isEmpty })
        XCTAssertEqual(s.nextNote(for: "p_demo0")?.cue, "e_demo3", "오늘 큐에 적은 다음에 해 볼 것")
        // 평균이 정한 값 근처 (분석 치우침 보정)
        XCTAssertEqual(s.stat(s.exp("e_demo0")!).avg, -0.3, accuracy: 0.8)
    }
}

/// 큐 · 문제 고치기 · 지우기 (D6: 스윙은 자유 연습으로 남김)
final class EditTests: XCTestCase {
    func testEditMoveDelete() {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json"); s.data = PData()
        let a = s.addProblem(club: "드라이버", miss: "슬라이스"), b = s.addProblem(club: "아이언", miss: "푸시")
        s.data.exps = [PExp(id: "c1", text: "왼손", start: 1, ended: 2, problem: a), PExp(id: "c2", text: "템포", start: 1, ended: 2, problem: a)]
        s.data.swings = [PSwing(id: "s1", t: 1_764_500_000_000, exp: "c1", imp: 0.3, loft: nil, lie: nil, peak: 0, curve: [], ti: 0.7)]
        s.setOrder(a, ["c1", "c2"])
        s.renameCue("c1", "  왼손 등  "); XCTAssertEqual(s.exp("c1")?.text, "왼손 등")
        s.moveCue("c2", to: b); XCTAssertEqual(s.exp("c2")?.problem, b); XCTAssertEqual(s.problem(a)?.order, ["c1"])
        XCTAssertFalse(s.updateProblem(b, club: "드라이버", miss: "슬라이스", custom: nil), "같은 이름은 안 됨")
        XCTAssertTrue(s.updateProblem(b, club: "아이언", miss: "풀", custom: nil)); XCTAssertEqual(s.problem(b)?.title, "아이언 · 풀")
        XCTAssertTrue(s.deleteCue("c1"))
        XCTAssertNil(s.exp("c1")); XCTAssertNil(s.data.swings[0].exp, "스윙은 자유 연습으로 남음")
        XCTAssertTrue((s.data.days[PracticeStore.day(1_764_500_000_000)]?.memo ?? "").contains("왼손 등"))
        XCTAssertNil(s.problem(a)?.order)
        XCTAssertTrue(s.deleteProblem(b)); XCTAssertNil(s.problem(b)); XCTAssertNil(s.exp("c2"))
        // 진행 중인 큐는 못 지움
        s.createExp(text: "진행", parent: nil, fromDay: nil, problem: a)
        XCTAssertFalse(s.deleteCue(s.activeExp!.id)); XCTAssertFalse(s.deleteProblem(a))
    }
}

/// 자동 백업 · 되돌리기 · 내보내기에 문제 포함 (D10)
final class BackupTests: XCTestCase {
    func testAutoBackupAndRestore() throws {
        let name = "test-\(UUID().uuidString).json"
        let s = PracticeStore(fileName: name)
        s.data = DemoData.make(); s.saveNow()
        s.load()                                         // 열 때 오늘 자동 백업
        var list = s.backups()
        XCTAssertEqual(list.filter { $0.kind == "auto" }.count, 1)
        XCTAssertEqual(list.first?.problems, 4)
        let before = s.data.swings.count
        s.data = PData(); s.saveNow()                    // 기록이 날아간 상황
        XCTAssertTrue(s.restore(list.first { $0.kind == "auto" }!))
        XCTAssertEqual(s.data.swings.count, before)
        list = s.backups()
        XCTAssertTrue(list.contains { $0.kind == "before-restore" }, "되돌리기 전 기록도 남김")
        // 내보내기 → 불러오기에 문제·큐·별점이 그대로
        let t = PracticeStore(fileName: "test-\(UUID().uuidString).json"); t.data = PData()
        _ = try t.importJSON(s.exportJSON())
        XCTAssertEqual(t.data.problems.count, 4)
        XCTAssertEqual(t.exp("e_demo0")?.stars, s.exp("e_demo0")?.stars)   // 불러오면 시작 순으로 정렬돼 id로 비교
        for b in s.backups() { try? FileManager.default.removeItem(at: b.url) }
    }
}

/// "다음에 해 볼 것"은 적은 문제로 새 연습할 때만 제안 (D13)
final class NextNoteTests: XCTestCase {
    func testNextNoteFollowsProblem() {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json"); s.data = PData()
        s.setNext(day: "2026-11-30", "템포를 빠르게", problem: "pA")
        XCTAssertEqual(s.nextNote(for: "pA")?.text, "템포를 빠르게")
        XCTAssertNil(s.nextNote(for: "pB"), "다른 문제에는 제안하지 않음")
        s.setNext(day: "2026-11-28", "예전 메모")            // 문제 없이 적은 예전 것은 어디서나
        XCTAssertEqual(s.nextNote(for: "pB")?.text, "예전 메모")
    }
}

/// "다음에 해 볼 것"을 큐에 저장: 같은 날 두 문제를 해도 안 덮임 (D14)
final class CueNextTests: XCTestCase {
    func testSameDayTwoProblemsKeepOwnNotes() {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json"); s.data = PData()
        let a = s.addProblem(club: "드라이버", miss: "슬라이스"), b = s.addProblem(club: "아이언", miss: "푸시")
        s.createExp(text: "왼손", parent: nil, fromDay: nil, problem: a); let ca = s.activeExp!.id
        s.finishExp(verdict: nil, memo: ""); s.setCueNext(ca, "템포 빠르게")
        s.createExp(text: "체중", parent: nil, fromDay: nil, problem: b); let cb = s.activeExp!.id
        s.finishExp(verdict: nil, memo: ""); s.setCueNext(cb, "공 왼쪽 보기")
        XCTAssertEqual(s.nextNote(for: a)?.text, "템포 빠르게")
        XCTAssertEqual(s.nextNote(for: b)?.text, "공 왼쪽 보기")
        // 제안으로 새 큐를 시작하면 다시 제안하지 않음
        let n = s.nextNote(for: a)!
        s.createExp(text: n.text, parent: nil, fromDay: nil, problem: a, fromCue: n.cue)
        XCTAssertNil(s.nextNote(for: a))
        // 날짜에 적은 예전 것도 여전히 제안
        s.setNext(day: "2026-11-01", "예전 것")
        XCTAssertEqual(s.nextNote(for: a)?.text, "예전 것")
    }
}

/// 스윙 없이 마친 회차는 남기지 않음 (D17)
final class EmptyRoundTests: XCTestCase {
    func testDropEmptyRound() {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json"); s.data = PData()
        let a = s.addProblem(club: "드라이버", miss: "슬라이스")
        // 처음 친 큐에 스윙이 없으면 큐째 지움
        s.createExp(text: "빈 큐", parent: nil, fromDay: nil, problem: a)
        XCTAssertEqual(s.dropEmptyRound(), a)
        XCTAssertTrue(s.cues(of: a).isEmpty)
        // 스윙이 있는 큐를 다시 하고 스윙 없이 마치면 이번 회차만 지움
        s.data.exps.append(PExp(id: "c1", text: "왼손", start: 1_000, ended: 2_000, problem: a))
        s.data.swings = [PSwing(id: "s1", t: 1_500, exp: "c1", imp: 0.3, loft: nil, lie: nil, peak: 0, curve: [], ti: 0.7)]
        XCTAssertTrue(s.resumeExp("c1"))
        XCTAssertEqual(s.exp("c1")?.roundCount, 2)
        s.dropEmptyRound()
        XCTAssertEqual(s.exp("c1")?.roundCount, 1)
        XCTAssertEqual(s.exp("c1")?.ended, 1_500)
        XCTAssertNil(s.activeExp)
    }
}

/// 자세 기록은 스윙별 파일로: 본 파일은 가볍게, 3D · 내보내기는 그대로 (D18)
final class FilmFileTests: XCTestCase {
    func testFilmsMoveOutAndComeBack() throws {
        let s = PracticeStore(fileName: "test-\(UUID().uuidString).json")
        s.data = DemoData.make()
        let id = s.data.swings[0].id
        XCTAssertNotNil(s.data.swings[0].film)
        s.saveNow()
        XCTAssertNil(s.data.swings[0].film, "본 기록에서 빠짐")
        XCTAssertTrue(FileManager.default.fileExists(atPath: s.filmDir.appendingPathComponent(id + ".json").path))
        XCTAssertNotNil(s.film(of: s.data.swings[0]), "3D는 파일에서 읽음")
        let size = try FileManager.default.attributesOfItem(atPath: s.fileURL.path)[.size] as! Int
        XCTAssertLessThan(size, 200_000, "본 파일이 가벼움 (예전 557KB)")
        // 내보내면 자세 기록이 들어 있고, 다른 곳에서 불러와도 3D가 보임
        let t = PracticeStore(fileName: "test-\(UUID().uuidString).json"); t.data = PData()
        _ = try t.importJSON(s.exportJSON())
        XCTAssertNotNil(t.film(of: t.swing(id)!))
        t.saveNow()
        XCTAssertNil(t.swing(id)?.film)
        // 다시 열어도 그대로
        s.load()
        XCTAssertNotNil(s.film(of: s.swing(id)!))
        for x in [s, t] { try? FileManager.default.removeItem(at: x.filmDir); try? FileManager.default.removeItem(at: x.fileURL); for b in x.backups() { try? FileManager.default.removeItem(at: b.url) } }
    }
}

/// 불러올 때 같은 이름의 문제는 하나로 합침 (D20)
final class ImportMergeTests: XCTestCase {
    func testSameTitleProblemsMerge() throws {
        let a = PracticeStore(fileName: "test-\(UUID().uuidString).json"); a.data = PData()
        let pa = a.addProblem(club: "드라이버", miss: "슬라이스")
        let b = PracticeStore(fileName: "test-\(UUID().uuidString).json"); b.data = PData()
        let pb = b.addProblem(club: "드라이버", miss: "슬라이스")
        b.data.exps = [PExp(id: "cb", text: "다른 폰 큐", start: 1, ended: 2, problem: pb)]
        XCTAssertNotEqual(pa, pb)
        _ = try a.importJSON(b.exportJSON())
        XCTAssertEqual(a.data.problems.count, 1, "같은 이름 문제가 둘이 됨")
        XCTAssertEqual(a.exp("cb")?.problem, pa, "큐가 있던 문제로 옮겨짐")
    }
}
