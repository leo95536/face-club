// FaceBLE02.ino를 그대로 포함해서 합성 센서 기록(trace)을 넣고 돌린다.
// 사용: harness <trace.bin> <k명령 시각 ms> <확인 시각 ms>...
#include "Arduino.h"
#include "ArduinoBLE.h"
#include "LSM6DS3.h"
#include <vector>
#include <stdlib.h>
uint64_t g_now_us = 0;
FILE* g_ble_log = nullptr;   // 환경 변수 FW_BLE_LOG가 있으면 그 파일에 보낸 값을 적음 (연결된 것으로 침)
NrfPower g_nrf_power = {1, 0};   // USB 연결 (저전압 판정 안 함)
MockSerial Serial;
BLELocal BLE;
struct Sample { int16_t g[3], a[3]; };
static std::vector<Sample> g_trace;
void delay(uint32_t ms) { g_now_us += (uint64_t)ms * 1000; }
int16_t mock_imu_reg(uint8_t reg, int axis) {
  size_t i = (size_t)(g_now_us / 1000);
  if (i >= g_trace.size()) i = g_trace.size() - 1;
  return reg == 0x22 ? g_trace[i].g[axis] : g_trace[i].a[axis];
}
#include "../../FaceBLE02/FaceBLE02.ino"
int main(int argc, char** argv) {
  FILE* f = fopen(argv[1], "rb");
  Sample s;
  while (fread(&s, sizeof(s), 1, f) == 1) g_trace.push_back(s);
  fclose(f);
  uint64_t kMs = strtoull(argv[2], 0, 10);
  std::vector<uint64_t> chk;
  for (int i = 3; i < argc; i++) chk.push_back(strtoull(argv[i], 0, 10));
  size_t ci = 0;
  bool kSent = false;
  if (const char* lp = getenv("FW_BLE_LOG")) g_ble_log = fopen(lp, "w");
  setup();
  mode = '0';   // 그래프 출력 끔 (요약·이벤트 메시지만)
  while (g_now_us / 1000 + 1 < g_trace.size()) {
    if (!kSent && g_now_us / 1000 >= kMs) { Serial.in.push_back('k'); kSent = true; }
    loop();
    if (ci < chk.size() && g_now_us / 1000 >= chk[ci]) {
      computeHeadAngles();
      printf("CHK %llu %.4f %.4f %.4f\n", (unsigned long long)chk[ci], headOpen, headLoft, headLie);
      ci++;
    }
    g_now_us += 1000;
  }
  if (g_ble_log) fclose(g_ble_log);
  printf("AXES %.6f %.6f %.6f %.6f %.6f %.6f\n", C[0][0], C[0][1], C[0][2], C[2][0], C[2][1], C[2][2]);
  printf("CAL %d %d %.4f %.4f\n", (int)calState, (int)calWarn, calQuality, calSG);
  return 0;
}
