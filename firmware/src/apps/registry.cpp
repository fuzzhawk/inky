#include "apps.h"
#include "../core/ui.h"
#include <stdio.h>
#include <string.h>

namespace os {
void openFile(const std::string& p) {
  std::string e = fs::ext(p);
  if (e == "ivid") launch(newVideo(p));
  else if (e == "ink") launch(newPageImages(p));
  else launch(newReader(p));
}
}
// Power button: draw a calm sleep screen (stays visible with zero power on e-ink), then deep sleep.
void showSleepScreen() {
  Canvas& c = os::fb(); c.clear();
  uint32_t s = hal::millis() * 2654435761u | 1;
  for (int i = 0; i < 2600; i++) { s ^= s << 13; s ^= s >> 17; s ^= s << 5; int x = s % SCREEN_W, y = (s >> 9) % SCREEN_H; int r = 1 + (s >> 20) % 3; c.circle(x, y, r, BLACK, true); }
  c.fillRect(70, 330, 340, 140, WHITE); c.strokeRect(70, 330, 340, 140, BLACK, 3);
  c.textCentered("inky is asleep", SCREEN_W / 2, 395, font_title); c.textCentered("press power to wake", SCREEN_W / 2, 440, font_ui);
  os::present(Refresh::Full); hal::displaySleep(); hal::frontlight(0, 0); hal::deepSleep();
}
void inkyStart() {
  hal::init(); fs::mkdirs("books"); fs::mkdirs("video"); fs::mkdirs("feed"); fs::mkdirs("inky");
  os::applyLight(); os::launch(newLauncher());
}
