#include "update.h"
#include "version.h"
#include "jsonlite.h"
#include "vfs.h"
#include "zip.h"
#include "log.h"
#include "../hal/hal.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <algorithm>
#include <ctype.h>

#define STR2(x) #x
#define STR(x) STR2(x)
// Every inky firmware image carries this line; an upload without it (another project's firmware, the factory
// firmware) is refused. The scanner builds the search key at run time, so it doesn't find its own copy of the key.
extern "C" const char inky_firmware_marker[] __attribute__((used)) = "INKY-FW1;variant=" INKY_VARIANT ";api=" STR(INKY_API) ";";

namespace upd {
namespace {
const char* STATE = "system/state.json";
struct State { std::string active, previous; bool trial = false; int tries = 0; };
State g_st; bool g_loaded = false; std::string g_note; uint32_t g_healthySince = 0; bool g_healthy = false, g_trialDone = false, g_fwConfirmed = false;
std::string g_servedId;   // the package the VFS serves now ("" = factory)

State load() {
  State s; std::string t; JVal v;
  if (vfs::read(STATE, t, 16384) && jsonParse(t, v)) { s.active = v["active"].str(); s.previous = v["previous"].str(); s.trial = v["trial"].truthy(); s.tries = (int)v["tries"].num(); }
  return s;
}
void save(const State& s) {
  std::string t = "{\"active\":" + jsonQuote(s.active) + ",\"previous\":" + jsonQuote(s.previous) + ",\"trial\":" + (s.trial ? "true" : "false") +
                  ",\"tries\":" + std::to_string(s.tries) + "}\n";
  if (!vfs::write(STATE, t)) LOGW("update", "could not save %s", STATE);
}
State& st() { if (!g_loaded) { g_st = load(); g_loaded = true; } return g_st; }
bool readManifest(const std::string& text, System& s, std::string* err) {
  JVal v; std::string e;
  if (!jsonParse(text, v, &e)) { if (err) *err = "manifest.json is not valid JSON (" + e + ")"; return false; }
  if (v["name"].str() != "inky-system") { if (err) *err = "manifest.json is not an inky system package"; return false; }
  s.version = v["version"].str("?"); s.build = v["build"].str(); s.seq = (long)v["seq"].num(); s.api = (int)v["api"].num();
  return true;
}
bool pkgSystem(const std::string& id, System& s, std::string* why) {
  std::string t;
  if (id.empty() || !vfs::read("system/" + id + "/manifest.json", t, 1u << 20)) { if (why) *why = "its files are missing"; return false; }
  if (!readManifest(t, s, why)) return false;
  s.id = id; s.source = "package"; return true;
}
std::string safeId(long seq, const std::string& build) {
  std::string b; for (char c : build) if (isalnum((unsigned char)c) || c == '-' || c == '_') b += c;
  return "s" + std::to_string(seq) + (b.empty() ? "" : "-" + b.substr(0, 24));
}
bool usable(const std::string& id, System* out, std::string* why) {
  System s; if (!pkgSystem(id, s, why)) return false;
  if (s.api > INKY_API) { if (why) *why = "it needs firmware API " + std::to_string(s.api) + " (this firmware has " + std::to_string(INKY_API) + ")"; return false; }
  System f = factorySystem();
  if (s.seq <= f.seq) { if (why) *why = "the firmware's own system (r" + std::to_string(f.seq) + ") is as new or newer"; return false; }
  if (out) *out = s; return true;
}
void serve(const std::string& id) {
  g_servedId = id; vfs::setPackage(id.empty() ? "" : vfs::abs("system/" + id));
}
void countFiles(const std::string& rel, int& n) {
  for (auto& e : vfs::list(rel)) if (e.layer == 0) { if (e.dir) countFiles(rel + "/" + e.name, n); else n++; }
}
bool writeFile(const std::string& absPath, const std::string& data) {
  size_t s = absPath.rfind('/'); vfsMkdirs(absPath.substr(0, s));
  FILE* f = fopen(absPath.c_str(), "wb"); if (!f) return false;
  bool ok = fwrite(data.data(), 1, data.size(), f) == data.size(); ok = fclose(f) == 0 && ok; return ok;
}
void prune() {
  const State& s = st();
  for (auto& e : vfs::list("system")) {
    if (!e.dir || e.layer != 0 || e.name == s.active || e.name == s.previous) continue;
    if (vfs::removeTree("system/" + e.name)) LOGI("update", "removed old system package %s", e.name.c_str());
  }
}
}

System factorySystem() {
  static System s; static bool done = false;
  if (!done) {
    done = true; size_t n; const uint8_t* p = vfs::factoryFile("system.json", &n);
    if (!p || !readManifest(std::string((const char*)p, n), s, nullptr)) { s.version = INKY_VERSION; s.build = INKY_BUILD; s.seq = atol(INKY_SEQ); s.api = INKY_API; }
    s.source = "factory"; s.id = "";
  }
  return s;
}
System activeSystem() {
  System s; if (!g_servedId.empty() && pkgSystem(g_servedId, s, nullptr)) return s;
  return factorySystem();
}
void prepare() {
  g_loaded = false; State& s = st(); g_healthy = false; g_trialDone = false;
  if (s.active.empty()) { serve(""); return; }
  if (s.trial) {
    s.tries++; save(s);
    if (s.tries > 3) {
      LOGE("update", "system %s never ran a healthy minute in 3 tries: going back", s.active.c_str());
      std::string m; rollback(&m); g_note = "the new system kept failing, so inky went back: " + m;
      if (st().active.empty()) { serve(""); return; }
    } else LOGW("update", "system %s on trial: try %d of 3", s.active.c_str(), s.tries);
  }
  System sys; std::string why;
  if (usable(st().active, &sys, &why)) {
    if (g_servedId != sys.id) LOGI("update", "running system package %s (version %s, r%ld)", sys.id.c_str(), sys.version.c_str(), sys.seq);
    serve(sys.id);
  } else {
    static std::string lastWhy; if (why != lastWhy) { lastWhy = why; LOGW("update", "not using system package %s: %s; running the firmware's own system", st().active.c_str(), why.c_str()); }
    serve("");
  }
}
bool failed(const std::string& why) {
  State& s = st();
  if (!s.trial || s.active.empty() || g_servedId.empty()) return false;
  LOGE("update", "the new system %s failed (%s): going back", s.active.c_str(), why.c_str());
  std::string m; rollback(&m); g_note = "the new system failed (" + why + "), so inky went back: " + m;
  prepare(); return true;
}
void tick(bool healthy, bool shown) {
  uint32_t now = hal::millis();
  if (!healthy || !shown) g_healthy = false;
  else if (!g_healthy) { g_healthy = true; g_healthySince = now; }
  // firmware: a minute of the main loop with something on the screen (the shell or safe mode) is enough, because
  // then the device can still be reached and updated again
  if (!g_fwConfirmed && shown && now > 60000) { g_fwConfirmed = true; hal::otaConfirm(); }
  if (g_healthy && !g_trialDone && now - g_healthySince > 60000) {
    State& s = st(); g_trialDone = true;
    if (s.trial) { s.trial = false; s.tries = 0; save(s); LOGI("update", "system %s confirmed after a healthy minute", s.active.c_str()); }
  }
}
bool stage(const std::string& zipAbs, std::string* idOut, std::string* msg) {
  Zip z; if (!z.open(zipAbs)) { *msg = "not a zip file"; return false; }
  std::string mt; if (!z.read("manifest.json", mt)) { *msg = "the zip has no manifest.json: not an inky system package"; return false; }
  System s; if (!readManifest(mt, s, msg)) return false;
  if (s.api > INKY_API) { *msg = "this system needs firmware API " + std::to_string(s.api) + " but the firmware has " + std::to_string(INKY_API) + ": update the firmware first"; return false; }
  System f = factorySystem();
  if (s.seq <= f.seq) { *msg = "this system (r" + std::to_string(s.seq) + ") is not newer than the firmware's own (r" + std::to_string(f.seq) + ")"; return false; }
  JVal man; jsonParse(mt, man); const JVal& files = man["files"];
  std::string id = safeId(s.seq, s.build), rel = "system/" + id, tmpRel = rel + ".part";
  vfs::removeTree(tmpRel); vfs::mkdirs(tmpRel);
  std::string tmp = vfs::abs(tmpRel); int n = 0; long bytes = 0;
  for (auto& e : z.entries()) {
    const std::string& name = e.name;
    if (name.empty() || name.back() == '/') continue;
    bool ok = name == "manifest.json" || name.compare(0, 4, "sys/") == 0 || name.compare(0, 4, "web/") == 0;
    if (!ok || !vfs::valid(name)) { LOGW("update", "package: skipping %s (only sys/ and web/ are installed)", name.c_str()); continue; }
    std::string data;
    if (!z.read(name, data)) { *msg = "cannot unpack " + name + " (damaged zip?)"; vfs::removeTree(tmpRel); return false; }
    std::string want = files[name].str();
    if (!want.empty()) { Sha256 h; h.update(data.data(), data.size()); if (h.hex() != want) { *msg = name + " is damaged (checksum mismatch)"; vfs::removeTree(tmpRel); return false; } }
    if (!writeFile(tmp + "/" + name, data)) { *msg = "cannot write " + name + " on the SD card (full?)"; vfs::removeTree(tmpRel); return false; }
    n++; bytes += (long)data.size(); hal::feedWatchdog();
  }
  if (files.t == JVal::Obj) for (auto& kv : files.o) if (!z.find(kv.first)) { *msg = "the package is missing " + kv.first; vfs::removeTree(tmpRel); return false; }
  if (n < 2) { *msg = "the package holds no system files"; vfs::removeTree(tmpRel); return false; }
  if (vfs::isDir(rel) && rel != "system/" + g_servedId) vfs::removeTree(rel);
  else if (vfs::isDir(rel)) { vfs::removeTree("system/" + id + ".old"); vfs::rename(rel, "system/" + id + ".old"); }
  if (!vfs::rename(tmpRel, rel)) { *msg = "cannot move the package into place"; return false; }
  vfs::removeTree("system/" + id + ".old");
  LOGI("update", "system %s staged: %d files, %ld KB", id.c_str(), n, bytes / 1024);
  *idOut = id; *msg = s.version + " (r" + std::to_string(s.seq) + (s.build.empty() ? "" : ", " + s.build) + ")";
  return true;
}
void activate(const std::string& id, bool keepOverrides) {
  State& s = st();
  if (s.active != id) s.previous = s.active.empty() ? s.previous : s.active;
  if (s.previous == id) s.previous = "";
  s.active = id; s.trial = true; s.tries = 0; save(s);
  if (!keepOverrides) {
    char b[32]; time_t t = time(nullptr); struct tm tm; localtime_r(&t, &tm); strftime(b, sizeof b, "%Y%m%d-%H%M%S", &tm);
    int n = vfs::moveOverrides(std::string("backup/overrides-") + b);
    if (n) LOGW("update", "%d override file(s) moved aside to backup/overrides-%s so the new system is used whole", n, b);
  }
  prune(); LOGI("update", "system %s installed; it runs on trial until it has worked for a minute", id.c_str());
}
bool install(const std::string& zipAbs, bool keep, std::string* msg) {
  std::string id; if (!stage(zipAbs, &id, msg)) { LOGW("update", "system package refused: %s", msg->c_str()); return false; }
  activate(id, keep); return true;
}
bool rollback(std::string* msg) {
  State& s = st(); std::string from = s.active;
  if (!s.previous.empty() && usable(s.previous, nullptr, nullptr)) { s.active = s.previous; s.previous = ""; *msg = "now running system " + s.active; }
  else { s.active = ""; s.previous = ""; *msg = "now running the firmware's own system"; }
  s.trial = false; s.tries = 0; save(s);
  LOGW("update", "system rollback from %s: %s", from.empty() ? "factory" : from.c_str(), msg->c_str());
  return true;
}
void useFactory() { State& s = st(); if (!s.active.empty()) s.previous = s.active; s.active = ""; s.trial = false; s.tries = 0; save(s); LOGW("update", "using the firmware's own system"); }
int overrides() { int n = 0; if (vfs::overridden("sys")) countFiles("sys", n); if (vfs::overridden("web")) countFiles("web", n); return n; }

std::string statusJson() {
  System a = activeSystem(), f = factorySystem(); hal::OtaInfo o = hal::otaInfo(); const State& s = st();
  auto sysj = [](const System& x) {
    return "{\"id\":" + jsonQuote(x.id) + ",\"version\":" + jsonQuote(x.version) + ",\"build\":" + jsonQuote(x.build) + ",\"seq\":" + std::to_string(x.seq) +
           ",\"api\":" + std::to_string(x.api) + ",\"source\":" + jsonQuote(x.source) + "}";
  };
  std::string pk = "["; bool first = true;
  for (auto& e : vfs::list("system")) if (e.dir && e.layer == 0 && e.name.find('.') == std::string::npos) {
    System p; std::string why; bool ok = pkgSystem(e.name, p, &why); bool use = ok && usable(e.name, nullptr, &why);
    if (!first) pk += ","; first = false;
    pk += "{\"id\":" + jsonQuote(e.name) + ",\"version\":" + jsonQuote(p.version) + ",\"seq\":" + std::to_string(p.seq) + ",\"usable\":" + (use ? "true" : "false") +
          (use ? "" : ",\"why\":" + jsonQuote(why)) + "}";
  }
  pk += "]";
  return std::string("{\"api\":") + std::to_string(INKY_API) +
         ",\"firmware\":{\"version\":" + jsonQuote(INKY_VERSION) + ",\"build\":" + jsonQuote(INKY_BUILD[0] ? INKY_BUILD : "local") + ",\"seq\":" + std::to_string(atol(INKY_SEQ)) +
         ",\"variant\":" + jsonQuote(INKY_VARIANT) + ",\"marker\":" + jsonQuote(inky_firmware_marker) + ",\"native\":" + jsonQuote(INKY_NATIVE[0] ? INKY_NATIVE : "local") + ",\"running\":" + jsonQuote(o.running) + ",\"spare\":" + jsonQuote(o.spare) + ",\"spare_kb\":" + std::to_string(o.spareSize / 1024) +
         ",\"spare_valid\":" + (o.spareValid ? "true" : "false") + ",\"trial_boots\":" + std::to_string(o.trialBoots) + ",\"note\":" + jsonQuote(o.note) + "}" +
         ",\"system\":" + sysj(a) + ",\"factory\":" + sysj(f) + ",\"trial\":" + (s.trial && !g_servedId.empty() ? "true" : "false") + ",\"tries\":" + std::to_string(s.tries) +
         ",\"active\":" + jsonQuote(s.active) + ",\"previous\":" + jsonQuote(s.previous) + ",\"overrides\":" + std::to_string(overrides()) +
         ",\"factory_only\":" + (vfs::factoryOnlyMode() ? "true" : "false") + ",\"note\":" + jsonQuote(g_note) + ",\"packages\":" + pk + "}";
}

// ---------------------------------------------------------------- firmware images
std::string firmwareMarker() { return inky_firmware_marker; }
static std::string markerKey() { std::string k = ";=tnairav;1WF-YKNI"; std::reverse(k.begin(), k.end()); return k.substr(0, k.size() - 1); }   // "INKY-FW1;variant="
bool FirmwareWriter::begin(std::string* err) {
  *this = FirmwareWriter(); begun_ = hal::otaBegin(err); return begun_;
}
bool FirmwareWriter::decide(std::string* err) {
  decided_ = true;
  // a merged image (bootloader at 0, partition table at 0x8000, app at 0x10000): skip to the app
  bool merged = head_.size() >= 0x8002 && (uint8_t)head_[0x8000] == 0xAA && (uint8_t)head_[0x8001] == 0x50;
  if (merged) { skip_ = 0x10000; LOGI("ota", "this is a whole flash image: installing only its app part"); }
  std::string h; h.swap(head_); return feed((const uint8_t*)h.data(), h.size(), err);
}
bool FirmwareWriter::write(const uint8_t* d, size_t n, std::string* err) {
  if (!begun_) { *err = "not started"; return false; }
  total += (long)n; h_.update(d, n);
  if (!decided_) {
    head_.append((const char*)d, n);
    if (head_.size() < 0x8002) return true;
    return decide(err);
  }
  return feed(d, n, err);
}
bool FirmwareWriter::feed(const uint8_t* d, size_t n, std::string* err) {
  if (skip_ > 0) { size_t k = std::min<long>((long)n, skip_); d += k; n -= k; skip_ -= (long)k; }
  if (!n) return true;
  if (imageBytes == 0 && d[0] != 0xE9) { *err = "this is not an ESP32 firmware image"; return false; }
  return emit(d, n, err);
}
bool FirmwareWriter::emit(const uint8_t* d, size_t n, std::string* err) {
  if (!found_) {
    static const std::string key = markerKey();
    win_.append((const char*)d, n); size_t p = win_.find(key);
    if (p != std::string::npos) {
      size_t a = p + key.size(), q = win_.find(';', a), r = q == std::string::npos ? q : win_.find(';', q + 1);
      if (r != std::string::npos && r - p < 120) {
        std::string v = win_.substr(a, q - a), apis = win_.substr(q + 1, r - q - 1);
        bool good = !v.empty() && v.size() <= 24 && apis.size() > 4 && apis.compare(0, 4, "api=") == 0;
        for (char c : v) if (!isalnum((unsigned char)c) && c != '_') good = false;
        for (size_t i = 4; i < apis.size(); i++) if (!isdigit((unsigned char)apis[i])) good = false;
        if (good) { variant = v; api = atoi(apis.c_str() + 4); found_ = true; win_.clear(); }
        else win_.erase(0, p + 1);   // the key text somewhere else (a comment, a script): keep looking
      } else if (win_.size() - p > 160) win_.erase(0, p + 1);
      else win_.erase(0, p);
    } else if (win_.size() > 64) win_.erase(0, win_.size() - 64);
  }
  imageBytes += (long)n;
  return hal::otaWrite(d, n, err);
}
bool FirmwareWriter::finish(const std::string& want, bool force, std::string* err) {
  if (!begun_) { *err = "not started"; return false; }
  if (!decided_ && !decide(err)) { abort(); return false; }
  sha = h_.hex();
  if (imageBytes < 64 * 1024) { *err = "the file is too small to be firmware"; abort(); return false; }
  if (!want.empty() && want != sha) { *err = "checksum mismatch: the download is damaged"; abort(); return false; }
  if (!found_) { *err = "this isn't inky firmware (no inky marker). Other firmware, like the original Xteink one, can only go on over USB with the flasher page."; abort(); return false; }
  if (variant != INKY_VARIANT && !force) { *err = "this firmware is for the \"" + variant + "\" board but this one is \"" INKY_VARIANT "\""; abort(); return false; }
  begun_ = false;
  if (!hal::otaEnd(err)) return false;
  LOGI("ota", "firmware image ok: %ld KB, variant %s, API %d, sha256 %.12s", imageBytes / 1024, variant.c_str(), api, sha.c_str());
  return true;
}
void FirmwareWriter::abort() { if (begun_) hal::otaAbort(); begun_ = false; }
bool flashFile(const std::string& abs, const std::string& want, bool force, std::string* err) {
  FILE* f = fopen(abs.c_str(), "rb"); if (!f) { *err = "cannot open " + abs; return false; }
  FirmwareWriter w; if (!w.begin(err)) { fclose(f); return false; }
  static uint8_t b[8192]; size_t n; bool ok = true;
  while ((n = fread(b, 1, sizeof b, f)) > 0) { if (!w.write(b, n, err)) { ok = false; break; } hal::feedWatchdog(); }
  fclose(f);
  if (!ok) { w.abort(); return false; }
  return w.finish(want, force, err);
}
}
