// =============================================================
// FaceBLE02 - 축 보정 + 쿼터니언 자세 + 헤드 기준 각도 (v0.4.0)
// 보드: Seeed XIAO nRF52840 Sense
// 라이브러리: Seeed Arduino LSM6DS3, ArduinoBLE
//
// FaceBLE01(v0.2.0 기준선) 복사본에서 시작. 배터리·저전압·5분 절전·기기 이름은 그대로.
// 지시서: TASK_v0.4.0.md (수정 이력 A~O 반영)
// 수식은 tools/sim_axis_cal.py와 같다. 함수 이름 옆 [SIM: ...]이 대응 함수.
//
// 바뀐 것
//   - 자세를 쿼터니언으로 적분 (센서→기준). 정지 중에만 가속도로 기울기 보정
//   - 2동작 보정 (12/21 D35): 멈춤 → 열기·닫기. n(토우 축)은 중력 × s로 계산 (토우·로프트 단계 없앰)
//   - 헤드 기준 open / loft / lie (어드레스 고정 기준 대비)
//   - 정지 중 바이어스 따라가기: 초 단위 시간 상수 10초 (FaceBLE01은 샘플당 0.005)
//   - 축별 적분 각도(19b10001)는 디버그용으로 그대로 10Hz 전송
//
// BLE (서비스 19b10000-e8f2-537e-4f6c-d104768a1214)
//   19b10001 축별 각도 float32 x3, 10Hz        (FaceBLE01과 같음)
//   19b10002 상태 uint8 1=정지 0=이동, 변경 시  (같음)
//   19b10003 배터리 float32 V, 2초마다          (같음)
//   19b10004 헤드 쿼터니언 float32 x4 (w,x,y,z), 헤드 좌표, 어드레스 대비, 20Hz
//   19b10005 헤드 각도 float32 x3 (open, loft, lie 도), 20Hz
//   19b10006 보정 상태 22바이트, 변경 시·연결 시
//            [0] uint8 상태  [1] uint8 사유(FAIL)/경고 비트(DONE)
//            [2..5] float 품질(도)  [6..9] float s-중력 각도(도)
//            [10..21] float x3 어드레스 중력 방향(헤드 좌표)
//   19b10007 제어 uint8 쓰기: 1=보정 시작 2=취소 3=어드레스 다시 잡기
//   19b10008 임팩트 20바이트, 스윙마다 한 번 (12/22 D39: 보드가 루프 속도로 직접 잡음)
//            [0..1] uint16 번호  [2..3] uint16 임팩트 후 보낼 때까지 ms
//            [4..15] float x3 open, loft, lie (도, 그 스윙 직전 어드레스 기준)
//            [16..17] int16 샤프트 방향 차이 x100 (도, 면 통과를 못 찾아 가장 가까운 순간으로 잡았으면 음수)
//            [18..19] uint16 임팩트 순간 회전 속도 (°/s)
//
// 시리얼 명령
//   1 : 회전 속도 그래프 (gx, gy, gz, peak)
//   2 : 각도 그래프 (angleX, angleY, angleZ, open, state)  <- 기본
//   3 : 1초마다 요약 글자 출력
//   z : 축별 각도를 0으로
//   r : 최대 회전 속도/한계 도달 횟수 초기화
//   c : 영점 다시 잡기 (2초간 가만히) — 보정은 유지, 어드레스는 다음 정지 때 다시 잡음
//   b : 배터리 상태 출력
//   k : 축 보정 시작      x : 보정 취소
//   a : 어드레스 다시 잡기 (다음 정지 순간)
//   q : 보정 결과 출력 (C 행렬, 품질, 고유값 비율, 계산 시간)
//
// LED (우선순위: 저전압 깜빡 > 한계 빨강 > 보정 표시 > 평소 색)
//   보정 정지 단계: 노랑 계속
//   열기·닫기: 노랑 1번/초
//   보정 완료: 초록 3번 깜빡 (1.5초)   보정 실패: 빨강 빠르게 깜빡 (2초)
// =============================================================

#include <Arduino.h>
#include <Wire.h>
#include <LSM6DS3.h>
#include <math.h>
#include <ArduinoBLE.h>

LSM6DS3 imu(I2C_MODE, 0x6A);

// --- BLE GATT ---
BLEService faceService("19b10000-e8f2-537e-4f6c-d104768a1214");
BLECharacteristic anglesChar("19b10001-e8f2-537e-4f6c-d104768a1214",
                             BLERead | BLENotify, 12);  // 3 x float32
BLEByteCharacteristic stateChar("19b10002-e8f2-537e-4f6c-d104768a1214",
                                BLERead | BLENotify);
BLECharacteristic batteryChar("19b10003-e8f2-537e-4f6c-d104768a1214",
                              BLERead | BLENotify, 4);  // float32 볼트
BLECharacteristic headQuatChar("19b10004-e8f2-537e-4f6c-d104768a1214",
                               BLERead | BLENotify, 16);  // 4 x float32
BLECharacteristic headAngleChar("19b10005-e8f2-537e-4f6c-d104768a1214",
                                BLERead | BLENotify, 12);  // 3 x float32
BLECharacteristic calStatusChar("19b10006-e8f2-537e-4f6c-d104768a1214",
                                BLERead | BLENotify, 22);
BLEByteCharacteristic controlChar("19b10007-e8f2-537e-4f6c-d104768a1214",
                                  BLEWrite | BLEWriteWithoutResponse);
BLECharacteristic impactChar("19b10008-e8f2-537e-4f6c-d104768a1214",
                             BLERead | BLENotify, 20);

// --- 자동 절전 ---
const uint32_t SLEEP_IDLE_MS = 5UL * 60 * 1000;  // 5분
uint32_t lastMotionMs = 0;

// --- BLE 전송 주기 ---
const uint32_t BLE_SEND_MS  = 100;  // 19b10001: 10Hz (그대로)
const uint32_t HEAD_SEND_MS = 50;   // 19b10004·19b10005: 20Hz (불안정하면 100으로)
uint32_t lastBleSendMs = 0;
uint32_t lastHeadSendMs = 0;

// --- 배터리 (리포 3.7V 140mAh, BAT+/BAT- 패드) ---
// 회로 (Seeed XIAO nRF52840 Sense 회로도):
//   BAT ─ R16 1MΩ ─┬─ R17 510kΩ ─ Q1 ─ GND    (Q1은 P0.14 = ~READ_BAT, LOW일 때 켜짐)
//                  └─ P0.31/AIN7 (PIN_VBAT)
// [주의] Seeed 위키 FAQ Q3: P0.14가 HIGH면 측정 경로가 끊겨 P0.31이 3.6V 입력 한계에
//        닿아 핀이 상할 수 있다. 충전 중에도 HIGH로 두지 말 것.
//        → setup() 맨 처음에 LOW 출력으로 고정하고, 이후 절대 바꾸지 않는다.
// 충전 전류: P0.13(HICHG)은 건드리지 않는다. 입력(하이 임피던스) = 약 50mA (140mAh의 0.36C).
// 충전 표시: P0.17(~CHG) LOW = 충전 중.
const uint8_t PIN_CHG_STATUS   = 23;     // P0.17 (variant.cpp 디지털 표 23번)
const float VBAT_DIVIDER       = (1000.0f + 510.0f) / 510.0f;  // 2.961
const float ADC_FULL_SCALE_V   = 2.4f;   // AR_INTERNAL2V4 (0.6V 내부 기준 x4)
const float ADC_MAX            = 4095.0f; // 12비트
const float VBAT_WARN_V        = 3.50f;
const float VBAT_CUTOFF_V      = 3.30f;
const uint32_t VBAT_READ_MS    = 2000;
const int VBAT_CUTOFF_COUNT    = 5;      // 5회 연속(10초) 미만이면 꺼짐
const int VBAT_SAMPLES         = 16;

float vbat = 0;
int vbatRaw = 0;
int vbatLowCount = 0;
bool vbatWarn = false;
uint32_t lastVbatMs = 0;

// --- 센서 한계 ---
const float GYRO_LIMIT_DPS   = 2000.0f;
const float SAT_THRESHOLD    = 1950.0f;
const uint32_t PRINT_MS      = 20;
const uint32_t SAT_FLASH_MS  = 300;
const float ACC_LSB_G        = 0.000488f;  // ±16g 범위 (0.061mg x 8)

// --- 정지 감지 파라미터 (FaceBLE01과 같음, 바이어스만 다름) ---
const float RMS_ALPHA         = 0.02f;
const float STILL_ENTER_DPS   = 3.0f;
const float STILL_EXIT_DPS    = 8.0f;
const uint32_t STILL_ENTER_MS = 500;
const float BIAS_TAU_S        = 10.0f;  // 정지 중 바이어스 따라가기 시간 상수 (11/28 레오 결정)
const float DEADZONE_DPS      = 1.5f;
const float BIAS_GATE_DPS     = 2.0f;   // 이보다 빠르게 도는 순간은 바이어스를 따라가지 않음 (12/22, 정지 잡음 0.4~0.6)
const float ZERO_STILL_SD_DPS = 1.5f;  // 영점 잴 때 이보다 흔들리면 다시 (12/13, 정지 잡음 0.4~0.6)
const int   ZERO_MAX_TRIES    = 10;    // 최대 약 20초

