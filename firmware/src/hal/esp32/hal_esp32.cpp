// X4 Pro HAL (Arduino-ESP32 3.x on ESP32-S3R8). Pins in board.h; bring-up history in docs/BRINGUP.md.
#ifndef INKY_SIM
#include "../hal.h"
#include "../panel.h"
#include "../../core/log.h"
#include "board.h"
#include "gray_lut.h"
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
#include <esp_task_wdt.h>
#include <esp_heap_caps.h>
#include <esp_attr.h>
#include <esp_ota_ops.h>
#include <esp_partition.h>
#include <Preferences.h>
#include <time.h>
#include <sys/time.h>
#include <deque>
#include <vector>
#include <mutex>
#include <string.h>
#ifndef INKY_BUILD
#define INKY_BUILD ""
#endif

static SPIClass epdSpi(HSPI);
static uint8_t g_p1[800 / 8 * 480], g_p2[800 / 8 * 480];   // panel-native planes (landscape, 1 = white)
static bool g_epdAsleep = true, g_haveOld = false, g_sd = false, g_ap = false;
static std::deque<RawInput> g_in;
RTC_NOINIT_ATTR static Persist g_persist;

// ---------------- e-paper: UC8279, as wired on the X4 Pro ----------------
// Following the FreeInk SDK's Uc8279X4Driver: the controller is set to 800x600 and the 480 visible gate rows start
// at row 120; 0xE1 0x02 sets the gate-scan order. 1 = white in both RAM planes.
static uint32_t g_lastBusyMs = 0;
static bool busyNow() { return digitalRead(EPD_BUSY) == LOW; }   // BUSY_N
static void epdWait(uint32_t timeout = 10000) {
  uint32_t t = millis(); delay(1); while (busyNow() && millis() - t < timeout) { delay(1); if (((millis() - t) & 1023) == 0) esp_task_wdt_reset(); }
  g_lastBusyMs = millis() - t;
  if (g_lastBusyMs >= timeout) LOGE("epd", "BUSY timeout after %u ms (BUSY pin reads %d)", (unsigned)g_lastBusyMs, digitalRead(EPD_BUSY));
}
static void epdCmd(uint8_t c) { digitalWrite(EPD_DC, LOW); digitalWrite(EPD_CS, LOW); epdSpi.transfer(c); digitalWrite(EPD_CS, HIGH); }
static void epdData(const uint8_t* d, size_t n) { digitalWrite(EPD_DC, HIGH); digitalWrite(EPD_CS, LOW); epdSpi.writeBytes(d, n); digitalWrite(EPD_CS, HIGH); }
static void epdData1(uint8_t b) { epdData(&b, 1); }
static void ucData(std::initializer_list<uint8_t> d) { for (uint8_t b : d) epdData1(b); }
static void epdReset() { digitalWrite(EPD_RST, HIGH); delay(10); digitalWrite(EPD_RST, LOW); delay(10); digitalWrite(EPD_RST, HIGH); delay(10); }
static bool g_ucOn = false;
static uint8_t kWhiteRow[100];
static void ucInit() {
  epdReset(); delay(50);
  epdCmd(0x00); ucData({0x37, 0x48});                 // panel setting
  epdCmd(0x61); ucData({0x03, 0x20, 0x02, 0x58});     // 800 x 600
  epdCmd(0x65); ucData({0x00, 0x00, 0x00, 0x00});     // gate/source start
  epdCmd(0x03); epdData1(0x00);                       // power off sequence
  epdCmd(0x30); epdData1(0x09);                       // PLL
  epdCmd(0xE1); epdData1(0x02);                       // gate scan order
  g_ucOn = false; g_epdAsleep = false;
}
static void ucPowerOn() { if (g_ucOn) return; epdCmd(0x04); epdWait(); epdCmd(0x82); epdData1(0x14); g_ucOn = true; }
static void ucPlane(uint8_t cmd, const uint8_t* img) {   // img: 480 rows x 100 bytes, 1 = white; null = all white
  epdCmd(cmd); digitalWrite(EPD_DC, HIGH); digitalWrite(EPD_CS, LOW);
  for (int r = 0; r < 600; r++) epdSpi.writeBytes(img && r >= 120 ? img + (r - 120) * 100 : kWhiteRow, 100);
  digitalWrite(EPD_CS, HIGH);
}
// portrait 480x800, 8 bits/px -> panel planes. Panel column 0 is the top of the portrait screen and panel row 0 its
// right edge (confirmed by the probe's test pattern): X = py, Y = 479 - px.
static void convert(const uint8_t* src, bool gray) {
  memset(g_p1, 0xFF, sizeof g_p1); if (gray) memset(g_p2, 0xFF, sizeof g_p2);
  for (int py = 0; py < 800; py++) {
    const uint8_t* row = src + py * 480; int xb = py >> 3; uint8_t xm = 0x80 >> (py & 7);
    for (int px = 0; px < 480; px++) {
      uint8_t v = row[px]; if (v == 255) continue;
      int Y = EPD_ROW0_LEFT ? px : 479 - px; size_t at = Y * 100 + xb;
      if (!gray) { if (panel::black(v, px, py)) g_p1[at] &= ~xm; continue; }
      uint8_t lv = panel::level4(v, px, py);          // wire codes (DTM1, DTM2): black 00, dark 01, light 10, white 11
      if (!(lv & 2)) g_p1[at] &= ~xm;
      if (!(lv & 1)) g_p2[at] &= ~xm;
    }
  }
}
static void grayRefresh() {
  ucPlane(0x10, g_p1); ucPlane(0x13, g_p2);
  epdCmd(0x00); ucData({0x37, 0x48});                 // REG=1: external LUTs
  for (int i = 0; i < 5; i++) { epdCmd(graylut::kReg[i]); epdData(graylut::kBank.data[i], graylut::LEN); }
  epdCmd(0x50); epdData1(0x97);
  ucPowerOn();
  epdCmd(0x00); ucData({0x37, 0x48});                 // PON reloads MTP settings: rewrite PSR before DRF
  epdCmd(0x12); epdWait(15000);
  // leave both planes holding the black/white base (DTM1 = light or white) so the next forced-full refresh starts coherent
  ucPlane(0x10, g_p1); ucPlane(0x13, g_p1);
}
namespace hal {
bool grayCapable() { return true; }
void displayPush(const uint8_t* buf, Refresh m) {
  static int pushes = 0; uint32_t t0 = millis();
  if (g_epdAsleep) { ucInit(); g_haveOld = false; }
  if (m != Refresh::Full && m != Refresh::Gray && !g_haveOld) m = Refresh::Full;
  convert(buf, m == Refresh::Gray);
  uint32_t tc = millis() - t0;
  if (m == Refresh::Gray) grayRefresh();
  else {
    ucPlane(0x13, g_p1);
    if (m == Refresh::Full) {
      ucPlane(0x10, nullptr);                                       // white baseline
      epdCmd(0x50); epdData1(0x97); epdCmd(0xE0); epdData1(0x02); epdCmd(0xE5); epdData1(0x1E);
      ucPowerOn();
      epdCmd(0x00); ucData({0x17, 0x48});                           // REG=0: the panel's own (OTP) waveform
      epdCmd(0x12); epdWait(15000);
    } else {
      // differential update with a fixed "hot" temperature (0x5A), as FreeInk does for fast refresh
      epdCmd(0x50); epdData1(0xD7); epdCmd(0xE0); epdData1(0x02); epdCmd(0xE5); epdData1(0x5A);
      epdCmd(0x03); epdData1(0x00); epdCmd(0xE1); epdData1(0x02);
      ucPowerOn();
      epdCmd(0x91); epdCmd(0x90); ucData({0x00, 0x00, 0x03, 0x1F, 0x00, 0x78, 0x02, 0x57, 0x01});
      epdCmd(0x00); ucData({0x17, 0x48});
      epdCmd(0x12); epdWait(8000);
      epdCmd(0x92);
    }
    ucPlane(0x10, g_p1);                                            // displayed frame becomes "old" for the next update
  }
  g_haveOld = m != Refresh::Gray;
  const char* names[] = {"full", "partial", "fast", "gray"};
  if (pushes++ < 30 || g_lastBusyMs > 5000) LOGD("epd", "%s refresh %u ms (convert %u, panel busy %u)", names[(int)m], (unsigned)(millis() - t0), (unsigned)tc, (unsigned)g_lastBusyMs);
}
void displaySleep() {
  if (g_ucOn) { epdCmd(0x02); epdWait(); } epdCmd(0x07); epdData1(0xA5); g_ucOn = false; g_epdAsleep = true;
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
  LOGI("touch", "%s: cmd %s0x%02X, config %s v%d %dx%d max %d sw1 0x%02X sw2 0x%02X, checksum %s (0x%02X vs 0x%02X), INT %d",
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
  LOGW("touch", "recovered (%s; bus was %s); controller %s", why, stuck ? "stuck" : "idle", ok ? "answers" : "still silent");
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
    if (!g_touchDown) LOGD("touch", "down %d,%d", x, y);
    r.x = x; r.y = y; r.kind = g_touchDown ? RawInput::TouchMove : RawInput::TouchDown; g_touchDown = true; g_in.push_back(r);
  } else if (g_touchDown) { g_touchDown = false; LOGD("touch", "up"); r.kind = RawInput::TouchUp; if (!g_in.empty()) { r.x = g_in.back().x; r.y = g_in.back().y; } g_in.push_back(r); }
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
    LOGD("input", "button %d -> %d", (int)g_btn, (int)b);
    RawInput r; r.t = millis();
    if (g_btn != Btn::None) { r.kind = RawInput::BtnUp; r.btn = g_btn; g_in.push_back(r); }
    if (b != Btn::None) { r.kind = RawInput::BtnDown; r.btn = b; g_in.push_back(r); }
    g_btn = b;
  }
}


