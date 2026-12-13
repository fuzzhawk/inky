// X4 Pro HAL (Arduino-ESP32 on ESP32-S3R8). Display/touch/buttons follow board.h; see docs/BRINGUP.md.
#ifndef INKY_SIM
#include "../hal.h"
#include "../logbuf.h"
#include "board.h"
#include <Arduino.h>
#include <SPI.h>
#include <Wire.h>
#include <SD.h>
#include <SD_MMC.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ESPmDNS.h>
#include <esp_pthread.h>
#include <esp_sleep.h>
#include <esp_heap_caps.h>
#include <time.h>
#include <stdarg.h>
#include <deque>
#include <string.h>

std::string inkyCfg(const char* k);   // main_esp32.cpp
static LogBuf g_log;
static SPIClass epdSpi(HSPI);
static uint8_t g_rot[800 / 8 * 480];      // panel-native buffer (landscape)
static bool g_epdAsleep = true, g_haveOld = false;
static std::deque<RawInput> g_in;

// ---------------- SSD1677 ----------------
static void epdWait(uint32_t timeout = 5000) { uint32_t t = millis(); while (digitalRead(EPD_BUSY) == HIGH && millis() - t < timeout) delay(1); }
static void epdCmd(uint8_t c) { digitalWrite(EPD_DC, LOW); digitalWrite(EPD_CS, LOW); epdSpi.transfer(c); digitalWrite(EPD_CS, HIGH); }
static void epdData(const uint8_t* d, size_t n) { digitalWrite(EPD_DC, HIGH); digitalWrite(EPD_CS, LOW); epdSpi.writeBytes(d, n); digitalWrite(EPD_CS, HIGH); }
static void epdData1(uint8_t b) { epdData(&b, 1); }
static void epdInit() {
  digitalWrite(EPD_RST, LOW); delay(10); digitalWrite(EPD_RST, HIGH); delay(10);
  epdCmd(0x12); epdWait();                                   // SW reset
  epdCmd(0x18); epdData1(0x80);                              // internal temperature sensor
  epdCmd(0x0C); { uint8_t d[] = {0xAE, 0xC7, 0xC3, 0xC0, 0x40}; epdData(d, 5); }  // booster soft start
  epdCmd(0x01); { uint8_t d[] = {(480 - 1) & 0xFF, (480 - 1) >> 8, 0x02}; epdData(d, 3); } // gates
  epdCmd(0x3C); epdData1(0x01);                              // border
  epdCmd(0x11); epdData1(0x03);                              // X+, Y+
  g_epdAsleep = false;
}
static void epdWindow() {
  epdCmd(0x44); { uint8_t d[] = {0, 0, (800 - 1) & 0xFF, (800 - 1) >> 8}; epdData(d, 4); }
  epdCmd(0x45); { uint8_t d[] = {0, 0, (480 - 1) & 0xFF, (480 - 1) >> 8}; epdData(d, 4); }
  epdCmd(0x4E); { uint8_t d[] = {0, 0}; epdData(d, 2); }
  epdCmd(0x4F); { uint8_t d[] = {0, 0}; epdData(d, 2); }
}
// portrait 480x800 (1 = black) -> panel 800x480 (1 = white). Orientation may need flipping on real hardware.
static void rotate(const uint8_t* src) {
  memset(g_rot, 0xFF, sizeof g_rot);
  for (int py = 0; py < 800; py++) {
    const uint8_t* row = src + py * 60;
    for (int bx = 0; bx < 60; bx++) {
      uint8_t b = row[bx]; if (!b) continue;
      for (int k = 0; k < 8; k++) if (b & (0x80 >> k)) {
        int px = bx * 8 + k; int X = py, Y = 479 - px;
        g_rot[Y * 100 + (X >> 3)] &= ~(0x80 >> (X & 7));
      }
    }
  }
}
namespace hal {
void displayPush(const uint8_t* buf, Refresh m) {
  if (g_epdAsleep) { epdInit(); g_haveOld = false; }
  rotate(buf);
  if (m != Refresh::Full && !g_haveOld) m = Refresh::Full;
  if (m == Refresh::Fast) { epdCmd(0x1A); { uint8_t d[] = {0x6E, 0x00}; epdData(d, 2); } }   // pretend hot panel -> shortest OTP waveform (EXPERIMENTAL)
  else { epdCmd(0x18); epdData1(0x80); }
  epdWindow(); epdCmd(0x24); epdData(g_rot, sizeof g_rot);
  if (m == Refresh::Full) { epdWindow(); epdCmd(0x26); epdData(g_rot, sizeof g_rot); }
  epdCmd(0x22); epdData1(m == Refresh::Full ? 0xF7 : m == Refresh::Partial ? 0xFC : 0xDC);  // FC/DC: differential (mode 2) update
  epdCmd(0x20); epdWait(m == Refresh::Full ? 6000 : 3000);
  epdWindow(); epdCmd(0x26); epdData(g_rot, sizeof g_rot);   // remember as "old" image for next differential update
  g_haveOld = true;
}
void displaySleep() { epdCmd(0x10); epdData1(0x01); g_epdAsleep = true; }
}