// --- 자세 추적 ---
const float TILT_KP      = 0.2f;   // 정지 중 기울기 보정 세기 [1/s] (시간 상수 5초)
const float TILT_ACC_TOL = 0.05f;  // 가속도 크기 1g ± 5%일 때만
const float ACC_LP_ALPHA = 0.02f;  // 정지 중 가속도 평균(어드레스 중력 비교용)

// --- 축 보정 상수 (근거: tools/sim_axis_cal.py, PROGRESS.md) ---
// 12/21 D35: 실기기에서 한 번도 통과 못 함 → 느슨하게 (전: 멈춤 2초/10초, 속도 30, 끝 정지 1초, 30초, 누적 40°, 비율 10/25)
const uint32_t CAL_STILL_HOLD_MS    = 1500;
const uint32_t CAL_STILL_TIMEOUT_MS = 15000;
const float    CAL_QUIET_DPS        = 8.0f;   // 보정 중 "멈춤" = 각속도 8°/s 아래 (손으로 잡고 있어도 됨)
const float    CAL_MOTION_MIN_DPS   = 10.0f;
const int      CAL_FIRST_SAMPLES    = 20;     // 부호를 정하는 "첫 움직임" 샘플 수
const uint32_t CAL_END_STILL_MS     = 800;    // 충분히 움직인 뒤 멈춤 0.8초 → 끝
const uint32_t CAL_STEP_TIMEOUT_MS  = 20000;
const float    CAL_MIN_TOTAL_DEG    = 30.0f;  // 모자라면 실패하지 않고 더 기다림
const float    CAL_RATIO_FAIL       = 6.0f;
const float    CAL_RATIO_WARN       = 15.0f;
const float    CAL_SG_MIN_DEG       = 10.0f;  // s가 수직에서 10° 안이면 토우 축을 못 구함
const float    CAL_ORTHO_TOL_DEG    = 20.0f;
const float    CAL_LOFT_GOOD_DEG    = 10.0f;
const float    CAL_LOFT_WARN_DEG    = 20.0f;
const float    REATTACH_WARN_DEG    = 30.0f;
const uint32_t CAL_DONE_FLASH_MS    = 1500;

// --- 스윙·임팩트 (12/22 D39) [SIM: tools/sim_impact.py] ---
// 앱은 블루투스 약 17Hz라 임팩트 앞뒤 샘플 사이에 페이스가 10~25° 돎 → 보드 루프(약 300Hz)에서 잡는다.
// 스윙 = 초당 80° 넘게 움직이기 시작 (직전 1초 안에 초당 10° 아래였던 순간을 어드레스로)
// 임팩트 = 샤프트 방향이 어드레스에서 120° 넘게 멀어졌다가(꼭대기), 다운스윙 면 안에서 어드레스 방향을 지나는 순간
//   - 페이스 비틀림은 빼고 샤프트 방향만 봄 → 페이스가 열려 있어도 고르는 순간이 밀리지 않음
//   - "가장 가까운 순간"은 샤프트가 어드레스에서 10° 비켜 지나가면 ±20ms 흔들림 (그 사이 페이스 5° 돎)
//     → 다운스윙 회전축으로 면을 구해서 면 안의 지나는 순간으로 (못 찾으면 가장 가까운 순간)
const float    SW_START_DPS      = 80.0f;
const float    SW_ADDR_DPS       = 10.0f;
const uint32_t SW_ADDR_AGE_MS    = 1000;
const float    SW_QUIET_DPS      = 30.0f;
const uint32_t SW_QUIET_MS       = 500;
const uint32_t SW_TOP_QUIET_MS   = 2000;    // 꼭대기(120° 넘음)에서 멈춤은 2초까지 기다림 (실기록: 0.8~0.9초 멈춘 스윙 있음)
const uint32_t SW_MAX_MS         = 8000;
const float    IMP_FAR_DEG       = 120.0f;
const float    IMP_AXIS_DEG      = 90.0f;   // 다운스윙 회전축은 어드레스에서 90° 안쪽 구간으로 구함
const float    IMP_AXIS_MIN      = 0.2f;    // 회전축 누적이 이보다 작으면 (약 11°) 면을 못 믿음
const float    IMP_NEAR_DEG      = 45.0f;
const float    IMP_MIN_DPS       = 60.0f;   // 이보다 느리게 어드레스로 돌아오는 건 클럽 내려놓기
const uint32_t IMP_HOLD_MS       = 200;     // 면을 지나지 않으면 가장 가까운 순간에서 이만큼 뒤에 그걸로
const uint32_t CAL_FAIL_FLASH_MS    = 2000;

enum CalState : uint8_t { CAL_NONE = 0, CAL_STILL, CAL_OPENCLOSE, CAL_TOE, CAL_LOFT, CAL_DONE, CAL_FAIL };
enum CalFail  : uint8_t { FAIL_NONE = 0, FAIL_NOT_STILL, FAIL_MIXED, FAIL_SMALL, FAIL_TOO_FAST,
                          FAIL_SAME_MOTION, FAIL_LOFT_CHECK, FAIL_TIMEOUT, FAIL_CANCELED };
// CAL_DONE일 때 [1]번 바이트는 경고 비트
const uint8_t WARN_MIXED        = 0x01;  // 고유값 비율 25 미만
const uint8_t WARN_LOFT         = 0x02;  // 로프트 검증 10~20°
const uint8_t WARN_SIGN         = 0x04;  // 로프트 동작 부호가 l과 반대
const uint8_t WARN_REATTACH     = 0x08;  // 어드레스 중력이 보정 때와 30° 이상 다름
const uint8_t WARN_ADDR_PENDING = 0x80;  // 어드레스 아직 안 잡음 (다음 정지 때)

const char* CAL_STATE_NAME[] = {"없음", "정지", "열기·닫기", "토우", "로프트", "완료", "실패"};
const char* CAL_FAIL_NAME[]  = {"-", "정지 안 됨", "다른 방향 회전이 많이 섞임", "동작이 작음",
                                "너무 빠름(천천히)", "샤프트 축이 수직에 가까움", "로프트 검증 실패",
                                "시간 초과", "취소"};

// --- 상태 ---
enum State { ST_CAL, ST_MOVING, ST_STILL };
State state = ST_CAL;
State prevBleState = ST_CAL;

float bias[3]  = {0, 0, 0};
float angle[3] = {0, 0, 0};   // 축별 적분 (디버그, 19b10001)
float peakRate = 0;
uint32_t satSamples = 0;
char mode = '2';

float rmsAvg = 100.0f;
uint32_t stillTimer = 0;

uint32_t lastMicros = 0;
uint32_t lastPrintMs = 0;
uint32_t satFlashUntil = 0;
uint32_t gapMaxUs = 0, gapOver10 = 0, gapDropped = 0, moveSamples = 0;   // 진단: 움직이는 중 루프 빈틈
uint32_t loopCount = 0;
uint32_t lastRateMs = 0;
float loopHz = 0;

bool bleConnected = false;

// 자세
float q[4]     = {1, 0, 0, 0};   // 센서 → 기준(위 = +Z)
float qAddr[4] = {1, 0, 0, 0};
float accLp[3] = {0, 0, 1};      // 정지 중 가속도 평균 [g]
bool accLpValid = false;
uint32_t quatUsSum = 0, quatUsMax = 0, quatUsCount = 0;
float quatUsAvgShown = 0, quatUsMaxShown = 0;

// 보정
CalState calState = CAL_NONE;
uint8_t calFail = FAIL_NONE;
uint8_t calWarn = 0;
bool calStatusDirty = true;
uint32_t calStepT0 = 0;
uint32_t calStillSince = 0;
float calAccSum[3];
uint32_t calAccN = 0;
float calM[3][3];                 // Σ ω ωᵀ (rad/s)
float calFirst[3];
int calFirstN = 0;
float calTotalDeg = 0;
bool calMoved = false;
uint32_t calEndStillSince = 0;
uint32_t calEventMs = 0;

bool hasFrame = false;            // C가 유효한가
float C[3][3];                    // 행 = s, l, n (센서 → 헤드)
float gCal[3];                    // 보정 때 중력(아래) 방향, 센서 좌표
float gHead[3] = {0, 0, 0};       // 어드레스 때 중력, 헤드 좌표
float calQuality = NAN;           // 열기·닫기 축 흔들림 추정 atan(1/√비율) [도], 10° 이내 GOOD
float calSG = NAN;                // s-중력 각도
float calRatio[3] = {NAN, NAN, NAN};
float calSN = NAN, calLmeasL = NAN, calDet = NAN;
bool addrValid = false;
bool addrPending = false;

float headQ[4] = {1, 0, 0, 0};
float headOpen = NAN, headLoft = NAN, headLie = NAN;

