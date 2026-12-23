#pragma once
#include <string>
#include <functional>
#include <map>
#include <atomic>
#include <thread>
// Minimal blocking HTTP/1.1 server on BSD sockets (works on lwIP and POSIX). One request per connection.
struct HttpReq {
  std::string method, path, query; std::map<std::string, std::string> headers; long contentLength = 0; int fd = -1;
  std::string param(const std::string& k) const;
  std::string header(const std::string& k) const { auto it = headers.find(k); return it == headers.end() ? "" : it->second; }
  // body helpers: either read it all (small) or stream it chunk by chunk
  bool readBody(std::string& out, size_t max = 1 << 20);
  bool streamBody(const std::function<bool(const char*, size_t)>& sink);
  size_t pre = 0; std::string preBuf;   // body bytes that arrived with the headers
};
struct HttpRes { int status = 200; std::string type = "application/json", body; std::string fileToSend; std::string headers; };   // headers: extra "Name: value\r\n" lines
class Httpd {
public:
  using Handler = std::function<void(HttpReq&, HttpRes&)>;
  bool start(uint16_t port, Handler h);
  void stop();
  ~Httpd() { stop(); }
  uint16_t port() const { return port_; }
private:
  void loop(); void serve(int fd);
  int lfd_ = -1; uint16_t port_ = 0; std::atomic<bool> run_{false}; std::thread th_; Handler h_;
};
std::string jsonEsc(const std::string& s);
