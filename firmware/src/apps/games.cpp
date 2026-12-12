// Turn/grid based games that suit e-ink: Mines (minesweeper-style logic game) and Life (cellular automaton).
#include "apps.h"
#include "../core/ui.h"
#include <stdlib.h>
#include <string.h>
#include <time.h>

namespace {
class Mines : public App {
  static constexpr int C = 12, R = 16, S = 38, OX = (SCREEN_W - C * S) / 2, OY = 100;
  uint8_t mine[R][C], open_[R][C], flag[R][C]; int cx = 0, cy = 0, mines = 30, flags = 0; bool over = false, won = false, first = true; uint32_t t0 = 0;
  bool flagMode = false;
  int near(int x, int y) { int n = 0; for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) { int a = x + i, b = y + j; if (a >= 0 && a < C && b >= 0 && b < R) n += mine[b][a]; } return n; }
  void reset() { memset(mine, 0, sizeof mine); memset(open_, 0, sizeof open_); memset(flag, 0, sizeof flag); over = won = false; first = true; flags = 0; }
  void plant(int sx, int sy) {
    srand(time(nullptr) ^ hal::millis()); int n = 0;
    while (n < mines) { int x = rand() % C, y = rand() % R; if (mine[y][x] || (abs(x - sx) <= 1 && abs(y - sy) <= 1)) continue; mine[y][x] = 1; n++; }
    first = false; t0 = hal::millis();
  }
  void reveal(int x, int y) {
    if (x < 0 || x >= C || y < 0 || y >= R || open_[y][x] || flag[y][x]) return;
    open_[y][x] = 1; if (mine[y][x]) { over = true; return; }
    if (!near(x, y)) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) reveal(x + i, y + j);
  }
  void act(int x, int y, bool asFlag) {
    if (over || won) { reset(); os::invalidate(Refresh::Full); return; }
    if (asFlag) { if (!open_[y][x]) { flag[y][x] ^= 1; flags += flag[y][x] ? 1 : -1; } }
    else {
      if (first) plant(x, y);
      if (open_[y][x] && near(x, y)) {   // chord: open neighbours if flags match
        int f = 0; for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) { int a = x + i, b = y + j; if (a >= 0 && a < C && b >= 0 && b < R) f += flag[b][a]; }
        if (f == near(x, y)) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) reveal(x + i, y + j);
      } else reveal(x, y);
      int closed = 0; for (int j = 0; j < R; j++) for (int i = 0; i < C; i++) closed += !open_[j][i];
      if (!over && closed == mines) won = true;
    }
    os::invalidate(over || won ? Refresh::Full : Refresh::Fast); os::settleLater(1200);
  }
public:
  Mines() { reset(); }
  const char* title() override { return "Mines"; }
  void draw(Canvas& c) override {
    char r[32]; snprintf(r, sizeof r, "flags %d/%d", flags, mines); ui::header(c, "Mines", r);
    for (int y = 0; y < R; y++) for (int x = 0; x < C; x++) {
      int px = OX + x * S, py = OY + y * S;
      if (!open_[y][x] && !(over && mine[y][x])) {
        c.fillGray(px + 2, py + 2, S - 4, S - 4, 5); c.strokeRect(px + 1, py + 1, S - 2, S - 2);
        if (flag[y][x]) { c.fillRect(px + 13, py + 8, 3, 22); for (int k = 0; k < 9; k++) c.vline(px + 16 + k, py + 8 + k / 2, 10 - k); }
      } else if (mine[y][x]) { c.circle(px + S / 2, py + S / 2, 10, BLACK, true); c.line(px + 6, py + S / 2, px + S - 6, py + S / 2, BLACK, 2); c.line(px + S / 2, py + 6, px + S / 2, py + S - 6, BLACK, 2); }
      else { c.strokeRect(px, py, S, S); int n = near(x, y); if (n) { char b[2] = {(char)('0' + n), 0}; c.textCentered(b, px + S / 2, py + 28, n > 2 ? font_ui_bold : font_ui); } }
      if (x == cx && y == cy) { c.strokeRect(px + 3, py + 3, S - 6, S - 6, INVERT, 3); }
    }
    int by = OY + R * S + 14;
    if (over || won) c.textCentered(won ? "Cleared! Tap to play again." : "Boom. Tap to play again.", SCREEN_W / 2, by + 30, font_ui_bold);
    else { ui::button(c, 30, by, 200, 50, flagMode ? "Mode: FLAG" : "Mode: dig", flagMode); c.fillText("long-press = flag", 260, by + 33, font_small); }
  }
  void event(const Event& e) override {
    if (ui::hitBack(e)) { os::back(); return; }
    int by = OY + R * S + 14;
    if ((e.type == Event::Tap || e.type == Event::LongPress) && e.y >= OY && e.y < OY + R * S && e.x >= OX && e.x < OX + C * S) {
      cx = (e.x - OX) / S; cy = (e.y - OY) / S; act(cx, cy, flagMode != (e.type == Event::LongPress)); return;
    }
    if (e.type == Event::Tap && (over || won)) { act(0, 0, false); return; }
    if (e.type == Event::Tap && ui::inRect(e, 30, by, 200, 50)) { flagMode = !flagMode; os::invalidate(Refresh::Fast); return; }
    if (e.type == Event::Button || e.type == Event::ButtonRepeat) {
      if (e.btn == Btn::Left) cx = (cx + C - 1) % C; if (e.btn == Btn::Right) cx = (cx + 1) % C;
      if (e.btn == Btn::Up) cy = (cy + R - 1) % R; if (e.btn == Btn::Down) cy = (cy + 1) % R;
      if (e.btn == Btn::Ok) { act(cx, cy, flagMode); return; }
      os::invalidate(Refresh::Fast); os::settleLater(1500);
    }
  }
};