// 스윙·임팩트
bool swOn = false;
float swAddr[4] = {1, 0, 0, 0};
uint32_t swT0 = 0, swQuietSince = 0, swAddrMs = 0;
float swFar = 0, swPeak = 0;
float swAxis[3] = {0, 0, 0};      // 다운스윙 샤프트 회전축 (헤드 좌표, Σ 앞 샤프트 × 지금 샤프트)
float qQuiet[4] = {1, 0, 0, 0};
uint32_t tQuiet = 0;
bool quietValid = false;
float prevQ[4] = {1, 0, 0, 0}, prevX[3] = {1, 0, 0}, prevS = 0;
bool prevOk = false, prevSOk = false;
bool impSent = false, minHave = false;
float minQ[4] = {1, 0, 0, 0}, minD = 0, minSpd = 0;
uint32_t minMs = 0;
float impQ[4] = {1, 0, 0, 0};
float impDist = 0, impSpeed = 0;
uint32_t impMs = 0;
bool impByMin = false;
uint16_t impSeq = 0;
float impOpen = NAN, impLoft = NAN, impLie = NAN;   // 마지막 임팩트 (시리얼 확인용)

// --- LED ---
#if defined(LEDR) && defined(LEDG) && defined(LEDB)
  #define PIN_R LEDR
  #define PIN_G LEDG
  #define PIN_B LEDB
  #define HAS_RGB 1
#elif defined(LED_RED) && defined(LED_GREEN) && defined(LED_BLUE)
  #define PIN_R LED_RED
  #define PIN_G LED_GREEN
  #define PIN_B LED_BLUE
  #define HAS_RGB 1
#else
  #define HAS_RGB 0
#endif

void setupLed() {
#if HAS_RGB
  pinMode(PIN_R, OUTPUT);
  pinMode(PIN_G, OUTPUT);
  pinMode(PIN_B, OUTPUT);
#endif
}

void setLed(bool r, bool g, bool b) {
#if HAS_RGB
  digitalWrite(PIN_R, r ? LOW : HIGH);
  digitalWrite(PIN_G, g ? LOW : HIGH);
  digitalWrite(PIN_B, b ? LOW : HIGH);
#endif
}

// ================= 벡터·쿼터니언 =================
// Arduino의 DEG_TO_RAD는 double이라 FPU(float 전용)를 못 쓴다 → float 상수 사용
const float D2R_F = 0.017453292519943295f;
const float R2D_F = 57.29577951308232f;
static inline float dot3(const float a[3], const float b[3]) { return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]; }
static inline float norm3(const float a[3]) { return sqrtf(dot3(a, a)); }
static inline void cross3(const float a[3], const float b[3], float out[3]) {
  float x = a[1]*b[2] - a[2]*b[1];
  float y = a[2]*b[0] - a[0]*b[2];
  float z = a[0]*b[1] - a[1]*b[0];
  out[0] = x; out[1] = y; out[2] = z;
}
static inline bool normalize3(float a[3]) {
  float n = norm3(a);
  if (n < 1e-12f) return false;
  a[0] /= n; a[1] /= n; a[2] /= n;
  return true;
}
static float vecAngleDeg(const float a[3], const float b[3]) {
  float c = dot3(a, b) / (norm3(a) * norm3(b));
  if (c > 1.0f) c = 1.0f;
  if (c < -1.0f) c = -1.0f;
  return acosf(c) * R2D_F;
}
static float lineAngleDeg(const float a[3], const float b[3]) {   // 방향 무시, 0~90°
  float c = fabsf(dot3(a, b)) / (norm3(a) * norm3(b));
  if (c > 1.0f) c = 1.0f;
  return acosf(c) * R2D_F;
}

static void quatMul(const float a[4], const float b[4], float out[4]) {
  float w = a[0]*b[0] - a[1]*b[1] - a[2]*b[2] - a[3]*b[3];
  float x = a[0]*b[1] + a[1]*b[0] + a[2]*b[3] - a[3]*b[2];
  float y = a[0]*b[2] - a[1]*b[3] + a[2]*b[0] + a[3]*b[1];
  float z = a[0]*b[3] + a[1]*b[2] - a[2]*b[1] + a[3]*b[0];
  out[0] = w; out[1] = x; out[2] = y; out[3] = z;
}
static void quatNormalize(float a[4]) {
  float n = sqrtf(a[0]*a[0] + a[1]*a[1] + a[2]*a[2] + a[3]*a[3]);
  if (n < 1e-12f) { a[0] = 1; a[1] = a[2] = a[3] = 0; return; }
  for (int i = 0; i < 4; i++) a[i] /= n;
}
// R(q)ᵀ·v : 기준 좌표 벡터를 센서 좌표로
static void quatRotateInv(const float qq[4], const float v[3], float out[3]) {
  float qc[4] = {qq[0], -qq[1], -qq[2], -qq[3]};
  float p[4] = {0, v[0], v[1], v[2]}, t[4], r[4];
  quatMul(qc, p, t);
  quatMul(t, qq, r);
  out[0] = r[1]; out[1] = r[2]; out[2] = r[3];
}

// a를 b로 돌리는 최소 회전 [SIM: qfrom_two_vectors]
static void quatFromTwoVectors(const float a0[3], const float b0[3], float out[4]) {
  float a[3] = {a0[0], a0[1], a0[2]}, b[3] = {b0[0], b0[1], b0[2]};
  if (!normalize3(a) || !normalize3(b)) { out[0] = 1; out[1] = out[2] = out[3] = 0; return; }
  float d = dot3(a, b);
  if (d < -0.999999f) {
    float ax[3], x[3] = {1, 0, 0}, y[3] = {0, 1, 0};
    cross3(x, a, ax);
    if (norm3(ax) < 1e-6f) cross3(y, a, ax);
    normalize3(ax);
    out[0] = 0; out[1] = ax[0]; out[2] = ax[1]; out[3] = ax[2];
    return;
  }
  float c[3];
  cross3(a, b, c);
  out[0] = 1.0f + d; out[1] = c[0]; out[2] = c[1]; out[3] = c[2];
  quatNormalize(out);
}

// 회전 벡터 방식 적분: q = q ⊗ [cos(|ω|dt/2), ω̂ sin(|ω|dt/2)]  [SIM: quat_integrate]
static void quatIntegrate(float qq[4], const float wRad[3], float dt) {
  float wn = norm3(wRad);
  float th = wn * dt;
  float dq[4];
  if (th < 1e-6f) {           // 1차 근사 (0으로 나누기 방지)
    dq[0] = 1.0f;
    dq[1] = 0.5f * dt * wRad[0];
    dq[2] = 0.5f * dt * wRad[1];
    dq[3] = 0.5f * dt * wRad[2];
  } else {
    float s = sinf(th * 0.5f) / wn;
    dq[0] = cosf(th * 0.5f);
    dq[1] = wRad[0] * s;
    dq[2] = wRad[1] * s;
    dq[3] = wRad[2] * s;
  }
  float r[4];
  quatMul(qq, dq, r);
  quatNormalize(r);
  for (int i = 0; i < 4; i++) qq[i] = r[i];
}

// 정지 중 가속도로 기울기 보정 (Mahony 비례항)  [SIM: tilt_correct]
// acc: 센서 좌표 [g], 정지 중이면 위쪽 +1g
static void tiltCorrect(float qq[4], const float acc[3], float dt) {
  float an = norm3(acc);
  if (fabsf(an - 1.0f) > TILT_ACC_TOL) return;
  float a[3] = {acc[0] / an, acc[1] / an, acc[2] / an};
  const float upRef[3] = {0, 0, 1};
  float upEst[3], e[3];
  quatRotateInv(qq, upRef, upEst);
  cross3(a, upEst, e);
  float w[3] = {TILT_KP * e[0], TILT_KP * e[1], TILT_KP * e[2]};
  quatIntegrate(qq, w, dt);
}

// ================= 고유벡터 (거듭제곱법) [SIM: power_iter_top] =================
static float powerIterTop(const float M[3][3], float v[3]) {
  int col = 0;
  if (M[1][1] > M[col][col]) col = 1;
  if (M[2][2] > M[col][col]) col = 2;
  v[0] = M[0][col] + 1e-9f; v[1] = M[1][col] + 1e-9f; v[2] = M[2][col] + 1e-9f;
  if (!normalize3(v)) { v[0] = 1; v[1] = v[2] = 0; return 0; }
  for (int it = 0; it < 60; it++) {
    float w[3];
    for (int i = 0; i < 3; i++) w[i] = M[i][0]*v[0] + M[i][1]*v[1] + M[i][2]*v[2];
    if (!normalize3(w)) return 0;
    v[0] = w[0]; v[1] = w[1]; v[2] = w[2];
  }
  float Mv[3];
  for (int i = 0; i < 3; i++) Mv[i] = M[i][0]*v[0] + M[i][1]*v[1] + M[i][2]*v[2];
  return dot3(v, Mv);
}

// 가장 큰 고유벡터와 첫째/둘째 고유값 비율  [SIM: top_two_eigs]
static float topAxisAndRatio(const float M[3][3], float v1[3]) {
  float l1 = powerIterTop(M, v1);
  float M2[3][3];
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) M2[i][j] = M[i][j] - l1 * v1[i] * v1[j];
  float v2[3];
  float l2 = powerIterTop(M2, v2);
  if (l2 < 1e-12f) return 1e9f;
  return l1 / l2;
}