namespace hal {
void init() {
  memset(kWhiteRow, 0xFF, sizeof kWhiteRow);
  for (int p : {PWR_RAIL, EPD_RST, SD_PWR, TP_PWR}) gpio_hold_dis((gpio_num_t)p);   // released after a deep-sleep wake
  gpio_deep_sleep_hold_dis();
  pinMode(PWR_RAIL, OUTPUT); digitalWrite(PWR_RAIL, HIGH); delay(10);    // peripheral power first
  Serial.begin(115200);
  { uint32_t t = millis(); while (!Serial && millis() - t < 1500) delay(10); }   // give a monitor a moment to attach
  // task watchdog on the main loop: if it stops for 30 s (a native hang, not a script: scripts have their own
  // 4 s watchdog) the chip resets and the crash report names what it was doing
  esp_task_wdt_config_t wc = {30000, 0, true};
  if (esp_task_wdt_reconfigure(&wc) != ESP_OK) esp_task_wdt_init(&wc);
  esp_task_wdt_add(nullptr);
  LOGI("boot", "inky %s, build %s (%s), wake cause %d", "2.0.0", INKY_BUILD[0] ? INKY_BUILD : "local", __DATE__ " " __TIME__, (int)esp_sleep_get_wakeup_cause());
  pinMode(EPD_CS, OUTPUT); pinMode(EPD_DC, OUTPUT); pinMode(EPD_RST, OUTPUT); pinMode(EPD_BUSY, INPUT);
  digitalWrite(EPD_CS, HIGH);
  epdSpi.begin(EPD_SCK, -1, EPD_MOSI, EPD_CS); epdSpi.beginTransaction(SPISettings(EPD_SPI_HZ, MSBFIRST, SPI_MODE0));
  touchPower();
  if (i2cRecover()) LOGW("boot", "I2C bus was stuck, recovered");
  i2cStart();
  { uint8_t t[7]; auto bcd = [](uint8_t v) { return (v >> 4) * 10 + (v & 15); };
    if (i2cRead(RTC_ADDR, 0x02, false, t, 7) && !(t[0] & 0x80)) {
      struct tm tm = {}; tm.tm_sec = bcd(t[0] & 0x7F); tm.tm_min = bcd(t[1] & 0x7F); tm.tm_hour = bcd(t[2] & 0x3F);
      tm.tm_mday = bcd(t[3] & 0x3F); tm.tm_mon = bcd(t[5] & 0x1F) - 1; tm.tm_year = 100 + bcd(t[6]);
      struct timeval tv = {mktime(&tm), 0}; settimeofday(&tv, nullptr);
    } else LOGW("boot", "clock chip time not valid (set it by connecting to Wi-Fi once)"); }
  { uint8_t id[4] = {0}; bool ok = i2cRead(TP_ADDR, 0x8140, true, id, 4);
    if (ok) { i2cWrite16(TP_ADDR, 0x8040, 0); touchDump("at boot"); } else LOGE("boot", "touch controller not answering"); }
  for (int p : {BTN_POWER, BTN_NEXT, BTN_PREV}) if (p >= 0) pinMode(p, INPUT);   // external pull-ups on the board
  pinMode(CHG_STAT, INPUT_PULLUP);
  ledcAttach(FL_WARM_PIN, FL_PWM_HZ, FL_PWM_BITS); ledcAttach(FL_COOL_PIN, FL_PWM_HZ, FL_PWM_BITS);
  ledcWrite(FL_WARM_PIN, 0); ledcWrite(FL_COOL_PIN, 0);
  pinMode(SD_PWR, OUTPUT);
  SD_MMC.setPins(SD_CLK, SD_CMD, SD_D0);
  for (int i = 0; i < 3 && !g_sd; i++) {   // power-cycle the slot for each attempt, 1-bit SDMMC
    digitalWrite(SD_PWR, HIGH); delay(50); digitalWrite(SD_PWR, LOW); delay(50);
    g_sd = SD_MMC.begin("/sd", true, false, SD_KHZ);
  }
  if (g_sd) LOGI("boot", "SD card %u MB", (unsigned)(SD_MMC.cardSize() >> 20)); else LOGE("boot", "SD card not mounted");
  LOGI("boot", "PSRAM %u KB free, heap %u KB free", (unsigned)(heap_caps_get_free_size(MALLOC_CAP_SPIRAM) / 1024), (unsigned)(heap_caps_get_free_size(MALLOC_CAP_INTERNAL) / 1024));
}
uint32_t millis() { return ::millis(); }
uint32_t cpuMs() { return ::millis(); }
uint32_t random32() { return esp_random(); }
void delayMs(uint32_t ms) { ::delay(ms); }
void* bigAlloc(size_t n) { void* p = heap_caps_calloc(1, n ? n : 1, MALLOC_CAP_SPIRAM); return p ? p : calloc(1, n ? n : 1); }
void* bigRealloc(void* p, size_t n) { void* q = heap_caps_realloc(p, n, MALLOC_CAP_SPIRAM); return q ? q : realloc(p, n); }
void bigFree(void* p) { free(p); }
void feedWatchdog() { esp_task_wdt_reset(); }
std::string touchDiag() {
  char b[120]; snprintf(b, sizeof b, "touch reads %u ok/%u fail, ready %u, points %u, INT low %u, st 0x%02X, recovers %u",
                        g_td.ok, g_td.fail, g_td.ready, g_td.points, g_td.intLow, g_td.lastSt, g_td.recovers);
  return b;
}
bool pollInput(RawInput& ev) { touchPoll(); buttonsPoll(); if (g_in.empty()) return false; ev = g_in.front(); g_in.pop_front(); return true; }
void frontlight(int level, int warmth) {
  // perceptual curve: level^3 gives very fine steps at the dim end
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
bool charging() { return digitalRead(CHG_STAT) == LOW; }   // polarity unconfirmed (docs/BRINGUP.md)
void deepSleep() {
  LOGI("power", "deep sleep");
#if !BOARD_VERIFIED
  LOGW("power", "deep sleep skipped: board.h not verified"); return;
#endif
  WiFi.mode(WIFI_OFF);
  hal::frontlight(0, 0); displaySleep();
  // keep the panel out of reset; switch the SD and touch rails off (active low) and hold the levels through sleep
  for (int p : {PWR_RAIL, EPD_RST, SD_PWR, TP_PWR}) { pinMode(p, OUTPUT); digitalWrite(p, HIGH); gpio_hold_en((gpio_num_t)p); }
  gpio_deep_sleep_hold_en();
  esp_sleep_enable_ext0_wakeup((gpio_num_t)BTN_POWER, 0);
  while (digitalRead(BTN_POWER) == LOW) { delay(10); esp_task_wdt_reset(); }
  esp_deep_sleep_start();
}
void restart() { esp_restart(); }
ResetKind resetKind() {
  switch (esp_reset_reason()) {
    case ESP_RST_POWERON: return ResetKind::PowerOn;
    case ESP_RST_SW: return ResetKind::Software;
    case ESP_RST_DEEPSLEEP: return ResetKind::DeepSleepWake;
    case ESP_RST_PANIC: case ESP_RST_INT_WDT: case ESP_RST_TASK_WDT: case ESP_RST_WDT: return ResetKind::Crash;
    case ESP_RST_BROWNOUT: return ResetKind::Brownout;
    default: return ResetKind::Other;
  }
}
const char* resetReason() {
  switch (esp_reset_reason()) {
    case ESP_RST_POWERON: return "power on"; case ESP_RST_SW: return "software restart"; case ESP_RST_DEEPSLEEP: return "wake from sleep";
    case ESP_RST_PANIC: return "crash (panic/exception)"; case ESP_RST_INT_WDT: return "crash (interrupt watchdog)";
    case ESP_RST_TASK_WDT: return "crash (main loop stopped for 30 s)"; case ESP_RST_WDT: return "crash (watchdog)";
    case ESP_RST_BROWNOUT: return "brownout (battery too low?)"; case ESP_RST_EXT: return "reset button"; case ESP_RST_USB: return "USB reset";
    default: return "unknown";
  }
}
Persist& persist() { return g_persist; }
const char* fsRoot() { return "/sd"; }
bool sdMounted() { return g_sd; }
// store a unix time in the clock chip (BM8563, UTC) so it survives power-off
static bool rtcStore(time_t now) {
  struct tm tm; gmtime_r(&now, &tm); auto b = [](int v) { return (uint8_t)(((v / 10) << 4) | (v % 10)); };
  std::lock_guard<std::recursive_mutex> lk(g_i2c);
  Wire.beginTransmission(RTC_ADDR); Wire.write(0x02);
  Wire.write(b(tm.tm_sec)); Wire.write(b(tm.tm_min)); Wire.write(b(tm.tm_hour)); Wire.write(b(tm.tm_mday)); Wire.write(b(tm.tm_wday));
  Wire.write(b(tm.tm_mon + 1)); Wire.write(b(tm.tm_year % 100));
  return Wire.endTransmission() == 0;
}
static void rtcFromNtp() {
  // after an NTP sync, store the time in the clock chip so it survives power-off
  uint32_t t0 = ::millis(); while (time(nullptr) < 1700000000 && ::millis() - t0 < 4000) delay(100);
  time_t now = time(nullptr); if (now < 1700000000) return;
  if (rtcStore(now)) LOGI("time", "clock set from the network");
}
bool setClock(time_t t) {
  if (t < 1700000000) return false;
  struct timeval tv = {t, 0}; settimeofday(&tv, nullptr);
  return rtcStore(t);
}
bool wifiConnect(const char* ssid, const char* pass, uint32_t timeoutMs) {
  if (WiFi.status() == WL_CONNECTED) return true;
  WiFi.mode(WIFI_STA); WiFi.begin(ssid, pass);
  uint32_t t = ::millis(); while (WiFi.status() != WL_CONNECTED && ::millis() - t < timeoutMs) { delay(100); esp_task_wdt_reset(); }
  if (WiFi.status() != WL_CONNECTED) { LOGW("net", "could not join %s (status %d)", ssid, (int)WiFi.status()); return false; }
  g_ap = false; configTime(0, 0, "pool.ntp.org", "time.google.com"); rtcFromNtp();
  return true;
}
bool wifiStartAP(const char* ssid) { WiFi.mode(WIFI_AP); g_ap = WiFi.softAP(ssid); return g_ap; }
void wifiOff() { WiFi.disconnect(true); WiFi.mode(WIFI_OFF); g_ap = false; }
bool wifiUp() { return WiFi.status() == WL_CONNECTED || g_ap; }
bool wifiAP() { return g_ap; }
std::string ipAddress() { return (WiFi.getMode() == WIFI_AP ? WiFi.softAPIP() : WiFi.localIP()).toString().c_str(); }
void mdnsAdvertise(const char* host, uint16_t port) { if (MDNS.begin(host)) { MDNS.addService("inky", "tcp", port); MDNS.addService("http", "tcp", port); } }
int httpGet(const std::string& url, std::string& out, size_t maxBytes) {
  WiFiClientSecure tls; tls.setInsecure();   // TODO: certificate bundle
  WiFiClient plain; HTTPClient http; http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS); http.setTimeout(15000);
  http.setUserAgent("inky/2 (e-ink reader)");
  bool ok = url.rfind("https", 0) == 0 ? http.begin(tls, url.c_str()) : http.begin(plain, url.c_str());
  if (!ok) return -1;
  int code = http.GET(); out.clear();
  if (code > 0) {
    WiFiClient* s = http.getStreamPtr(); int len = http.getSize(); uint8_t b[2048]; uint32_t t = ::millis();
    while (http.connected() && (len < 0 || (int)out.size() < len) && out.size() < maxBytes && ::millis() - t < 20000) {
      size_t a = s->available(); if (!a) { delay(2); esp_task_wdt_reset(); continue; }
      int n = s->readBytes(b, a > sizeof b ? sizeof b : a); out.append((char*)b, n);
    }
  }
  http.end(); return code;
}
int httpDownload(const std::string& url, const std::string& path, const std::function<bool(long, long)>& progress) {
  WiFiClientSecure tls; tls.setInsecure();
  WiFiClient plain; HTTPClient http; http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS); http.setTimeout(20000);
  http.setUserAgent("inky/3 (e-ink reader)");
  bool ok = url.rfind("https", 0) == 0 ? http.begin(tls, url.c_str()) : http.begin(plain, url.c_str());
  if (!ok) return -1;
  int code = http.GET();
  if (code != 200) { http.end(); return code; }
  std::string tmp = path + ".part"; FILE* f = fopen(tmp.c_str(), "wb");
  if (!f) { http.end(); LOGW("net", "cannot write %s", tmp.c_str()); return -2; }
  WiFiClient* s = http.getStreamPtr(); long len = http.getSize(), got = 0; std::vector<uint8_t> buf(4096); uint8_t* b = buf.data(); uint32_t t = ::millis(); bool good = true;
  while (http.connected() && (len < 0 || got < len) && ::millis() - t < 30000) {
    size_t a = s->available(); if (!a) { delay(2); esp_task_wdt_reset(); continue; }
    int n = s->readBytes(b, a > buf.size() ? buf.size() : a); if (n <= 0) continue;
    if (fwrite(b, 1, n, f) != (size_t)n) { good = false; break; }
    got += n; t = ::millis();
    if (progress && !progress(got, len)) { good = false; break; }
  }
  fclose(f); http.end();
  if (!good || (len >= 0 && got != len)) { ::remove(tmp.c_str()); LOGW("net", "download of %s stopped at %ld of %ld bytes", url.c_str(), got, len); return -3; }
  ::remove(path.c_str()); if (::rename(tmp.c_str(), path.c_str()) != 0) return -2;
  return code;
}

