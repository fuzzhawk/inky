#include "os.h"
#include "../hal/hal.h"
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <dirent.h>
#include <unistd.h>
#include <strings.h>
#include <algorithm>
#include <memory>

// ---------- fs ----------
namespace fs {
static std::string P(const std::string& r) { return os::path(r); }
bool read(const std::string& rel, std::string& out, size_t max) {
  FILE* f = fopen(P(rel).c_str(), "rb"); if (!f) return false;
  out.clear(); char buf[4096]; size_t n;
  while ((n = fread(buf, 1, sizeof buf, f)) > 0 && out.size() < max) out.append(buf, n);
  fclose(f); return true;
}
static bool put(const std::string& rel, const std::string& d, const char* mode) {
  mkdirs(rel.substr(0, rel.find_last_of('/') == std::string::npos ? 0 : rel.find_last_of('/')));
  FILE* f = fopen(P(rel).c_str(), mode); if (!f) return false;
  bool ok = fwrite(d.data(), 1, d.size(), f) == d.size(); fclose(f); return ok;
}
bool write(const std::string& rel, const std::string& d) { return put(rel, d, "wb"); }
bool append(const std::string& rel, const std::string& d) { return put(rel, d, "ab"); }
bool remove(const std::string& rel) { return ::remove(P(rel).c_str()) == 0 || rmdir(P(rel).c_str()) == 0; }
bool exists(const std::string& rel) { struct stat st; return stat(P(rel).c_str(), &st) == 0; }
long size(const std::string& rel) { struct stat st; return stat(P(rel).c_str(), &st) == 0 ? (long)st.st_size : -1; }
void mkdirs(const std::string& rel) {
  std::string acc;
  for (size_t i = 0; i <= rel.size(); i++) {
    if (i == rel.size() || rel[i] == '/') { if (!acc.empty()) mkdir(P(acc).c_str(), 0755); }
    if (i < rel.size()) acc += rel[i];
  }
}
std::vector<Entry> list(const std::string& rel) {
  std::vector<Entry> v; DIR* d = opendir(P(rel).c_str()); if (!d) return v;
  while (dirent* e = readdir(d)) {
    if (e->d_name[0] == '.') continue;
    std::string full = rel.empty() ? e->d_name : rel + "/" + e->d_name;
    struct stat st; bool isdir = false; long sz = 0;
    if (stat(P(full).c_str(), &st) == 0) { isdir = S_ISDIR(st.st_mode); sz = (long)st.st_size; }
    v.push_back({e->d_name, isdir, sz});
  }
  closedir(d);
  std::sort(v.begin(), v.end(), [](const Entry& a, const Entry& b) { return a.dir != b.dir ? a.dir : strcasecmp(a.name.c_str(), b.name.c_str()) < 0; });
  return v;
}
std::string ext(const std::string& n) {
  size_t d = n.find_last_of('.'); if (d == std::string::npos) return "";
  std::string e = n.substr(d + 1); for (auto& c : e) c = tolower(c); return e;
}
std::string base(const std::string& n) { size_t s = n.find_last_of('/'); return s == std::string::npos ? n : n.substr(s + 1); }
}

