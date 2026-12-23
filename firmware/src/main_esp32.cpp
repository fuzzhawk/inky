// Device entry point. Boot order matters: the crash report must be read before anything else logs.
#ifndef INKY_SIM
#include <Arduino.h>
#include "core/runtime.h"
#include "core/log.h"
#include "hal/hal.h"

SET_LOOP_TASK_STACK_SIZE(64 * 1024);   // Lua's parser and error tracebacks recurse on the C stack

void setup() {
  logx::begin();
  int streak = logx::bootReport();
  hal::otaBootCheck();   // before the drivers start: a new firmware that crashes here still gets counted and undone
  hal::init();
  logx::attachSd();
  rt::init(streak);
}
void loop() {
  rt::step();
  // a serial monitor usually attaches after boot: replay the log kept in memory when one appears
  static bool host = false; bool h = hal::serialHost();
  if (h && !host) { Serial.println("---- inky log so far ----"); Serial.print(logx::text(0, 0, 300).c_str()); Serial.println("---- end of replay ----"); }
  host = h;
}
#endif
