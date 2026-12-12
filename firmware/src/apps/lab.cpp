// Lab: hardware stress tests. Refresh timing, 3D animation, gray dithering/ghosting, touch sampling, auto-scroll.
#include "apps.h"
#include "../core/ui.h"
#include <math.h>
#include <stdio.h>
#include <vector>
#include <string>

namespace {
enum Test { MENU, TIMING, ANIM, GHOST, TOUCH, SCROLL };
const char* NAMES[] = {"", "Refresh timing", "3D + particles animation", "Gray ramp & ghosting", "Touch sampling", "Scroll stress"};
const char* DESC[] = {"", "Times Full / Partial / Fast pushes", "Max fps on the fast waveform", "Bayer gray levels, invert flashes", "Trail + sample rate", "Auto-scroll a text strip like the feed"};

class Lab : public App {
  Test t = MENU; ui::ListView lv; uint32_t start = 0; int frames = 0;
  std::vector<std::string> results; int phase = 0;
  float ang = 0; struct P { float x, y, vx, vy; }; std::vector<P> parts; Refresh animMode = Refresh::Fast;
  int lastTx = -1, lastTy = -1, samples = 0; uint32_t sampleT0 = 0;
  Canvas strip; int sy = 0;
  void fps(Canvas& c, const char* extra = "") {
    char b[80]; float s = (hal::millis() - start) / 1000.f;
    snprintf(b, sizeof b, " %d frames  %.1f fps  push %u ms %s ", frames, s > 0 ? frames / s : 0.f, os::lastPushMs(), extra);
    c.fillRect(0, SCREEN_H - 36, SCREEN_W, 36, BLACK); c.fillText(b, 12, SCREEN_H - 11, font_small, WHITE);
  }
  void begin(Test n) {
    t = n; start = hal::millis(); frames = 0; phase = 0; results.clear();
    if (n == ANIM) { parts.clear(); for (int i = 0; i < 14; i++) parts.push_back({(float)(40 + i * 29), (float)(480 + (i * 37) % 200), (float)(90 + i * 13 % 70) * (i % 2 ? 1 : -1), (float)(120 + i * 17 % 90)}); }
    if (n == TOUCH) { samples = 0; sampleT0 = hal::millis(); lastTx = -1; }
    if (n == SCROLL) {
      strip.resize(SCREEN_W, SCREEN_H * 3); strip.clear(); int y = 10;
      for (int i = 0; y < SCREEN_H * 3 - 60; i++) { char b[48]; snprintf(b, sizeof b, "Card %d", i); strip.fillText(b, 24, y + 30, font_ui_bold);
        y += 36 + strip.textBox("The quick brown fox jumps over the lazy dog while the e-ink panel tries its best to keep up with scrolling.", 24, y + 36, 432, font_ui, 3); strip.hline(24, y + 20, 432); y += 30; }
      sy = 0;
    }
    os::invalidate(Refresh::Full);
  }
  void drawCube(Canvas& c, float a) {
    static const float V[8][3] = {{-1, -1, -1}, {1, -1, -1}, {1, 1, -1}, {-1, 1, -1}, {-1, -1, 1}, {1, -1, 1}, {1, 1, 1}, {-1, 1, 1}};
    static const int E[12][2] = {{0, 1}, {1, 2}, {2, 3}, {3, 0}, {4, 5}, {5, 6}, {6, 7}, {7, 4}, {0, 4}, {1, 5}, {2, 6}, {3, 7}};
    int px[8], py[8];
    for (int i = 0; i < 8; i++) {
      float x = V[i][0], y = V[i][1], z = V[i][2];
      float x1 = x * cosf(a) - z * sinf(a), z1 = x * sinf(a) + z * cosf(a);
      float y1 = y * cosf(a * 0.7f) - z1 * sinf(a * 0.7f), z2 = y * sinf(a * 0.7f) + z1 * cosf(a * 0.7f);
      float k = 150 / (z2 + 4); px[i] = SCREEN_W / 2 + (int)(x1 * k * 1.6f); py[i] = 260 + (int)(y1 * k * 1.6f);
    }
    for (auto& e : E) c.line(px[e[0]], py[e[0]], px[e[1]], py[e[1]], BLACK, 3);
  }
public:
  const char* title() override { return "Lab"; }
  bool wantsBackButton() override { return true; }
  void enter() override {
    lv.count = 5; lv.rowH = 96;
    lv.drawRow = [](Canvas& c, int i, int, int y, int, int, bool sel) { c.fillText(NAMES[i + 1], 30, y + 42, sel ? font_ui_bold : font_ui); c.fillText(DESC[i + 1], 30, y + 72, font_small); };
    lv.onPick = [this](int i) { begin((Test)(i + 1)); };
  }
  void draw(Canvas& c) override {
    if (t == MENU) { ui::header(c, "Lab"); lv.draw(c); return; }
    ui::header(c, NAMES[t]);
    if (t == TIMING) {
      int y = 120; c.fillText("Pushing frames in each mode\xE2\x80\xA6", 30, y, font_ui);
      for (auto& r : results) { y += 40; c.fillText(r, 24, y, font_small); }
      if (phase >= 3) c.textBox("Fast mode fps is the ceiling for scrolling, games and video. Tap to run again.", 30, y + 60, 420, font_ui);
    }
    if (t == GHOST) {
      for (int l = 0; l <= 16; l++) { c.fillGray(20 + (l % 4) * 110, 90 + (l / 4) * 70, 100, 60, l); char b[8]; snprintf(b, sizeof b, "%d", l); c.fillRect(22 + (l % 4) * 110, 92 + (l / 4) * 70, 26, 22, WHITE); c.fillText(b, 24 + (l % 4) * 110, 110 + (l / 4) * 70, font_small); }
      for (int i = 0; i < 6; i++) for (int j = 0; j < 6; j++) if ((i + j + phase) % 2) c.fillRect(20 + i * 40, 460 + j * 40, 40, 40);
      c.textBox("Tap: invert checkerboard with FAST, then look for ghosts. Long-press: full refresh.", 270, 470, 190, font_small);
      c.fillText("Aa 14px small", 20, 730, font_small); c.fillText("Aa body serif", 200, 730, font_body);
    }
    if (t == TOUCH) c.textBox("Draw with your finger. Long-press to clear.", 30, 100, 420, font_ui);
    if (t == ANIM || t == SCROLL) fps(c);
  }
  void tick() override {
    Canvas& c = os::fb();
    if (t == TIMING && phase < 3) {
      Refresh modes[3] = {Refresh::Full, Refresh::Partial, Refresh::Fast}; const char* mn[3] = {"Full", "Partial", "Fast"};
      int n = phase == 0 ? 3 : 8; uint32_t tot = 0, mx = 0, mnv = 99999;
      for (int i = 0; i < n; i++) { c.fillRect(30, 600, 420, 60, (i & 1) ? BLACK : WHITE); os::present(modes[phase]); uint32_t m = os::lastPushMs(); tot += m; mx = m > mx ? m : mx; mnv = m < mnv ? m : mnv; }
      char b[96]; snprintf(b, sizeof b, "%-8s avg %4u  min %4u  max %4u ms  (%.1f fps)", mn[phase], tot / n, mnv, mx, 1000.f * n / (tot ? tot : 1));
      results.push_back(b); hal::log("lab %s", b); phase++; os::invalidate(phase == 3 ? Refresh::Full : Refresh::Fast);
    }
    if (t == ANIM) {
      float dt = std::max<uint32_t>(os::lastPushMs(), 16) / 1000.f; ang += dt * 1.6f;
      c.fillRect(0, ui::HEADER_H, SCREEN_W, SCREEN_H - ui::HEADER_H - 36, WHITE);
      drawCube(c, ang);
      for (auto& p : parts) { p.x += p.vx * dt; p.y += p.vy * dt; p.vy += 600 * dt;
        if (p.x < 12 || p.x > SCREEN_W - 12) { p.vx = -p.vx; p.x = p.x < 12 ? 12 : SCREEN_W - 12; }
        if (p.y < ui::HEADER_H + 14) { p.y = ui::HEADER_H + 14; p.vy = fabsf(p.vy); }
        if (p.y > SCREEN_H - 50) { p.y = SCREEN_H - 50; p.vy = -fabsf(p.vy) * 0.98f; if (fabsf(p.vy) < 200) p.vy = -700; }
        c.circle((int)p.x, (int)p.y, 11, BLACK, true); c.circle((int)p.x - 3, (int)p.y - 3, 3, WHITE, true); }
      frames++; fps(c, animMode == Refresh::Fast ? "FAST" : "PARTIAL"); os::present(animMode);
    }
    if (t == SCROLL) {
      sy += 24; if (sy > strip.height() - (SCREEN_H - ui::HEADER_H - 36)) sy = 0;
      c.blitRows(strip, sy, ui::HEADER_H, SCREEN_H - ui::HEADER_H - 36); frames++; fps(c, "auto-scroll 24px"); os::present(Refresh::Fast);
    }
  }
  void event(const Event& e) override {
    if (ui::hitBack(e) || (e.type == Event::Button && e.btn == Btn::Back)) { if (t == MENU) os::back(); else { t = MENU; os::invalidate(Refresh::Full); } return; }
    if (t == MENU) { lv.event(e); return; }
    if (t == TIMING && e.type == Event::Tap && phase >= 3) begin(TIMING);
    if (t == ANIM && (e.type == Event::Tap || (e.type == Event::Button && e.btn == Btn::Ok))) { animMode = animMode == Refresh::Fast ? Refresh::Partial : Refresh::Fast; start = hal::millis(); frames = 0; }
    if (t == GHOST) { if (e.type == Event::Tap) { phase++; os::invalidate(Refresh::Fast); } if (e.type == Event::LongPress) os::invalidate(Refresh::Full); }
    if (t == TOUCH) {
      if (e.type == Event::LongPress) { os::invalidate(Refresh::Full); return; }
      if (e.type == Event::DragStart || e.type == Event::Tap) { lastTx = e.x; lastTy = e.y; }
      if (e.type == Event::Drag) {
        Canvas& c = os::fb(); if (lastTx >= 0) c.line(lastTx, lastTy, e.x, e.y, BLACK, 4); lastTx = e.x; lastTy = e.y; samples++;
        char b[64]; float s = (hal::millis() - sampleT0) / 1000.f; snprintf(b, sizeof b, " %d samples, %.0f/s ", samples, s > 0 ? samples / s : 0.f);
        c.fillRect(0, SCREEN_H - 36, SCREEN_W, 36, BLACK); c.fillText(b, 12, SCREEN_H - 11, font_small, WHITE); os::present(Refresh::Fast);
      }
    }
  }
};
}
App* newLab() { return new Lab(); }
