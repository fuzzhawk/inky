// Headless simulator. Runs the firmware against a script of input events and writes PNG screenshots.
// Script lines:  tap X Y | hold X Y | drag X0 Y0 X1 Y1 [ms] | btn up|down|left|right|ok|back | wait MS | shot FILE.png | open PATH | stats
#include "../src/core/os.h"
#include "../src/hal/sim/sim.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <string>
#include <fstream>
#include <sstream>
#include <thread>
#include <chrono>

void inkyStart();
static void run(uint32_t ms) { uint32_t end = simNow() + ms; while (simNow() < end) { os::step(); hal::delayMs(10); } }
static Btn btnOf(const std::string& s) {
  if (s == "up") return Btn::Up; if (s == "down") return Btn::Down; if (s == "left") return Btn::Left; if (s == "right") return Btn::Right;
  if (s == "ok") return Btn::Ok; if (s == "back") return Btn::Back; if (s == "power") return Btn::Power; return Btn::None;
}
int main(int argc, char** argv) {
  if (argc < 2) { fprintf(stderr, "usage: inky_sim script.txt  (env INKY_SD=sd root)\n"); return 1; }
  inkyStart(); run(100);
  std::ifstream in(argv[1]); std::string line;
  while (std::getline(in, line)) {
    std::istringstream ss(line); std::string cmd; ss >> cmd; if (cmd.empty() || cmd[0] == '#') continue;
    uint32_t t = simNow();
    if (cmd == "tap" || cmd == "hold") { int x, y; ss >> x >> y; RawInput r; r.kind = RawInput::TouchDown; r.x = x; r.y = y; r.t = t; simQueue(r);
      r.kind = RawInput::TouchUp; r.t = t + (cmd == "hold" ? 800 : 60); simQueue(r); run(cmd == "hold" ? 900 : 100); }
    else if (cmd == "drag") { int x0, y0, x1, y1, ms = 400; ss >> x0 >> y0 >> x1 >> y1; ss >> ms; int steps = ms / 16;
      RawInput r; r.kind = RawInput::TouchDown; r.x = x0; r.y = y0; r.t = t; simQueue(r);
      for (int i = 1; i <= steps; i++) { r.kind = RawInput::TouchMove; r.x = x0 + (x1 - x0) * i / steps; r.y = y0 + (y1 - y0) * i / steps; r.t = t + i * 16; simQueue(r); }
      r.kind = RawInput::TouchUp; r.t = t + steps * 16 + 5; simQueue(r); run(ms + 50); }
    else if (cmd == "btn") { std::string b; ss >> b; RawInput r; r.kind = RawInput::BtnDown; r.btn = btnOf(b); r.t = t; simQueue(r); r.kind = RawInput::BtnUp; r.t = t + 50; simQueue(r); run(100); }
    else if (cmd == "wait") { int ms; ss >> ms; run(ms); }
    else if (cmd == "realwait") { int ms; ss >> ms; for (int i = 0; i < ms / 50; i++) { os::step(); std::this_thread::sleep_for(std::chrono::milliseconds(50)); } }
    else if (cmd == "open") { std::string p; ss >> p; os::openFile(p); run(50); }
    else if (cmd == "shot") { std::string f; ss >> f; run(20); simScreenshot(f.c_str()); printf("shot %s (t=%u ms)\n", f.c_str(), simNow()); }
    else if (cmd == "stats") printf("pushes full=%d partial=%d fast=%d  t=%u ms\n", g_simStats.pushes[0], g_simStats.pushes[1], g_simStats.pushes[2], simNow());
  }
  return 0;
}
