// X4 Pro HAL (Arduino-ESP32 on ESP32-S3R8). Display/touch/buttons follow board.h; see docs/BRINGUP.md.
#ifndef INKY_SIM
#include "../hal.h"
#include "../logbuf.h"
#include "board.h"
#include <Arduino.h>
#include <SPI.h>
#include <Wire.h>
#include <driver/gpio.h>
#include <SD_MMC.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ESPmDNS.h>
#include <esp_pthread.h>
#include <esp_sleep.h>
#include <esp_system.h>
#include <esp_heap_caps.h>
#include <time.h>
#include <sys/time.h>
#include <stdarg.h>
#include <deque>
#include <mutex>
#ifndef INKY_BUILD
#define INKY_BUILD ""
#endif
#include <string.h>

std::string inkyCfg(const char* k);   // main_esp32.cpp
static LogBuf g_log;
static SPIClass epdSpi(HSPI);
static uint8_t g_rot[800 / 8 * 480];      // panel-native buffer (landscape)
static bool g_epdAsleep = true, g_haveOld = false;
static std::deque<RawInput> g_in;

// ---------------- e-paper: SSD1677 or UC81xx, detected at boot ----------------
enum class Ctl { Ssd, Uc };
static Ctl g_ctl = Ctl::Uc;
static bool busyNow() { return digitalRead(EPD_BUSY) == (g_ctl == Ctl::Ssd ? HIGH : LOW); }   // SSD: BUSY high; UC: BUSY_N low
static uint32_t g_lastBusyMs = 0;
static void epdWait(uint32_t timeout = 10000) {
  uint32_t t = millis(); delay(1); while (busyNow() && millis() - t < timeout) delay(1);
  g_lastBusyMs = millis() - t;
  if (g_lastBusyMs >= timeout) hal::log("epd: BUSY timeout after %u ms (BUSY pin reads %d)", (unsigned)g_lastBusyMs, digitalRead(EPD_BUSY));
}
static void epdCmd(uint8_t c) { digitalWrite(EPD_DC, LOW); digitalWrite(EPD_CS, LOW); epdSpi.transfer(c); digitalWrite(EPD_CS, HIGH); }
static void epdData(const uint8_t* d, size_t n) { digitalWrite(EPD_DC, HIGH); digitalWrite(EPD_CS, LOW); epdSpi.writeBytes(d, n); digitalWrite(EPD_CS, HIGH); }
static void epdData1(uint8_t b) { epdData(&b, 1); }
static void epdReset() { digitalWrite(EPD_RST, HIGH); delay(10); digitalWrite(EPD_RST, LOW); delay(10); digitalWrite(EPD_RST, HIGH); delay(10); }
// After reset, an idle SSD1677 holds BUSY low and an idle UC81xx holds BUSY_N high.
static Ctl epdDetect() {
  std::string force = inkyCfg("epd");
  if (force == "ssd") return Ctl::Ssd;
  if (force == "uc") return Ctl::Uc;
  epdReset(); uint32_t t = millis(); int hi = 0, n = 0;
  while (millis() - t < 100) { hi += digitalRead(EPD_BUSY); n++; delay(2); }
  return hi * 2 > n ? Ctl::Uc : Ctl::Ssd;
}
static void ssdInit() {
  epdReset();
  epdCmd(0x12); epdWait();                                   // SW reset
  epdCmd(0x18); epdData1(0x80);                              // internal temperature sensor
  epdCmd(0x0C); { uint8_t d[] = {0xAE, 0xC7, 0xC3, 0xC0, 0x40}; epdData(d, 5); }  // booster soft start
  epdCmd(0x01); { uint8_t d[] = {(480 - 1) & 0xFF, (480 - 1) >> 8, 0x02}; epdData(d, 3); } // gates
  epdCmd(0x3C); epdData1(0x01);                              // border
  epdCmd(0x11); epdData1(0x03);                              // X+, Y+
}
static void ssdWindow() {
  epdCmd(0x44); { uint8_t d[] = {0, 0, (800 - 1) & 0xFF, (800 - 1) >> 8}; epdData(d, 4); }
  epdCmd(0x45); { uint8_t d[] = {0, 0, (480 - 1) & 0xFF, (480 - 1) >> 8}; epdData(d, 4); }
  epdCmd(0x4E); { uint8_t d[] = {0, 0}; epdData(d, 2); }
  epdCmd(0x4F); { uint8_t d[] = {0, 0}; epdData(d, 2); }
}
// UC8279 as wired on the X4 Pro, following the FreeInk SDK's Uc8279X4Driver: the controller is set to 800x600 and
// the 480 visible gate rows start at row 120; 0xE1 0x02 sets the panel's gate-scan order. 1 = white in both planes.
static bool g_ucOn = false;
static const uint8_t kWhiteRow[100] = {0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF};
static void ucData(std::initializer_list<uint8_t> d) { for (uint8_t b : d) epdData1(b); }
static void ucInit() {
  epdReset(); delay(50);
  epdCmd(0x00); ucData({0x37, 0x48});                 // panel setting
  epdCmd(0x61); ucData({0x03, 0x20, 0x02, 0x58});     // 800 x 600
  epdCmd(0x65); ucData({0x00, 0x00, 0x00, 0x00});     // gate/source start
  epdCmd(0x03); epdData1(0x00);                       // power off sequence
  epdCmd(0x30); epdData1(0x09);                       // PLL
  epdCmd(0xE1); epdData1(0x02);                       // gate scan order
  g_ucOn = false;
}
static void ucPowerOn() { if (g_ucOn) return; epdCmd(0x04); epdWait(); epdCmd(0x82); epdData1(0x14); g_ucOn = true; }
static void ucPlane(uint8_t cmd, const uint8_t* img) {   // img: 480 rows x 100 bytes, 1 = white; null = all white
  epdCmd(cmd); digitalWrite(EPD_DC, HIGH); digitalWrite(EPD_CS, LOW);
  for (int r = 0; r < 600; r++) epdSpi.writeBytes(img && r >= 120 ? img + (r - 120) * 100 : kWhiteRow, 100);
  digitalWrite(EPD_CS, HIGH);
}
static void epdInit() { if (g_ctl == Ctl::Ssd) ssdInit(); else ucInit(); g_epdAsleep = false; }
// portrait 480x800 (1 = black) -> panel rows (1 = white). Panel column 0 is the top of the portrait screen (confirmed);
// EPD_ROW0_LEFT says which edge panel row 0 is on.
static void rotate(const uint8_t* src) {
  memset(g_rot, 0xFF, sizeof g_rot);
  for (int py = 0; py < 800; py++) {
    const uint8_t* row = src + py * 60;
    for (int bx = 0; bx < 60; bx++) {
      uint8_t b = row[bx]; if (!b) continue;
      for (int k = 0; k < 8; k++) if (b & (0x80 >> k)) {
        int px = bx * 8 + k; int X = py, Y = EPD_ROW0_LEFT ? px : 479 - px;
        g_rot[Y * 100 + (X >> 3)] &= ~(0x80 >> (X & 7));
      }
    }
  }
}
namespace hal {
void displayPush(const uint8_t* buf, Refresh m) {
  static int pushes = 0; uint32_t t0 = millis();
  if (g_epdAsleep) { epdInit(); g_haveOld = false; if (pushes < 3) log("epd: init done in %u ms", (unsigned)(millis() - t0)); }
  rotate(buf);
  if (m != Refresh::Full && !g_haveOld) m = Refresh::Full;
  if (g_ctl == Ctl::Ssd) {
    if (m == Refresh::Fast) { epdCmd(0x1A); { uint8_t d[] = {0x6E, 0x00}; epdData(d, 2); } }   // pretend hot panel -> shortest OTP waveform (EXPERIMENTAL)
    else { epdCmd(0x18); epdData1(0x80); }
    ssdWindow(); epdCmd(0x24); epdData(g_rot, sizeof g_rot);
    if (m == Refresh::Full) { ssdWindow(); epdCmd(0x26); epdData(g_rot, sizeof g_rot); }
    epdCmd(0x22); epdData1(m == Refresh::Full ? 0xF7 : m == Refresh::Partial ? 0xFC : 0xDC);  // FC/DC: differential (mode 2) update
    epdCmd(0x20); epdWait(m == Refresh::Full ? 6000 : 3000);
    ssdWindow(); epdCmd(0x26); epdData(g_rot, sizeof g_rot);   // remember as "old" image for next differential update
  } else {
    ucPlane(0x13, g_rot);
    if (m == Refresh::Full) {
      ucPlane(0x10, nullptr);                                       // white baseline
      epdCmd(0x50); epdData1(0x97); epdCmd(0xE0); epdData1(0x02); epdCmd(0xE5); epdData1(0x1E);
      ucPowerOn();
      epdCmd(0x00); ucData({0x17, 0x48});
      epdCmd(0x12); epdWait(15000);
    } else {
      // differential update over the visible window with a fixed "hot" temperature (0x5A), as FreeInk does for fast refresh
      epdCmd(0x50); epdData1(0xD7); epdCmd(0xE0); epdData1(0x02); epdCmd(0xE5); epdData1(0x5A);
      epdCmd(0x03); epdData1(0x00); epdCmd(0xE1); epdData1(0x02);
      ucPowerOn();
      epdCmd(0x91); epdCmd(0x90); ucData({0x00, 0x00, 0x03, 0x1F, 0x00, 0x78, 0x02, 0x57, 0x01});
      epdCmd(0x00); ucData({0x17, 0x48});
      epdCmd(0x12); epdWait(8000);
      epdCmd(0x92);
    }
    ucPlane(0x10, g_rot);                                           // displayed frame becomes "old" for the next update
  }
  g_haveOld = true;
  if (pushes++ < 20) log("epd: push %d mode %d took %u ms (last BUSY wait %u ms)", pushes, (int)m, (unsigned)(millis() - t0), (unsigned)g_lastBusyMs);
}
void displaySleep() {
  if (g_ctl == Ctl::Ssd) { epdCmd(0x10); epdData1(0x01); }
  else { if (g_ucOn) { epdCmd(0x02); epdWait(); } epdCmd(0x07); epdData1(0xA5); g_ucOn = false; }
  g_epdAsleep = true;
}
}

