#ifndef INKY_SIM
#include <Arduino.h>
#include "core/os.h"
#include "hal/hal.h"
void inkyStart();
namespace hal { std::string touchDiag(); }
std::string inkyCfg(const char* k) { return os::cfg(k); }
void setup() { inkyStart(); Serial.println("boot: setup done, launcher queued"); }
void loop() {
  os::step(); delay(5);
  // when a serial monitor attaches (it usually misses the first second of boot), replay the log kept in memory
  static bool host = false; bool h = (bool)Serial;
  if (h && !host) { Serial.println("---- inky log so far ----"); Serial.print(hal::logTail().c_str()); Serial.println("---- end of replay ----"); }
  host = h;
  static uint32_t last = 0;   // heartbeat, so a serial log shows whether the main loop is still running
  if (millis() - last > 5000) { last = millis(); Serial.printf("alive %lus, heap %u, psram %u, %s\n", millis() / 1000, ESP.getFreeHeap(), ESP.getFreePsram(), hal::touchDiag().c_str()); }
}   // Arduino loop runs on core 1; fetch/server threads are pinned to core 0
#endif
