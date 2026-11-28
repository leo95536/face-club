// =============================================================
// FaceTest01 - 페이스 연습 클럽 첫 센서 테스트
// 보드: Seeed XIAO nRF52840 Sense
//   (Tools > Board 에서 "XIAO nRF52840 Sense" 선택. Plus 버전 아님)
// 라이브러리: Seeed Arduino LSM6DS3
//
// 하는 일
//   1) 시작하면 2초 동안 자이로 영점(바이어스)을 잡는다 → 책상에 가만히 둘 것
//   2) 회전 속도(dps)를 읽어서 각도로 누적한다 (페이스 각 계산의 기본 원리)
//   3) 지금까지의 최대 회전 속도를 기록한다 (2,000dps에 닿는지 확인용)
//   4) 센서 한계(±2,000dps) 근처에 닿으면 LED가 빨갛게 깜빡인다
//
// 시리얼 명령 (시리얼 모니터/플로터의 입력칸에 입력 후 Enter)
//   1 : 회전 속도 그래프 (gx, gy, gz, 최대값)        → 시리얼 플로터용
//   2 : 각도 그래프 (angleX, angleY, angleZ)          → 시리얼 플로터용 (기본)
//   3 : 1초마다 요약 글자 출력                        → 시리얼 모니터용
//   z : 각도를 0으로 (지금 자세를 기준으로)
//   r : 최대 회전 속도·한계 도달 횟수 초기화
//   c : 영점 다시 잡기 (2초간 가만히)
// =============================================================

#include <Arduino.h>
#include <Wire.h>
#include <LSM6DS3.h>
#include <math.h>

LSM6DS3 imu(I2C_MODE, 0x6A);

const float GYRO_LIMIT_DPS   = 2000.0f;  // 센서 최대 측정 범위
const float SAT_THRESHOLD    = 1950.0f;  // 이 값 이상이면 '한계에 닿음'으로 본다
const uint32_t PRINT_MS      = 20;       // 그래프 출력 간격 (50Hz)
const uint32_t SAT_FLASH_MS  = 300;      // 한계 도달 시 빨간 LED 유지 시간

float biasX = 0, biasY = 0, biasZ = 0;   // 가만히 있을 때의 자이로 값 (오차)
float angleX = 0, angleY = 0, angleZ = 0;
float peakRate = 0;                      // 지금까지 가장 빠른 회전 속도 (dps)
uint32_t satSamples = 0;                 // 한계에 닿은 샘플 수
char mode = '2';

uint32_t lastMicros = 0;
uint32_t lastPrintMs = 0;
uint32_t satFlashUntil = 0;
uint32_t loopCount = 0;
uint32_t lastRateMs = 0;
float loopHz = 0;

// ---------- LED (XIAO의 RGB LED는 LOW일 때 켜짐) ----------
// 보드 패키지마다 LED 이름이 달라서 둘 다 지원한다.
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

// ---------- 자이로 영점 잡기 ----------
void calibrateGyro() {
  Serial.println("# 영점 잡는 중: 2초 동안 보드를 책상 위에 가만히 두세요 (파란 불)");
  setLed(false, false, true);
  delay(500);

  const int N = 800;
  double sx = 0, sy = 0, sz = 0;
  for (int i = 0; i < N; i++) {
    sx += imu.readFloatGyroX();
    sy += imu.readFloatGyroY();
    sz += imu.readFloatGyroZ();
    delay(2);
  }
  biasX = sx / N;
  biasY = sy / N;
  biasZ = sz / N;
  angleX = angleY = angleZ = 0;

  Serial.print("# 영점 완료. 가만히 있을 때 값(dps): ");
  Serial.print(biasX, 2); Serial.print(", ");
  Serial.print(biasY, 2); Serial.print(", ");
  Serial.println(biasZ, 2);
  setLed(false, true, false);
  lastMicros = micros();
}

void printHelp() {
  Serial.println("# 명령: 1=회전속도 그래프  2=각도 그래프  3=요약 글자");
  Serial.println("#       z=각도 0으로  r=최대값 초기화  c=영점 다시");
}

void handleCommands() {
  while (Serial.available()) {
    char ch = Serial.read();
    switch (ch) {
      case '1': case '2': case '3':
        mode = ch;
        break;
      case 'z': case 'Z':
        angleX = angleY = angleZ = 0;
        break;
      case 'r': case 'R':
        peakRate = 0;
        satSamples = 0;
        break;
      case 'c': case 'C':
        calibrateGyro();
        break;
      default:
        break;  // 줄바꿈 등은 무시
    }
  }
}

