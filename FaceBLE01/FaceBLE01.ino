// =============================================================
// FaceBLE01 - BLE + 센서 통합 (페이스 각도 아이폰 전송)
// 보드: Seeed XIAO nRF52840 Sense
// 라이브러리: Seeed Arduino LSM6DS3, ArduinoBLE
//
// FaceTest02 기반 + BLE 추가
//   - ArduinoBLE로 GATT 서비스 광고
//   - 각도 데이터 12바이트 (float32 x3) Notify @10Hz
//   - 상태 데이터 1바이트 Notify (변경 시)
//   - BLE 연결 시 LED: 보라(파랑+빨강)
//   - 시리얼 출력 그대로 유지 (디버깅용)
//   - 배터리 전압 Notify (float32 V, 2초마다)
//   - 배터리 저전압 (USB 연결 중에는 무시)
//       3.50V 미만: 빨간 불 1초마다 깜빡 (경고)
//       3.30V 미만 10초 지속: 빨간 불 3번 → 절전(System OFF)
//   - 자동 절전: 움직임 없이 SLEEP_IDLE_MS 지나면 파란 불 5번 → 절전 (BLE 연결 중에도)
//   - 절전에서 깨우기: 리셋 버튼 (깨면 처음부터 다시 시작, 영점 2초)
//
// 시리얼 명령
//   1 : 회전 속도 그래프 (gx, gy, gz, peak)
//   2 : 각도 그래프 (angleX, angleY, angleZ, state)  <- 기본
//   3 : 1초마다 요약 글자 출력
//   z : 각도를 0으로
//   r : 최대 회전 속도/한계 도달 횟수 초기화
//   c : 영점 다시 잡기 (2초간 가만히)
//   b : 배터리 상태 출력 (전압, ADC 값, USB, 충전 중)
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

// --- 자동 절전 ---
const uint32_t SLEEP_IDLE_MS = 5UL * 60 * 1000;  // 5분 (11/28 30초로 절전·리셋 깨우기 확인 후 되돌림)
uint32_t lastMotionMs = 0;

// --- BLE 전송 주기 ---
const uint32_t BLE_SEND_MS = 100;  // 10Hz
uint32_t lastBleSendMs = 0;

// --- 배터리 (리포 3.7V 140mAh, BAT+/BAT- 패드) ---
// 회로 (Seeed XIAO nRF52840 Sense 회로도):
//   BAT ─ R16 1MΩ ─┬─ R17 510kΩ ─ Q1 ─ GND    (Q1은 P0.14 = ~READ_BAT, LOW일 때 켜짐)
//                  └─ P0.31/AIN7 (PIN_VBAT)
// [주의] Seeed 위키 FAQ Q3: P0.14가 HIGH면 측정 경로가 끊겨 P0.31이 3.6V 입력 한계에
//        닿아 핀이 상할 수 있다. 충전 중에도 HIGH로 두지 말 것.
//        → setup() 맨 처음에 LOW 출력으로 고정하고, 이후 절대 바꾸지 않는다.
// 충전 전류: P0.13(HICHG)은 건드리지 않는다. 입력(하이 임피던스) = 약 50mA (140mAh의 0.36C).
//            LOW 출력이면 100mA(0.7C)라 이 배터리에는 쓰지 않는다.
// 충전 표시: P0.17(~CHG) LOW = 충전 중.
const uint8_t PIN_CHG_STATUS   = 23;     // P0.17 (variant.cpp 디지털 표 23번)
const float VBAT_DIVIDER       = (1000.0f + 510.0f) / 510.0f;  // 2.961
const float ADC_FULL_SCALE_V   = 2.4f;   // AR_INTERNAL2V4 (0.6V 내부 기준 x4)
const float ADC_MAX            = 4095.0f; // 12비트
const float VBAT_WARN_V        = 3.50f;
const float VBAT_CUTOFF_V      = 3.30f;
const uint32_t VBAT_READ_MS    = 2000;
const int VBAT_CUTOFF_COUNT    = 5;      // 5회 연속(10초) 미만이면 꺼짐 — BLE 전송 순간 전압 처짐 무시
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

// --- 정지 감지 파라미터 ---
const float RMS_ALPHA         = 0.02f;
const float STILL_ENTER_DPS   = 3.0f;
const float STILL_EXIT_DPS    = 8.0f;
const uint32_t STILL_ENTER_MS = 500;
const float BIAS_ALPHA        = 0.005f;
const float DEADZONE_DPS      = 1.5f;

