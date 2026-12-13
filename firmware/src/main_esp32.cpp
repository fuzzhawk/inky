#ifndef INKY_SIM
#include <Arduino.h>
#include "core/os.h"
void inkyStart();
std::string inkyCfg(const char* k) { return os::cfg(k); }
void setup() { inkyStart(); Serial.println("boot: setup done, launcher queued"); }
void loop() {
  os::step(); delay(5);
  static uint32_t last = 0;   // heartbeat, so a serial log shows whether the main loop is still running
  if (millis() - last > 5000) { last = millis(); Serial.printf("alive %lus, heap %u, psram %u\n", millis() / 1000, ESP.getFreeHeap(), ESP.getFreePsram()); }
}   // Arduino loop runs on core 1; fetch/server threads are pinned to core 0
#endif