void setup() {
  Serial.begin(115200);
  uint32_t start = millis();
  while (!Serial && millis() - start < 3000) {
    delay(10);  // 시리얼 창을 열 때까지 최대 3초 기다림
  }

  setupLed();
  setLed(true, false, false);

  // 센서 설정: 자이로 ±2000dps, 1666Hz / 가속도 ±16g
  imu.settings.gyroRange       = 2000;
  imu.settings.gyroSampleRate  = 1666;
  imu.settings.accelRange      = 16;
  imu.settings.accelSampleRate = 416;

  if (imu.begin() != 0) {
    Serial.println("# 센서를 찾지 못했습니다. 보드 선택(Sense 버전인지)과 라이브러리를 확인하세요.");
    while (true) {
      setLed(true, false, false); delay(200);
      setLed(false, false, false); delay(200);
    }
  }

  Serial.println("# FaceTest01 시작");
  printHelp();
  calibrateGyro();
  lastRateMs = millis();
  lastPrintMs = millis();
}

void loop() {
  handleCommands();

  // 1) 회전 속도 읽기
  float rawX = imu.readFloatGyroX();
  float rawY = imu.readFloatGyroY();
  float rawZ = imu.readFloatGyroZ();
  float gx = rawX - biasX;
  float gy = rawY - biasY;
  float gz = rawZ - biasZ;

  // 2) 각도로 누적 (각도 = 회전 속도 × 시간)
  uint32_t nowUs = micros();
  float dt = (nowUs - lastMicros) * 1e-6f;
  lastMicros = nowUs;
  if (dt > 0.0f && dt < 0.05f) {
    angleX += gx * dt;
    angleY += gy * dt;
    angleZ += gz * dt;
  }

  // 3) 최대 회전 속도와 한계 도달 기록
  float m = fmaxf(fabsf(gx), fmaxf(fabsf(gy), fabsf(gz)));
  if (m > peakRate) peakRate = m;

  uint32_t nowMs = millis();
  if (fabsf(rawX) >= SAT_THRESHOLD || fabsf(rawY) >= SAT_THRESHOLD || fabsf(rawZ) >= SAT_THRESHOLD) {
    satSamples++;
    satFlashUntil = nowMs + SAT_FLASH_MS;
  }

  // LED: 한계에 닿으면 빨강, 평소엔 초록
  if (nowMs < satFlashUntil) setLed(true, false, false);
  else                       setLed(false, true, false);

  // 루프 속도 측정 (초당 몇 번 읽는지)
  loopCount++;
  if (nowMs - lastRateMs >= 1000) {
    loopHz = loopCount * 1000.0f / (nowMs - lastRateMs);
    loopCount = 0;
    lastRateMs = nowMs;
    if (mode == '3') {
      Serial.print("최대 회전속도: ");
      Serial.print(peakRate, 0);
      Serial.print(" dps | 한계 도달: ");
      Serial.print(satSamples);
      Serial.print("회 | 각도 X/Y/Z: ");
      Serial.print(angleX, 1); Serial.print(" / ");
      Serial.print(angleY, 1); Serial.print(" / ");
      Serial.print(angleZ, 1);
      Serial.print(" | 읽기 속도: ");
      Serial.print(loopHz, 0);
      Serial.println(" Hz");
    }
  }

  // 4) 그래프 출력 (시리얼 플로터)
  if (mode != '3' && nowMs - lastPrintMs >= PRINT_MS) {
    lastPrintMs = nowMs;
    if (mode == '1') {
      Serial.print("gx:");    Serial.print(gx, 1);
      Serial.print(",gy:");   Serial.print(gy, 1);
      Serial.print(",gz:");   Serial.print(gz, 1);
      Serial.print(",peak:"); Serial.print(peakRate, 1);
      Serial.print(",limit:"); Serial.println(GYRO_LIMIT_DPS, 0);
    } else {
      Serial.print("angleX:");  Serial.print(angleX, 1);
      Serial.print(",angleY:"); Serial.print(angleY, 1);
      Serial.print(",angleZ:"); Serial.println(angleZ, 1);
    }
  }
}