// --- 상태 ---
enum State { ST_CAL, ST_MOVING, ST_STILL };
State state = ST_CAL;
State prevBleState = ST_CAL;  // BLE 상태 변경 감지용

float bias[3]  = {0, 0, 0};
float angle[3] = {0, 0, 0};
float peakRate = 0;
uint32_t satSamples = 0;
char mode = '2';

float rmsAvg = 100.0f;
uint32_t stillTimer = 0;

uint32_t lastMicros = 0;
uint32_t lastPrintMs = 0;
uint32_t satFlashUntil = 0;
uint32_t loopCount = 0;
uint32_t lastRateMs = 0;
float loopHz = 0;

bool bleConnected = false;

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

// 절전(System OFF): 주변 장치를 끄고 깊은 잠. 리셋 버튼으로 깨면 처음부터 다시 시작한다.
// 알림: 저전압 = 빨간 불 3번, 무동작 = 파란 불 5번
void enterSleep(const char* reason, bool lowBattery) {
  Serial.print("# 절전 진입: ");
  Serial.println(reason);
  Serial.println("# 다시 켜기: 리셋 버튼");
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
  setLed(false, false, false);  // LED 핀 HIGH(꺼짐) 상태는 System OFF에서도 유지됨

  digitalWrite(PIN_LSM6DS3TR_C_POWER, LOW);  // IMU 전원 끔
  // P0.14는 LOW 그대로 둔다 (System OFF에서도 GPIO 설정은 유지됨)

  NRF_POWER->SYSTEMOFF = 1;
  while (true) {}
}