// ================= 헤드 각도 [SIM: head_quat, swing_twist_angles] =================
// 어드레스 qa 대비 지금 qn의 헤드 회전 H와 open / loft / lie
static void headRelative(const float qa0[4], const float qn[4], float H[4], float& op, float& lo, float& li) {
  // q_rel = q_addr⁻¹ ⊗ q_now,  H = C·R_rel·Cᵀ → (w_rel, C·v_rel)
  float qa[4] = {qa0[0], -qa0[1], -qa0[2], -qa0[3]};
  float qr[4];
  quatMul(qa, qn, qr);
  if (qr[0] < 0) for (int i = 0; i < 4; i++) qr[i] = -qr[i];
  float v[3] = {qr[1], qr[2], qr[3]};
  H[0] = qr[0];
  for (int i = 0; i < 3; i++) H[i + 1] = dot3(C[i], v);

  float w = H[0], x = H[1], y = H[2], z = H[3];
  float k = sqrtf(w*w + x*x);
  if (k < 1e-6f) {             // s축이 180° 뒤집힘: 트위스트 정의 불가
    op = 180.0f; lo = li = NAN;
    return;
  }
  op = 2.0f * atan2f(x, w) * R2D_F;
  float c = w / k, s0 = x / k;
  float sy = c * y - s0 * z;   // swing = H ⊗ twist⁻¹ = (k, 0, sy, sz)
  float sz = c * z + s0 * y;
  float vn = sqrtf(sy*sy + sz*sz);
  if (vn < 1e-9f) { lo = li = 0; return; }
  float ang = 2.0f * atan2f(vn, k) * R2D_F;
  lo = ang * sy / vn;
  li = ang * sz / vn;
}

void computeHeadAngles() {
  if (!hasFrame || !addrValid) {
    headOpen = headLoft = headLie = NAN;
    return;
  }
  headRelative(qAddr, q, headQ, headOpen, headLoft, headLie);
}

// ================= 스윙·임팩트 [SIM: tools/sim_impact.py] =================
// 어드레스 qa 대비 지금 qn의 헤드 회전 H (각도 계산 없이)
static void headRelQ(const float qa0[4], const float qn[4], float H[4]) {
  float qa[4] = {qa0[0], -qa0[1], -qa0[2], -qa0[3]};
  float qr[4];
  quatMul(qa, qn, qr);
  float v[3] = {qr[1], qr[2], qr[3]};
  H[0] = qr[0];
  for (int i = 0; i < 3; i++) H[i + 1] = dot3(C[i], v);
}
// H로 돌린 샤프트(헤드 x축) 방향 = R(H)의 첫 열
static void shaftDir(const float H[4], float x[3]) {
  float w = H[0], a = H[1], b = H[2], c = H[3];
  x[0] = 1.0f - 2.0f * (b * b + c * c);
  x[1] = 2.0f * (a * b + w * c);
  x[2] = 2.0f * (a * c - w * b);
}
static float acosDeg(float c) {
  if (c > 1.0f) c = 1.0f;
  if (c < -1.0f) c = -1.0f;
  return acosf(c) * R2D_F;
}

void sendImpact(uint32_t nowMs) {
  float H[4], x[3];
  headRelative(swAddr, impQ, H, impOpen, impLoft, impLie);
  shaftDir(H, x);
  impDist = acosDeg(x[0]);
  impSent = true;
  impSeq++;
  uint8_t buf[20];
  uint16_t seq = impSeq;
  uint32_t ago = nowMs - impMs;
  uint16_t ago16 = ago > 65535 ? 65535 : (uint16_t)ago;
  int16_t d100 = (int16_t)lroundf(impDist * 100.0f);
  if (impByMin) d100 = -d100;
  uint16_t spd = (uint16_t)fminf(impSpeed, 65535.0f);
  memcpy(buf + 0, &seq, 2);
  memcpy(buf + 2, &ago16, 2);
  memcpy(buf + 4, &impOpen, 4);
  memcpy(buf + 8, &impLoft, 4);
  memcpy(buf + 12, &impLie, 4);
  memcpy(buf + 16, &d100, 2);
  memcpy(buf + 18, &spd, 2);
  if (bleConnected) impactChar.writeValue(buf, 20);
  Serial.print("# 임팩트 "); Serial.print(impSeq);
  Serial.print(impByMin ? " (가장 가까운 순간)" : " (면 통과)");
  Serial.print(" | open "); Serial.print(impOpen, 1);
  Serial.print(" loft "); Serial.print(impLoft, 1);
  Serial.print(" lie "); Serial.print(impLie, 1);
  Serial.print(" | 샤프트 "); Serial.print(impDist, 1);
  Serial.print("° | 속도 "); Serial.print(impSpeed, 0);
  Serial.print("°/s | 꼭대기 "); Serial.print(swFar, 0);
  Serial.print("° | 시작 후 "); Serial.print(impMs - swT0);
  Serial.print("ms (시작 "); Serial.print(swT0);
  Serial.print(", 어드레스 "); Serial.print(swT0 - swAddrMs);
  Serial.println("ms 전)");
}

// g: 바이어스 뺀 각속도 [°/s]. 자세(q) 적분 뒤에 부름
void swingProcess(const float g[3], uint32_t nowMs) {
  if (!hasFrame || state == ST_CAL || calState == CAL_STILL || calState == CAL_OPENCLOSE) {
    swOn = false;
    quietValid = false;
    return;
  }
  float spd = norm3(g);
  if (!swOn) {
    if (spd < SW_ADDR_DPS) {
      for (int i = 0; i < 4; i++) qQuiet[i] = q[i];
      tQuiet = nowMs;
      quietValid = true;
      return;
    }
    if (spd < SW_START_DPS || !quietValid || nowMs - tQuiet > SW_ADDR_AGE_MS) return;
    swOn = true;
    for (int i = 0; i < 4; i++) swAddr[i] = qQuiet[i];
    swAddrMs = tQuiet;
    swT0 = nowMs;
    swQuietSince = 0;
    swFar = swPeak = 0;
    swAxis[0] = swAxis[1] = swAxis[2] = 0;
    impSent = minHave = false;
    prevOk = prevSOk = false;
  }
  if (spd > swPeak) swPeak = spd;
  float H[4], x[3];
  headRelQ(swAddr, q, H);
  shaftDir(H, x);
  float d = acosDeg(x[0]);
  if (d > swFar) swFar = d;
  bool down = swFar >= IMP_FAR_DEG && !impSent;
  if (down && prevOk && d <= IMP_AXIS_DEG) {
    float c[3];
    cross3(prevX, x, c);
    for (int i = 0; i < 3; i++) swAxis[i] += c[i];
  }
  // 페이스가 어드레스에서 90° 넘게 돌아간 채 샤프트만 돌아온 건 임팩트가 아님 (클럽을 뒤집어 돌린 동작, 12/21 기록 49초)
  bool faceOk = fabsf(H[1]) < fabsf(H[0]);   // |트위스트| < 90°
  bool sOk = false;
  float sNow = 0;
  if (down && d <= IMP_NEAR_DEG && spd >= IMP_MIN_DPS && norm3(swAxis) >= IMP_AXIS_MIN) {
    // 면 = 회전축 n에 수직. 어드레스 샤프트(1,0,0)를 면에 내린 점 c, 지나가는 방향 m = n × c
    float n[3] = {swAxis[0], swAxis[1], swAxis[2]};
    normalize3(n);
    float cc[3] = {1.0f - n[0] * n[0], -n[0] * n[1], -n[0] * n[2]};
    if (normalize3(cc)) {
      float m[3];
      cross3(n, cc, m);
      sNow = dot3(x, m);
      sOk = true;
      if (faceOk && prevSOk && prevS < 0 && sNow >= 0) {     // 지남 → 앞 샘플과 사이를 비례로 섞음
        float u = -prevS / (sNow - prevS);
        float dd = prevQ[0]*q[0] + prevQ[1]*q[1] + prevQ[2]*q[2] + prevQ[3]*q[3];
        float sg = dd < 0 ? -1.0f : 1.0f;
        for (int i = 0; i < 4; i++) impQ[i] = (1 - u) * sg * prevQ[i] + u * q[i];
        quatNormalize(impQ);
        impSpeed = spd;
        impMs = nowMs;
        impByMin = false;
        sendImpact(nowMs);
      }
    }
  }
  if (down && !impSent && faceOk && d <= IMP_NEAR_DEG && spd >= IMP_MIN_DPS && (!minHave || d < minD)) {
    minHave = true;
    minD = d;
    minSpd = spd;
    minMs = nowMs;
    for (int i = 0; i < 4; i++) minQ[i] = q[i];
  }
  if (minHave && !impSent && nowMs - minMs >= IMP_HOLD_MS) {
    for (int i = 0; i < 4; i++) impQ[i] = minQ[i];
    impSpeed = minSpd;
    impMs = minMs;
    impByMin = true;
    sendImpact(nowMs);
  }
  for (int i = 0; i < 4; i++) prevQ[i] = q[i];
  for (int i = 0; i < 3; i++) prevX[i] = x[i];
  prevOk = true;
  prevS = sNow;
  prevSOk = sOk;

  if (spd < SW_QUIET_DPS) {
    if (swQuietSince == 0) swQuietSince = nowMs ? nowMs : 1;
  } else {
    swQuietSince = 0;
  }
  // 꼭대기까지 갔는데 임팩트 전이면 멈춤을 더 기다림 (꼭대기에서 잠깐 멈추는 스윙)
  uint32_t quietNeed = (swFar >= IMP_FAR_DEG && !impSent && !minHave) ? SW_TOP_QUIET_MS : SW_QUIET_MS;
  if ((swQuietSince && nowMs - swQuietSince >= quietNeed) || nowMs - swT0 >= SW_MAX_MS) {
    if (minHave && !impSent) {
      for (int i = 0; i < 4; i++) impQ[i] = minQ[i];
      impSpeed = minSpd;
      impMs = minMs;
      impByMin = true;
      sendImpact(nowMs);
    }
    swOn = false;
    quietValid = false;
  }
}

