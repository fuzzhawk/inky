#include "log.h"
#include "../hal/hal.h"
#include <stdio.h>
#include <stdarg.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include <mutex>

bool vfsMkdirs(const std::string& abs);   // vfs.cpp
namespace logx {
namespace {
constexpr size_t RING = 96 * 1024;          // RAM ring (PSRAM)
constexpr size_t PENDING_MAX = 24 * 1024;   // unflushed SD bytes kept while the card is busy or missing
constexpr long ROTATE_AT = 256 * 1024;
constexpr uint32_t MAGIC = 0x1A4B5931;
std::recursive_mutex mu;
char* ring = nullptr; size_t ringLen = 0;   // linear buffer of records "seq\tms\tlevel\twall\ttag\tmsg\n"
uint32_t seq = 0, counts[5] = {0};
std::string pending; bool sdOn = false, flushNow = false; uint32_t lastFlush = 0;
Level minSerial = Debug, sdLevel = Info;
std::string crashReport;

void ringAdd(const std::string& rec) {
  if (!ring) { ring = (char*)hal::bigAlloc(RING); if (!ring) return; }
  if (rec.size() >= RING / 4) return;
  if (ringLen + rec.size() > RING) {          // drop the oldest quarter, on a line boundary
    size_t cut = RING / 4; while (cut < ringLen && ring[cut - 1] != '\n') cut++;
    memmove(ring, ring + cut, ringLen - cut); ringLen -= cut;
  }
  memcpy(ring + ringLen, rec.data(), rec.size()); ringLen += rec.size();
}
void persistAdd(const char* s) {               // RTC crash ring: circular text
  Persist& p = hal::persist(); size_t n = strlen(s);
  for (size_t i = 0; i < n; i++) { p.ring[p.ringHead] = s[i]; p.ringHead = (p.ringHead + 1) % sizeof p.ring; }
}
std::string wallNow() {
  time_t t = time(nullptr); if (t < 1700000000) return "";
  struct tm tm; localtime_r(&t, &tm); char b[20]; strftime(b, sizeof b, "%m-%d %H:%M:%S", &tm); return b;
}
std::string sdPath(int i) { std::string r = std::string(hal::fsRoot()) + "/inky/logs/inky"; return i ? r + "." + std::to_string(i) + ".log" : r + ".log"; }
}

const char* levelName(int l) { static const char* n[] = {"D", "I", "W", "E", "F"}; return l >= 0 && l < 5 ? n[l] : "?"; }

void begin() { std::lock_guard<std::recursive_mutex> l(mu); if (!ring) ring = (char*)hal::bigAlloc(RING); }
void setMinSerial(Level l) { minSerial = l; }
void setSdLevel(Level l) { sdLevel = l; }

void line(Level lv, const char* tag, const std::string& msgIn) {
  std::string msg = msgIn.size() > 600 ? msgIn.substr(0, 600) + "..." : msgIn;
  for (char& c : msg) if (c == '\n' || c == '\t') c = c == '\n' ? '|' : ' ';
  std::lock_guard<std::recursive_mutex> l(mu);
  uint32_t s = ++seq, ms = hal::millis(); counts[lv < 5 ? lv : 4]++;
  std::string wall = wallNow();
  char head[48]; snprintf(head, sizeof head, "%u\t%u\t%d\t", s, ms, (int)lv);
  ringAdd(std::string(head) + wall + "\t" + tag + "\t" + msg + "\n");
  char sl[700]; snprintf(sl, sizeof sl, "[%6u.%03u] %s %s: %s\n", ms / 1000, ms % 1000, levelName(lv), tag, msg.c_str());
  if (lv >= minSerial) hal::serialWrite(sl);
  char pl[140]; snprintf(pl, sizeof pl, "%u %s %s: %.100s\n", s, levelName(lv), tag, msg.c_str()); persistAdd(pl);
  if (lv >= sdLevel) {
    if (pending.size() > PENDING_MAX) pending.erase(0, pending.find('\n', pending.size() - PENDING_MAX) + 1);
    pending += (wall.empty() ? "" : wall + " ") + sl + "\n";
    if (lv >= Warn) flushNow = true;
  }
}
void vwrite(Level l, const char* tag, const char* fmt, va_list a) { char b[700]; vsnprintf(b, sizeof b, fmt, a); line(l, tag, b); }
void write(Level l, const char* tag, const char* fmt, ...) { va_list a; va_start(a, fmt); vwrite(l, tag, fmt, a); va_end(a); }

void attachSd() {
  if (!hal::sdMounted()) return;
  std::string dir = std::string(hal::fsRoot()) + "/inky";
  vfsMkdirs(dir + "/logs");
  { std::lock_guard<std::recursive_mutex> l(mu); sdOn = true; flushNow = true; }
  line(Info, "log", "---- boot " + std::to_string(hal::persist().bootCount) + " ----");
  flush();
}
void flush() {
  std::string out;
  { std::lock_guard<std::recursive_mutex> l(mu); if (!sdOn || pending.empty()) return; out.swap(pending); flushNow = false; }
  lastFlush = hal::millis();
  std::string p = sdPath(0);
  FILE* f = fopen(p.c_str(), "ab");
  if (!f) { std::lock_guard<std::recursive_mutex> l(mu); if (pending.size() < PENDING_MAX) pending.insert(0, out); return; }
  fwrite(out.data(), 1, out.size(), f); long size = ftell(f); fclose(f);
  if (size > ROTATE_AT) {
    remove(sdPath(3).c_str());
    for (int i = 2; i >= 0; i--) rename(sdPath(i).c_str(), sdPath(i + 1).c_str());
  }
}
void pump() {
  bool due; { std::lock_guard<std::recursive_mutex> l(mu); due = sdOn && !pending.empty() && (flushNow || hal::millis() - lastFlush > 5000); }
  if (due) flush();
}

std::vector<Line> since(uint32_t after, int minLevel, size_t max) {
  std::vector<Line> out; std::lock_guard<std::recursive_mutex> l(mu); if (!ring) return out;
  size_t p = 0;
  while (p < ringLen) {
    size_t e = p; while (e < ringLen && ring[e] != '\n') e++;
    std::string rec(ring + p, e - p); p = e + 1;
    size_t t[5]; size_t q = 0; int k = 0;
    for (; k < 5; k++) { size_t f = rec.find('\t', q); if (f == std::string::npos) break; t[k] = f; q = f + 1; }
    if (k < 5) continue;
    Line ln; ln.seq = strtoul(rec.c_str(), nullptr, 10); if (ln.seq <= after) continue;
    ln.level = atoi(rec.c_str() + t[1] + 1); if (ln.level < minLevel) continue;
    ln.ms = strtoul(rec.c_str() + t[0] + 1, nullptr, 10);
    ln.wall = rec.substr(t[2] + 1, t[3] - t[2] - 1); ln.tag = rec.substr(t[3] + 1, t[4] - t[3] - 1); ln.msg = rec.substr(t[4] + 1);
    out.push_back(ln);
  }
  if (out.size() > max) out.erase(out.begin(), out.end() - max);
  return out;
}
std::string format(const Line& l) {
  char h[64]; snprintf(h, sizeof h, "%u %s%s[%u.%03u] %s ", l.seq, l.wall.c_str(), l.wall.empty() ? "" : " ", l.ms / 1000, l.ms % 1000, levelName(l.level));
  return h + l.tag + ": " + l.msg;
}
std::string text(uint32_t after, int minLevel, size_t max) { std::string s; for (auto& l : since(after, minLevel, max)) s += format(l) + "\n"; return s; }
uint32_t lastSeq() { std::lock_guard<std::recursive_mutex> l(mu); return seq; }
uint32_t count(Level l) { return counts[l < 5 ? l : 4]; }

void crumb(const char* what) {
  Persist& p = hal::persist(); strncpy(p.crumb, what ? what : "", sizeof p.crumb - 1); p.crumb[sizeof p.crumb - 1] = 0;
}
const char* lastCrumb() { return hal::persist().crumb; }

int bootReport() {
  Persist& p = hal::persist();
  bool valid = p.magic == MAGIC;
  ResetKind k = hal::resetKind();
  std::string lastLines, crumbWas;
  if (valid) {
    crumbWas.assign(p.crumb, strnlen(p.crumb, sizeof p.crumb));
    for (size_t i = 0; i < sizeof p.ring; i++) { char c = p.ring[(p.ringHead + i) % sizeof p.ring]; if (c) lastLines += c; }
    size_t nl = lastLines.find('\n'); if (nl != std::string::npos) lastLines.erase(0, nl + 1);   // first line may be cut
  } else { memset(&p, 0, sizeof p); p.magic = MAGIC; }
  p.bootCount++;
  if (k == ResetKind::Crash || k == ResetKind::Brownout) p.crashStreak++;
  else if (k == ResetKind::PowerOn) p.crashStreak = 0;
  if (valid && (k == ResetKind::Crash || k == ResetKind::Brownout)) {
    crashReport = std::string("Previous run ended with: ") + hal::resetReason() + "\nWhile: " + (crumbWas.empty() ? "(unknown)" : crumbWas) +
                  "\nLast log lines before the reset:\n" + lastLines;
    write(Error, "crash", "previous run ended with %s while: %s (crash streak %u)", hal::resetReason(), crumbWas.empty() ? "(unknown)" : crumbWas.c_str(), p.crashStreak);
    size_t s = 0, n = 0;
    while (s < lastLines.size() && n < 40) { size_t e = lastLines.find('\n', s); if (e == std::string::npos) e = lastLines.size(); line(Error, "crash", "  | " + lastLines.substr(s, e - s)); s = e + 1; n++; }
  } else {
    write(Info, "boot", "reset: %s", hal::resetReason());
  }
  memset(p.ring, 0, sizeof p.ring); p.ringHead = 0; crumb("boot");
  return (int)p.crashStreak;
}
void markStable() { hal::persist().crashStreak = 0; }
std::string crashText() { return crashReport; }
}
