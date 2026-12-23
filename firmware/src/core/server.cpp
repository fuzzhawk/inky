// Phone API over Wi-Fi (HTTP on port 80, mDNS "inky.local"). Pair once with the code shown on the device; the
// phone then sends the token in the x-inky-token header. Anything that touches Lua runs on the main loop.
#include "runtime.h"
#include "httpd.h"
#include "vm.h"
#include "version.h"
#include "vfs.h"
#include "log.h"
#include "settings.h"
#include "update.h"
#include "rescue_page.h"
#include "../hal/hal.h"
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <mutex>
#include <errno.h>
#include <string.h>


namespace rt {
namespace {
Httpd g_srv; std::string g_code, g_ip; bool g_ap = false, g_on = false;
std::string j(const std::string& s) { return "\"" + jsonEsc(s) + "\""; }
std::string info() {
  char b[512];
  snprintf(b, sizeof b, "{\"name\":\"inky\",\"version\":\"%s\",\"build\":\"%s\",\"battery\":%d,\"charging\":%s,\"screen\":[%d,%d],\"safe_mode\":%s,"
           "\"uptime_s\":%u,\"lua_kb\":%u,\"lua_peak_kb\":%u,\"lua_limit_kb\":%u,\"heap_kb\":%u,\"psram_kb\":%u,\"errors\":%u,\"warnings\":%u,\"script_errors\":%u,\"gray\":%s,\"sd\":%s}",
           INKY_VERSION, INKY_BUILD[0] ? INKY_BUILD : "local", hal::batteryPercent(), hal::charging() ? "true" : "false", SCREEN_W, SCREEN_H, safeMode() ? "true" : "false",
           (unsigned)(hal::millis() / 1000), (unsigned)(vm::memUsed() / 1024), (unsigned)(vm::memPeak() / 1024), (unsigned)(vm::memLimit() / 1024),
           (unsigned)(hal::freeHeap() / 1024), (unsigned)(hal::freePsram() / 1024), (unsigned)(logx::count(logx::Error) + logx::count(logx::Fatal)),
           (unsigned)logx::count(logx::Warn), (unsigned)vm::errorCount(), hal::grayCapable() ? "true" : "false", hal::sdMounted() ? "true" : "false");
  std::string o = b; o.pop_back();
  upd::System sy = upd::activeSystem();
  o += ",\"api\":" + std::to_string(INKY_API) + ",\"variant\":" + j(INKY_VARIANT) + ",\"system\":" + j(sy.version + " r" + std::to_string(sy.seq)) +
       ",\"system_source\":" + j(sy.source) + ",\"console\":true}";
  return o;
}
std::string urlDecode(const std::string& s) {
  std::string o; for (size_t i = 0; i < s.size(); i++) {
    if (s[i] == '%' && i + 2 < s.size()) { o += (char)strtol(s.substr(i + 1, 2).c_str(), nullptr, 16); i += 2; } else o += s[i]; }
  return o;
}
const char* mimeOf(const std::string& e) {
  if (e == "html" || e == "htm") return "text/html; charset=utf-8"; if (e == "js") return "text/javascript; charset=utf-8";
  if (e == "css") return "text/css; charset=utf-8"; if (e == "json") return "application/json"; if (e == "svg") return "image/svg+xml";
  if (e == "png") return "image/png"; if (e == "ico") return "image/x-icon"; if (e == "txt" || e == "lua" || e == "md") return "text/plain; charset=utf-8";
  return "application/octet-stream";
}
// the web console: files under web/ (system package, else the factory copy); /rescue is built in
void serveStatic(HttpReq& rq, HttpRes& rs) {
  std::string P = urlDecode(rq.path);
  if (rq.method != "GET" && rq.method != "HEAD") { rs.status = 404; rs.body = "{\"error\":\"no such endpoint\"}"; return; }
  if (P == "/rescue" || P == "/rescue.html") { rs.type = "text/html; charset=utf-8"; rs.body = kRescuePage; return; }
  std::string rel = "web" + P; if (rel.back() == '/') rel += "index.html";
  if (vfs::valid(rel) && vfs::isDir(rel)) rel += "/index.html";
  rs.headers = "Cache-Control: no-cache\r\n"; rs.type = mimeOf(vfs::ext(rel));
  if (vfs::valid(rel)) {
    std::string at = vfs::locate(rel); if (!at.empty()) { rs.fileToSend = at; return; }
    if (vfs::read(rel, rs.body, 4u << 20)) return;
  }
  if (P == "/" || P == "/index.html") { rs.type = "text/html; charset=utf-8"; rs.body = kRescuePage; return; }
  rs.status = 404; rs.type = "text/plain; charset=utf-8"; rs.body = "not found: " + P;
}
std::string backupName() { char b[48]; time_t t = time(nullptr); struct tm tm; localtime_r(&t, &tm); strftime(b, sizeof b, "backup/overrides-%Y%m%d-%H%M%S", &tm); return b; }
std::string bmp(const Canvas& c) {
  int w = c.width(), h = c.height(); uint32_t pal = 256 * 4, off = 14 + 40 + pal, size = off + (uint32_t)w * h;
  std::string o(off, '\0'); auto p32 = [&](size_t at, uint32_t v) { for (int i = 0; i < 4; i++) o[at + i] = (char)(v >> (8 * i)); };
  o[0] = 'B'; o[1] = 'M'; p32(2, size); p32(10, off); p32(14, 40); p32(18, w); p32(22, h); o[26] = 1; o[28] = 8; p32(34, (uint32_t)w * h); p32(46, 256);
  for (int i = 0; i < 256; i++) { o[54 + i * 4] = o[55 + i * 4] = o[56 + i * 4] = (char)i; }
  o.reserve(size); for (int y = h - 1; y >= 0; y--) o.append((const char*)c.data() + (size_t)y * w, w);
  return o;
}
void route(HttpReq& rq, HttpRes& rs) {
  const std::string& P = rq.path;
  if (P.compare(0, 5, "/api/") != 0 && P.compare(0, 3, "/x/") != 0) { serveStatic(rq, rs); return; }
  if (P == "/api/info") { rs.body = info(); return; }
  if (P == "/api/pair" && rq.method == "POST") {
    std::string body; rq.readBody(body, 64); while (!body.empty() && isspace((unsigned char)body.back())) body.pop_back();
    static int fails = 0;
    if (g_code.empty() || body != g_code) {
      rs.status = 401; rs.body = "{\"error\":\"wrong code\"}"; LOGW("api", "pairing attempt with a wrong code");
      // a 4-digit code can be guessed: after 5 misses pairing stops until the Phone link page is opened again
      if (!g_code.empty() && ++fails >= 5) { g_code.clear(); fails = 0; LOGW("api", "5 wrong pairing codes: pairing disabled until the Phone link page is reopened"); }
      return;
    }
    fails = 0;
    char tok[33]; for (int i = 0; i < 32; i++) tok[i] = "0123456789abcdef"[hal::random32() & 15]; tok[32] = 0;
    settings::set("api_token", tok); rs.body = std::string("{\"token\":\"") + tok + "\"}"; LOGI("api", "phone paired"); return;
  }
  std::string tok = settings::get("api_token"); std::string given = rq.header("x-inky-token"); if (given.empty()) given = rq.param("token");
  if (tok.empty() || given != tok) { rs.status = 401; rs.body = "{\"error\":\"pair first\"}"; return; }
  std::string path = rq.param("path");
  if (!vfs::valid(path)) { rs.status = 400; rs.body = "{\"error\":\"bad path\"}"; return; }

  // ---- updates (update.h)
  if (P == "/api/update" && rq.method == "GET") { std::string out; onMain([&] { out = upd::statusJson(); }); rs.body = out; return; }
  if (P == "/api/update/system" && rq.method == "POST") {
    if (!hal::sdMounted()) { rs.status = 400; rs.body = "{\"error\":\"no SD card: a system package needs the card\"}"; return; }
    vfs::mkdirs("update"); std::string a = vfs::abs("update/system.zip"), tmp = a + ".part";
    FILE* f = fopen(tmp.c_str(), "wb"); if (!f) { rs.status = 500; rs.body = "{\"error\":\"cannot write on the SD card\"}"; return; }
    long got = 0; Sha256 h; bool ok = rq.streamBody([&](const char* d, size_t n) { got += n; h.update(d, n); return fwrite(d, 1, n, f) == n; });
    fclose(f);
    if (!ok || got != rq.contentLength) { remove(tmp.c_str()); rs.status = 400; rs.body = "{\"error\":\"upload interrupted\"}"; return; }
    std::string want = rq.param("sha256"), sum = h.hex();
    if (!want.empty() && want != sum) { remove(tmp.c_str()); rs.status = 400; rs.body = "{\"error\":\"checksum mismatch: the file is damaged\"}"; return; }
    remove(a.c_str()); rename(tmp.c_str(), a.c_str());
    LOGI("update", "received a system package (%ld KB)", got / 1024);
    std::string id, msg; bool st = upd::stage(a, &id, &msg); remove(a.c_str());
    if (!st) { LOGW("update", "system package refused: %s", msg.c_str()); rs.status = 400; rs.body = "{\"error\":" + j(msg) + "}"; return; }
    bool keep = rq.param("keep_overrides") == "1";
    onMain([&] { upd::activate(id, keep); requestReload(); });
    rs.body = "{\"ok\":true,\"id\":" + j(id) + ",\"version\":" + j(msg) + "}"; return;
  }
  if (P == "/api/update/firmware" && rq.method == "POST") {
    upd::FirmwareWriter w; std::string err;
    if (!w.begin(&err)) { rs.status = 500; rs.body = "{\"error\":" + j(err) + "}"; return; }
    LOGI("update", "receiving firmware (%ld KB)", rq.contentLength / 1024);
    long got = 0; bool ok = rq.streamBody([&](const char* d, size_t n) { got += n; return w.write((const uint8_t*)d, n, &err); });
    if (ok && got != rq.contentLength) { ok = false; err = "upload interrupted"; }
    if (!ok) { w.abort(); LOGW("update", "firmware refused: %s", err.c_str()); rs.status = 400; rs.body = "{\"error\":" + j(err) + "}"; return; }
    if (!w.finish(rq.param("sha256"), rq.param("force") == "1", &err)) { LOGW("update", "firmware refused: %s", err.c_str()); rs.status = 400; rs.body = "{\"error\":" + j(err) + "}"; return; }
    onMain([] { restartSoon("New firmware installed. It runs on trial: if it doesn't work, inky goes back to the old one by itself."); });
    rs.body = "{\"ok\":true,\"restart\":true,\"variant\":" + j(w.variant) + ",\"api\":" + std::to_string(w.api) + ",\"sha256\":" + j(w.sha) + "}"; return;
  }
  if (P == "/api/update/rollback" && rq.method == "POST") {
    std::string what = rq.param("what"), msg;
    if (what == "firmware") {
      std::string err; if (!hal::otaRollback(&err)) { rs.status = 409; rs.body = "{\"error\":" + j(err) + "}"; return; }
      onMain([] { restartSoon("Going back to the previous firmware."); }); rs.body = "{\"ok\":true,\"restart\":true}"; return;
    }
    onMain([&] { if (what == "factory") { upd::useFactory(); msg = "using the firmware's own system"; } else upd::rollback(&msg); requestReload(); });
    rs.body = "{\"ok\":true,\"message\":" + j(msg) + "}"; return;
  }
  if (P == "/api/update/overrides" && rq.method == "POST") {   // move single-file overrides aside so the system is used whole
    int n = 0; std::string to = backupName(); onMain([&] { n = vfs::moveOverrides(to); requestReload(); });
    rs.body = "{\"ok\":true,\"moved\":" + std::to_string(n) + ",\"to\":" + j(to) + "}"; return;
  }
  if (P == "/api/update/restart" && rq.method == "POST") { onMain([] { restartSoon("Restart requested from the web console."); }); rs.body = "{\"ok\":true}"; return; }
  // ---- routes written in Lua (sys/lib/routes.lua): /x/...
  if (P.compare(0, 3, "/x/") == 0) {
    std::string body; if (rq.contentLength > 256 * 1024) { rs.status = 413; rs.body = "{\"error\":\"body too large (256 KB max)\"}"; return; }
    rq.readBody(body, 256 * 1024);
    vm::HttpOut o; bool handled = false;
    if (!onMain([&] { handled = vm::http(rq.method, P, rq.query, body, o); }, 20000)) { rs.status = 503; rs.body = "{\"error\":\"the main loop is busy\"}"; return; }
    if (!handled) { rs.status = 404; rs.body = "{\"error\":\"no script handles /x/ routes\"}"; return; }
    rs.status = o.status; rs.type = o.type; rs.body.swap(o.body); return;
  }
  if (P == "/api/log") {
    rs.type = "text/plain; charset=utf-8";
    rs.body = logx::text(strtoul(rq.param("since").c_str(), nullptr, 10), atoi(rq.param("level").c_str()), rq.param("max").empty() ? 400 : atoi(rq.param("max").c_str()));
    return;
  }
  if (P == "/api/crash") { rs.type = "text/plain; charset=utf-8"; rs.body = logx::crashText(); return; }
  if (P == "/api/files") {
    std::string b = "["; bool first = true;
    for (auto& e : vfs::list(path)) { if (!first) b += ","; first = false;
      b += "{\"name\":" + j(e.name) + ",\"dir\":" + (e.dir ? "true" : "false") + ",\"size\":" + std::to_string(e.size) + ",\"factory\":" + (e.factory ? "true" : "false") +
           ",\"layer\":" + std::to_string(e.layer) + "}"; }
    rs.body = b + "]"; return;
  }
  if (P == "/api/file") {
    if (rq.method == "GET") {
      rs.type = "application/octet-stream";
      std::string at = vfs::locate(path); if (!at.empty() && !vfs::isDir(path)) { rs.fileToSend = at; return; }
      if (!vfs::read(path, rs.body)) { rs.status = 404; rs.type = "application/json"; rs.body = "{\"error\":\"not found\"}"; }
      return;
    }
    if (rq.method == "DELETE") {
      bool ok = rq.param("tree") == "1" ? vfs::removeTree(path) : vfs::remove(path);
      bool there = vfs::onSd(path);
      LOGI("api", "delete %s: %s", path.c_str(), ok ? "ok" : there ? "FAILED" : "nothing on the SD card to delete"); rs.body = ok ? "{\"ok\":true}" : "{\"ok\":false}"; return;
    }
    if (rq.method == "PUT" || rq.method == "POST") {
      if (path.empty() || !hal::sdMounted()) { rs.status = 400; rs.body = "{\"error\":\"no path or no SD card\"}"; return; }
      std::string a = vfs::abs(path), tmp = a + ".part"; vfsMkdirs(a.substr(0, a.rfind('/')));
      FILE* f = fopen(tmp.c_str(), "wb");
      if (!f) { int e = errno; rs.status = 500; rs.body = "{\"error\":\"cannot write " + jsonEsc(path) + ": " + jsonEsc(strerror(e)) + "\"}"; return; }
      long got = 0; bool ok = rq.streamBody([&](const char* d, size_t n) { got += n; return fwrite(d, 1, n, f) == n; });
      fclose(f);
      if (!ok || got != rq.contentLength) { remove(tmp.c_str()); rs.status = 500; rs.body = "{\"error\":\"upload interrupted\"}"; LOGW("api", "upload of %s interrupted", path.c_str()); return; }
      remove(a.c_str()); rename(tmp.c_str(), a.c_str());
      LOGI("api", "received %s (%ld bytes)", path.c_str(), got); rs.body = "{\"ok\":true,\"bytes\":" + std::to_string(got) + "}"; return;
    }
  }
  if (P == "/api/time" && rq.method == "POST") {   // the phone sets the clock (inky's own network has no internet time)
    // body: "<unix seconds> [<minutes east of UTC>]"
    std::string b; rq.readBody(b, 48); long long t = 0; int tz = 0; int n = sscanf(b.c_str(), "%lld %d", &t, &tz);
    bool ok = n >= 1 && hal::setClock((time_t)t);
    if (n >= 2 && tz >= -14 * 60 && tz <= 14 * 60) { settings::set("tz_min", std::to_string(tz)); onMain([] { applyTimezone(); }); }
    if (ok) LOGI("time", "clock set from the phone (UTC%+d min)", tz); else LOGW("time", "phone sent a bad time: %s", b.c_str());
    rs.body = ok ? "{\"ok\":true}" : "{\"ok\":false}"; return;
  }
  if (P == "/api/note" && rq.method == "POST") {   // the phone app writes its own events into this log
    std::string m; rq.readBody(m, 2048); while (!m.empty() && isspace((unsigned char)m.back())) m.pop_back();
    std::string lv = rq.param("level");
    logx::line(lv == "error" ? logx::Error : lv == "warn" ? logx::Warn : lv == "debug" ? logx::Debug : logx::Info, "phone", m);
    rs.body = "{\"ok\":true}"; return;
  }
  if (P == "/api/mkdir" && rq.method == "POST") { rs.body = vfs::mkdirs(path) ? "{\"ok\":true}" : "{\"ok\":false}"; return; }
  if (P == "/api/eval" && rq.method == "POST") {
    std::string code; rq.readBody(code, 64 * 1024); std::string out;
    LOGI("api", "console: %.80s", code.c_str());
    if (!onMain([&] { out = vm::eval(code); }, 20000)) out = "error: timed out waiting for the main loop";
    rs.type = "text/plain; charset=utf-8"; rs.body = out; return;
  }
  if (P == "/api/reload" && rq.method == "POST") { onMain([] { requestReload(); }); rs.body = "{\"ok\":true}"; LOGI("api", "reload requested"); return; }
  if (P == "/api/safe" && rq.method == "POST") { onMain([] { enterSafeMode("requested from the phone"); }); rs.body = "{\"ok\":true}"; return; }
  if (P == "/api/factory-restore" && rq.method == "POST") { int n = 0; onMain([&] { n = vfs::restoreFactory("sys/") + vfs::restoreFactory("web/"); requestReload(); }); rs.body = "{\"ok\":true,\"removed\":" + std::to_string(n) + "}"; return; }
  if (P == "/api/screen") { std::string out; onMain([&] { out = bmp(screen()); }); rs.type = "image/bmp"; rs.body.swap(out); return; }
  if (P == "/api/input" && rq.method == "POST") { inject(rq.param("type"), atoi(rq.param("x").c_str()), atoi(rq.param("y").c_str()), rq.param("name")); rs.body = "{\"ok\":true}"; return; }
  if (P == "/api/settings") {
    if (rq.method == "POST") { std::string k = rq.param("key"); if (k == "api_token" || k.empty()) { rs.status = 400; rs.body = "{\"error\":\"bad key\"}"; return; }
      settings::set(k, rq.param("value")); rs.body = "{\"ok\":true}"; return; }
    std::string b = "{"; bool first = true;
    for (auto& kv : settings::all()) { if (kv.first == "api_token" || kv.first == "wifi_pass") continue; if (!first) b += ","; first = false; b += j(kv.first) + ":" + j(kv.second); }
    rs.body = b + "}"; return;
  }
  if (P == "/api/wifi" && rq.method == "POST") {
    std::string b; rq.readBody(b, 256); size_t nl = b.find('\n');
    std::string ssid = b.substr(0, nl); while (!ssid.empty() && isspace((unsigned char)ssid.back())) ssid.pop_back();
    settings::set("wifi_ssid", ssid); settings::set("wifi_pass", nl == std::string::npos ? "" : b.substr(nl + 1));
    LOGI("api", "Wi-Fi network set: %s", ssid.c_str()); rs.body = "{\"ok\":true}"; return;
  }
  rs.status = 404; rs.body = "{\"error\":\"no such endpoint\"}";
}
// every refused or failed request is logged, so a phone-side failure always leaves a trace on the device
void handle(HttpReq& rq, HttpRes& rs) {
  std::string q = rq.query; size_t t = q.find("token="); if (t != std::string::npos) q = q.substr(0, t) + "token=…";
  if (q.size() > 120) q = q.substr(0, 120);
  bool quiet = rq.path == "/api/log" || rq.path == "/api/info";   // polled every few seconds
  if (!quiet) LOGD("api", "%s %s%s%s (%ld bytes)", rq.method.c_str(), rq.path.c_str(), q.empty() ? "" : "?", q.c_str(), rq.contentLength);
  route(rq, rs);
  if (rs.status >= 400) {
    std::string b = rs.body.size() > 160 ? rs.body.substr(0, 160) : rs.body;
    LOGW("api", "%s %s%s%s -> %d %s", rq.method.c_str(), rq.path.c_str(), q.empty() ? "" : "?", q.c_str(), rs.status, b.c_str());
  }
}
}

bool serverRunning() { return g_on; }
std::string serverAddress() { return g_on ? g_ip : ""; }
std::string pairingCode() { return g_code; }
bool apMode() { return g_ap; }
bool serverStart() {
  if (g_on) return true;
  char b[8]; snprintf(b, sizeof b, "%04u", (unsigned)(hal::random32() % 10000)); g_code = b;
  std::string ssid = settings::get("wifi_ssid"), pass = settings::get("wifi_pass");
  // wifi_mode: "own" (default) = inky makes its own network for the phone; "home" = join the saved home network
  bool home = settings::get("wifi_mode") == "home";
  g_ap = false;
  if (!home || ssid.empty() || !hal::wifiConnect(ssid.c_str(), pass.c_str(), 15000)) {
    if (home && !ssid.empty()) LOGW("net", "could not join \"%s\"; starting inky's own network", ssid.c_str());
    g_ap = hal::wifiStartAP("inky-setup");
    if (!g_ap) { LOGE("net", "Wi-Fi failed"); return false; }
  }
  g_ip = hal::ipAddress();
  const char* pe = getenv("INKY_HTTP_PORT"); uint16_t port = pe ? atoi(pe) : 80;
  if (!g_srv.start(port, handle)) { LOGE("net", "could not start the HTTP server on port %u", port); return false; }
  hal::mdnsAdvertise("inky", port);
  g_on = true; LOGI("net", "phone API on %s:%u%s, pairing code %s", g_ip.c_str(), port, g_ap ? " (setup network)" : "", g_code.c_str());
#ifdef INKY_SIM
  fprintf(stderr, "PAIRCODE %s\n", g_code.c_str());
#endif
  return true;
}
void serverStop() {
  if (!g_on) return;
  g_srv.stop(); hal::wifiOff(); g_on = false; g_code.clear(); LOGI("net", "phone API stopped, Wi-Fi off");
}
void serverPoll() {}
}
