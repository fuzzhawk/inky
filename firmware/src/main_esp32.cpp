#ifndef INKY_SIM
#include <Arduino.h>
#include "core/os.h"
void inkyStart();
std::string inkyCfg(const char* k) { return os::cfg(k); }
void setup() { inkyStart(); }
void loop() { os::step(); delay(5); }   // Arduino loop runs on core 1; fetch/server threads are pinned to core 0
#endif