// Life: Conway's rules on a torus. Runs as an e-ink "fidget": tap cells to seed, buttons change speed.
class Life : public App {
  static constexpr int CW = 60, CH = 92, S = 8, OY = ui::HEADER_H + 6;
  uint8_t a[CH][CW], b[CH][CW]; bool run = true; uint32_t next = 0; int gen = 0, speed = 1;   // speed index into delays
  const uint32_t delays[4] = {0, 250, 1000, 5000};
  void seed() { srand(hal::millis() ^ time(nullptr)); for (int y = 0; y < CH; y++) for (int x = 0; x < CW; x++) a[y][x] = rand() % 5 == 0; gen = 0; }
  void stepLife() {
    for (int y = 0; y < CH; y++) for (int x = 0; x < CW; x++) {
      int n = 0; for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) if (i || j) n += a[(y + j + CH) % CH][(x + i + CW) % CW];
      b[y][x] = n == 3 || (n == 2 && a[y][x]);
    }
    memcpy(a, b, sizeof a); gen++;
  }
  void cells(Canvas& c) {
    c.fillRect(0, OY, SCREEN_W, CH * S, WHITE);
    for (int y = 0; y < CH; y++) for (int x = 0; x < CW; x++) if (a[y][x]) c.fillRect(x * S + 1, OY + y * S + 1, S - 1, S - 1);
  }
public:
  Life() { seed(); }
  const char* title() override { return "Life"; }
  void draw(Canvas& c) override {
    char r[40]; snprintf(r, sizeof r, "gen %d", gen); ui::header(c, run ? "Life \xE2\x96\xB6" : "Life \xE2\x80\x96", r); cells(c);
  }
  void tick() override {
    if (!run || hal::millis() < next) return;
    stepLife(); next = hal::millis() + delays[speed];
    Canvas& c = os::fb(); cells(c);
    char r[40]; snprintf(r, sizeof r, "gen %d", gen); c.fillRect(SCREEN_W - 160, 0, 160, ui::HEADER_H, BLACK); c.fillText(r, SCREEN_W - 16 - Canvas::measureText(r, font_ui), 40, font_ui, WHITE);
    os::present(Refresh::Fast);
    if (gen % 40 == 0) os::settleLater(10);   // periodic clean-up of ghosting
  }
  void event(const Event& e) override {
    if (ui::hitBack(e)) { os::back(); return; }
    if (e.type == Event::Tap && e.y >= OY) { int x = e.x / S, y = (e.y - OY) / S; if (x < CW && y < CH) { a[y][x] ^= 1; for (int k = 0; k < 4; k++) { int dx[] = {1, -1, 0, 0}, dy[] = {0, 0, 1, -1}; a[(y + dy[k] + CH) % CH][(x + dx[k] + CW) % CW] ^= rand() & 1; } os::invalidate(Refresh::Fast); } }
    if (e.type == Event::Tap && e.y < ui::HEADER_H && e.x > 120) { run = !run; os::invalidate(Refresh::Fast); }
    if (e.type == Event::LongPress) { seed(); os::invalidate(Refresh::Full); }
    if (e.type == Event::Button) {
      if (e.btn == Btn::Ok) { run = !run; os::invalidate(Refresh::Fast); }
      if (e.btn == Btn::Up) speed = speed > 0 ? speed - 1 : 0; if (e.btn == Btn::Down) speed = speed < 3 ? speed + 1 : 3;
      if (e.btn == Btn::Right && !run) { stepLife(); os::invalidate(Refresh::Fast); }
      if (e.btn == Btn::Left) { seed(); os::invalidate(Refresh::Full); }
      if (e.btn == Btn::Up || e.btn == Btn::Down) os::toast(speed == 0 ? "Speed: max" : speed == 1 ? "Speed: 4/s" : speed == 2 ? "Speed: 1/s" : "Speed: sleepy");
    }
  }
};
}
App* newMines() { return new Mines(); }
App* newLife() { return new Life(); }