// ---------------- touch (GT911-style) ----------------
static bool g_touchDown = false;
static void touchPoll() {
  static uint32_t last = 0; if (millis() - last < 12) return; last = millis();
  Wire.beginTransmission(TP_ADDR); Wire.write(0x81); Wire.write(0x4E); if (Wire.endTransmission() != 0) return;
  Wire.requestFrom(TP_ADDR, 8); if (Wire.available() < 8) return;
  uint8_t st = Wire.read(); uint8_t p[7]; for (int i = 0; i < 7; i++) p[i] = Wire.read();
  if (!(st & 0x80)) return;
  int n = st & 0x0F;
  Wire.beginTransmission(TP_ADDR); Wire.write(0x81); Wire.write(0x4E); Wire.write(0); Wire.endTransmission();
  RawInput r; r.t = millis();
  if (n > 0) {
    int x = p[1] | (p[2] << 8), y = p[3] | (p[4] << 8);
    // TODO(bring-up): map controller coordinates to portrait 480x800 (may need swap/flip)
    r.x = x; r.y = y; r.kind = g_touchDown ? RawInput::TouchMove : RawInput::TouchDown; g_touchDown = true; g_in.push_back(r);
  } else if (g_touchDown) { g_touchDown = false; r.kind = RawInput::TouchUp; if (!g_in.empty()) { r.x = g_in.back().x; r.y = g_in.back().y; } g_in.push_back(r); }
}
// ---------------- buttons ----------------
static Btn g_btn = Btn::None;
static bool pressed(int pin) { return pin >= 0 && digitalRead(pin) == (BTN_ACTIVE_LOW ? LOW : HIGH); }
static void buttonsPoll() {
  static uint32_t last = 0; if (millis() - last < 20) return; last = millis();
  // X4 Pro: Prev -> Up, Next -> Down (page turns), Home -> Back (leave app), Power -> sleep
  Btn b = Btn::None;
  if (pressed(BTN_POWER)) b = Btn::Power;
  else if (pressed(BTN_NEXT)) b = Btn::Down;
  else if (pressed(BTN_PREV)) b = Btn::Up;
  else if (pressed(BTN_HOME)) b = Btn::Back;
  if (b != g_btn) {
    RawInput r; r.t = millis();
    if (g_btn != Btn::None) { r.kind = RawInput::BtnUp; r.btn = g_btn; g_in.push_back(r); }
    if (b != Btn::None) { r.kind = RawInput::BtnDown; r.btn = b; g_in.push_back(r); }
    g_btn = b;
  }
}

namespace hal {
void init() {
  Serial.begin(115200);
  pinMode(EPD_CS, OUTPUT); pinMode(EPD_DC, OUTPUT); pinMode(EPD_RST, OUTPUT); pinMode(EPD_BUSY, INPUT);
  digitalWrite(EPD_CS, HIGH);
  epdSpi.begin(EPD_SCK, -1, EPD_MOSI, EPD_CS); epdSpi.beginTransaction(SPISettings(EPD_SPI_HZ, MSBFIRST, SPI_MODE0));
  pinMode(TP_RST, OUTPUT); digitalWrite(TP_RST, LOW); delay(5); digitalWrite(TP_RST, HIGH); delay(50);
  Wire.begin(TP_SDA, TP_SCL, 400000);
  for (int p : {BTN_POWER, BTN_NEXT, BTN_PREV, BTN_HOME}) if (p >= 0) pinMode(p, INPUT);   // external pull-ups on the board
  ledcAttach(FL_WARM_PIN, 20000, FL_PWM_BITS); ledcAttach(FL_COOL_PIN, 20000, FL_PWM_BITS);
#if SD_USE_MMC
  if (!SD_MMC.begin("/sd")) log("SD_MMC mount failed");
#else
  static SPIClass sdSpi(FSPI); sdSpi.begin(SD_SCK, SD_MISO, SD_MOSI, SD_CS);
  if (!SD.begin(SD_CS, sdSpi, 25000000, "/sd")) log("SD mount failed");
#endif
  log("inky up. PSRAM %u KB free", (unsigned)(heap_caps_get_free_size(MALLOC_CAP_SPIRAM) / 1024));
}
uint32_t millis() { return ::millis(); }
void delayMs(uint32_t ms) { ::delay(ms); }
void* bigAlloc(size_t n) { void* p = heap_caps_calloc(1, n, MALLOC_CAP_SPIRAM); return p ? p : calloc(1, n); }
void bigFree(void* p) { free(p); }
bool pollInput(RawInput& ev) { touchPoll(); buttonsPoll(); if (g_in.empty()) return false; ev = g_in.front(); g_in.pop_front(); return true; }
void frontlight(int level, int warmth) {
  // perceptual curve: level^3 gives very fine steps at the dim end (1% ~ 1/16384 duty)
  float l = level / 100.f; uint32_t full = (1u << FL_PWM_BITS) - 1; uint32_t d = (uint32_t)(l * l * l * full);
  ledcWrite(FL_WARM_PIN, d * warmth / 100); ledcWrite(FL_COOL_PIN, d * (100 - warmth) / 100);
}
int batteryPercent() {
  float v = analogReadMilliVolts(BAT_ADC_PIN) * BAT_DIVIDER / 1000.f;
  int p = (int)((v - 3.4f) / (4.15f - 3.4f) * 100); return p < 0 ? 0 : p > 100 ? 100 : p;
}
void deepSleep() {
#if !BOARD_VERIFIED
  log("deep sleep skipped: board.h not verified (BOARD_VERIFIED 0)"); return;
#endif
  WiFi.mode(WIFI_OFF);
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
