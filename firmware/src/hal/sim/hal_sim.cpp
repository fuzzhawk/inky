#include <random>
#include <chrono>
// Desktop simulator HAL: virtual clock, scripted input, PNG screenshots of what the panel would show.
#ifdef INKY_SIM
#include "../hal.h"
#include "../panel.h"
#include "sim.h"
#include "../../core/log.h"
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
int httpDownload(const std::string& url, const std::string& path, const std::function<bool(long, long)>& progress) {
  if (getenv("INKY_OFFLINE")) return -1;
  std::string q; for (char c : url) { if (c == '\'') q += "%27"; else q += c; }
  std::string tmp = path + ".part";
  std::string cmd = "curl -sL --max-time 120 -A 'inky/3' -o '" + tmp + "' -w '%{http_code}' '" + q + "'";
  FILE* p = popen(cmd.c_str(), "r"); if (!p) return -1;
  char b[16] = {0}; size_t n = fread(b, 1, sizeof b - 1, p); b[n] = 0; pclose(p);
  int code = atoi(b);
  struct stat st; long got = stat(tmp.c_str(), &st) == 0 ? (long)st.st_size : -1;
  if (code != 200 || got < 0) { ::remove(tmp.c_str()); return code ? code : -1; }
  if (progress && !progress(got, got)) { ::remove(tmp.c_str()); return -3; }
  ::remove(path.c_str()); return ::rename(tmp.c_str(), path.c_str()) == 0 ? code : -2;
}

// ---- firmware updates, simulated: the spare slot is a file beside the SD folder, the trial state a small text file
static std::string otaDir() { std::string d = std::string(fsRoot()) + "/../sim-ota"; mkdir(d.c_str(), 0775); return d; }
static FILE* g_otaF = nullptr; static long g_otaN = 0; static std::string g_otaNote;
struct SimOta { std::string running = "app0"; int trial = 0, boots = 0; std::string prev; };
static SimOta otaLoad() {
  SimOta o; FILE* f = fopen((otaDir() + "/state").c_str(), "r"); if (!f) return o;
  char r[16] = {0}, pv[16] = {0}; if (fscanf(f, "%15s %d %d %15s", r, &o.trial, &o.boots, pv) >= 3) { o.running = r; o.prev = pv; }
  fclose(f); return o;
}
static void otaSave(const SimOta& o) {
  FILE* f = fopen((otaDir() + "/state").c_str(), "w"); if (!f) return;
  fprintf(f, "%s %d %d %s\n", o.running.c_str(), o.trial, o.boots, o.prev.empty() ? "-" : o.prev.c_str()); fclose(f);
}
static std::string otherSlot(const std::string& s) { return s == "app0" ? "app1" : "app0"; }
bool otaBegin(std::string* err) {
  if (g_otaF) fclose(g_otaF);
  g_otaF = fopen((otaDir() + "/spare.part").c_str(), "wb"); g_otaN = 0;
  if (!g_otaF) { *err = "cannot open the simulated slot"; return false; }
  return true;
}
bool otaWrite(const uint8_t* d, size_t n, std::string* err) {
  if (!g_otaF) { *err = "no firmware update in progress"; return false; }
  if (g_otaN + (long)n > 6 * 1024 * 1024) { *err = "image larger than the 6 MB slot"; return false; }
  if (fwrite(d, 1, n, g_otaF) != n) { *err = "write failed"; return false; }
  g_otaN += (long)n; return true;
}
bool otaEnd(std::string* err) {
  if (!g_otaF) { *err = "no firmware update in progress"; return false; }
  fclose(g_otaF); g_otaF = nullptr;
  SimOta o = otaLoad(); std::string slot = otherSlot(o.running);
  if (::rename((otaDir() + "/spare.part").c_str(), (otaDir() + "/" + slot + ".bin").c_str()) != 0) { *err = "rename failed"; return false; }
  o.prev = o.running; o.running = slot; o.trial = 1; o.boots = 0; otaSave(o);   // "boots it at the next restart"
  fprintf(stderr, "[sim] firmware image (%ld bytes) installed in %s; it runs on trial from the next start\n", g_otaN, slot.c_str());
  return true;
}
void otaAbort() { if (g_otaF) { fclose(g_otaF); g_otaF = nullptr; ::remove((otaDir() + "/spare.part").c_str()); } }
OtaInfo otaInfo() {
  SimOta o = otaLoad(); OtaInfo i; i.running = o.running; i.spare = otherSlot(o.running); i.spareSize = 6 * 1024 * 1024;
  struct stat st; i.spareValid = stat((otaDir() + "/" + i.spare + ".bin").c_str(), &st) == 0;
  if (o.trial) i.trialBoots = o.boots; i.note = g_otaNote; return i;
}
void otaBootCheck() {
  SimOta o = otaLoad(); if (!o.trial) return;
  o.boots++;
  if (o.boots > 3) {
    g_otaNote = "the new firmware never got going after 3 starts: inky went back to the previous firmware"; o.running = o.prev; o.trial = 0;
    LOGE("ota", "firmware trial failed 3 times: going back to %s", o.prev.c_str()); LOGW("ota", "%s", g_otaNote.c_str());
  } else LOGW("ota", "new firmware on trial: start %d of 3 (confirmed after a minute of running)", o.boots);
  otaSave(o);
}
void otaConfirm() { SimOta o = otaLoad(); if (o.trial) { o.trial = 0; o.boots = 0; otaSave(o); fprintf(stderr, "[sim] firmware trial confirmed\n"); } }
bool otaRollback(std::string* err) {
  SimOta o = otaLoad(); std::string other = otherSlot(o.running); struct stat st;
  if (stat((otaDir() + "/" + other + ".bin").c_str(), &st) != 0 && other != "app0") { *err = "the other firmware slot holds no firmware"; return false; }
  o.prev = o.running; o.running = other; o.trial = 0; otaSave(o); return true;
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
