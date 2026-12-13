#pragma once
// inky logging. Every line gets a sequence number, uptime, level and tag, and goes to:
//  - USB serial (when a monitor is attached)
//  - a RAM ring (PSRAM, ~96 KB) served at /api/log and shown by the on-device log viewer
//  - the SD card: /inky/logs/inky.log, rotated to inky.1.log .. inky.3.log at 256 KB (flushed every few
//    seconds, at once for warnings and errors)
//  - a small crash ring in RTC memory that survives a panic or watchdog reset, so the next boot can report
//    what happened right before the crash
// Breadcrumbs ("what is running now") are also kept in RTC memory and reported after a crash.
#include <stdint.h>
#include <string>
#include <vector>

namespace logx {
enum Level : uint8_t { Debug = 0, Info, Warn, Error, Fatal };
const char* levelName(int l);

void begin();                     // RAM ring + serial; before hal::init so early boot is captured
void attachSd();                  // start writing /inky/logs once the SD card is mounted
void write(Level l, const char* tag, const char* fmt, ...) __attribute__((format(printf, 3, 4)));
void vwrite(Level l, const char* tag, const char* fmt, va_list a);
void line(Level l, const char* tag, const std::string& msg);
void pump();                      // main loop: flush to SD when due
void flush();                     // write pending lines to SD now

struct Line { uint32_t seq, ms; uint8_t level; std::string tag, msg, wall; };
// lines with seq > since and level >= minLevel, oldest first (at most max)
std::vector<Line> since(uint32_t since, int minLevel = 0, size_t max = 400);
std::string format(const Line& l);
std::string text(uint32_t since = 0, int minLevel = 0, size_t max = 400);
uint32_t lastSeq();
uint32_t count(Level l);          // lines at this level since boot
void setMinSerial(Level l);
void setSdLevel(Level l);         // lowest level written to SD (default Info)

void crumb(const char* what);     // breadcrumb: kept in RTC memory, reported after a crash
const char* lastCrumb();
// Called at boot: classify the reset, log the previous crash (crumb + last lines) and keep the crash streak.
// Returns the number of consecutive crashed boots (0 = previous run ended normally).
int bootReport();
void markStable();                // the system ran long enough: reset the crash streak
std::string crashText();          // the crash report from this boot ("" if the last run did not crash)
}

#define LOGD(tag, ...) logx::write(logx::Debug, tag, __VA_ARGS__)
#define LOGI(tag, ...) logx::write(logx::Info, tag, __VA_ARGS__)
#define LOGW(tag, ...) logx::write(logx::Warn, tag, __VA_ARGS__)
#define LOGE(tag, ...) logx::write(logx::Error, tag, __VA_ARGS__)
#define LOGF(tag, ...) logx::write(logx::Fatal, tag, __VA_ARGS__)
