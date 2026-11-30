import XCTest

/// 실제 화면을 눌러 보는 테스트 (11/29: 홈 실험을 펼친 뒤 임팩트 그래프 점을 누르면 앱이 죽던 문제)
final class TapFlowTests: XCTestCase {
    /// 아래 떠 있는 버튼·탭 바에 가리지 않게 화면 위쪽 65% 안으로 올림 (11/30 탭 바가 생긴 뒤)
    private func bringUp(_ e: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where e.frame.maxY > app.frame.height * 0.65 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
    }

    func testTapImpactDotOnHomeOpensSwing3D() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "homeopen"]     // 데모 기록 + 첫 실험 펼침
        app.launch()
        let header = app.staticTexts["swingFlowTitle"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8), "실험이 펼쳐지지 않음")
        // 펼친 실험의 그래프: 제목 바로 아래
        let f = header.frame
        let point = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.minX + 180, dy: f.maxY + 60))
        point.tap()
        XCTAssertTrue(app.navigationBars["스윙 3D"].waitForExistence(timeout: 5), "3D 시트가 열리지 않음")
        XCTAssertEqual(app.state, .runningForeground, "앱이 종료됨")
        // 시트 안에서 다음 스윙으로 넘겨도 살아 있어야 함
        app.buttons["chevron.right"].firstMatch.tap()
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["닫기"].tap()
        XCTAssertTrue(app.staticTexts["swingFlowTitle"].firstMatch.waitForExistence(timeout: 3))
    }

    /// 펼친 실험의 메모를 그 자리에서 고침
    func testEditExperimentMemoInPlace() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "homeopen"]
        app.launch()
        XCTAssertTrue(app.staticTexts["swingFlowTitle"].firstMatch.waitForExistence(timeout: 8))
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "메모 칸이 없음")
        field.tap()
        XCTAssertTrue(app.buttons["완료"].waitForExistence(timeout: 3), "편집 중 완료 버튼이 없음")
        field.typeText(" 템포도 좋았음")
        app.buttons["완료"].tap()
        XCTAssertTrue((field.value as? String ?? "").contains("템포도 좋았음"), "메모가 바뀌지 않음: \(String(describing: field.value))")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// 그래프 밑 스윙 한 줄을 누르면 그 스윙 3D
    func testTapSwingRowOpens3D() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "homeopen"]
        app.launch()
        XCTAssertTrue(app.staticTexts["swingFlowTitle"].firstMatch.waitForExistence(timeout: 8))
        let row = app.buttons.containing(NSPredicate(format: "label MATCHES '^1, [0-9]+:[0-9]{2}, .*'")).firstMatch   // 스윙 줄 "1, 19:00, −0.4°"
        XCTAssertTrue(row.waitForExistence(timeout: 3), "스윙 줄이 없음")
        bringUp(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["스윙 3D"].waitForExistence(timeout: 5), "3D 시트가 열리지 않음")
    }

    /// 마친 실험을 펼치면 아래 버튼이 "다시 연습하기" → 치는 화면
    func testResumeExperimentGoesToHit() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "homeopen"]
        app.launch()
        XCTAssertTrue(app.staticTexts["swingFlowTitle"].firstMatch.waitForExistence(timeout: 8))
        let resume = app.buttons["다시 연습하기"]   // 펼친 실험이 있으면 아래 고정 버튼이 바뀜
        XCTAssertTrue(resume.waitForExistence(timeout: 3), "다시 연습하기 버튼이 없음")
        resume.tap()
        XCTAssertTrue(app.navigationBars["연습 중"].waitForExistence(timeout: 5), "치는 화면으로 가지 않음")
        XCTAssertTrue(app.staticTexts["스윙하세요"].exists)
    }

    /// 회차가 2개인 실험: 회차 요약 줄을 누르면 그 회차 스윙만
    func testRoundSummaryPicksRound() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "rounds"]
        app.launch()
        XCTAssertTrue(app.staticTexts["swingFlowTitle"].firstMatch.waitForExistence(timeout: 8))
        let first = app.buttons.containing(NSPredicate(format: "label BEGINSWITH '1회차'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 3), "1회차 줄이 없음")
        bringUp(first, in: app)
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label MATCHES '^[0-9]+, 19:0[0-9], .*'")).firstMatch.exists, "처음엔 최근 회차만")
        first.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label MATCHES '^[0-9]+, 19:0[0-9], .*'")).firstMatch.waitForExistence(timeout: 3), "1회차 스윙이 안 보임")
    }

    /// 실험 결과(마치기) 화면 그래프 점도 누르면 그 스윙 3D (11/30)
    func testTapDotOnConfirmOpens3D() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "confirm"]
        app.launch()
        let header = app.staticTexts["가로선 = 평균"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8), "실험 결과 그래프가 없음")
        let f = header.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.minX - 60, dy: f.maxY + 90)).tap()
        XCTAssertTrue(app.navigationBars["스윙 3D"].waitForExistence(timeout: 5), "3D 시트가 열리지 않음")
        app.buttons["닫기"].tap()
        XCTAssertTrue(header.waitForExistence(timeout: 3))
    }

    /// 연습 결과에서 저장하면 그 큐의 문제 화면으로 (11/30 새 흐름)
    func testSaveExperimentReturnsToHomeCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "confirm"]
        app.launch()
        XCTAssertTrue(app.staticTexts["다음에 해 볼 것"].waitForExistence(timeout: 8), "다음에 해 볼 것 칸이 없음")
        let save = app.buttons["저장"]
        for _ in 0..<3 where !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.navigationBars["문제"].waitForExistence(timeout: 5), "저장 뒤 그 문제 화면으로 가지 않음")   // 11/30 새 흐름
    }

    /// 자유 연습을 펼친 채 같은 날 연습 카드를 펼쳐도 앞 카드는 닫히지 않음 (11/30: 앞 카드가 닫히며 화면이 튀던 문제)
    func testOpeningFreeKeepsExperimentOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "freeopen"]
        app.launch()
        XCTAssertTrue(app.staticTexts["swingFlowTitle"].firstMatch.waitForExistence(timeout: 8), "자유 연습이 안 펼쳐짐")
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS '오른 팔꿈치'")).firstMatch   // 오늘 첫 연습 카드
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: "swingFlowTitle").element(boundBy: 1).waitForExistence(timeout: 3), "연습 카드가 펼쳐지지 않았거나 자유 연습이 닫힘")
        XCTAssertEqual(app.staticTexts.matching(identifier: "swingFlowTitle").count, 2)
    }

    /// 스윙 3D 화면에서 그 스윙 메모를 적고, 다시 열어도 남아 있음 (11/30 A)
    func testSwingMemoInSwingSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "homeopen"]
        app.launch()
        let header = app.staticTexts["swingFlowTitle"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        let f = header.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.minX + 180, dy: f.maxY + 60)).tap()
        let sheet = app.navigationBars["스윙 3D"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let field = app.descendants(matching: .any)["swingMemo"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "스윙 메모 칸이 없음")
        field.tap()
        field.typeText("왼손 느낌 좋음")
        app.buttons["완료"].tap()
        app.buttons["닫기"].tap()
        XCTAssertTrue(header.waitForExistence(timeout: 3))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.minX + 180, dy: f.maxY + 60)).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let again = app.descendants(matching: .any)["swingMemo"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        XCTAssertTrue((again.value as? String ?? "").contains("왼손 느낌 좋음"), "다시 열었을 때 메모가 없음: \(String(describing: again.value))")
    }

    /// 큐 탭: 문제 카드 → 문제 화면, 탭 바로 기록 탭 (11/30 새 흐름)
    func testCueTabProblemAndTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "cuetab"]
        app.launch()
        XCTAssertTrue(app.staticTexts["드라이버 · 슬라이스"].firstMatch.waitForExistence(timeout: 8), "큐 탭 문제 카드가 없음")
        app.staticTexts["드라이버 · 슬라이스"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["문제"].waitForExistence(timeout: 5), "문제 화면이 안 열림")
        XCTAssertTrue(app.buttons["이 문제로 연습"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["tab.rec"].tap()
        XCTAssertTrue(app.staticTexts["기록"].firstMatch.waitForExistence(timeout: 3), "기록 탭으로 안 바뀜")
    }

    /// 큐 탭 → 새 연습: 문제 골라 새 큐 적고 시작 → 연습 중 (11/30 새 흐름)
    func testNewPracticeWithProblemAndCue() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "cuetab"]
        app.launch()
        XCTAssertTrue(app.buttons["새 연습"].waitForExistence(timeout: 8))
        app.buttons["새 연습"].tap()
        XCTAssertTrue(app.staticTexts["어떤 문제를 고칠까요?"].waitForExistence(timeout: 5))
        let input = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.element(boundBy: app.textFields.count - 1)
        input.tap()
        input.typeText("공 오른쪽을 본다")
        app.buttons["시작"].tap()
        XCTAssertTrue(app.navigationBars["연습 중"].waitForExistence(timeout: 5), "연습 중 화면으로 가지 않음")
        XCTAssertTrue(app.staticTexts["공 오른쪽을 본다"].exists)
    }

    /// 문제 화면의 큐를 누르면 큐 화면 (기록·숫자·회차, 다시 연습하기). 센서 칩을 누르면 센서 조작 (12/1)
    func testCueDetailAndSensorChip() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "problem"]
        app.launch()
        XCTAssertTrue(app.navigationBars["문제"].waitForExistence(timeout: 8))
        app.staticTexts["임팩트 직전에 왼손 등을 덜 돌린다"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["큐"].waitForExistence(timeout: 5), "큐 화면이 안 열림")
        XCTAssertTrue(app.staticTexts["내 별점"].exists)
        XCTAssertTrue(app.buttons["다시 연습하기"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["sensorChip"].waitForExistence(timeout: 5))
        app.buttons["sensorChip"].tap()
        XCTAssertTrue(app.staticTexts["센서"].waitForExistence(timeout: 3), "센서 시트가 안 열림")
    }

    /// 첫 실행: 큐 탭에 "시작하기" 세 단계, 다음 단계 버튼 → 새 연습 (D5)
    func testGettingStartedOnEmptyApp() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "empty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["시작하기"].waitForExistence(timeout: 8), "시작하기 카드가 없음")
        XCTAssertTrue(app.staticTexts["고칠 문제 정하기"].exists)
        app.buttons.matching(identifier: "새 연습").element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["어떤 문제를 고칠까요?"].waitForExistence(timeout: 5))
    }

    /// 큐 화면 ⋯ → 문장 고치기 → 저장하면 제목이 바뀜 (D6)
    func testRenameCueFromMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "cue"]
        app.launch()
        XCTAssertTrue(app.navigationBars["큐"].waitForExistence(timeout: 8))
        app.buttons["cueMenu"].tap()
        app.buttons["문장 고치기"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.clearAndType("왼손 등을 덜 돌린다 (고침)")
        app.alerts.buttons["저장"].tap()
        XCTAssertTrue(app.staticTexts["왼손 등을 덜 돌린다 (고침)"].waitForExistence(timeout: 3), "문장이 안 바뀜")
    }

    /// 숨긴 결과는 예측이 맞았는지도 숨김 (결과가 드러나지 않게, D7)
    func testHiddenResultDoesNotLeak() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "revhidden"]
        app.launch()
        XCTAssertTrue(app.staticTexts["결과 숨김"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["예측 적중"].exists, "숨긴 결과인데 예측 적중을 보여줌")
    }

    /// 큐 ⋯ → 큐 지우기 → 확인하면 문제 화면으로 돌아가고 그 큐가 없음 (D6)
    func testDeleteCueFromMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "cue"]
        app.launch()
        XCTAssertTrue(app.navigationBars["큐"].waitForExistence(timeout: 8))
        let text = "임팩트 직전에 왼손 등을 덜 돌린다"
        app.buttons["cueMenu"].tap()
        app.buttons["큐 지우기"].tap()
        let confirm = app.sheets.buttons["큐 지우기"].exists ? app.sheets.buttons["큐 지우기"] : app.buttons.matching(identifier: "큐 지우기").element(boundBy: 0)
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '자유 연습으로 남아요'")).firstMatch.exists, "스윙이 남는다는 안내가 없음")
        confirm.tap()
        XCTAssertTrue(app.navigationBars["문제"].waitForExistence(timeout: 5), "문제 화면으로 안 돌아감")
        XCTAssertFalse(app.staticTexts[text].exists, "지운 큐가 남아 있음")
    }

    /// 설정 > 백업에서 되돌리기: 자동 백업이 보이고 되돌리기 확인 창이 뜸 (D10)
    func testBackupList() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "backups"]
        app.launch()
        XCTAssertTrue(app.staticTexts["백업에서 되돌리기"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '자동 백업'")).firstMatch.exists)
        app.buttons["되돌리기"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["이 백업으로 되돌릴까요?"].waitForExistence(timeout: 3))
    }

    /// 해결된 문제로 연습하면 다시 열림: 버튼 "다시 열고 연습" → 안내 → 시작 (D12)
    func testPracticeOnSolvedProblemReopens() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "problem2"]
        app.launch()
        let go = app.buttons["다시 열고 연습"]
        XCTAssertTrue(go.waitForExistence(timeout: 8))
        go.tap()
        XCTAssertTrue(app.staticTexts["어떤 문제를 고칠까요?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["reopenNote"].exists, "다시 열린다는 안내가 없음")
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        field.tap(); field.typeText("오른손을 덜 쓴다")
        app.buttons["시작"].tap()
        XCTAssertTrue(app.navigationBars["연습 중"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["문제"].waitForExistence(timeout: 5) || app.staticTexts["큐"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["문제 · 해결됨"].exists, "아직 해결됨으로 남아 있음")
    }

    /// 센서 없이 연습 화면: "끊겼어요"가 아니라 연결 안 됨 + 이유, "스윙하세요" 대신 기다리는 것 (D16)
    func testPracticeWithoutSensor() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "hitnosensor"]
        app.launch()
        XCTAssertTrue(app.staticTexts["센서가 연결되지 않았어요"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["센서가 준비되면 시작해요"].exists)
        XCTAssertFalse(app.staticTexts["스윙하세요"].exists)
        XCTAssertFalse(app.buttons["데모 스윙"].exists)
    }

    /// 스윙 없이 연습 마치기 → 기록 없이 닫기 → 문제 화면에 빈 큐가 안 생김 (D17)
    func testFinishWithoutSwingsLeavesNoCue() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "confirmempty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["이번엔 스윙이 없어요"].waitForExistence(timeout: 8))
        app.buttons["기록 없이 닫기"].tap()
        XCTAssertTrue(app.navigationBars["문제"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["공 뒤를 끝까지 본다"].exists, "빈 큐가 남음")
    }
}

extension XCUIElement {
    func clearAndType(_ text: String) {
        coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()   // 커서를 글 끝으로
        if let v = value as? String, !v.isEmpty { typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count)) }
        typeText(text)
    }

}
