#include <random>
#include <chrono>
// Desktop simulator HAL: virtual clock, scripted input, PNG screenshots of what the panel would show.
#ifdef INKY_SIM
#include "../hal.h"
#include "../panel.h"
#include "sim.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <deque>
#include <mutex>
#include <sys/stat.h>
#include <zlib.h>

static uint32_t g_now = 0;
static std::deque<RawInput> g_q; static std::mutex g_qmu;
static uint8_t g_shown[SCREEN_W * SCREEN_H];      // panel appearance, 8-bit
static Persist g_persist;
static bool g_wifi = false, g_ap = false;
SimStats g_simStats;

namespace hal {
void init() { memset(g_shown, 255, sizeof g_shown); }
uint32_t millis() { return g_now; }
uint32_t random32() { static std::random_device rd; return rd(); }
uint32_t cpuMs() { return (uint32_t)std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
void delayMs(uint32_t ms) { g_now += ms; }
void* bigAlloc(size_t n) { return calloc(1, n ? n : 1); }
void* bigRealloc(void* p, size_t n) { return realloc(p, n); }
void bigFree(void* p) { free(p); }
void feedWatchdog() {}
void displayPush(const uint8_t* buf, Refresh m) {
  for (int y = 0; y < SCREEN_H; y++)
    for (int x = 0; x < SCREEN_W; x++) {
      uint8_t v = buf[y * SCREEN_W + x];
      g_shown[y * SCREEN_W + x] = m == Refresh::Gray ? panel::SHOWN[panel::level4(v, x, y)] : panel::black(v, x, y) ? 0 : 255;
    }
  // modelled latencies; the X4 Pro's real ones are in the log ("epd:" lines)
  uint32_t cost = m == Refresh::Full ? 1600 : m == Refresh::Partial ? 420 : m == Refresh::Fast ? 300 : 2200;
  g_now += cost; g_simStats.pushes[(int)m]++;
}
void displaySleep() {}
bool grayCapable() { return true; }
bool pollInput(RawInput& ev) {
  std::lock_guard<std::mutex> l(g_qmu);
  if (g_q.empty() || g_q.front().t > g_now) return false;
  ev = g_q.front(); g_q.pop_front(); return true;
}
void frontlight(int, int) {}
int batteryPercent() { return 87; }
bool charging() { return false; }
void deepSleep() { simScreenshot("sleep-screen.png"); fprintf(stderr, "[sim] deep sleep: panel saved as sleep-screen.png (returns immediately in the simulator)\n"); }
void restart() { fprintf(stderr, "[sim] restart requested: exiting\n"); exit(3); }
ResetKind resetKind() { return getenv("INKY_SIM_CRASHED") ? ResetKind::Crash : ResetKind::PowerOn; }
const char* resetReason() { return getenv("INKY_SIM_CRASHED") ? "panic (simulated)" : "power on"; }
Persist& persist() { return g_persist; }
const char* fsRoot() { static std::string r = getenv("INKY_SD") ? getenv("INKY_SD") : "./sdcard"; return r.c_str(); }
bool sdMounted() { struct stat st; return !getenv("INKY_NOSD") && stat(fsRoot(), &st) == 0 && S_ISDIR(st.st_mode); }
bool wifiConnect(const char*, const char*, uint32_t) { g_wifi = true; g_ap = false; return true; }
bool wifiStartAP(const char*) { g_wifi = true; g_ap = true; return true; }
bool setClock(time_t) { return true; }   // the simulator uses the host clock
void wifiOff() { g_wifi = false; g_ap = false; }
bool wifiUp() { return g_wifi; }
bool wifiAP() { return g_ap; }
std::string ipAddress() { return "127.0.0.1"; }
void mdnsAdvertise(const char*, uint16_t) {}
int httpGet(const std::string& url, std::string& out, size_t maxBytes) {
  if (getenv("INKY_OFFLINE")) return -1;
  std::string q; for (char c : url) { if (c == '\'') q += "%27"; else q += c; }
  std::string cmd = "curl -sL --compressed --max-time 20 -A 'inky/2' -w '\\n%{http_code}' '" + q + "'";
  FILE* p = popen(cmd.c_str(), "r"); if (!p) return -1;
  out.clear(); char b[8192]; size_t n;
  while ((n = fread(b, 1, sizeof b, p)) > 0) out.append(b, n);
  pclose(p);
  size_t nl = out.find_last_of('\n'); if (nl == std::string::npos) return -1;
  int code = atoi(out.c_str() + nl + 1); out.resize(nl);
  if (out.size() > maxBytes) out.resize(maxBytes);
  return code ? code : -1;
}
void prepareThread(size_t, int) {}
void serialWrite(const char* s) { if (!getenv("INKY_QUIET")) { fputs(s, stderr); } }
bool serialHost() { return true; }
size_t freeHeap() { return 180 * 1024; }
size_t freePsram() { return 6 * 1024 * 1024; }
std::string touchDiag() { return "sim"; }
}

void simQueue(RawInput r) { std::lock_guard<std::mutex> l(g_qmu); g_q.push_back(r); }
uint32_t simNow() { return g_now; }

static void crcPut(std::string& out, const char* type, const std::string& data) {
  uint32_t n = data.size(); unsigned char l[4] = {(unsigned char)(n >> 24), (unsigned char)(n >> 16), (unsigned char)(n >> 8), (unsigned char)n};
  out.append((char*)l, 4); std::string td = std::string(type) + data; out += td;
  uint32_t c = crc32(0, (const Bytef*)td.data(), td.size());
  unsigned char cb[4] = {(unsigned char)(c >> 24), (unsigned char)(c >> 16), (unsigned char)(c >> 8), (unsigned char)c}; out.append((char*)cb, 4);
}
bool simScreenshot(const char* path) {
  std::string raw; raw.reserve((SCREEN_W + 1) * SCREEN_H);
  for (int y = 0; y < SCREEN_H; y++) { raw += '\0'; raw.append((const char*)g_shown + y * SCREEN_W, SCREEN_W); }
  uLongf cl = compressBound(raw.size()); std::string comp(cl, '\0');
  compress2((Bytef*)&comp[0], &cl, (const Bytef*)raw.data(), raw.size(), 9); comp.resize(cl);
  std::string png = "\x89PNG\r\n\x1a\n";
  unsigned char ih[13] = {0, 0, (unsigned char)(SCREEN_W >> 8), (unsigned char)SCREEN_W, 0, 0, (unsigned char)(SCREEN_H >> 8), (unsigned char)SCREEN_H, 8, 0, 0, 0, 0};
  crcPut(png, "IHDR", std::string((char*)ih, 13)); crcPut(png, "IDAT", comp); crcPut(png, "IEND", "");
  FILE* f = fopen(path, "wb"); if (!f) return false; fwrite(png.data(), 1, png.size(), f); fclose(f); return true;
}
#endif
