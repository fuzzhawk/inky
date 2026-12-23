#pragma once
// The native runtime: owns the screen canvas, turns raw input into gestures, runs the Lua UI or safe mode,
// serves the phone API, and handles sleep, reload and crash recovery.
#include "canvas.h"
#include "../hal/hal.h"
#include <string>
#include <functional>

namespace rt {
void init(int crashStreak);
void step();                         // one main-loop iteration
Canvas& screen();
void show(Refresh mode);             // push the screen canvas (Full is forced after a Gray refresh)
uint32_t lastPushMs();
uint32_t pushes(Refresh m);
void requestReload();                // restart the script runtime after this step
void requestSleep();                 // sleep screen + deep sleep after this step
void restartSoon(const std::string& why);   // show why, then restart the device (after a firmware update)
void enterSafeMode(const std::string& reason);
bool safeMode();
// phone API server
bool serverStart();
void serverStop();
bool serverRunning();
std::string serverAddress();         // "192.168.1.20" or "" when off
std::string pairingCode();
bool apMode();
// run fn on the main loop (Lua is single-threaded); blocks the caller up to timeoutMs. False on timeout.
bool onMain(const std::function<void()>& fn, uint32_t timeoutMs = 15000);
void inject(const std::string& type, int x, int y, const std::string& name);   // synthetic input (tests, console)
uint32_t idleMs();
void poke();                         // run a script step now (after console code)
void applyTimezone();                // apply the tz_min setting (minutes east of UTC)
}
