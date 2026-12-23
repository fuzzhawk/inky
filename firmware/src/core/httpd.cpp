#include "httpd.h"
#include <vector>
#include "../hal/hal.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>
#include <sys/select.h>
#include <ctype.h>
#include <fcntl.h>
#include "text.h"

std::string jsonEsc(const std::string& s) {
  std::string o; for (unsigned char c : s) { if (c == '"' || c == '\\') { o += '\\'; o += c; } else if (c < 0x20) { char b[8]; snprintf(b, sizeof b, "\\u%04x", c); o += b; } else o += c; } return o;
}
std::string HttpReq::param(const std::string& k) const {
  size_t p = 0;
  while (p <= query.size()) {
    size_t e = query.find('&', p); if (e == std::string::npos) e = query.size();
    std::string kv = query.substr(p, e - p); size_t q = kv.find('=');
    if (q != std::string::npos && kv.substr(0, q) == k) { std::string v = kv.substr(q + 1); for (auto& c : v) if (c == '+') c = ' '; return text::urlDecode(v); }
    p = e + 1;
  }
  return "";
}
bool HttpReq::streamBody(const std::function<bool(const char*, size_t)>& sink) {
  long left = contentLength;
  if (!preBuf.empty()) { size_t n = std::min<size_t>(preBuf.size(), left); if (!sink(preBuf.data(), n)) return false; left -= n; preBuf.clear(); }
  // Heap, not thread-local storage: on ESP-IDF every task reserves stack for ALL TLS data, so an 8 KB
  // TLS buffer made the system's 1 KB startup tasks fail to create (boot loop: assert in esp_ipc_init).
  std::vector<char> store(8192); char* buf = store.data(); const size_t cap = store.size();
  while (left > 0) {
    fd_set fs; FD_ZERO(&fs); FD_SET(fd, &fs); timeval tv{15, 0};
    if (select(fd + 1, &fs, nullptr, nullptr, &tv) <= 0) return false;
    ssize_t n = recv(fd, buf, std::min<long>(left, (long)cap), 0); if (n <= 0) return false;
    if (!sink(buf, n)) return false; left -= n;
  }
  return true;
}
bool HttpReq::readBody(std::string& out, size_t max) {
  if ((size_t)contentLength > max) return false; out.clear();
  return streamBody([&](const char* d, size_t n) { out.append(d, n); return true; });
}
bool Httpd::start(uint16_t port, Handler h) {
  stop(); h_ = h;
  lfd_ = socket(AF_INET, SOCK_STREAM, 0); if (lfd_ < 0) return false;
  int one = 1; setsockopt(lfd_, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
  sockaddr_in a{}; a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_ANY);
  if (bind(lfd_, (sockaddr*)&a, sizeof a) < 0 || listen(lfd_, 4) < 0) { close(lfd_); lfd_ = -1; return false; }
  port_ = port; run_ = true;
  hal::prepareThread(12 * 1024, 0);
  th_ = std::thread([this] { loop(); });
  return true;
}
void Httpd::stop() { if (!run_) return; run_ = false; if (th_.joinable()) th_.join(); if (lfd_ >= 0) close(lfd_); lfd_ = -1; }
void Httpd::loop() {
  while (run_) {
    fd_set fs; FD_ZERO(&fs); FD_SET(lfd_, &fs); timeval tv{0, 200000};
    if (select(lfd_ + 1, &fs, nullptr, nullptr, &tv) <= 0) continue;
    int fd = accept(lfd_, nullptr, nullptr); if (fd < 0) continue;
    serve(fd); close(fd);
  }
}
static void sendAll(int fd, const char* d, size_t n) { while (n) { ssize_t w = send(fd, d, n, 0); if (w <= 0) return; d += w; n -= w; } }
void Httpd::serve(int fd) {
  std::string hdr; char buf[2048];
  while (hdr.find("\r\n\r\n") == std::string::npos && hdr.size() < 16384) {
    fd_set fs; FD_ZERO(&fs); FD_SET(fd, &fs); timeval tv{10, 0};
    if (select(fd + 1, &fs, nullptr, nullptr, &tv) <= 0) return;
    ssize_t n = recv(fd, buf, sizeof buf, 0); if (n <= 0) return; hdr.append(buf, n);
  }
  size_t he = hdr.find("\r\n\r\n"); if (he == std::string::npos) return;
  HttpReq rq; rq.fd = fd; rq.preBuf = hdr.substr(he + 4); hdr.resize(he);
  size_t l1 = hdr.find("\r\n"); std::string first = hdr.substr(0, l1);
  size_t s1 = first.find(' '), s2 = first.find(' ', s1 + 1);
  rq.method = first.substr(0, s1); std::string target = first.substr(s1 + 1, s2 - s1 - 1);
  size_t q = target.find('?'); rq.path = target.substr(0, q); if (q != std::string::npos) rq.query = target.substr(q + 1);
  size_t p = l1 + 2;
  while (p < hdr.size()) { size_t e = hdr.find("\r\n", p); if (e == std::string::npos) e = hdr.size(); std::string l = hdr.substr(p, e - p); size_t c = l.find(':');
    if (c != std::string::npos) { std::string k = l.substr(0, c); for (auto& ch : k) ch = tolower(ch); rq.headers[k] = text::trim(l.substr(c + 1)); } p = e + 2; }
  rq.contentLength = atol(rq.header("content-length").c_str());
  HttpRes rs;
  if (rq.method == "OPTIONS") { rs.status = 204; rs.headers = "Access-Control-Allow-Headers: *\r\nAccess-Control-Allow-Methods: GET, POST, PUT, DELETE\r\n"; }
  else h_(rq, rs);
  int c = rs.status;
  const char* st = c == 200 ? "OK" : c == 204 ? "No Content" : c == 400 ? "Bad Request" : c == 401 ? "Unauthorized" : c == 404 ? "Not Found" :
                   c == 409 ? "Conflict" : c == 413 ? "Payload Too Large" : c == 503 ? "Service Unavailable" : "Error";
  FILE* f = nullptr; long flen = (long)rs.body.size();
  if (!rs.fileToSend.empty()) { f = fopen(rs.fileToSend.c_str(), "rb"); if (f) { fseek(f, 0, SEEK_END); flen = ftell(f); fseek(f, 0, SEEK_SET); } }
  std::string h = "HTTP/1.1 " + std::to_string(rs.status) + " " + st + "\r\nContent-Type: " + rs.type + "\r\nContent-Length: " + std::to_string(flen) +
                  "\r\nAccess-Control-Allow-Origin: *\r\n" + rs.headers + "Connection: close\r\n\r\n";
  sendAll(fd, h.data(), h.size());
  if (f) { size_t n; while ((n = fread(buf, 1, sizeof buf, f)) > 0) sendAll(fd, buf, n); fclose(f); }
  else sendAll(fd, rs.body.data(), rs.body.size());
}
