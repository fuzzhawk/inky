#pragma once
#include "gfx.h"
#include "../hal/hal.h"
#include <string>
#include <vector>
#include <map>

struct Event {
  enum Type : uint8_t { Tap, LongPress, DragStart, Drag, DragEnd, Button, ButtonRepeat } type;
  int x = 0, y = 0;     // current point
  int dx = 0, dy = 0;   // Drag*: offset since start; Drag: also see ddy
  int ddy = 0;          // Drag: delta since previous Drag event
  float vy = 0;         // DragEnd: release velocity, px/s
  Btn btn = Btn::None;
};

class App {
public:
  virtual ~App() {}
  virtual const char* title() = 0;
  virtual void enter() {}
  virtual void exit() {}
  virtual void event(const Event&) {}
  virtual void tick() {}                // called every loop iteration (~every 10 ms)
  virtual void draw(Canvas& c) = 0;     // full redraw into the screen canvas
  virtual bool wantsBackButton() { return false; } // true: app handles Back itself
};

namespace os {
  Canvas& fb();
  void invalidate(Refresh mode = Refresh::Partial);  // schedule draw() + push
  void present(Refresh mode);                        // push fb() as-is right now (app drew directly)
  void settleLater(uint32_t ms = 350);               // after fast frames: clean refresh when idle
  void launch(App* app);                             // push on stack (takes ownership)
  void back();                                       // pop current app
  App* current();
  void step();                                       // one main-loop iteration
  void toast(const std::string& msg);                // small overlay message, drawn on next frame
  uint32_t lastPushMs();                             // duration of last displayPush
  std::string path(const std::string& rel);          // SD root + rel
  void openFile(const std::string& rel);             // pick an app by extension (reader, video)

  // settings (persisted to /inky/settings.txt)
  std::string cfg(const std::string& k, const std::string& def = "");
  int cfgInt(const std::string& k, int def);
  void setCfg(const std::string& k, const std::string& v);
  void applyLight();
}

namespace fs {
  bool read(const std::string& rel, std::string& out, size_t max = 64u << 20);
  bool write(const std::string& rel, const std::string& data);
  bool append(const std::string& rel, const std::string& data);
  bool remove(const std::string& rel);
  bool exists(const std::string& rel);
  long size(const std::string& rel);
  void mkdirs(const std::string& rel);
  struct Entry { std::string name; bool dir; long size; };
  std::vector<Entry> list(const std::string& rel);
  std::string ext(const std::string& name);  // lowercase, no dot
  std::string base(const std::string& name);
}