// ================= 축 보정 상태 머신 =================
void calSetStatusDirty() { calStatusDirty = true; }

void calFailWith(uint8_t code) {
  calState = CAL_FAIL;
  calFail = code;
  calEventMs = millis();
  hasFrame = false;
  addrValid = false;
  addrPending = false;
  Serial.print("# 보정 실패: ");
  Serial.println(CAL_FAIL_NAME[code]);
  calSetStatusDirty();
}

void calMotionReset(uint32_t nowMs) {
  for (int i = 0; i < 3; i++) {
    calFirst[i] = 0;
    for (int j = 0; j < 3; j++) calM[i][j] = 0;
  }
  calFirstN = 0;
  calTotalDeg = 0;
  calMoved = false;
  calStepT0 = nowMs;
  calEndStillSince = 0;
}

// [SIM: Firmware.cal_start]
void calStart() {
  calState = CAL_STILL;
  calFail = FAIL_NONE;
  calWarn = 0;
  hasFrame = false;
  addrValid = false;
  addrPending = false;
  calQuality = calSG = calSN = calLmeasL = calDet = NAN;
  for (int i = 0; i < 3; i++) calRatio[i] = NAN;
  calStepT0 = millis();
  calStillSince = 0;
  calAccN = 0;
  Serial.println("# 보정 시작: 1) 어드레스 자세로 멈추세요 (1.5초)");
  calSetStatusDirty();
}

void calCancel() {
  if (calState >= CAL_STILL && calState <= CAL_LOFT) {
    calFailWith(FAIL_CANCELED);
  }
}

// 단계 끝: 축, 품질 판정  [SIM: Firmware._end_motion_step]
// 12/21 D35: 열기·닫기 한 단계로 끝. 어드레스에서 타깃선은 수평이고 샤프트와 수직이므로
//   토우 축 n = ±(중력 × s) / |…|. 부호: 오른손은 s가 아래쪽(s·중력 > 0) → +, 왼손은 −.
//   페이스 각(s 둘레 트위스트)은 n과 상관없고, n은 로프트·라이 나눔과 3D 방향에만 쓴다.
void calEndMotionStep(uint32_t nowMs) {
  float v[3];
  float ratio = topAxisAndRatio(calM, v);
  if (dot3(v, calFirst) < 0) { v[0] = -v[0]; v[1] = -v[1]; v[2] = -v[2]; }
  calRatio[0] = ratio;
  Serial.print("# 단계 끝 (열기·닫기): 축 "); Serial.print(v[0], 3); Serial.print(", "); Serial.print(v[1], 3); Serial.print(", "); Serial.print(v[2], 3);
  Serial.print(" | 비율 "); Serial.print(ratio, 1);
  Serial.print(" | 누적 "); Serial.print(calTotalDeg, 0); Serial.println("°");
  if (ratio < CAL_RATIO_FAIL) { calFailWith(FAIL_MIXED); return; }
  if (ratio < CAL_RATIO_WARN) calWarn |= WARN_MIXED;

  for (int i = 0; i < 3; i++) C[0][i] = v[i];          // s
  calSG = vecAngleDeg(C[0], gCal);
  if (lineAngleDeg(C[0], gCal) < CAL_SG_MIN_DEG) { calFailWith(FAIL_SAME_MOTION); return; }
  float n[3];
  cross3(gCal, C[0], n);                               // 오른손: 토우 올림 축
  if (dot3(C[0], gCal) < 0) { n[0] = -n[0]; n[1] = -n[1]; n[2] = -n[2]; }   // 왼손
  normalize3(n);
  for (int i = 0; i < 3; i++) C[2][i] = n[i];          // n
  cross3(C[2], C[0], C[1]);                            // l = n × s  [수정 A]
  float sl[3];
  cross3(C[0], C[1], sl);
  calDet = dot3(sl, C[2]);
  calSN = vecAngleDeg(C[0], C[2]);
  calQuality = atanf(1.0f / sqrtf(ratio)) * R2D_F;
  hasFrame = true;
  calState = CAL_DONE;
  calEventMs = nowMs;
  for (int i = 0; i < 3; i++) gHead[i] = dot3(C[i], gCal);   // 첫 어드레스 중력 = 보정 때 중력
  addrValid = false;
  addrPending = true;                                  // 다음 정지 순간 q_addr
  Serial.print("# 보정 완료: 축 흔들림 "); Serial.print(calQuality, 1);
  Serial.print("° | s-중력 "); Serial.print(calSG, 1);
  Serial.print("° | 경고 0x"); Serial.println(calWarn, HEX);
  calSetStatusDirty();
}

// 샘플마다 [SIM: Firmware.cal_sample]
// g: 바이어스·데드존 보정된 각속도 [dps], raw: 원래 값 [dps], acc: [g], accOk: 이번 샘플에 가속도를 읽었는가
void calProcessSample(const float g[3], const float raw[3], const float acc[3], bool accOk, float dt, uint32_t nowMs) {
  bool quiet = norm3(g) < CAL_QUIET_DPS;
  if (calState == CAL_STILL) {
    if (quiet && accOk) {
      if (calStillSince == 0) {
        calStillSince = nowMs;
        calAccSum[0] = calAccSum[1] = calAccSum[2] = 0;
        calAccN = 0;
      }
      for (int i = 0; i < 3; i++) calAccSum[i] += acc[i];
      calAccN++;
      if (nowMs - calStillSince >= CAL_STILL_HOLD_MS && calAccN > 0) {
        for (int i = 0; i < 3; i++) gCal[i] = -calAccSum[i];   // [수정 C] 중력 = −가속도
        normalize3(gCal);
        calState = CAL_OPENCLOSE;
        calMotionReset(nowMs);
        Serial.println("# 2) 페이스를 먼저 열고, 닫으세요. 2~3번, 끝나면 멈춤");
        calSetStatusDirty();
      }
    } else if (!quiet) {
      calStillSince = 0;
    }
    if (calState == CAL_STILL && nowMs - calStepT0 > CAL_STILL_TIMEOUT_MS) calFailWith(FAIL_NOT_STILL);
    return;
  }
  if (calState != CAL_OPENCLOSE) return;

  if (fabsf(raw[0]) >= SAT_THRESHOLD || fabsf(raw[1]) >= SAT_THRESHOLD || fabsf(raw[2]) >= SAT_THRESHOLD) {
    calFailWith(FAIL_TOO_FAST);
    return;
  }
  float wn = norm3(g);
  if (wn > CAL_MOTION_MIN_DPS && dt > 0.0f) {
    float w[3] = {g[0] * D2R_F, g[1] * D2R_F, g[2] * D2R_F};
    for (int i = 0; i < 3; i++)
      for (int j = 0; j < 3; j++) calM[i][j] += w[i] * w[j];
    calMoved = true;
    if (calFirstN < CAL_FIRST_SAMPLES) {
      for (int i = 0; i < 3; i++) calFirst[i] += w[i];
      calFirstN++;
      calTotalDeg += wn * dt;
    } else {
      float f[3] = {calFirst[0], calFirst[1], calFirst[2]};
      normalize3(f);
      calTotalDeg += fabsf(dot3(g, f)) * dt;   // [수정 N] Σ|ω·ŝ|dt, ŝ ≈ 첫 움직임 방향
    }
  }
  // 끝 판정: 충분히(누적 30°) 움직인 뒤 멈춤 0.8초. 덜 움직였으면 실패 없이 더 기다림 (12/21 D35)
  if (calMoved && quiet && calTotalDeg >= CAL_MIN_TOTAL_DEG) {
    if (calEndStillSince == 0) calEndStillSince = nowMs;
    if (nowMs - calEndStillSince >= CAL_END_STILL_MS) {
      calEndMotionStep(nowMs);
      return;
    }
  } else {
    calEndStillSince = 0;
  }
  if (nowMs - calStepT0 > CAL_STEP_TIMEOUT_MS) calFailWith(calMoved ? FAIL_SMALL : FAIL_TIMEOUT);
}

