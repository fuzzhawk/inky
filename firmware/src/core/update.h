#pragma once
// Over-the-air updates. Two kinds, both installed over Wi-Fi (web console, phone app, or inky itself):
//
// System package (inky-system-*.zip): the whole Lua system (sys/: shell, cards, fonts, data) and the web console
// (web/), with manifest.json {name:"inky-system", version, build, seq, api, files:{path: sha256}}. Installed into
// /inky/system/<id>/ and served by the VFS above the factory copy (vfs.h). A new package starts on trial: if the
// scripts fail to start, fall into safe mode, or never run a healthy minute in 3 tries, inky goes back to the
// previous package (or the factory one) by itself. A package older than the firmware's own factory copy is ignored.
//
// Firmware image (inky-app-*.bin, or a whole merged flash image): written into the spare app slot, checked
// (ESP-IDF image checksum + the inky marker for this board variant), then booted on trial. If it doesn't run a
// healthy minute within 3 starts, the previous firmware comes back (hal::otaBootCheck).
#include <string>
#include <stdint.h>
#include <stddef.h>
#include "sha256.h"

namespace upd {
struct System { std::string id, version, build, source; long seq = 0; int api = 0; };   // source: "package" | "factory"
System factorySystem();
System activeSystem();
void prepare();                                    // before every script start: pick the package layer, count trial tries
bool failed(const std::string& why);               // scripts failed: during a trial go back (true = retry the start)
void tick(bool scriptsHealthy, bool screenShown);  // main loop: confirms trials after a healthy minute
// install a package from a zip on the SD card: stage() unpacks and checks it (any thread), activate() switches to it
// (main loop; the caller then reloads the scripts)
bool stage(const std::string& zipAbs, std::string* id, std::string* msg);
void activate(const std::string& id, bool keepOverrides);
bool install(const std::string& zipAbs, bool keepOverrides, std::string* msg);   // both, on the main loop
bool rollback(std::string* msg);                   // to the previous package, else the factory system
void useFactory();                                 // stop using any package (kept on the card)
int overrides();                                   // SD override files under sys/ and web/
std::string statusJson();

// streams a firmware image into the spare slot; accepts the app image or a whole merged flash image
class FirmwareWriter {
public:
  bool begin(std::string* err);
  bool write(const uint8_t* d, size_t n, std::string* err);
  bool finish(const std::string& expectSha, bool force, std::string* err);   // true: boots it at the next restart
  void abort();
  std::string variant, sha; int api = 0; long total = 0, imageBytes = 0;
private:
  bool feed(const uint8_t* d, size_t n, std::string* err);
  bool emit(const uint8_t* d, size_t n, std::string* err);
  bool decide(std::string* err);
  std::string head_, win_; bool begun_ = false, decided_ = false, found_ = false; long skip_ = 0; Sha256 h_;
};
bool flashFile(const std::string& abs, const std::string& expectSha, bool force, std::string* err);
std::string firmwareMarker();
}
