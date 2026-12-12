#pragma once
// Hardware abstraction. Implemented by hal/esp32 (X4 Pro) and hal/sim (desktop simulator).
#include <stdint.h>
#include <stddef.h>
#include <string>

constexpr int SCREEN_W = 480;   // portrait. X4 Pro panel assumed 800x480 (SSD1677-class); verify on bring-up
constexpr int SCREEN_H = 800;

enum class Refresh : uint8_t {
  Full,     // full waveform with flashing: clears ghosting (~1.5 s on SSD1677-class panels)
  Partial,  // non-flashing differential update, good quality (~400 ms)
  Fast,     // shortest 1-bit (DU/A2-like) waveform; ghosts, for scrolling/animation
};

enum class Btn : uint8_t { None, Up, Down, Left, Right, Ok, Back, Power };

struct RawInput {
  enum Kind : uint8_t { None, TouchDown, TouchMove, TouchUp, BtnDown, BtnUp } kind = None;
  int16_t x = 0, y = 0; Btn btn = Btn::None; uint32_t t = 0;
};

namespace hal {
  void init();
  uint32_t millis();
  void delayMs(uint32_t ms);
  void* bigAlloc(size_t n);          // PSRAM when available
  void bigFree(void* p);

  // display: buf is SCREEN_W x SCREEN_H, 1 bit/px, bit set = black. Blocks until the panel finished.
  void displayPush(const uint8_t* buf, Refresh mode);
  void displaySleep();
  bool pollInput(RawInput& ev);       // non-blocking

  void frontlight(int level /*0..100*/, int warmth /*0 cool..100 warm*/);
  int batteryPercent();
  void deepSleep();                    // wake on power button

  const char* fsRoot();                // SD mount point; all app paths are relative to it
  bool wifiConnect(const char* ssid, const char* pass, uint32_t timeoutMs);
  bool wifiStartAP(const char* ssid);  // setup mode for the companion app
  void wifiOff();
  bool wifiUp();
  std::string ipAddress();
  void mdnsAdvertise(const char* hostname, uint16_t port);
  // HTTP(S) GET into out, at most maxBytes. Returns HTTP status, or <0 on network error.
  int httpGet(const std::string& url, std::string& out, size_t maxBytes);
  void log(const char* fmt, ...);
  std::string logTail();               // recent log lines for /api/log
}
namespace hal {
  // configure the next std::thread created by this thread (ESP32: stack size + core pinning)
  void prepareThread(size_t stackBytes, int core);
  // connect using saved credentials if not up; returns wifiUp()
  bool netEnsure();
}
