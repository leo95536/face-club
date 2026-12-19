# FaceClub 아이폰 앱 (네이티브)

SwiftUI + CoreBluetooth. 웹(`../face_monitor.html`)의 연습 고리를 아이폰 앱으로 다시 만든 것.
`../app/`은 웹을 그대로 감싼 **테스트용 껍데기**이고, 실제 앱은 이 폴더다.

## 실행
1. `FaceClub.xcodeproj`를 Xcode로 연다.
2. FaceClub 타깃 → Signing & Capabilities → Team에서 내 Apple ID 팀을 고른다.
3. 위쪽 기기 목록에서 아이폰을 고르고 ▶︎.
   - 무료 계정이면 처음 한 번 아이폰 설정 → 일반 → VPN 및 기기 관리에서 개발자 앱을 신뢰한다. 7일마다 다시 설치.
4. 보드가 없으면 설정 → "시뮬레이션"을 켜고 맨 위 "가짜 스윙"으로 써 본다. 시뮬레이션 기록은 실제 기록과 다른 파일.

## 구조
- `FaceClub/Core` — BLE 약속(`Protocol`), 센서 연결(`SensorLink`), 스윙 분석(`SwingAnalyzer`, 웹 analyzeFilm과 같은 계산), 가짜 센서(`Simulator`)
- `FaceClub/Practice` — 기록(`PracticeData`, 웹 백업과 같은 JSON), 연습 규칙(`PracticeStore`, 웹 pv* 함수와 같은 규칙), 시연용 가짜 기록
- `FaceClub/UI` — 홈(=히스토리), 새 실험, 치는 중, 확인, 일지, 설정, 모니터·보정, 3D(실시간 헤드 + 잔상, SceneKit), 예전 기능(레퍼런스·8구간 연습)
- `FaceClub/UI/PolyMesh` — 헤드 판 모양을 직접 삼각형으로 (SCNShape는 정점을 밖으로 안 줘서 로프트 변형을 못 함)
- `FaceClubTests` — 분석·프로토콜·연습 규칙·시뮬레이터 실시간 길 테스트

## 프로젝트 파일
`project.yml`을 고치고 `xcodegen generate`로 다시 만든다 (`brew install xcodegen`). `.xcodeproj`를 직접 고치지 않는다.

## 테스트
```
xcodebuild test -project FaceClub.xcodeproj -scheme FaceClub -destination 'platform=iOS Simulator,name=iPhone 17e' CODE_SIGNING_ALLOWED=NO
```
화면 확인(개발용): 시뮬레이터에서 `-shot home|graph|exptree|newexp|predict|result|hidden|confirm|journal|settings|calibration|monitor|live3d|ghost|ghostback|reference|practice8` 인자로 실행.

## 데모 앱 (`FaceClubDemo`, 12/31 시연용)
같은 프로젝트의 두 번째 앱. 연결 · 스윙 두 화면만 (연습 기록 없음). 홈 화면 이름 "FaceClub 데모".
- 코드: `FaceClubDemo/` + 본 앱 `FaceClub/Core`, `UI/Iron3D.swift`, `UI/PolyMesh.swift`, `UI/Theme.swift`를 같이 씀 (본 앱 파일은 고치지 않음)
- 3D는 헤드만 (손·그립·샤프트 없음, `docs/decisions.md` D23)
- 테스트: `xcodebuild test -project FaceClub.xcodeproj -scheme FaceClubDemo -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO`
- 화면 확인: `-shot connect|connected|swing|live`. 캡처는 `../docs/demo_app/` (라이트·다크 짝: `*_light.png`, `*_dark.png`)
- 펌웨어 바이트 테스트: `FaceClubDemoTests/fixtures/fw_ble_turn{0,90}.txt` = 맥에서 돌린 FaceBLE02가 보낸 값 (`python3 ../tools/fw_host_check.py`로 다시 만듦)

## 아이콘
`docs/ios_app/icon.png` 미리보기. 원본 1024px은 `FaceClub/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png` (임시 디자인).