void updateBattery(uint32_t nowMs) {
  if (lastVbatMs != 0 && nowMs - lastVbatMs < VBAT_READ_MS) return;
  lastVbatMs = nowMs;
  vbat = readBatteryV();
  batteryChar.writeValue((uint8_t*)&vbat, 4);  // 연결돼 있고 구독 중이면 Notify

  if (usbPowered()) {   // USB 전원이면 꺼질 이유 없음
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

// --- 자이로 영점 잡기 ---
void calibrateGyro() {
  Serial.println("# 영점 잡는 중: 2초 동안 보드를 책상 위에 가만히 두세요 (파란 불)");
  setLed(false, false, true);
  delay(500);

  const int N = 800;
  double s[3] = {0, 0, 0};
  float raw[3];
  for (int n = 0; n < N; n++) {
    readGyroBurst(raw);
    for (int i = 0; i < 3; i++) s[i] += raw[i];
    delay(2);
  }
  for (int i = 0; i < 3; i++) {
    bias[i] = s[i] / N;
    angle[i] = 0;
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
        break;
      case 'c': case 'C':
        calibrateGyro();
        break;
      case 'b': case 'B':
        vbat = readBatteryV();
        printBattery();
        break;
      default:
        break;
    }
  }
}

// --- BLE 초기화 ---
void setupBLE() {
  if (!BLE.begin()) {
    Serial.println("# BLE 초기화 실패!");
    return;
  }

  BLE.setLocalName("FaceClub");   // 광고 이름
  BLE.setDeviceName("FaceClub");  // GAP 기기 이름 (기본값 "Arduino" — iOS가 이 이름을 캐시함)
  BLE.setAdvertisedService(faceService);

  faceService.addCharacteristic(anglesChar);
  faceService.addCharacteristic(stateChar);
  faceService.addCharacteristic(batteryChar);
  BLE.addService(faceService);

  // 초기값 설정
  uint8_t zeros[12] = {0};
  anglesChar.writeValue(zeros, 12);
  stateChar.writeValue((uint8_t)0);
  batteryChar.writeValue((uint8_t*)&vbat, 4);

  BLE.advertise();
  Serial.println("# BLE 광고 시작: FaceClub");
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

  Serial.println("# FaceBLE01 시작");
  printHelp();
  updateBattery(millis());
  printBattery();
  calibrateGyro();

  setupBLE();

  lastRateMs = millis();
  lastPrintMs = millis();
  lastBleSendMs = millis();
  lastMotionMs = millis();
}

void loop() {
  // BLE 폴링
  BLE.poll();

  // BLE 연결 상태 추적
  BLEDevice central = BLE.central();
  bool nowConnected = central && central.connected();
  if (nowConnected != bleConnected) {
    bleConnected = nowConnected;
    if (bleConnected) {
      Serial.print("# BLE 연결됨: ");
      Serial.println(central.address());
    } else {
      Serial.println("# BLE 연결 해제됨");
    }
  }

  handleCommands();

  // 1) 자이로 버스트 읽기
  float raw[3];
  readGyroBurst(raw);
  float g[3];
  for (int i = 0; i < 3; i++) g[i] = raw[i] - bias[i];

  // 2) dt 계산
  uint32_t nowUs = micros();
  float dt = (nowUs - lastMicros) * 1e-6f;
  lastMicros = nowUs;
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

  // 5) 바이어스 업데이트 + 각도 적분
  if (state == ST_STILL) {
    for (int i = 0; i < 3; i++) {
      bias[i] += BIAS_ALPHA * (raw[i] - bias[i]);
      g[i] = raw[i] - bias[i];
    }
    if (dt > 0.0f) {
      for (int i = 0; i < 3; i++) {
        if (fabsf(g[i]) > DEADZONE_DPS) {
          angle[i] += g[i] * dt;
        }
      }
    }
  } else if (state == ST_MOVING) {
    if (dt > 0.0f) {
      for (int i = 0; i < 3; i++) {
        angle[i] += g[i] * dt;
      }
    }
  }

  // 6) 최대 회전 속도와 한계 도달
  float m = fmaxf(fabsf(g[0]), fmaxf(fabsf(g[1]), fabsf(g[2])));
  if (m > peakRate) peakRate = m;

  if (fabsf(raw[0]) >= SAT_THRESHOLD || fabsf(raw[1]) >= SAT_THRESHOLD || fabsf(raw[2]) >= SAT_THRESHOLD) {
    satSamples++;
    satFlashUntil = nowMs + SAT_FLASH_MS;
  }

  // 6.5) 배터리 (2초마다)
  updateBattery(nowMs);

  // 6.6) 자동 절전: 정지 상태가 SLEEP_IDLE_MS 이어지면
  if (state == ST_MOVING) lastMotionMs = nowMs;
  if (nowMs - lastMotionMs >= SLEEP_IDLE_MS) {
    enterSleep("움직임 없음", false);
  }

  // 7) LED: 저전압 경고 깜빡 > BLE 연결=보라 > 빨강(한계) > 시안(정지) > 초록(이동)
  if (vbatWarn && (nowMs % 1000) < 150) {
    setLed(true, false, false);
  } else if (bleConnected) {
    if (nowMs < satFlashUntil)       setLed(true, false, false);   // 빨강 (한계)
    else if (state == ST_STILL)      setLed(true, false, true);    // 보라 (연결+정지)
    else                             setLed(true, false, true);    // 보라 (연결+이동)
  } else {
    if (nowMs < satFlashUntil)       setLed(true, false, false);
    else if (state == ST_STILL)      setLed(false, true, true);    // 시안
    else                             setLed(false, true, false);   // 초록
  }

  // 8) BLE 데이터 전송 (10Hz)
  if (bleConnected && nowMs - lastBleSendMs >= BLE_SEND_MS) {
    lastBleSendMs = nowMs;

    // 각도 데이터: 3 x float32 = 12바이트 (little-endian)
    uint8_t buf[12];
    memcpy(buf + 0, &angle[0], 4);
    memcpy(buf + 4, &angle[1], 4);
    memcpy(buf + 8, &angle[2], 4);
    anglesChar.writeValue(buf, 12);

    // 상태: 변경 시에만 전송
    uint8_t stateVal = (state == ST_STILL) ? 1 : 0;
    if (state != prevBleState) {
      stateChar.writeValue(stateVal);
      prevBleState = state;
    }
  }

  // 9) 루프 속도 + 요약 출력
  loopCount++;
  if (nowMs - lastRateMs >= 1000) {
    loopHz = loopCount * 1000.0f / (nowMs - lastRateMs);
    loopCount = 0;
    lastRateMs = nowMs;
    if (mode == '3') {
      Serial.print("최대: ");
      Serial.print(peakRate, 0);
      Serial.print(" dps | 한계: ");
      Serial.print(satSamples);
      Serial.print("회 | 각도: ");
      Serial.print(angle[0], 1); Serial.print("/");
      Serial.print(angle[1], 1); Serial.print("/");
      Serial.print(angle[2], 1);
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
      Serial.println(" Hz");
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
      Serial.print(",state:");  Serial.println(state == ST_STILL ? 5 : 0);
    }
  }
}
