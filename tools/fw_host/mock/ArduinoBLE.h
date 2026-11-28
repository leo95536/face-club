#pragma once
#include <stdint.h>
#include <string>
#define BLERead 1
#define BLEWrite 2
#define BLEWriteWithoutResponse 4
#define BLENotify 8
struct BLEDevice {
  explicit operator bool() const { return false; }
  bool connected() { return false; }
  std::string address() { return "00:00"; }
};
struct BLEService { BLEService(const char*) {} void addCharacteristic(...) {} };
struct BLECharacteristic {
  BLECharacteristic(const char*, int, int) {}
  void writeValue(const uint8_t*, int) {}
};
struct BLEByteCharacteristic {
  uint8_t v = 0;
  BLEByteCharacteristic(const char*, int) {}
  void writeValue(uint8_t x) { v = x; }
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