// ---------------- I2C (shared by touch, fuel gauge and RTC) ----------------
// One lock for the whole bus: the HTTP server thread (battery level for the phone app) and the main loop (touch,
// every 12 ms) used to talk over each other, which can leave a chip holding SDA low and the bus dead.
static std::recursive_mutex g_i2c;
static bool i2cRead(uint8_t addr, uint16_t reg, bool reg16, uint8_t* out, int n) {
  std::lock_guard<std::recursive_mutex> lk(g_i2c);
  Wire.beginTransmission(addr); if (reg16) Wire.write(reg >> 8); Wire.write(reg & 0xFF);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom((int)addr, n) != n) return false;
  for (int i = 0; i < n; i++) out[i] = Wire.read();
  return true;
}
static void i2cWrite16(uint8_t addr, uint16_t reg, uint8_t v) {
  std::lock_guard<std::recursive_mutex> lk(g_i2c);
  Wire.beginTransmission(addr); Wire.write(reg >> 8); Wire.write(reg & 0xFF); Wire.write(v); Wire.endTransmission();
}
// Standard bus recovery: if a chip was left mid-transfer holding SDA low, clock SCL until it lets go, then send STOP.
// The gauge and RTC stay powered through deep sleep, so a stuck bus would otherwise survive a reboot.
static bool i2cRecover() {
  pinMode(I2C_SDA, INPUT_PULLUP); pinMode(I2C_SCL, INPUT_PULLUP); delayMicroseconds(10);
  bool wasStuck = !digitalRead(I2C_SDA) || !digitalRead(I2C_SCL);
  pinMode(I2C_SCL, OUTPUT_OPEN_DRAIN); digitalWrite(I2C_SCL, HIGH);
  for (int i = 0; i < 18 && !digitalRead(I2C_SDA); i++) { digitalWrite(I2C_SCL, LOW); delayMicroseconds(5); digitalWrite(I2C_SCL, HIGH); delayMicroseconds(5); }
  pinMode(I2C_SDA, OUTPUT_OPEN_DRAIN);
  digitalWrite(I2C_SDA, LOW); delayMicroseconds(5); digitalWrite(I2C_SCL, HIGH); delayMicroseconds(5); digitalWrite(I2C_SDA, HIGH); delayMicroseconds(5);
  pinMode(I2C_SDA, INPUT_PULLUP); pinMode(I2C_SCL, INPUT_PULLUP);
  return wasStuck;
}
static void i2cStart() { Wire.begin(I2C_SDA, I2C_SCL, 400000); Wire.setTimeOut(20); }

