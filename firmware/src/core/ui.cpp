#include "ui.h"
#include <stdio.h>
namespace ui {
void header(Canvas& c, const char* title, const char* right, bool backArrow) {
  c.fillRect(0, 0, SCREEN_W, HEADER_H, BLACK);
  int x = 18;
  if (backArrow) { c.line(30, 32, 44, 18, WHITE, 3); c.line(30, 32, 44, 46, WHITE, 3); x = 64; }
  std::string t = title; while (Canvas::measureText(t.c_str(), font_ui_bold) > SCREEN_W - x - 110 && t.size() > 3) t.pop_back();
  c.fillText(t, x, 41, font_ui_bold, WHITE);
  char bat[16]; snprintf(bat, sizeof bat, "%d%%", hal::batteryPercent());
  const char* r = right ? right : bat;
  int rw = Canvas::measureText(r, font_ui);
  c.fillText(r, SCREEN_W - rw - 16, 40, font_ui, WHITE);
}
bool hitBack(const Event& e) { return e.type == Event::Tap && e.y < HEADER_H && e.x < 120; }
bool inRect(const Event& e, int x, int y, int w, int h) { return e.x >= x && e.x < x + w && e.y >= y && e.y < y + h; }
void button(Canvas& c, int x, int y, int w, int h, const char* label, bool inv) {
  c.roundRect(x, y, w, h, 10, BLACK, inv);
  if (!inv) { c.roundRect(x + 1, y + 1, w - 2, h - 2, 9, BLACK); }
  c.textCentered(label, x + w / 2, y + h / 2 + 7, font_ui, inv ? WHITE : BLACK);
}
void ListView::draw(Canvas& c) {
  int pp = perPage(); if (sel >= count) sel = count ? count - 1 : 0; page = sel / (pp ? pp : 1);
  for (int i = 0; i < pp; i++) {
    int idx = page * pp + i; if (idx >= count) break;
    int y = y0 + i * rowH;
    drawRow(c, idx, 0, y, SCREEN_W, rowH, idx == sel);
    c.hline(16, y + rowH - 1, SCREEN_W - 32, BLACK);
  }
  if (pages() > 1) {
    char b[32]; snprintf(b, sizeof b, "%d / %d", page + 1, pages());
    c.textCentered(b, SCREEN_W / 2, SCREEN_H - 12, font_small);
    c.fillText("\xE2\x80\xB9 prev", 16, SCREEN_H - 12, font_small);
    c.fillText("next \xE2\x80\xBA", SCREEN_W - 70, SCREEN_H - 12, font_small);
  }
}
bool ListView::event(const Event& e) {
  int pp = perPage();
  auto setSel = [&](int s) { if (s < 0) s = 0; if (s >= count) s = count - 1; if (s < 0) s = 0;
    bool pg = s / pp != sel / pp; sel = s; os::invalidate(pg ? Refresh::Partial : Refresh::Fast); };
  if (e.type == Event::Button || e.type == Event::ButtonRepeat) {
    switch (e.btn) {
      case Btn::Up: setSel(sel - 1); return true;
      case Btn::Down: setSel(sel + 1); return true;
      case Btn::Left: setSel(sel - pp); return true;
      case Btn::Right: setSel(sel + pp); return true;
      case Btn::Ok: if (e.type == Event::Button && count && onPick) onPick(sel); return true;
      default: return false;
    }
  }
  if (e.type == Event::DragEnd && abs(e.dy) > 60) { setSel(e.dy < 0 ? (page + 1) * pp : (page - 1) * pp); return true; }
  if ((e.type == Event::Tap || e.type == Event::LongPress) && e.y >= y0) {
    if (e.y > SCREEN_H - 40) { setSel(e.x < SCREEN_W / 2 ? (page - 1) * pp : (page + 1) * pp); return true; }
    int idx = page * pp + (e.y - y0) / rowH;
    if (idx < count) { sel = idx; if (e.type == Event::Tap ? (bool)onPick : (bool)onHold) (e.type == Event::Tap ? onPick : onHold)(idx); return true; }
  }
  return false;
}
}