// [SIM: Firmware.capture_address]
void captureAddress() {
  for (int i = 0; i < 4; i++) qAddr[i] = q[i];
  addrValid = true;
  addrPending = false;
  if (accLpValid) {
    float gNow[3] = {-accLp[0], -accLp[1], -accLp[2]};
    if (normalize3(gNow)) {
      float diff = vecAngleDeg(gNow, gCal);
      if (diff > REATTACH_WARN_DEG) calWarn |= WARN_REATTACH;
      else calWarn &= ~WARN_REATTACH;
      for (int i = 0; i < 3; i++) gHead[i] = dot3(C[i], gNow);
      Serial.print("# 어드레스 잡음 (보정 때 중력과 ");
      Serial.print(diff, 1);
      Serial.println("° 차이)");
    }
  } else {
    Serial.println("# 어드레스 잡음");
  }
  calSetStatusDirty();
}

void requestAddress() {
  if (!hasFrame) {
    Serial.println("# 보정이 안 돼 있어서 어드레스를 잡을 수 없음 (k로 보정)");
    return;
  }
  addrPending = true;
  Serial.println("# 다음 정지 순간 어드레스를 잡음");
  calSetStatusDirty();
}

void printCalResult() {
  Serial.print("# 보정 상태: "); Serial.print(CAL_STATE_NAME[calState]);
  if (calState == CAL_FAIL) { Serial.print(" ("); Serial.print(CAL_FAIL_NAME[calFail]); Serial.print(")"); }
  Serial.print(" | 경고 0x"); Serial.println(calWarn, HEX);
  if (hasFrame) {
    const char* rowName[3] = {"s", "l", "n"};
    for (int r = 0; r < 3; r++) {
      Serial.print("#   "); Serial.print(rowName[r]); Serial.print(" = ");
      Serial.print(C[r][0], 4); Serial.print(", "); Serial.print(C[r][1], 4); Serial.print(", "); Serial.println(C[r][2], 4);
    }
    Serial.print("#   det "); Serial.print(calDet, 4);
    Serial.print(" | s-n "); Serial.print(calSN, 1);
    Serial.print("° | 품질 "); Serial.print(calQuality, 1);
    Serial.print("° | l_meas-l "); Serial.print(calLmeasL, 1);
    Serial.print("° | s-중력 "); Serial.print(calSG, 1); Serial.println("°");
  }
  Serial.print("#   고유값 비율 (열기·닫기): ");
  Serial.println(calRatio[0], 1);
  Serial.print("#   어드레스 "); Serial.print(addrValid ? "있음" : "없음");
  Serial.print(addrPending ? " (다음 정지 때 잡음)" : "");
  Serial.print(" | 쿼터니언 계산 평균 "); Serial.print(quatUsAvgShown, 1);
  Serial.print("us, 최대 "); Serial.print(quatUsMaxShown, 0); Serial.println("us");
}

void sendCalStatus() {
  uint8_t buf[22];
  buf[0] = (uint8_t)calState;
  buf[1] = (calState == CAL_FAIL) ? calFail : (uint8_t)(calWarn | (addrPending ? WARN_ADDR_PENDING : 0));
  memcpy(buf + 2, &calQuality, 4);
  memcpy(buf + 6, &calSG, 4);
  memcpy(buf + 10, &gHead[0], 4);
  memcpy(buf + 14, &gHead[1], 4);
  memcpy(buf + 18, &gHead[2], 4);
  calStatusChar.writeValue(buf, 22);
}

// --- 배터리 ---
// setup() 맨 처음에 호출: P0.14를 LOW로 고정 (위 [주의] 참고)
void setupBattery() {
  pinMode(PIN_VBAT_ENABLE, OUTPUT);
  digitalWrite(PIN_VBAT_ENABLE, LOW);
  pinMode(PIN_CHG_STATUS, INPUT);
  analogReference(AR_INTERNAL2V4);
  analogReadResolution(12);
}

bool usbPowered() {
  return (NRF_POWER->USBREGSTATUS & POWER_USBREGSTATUS_VBUSDETECT_Msk) != 0;
}

bool isCharging() {
  return digitalRead(PIN_CHG_STATUS) == LOW;
}

float readBatteryV() {
  long sum = 0;
  for (int i = 0; i < VBAT_SAMPLES; i++) sum += analogRead(PIN_VBAT);
  vbatRaw = sum / VBAT_SAMPLES;
  return vbatRaw / ADC_MAX * ADC_FULL_SCALE_V * VBAT_DIVIDER;
}

void printBattery() {
  Serial.print("# 배터리: ");
  Serial.print(vbat, 2);
  Serial.print("V (ADC ");
  Serial.print(vbatRaw);
  Serial.print(") | USB: ");
  Serial.print(usbPowered() ? "있음" : "없음");
  Serial.print(" | 충전: ");
  Serial.print(isCharging() ? "충전 중" : "아님/완료");
  Serial.print(" | 저전압 카운트: ");
  Serial.println(vbatLowCount);
}

// 절전(System OFF): 주변 장치를 끄고 깊은 잠. 리셋 버튼으로 깨면 처음부터 다시 시작한다 (보정도 지워짐).
// 알림: 저전압 = 빨간 불 3번, 무동작 = 파란 불 5번
void enterSleep(const char* reason, bool lowBattery) {
  Serial.print("# 절전 진입: ");
  Serial.println(reason);
  Serial.println("# 다시 켜기: 리셋 버튼 (보정 다시 필요)");
  delay(100);

  BLE.stopAdvertise();
  BLE.disconnect();
  delay(100);
  BLE.end();

  int n = lowBattery ? 3 : 5;
  for (int i = 0; i < n; i++) {
    setLed(lowBattery, false, !lowBattery); delay(200);
    setLed(false, false, false);            delay(200);
  }
  setLed(false, false, false);

  digitalWrite(PIN_LSM6DS3TR_C_POWER, LOW);  // IMU 전원 끔
  // P0.14는 LOW 그대로 둔다 (System OFF에서도 GPIO 설정은 유지됨)

  NRF_POWER->SYSTEMOFF = 1;
  while (true) {}
}

void updateBattery(uint32_t nowMs) {
  if (lastVbatMs != 0 && nowMs - lastVbatMs < VBAT_READ_MS) return;
  lastVbatMs = nowMs;
  vbat = readBatteryV();
  batteryChar.writeValue((uint8_t*)&vbat, 4);

  if (usbPowered()) {
    vbatLowCount = 0;
    vbatWarn = false;
    return;
  }
  vbatWarn = vbat < VBAT_WARN_V;
  if (vbat < VBAT_CUTOFF_V) vbatLowCount++;
  else vbatLowCount = 0;
  if (vbatLowCount >= VBAT_CUTOFF_COUNT) {
    Serial.print("# 배터리 ");
    Serial.print(vbat, 2);
    Serial.println("V");
    enterSleep("배터리 부족", true);
  }
}

// --- 6바이트 버스트 읽기 ---
void readGyroBurst(float raw[3]) {
  uint8_t buf[6];
  status_t ret = imu.readRegisterRegion(buf, 0x22, 6);
  if (ret != IMU_SUCCESS) {
    raw[0] = imu.readFloatGyroX();
    raw[1] = imu.readFloatGyroY();
    raw[2] = imu.readFloatGyroZ();
    return;
  }
  for (int i = 0; i < 3; i++) {
    int16_t v = (int16_t)(buf[i * 2] | ((int16_t)buf[i * 2 + 1] << 8));
    raw[i] = v * 0.07f;
  }
}

// 가속도 버스트 읽기 (OUTX_L_XL 0x28), 단위 g
bool readAccelBurst(float acc[3]) {
  uint8_t buf[6];
  if (imu.readRegisterRegion(buf, 0x28, 6) != IMU_SUCCESS) return false;
  for (int i = 0; i < 3; i++) {
    int16_t v = (int16_t)(buf[i * 2] | ((int16_t)buf[i * 2 + 1] << 8));
    acc[i] = v * ACC_LSB_G;
  }
  return true;
}