void showSleepScreen();
// ---------- os ----------
namespace os {
static Canvas* g_fb;
static std::vector<std::unique_ptr<App>> g_stack;
static bool g_dirty = true; static Refresh g_mode = Refresh::Full;
static uint32_t g_settleAt = 0, g_lastPush = 0, g_lastFastAt = 0;
static int g_partialCount = 0; static bool g_settleFull = false;
static std::string g_toast; static uint32_t g_toastUntil = 0;
static std::map<std::string, std::string> g_cfg; static bool g_cfgLoaded = false;

Canvas& fb() { if (!g_fb) g_fb = new Canvas(SCREEN_W, SCREEN_H); return *g_fb; }
std::string path(const std::string& rel) { std::string r = hal::fsRoot(); if (!rel.empty() && rel[0] != '/') r += '/'; return r + rel; }
uint32_t lastPushMs() { return g_lastPush; }
App* current() { return g_stack.empty() ? nullptr : g_stack.back().get(); }
void invalidate(Refresh m) {
  if (!g_dirty || (int)m < (int)g_mode) g_mode = m;  // keep the highest-quality pending mode
  g_dirty = true;
}
void toast(const std::string& m) { g_toast = m; g_toastUntil = hal::millis() + 2500; invalidate(Refresh::Partial); }

static void loadCfg() {
  if (g_cfgLoaded) return; g_cfgLoaded = true; std::string s;
  if (!fs::read("inky/settings.txt", s)) return;
  size_t p = 0;
  while (p < s.size()) {
    size_t e = s.find('\n', p); if (e == std::string::npos) e = s.size();
    std::string l = s.substr(p, e - p); size_t q = l.find('=');
    if (q != std::string::npos) g_cfg[l.substr(0, q)] = l.substr(q + 1);
    p = e + 1;
  }
}
std::string cfg(const std::string& k, const std::string& def) { loadCfg(); auto it = g_cfg.find(k); return it == g_cfg.end() ? def : it->second; }
int cfgInt(const std::string& k, int def) { std::string v = cfg(k); return v.empty() ? def : atoi(v.c_str()); }
void setCfg(const std::string& k, const std::string& v) {
  loadCfg(); g_cfg[k] = v; std::string s;
  for (auto& kv : g_cfg) s += kv.first + "=" + kv.second + "\n";
  fs::write("inky/settings.txt", s);
}
void applyLight() { hal::frontlight(cfgInt("light", 0), cfgInt("warmth", 100)); }

void present(Refresh m) {
  Canvas& c = fb();
  bool dark = cfgInt("dark", 0);
  if (dark) for (size_t i = 0; i < c.bytes(); i++) c.data()[i] ^= 0xFF;
  uint32_t t0 = hal::millis();
  hal::displayPush(c.data(), m);
  g_lastPush = hal::millis() - t0;
  if (dark) for (size_t i = 0; i < c.bytes(); i++) c.data()[i] ^= 0xFF;
  if (m == Refresh::Fast) g_lastFastAt = hal::millis();
  if (m == Refresh::Partial && ++g_partialCount >= cfgInt("fullEvery", 12)) { g_partialCount = 0; g_settleFull = true; settleLater(10); }
  if (m == Refresh::Full) g_partialCount = 0;
}
void settleLater(uint32_t ms) { g_settleAt = hal::millis() + ms; }

// Screen changes use a partial (no-flash) update; the periodic full refresh (fullEvery) cleans up ghosting.
// "cleanSwitch" brings back the full, blinking refresh on every change.
static Refresh switchMode() { return cfgInt("cleanSwitch", 0) ? Refresh::Full : Refresh::Partial; }
void launch(App* a) {
  if (current()) current()->exit();
  g_stack.emplace_back(a); a->enter(); invalidate(switchMode());
}
void back() {
  if (g_stack.size() <= 1) return;
  g_stack.back()->exit(); g_stack.pop_back();
  current()->enter(); invalidate(switchMode());
}

// --- gesture recogniser: raw touch -> Event ---
static struct { bool down = false, dragging = false, longFired = false; int x0, y0, lx, ly; uint32_t t0, lt; float vy; } g_t;
static Btn g_heldBtn = Btn::None; static uint32_t g_btnRepeatAt = 0;

static void dispatch(const Event& e) {
  App* a = current(); if (!a) return;
  if (e.type == Event::Button && e.btn == Btn::Back && !a->wantsBackButton()) { back(); return; }
  a->event(e);
}
static void handleRaw(const RawInput& r) {
  Event e{}; e.x = r.x; e.y = r.y;
  switch (r.kind) {
    case RawInput::TouchDown:
      g_t = {}; g_t.down = true; g_t.x0 = g_t.lx = r.x; g_t.y0 = g_t.ly = r.y; g_t.t0 = g_t.lt = r.t; break;
    case RawInput::TouchMove: {
      if (!g_t.down) break;
      e.dx = r.x - g_t.x0; e.dy = r.y - g_t.y0;
      if (!g_t.dragging && (abs(e.dx) > 12 || abs(e.dy) > 12)) { g_t.dragging = true; Event s = e; s.type = Event::DragStart; s.x = g_t.x0; s.y = g_t.y0; dispatch(s); }
      if (g_t.dragging) {
        uint32_t dt = r.t - g_t.lt; float inst = dt ? (r.y - g_t.ly) * 1000.f / dt : 0;
        g_t.vy = g_t.vy * 0.5f + inst * 0.5f;
        e.type = Event::Drag; e.ddy = r.y - g_t.ly; dispatch(e);
      }
      g_t.lx = r.x; g_t.ly = r.y; g_t.lt = r.t; break;
    }
    case RawInput::TouchUp:
      if (!g_t.down) break; g_t.down = false;
      e.dx = r.x - g_t.x0; e.dy = r.y - g_t.y0;
      if (g_t.dragging) { e.type = Event::DragEnd; e.vy = (r.t - g_t.lt > 80) ? 0 : g_t.vy; dispatch(e); }
      else if (!g_t.longFired) { e.type = Event::Tap; e.x = g_t.x0; e.y = g_t.y0; dispatch(e); }
      break;
    case RawInput::BtnDown:
      if (r.btn == Btn::Power) {
        ::showSleepScreen(); break;
      }
      e.type = Event::Button; e.btn = r.btn; g_heldBtn = r.btn; g_btnRepeatAt = r.t + 500; dispatch(e); break;
    case RawInput::BtnUp: g_heldBtn = Btn::None; break;
    default: break;
  }
}

void step() {
  RawInput r; int n = 0;
  while (n++ < 32 && hal::pollInput(r)) handleRaw(r);
  // read the clock AFTER polling: an input stamped later than "now" made now - t0 wrap round, so every tap
  // turned into a long press on the device (the simulator stamps events in advance and never hit this)
  uint32_t now = hal::millis();
  if (g_t.down && !g_t.dragging && !g_t.longFired && (int32_t)(now - g_t.t0) > 600) {
    g_t.longFired = true; Event e{}; e.type = Event::LongPress; e.x = g_t.x0; e.y = g_t.y0; dispatch(e);
  }
  if (g_heldBtn != Btn::None && (int32_t)(now - g_btnRepeatAt) >= 0) { Event e{}; e.type = Event::ButtonRepeat; e.btn = g_heldBtn; g_btnRepeatAt = now + 150; dispatch(e); }
  if (App* a = current()) a->tick();
  if (g_toastUntil && now > g_toastUntil) { g_toastUntil = 0; invalidate(Refresh::Partial); }
  if (g_dirty) {
    g_dirty = false; Canvas& c = fb(); c.clear();
    if (App* a = current()) a->draw(c);
    if (g_toastUntil) {
      int w = Canvas::measureText(g_toast.c_str(), font_ui) + 40;
      c.roundRect((SCREEN_W - w) / 2, SCREEN_H - 110, w, 50, 12, BLACK, true);
      c.textCentered(g_toast.c_str(), SCREEN_W / 2, SCREEN_H - 78, font_ui, WHITE);
    }
    present(g_mode); g_mode = Refresh::Full;
  }
  if (g_settleAt && now >= g_settleAt && !g_t.down) {
    g_settleAt = 0;
    bool full = g_settleFull || cfgInt("settleFull", 0); g_settleFull = false;
    present(full ? Refresh::Full : Refresh::Partial);
  }
}
}