// ---- firmware updates. The trial lives in NVS ("inkyota"): trial=1 after a new image is installed, boots counts
// starts that never reached "confirmed", prev names the slot to go back to. Independent of the bootloader's own
// rollback, which the Arduino build may not enable; when it is enabled, confirming also cancels it.
static esp_ota_handle_t g_ota = 0; static const esp_partition_t* g_otaPart = nullptr; static std::string g_otaNote;
static std::string espErr(const char* what, esp_err_t e) { return std::string(what) + ": " + esp_err_to_name(e); }
bool otaBegin(std::string* err) {
  if (g_ota) { esp_ota_abort(g_ota); g_ota = 0; }
  g_otaPart = esp_ota_get_next_update_partition(nullptr);
  if (!g_otaPart) { *err = "this partition table has no spare firmware slot"; return false; }
  esp_err_t e = esp_ota_begin(g_otaPart, OTA_WITH_SEQUENTIAL_WRITES, &g_ota);
  if (e != ESP_OK) { g_ota = 0; *err = espErr("esp_ota_begin", e); return false; }
  LOGI("ota", "writing new firmware into %s (%u KB slot)", g_otaPart->label, (unsigned)(g_otaPart->size / 1024));
  return true;
}
bool otaWrite(const uint8_t* d, size_t n, std::string* err) {
  if (!g_ota) { *err = "no firmware update in progress"; return false; }
  esp_err_t e = esp_ota_write(g_ota, d, n); if (e != ESP_OK) { *err = espErr("esp_ota_write", e); return false; }
  return true;
}
bool otaEnd(std::string* err) {
  if (!g_ota) { *err = "no firmware update in progress"; return false; }
  esp_err_t e = esp_ota_end(g_ota); g_ota = 0;
  if (e == ESP_ERR_OTA_VALIDATE_FAILED) { *err = "the image failed its checksum: not a complete ESP32-S3 firmware"; return false; }
  if (e != ESP_OK) { *err = espErr("esp_ota_end", e); return false; }
  const esp_partition_t* run = esp_ota_get_running_partition();
  e = esp_ota_set_boot_partition(g_otaPart); if (e != ESP_OK) { *err = espErr("esp_ota_set_boot_partition", e); return false; }
  Preferences p; p.begin("inkyota", false); p.putUChar("trial", 1); p.putUChar("boots", 0); p.putString("prev", run ? run->label : ""); p.end();
  LOGI("ota", "new firmware in %s will start on trial at the next restart (previous: %s)", g_otaPart->label, run ? run->label : "?");
  return true;
}
void otaAbort() { if (g_ota) esp_ota_abort(g_ota); g_ota = 0; }
OtaInfo otaInfo() {
  OtaInfo o; const esp_partition_t* run = esp_ota_get_running_partition(); const esp_partition_t* nx = esp_ota_get_next_update_partition(nullptr);
  if (run) o.running = run->label;
  if (nx) { o.spare = nx->label; o.spareSize = nx->size; esp_app_desc_t d; o.spareValid = esp_ota_get_partition_description(nx, &d) == ESP_OK; }
  Preferences p; p.begin("inkyota", true); if (p.getUChar("trial", 0)) o.trialBoots = p.getUChar("boots", 0); p.end();
  o.note = g_otaNote; return o;
}
void otaBootCheck() {
  Preferences p; if (!p.begin("inkyota", false)) return;
  g_otaNote = p.getString("note", "").c_str(); if (!g_otaNote.empty()) { LOGW("ota", "%s", g_otaNote.c_str()); p.remove("note"); }
  if (p.getUChar("trial", 0)) {
    uint8_t b = p.getUChar("boots", 0); if (resetKind() != ResetKind::DeepSleepWake) b++;
    p.putUChar("boots", b);
    if (b > 3) {
      String prev = p.getString("prev", "");
      const esp_partition_t* pp = esp_partition_find_first(ESP_PARTITION_TYPE_APP, ESP_PARTITION_SUBTYPE_ANY, prev.c_str());
      p.putUChar("trial", 0); p.putString("note", "the new firmware never got going after 3 starts: inky went back to the previous firmware");
      p.end();
      if (pp && esp_ota_set_boot_partition(pp) == ESP_OK) { LOGE("ota", "firmware trial failed 3 times: going back to %s", prev.c_str()); logx::flush(); esp_restart(); }
      LOGE("ota", "firmware trial failed but the previous slot %s can't be booted", prev.c_str()); return;
    }
    LOGW("ota", "new firmware on trial: start %u of 3 (confirmed after a minute of running)", b);
  }
  p.end();
}
void otaConfirm() {
  Preferences p; p.begin("inkyota", false); bool t = p.getUChar("trial", 0); if (t) { p.putUChar("trial", 0); p.putUChar("boots", 0); } p.end();
  esp_ota_mark_app_valid_cancel_rollback();
  if (t) LOGI("ota", "new firmware confirmed: it keeps running from now on");
}
bool otaRollback(std::string* err) {
  const esp_partition_t* nx = esp_ota_get_next_update_partition(nullptr); esp_app_desc_t d;
  if (!nx || esp_ota_get_partition_description(nx, &d) != ESP_OK) { *err = "the other firmware slot holds no firmware"; return false; }
  esp_err_t e = esp_ota_set_boot_partition(nx); if (e != ESP_OK) { *err = espErr("esp_ota_set_boot_partition", e); return false; }
  Preferences p; p.begin("inkyota", false); p.putUChar("trial", 0); p.end();
  LOGW("ota", "going back to the firmware in %s (%s) at the next restart", nx->label, d.version); return true;
}
void prepareThread(size_t stack, int core) { esp_pthread_cfg_t c = esp_pthread_get_default_config(); c.stack_size = stack; c.pin_to_core = core; c.prio = 5; c.inherit_cfg = false; esp_pthread_set_cfg(&c); }
void serialWrite(const char* s) { if (Serial) Serial.print(s); }
bool serialHost() { return (bool)Serial; }
size_t freeHeap() { return heap_caps_get_free_size(MALLOC_CAP_INTERNAL); }
size_t freePsram() { return heap_caps_get_free_size(MALLOC_CAP_SPIRAM); }
}
extern "C" bool verifyRollbackLater() { return true; }   // confirmed by hal::otaConfirm, not at start-up
#endif
