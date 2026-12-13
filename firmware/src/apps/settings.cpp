#include "apps.h"
#include "../core/ui.h"
#include <stdio.h>

namespace {
struct Opt { const char* key; const char* label; int def, lo, hi, step; const char* note; };
const Opt OPTS[] = {
  {"light", "Front light", 0, 0, 100, 5, "0 = off"},
  {"warmth", "Warmth", 100, 0, 100, 10, "100 = warmest"},
  {"dark", "Dark mode", 0, 0, 1, 1, "white on black, less light reflected"},
  {"fullEvery", "Full refresh every", 12, 1, 50, 1, "partial updates per flash"},
  {"cleanSwitch", "Flash when changing screen", 0, 0, 1, 1, "full refresh on every screen change: cleanest, but blinks"},
  {"settleFull", "Settle with full flash", 0, 0, 1, 1, "cleaner, but blinks"},
  {"wifiBurst", "Wi-Fi burst mode", 1, 0, 1, 1, "radio off between refills"},
  {"bigText", "Large book text", 0, 0, 1, 1, "28px instead of 22px serif"},
  {"videoHud", "Video stats overlay", 1, 0, 1, 1, ""},
};
constexpr int N = sizeof(OPTS) / sizeof(OPTS[0]);
class Settings : public App {
  ui::ListView lv;
  std::string val(int i) { int v = os::cfgInt(OPTS[i].key, OPTS[i].def); if (OPTS[i].hi == 1) return v ? "on" : "off"; return std::to_string(v); }
  void adj(int i, int d) { const Opt& o = OPTS[i]; int v = os::cfgInt(o.key, o.def) + d * o.step; if (v < o.lo) v = o.lo; if (v > o.hi) v = o.hi; if (o.hi == 1) v = d > 0 ? !os::cfgInt(o.key, o.def) : v;
    os::setCfg(o.key, std::to_string(v)); os::applyLight(); os::invalidate(o.key[0] == 'd' ? Refresh::Full : Refresh::Fast); }
public:
  const char* title() override { return "Settings"; }
  void enter() override {
    lv.count = N + 2; lv.rowH = 76;
    lv.drawRow = [this](Canvas& c, int i, int, int y, int w, int, bool sel) {
      if (i == N) { c.fillText("Wi-Fi network", 30, y + 34, sel ? font_ui_bold : font_ui); std::string s = os::cfg("ssid"); c.fillText(s.empty() ? "not set: use Transfer + phone app" : s, 30, y + 62, font_small); return; }
      if (i == N + 1) { c.fillText("Forget paired phone", 30, y + 34, sel ? font_ui_bold : font_ui); c.fillText(os::cfg("token").empty() ? "no phone paired" : "a phone is paired", 30, y + 62, font_small); return; }
      c.fillText(OPTS[i].label, 30, y + 34, sel ? font_ui_bold : font_ui); c.fillText(OPTS[i].note, 30, y + 62, font_small);
      std::string v = val(i); int bx = w - 170;
      if (OPTS[i].hi > 1) { ui::button(c, bx, y + 14, 44, 44, "-"); ui::button(c, bx + 110, y + 14, 44, 44, "+"); c.textCentered(v.c_str(), bx + 77, y + 44, font_ui_bold); }
      else ui::button(c, bx + 40, y + 14, 110, 44, v.c_str(), v == "on");
    };
    lv.onPick = [this](int i) { if (i == N + 1) { os::setCfg("token", ""); os::toast("Pairing cleared"); } else if (i < N) adj(i, 1); };
  }
  void draw(Canvas& c) override { ui::header(c, "Settings"); lv.draw(c); }
  void event(const Event& e) override {
    if (ui::hitBack(e)) { os::back(); return; }
    if (e.type == Event::Tap && e.y >= lv.y0) {
      int idx = lv.page * lv.perPage() + (e.y - lv.y0) / lv.rowH;
      if (idx < N && OPTS[idx].hi > 1 && e.x > SCREEN_W - 180) { lv.sel = idx; adj(idx, e.x < SCREEN_W - 100 ? -1 : 1); return; }
    }
    if ((e.type == Event::Button || e.type == Event::ButtonRepeat) && (e.btn == Btn::Left || e.btn == Btn::Right) && lv.sel < N) { adj(lv.sel, e.btn == Btn::Left ? -1 : 1); return; }
    lv.event(e);
  }
};
}
App* newSettings() { return new Settings(); }
