#pragma once
#include "os.h"
#include <functional>

namespace ui {
constexpr int HEADER_H = 64;
void header(Canvas& c, const char* title, const char* right = nullptr, bool backArrow = true);
bool hitBack(const Event& e);   // tap in the header's back zone
void button(Canvas& c, int x, int y, int w, int h, const char* label, bool inverted = false);
bool inRect(const Event& e, int x, int y, int w, int h);

// Paged list: e-ink friendly (flip pages, no smooth scroll). Buttons move selection.
struct ListView {
  int y0 = HEADER_H, rowH = 72, sel = 0, page = 0;
  int count = 0;
  std::function<void(Canvas&, int idx, int x, int y, int w, int h, bool selected)> drawRow;
  std::function<void(int idx)> onPick;
  std::function<void(int idx)> onHold;
  int perPage() const { return (SCREEN_H - y0 - 40) / rowH; }
  int pages() const { return count ? (count + perPage() - 1) / perPage() : 1; }
  void draw(Canvas& c);
  bool event(const Event& e);  // returns true if handled (redraw requested internally)
};
}
