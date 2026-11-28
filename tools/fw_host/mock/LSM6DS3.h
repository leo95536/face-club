#pragma once
#include <stdint.h>
typedef int status_t;
#define IMU_SUCCESS 0
#define I2C_MODE 0
struct ImuSettings { int gyroRange, gyroSampleRate, accelRange, accelSampleRate; };
// 하네스가 g_trace에서 현재 시각의 샘플을 돌려준다
int16_t mock_imu_reg(uint8_t reg, int axis);
class LSM6DS3 {
 public:
  ImuSettings settings;
  LSM6DS3(int, int) {}
  int begin() { return 0; }
  status_t readRegisterRegion(uint8_t* buf, uint8_t reg, int len) {
    for (int i = 0; i < len / 2; i++) {
      int16_t v = mock_imu_reg(reg, i);
      buf[2 * i] = (uint8_t)(v & 0xff);
      buf[2 * i + 1] = (uint8_t)((v >> 8) & 0xff);
    }
    return IMU_SUCCESS;
  }
  float readFloatGyroX() { return 0; }
  float readFloatGyroY() { return 0; }
  float readFloatGyroZ() { return 0; }
};
