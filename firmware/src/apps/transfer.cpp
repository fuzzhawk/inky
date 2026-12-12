// Transfer: Wi-Fi HTTP API for the phone companion app. Pairing code shown on the e-ink screen.
#include "apps.h"
#include "../core/ui.h"
#include "../core/httpd.h"
#include "../core/text.h"
#include <mutex>
#include <deque>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

namespace {
const char* VERSION = "0.1.0";
bool safePath(const std::string& p) { return p.find("..") == std::string::npos && (p.empty() || p[0] != '/') && p.find('\\') == std::string::npos; }

class Transfer : public App {
  Httpd srv; std::string code, ip; bool ap = false; std::mutex mu; std::deque<std::string> activity; std::string pendingOpen; bool changed = false;
  void note(const std::string& s) { std::lock_guard<std::mutex> l(mu); activity.push_front(s); if (activity.size() > 8) activity.pop_back(); changed = true; hal::log("xfer: %s", s.c_str()); }
  void handle(HttpReq& rq, HttpRes& rs) {
    if (rq.path == "/api/info") {
      rs.body = std::string("{\"name\":\"inky\",\"version\":\"") + VERSION + "\",\"battery\":" + std::to_string(hal::batteryPercent()) + ",\"screen\":[480,800],\"formats\":[\"epub\",\"pdf\",\"txt\",\"md\",\"fb2\",\"html\",\"ink\",\"ivid\"]}";
      return;
    }
    if (rq.path == "/api/pair" && rq.method == "POST") {
      std::string body; rq.readBody(body, 64);
      if (text::trim(body) != code) { rs.status = 401; rs.body = "{\"error\":\"wrong code\"}"; note("pairing failed"); return; }
      char tok[33]; srand(hal::millis() ^ time(nullptr)); for (int i = 0; i < 32; i++) tok[i] = "0123456789abcdef"[rand() % 16]; tok[32] = 0;
      os::setCfg("token", tok); rs.body = std::string("{\"token\":\"") + tok + "\"}"; note("phone paired"); return;
    }
    std::string tok = os::cfg("token");
    if (tok.empty() || rq.header("x-inky-token") != tok) { rs.status = 401; rs.body = "{\"error\":\"pair first\"}"; return; }
    std::string path = rq.param("path");
    if (!safePath(path)) { rs.status = 400; rs.body = "{\"error\":\"bad path\"}"; return; }
    if (rq.path == "/api/ls") {
      std::string b = "["; bool first = true;
      for (auto& e : fs::list(path)) { if (!first) b += ","; first = false; b += "{\"name\":\"" + jsonEsc(e.name) + "\",\"dir\":" + (e.dir ? "true" : "false") + ",\"size\":" + std::to_string(e.size) + "}"; }
      rs.body = b + "]"; return;
    }
    if (rq.path == "/api/file") {
      if (rq.method == "GET") { rs.type = "application/octet-stream"; rs.fileToSend = os::path(path); if (!fs::exists(path)) { rs.status = 404; rs.fileToSend.clear(); } return; }
      if (rq.method == "DELETE") { bool ok = fs::remove(path); note("deleted " + fs::base(path)); rs.body = ok ? "{\"ok\":true}" : "{\"ok\":false}"; return; }
      if (rq.method == "PUT" || rq.method == "POST") {
        size_t sl = path.find_last_of('/'); if (sl != std::string::npos) fs::mkdirs(path.substr(0, sl));
        std::string tmp = path + ".part"; FILE* f = fopen(os::path(tmp).c_str(), "wb");
        if (!f) { rs.status = 500; rs.body = "{\"error\":\"cannot write (SD card?)\"}"; return; }
        long got = 0; bool ok = rq.streamBody([&](const char* d, size_t n) { got += n; return fwrite(d, 1, n, f) == n; });
        fclose(f);
        if (!ok || got != rq.contentLength) { fs::remove(tmp); rs.status = 500; rs.body = "{\"error\":\"upload interrupted\"}"; return; }
        fs::remove(path); rename(os::path(tmp).c_str(), os::path(path).c_str());
        char b[96]; snprintf(b, sizeof b, "received %s (%ld KB)", fs::base(path).c_str(), got / 1024); note(b);
        rs.body = "{\"ok\":true,\"bytes\":" + std::to_string(got) + "}"; return;
      }
    }
    if (rq.path == "/api/wifi" && rq.method == "POST") {
      std::string b; rq.readBody(b, 256); size_t nl = b.find('\n');
      os::setCfg("ssid", text::trim(b.substr(0, nl))); os::setCfg("pass", nl == std::string::npos ? "" : b.substr(nl + 1));
      note("Wi-Fi set: " + os::cfg("ssid")); rs.body = "{\"ok\":true}"; return;
    }
    if (rq.path == "/api/feeds") {
      if (rq.method == "GET") { std::string s; fs::read("feed/sources.txt", s); rs.type = "text/plain"; rs.body = s; return; }
      std::string b; rq.readBody(b, 64 * 1024); fs::write("feed/sources.txt", b); note("feed list updated"); rs.body = "{\"ok\":true}"; return;
    }
    if (rq.path == "/api/settings") {
      if (rq.method == "POST") { std::string k = rq.param("key"), v = rq.param("value"); if (k != "token") os::setCfg(k, v); os::applyLight(); rs.body = "{\"ok\":true}"; return; }
      std::string s; fs::read("inky/settings.txt", s); rs.type = "text/plain"; rs.body = s; return;
    }
    if (rq.path == "/api/log") { rs.type = "text/plain"; rs.body = hal::logTail(); return; }
    if (rq.path == "/api/open" && rq.method == "POST") { std::lock_guard<std::mutex> l(mu); pendingOpen = path; rs.body = "{\"ok\":true}"; return; }
    if (rq.path == "/api/screen") { rs.type = "application/octet-stream"; rs.body.assign((const char*)os::fb().data(), os::fb().bytes()); return; }
    rs.status = 404; rs.body = "{\"error\":\"no such endpoint\"}";
  }
public:
  const char* title() override { return "Transfer"; }
  void enter() override {
    if (srv.port()) return;
    char b[8]; srand(hal::millis() ^ time(nullptr)); snprintf(b, sizeof b, "%04d", rand() % 10000); code = b;
#ifdef INKY_SIM
    fprintf(stderr, "PAIRCODE %s\n", b);
#endif
    if (!hal::netEnsure()) { ap = hal::wifiStartAP("inky-setup"); }
    ip = hal::ipAddress();
    const char* pe = getenv("INKY_HTTP_PORT"); uint16_t port = pe ? atoi(pe) : 80;
    if (!srv.start(port, [this](HttpReq& q, HttpRes& r) { handle(q, r); })) note("could not start server");
    hal::mdnsAdvertise("inky", port);
    os::invalidate(Refresh::Full);
  }
  void exit() override { srv.stop(); if (os::cfgInt("wifiBurst", 1)) hal::wifiOff(); }
  void tick() override {
    std::string open; bool redraw = false;
    { std::lock_guard<std::mutex> l(mu); open.swap(pendingOpen); redraw = changed; changed = false; }
    if (redraw) os::invalidate(Refresh::Partial);
    if (!open.empty()) os::openFile(open);
  }
  void draw(Canvas& c) override {
    ui::header(c, "Transfer");
    int y = 130;
    if (ap) { c.textBox("No Wi-Fi saved. On your phone join the network \"inky-setup\", then open the inky app to send your Wi-Fi details.", 30, y - 30, 420, font_ui); y += 110; }
    char b[96]; snprintf(b, sizeof b, "%s  \xC2\xB7  inky.local:%u", ip.c_str(), srv.port()); c.textCentered(b, SCREEN_W / 2, y, font_ui);
    c.textCentered("Pairing code", SCREEN_W / 2, y + 70, font_ui);
    c.roundRect(90, y + 90, 300, 110, 16, BLACK, true);
    c.textCentered(code.c_str(), SCREEN_W / 2 - 1, y + 162, font_title, WHITE);
    // draw code bigger: double-strike for weight
    c.textCentered(code.c_str(), SCREEN_W / 2, y + 162, font_title, WHITE);
    c.textBox("Open the inky app on your phone. It finds this device automatically. Enter the code once to pair.", 30, y + 240, 420, font_small);
    y += 330; c.hline(30, y, 420); y += 34; c.fillText("Activity", 30, y, font_ui_bold);
    std::lock_guard<std::mutex> l(mu); for (auto& a : activity) { y += 32; c.fillText(a, 30, y, font_ui); }
  }
};
}
App* newTransfer() { return new Transfer(); }
