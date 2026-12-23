#pragma once
// Hardware abstraction. Implemented by hal/esp32 (X4 Pro) and hal/sim (desktop simulator).
#include <stdint.h>
#include <stddef.h>
#include <time.h>
#include <string>
#include <functional>

constexpr int SCREEN_W = 480;   // portrait
constexpr int SCREEN_H = 800;

enum class Refresh : uint8_t {
  Full,     // flashing full waveform: clears ghosting (~1.6 s)
  Partial,  // non-flashing differential update (~0.6 s)
  Fast,     // same differential waveform, used for animation frames
  Gray,     // 4-level grayscale image waveform (experimental on the X4 Pro, ~2-3 s); next update is forced Full
};

enum class Btn : uint8_t { None, Up, Down, Left, Right, Ok, Back, Power };

struct RawInput {
  enum Kind : uint8_t { None, TouchDown, TouchMove, TouchUp, BtnDown, BtnUp } kind = None;
  int16_t x = 0, y = 0; Btn btn = Btn::None; uint32_t t = 0;
};

// Why the chip last started. Crash = panic, exception or watchdog.
enum class ResetKind : uint8_t { PowerOn, Software, DeepSleepWake, Crash, Brownout, Other };

// Survives a crash and a software reset (ESP32: RTC_NOINIT memory). Lost on power loss.
struct Persist {
  uint32_t magic;
  uint32_t crashStreak;          // consecutive boots that ended in a crash before reaching "stable"
  uint32_t bootCount;
  char crumb[96];                // what the system was doing (last breadcrumb)
  uint16_t ringHead;             // crash ring: the last log lines before the reset
  char ring[2048];
};

namespace hal {
  void init();
  uint32_t millis();
  uint32_t cpuMs();
  uint32_t random32();   // hardware RNG on the device (pairing codes and tokens)      // real elapsed time for the script watchdog (the simulator's millis() is virtual)
  void delayMs(uint32_t ms);
  void* bigAlloc(size_t n);          // zeroed, PSRAM when available
  void* bigRealloc(void* p, size_t n);
  void bigFree(void* p);
  void feedWatchdog();

  // display: buf is SCREEN_W x SCREEN_H, 8 bits/px, 0 = black .. 255 = white. Blocks until the panel finished.
  // 1-bit modes threshold pure black/white and dither gray pixels; Gray quantises to 4 levels.
  void displayPush(const uint8_t* buf, Refresh mode);
  void displaySleep();
  bool grayCapable();
  bool pollInput(RawInput& ev);       // non-blocking

  void frontlight(int level /*0..100*/, int warmth /*0 cool..100 warm*/);
  int batteryPercent();
  bool charging();
  void deepSleep();                    // wake on power button
  void restart();
  ResetKind resetKind();
  const char* resetReason();           // human readable
  Persist& persist();

  const char* fsRoot();                // SD mount point ("" if not mounted)
  bool sdMounted();
  bool wifiConnect(const char* ssid, const char* pass, uint32_t timeoutMs);
  bool wifiStartAP(const char* ssid);  // inky's own network for the companion app
  bool setClock(time_t unixTime);      // set the system clock and the RTC chip (from the phone)
  void wifiOff();
  bool wifiUp();
  bool wifiAP();
  std::string ipAddress();
  void mdnsAdvertise(const char* hostname, uint16_t port);
  int httpGet(const std::string& url, std::string& out, size_t maxBytes);
  // stream a download to a file (absPath + ".part", renamed when complete). progress(got, total) may return false to stop;
  // total is -1 when the server doesn't say. Returns the HTTP status, or <= 0 on a network or file error.
  int httpDownload(const std::string& url, const std::string& absPath, const std::function<bool(long, long)>& progress);

  // firmware updates: the new app image goes into the spare app slot, then boots on trial (see core/update.h)
  struct OtaInfo { std::string running, spare; size_t spareSize = 0; int trialBoots = -1; std::string note; bool spareValid = false; };
  bool otaBegin(std::string* err);
  bool otaWrite(const uint8_t* d, size_t n, std::string* err);
  bool otaEnd(std::string* err);         // checks the image, boots it at the next restart and starts a trial
  void otaAbort();
  OtaInfo otaInfo();
  void otaBootCheck();                   // early at boot: counts trial boots, goes back after 3 that never confirmed
  void otaConfirm();                     // the running firmware works: end its trial
  bool otaRollback(std::string* err);    // boot the other slot at the next restart
  void prepareThread(size_t stackBytes, int core);
  void serialWrite(const char* s);    // raw line to USB serial (logging sink)
  bool serialHost();                   // a serial monitor is attached
  size_t freeHeap();
  size_t freePsram();
  std::string touchDiag();
}
