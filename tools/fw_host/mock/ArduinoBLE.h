#pragma once
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <string>
// 보낸 값 기록: g_ble_log가 열려 있으면 연결된 것으로 치고, 쓰는 값마다 "ms 특성끝자리 16진수" 한 줄 (앱 수신 테스트용)
extern FILE* g_ble_log;
extern uint64_t g_now_us;
inline void ble_log_write(const char* uuid, const uint8_t* d, int n) {
  if (!g_ble_log) return;
  fprintf(g_ble_log, "%llu %.2s ", (unsigned long long)(g_now_us / 1000), uuid + 6);
  for (int i = 0; i < n; i++) fprintf(g_ble_log, "%02x", d[i]);
  fprintf(g_ble_log, "\n");
}
#define BLERead 1
#define BLEWrite 2
#define BLEWriteWithoutResponse 4
#define BLENotify 8
struct BLEDevice {
  explicit operator bool() const { return g_ble_log != nullptr; }
  bool connected() { return g_ble_log != nullptr; }
  std::string address() { return "00:00"; }
};
struct BLEService { BLEService(const char*) {} void addCharacteristic(...) {} };
struct BLECharacteristic {
  const char* uuid;
  BLECharacteristic(const char* u, int, int) : uuid(u) {}
  void writeValue(const uint8_t* d, int n) { ble_log_write(uuid, d, n); }
};
struct BLEByteCharacteristic {
  uint8_t v = 0;
  const char* uuid;
  BLEByteCharacteristic(const char* u, int) : uuid(u) {}
  void writeValue(uint8_t x) { v = x; ble_log_write(uuid, &x, 1); }
  bool written() { return false; }
  uint8_t value() { return v; }
};
struct BLELocal {
  bool begin() { return true; }
  void setLocalName(const char*) {}
  void setDeviceName(const char*) {}
  void setAdvertisedService(BLEService&) {}
  void addService(BLEService&) {}
  void advertise() {}
  void stopAdvertise() {}
  void disconnect() {}
  void end() {}
  void poll() {}
  BLEDevice central() { return BLEDevice(); }
};
extern BLELocal BLE;