// --- 자이로 영점 잡기 + 자세 초기화 ---
void calibrateGyro() {
  Serial.println("# 영점 잡는 중: 2초 동안 보드를 책상 위에 가만히 두세요 (파란 불)");
  setLed(false, false, true);
  delay(500);

  // 12/13: 손으로 배터리를 꽂으면 켜지는 순간 보드가 흔들려 영점이 틀어지고
  // (정지 때 초당 약 3° 흐름), 틀어진 값 때문에 정지 판정에도 못 들어가 스스로 못 고친다.
  // → 영점 구간 동안 흔들림(표준편차)을 재서 흔들렸으면 다시 잰다.
  const int N = 800;
  double s[3], ss[3], sa[3];
  int na = 0;
  float raw[3], acc[3];
  float sdMax = 0;
  for (int attempt = 1; attempt <= ZERO_MAX_TRIES; attempt++) {
    for (int i = 0; i < 3; i++) { s[i] = 0; ss[i] = 0; sa[i] = 0; }
    na = 0;
    for (int n = 0; n < N; n++) {
      readGyroBurst(raw);
      for (int i = 0; i < 3; i++) { s[i] += raw[i]; ss[i] += (double)raw[i] * raw[i]; }
      if ((n & 7) == 0 && readAccelBurst(acc)) {
        for (int i = 0; i < 3; i++) sa[i] += acc[i];
        na++;
      }
      delay(2);
    }
    sdMax = 0;
    for (int i = 0; i < 3; i++) {
      double m = s[i] / N;
      double v = ss[i] / N - m * m;
      float sd = (v > 0) ? (float)sqrt(v) : 0.0f;
      if (sd > sdMax) sdMax = sd;
    }
    Serial.print("# 영점 시도 "); Serial.print(attempt);
    Serial.print(": 흔들림 "); Serial.print(sdMax, 2); Serial.println(" (초당 각도)");
    if (sdMax <= ZERO_STILL_SD_DPS) break;
    if (attempt < ZERO_MAX_TRIES) {
      Serial.println("# 흔들려서 다시 잽니다. 가만히 두세요.");
      setLed(false, false, false); delay(150); setLed(false, false, true); delay(150);
    } else {
      Serial.println("# 계속 흔들려서 마지막 값으로 씁니다. 가만히 두고 c 로 다시 잡으세요.");
    }
  }
  for (int i = 0; i < 3; i++) {
    bias[i] = s[i] / N;
    angle[i] = 0;
  }
  // 자세 초기화: 가속도(위) → 기준 +Z
  if (na > 0) {
    float a[3] = {(float)(sa[0] / na), (float)(sa[1] / na), (float)(sa[2] / na)};
    const float up[3] = {0, 0, 1};
    quatFromTwoVectors(a, up, q);
    for (int i = 0; i < 3; i++) accLp[i] = a[i];
    accLpValid = true;
  } else {
    q[0] = 1; q[1] = q[2] = q[3] = 0;
  }
  // 자세가 새로 시작됐으므로 어드레스는 다음 정지 때 다시 잡는다 (보정 C는 유지)
  if (hasFrame) {
    addrValid = false;
    addrPending = true;
    calSetStatusDirty();
  }

  Serial.print("# 영점 완료. 가만히 있을 때 값(dps): ");
  Serial.print(bias[0], 2); Serial.print(", ");
  Serial.print(bias[1], 2); Serial.print(", ");
  Serial.println(bias[2], 2);

  state = ST_MOVING;
  rmsAvg = 100.0f;
  stillTimer = 0;
  setLed(false, true, false);
  lastMicros = micros();
}

void printHelp() {
  Serial.println("# 명령: 1=회전속도 그래프  2=각도 그래프  3=요약 글자");
  Serial.println("#       z=각도 0으로  r=최대값 초기화  c=영점 다시  b=배터리");
  Serial.println("#       k=축 보정 시작  x=보정 취소  a=어드레스 다시  q=보정 결과");
}

void handleCommands() {
  while (Serial.available()) {
    char ch = Serial.read();
    switch (ch) {
      case '1': case '2': case '3':
        mode = ch;
        break;
      case 'z': case 'Z':
        for (int i = 0; i < 3; i++) angle[i] = 0;
        break;
      case 'r': case 'R':
        peakRate = 0;
        satSamples = 0;
        gapMaxUs = gapOver10 = gapDropped = moveSamples = 0;
        break;
      case 'c': case 'C':
        calibrateGyro();
        break;
      case 'b': case 'B':
        vbat = readBatteryV();
        printBattery();
        break;
      case 'k': case 'K':
        calStart();
        break;
      case 'x': case 'X':
        calCancel();
        break;
      case 'a': case 'A':
        requestAddress();
        break;
      case 'q': case 'Q':
        printCalResult();
        break;
      default:
        break;
    }
  }
}

void handleControlWrite() {
  if (!controlChar.written()) return;
  uint8_t v = controlChar.value();
  Serial.print("# BLE 제어: ");
  Serial.println(v);
  if (v == 1) calStart();
  else if (v == 2) calCancel();
  else if (v == 3) requestAddress();
}

// --- BLE 초기화 ---
void setupBLE() {
  if (!BLE.begin()) {
    Serial.println("# BLE 초기화 실패!");
    return;
  }

  BLE.setLocalName("FaceClub");
  BLE.setDeviceName("FaceClub");
  BLE.setAdvertisedService(faceService);

  faceService.addCharacteristic(anglesChar);
  faceService.addCharacteristic(stateChar);
  faceService.addCharacteristic(batteryChar);
  faceService.addCharacteristic(headQuatChar);
  faceService.addCharacteristic(headAngleChar);
  faceService.addCharacteristic(calStatusChar);
  faceService.addCharacteristic(controlChar);
  faceService.addCharacteristic(impactChar);
  BLE.addService(faceService);

  uint8_t zeros[16] = {0};
  anglesChar.writeValue(zeros, 12);
  stateChar.writeValue((uint8_t)0);
  batteryChar.writeValue((uint8_t*)&vbat, 4);
  float qi[4] = {1, 0, 0, 0};
  headQuatChar.writeValue((uint8_t*)qi, 16);
  float nan3[3] = {NAN, NAN, NAN};
  headAngleChar.writeValue((uint8_t*)nan3, 12);
  sendCalStatus();
  calStatusDirty = false;
  controlChar.writeValue((uint8_t)0);
  uint8_t imp0[20] = {0};
  float nanf = NAN;
  memcpy(imp0 + 4, &nanf, 4); memcpy(imp0 + 8, &nanf, 4); memcpy(imp0 + 12, &nanf, 4);
  impactChar.writeValue(imp0, 20);

  BLE.advertise();
  Serial.println("# BLE 광고 시작: FaceClub");
}

// --- LED ---
// 보정 중이면 true와 색을 돌려준다
bool calLed(uint32_t nowMs, bool& r, bool& g, bool& b) {
  uint32_t ph = nowMs % 1000;
  int blinks = 0;
  switch (calState) {
    case CAL_STILL:     r = true; g = true; b = false; return true;
    case CAL_OPENCLOSE: blinks = 1; break;
    case CAL_TOE:       blinks = 2; break;
    case CAL_LOFT:      blinks = 3; break;
    case CAL_DONE:
      if (nowMs - calEventMs < CAL_DONE_FLASH_MS) {
        bool on = ((nowMs - calEventMs) % 500) < 250;
        r = false; g = on; b = false;
        return true;
      }
      return false;
    case CAL_FAIL:
      if (nowMs - calEventMs < CAL_FAIL_FLASH_MS) {
        bool on = ((nowMs - calEventMs) % 200) < 100;
        r = on; g = false; b = false;
        return true;
      }
      return false;
    default:
      return false;
  }
  bool on = false;
  for (int i = 0; i < blinks; i++) {
    if (ph >= (uint32_t)(i * 250) && ph < (uint32_t)(i * 250 + 120)) on = true;
  }
  r = on; g = on; b = false;   // 노랑
  return true;
}

void setup() {
  setupBattery();  // 반드시 가장 먼저: P0.14 LOW 고정
  Serial.begin(115200);
  uint32_t start = millis();
  while (!Serial && millis() - start < 3000) {
    delay(10);
  }

  setupLed();
  setLed(true, false, false);

  imu.settings.gyroRange       = 2000;
  imu.settings.gyroSampleRate  = 1666;
  imu.settings.accelRange      = 16;
  imu.settings.accelSampleRate = 416;

  if (imu.begin() != 0) {
    Serial.println("# 센서를 찾지 못했습니다.");
    while (true) {
      setLed(true, false, false); delay(200);
      setLed(false, false, false); delay(200);
    }
  }

  Serial.println("# FaceBLE02 시작 (v0.4.0 축 보정, 실기기 미검증)");
  printHelp();
  updateBattery(millis());
  printBattery();
  calibrateGyro();

  setupBLE();

  lastRateMs = millis();
  lastPrintMs = millis();
  lastBleSendMs = millis();
  lastHeadSendMs = millis();
  lastMotionMs = millis();
}

