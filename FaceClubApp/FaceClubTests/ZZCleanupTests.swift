import XCTest

/// 단위 테스트가 만든 기록 파일 · 3D 폴더 · 백업 정리 (테스트는 이름순으로 돌아서 맨 마지막에 실행됨)
final class ZZCleanupTests: XCTestCase {
    func testRemoveTestFiles() throws {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for n in items where n.hasPrefix("test-") || n.hasPrefix("import-tmp-") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(n))
        }
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("test-") }
        XCTAssertTrue(left.isEmpty)
    }
}
