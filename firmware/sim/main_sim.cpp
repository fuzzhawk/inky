// Headless simulator: runs the real runtime + Lua shell against a script of input and writes PNG screenshots.
// Script lines:
//   tap X Y | hold X Y | drag X0 Y0 X1 Y1 [ms] | btn prev|next|home|power | wait MS | realwait MS
//   shot FILE.png | stats | eval LUA... | log [level] | expect-no-errors | expect-safe-mode | reload
#include "../src/core/runtime.h"
#include "../src/core/vm.h"
#include "../src/core/log.h"
#include "../src/hal/sim/sim.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <string>
#include <fstream>
#include <sstream>
#include <thread>
#include <chrono>

static void run(uint32_t ms) { uint32_t end = simNow() + ms; while ((int32_t)(simNow() - end) < 0) rt::step(); }
static Btn btnOf(const std::string& s) {
  if (s == "prev") return Btn::Up; if (s == "next") return Btn::Down; if (s == "home") return Btn::Back; if (s == "power") return Btn::Power;
  return Btn::None;
}
int main(int argc, char** argv) {
  if (argc < 2) { fprintf(stderr, "usage: inky_sim script.txt   (env: INKY_SD=sd root, INKY_HTTP_PORT, INKY_QUIET)\n"); return 1; }
  logx::begin(); int streak = logx::bootReport(); hal::otaBootCheck(); hal::init(); logx::attachSd(); rt::init(streak);
  run(200);
  std::ifstream in(argv[1]); std::string line; int fails = 0; uint32_t logMark = 0;
  while (std::getline(in, line)) {
    std::istringstream ss(line); std::string cmd; ss >> cmd; if (cmd.empty() || cmd[0] == '#') continue;
    uint32_t t = simNow();
    if (cmd == "tap" || cmd == "hold") {
      int x, y; ss >> x >> y; RawInput r; r.kind = RawInput::TouchDown; r.x = x; r.y = y; r.t = t; simQueue(r);
      r.kind = RawInput::TouchUp; r.t = t + (cmd == "hold" ? 900 : 60); simQueue(r); run(cmd == "hold" ? 1000 : 120);
    } else if (cmd == "drag") {
      int x0, y0, x1, y1, ms = 300; ss >> x0 >> y0 >> x1 >> y1; ss >> ms; int steps = std::max(2, ms / 16);
      RawInput r; r.kind = RawInput::TouchDown; r.x = x0; r.y = y0; r.t = t; simQueue(r);
      for (int i = 1; i <= steps; i++) { r.kind = RawInput::TouchMove; r.x = x0 + (x1 - x0) * i / steps; r.y = y0 + (y1 - y0) * i / steps; r.t = t + i * 16; simQueue(r); }
      r.kind = RawInput::TouchUp; r.t = t + steps * 16 + 5; simQueue(r); run(ms + 60);
    } else if (cmd == "btn") {
      std::string b; ss >> b; RawInput r; r.kind = RawInput::BtnDown; r.btn = btnOf(b); r.t = t; simQueue(r);
      r.kind = RawInput::BtnUp; r.t = t + 60; simQueue(r); run(120);
    } else if (cmd == "wait") { int ms; ss >> ms; run(ms); }
    else if (cmd == "realwait-until") {   // realwait-until MAX-MS LUA-EXPRESSION: real-time steps until the expression is true
      int ms; ss >> ms; std::string code; std::getline(ss, code);
      for (int i = 0; i < ms / 20; i++) {
        rt::step(); std::this_thread::sleep_for(std::chrono::milliseconds(20));
        if (i % 25 == 0) { std::string r = vm::eval("return " + code); if (r.rfind("true", 0) == 0) break; }
      }
    }
    else if (cmd == "realwait") { int ms; ss >> ms; for (int i = 0; i < ms / 20; i++) { rt::step(); std::this_thread::sleep_for(std::chrono::milliseconds(20)); } }
    else if (cmd == "shot") { std::string f; ss >> f; run(30); simScreenshot(f.c_str()); printf("shot %s (t=%u ms)\n", f.c_str(), simNow()); }
    else if (cmd == "stats") printf("pushes full=%d partial=%d fast=%d gray=%d  t=%u ms  lua %zu KB (peak %zu)\n", g_simStats.pushes[0], g_simStats.pushes[1],
                                    g_simStats.pushes[2], g_simStats.pushes[3], simNow(), vm::memUsed() / 1024, vm::memPeak() / 1024);
    else if (cmd == "eval") { std::string code; std::getline(ss, code); printf("> %s\n%s", code.c_str(), vm::eval(code).c_str()); rt::poke(); run(50); }
    else if (cmd == "expect") {   // expect LUA-EXPRESSION: passes when it evaluates to true or "ok"
      std::string code; std::getline(ss, code);
      std::string r = vm::eval("return " + code); rt::poke(); run(50);
      while (!r.empty() && (r.back() == '\n' || r.back() == ' ')) r.pop_back();
      if (r == "true" || r == "ok" || r == "\"ok\"") printf("ok:%s\n", code.c_str());
      else { printf("FAIL:%s  -> %s\n", code.c_str(), r.c_str()); fails++; }
    }
    else if (cmd == "reload") { rt::requestReload(); run(200); }
    else if (cmd == "log") { int lv = 0; ss >> lv; printf("%s", logx::text(logMark, lv, 1000).c_str()); logMark = logx::lastSeq(); }
    else if (cmd == "expect-no-errors") {
      uint32_t e = logx::count(logx::Error) + logx::count(logx::Fatal);
      if (e) { printf("FAIL: %u error lines:\n%s", e, logx::text(0, logx::Error, 50).c_str()); fails++; } else printf("ok: no errors\n");
    } else if (cmd == "expect-safe-mode") { if (!rt::safeMode()) { printf("FAIL: expected safe mode\n"); fails++; } else printf("ok: in safe mode\n"); }
    else if (cmd == "expect-running") { if (rt::safeMode() || !vm::running()) { printf("FAIL: scripts not running (%s)\n", vm::lastError().c_str()); fails++; } else printf("ok: scripts running\n"); }
    else printf("unknown command: %s\n", cmd.c_str());
  }
  logx::flush();
  printf("%s (%d failed checks)\n", fails ? "FAILED" : "done", fails);
  return fails ? 2 : 0;
}
