import XCTest

/// 실제 화면을 눌러 보는 테스트 (11/29: 홈 실험을 펼친 뒤 임팩트 그래프 점을 누르면 앱이 죽던 문제)
final class TapFlowTests: XCTestCase {
    func testTapImpactDotOnHomeOpensSwing3D() {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", "homeopen"]     // 데모 기록 + 첫 실험 펼침
        app.launch()
        XCTAssertTrue(app.staticTexts["그날 일지"].waitForExistence(timeout: 8), "실험이 펼쳐지지 않음")
        // 펼친 실험의 임팩트 그래프: "그날 일지" 바로 위
        let link = app.staticTexts["그날 일지"].frame
        let point = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: link.minX + 200, dy: link.minY - 80))
        point.tap()
        XCTAssertTrue(app.navigationBars["스윙 3D"].waitForExistence(timeout: 5), "3D 시트가 열리지 않음")
        XCTAssertEqual(app.state, .runningForeground, "앱이 종료됨")
        // 시트 안에서 다음 스윙으로 넘겨도 살아 있어야 함
        app.buttons["chevron.right"].firstMatch.tap()
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["닫기"].tap()
        XCTAssertTrue(app.staticTexts["그날 일지"].waitForExistence(timeout: 3))
    }
}
