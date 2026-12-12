// Desktop simulator HAL: virtual clock, scripted input, PNG screenshots, curl for HTTP.
#ifdef INKY_SIM
#include "../hal.h"
#include "../logbuf.h"
#include "sim.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <string.h>
#include <deque>
#include <zlib.h>

static uint32_t g_now = 0;
static std::deque<RawInput> g_q;
static uint8_t g_panel[SCREEN_W / 8 * SCREEN_H];
static LogBuf g_log;
SimStats g_simStats;

namespace hal {
void init() {}
uint32_t millis() { return g_now; }
void delayMs(uint32_t ms) { g_now += ms; }
void* bigAlloc(size_t n) { return calloc(1, n); }
void bigFree(void* p) { free(p); }
void displayPush(const uint8_t* buf, Refresh m) {
  memcpy(g_panel, buf, sizeof g_panel);
  // modelled latencies (SSD1677-class guesses; replace with numbers measured by the Lab app)
  uint32_t cost = m == Refresh::Full ? 1600 : m == Refresh::Partial ? 420 : 130;
  g_now += cost; g_simStats.pushes[(int)m]++;
}
void displaySleep() {}
bool pollInput(RawInput& ev) {
  if (g_q.empty() || g_q.front().t > g_now) return false;
  ev = g_q.front(); g_q.pop_front(); return true;
}
void frontlight(int, int) {}
int batteryPercent() { return 87; }
void deepSleep() { log("deep sleep"); }
const char* fsRoot() { static std::string r = getenv("INKY_SD") ? getenv("INKY_SD") : "./sdcard"; return r.c_str(); }
static bool g_wifi = false;
bool wifiConnect(const char*, const char*, uint32_t) { g_wifi = true; return true; }
bool wifiStartAP(const char*) { g_wifi = true; return true; }
void wifiOff() { g_wifi = false; }
bool wifiUp() { return g_wifi; }
std::string ipAddress() { return "127.0.0.1"; }
void mdnsAdvertise(const char*, uint16_t) {}
int httpGet(const std::string& url, std::string& out, size_t maxBytes) {
  if (getenv("INKY_OFFLINE")) return -1;
  std::string q; for (char c : url) { if (c == '\'') q += "%27"; else q += c; }
  std::string cmd = "curl -sL --compressed --max-time 20 -A 'inky/0.1' -w '\\n%{http_code}' '" + q + "'";
  FILE* p = popen(cmd.c_str(), "r"); if (!p) return -1;
  out.clear(); char b[8192]; size_t n;
  while ((n = fread(b, 1, sizeof b, p)) > 0) out.append(b, n);
  pclose(p);
  size_t nl = out.find_last_of('\n'); if (nl == std::string::npos) return -1;
  int code = atoi(out.c_str() + nl + 1); out.resize(nl);
  if (out.size() > maxBytes) out.resize(maxBytes);
  if (!code && url.compare(0, 7, "file://") == 0 && !out.empty()) return 200;  // curl reports 000 for file://
  return code ? code : -1;
}
void log(const char* fmt, ...) {
  char b[512]; va_list a; va_start(a, fmt); vsnprintf(b, sizeof b, fmt, a); va_end(a);
  fprintf(stderr, "[%7u] %s\n", g_now, b); g_log.add(b);
}
std::string logTail() { return g_log.get(); }
}

void simQueue(RawInput r) { g_q.push_back(r); }
uint32_t simNow() { return g_now; }

static void crcPut(std::string& out, const char* type, const std::string& data) {
  uint32_t n = data.size(); unsigned char l[4] = {(unsigned char)(n >> 24), (unsigned char)(n >> 16), (unsigned char)(n >> 8), (unsigned char)n};
  out.append((char*)l, 4); std::string td = std::string(type) + data; out += td;
  uint32_t c = crc32(0, (const Bytef*)td.data(), td.size());
  unsigned char cb[4] = {(unsigned char)(c >> 24), (unsigned char)(c >> 16), (unsigned char)(c >> 8), (unsigned char)c}; out.append((char*)cb, 4);
}
bool simScreenshot(const char* path) {
  std::string raw;
  for (int y = 0; y < SCREEN_H; y++) {
    raw += '\0';
    for (int x = 0; x < SCREEN_W / 8; x++) raw += (char)~g_panel[y * SCREEN_W / 8 + x]; // PNG 1-bit: 1 = white
  }
  uLongf cl = compressBound(raw.size()); std::string comp(cl, '\0');
  compress2((Bytef*)&comp[0], &cl, (const Bytef*)raw.data(), raw.size(), 9); comp.resize(cl);
  std::string png = "\x89PNG\r\n\x1a\n";
  unsigned char ih[13] = {0, 0, (unsigned char)(SCREEN_W >> 8), (unsigned char)SCREEN_W, 0, 0, (unsigned char)(SCREEN_H >> 8), (unsigned char)SCREEN_H, 1, 0, 0, 0, 0};
  crcPut(png, "IHDR", std::string((char*)ih, 13)); crcPut(png, "IDAT", comp); crcPut(png, "IEND", "");
  FILE* f = fopen(path, "wb"); if (!f) return false; fwrite(png.data(), 1, png.size(), f); fclose(f); return true;
}
#endif
#ifdef INKY_SIM
namespace hal {
void prepareThread(size_t, int) {}
bool netEnsure() { if (!g_wifi) g_wifi = true; return g_wifi; }
}
#endif