// ---------------- touch (GT911) + capacitive Home key ----------------
static bool g_touchDown = false, g_homeDown = false;
static void touchPower() {
  // GT911 reset: INT held low while RST rises selects address 0x5D
  pinMode(TP_INT, OUTPUT); digitalWrite(TP_INT, LOW);
  pinMode(TP_RST, OUTPUT); digitalWrite(TP_RST, LOW);
  pinMode(TP_PWR, OUTPUT); digitalWrite(TP_PWR, LOW); delay(20);
  digitalWrite(TP_RST, HIGH); delay(55);          // GT911 datasheet: INT stays low >= 50 ms after RST rises
  pinMode(TP_INT, INPUT); delay(60);
}
// Touch diagnostics: counters shown in the "alive" line, and a register dump at boot.
static struct { uint32_t ok, fail, ready, points, intLow, recovers; uint8_t lastSt; } g_td;
static void touchDump(const char* when) {
  uint8_t cmd = 0xEE, cfg[186] = {0};
  bool a = i2cRead(TP_ADDR, 0x8040, true, &cmd, 1);
  bool b = i2cRead(TP_ADDR, 0x8047, true, cfg, 93) && i2cRead(TP_ADDR, 0x8047 + 93, true, cfg + 93, 93);   // 0x8047..0x8100
  uint8_t sum = 0; for (int i = 0; i < 184; i++) sum += cfg[i]; sum = (uint8_t)(~sum + 1);
  hal::log("touch %s: cmd %s0x%02X, config %s v%d %dx%d max %d sw1 0x%02X sw2 0x%02X, checksum %s (0x%02X vs 0x%02X), INT %d",
           when, a ? "" : "?", cmd, b ? "read" : "UNREADABLE", cfg[0], cfg[1] | cfg[2] << 8, cfg[3] | cfg[4] << 8, cfg[5], cfg[6], cfg[7],
           sum == cfg[184] ? "ok" : "BAD", cfg[184], sum, digitalRead(TP_INT));
}
static void touchRecover(const char* why) {
  std::lock_guard<std::recursive_mutex> lk(g_i2c);
  Wire.end();
  bool stuck = i2cRecover();
  digitalWrite(TP_PWR, HIGH); delay(30);          // power-cycle the touch controller
  touchPower();
  i2cStart();
  uint8_t id[4] = {0}; bool ok = i2cRead(TP_ADDR, 0x8140, true, id, 4);
  hal::log("touch: recovered (%s; bus was %s); controller %s", why, stuck ? "stuck" : "idle", ok ? "answers" : "still silent");
  g_td.recovers++; i2cWrite16(TP_ADDR, 0x8040, 0); touchDump("after recovery");
}
static void touchPoll() {
  static uint32_t last = 0, failSince = 0, lastRecover = 0; if (millis() - last < 12) return; last = millis();
  uint8_t st, p[8];
  if (!digitalRead(TP_INT)) g_td.intLow++;
  if (!i2cRead(TP_ADDR, 0x814E, true, &st, 1)) {
    g_td.fail++;
    if (!failSince) failSince = millis();
    if (millis() - failSince > 1000 && millis() - lastRecover > 5000) { lastRecover = millis(); failSince = 0; touchRecover("no answer for 1 s"); }
    return;
  }
  failSince = 0; g_td.ok++; g_td.lastSt = st;
  // Health check every 10 s: the controller can keep answering while its firmware has wandered off (garbage IDs).
  static uint32_t lastCheck = 0;
  if (!g_touchDown && millis() - lastCheck > 10000) {
    lastCheck = millis(); uint8_t id[3] = {0};
    if (i2cRead(TP_ADDR, 0x8140, true, id, 3) && !(id[0] == '9' && id[1] == '1' && id[2] == '1') && millis() - lastRecover > 5000) {
      lastRecover = millis(); touchRecover("bad ID"); return;
    }
  }
  if (!(st & 0x80)) return;
  int n = st & 0x0F; g_td.ready++; if (n) g_td.points++;
  if (n > 0) i2cRead(TP_ADDR, 0x814F, true, p, 8);
  i2cWrite16(TP_ADDR, 0x814E, 0);
  RawInput r; r.t = millis();
  bool home = st & 0x10;
  if (home != g_homeDown) { g_homeDown = home; r.kind = home ? RawInput::BtnDown : RawInput::BtnUp; r.btn = Btn::Back; g_in.push_back(r); }
  if (n > 0) {
    // GT911 reports portrait coordinates (x 0..479, y 0..799) like our framebuffer. Flips are set at bring-up.
    int x = p[1] | (p[2] << 8), y = p[3] | (p[4] << 8);
    if (!g_touchDown) hal::log("touch down %d,%d", x, y);
    r.x = x; r.y = y; r.kind = g_touchDown ? RawInput::TouchMove : RawInput::TouchDown; g_touchDown = true; g_in.push_back(r);
  } else if (g_touchDown) { g_touchDown = false; hal::log("touch up"); r.kind = RawInput::TouchUp; if (!g_in.empty()) { r.x = g_in.back().x; r.y = g_in.back().y; } g_in.push_back(r); }
}
// ---------------- buttons ----------------
static Btn g_btn = Btn::None;
static bool pressed(int pin) { return pin >= 0 && digitalRead(pin) == (BTN_ACTIVE_LOW ? LOW : HIGH); }
static void buttonsPoll() {
  static uint32_t last = 0; if (millis() - last < 20) return; last = millis();
  // X4 Pro: Prev -> Up, Next -> Down (page turns), Power -> sleep. Home (Back) comes from the touch controller.
  Btn b = Btn::None;
  if (pressed(BTN_POWER)) b = Btn::Power;
  else if (pressed(BTN_NEXT)) b = Btn::Down;
  else if (pressed(BTN_PREV)) b = Btn::Up;
  if (b != g_btn) {
    hal::log("button %d -> %d", (int)g_btn, (int)b);
    RawInput r; r.t = millis();
    if (g_btn != Btn::None) { r.kind = RawInput::BtnUp; r.btn = g_btn; g_in.push_back(r); }
    if (b != Btn::None) { r.kind = RawInput::BtnDown; r.btn = b; g_in.push_back(r); }
    g_btn = b;
  }
}

