#include "apps.h"
#include "../core/ui.h"
#include <math.h>

namespace {
struct Tile { const char* name; const char* sub; App* (*make)(); void (*icon)(Canvas&, int, int); };
void icFeed(Canvas& c, int x, int y) { for (int i = 0; i < 4; i++) { c.fillRect(x, y + i * 16, 14, 10); c.fillRect(x + 20, y + i * 16 + 2, 44 - (i % 2) * 12, 6); } }
void icBook(Canvas& c, int x, int y) { c.strokeRect(x, y, 30, 60, BLACK, 3); c.strokeRect(x + 30, y, 30, 60, BLACK, 3); for (int i = 0; i < 4; i++) { c.hline(x + 6, y + 14 + i * 10, 18); c.hline(x + 36, y + 14 + i * 10, 18); } }
void icMines(Canvas& c, int x, int y) { c.circle(x + 30, y + 32, 16, BLACK, true); for (int a = 0; a < 4; a++) { c.line(x + 30, y + 6, x + 30, y + 58, BLACK, 3); c.line(x + 4, y + 32, x + 56, y + 32, BLACK, 3); c.line(x + 12, y + 14, x + 48, y + 50, BLACK, 3); c.line(x + 48, y + 14, x + 12, y + 50, BLACK, 3); } c.circle(x + 24, y + 26, 4, WHITE, true); }
void icLife(Canvas& c, int x, int y) { static const char* g[] = {".#...", "..#..", "###..", ".....", "...##"}; for (int j = 0; j < 5; j++) for (int i = 0; i < 5; i++) if (g[j][i] == '#') c.fillRect(x + i * 13, y + j * 13, 11, 11); else c.strokeRect(x + i * 13, y + j * 13, 11, 11); }
void icLab(Canvas& c, int x, int y) { c.strokeRect(x + 22, y, 18, 26, BLACK, 3); c.line(x + 22, y + 26, x + 4, y + 60, BLACK, 3); c.line(x + 40, y + 26, x + 58, y + 60, BLACK, 3); c.hline(x + 4, y + 60, 55); c.hline(x + 4, y + 59, 55); c.fillGray(x + 14, y + 42, 34, 16, 10); }
void icVideo(Canvas& c, int x, int y) { c.strokeRect(x, y + 6, 62, 48, BLACK, 3); for (int i = 0; i < 18; i++) c.hline(x + 22, y + 21 + i, 18 - i); }
void icXfer(Canvas& c, int x, int y) { for (int r = 12; r <= 36; r += 12) for (int a = -r; a <= r; a++) { int b = (int)sqrtf((float)(r * r - a * a)); c.setPixel(x + 30 + a, y + 46 - b, BLACK); c.setPixel(x + 30 + a, y + 47 - b, BLACK); } c.circle(x + 30, y + 50, 5, BLACK, true); }
void icSet(Canvas& c, int x, int y) { c.circle(x + 30, y + 30, 22, BLACK, true); c.circle(x + 30, y + 30, 9, WHITE, true); for (int i = 0; i < 8; i++) { float a = i * 0.785f; c.fillRect(x + 30 + (int)(cosf(a) * 26) - 5, y + 30 + (int)(sinf(a) * 26) - 5, 10, 10); } }
App* mkVideoLib() { return newLibrary("video", "Video"); }
App* mkBooks() { return newLibrary(); }
const Tile TILES[] = {
  {"Feed", "world news", newFeed, icFeed}, {"Library", "epub pdf txt", mkBooks, icBook},
  {"Mines", "logic game", newMines, icMines}, {"Life", "automaton", newLife, icLife},
  {"Lab", "push the panel", newLab, icLab}, {"Video", "1-bit clips", mkVideoLib, icVideo},
  {"Transfer", "phone sync", newTransfer, icXfer}, {"Settings", "light, wifi", newSettings, icSet},
};
constexpr int N = sizeof(TILES) / sizeof(TILES[0]);

class Launcher : public App {
  int sel = 0;
  static constexpr int TW = 220, TH = 160, GX = 13, GY0 = 90;
  void rect(int i, int& x, int& y) { x = GX + (i % 2) * (TW + 14); y = GY0 + (i / 2) * (TH + 14); }
public:
  const char* title() override { return "inky"; }
  void draw(Canvas& c) override {
    ui::header(c, "inky", nullptr, false);
    for (int i = 0; i < N; i++) {
      int x, y; rect(i, x, y);
      c.roundRect(x, y, TW, TH, 14, BLACK); c.roundRect(x + 1, y + 1, TW - 2, TH - 2, 13, BLACK);
      if (i == sel) c.roundRect(x + 5, y + 5, TW - 10, TH - 10, 10, BLACK);
      TILES[i].icon(c, x + TW / 2 - 31, y + 18);
      c.textCentered(TILES[i].name, x + TW / 2, y + 112, font_ui_bold);
      c.textCentered(TILES[i].sub, x + TW / 2, y + 138, font_small);
    }
  }
  void event(const Event& e) override {
    if (e.type == Event::Tap) {
      for (int i = 0; i < N; i++) { int x, y; rect(i, x, y); if (ui::inRect(e, x, y, TW, TH)) { sel = i; os::launch(TILES[i].make()); return; } }
    }
    if (e.type == Event::Button) {
      int s = sel;
      if (e.btn == Btn::Right || e.btn == Btn::Down) s = (sel + (e.btn == Btn::Down ? 2 : 1)) % N;
      if (e.btn == Btn::Left || e.btn == Btn::Up) s = (sel - (e.btn == Btn::Up ? 2 : 1) + N) % N;
      if (e.btn == Btn::Ok) { os::launch(TILES[sel].make()); return; }
      if (s != sel) { sel = s; os::invalidate(Refresh::Fast); }
    }
  }
};
}
App* newLauncher() { return new Launcher(); }