void loop() {
  BLE.poll();

  BLEDevice central = BLE.central();
  bool nowConnected = central && central.connected();
  if (nowConnected != bleConnected) {
    bleConnected = nowConnected;
    if (bleConnected) {
      Serial.print("# BLE 연결됨: ");
      Serial.println(central.address());
      calStatusDirty = true;   // 다시 연결되면 현재 보정 상태를 알림
    } else {
      Serial.println("# BLE 연결 해제됨");
    }
  }

  handleCommands();
  handleControlWrite();

  // 1) 자이로 버스트 읽기
  float raw[3];
  readGyroBurst(raw);
  float g[3];
  for (int i = 0; i < 3; i++) g[i] = raw[i] - bias[i];

  // 2) dt 계산
  uint32_t nowUs = micros();
  float dt = (nowUs - lastMicros) * 1e-6f;
  lastMicros = nowUs;
  // 진단 (12/21): 움직이는 중(초당 100° 넘음) 루프 빈틈. 50ms 넘으면 아래에서 그 구간 회전을 버림
  {
    float gm = fmaxf(fabsf(g[0]), fmaxf(fabsf(g[1]), fabsf(g[2])));
    if (gm > 100.0f) {
      uint32_t gapUs = (uint32_t)(dt * 1e6f);
      if (gapUs > gapMaxUs) gapMaxUs = gapUs;
      if (dt >= 0.010f) gapOver10++;
      if (dt >= 0.05f) gapDropped++;
      moveSamples++;
    }
  }
  if (dt <= 0.0f || dt >= 0.05f) dt = 0.0f;

  // 3) RMS EMA 업데이트
  float magSq = g[0]*g[0] + g[1]*g[1] + g[2]*g[2];
  rmsAvg = rmsAvg * (1.0f - RMS_ALPHA) + magSq * RMS_ALPHA;
  float rms = sqrtf(rmsAvg);

  // 4) 상태 머신
  uint32_t nowMs = millis();
  switch (state) {
    case ST_MOVING:
      if (rms < STILL_ENTER_DPS) {
        if (stillTimer == 0) stillTimer = nowMs;
        if (nowMs - stillTimer >= STILL_ENTER_MS) {
          state = ST_STILL;
        }
      } else {
        stillTimer = 0;
      }
      break;
    case ST_STILL:
      if (rms > STILL_EXIT_DPS) {
        state = ST_MOVING;
        stillTimer = 0;
      }
      break;
    default:
      break;
  }

  // 4.5) 정지 중에만 가속도 읽기 (스윙 중 루프 속도 유지)
  float acc[3] = {0, 0, 0};
  bool accOk = false;
  if (state == ST_STILL) {
    accOk = readAccelBurst(acc);
    if (accOk) {
      for (int i = 0; i < 3; i++) accLp[i] += ACC_LP_ALPHA * (acc[i] - accLp[i]);
      accLpValid = true;
    }
  }

  // 5) 바이어스 업데이트 + 각도 적분
  // 12/22 D39: 정지 상태여도 지금 초당 2° 넘게 돌면 따라가지 않음. 정지 판정(평균)이 늦게 풀리는 사이
  //            테이크어웨이 초반을 바이어스로 흡수해서 스윙 끝까지 1~4° 오차가 남았음 (tools/sim_impact.py)
  if (state == ST_STILL && norm3(g) < BIAS_GATE_DPS) {
    float a = (dt > 0.0f) ? dt / BIAS_TAU_S : 0.0f;
    for (int i = 0; i < 3; i++) {
      bias[i] += a * (raw[i] - bias[i]);
      g[i] = raw[i] - bias[i];
      if (fabsf(g[i]) <= DEADZONE_DPS) g[i] = 0.0f;   // 데드존 (ω에 적용)
    }
  }
  if (dt > 0.0f && (state == ST_STILL || state == ST_MOVING)) {
    for (int i = 0; i < 3; i++) angle[i] += g[i] * dt;   // 축별 (디버그)

    uint32_t t0 = micros();
    float wRad[3] = {g[0] * D2R_F, g[1] * D2R_F, g[2] * D2R_F};
    quatIntegrate(q, wRad, dt);
    if (state == ST_STILL && accOk) tiltCorrect(q, acc, dt);
    uint32_t us = micros() - t0;
    quatUsSum += us;
    quatUsCount++;
    if (us > quatUsMax) quatUsMax = us;
  }

  // 5.5) 축 보정 + 어드레스
  calProcessSample(g, raw, acc, accOk, dt, nowMs);
  if (addrPending && hasFrame && state == ST_STILL) captureAddress();
  swingProcess(g, nowMs);

  // 6) 최대 회전 속도와 한계 도달
  float m = fmaxf(fabsf(g[0]), fmaxf(fabsf(g[1]), fabsf(g[2])));
  if (m > peakRate) peakRate = m;

  if (fabsf(raw[0]) >= SAT_THRESHOLD || fabsf(raw[1]) >= SAT_THRESHOLD || fabsf(raw[2]) >= SAT_THRESHOLD) {
    satSamples++;
    satFlashUntil = nowMs + SAT_FLASH_MS;
  }

  // 6.5) 배터리 (2초마다)
  updateBattery(nowMs);

  // 6.6) 자동 절전
  if (state == ST_MOVING) lastMotionMs = nowMs;
  if (nowMs - lastMotionMs >= SLEEP_IDLE_MS) {
    enterSleep("움직임 없음", false);
  }

  // 7) LED: 저전압 경고 깜빡 > 빨강(한계) > 보정 표시 > BLE 연결=보라 > 시안(정지) > 초록(이동)
  bool lr, lg, lb;
  if (vbatWarn && (nowMs % 1000) < 150) {
    setLed(true, false, false);
  } else if (nowMs < satFlashUntil) {
    setLed(true, false, false);
  } else if (calLed(nowMs, lr, lg, lb)) {
    setLed(lr, lg, lb);
  } else if (bleConnected) {
    setLed(true, false, true);
  } else if (state == ST_STILL) {
    setLed(false, true, true);
  } else {
    setLed(false, true, false);
  }

  // 8) BLE 데이터 전송
  if (bleConnected && nowMs - lastBleSendMs >= BLE_SEND_MS) {
    lastBleSendMs = nowMs;
    uint8_t buf[12];
    memcpy(buf + 0, &angle[0], 4);
    memcpy(buf + 4, &angle[1], 4);
    memcpy(buf + 8, &angle[2], 4);
    anglesChar.writeValue(buf, 12);

    uint8_t stateVal = (state == ST_STILL) ? 1 : 0;
    if (state != prevBleState) {
      stateChar.writeValue(stateVal);
      prevBleState = state;
    }
  }
  if (nowMs - lastHeadSendMs >= HEAD_SEND_MS) {
    lastHeadSendMs = nowMs;
    computeHeadAngles();
    if (bleConnected && hasFrame && addrValid) {
      headQuatChar.writeValue((uint8_t*)headQ, 16);
      float ang[3] = {headOpen, headLoft, headLie};
      headAngleChar.writeValue((uint8_t*)ang, 12);
    }
  }
  if (bleConnected && calStatusDirty) {
    calStatusDirty = false;
    sendCalStatus();
  }

  // 9) 루프 속도 + 요약 출력
  loopCount++;
  if (nowMs - lastRateMs >= 1000) {
    loopHz = loopCount * 1000.0f / (nowMs - lastRateMs);
    loopCount = 0;
    lastRateMs = nowMs;
    quatUsAvgShown = quatUsCount ? (float)quatUsSum / quatUsCount : 0;
    quatUsMaxShown = quatUsMax;
    quatUsSum = quatUsCount = quatUsMax = 0;
    if (mode == '3') {
      Serial.print("최대: ");
      Serial.print(peakRate, 0);
      Serial.print(" dps | 한계: ");
      Serial.print(satSamples);
      Serial.print("회 | 빈틈 최대 "); Serial.print(gapMaxUs / 1000.0f, 1);
      Serial.print("ms, 10ms+ "); Serial.print(gapOver10);
      Serial.print("회, 버림 "); Serial.print(gapDropped);
      Serial.print("회 / 움직임 샘플 "); Serial.print(moveSamples);
      Serial.print(" | 각도: ");
      Serial.print(angle[0], 1); Serial.print("/");
      Serial.print(angle[1], 1); Serial.print("/");
      Serial.print(angle[2], 1);
      Serial.print(" | 헤드 ");
      if (hasFrame && addrValid) {
        Serial.print("open "); Serial.print(headOpen, 1);
        Serial.print(" loft "); Serial.print(headLoft, 1);
        Serial.print(" lie "); Serial.print(headLie, 1);
      } else {
        Serial.print("보정 ");
        Serial.print(CAL_STATE_NAME[calState]);
      }
      Serial.print(" | 임팩트 "); Serial.print(impSeq);
      if (impSeq) { Serial.print(" (open "); Serial.print(impOpen, 1); Serial.print(")"); }
      Serial.print(" | ");
      Serial.print(state == ST_STILL ? "정지" : "이동");
      Serial.print(" | BLE:");
      Serial.print(bleConnected ? "연결" : "대기");
      Serial.print(" | 배터리 ");
      Serial.print(vbat, 2);
      Serial.print("V");
      Serial.print(isCharging() ? " 충전중" : "");
      Serial.print(" | ");
      Serial.print(loopHz, 0);
      Serial.print(" Hz | 쿼터니언 ");
      Serial.print(quatUsAvgShown, 1);
      Serial.println("us");
    }
  }

  // 10) 그래프 출력
  if (mode != '3' && nowMs - lastPrintMs >= PRINT_MS) {
    lastPrintMs = nowMs;
    if (mode == '1') {
      Serial.print("gx:");     Serial.print(g[0], 1);
      Serial.print(",gy:");    Serial.print(g[1], 1);
      Serial.print(",gz:");    Serial.print(g[2], 1);
      Serial.print(",peak:");  Serial.print(peakRate, 1);
      Serial.print(",limit:"); Serial.println(GYRO_LIMIT_DPS, 0);
    } else {
      Serial.print("angleX:");  Serial.print(angle[0], 1);
      Serial.print(",angleY:"); Serial.print(angle[1], 1);
      Serial.print(",angleZ:"); Serial.print(angle[2], 1);
      if (hasFrame && addrValid) {
        Serial.print(",open:"); Serial.print(headOpen, 1);
      }
      Serial.print(",state:");  Serial.println(state == ST_STILL ? 5 : 0);
    }
  }
}