namespace hal {
void init() {
  for (int p : {PWR_RAIL, EPD_RST, SD_PWR, TP_PWR}) gpio_hold_dis((gpio_num_t)p);   // released after a deep-sleep wake
  gpio_deep_sleep_hold_dis();
  pinMode(PWR_RAIL, OUTPUT); digitalWrite(PWR_RAIL, HIGH); delay(10);    // peripheral power first
  Serial.begin(115200);
  { uint32_t t = millis(); while (!Serial && millis() - t < 2000) delay(10); }   // give the monitor a moment to attach
  log("boot: inky build %s (%s), reset reason %d, wake cause %d", INKY_BUILD[0] ? INKY_BUILD : "local", __DATE__ " " __TIME__, (int)esp_reset_reason(), (int)esp_sleep_get_wakeup_cause());
  pinMode(EPD_CS, OUTPUT); pinMode(EPD_DC, OUTPUT); pinMode(EPD_RST, OUTPUT); pinMode(EPD_BUSY, INPUT);
  digitalWrite(EPD_CS, HIGH);
  epdSpi.begin(EPD_SCK, -1, EPD_MOSI, EPD_CS); epdSpi.beginTransaction(SPISettings(EPD_SPI_HZ, MSBFIRST, SPI_MODE0));
  log("boot: spi up");
  touchPower();
  if (i2cRecover()) log("boot: I2C bus was stuck, recovered");
  i2cStart();
  { uint8_t t[7]; auto bcd = [](uint8_t v) { return (v >> 4) * 10 + (v & 15); };
    if (i2cRead(RTC_ADDR, 0x02, false, t, 7) && !(t[0] & 0x80)) {
      struct tm tm = {}; tm.tm_sec = bcd(t[0] & 0x7F); tm.tm_min = bcd(t[1] & 0x7F); tm.tm_hour = bcd(t[2] & 0x3F);
      tm.tm_mday = bcd(t[3] & 0x3F); tm.tm_mon = bcd(t[5] & 0x1F) - 1; tm.tm_year = 100 + bcd(t[6]);
      struct timeval tv = {mktime(&tm), 0}; settimeofday(&tv, nullptr);
    } }
  { uint8_t id[4] = {0}; bool ok = i2cRead(TP_ADDR, 0x8140, true, id, 4); log("boot: i2c up, rtc set, touch %s %c%c%c", ok ? "ok" : "NO ANSWER", id[0], id[1], id[2]);
    if (ok) { i2cWrite16(TP_ADDR, 0x8040, 0); touchDump("at boot"); } }
  for (int p : {BTN_POWER, BTN_NEXT, BTN_PREV}) if (p >= 0) pinMode(p, INPUT);   // external pull-ups on the board
  log("boot: buttons power=%d next=%d prev=%d (1 = released)", digitalRead(BTN_POWER), digitalRead(BTN_NEXT), digitalRead(BTN_PREV));
  ledcAttach(FL_WARM_PIN, FL_PWM_HZ, FL_PWM_BITS); ledcAttach(FL_COOL_PIN, FL_PWM_HZ, FL_PWM_BITS);
  ledcWrite(FL_WARM_PIN, 0); ledcWrite(FL_COOL_PIN, 0);
  // SD: power-cycle the slot for each attempt, 1-bit SDMMC
  pinMode(SD_PWR, OUTPUT); bool sd = false;
  SD_MMC.setPins(SD_CLK, SD_CMD, SD_D0);
  for (int i = 0; i < 3 && !sd; i++) {
    digitalWrite(SD_PWR, HIGH); delay(50); digitalWrite(SD_PWR, LOW); delay(50);
    sd = SD_MMC.begin("/sd", true, false, SD_KHZ);
  }
  log(sd ? "boot: SD mounted, %u MB" : "boot: SD mount FAILED", sd ? (unsigned)(SD_MMC.cardSize() >> 20) : 0u);
  g_ctl = epdDetect();   // after the SD mount: reads the optional "epd=ssd|uc" override from settings
  log("boot: display controller %s (BUSY reads %d)", g_ctl == Ctl::Ssd ? "SSD1677" : "UC81xx", digitalRead(EPD_BUSY));
  log("inky up. display %s, PSRAM %u KB free", g_ctl == Ctl::Ssd ? "SSD1677" : "UC81xx", (unsigned)(heap_caps_get_free_size(MALLOC_CAP_SPIRAM) / 1024));
}
uint32_t millis() { return ::millis(); }
void delayMs(uint32_t ms) { ::delay(ms); }
void* bigAlloc(size_t n) { void* p = heap_caps_calloc(1, n, MALLOC_CAP_SPIRAM); return p ? p : calloc(1, n); }
void bigFree(void* p) { free(p); }
std::string touchDiag() {
  char b[120]; snprintf(b, sizeof b, "touch reads %u ok/%u fail, ready %u, points %u, INT low %u, st 0x%02X, recovers %u",
                        g_td.ok, g_td.fail, g_td.ready, g_td.points, g_td.intLow, g_td.lastSt, g_td.recovers);
  return b;
}
bool pollInput(RawInput& ev) { touchPoll(); buttonsPoll(); if (g_in.empty()) return false; ev = g_in.front(); g_in.pop_front(); return true; }
void frontlight(int level, int warmth) {
  // perceptual curve: level^3 gives very fine steps at the dim end (1% ~ 1/16384 duty)
  float l = level / 100.f; uint32_t full = (1u << FL_PWM_BITS) - 1; uint32_t d = (uint32_t)(l * l * l * full);
  if (level > 0 && d < 1) d = 1;
  ledcWrite(FL_WARM_PIN, d * warmth / 100); ledcWrite(FL_COOL_PIN, d * (100 - warmth) / 100);
}
int batteryPercent() {
  // CW2017: register 0x04 = state of charge in whole percent
  static int cached = -1; static uint32_t at = 0;
  if (cached < 0 || millis() - at > 30000) { uint8_t soc; at = millis(); if (i2cRead(GAUGE_ADDR, 0x04, false, &soc, 1) && soc <= 100) cached = soc; }
  return cached < 0 ? 100 : cached;
}
void deepSleep() {
  log("deep sleep requested");
#if !BOARD_VERIFIED
  log("deep sleep skipped: board.h not verified (BOARD_VERIFIED 0)"); return;
#endif
  WiFi.mode(WIFI_OFF);
  hal::frontlight(0, 0); displaySleep();
  // keep the panel out of reset; switch the SD and touch rails off (active low) and hold the levels through sleep
  for (int p : {PWR_RAIL, EPD_RST, SD_PWR, TP_PWR}) { pinMode(p, OUTPUT); digitalWrite(p, HIGH); gpio_hold_en((gpio_num_t)p); }
  gpio_deep_sleep_hold_en();
  esp_sleep_enable_ext0_wakeup((gpio_num_t)BTN_POWER, 0);
  while (digitalRead(BTN_POWER) == LOW) delay(10);
  esp_deep_sleep_start();
}
const char* fsRoot() { return "/sd"; }
bool wifiConnect(const char* ssid, const char* pass, uint32_t timeoutMs) {
  if (WiFi.status() == WL_CONNECTED) return true;
  WiFi.mode(WIFI_STA); WiFi.begin(ssid, pass);
  uint32_t t = ::millis(); while (WiFi.status() != WL_CONNECTED && ::millis() - t < timeoutMs) delay(100);
  if (WiFi.status() == WL_CONNECTED) { configTime(0, 0, "pool.ntp.org", "time.google.com"); return true; }
  return false;
}
bool wifiStartAP(const char* ssid) { WiFi.mode(WIFI_AP); return WiFi.softAP(ssid); }
void wifiOff() { WiFi.disconnect(true); WiFi.mode(WIFI_OFF); }
bool wifiUp() { return WiFi.status() == WL_CONNECTED; }
std::string ipAddress() { return (WiFi.getMode() == WIFI_AP ? WiFi.softAPIP() : WiFi.localIP()).toString().c_str(); }
void mdnsAdvertise(const char* host, uint16_t port) { if (MDNS.begin(host)) { MDNS.addService("inky", "tcp", port); MDNS.addService("http", "tcp", port); } }
int httpGet(const std::string& url, std::string& out, size_t maxBytes) {
  WiFiClientSecure tls; tls.setInsecure();   // TODO: use the Mozilla CA bundle (CONFIG_MBEDTLS_CERTIFICATE_BUNDLE)
  WiFiClient plain; HTTPClient http; http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS); http.setTimeout(15000);
  http.setUserAgent("inky/0.1 (e-ink reader)");
  bool ok = url.rfind("https", 0) == 0 ? http.begin(tls, url.c_str()) : http.begin(plain, url.c_str());
  if (!ok) return -1;
  int code = http.GET(); out.clear();
  if (code > 0) {
    WiFiClient* s = http.getStreamPtr(); int len = http.getSize(); uint8_t b[2048]; uint32_t t = ::millis();
    while (http.connected() && (len < 0 || (int)out.size() < len) && out.size() < maxBytes && ::millis() - t < 20000) {
      size_t a = s->available(); if (!a) { delay(2); continue; }
      int n = s->readBytes(b, a > sizeof b ? sizeof b : a); out.append((char*)b, n);
    }
  }
  http.end(); return code;
}
void log(const char* fmt, ...) { char b[512]; va_list a; va_start(a, fmt); vsnprintf(b, sizeof b, fmt, a); va_end(a); Serial.println(b); g_log.add(b); }
std::string logTail() { return g_log.get(); }
void prepareThread(size_t stack, int core) { esp_pthread_cfg_t c = esp_pthread_get_default_config(); c.stack_size = stack; c.pin_to_core = core; c.prio = 5; c.inherit_cfg = false; esp_pthread_set_cfg(&c); }
bool netEnsure() {
  if (wifiUp()) return true;
  std::string ssid = inkyCfg("ssid"), pass = inkyCfg("pass");
  return !ssid.empty() && wifiConnect(ssid.c_str(), pass.c_str(), 12000);
}
}
#endif
