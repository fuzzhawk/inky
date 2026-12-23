#include "runtime.h"
#include "vm.h"
#include "log.h"
#include "vfs.h"
#include "settings.h"
#include "font.h"
#include "update.h"
#include <mutex>
#include <deque>
#include <condition_variable>
#include <stdlib.h>
#include <stdio.h>
#include <time.h>

namespace rt {
void serverPoll();                     // server.cpp
namespace {
Canvas* g_screen = nullptr;
uint32_t g_lastPush = 0, g_pushes[4] = {0}, g_wakeAt = 0, g_lastInput = 0, g_lastHealth = 0;
bool g_wakeSet = true, g_afterGray = false, g_reload = false, g_sleep = false, g_safe = false, g_stable = false;
std::string g_restartWhy, g_safeReq; uint32_t g_restartAt = 0;
std::string g_safeReason;
std::vector<UiEvent> g_injected; std::mutex g_injMu;

// ---- main-thread jobs (from the HTTP thread) ----
struct Job { std::function<void()> fn; bool done = false; };
std::mutex g_jobMu; std::condition_variable g_jobCv; std::deque<Job*> g_jobs;
void runJobs() {
  for (;;) {
    Job* j; { std::lock_guard<std::mutex> l(g_jobMu); if (g_jobs.empty()) return; j = g_jobs.front(); g_jobs.pop_front(); }
    j->fn(); { std::lock_guard<std::mutex> l(g_jobMu); j->done = true; } g_jobCv.notify_all();
    g_wakeSet = true; g_wakeAt = hal::millis();   // a job (console eval, reload) may have scheduled work: give the scripts a step
  }
}

// ---- gestures ----
struct Touch { bool down = false, drag = false, longFired = false; int x0 = 0, y0 = 0, lx = 0, ly = 0; uint32_t t0 = 0, lt = 0; float vx = 0, vy = 0; } g_t;
Btn g_held = Btn::None; uint32_t g_repeatAt = 0;
const char* btnName(Btn b) {
  switch (b) { case Btn::Up: return "prev"; case Btn::Down: return "next"; case Btn::Back: return "home"; case Btn::Power: return "power";
    case Btn::Left: return "left"; case Btn::Right: return "right"; case Btn::Ok: return "ok"; default: return "?"; }
}
void gesture(const RawInput& r, std::vector<UiEvent>& out) {
  UiEvent e; e.x = r.x; e.y = r.y;
  switch (r.kind) {
    case RawInput::TouchDown: g_t = Touch(); g_t.down = true; g_t.x0 = g_t.lx = r.x; g_t.y0 = g_t.ly = r.y; g_t.t0 = g_t.lt = r.t; break;
    case RawInput::TouchMove: {
      if (!g_t.down) break;
      e.dx = r.x - g_t.x0; e.dy = r.y - g_t.y0;
      if (!g_t.drag && (abs(e.dx) > 16 || abs(e.dy) > 16)) { g_t.drag = true; UiEvent s = e; s.type = "dragstart"; s.x = g_t.x0; s.y = g_t.y0; out.push_back(s); }
      if (g_t.drag) {
        uint32_t dt = r.t - g_t.lt;
        if (dt) { g_t.vx = g_t.vx * 0.5f + (r.x - g_t.lx) * 500.f / dt; g_t.vy = g_t.vy * 0.5f + (r.y - g_t.ly) * 500.f / dt; }
        e.type = "drag"; out.push_back(e);
      }
      g_t.lx = r.x; g_t.ly = r.y; g_t.lt = r.t; break;
    }
    case RawInput::TouchUp: {
      if (!g_t.down) break; g_t.down = false;
      e.x = g_t.lx; e.y = g_t.ly; e.dx = g_t.lx - g_t.x0; e.dy = g_t.ly - g_t.y0;
      if (g_t.drag) {
        e.type = "dragend"; e.vx = g_t.vx; e.vy = g_t.vy; out.push_back(e);
        int adx = abs(e.dx), ady = abs(e.dy); uint32_t dur = r.t - g_t.t0;
        if ((adx > 60 || ady > 60) && dur < 900) {
          UiEvent s = e; s.type = "swipe";
          s.name = adx > ady * 1.3f ? (e.dx < 0 ? "left" : "right") : ady > adx * 1.3f ? (e.dy < 0 ? "up" : "down") : "";
          if (!s.name.empty()) out.push_back(s);
        }
      } else if (!g_t.longFired) { e.type = "tap"; e.x = g_t.x0; e.y = g_t.y0; out.push_back(e); }
      break;
    }
    case RawInput::BtnDown:
      e.type = r.btn == Btn::Power ? "power" : "button"; e.name = btnName(r.btn); out.push_back(e);
      g_held = r.btn; g_repeatAt = r.t + 500; break;
    case RawInput::BtnUp: e.type = "buttonup"; e.name = btnName(r.btn); out.push_back(e); g_held = Btn::None; break;
    default: break;
  }
}
void timedGestures(std::vector<UiEvent>& out) {
  uint32_t now = hal::millis();
  if (g_t.down && !g_t.drag && !g_t.longFired && (int32_t)(now - g_t.t0) > 600) {
    g_t.longFired = true; UiEvent e; e.type = "longpress"; e.x = g_t.x0; e.y = g_t.y0; out.push_back(e);
  }
  if ((g_held == Btn::Up || g_held == Btn::Down) && (int32_t)(now - g_repeatAt) >= 0) {
    UiEvent e; e.type = "repeat"; e.name = btnName(g_held); out.push_back(e); g_repeatAt = now + 180;
  }
}

// ---- safe mode (native, factory font only) ----
int g_sel = 0, g_logPage = -1, g_itemsTop = 430; bool g_safeDirty = true;
const char* SAFE_ITEMS[] = {"Retry scripts", "Run factory scripts", "Back to the factory system", "Wi-Fi: phone or web console", "Show log", "Restart device"};
const int SAFE_N = 6;
void safeDraw() {
  Canvas& c = *g_screen; c.clear(); const Font& f = fonts::ui(); TextStyle st; st.font = &f; st.width = 440;
  c.fill(0, 0, SCREEN_W, 64, 0); TextStyle h = st; h.color = 255; h.bold = 1; c.text("inky \xC2\xB7 safe mode", 20, 20, h);
  if (g_logPage >= 0) {
    auto lines = logx::since(0, 0, 400); int per = 30, start = (int)lines.size() - per * (g_logPage + 1); if (start < 0) start = 0;
    int y = 76; TextStyle s = st; s.maxLines = 1;
    for (int i = start; i < (int)lines.size() && i < start + per; i++) { c.text(logx::format(lines[i]), 12, y, s); y += 22; }
    TextStyle n = st; c.text("Prev / Next: page \xC2\xB7 Home: back", 20, 770, n);
    return;
  }
  int y = 80; TextStyle r = st; r.maxLines = 9; y += c.text("Scripts stopped: " + g_safeReason, 20, y, r).second + 14;
  std::string crash = logx::crashText(); if (!crash.empty()) { TextStyle k = st; k.maxLines = 5; y += c.text(crash, 20, y, k).second + 10; }
  if (serverRunning()) {
    y += c.text("Phone app, or a browser at http://" + serverAddress() + "/rescue" + (apMode() ? "  (join Wi-Fi \"inky-setup\")" : "") + "\nPairing code: " + pairingCode(), 20, y, st).second + 10;
  }
  y = std::max(y, 430); y = std::min(y, 800 - 40 - SAFE_N * 58); g_itemsTop = y;
  for (int i = 0; i < SAFE_N; i++) {
    int top = y + i * 58; bool sel = i == g_sel;
    c.roundRect(20, top, 440, 48, 10, 0, sel, 2);
    TextStyle b = st; b.color = sel ? 255 : 0; b.width = 440; b.align = 1; c.text(SAFE_ITEMS[i], 20, top + 14, b);
  }
  TextStyle n = st; c.text("Prev / Next to choose, Home or tap to select", 20, 775, n);
}
void safeActivate(int i) {
  LOGW("safe", "safe mode action: %s", SAFE_ITEMS[i]);
  switch (i) {
    case 0: vfs::factoryOnly(false); g_reload = true; break;
    case 1: vfs::factoryOnly(true); g_reload = true; break;
    case 2: vfs::restoreFactory("sys/"); vfs::restoreFactory("web/"); upd::useFactory(); vfs::factoryOnly(false); g_reload = true; break;
    case 3: serverStart(); break;
    case 4: g_logPage = 0; break;
    case 5: logx::flush(); hal::restart(); break;
  }
  g_safeDirty = true;
}
void safeStep(const std::vector<UiEvent>& evs) {
  for (auto& e : evs) {
    if (g_logPage >= 0) {
      if (e.type == "button" && e.name == "next" && g_logPage > 0) g_logPage--;
      else if (e.type == "button" && e.name == "prev") g_logPage++;
      else if ((e.type == "button" && e.name == "home") || e.type == "tap") g_logPage = -1;
      g_safeDirty = true; continue;
    }
    if (e.type == "button" && e.name == "next") { g_sel = (g_sel + 1) % SAFE_N; g_safeDirty = true; }
    else if (e.type == "button" && e.name == "prev") { g_sel = (g_sel + SAFE_N - 1) % SAFE_N; g_safeDirty = true; }
    else if (e.type == "button" && e.name == "home") safeActivate(g_sel);
    else if (e.type == "power") g_sleep = true;
    else if (e.type == "tap") {
      for (int i = 0; i < SAFE_N; i++) { int top = g_itemsTop + i * 58; if (e.y >= top && e.y < top + 48) { g_sel = i; safeActivate(i); break; } }
    }
  }
  if (g_safeDirty && !g_reload) { g_safeDirty = false; safeDraw(); show(Refresh::Partial); }
}
void drawFallbackSleep() {
  Canvas& c = *g_screen; c.clear(); TextStyle st; st.font = &fonts::ui(); st.width = SCREEN_W; st.align = 1;
  c.text("inky is asleep\npress the power button to wake", 0, 380, st); show(Refresh::Full);
}
// start the scripts; a package on trial that fails to start is rolled back and the start retried
bool startScripts() {
  upd::prepare();
  std::string err; if (vm::start(&err)) return true;
  if (upd::failed(err) && vm::start(&err)) return true;
  enterSafeMode(err); return false;
}
void health() {
  LOGI("health", "uptime %us, heap %u KB, psram %u KB, lua %u/%u KB (peak %u), battery %d%%, errors %u, pushes F%u P%u X%u G%u",
       (unsigned)(hal::millis() / 1000), (unsigned)(hal::freeHeap() / 1024), (unsigned)(hal::freePsram() / 1024), (unsigned)(vm::memUsed() / 1024),
       (unsigned)(vm::memLimit() / 1024), (unsigned)(vm::memPeak() / 1024), hal::batteryPercent(), (unsigned)vm::errorCount(),
       g_pushes[0], g_pushes[1], g_pushes[2], g_pushes[3]);
  if (hal::freeHeap() < 40 * 1024) LOGW("health", "internal heap low: %u KB", (unsigned)(hal::freeHeap() / 1024));
}
}

Canvas& screen() { return *g_screen; }
uint32_t lastPushMs() { return g_lastPush; }
uint32_t pushes(Refresh m) { return g_pushes[(int)m]; }
void poke() { g_wakeSet = true; g_wakeAt = hal::millis(); }
uint32_t idleMs() { return hal::millis() - g_lastInput; }
void show(Refresh m) {
  if (m == Refresh::Gray && (!hal::grayCapable() || settings::getInt("gray", 1) == 0)) m = Refresh::Partial;
  if (g_afterGray && m != Refresh::Gray) m = Refresh::Full;
  uint32_t t = hal::millis(), c0 = hal::cpuMs();
  logx::crumb(m == Refresh::Gray ? "display: gray refresh" : "display: refresh");
  hal::displayPush(g_screen->data(), m);
  g_lastPush = hal::millis() - t; g_pushes[(int)m]++; g_afterGray = m == Refresh::Gray;
  vm::nativeTime(hal::cpuMs() - c0);
}
void requestReload() { g_reload = true; }
void requestSleep() { g_sleep = true; }
bool safeMode() { return g_safe; }
void restartSoon(const std::string& why) { g_restartWhy = why; g_restartAt = hal::millis() + 1500; }
void enterSafeMode(const std::string& reason) {
  if (vm::busy()) { if (g_safeReq.empty()) g_safeReq = reason; return; }   // a script asked: stop it once its call has returned
  if (!g_safe && vm::running() && upd::failed(reason)) { vm::stop(); g_reload = true; return; }   // a new system on trial: go back instead
  LOGE("safe", "entering safe mode: %s", reason.c_str());
  vm::stop(); g_safe = true; g_safeReason = reason; g_sel = 0; g_logPage = -1; g_safeDirty = true;
}
bool onMain(const std::function<void()>& fn, uint32_t timeoutMs) {
  Job j; j.fn = fn;
  std::unique_lock<std::mutex> l(g_jobMu); g_jobs.push_back(&j);
  if (!g_jobCv.wait_for(l, std::chrono::milliseconds(timeoutMs), [&] { return j.done; })) {
    for (auto it = g_jobs.begin(); it != g_jobs.end(); ++it) if (*it == &j) { g_jobs.erase(it); return false; }
    g_jobCv.wait(l, [&] { return j.done; });   // already running: must not return while it holds &j
  }
  return true;
}
void inject(const std::string& type, int x, int y, const std::string& name) {
  UiEvent e; e.type = type; e.x = x; e.y = y; e.name = name; std::lock_guard<std::mutex> l(g_injMu); g_injected.push_back(e);
}

// local time: the RTC and the network keep UTC; tz_min (minutes east of UTC, sent by the phone) sets the zone
void applyTimezone() {
  int m = settings::getInt("tz_min", 0), a = m < 0 ? -m : m; char tz[24];
  snprintf(tz, sizeof tz, "UTC%c%d:%02d", m > 0 ? '-' : '+', a / 60, a % 60);   // POSIX TZ signs are reversed
  setenv("TZ", tz, 1); tzset();
}
void init(int crashStreak) {
  g_screen = new Canvas(SCREEN_W, SCREEN_H);
  settings::load();
  applyTimezone();
  hal::frontlight(settings::getInt("light", 0), settings::getInt("warmth", 70));
  g_lastInput = hal::millis();
  RawInput r; bool prevHeld = false;
  while (hal::pollInput(r)) if (r.kind == RawInput::BtnDown && r.btn == Btn::Up) prevHeld = true;
  if (crashStreak >= 3) { enterSafeMode("the device crashed " + std::to_string(crashStreak) + " times in a row"); return; }
  if (prevHeld) { enterSafeMode("Previous page was held at start-up"); return; }
  if (!hal::sdMounted()) LOGW("rt", "no SD card: running from factory files, nothing can be saved");
  startScripts();
}

void step() {
  std::vector<UiEvent> evs; RawInput r;
  while (evs.size() < 32 && hal::pollInput(r)) { gesture(r, evs); g_lastInput = hal::millis(); }
  timedGestures(evs);
  { std::lock_guard<std::mutex> l(g_injMu); for (auto& e : g_injected) evs.push_back(e); if (!g_injected.empty()) g_lastInput = hal::millis(); g_injected.clear(); }
  runJobs();
  serverPoll();
  if (g_reload) {
    g_reload = false; g_safe = false; g_safeDirty = true;
    startScripts();
    g_wakeSet = true; g_wakeAt = hal::millis();
  }
  uint32_t now = hal::millis();
  if (g_safe) safeStep(evs);
  else if (vm::running()) {
    for (auto& e : evs) if (e.type == "power") LOGI("rt", "power button");
    if (!evs.empty() || (g_wakeSet && (int32_t)(now - g_wakeAt) >= 0)) {
      int w = vm::step(evs);
      if (w < 0) g_wakeSet = false; else { g_wakeSet = true; g_wakeAt = hal::millis() + (uint32_t)w; }
    }
    if (vm::faulted()) enterSafeMode(vm::lastError());
  }
  if (!g_safeReq.empty()) { std::string r; r.swap(g_safeReq); enterSafeMode(r); }
  int sleepMin = settings::getInt("sleep_min", 20);
  if (sleepMin > 0 && idleMs() > (uint32_t)sleepMin * 60000u && !serverRunning()) { LOGI("rt", "idle for %d min", sleepMin); g_sleep = true; }
  if (g_sleep) {
    g_sleep = false; LOGI("rt", "going to sleep");
    if (g_safe || !vm::sleepHook()) drawFallbackSleep();
    serverStop(); logx::flush(); hal::deepSleep();
    g_lastInput = hal::millis(); inject("wake", 0, 0, "");   // simulator only: on the device deepSleep does not return
  }
  if (g_restartAt && (int32_t)(hal::millis() - g_restartAt) >= 0) {
    Canvas& c = *g_screen; c.clear(); TextStyle t; t.font = &fonts::ui(); t.width = SCREEN_W - 60; t.align = 1;
    c.text(g_restartWhy + "\n\nrestarting\u2026", 30, 360, t); show(Refresh::Full);
    LOGW("rt", "restarting: %s", g_restartWhy.c_str()); logx::flush(); g_restartAt = 0; hal::restart();
  }
  upd::tick(vm::running() && !g_safe && !vm::faulted(), g_pushes[0] + g_pushes[1] + g_pushes[2] + g_pushes[3] > 0);
  logx::pump();
  if (!g_stable && hal::millis() > 60000) { g_stable = true; logx::markStable(); LOGI("rt", "stable: crash streak cleared"); }
  if (hal::millis() - g_lastHealth > 600000 || !g_lastHealth) { g_lastHealth = hal::millis() | 1; health(); }
  hal::feedWatchdog();
  hal::delayMs(evs.empty() ? 15 : 1);
}
}
