#pragma once
#include "../hal.h"
struct SimStats { int pushes[4] = {0, 0, 0, 0}; };
extern SimStats g_simStats;
void simQueue(RawInput r);
uint32_t simNow();
bool simScreenshot(const char* path);
