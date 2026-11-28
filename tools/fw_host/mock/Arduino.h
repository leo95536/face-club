// 맥에서 FaceBLE02.ino를 컴파일하기 위한 최소 목(mock). 실제 보드 동작과 다를 수 있다.
#pragma once
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#include <deque>
#include <string>

extern uint64_t g_now_us;
static inline uint32_t micros() { return (uint32_t)g_now_us; }
static inline uint32_t millis() { return (uint32_t)(g_now_us / 1000); }
void delay(uint32_t ms);   // 하네스가 정의 (시간을 앞으로)

#define OUTPUT 1
#define INPUT 0
#define LOW 0
#define HIGH 1
#define HEX 16
#define AR_INTERNAL2V4 0
#define LEDR 11
#define LEDG 12
#define LEDB 13
#define PIN_VBAT_ENABLE 32
#define PIN_VBAT 6
#define PIN_LSM6DS3TR_C_POWER 15
static inline void pinMode(int, int) {}
static inline void digitalWrite(int, int) {}
static inline int digitalRead(int) { return HIGH; }
static inline int analogRead(int) { return 2278; }
static inline void analogReference(int) {}
static inline void analogReadResolution(int) {}

struct NrfPower { uint32_t USBREGSTATUS; uint32_t SYSTEMOFF; };
extern NrfPower g_nrf_power;
#define NRF_POWER (&g_nrf_power)
#define POWER_USBREGSTATUS_VBUSDETECT_Msk 1u

struct MockSerial {
  std::deque<char> in;
  bool echo = true;
  explicit operator bool() const { return true; }
  void begin(int) {}
  int available() { return (int)in.size(); }
  int read() { if (in.empty()) return -1; char c = in.front(); in.pop_front(); return c; }
  void print(const char* s) { if (echo) fputs(s, stdout); }
  void print(const std::string& s) { print(s.c_str()); }
  void print(char c) { if (echo) fputc(c, stdout); }
  void print(float v, int d = 2) { if (echo) printf("%.*f", d, v); }
  void print(double v, int d = 2) { if (echo) printf("%.*f", d, v); }
  void print(int v, int base = 10) { if (echo) printf(base == 16 ? "%X" : "%d", v); }
  void print(unsigned int v, int base = 10) { if (echo) printf(base == 16 ? "%X" : "%u", v); }
  void print(long v, int base = 10) { print((int)v, base); }
  void print(unsigned long v, int base = 10) { print((unsigned int)v, base); }
  template <typename T> void println(T v) { print(v); print("\n"); }
  template <typename T> void println(T v, int d) { print(v, d); print("\n"); }
  void println() { print("\n"); }
};
extern MockSerial Serial;
