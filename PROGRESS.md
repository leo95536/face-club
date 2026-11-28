# FaceClub 진행 기록

Claude Code가 작업을 마칠 때마다 맨 위에 새 항목을 추가한다 (형식은 CLAUDE.md 3번).
PM이 이 파일을 읽어 노션에 정리한다.

## 2026-11-28 — 기록 시작 (PM 작성, 지금까지 요약)
- 한 일: FaceTest01·02(센서 테스트, 영점 보정), FaceBLE01(BLE 전송), face_monitor.html(Bluefy용 모니터·레퍼런스·연습 탭), serial_read.py
- 테스트 결과: 노트북 USB로 센서 값 정상. 아이폰 Bluefy에서 회전각 값 수신 확인. 레퍼런스·연습 모드는 시뮬레이션만 통과(실기기 5개 항목 미실시)
- 결정한 것: 12/5까지 기능 동결 제안. 데모는 가상 임팩트 판정 하나로
- 남은 문제 / 리스크: 배터리 납땜 진행 중. 클럽 부착 후 실제 스윙 판정 미검증. 연습 모드의 8등분 구간 매칭 부정확 가능성
- 레오에게 필요한 것: 배터리 납땜 후 USB 없이 켜지는지 확인
- 커밋: ee96b22 "Add Web Bluetooth monitor page for FaceClub BLE" (11/22)
