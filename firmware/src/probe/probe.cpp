// inky probe firmware: hardware discovery for X4 Pro bring-up. Talks JSON lines over USB serial (115200).
// Passive by default: reads chip info, GPIO levels and ADC voltages and reports changes (press buttons to find them).
// Active tests only run on command: i2c scan, PWM a pin (front light hunt), SSD1677 display test, output toggle.
#include <Arduino.h>
#include <Wire.h>
#include <SPI.h>
#include <esp_chip_info.h>
#include <esp_mac.h>
#include <esp_heap_caps.h>

// GPIOs we never touch: USB D-/D+ (19,20) and octal flash/PSRAM (26-37 on ESP32-S3R8).
static bool reserved(int p) { return p == 19 || p == 20 || (p >= 26 && p <= 37) || p > 48 || (p > 21 && p < 26); }
static int levels[49]; static int adcLast[21];
static bool isAdc(int p) { return p >= 1 && p <= 20; }
static bool isDigitalOnly(int p) { return !reserved(p) && !isAdc(p); }

static void info() {
  esp_chip_info_t c; esp_chip_info(&c); uint8_t mac[6]; esp_read_mac(mac, ESP_MAC_WIFI_STA);
  Serial.printf("{\"t\":\"info\",\"chip\":\"%s\",\"rev\":%d,\"cores\":%d,\"cpuMHz\":%d,\"flash\":%u,\"psram\":%u,\"psramFree\":%u,\"heap\":%u,"
                "\"mac\":\"%02x:%02x:%02x:%02x:%02x:%02x\",\"sdk\":\"%s\"}\n",
    ESP.getChipModel(), c.revision, c.cores, ESP.getCpuFreqMHz(), ESP.getFlashChipSize(), ESP.getPsramSize(), ESP.getFreePsram(), ESP.getFreeHeap(),
    mac[0], mac[1], mac[2], mac[3], mac[4], mac[5], ESP.getSdkVersion());
}
static void snapshot() {
  Serial.print("{\"t\":\"gpio\",\"v\":{"); bool first = true;
  for (int p = 0; p <= 48; p++) { if (!isDigitalOnly(p)) continue; Serial.printf("%s\"%d\":%d", first ? "" : ",", p, levels[p]); first = false; }
  Serial.print("},\"adc\":{"); first = true;
  for (int p = 1; p <= 20; p++) { if (reserved(p)) continue; Serial.printf("%s\"%d\":%d", first ? "" : ",", p, adcLast[p]); first = false; }
  Serial.println("}}");
}
static bool idlesHigh(int p) { return isAdc(p) ? analogReadMilliVolts(p) > 2500 : digitalRead(p) == 1; }
static void i2cScan(bool all) {
  // I2C lines have pull-ups, so by default only pins that idle high are tried. Known button pins are skipped.
  int pins[40], n = 0;
  for (int p = 0; p <= 48; p++) if (!reserved(p) && p != 0 && p != 3 && p != 7 && p != 45 && p != 46 && (all || idlesHigh(p))) pins[n++] = p;
  Serial.printf("{\"t\":\"log\",\"msg\":\"I2C scan over %d pins (%d pairs)...\"}\n", n, n * (n - 1));
  int done = 0;
  for (int a = 0; a < n; a++) for (int b = 0; b < n; b++) {
    if (a == b) continue;
    if (++done % 50 == 0) Serial.printf("{\"t\":\"log\",\"msg\":\"I2C pair %d/%d\"}\n", done, n * (n - 1));
    Wire.end(); if (!Wire.begin(pins[a], pins[b], 100000)) continue; Wire.setTimeOut(5);
    String found; int cnt = 0;
    for (int addr = 8; addr < 120; addr++) { Wire.beginTransmission(addr); if (Wire.endTransmission() == 0) { if (cnt++) found += ","; found += addr; } if (addr == 20 && cnt > 10) break; }
    if (cnt && cnt < 20) Serial.printf("{\"t\":\"i2c\",\"sda\":%d,\"scl\":%d,\"addr\":[%s]}\n", pins[a], pins[b], found.c_str());
  }
  Wire.end();
  for (int i = 0; i < n; i++) { if (isDigitalOnly(pins[i])) pinMode(pins[i], INPUT); else analogReadMilliVolts(pins[i]); }
  Serial.println("{\"t\":\"log\",\"msg\":\"I2C scan done\"}");
}
static SPIClass* spi;
static void epdCmd(int cs, int dc, uint8_t c) { digitalWrite(dc, 0); digitalWrite(cs, 0); spi->transfer(c); digitalWrite(cs, 1); }
static void epdDat(int cs, int dc, uint8_t d) { digitalWrite(dc, 1); digitalWrite(cs, 0); spi->transfer(d); digitalWrite(cs, 1); }
static bool epdWait(int busy, uint32_t ms) { uint32_t t = millis(); while (digitalRead(busy) && millis() - t < ms) delay(1); return millis() - t < ms; }
static void epdTest(int sck, int mosi, int cs, int dc, int rst, int busy, int black) {
  // SSD1677-style full refresh of an 800x480 panel to solid white or black; also reports how BUSY behaved
  pinMode(cs, OUTPUT); pinMode(dc, OUTPUT); pinMode(rst, OUTPUT); pinMode(busy, INPUT); digitalWrite(cs, 1);
  if (!spi) spi = new SPIClass(FSPI); spi->end(); spi->begin(sck, -1, mosi, cs); spi->beginTransaction(SPISettings(4000000, MSBFIRST, SPI_MODE0));
  digitalWrite(rst, 0); delay(10); digitalWrite(rst, 1); delay(10);
  int busyAfterReset = digitalRead(busy);
  epdCmd(cs, dc, 0x12); uint32_t t0 = millis(); bool ok1 = epdWait(busy, 2000); uint32_t swr = millis() - t0;
  epdCmd(cs, dc, 0x18); epdDat(cs, dc, 0x80);
  epdCmd(cs, dc, 0x01); epdDat(cs, dc, 0xDF); epdDat(cs, dc, 0x01); epdDat(cs, dc, 0x02);
  epdCmd(cs, dc, 0x11); epdDat(cs, dc, 0x03);
  epdCmd(cs, dc, 0x44); epdDat(cs, dc, 0); epdDat(cs, dc, 0); epdDat(cs, dc, 0x1F); epdDat(cs, dc, 0x03);
  epdCmd(cs, dc, 0x45); epdDat(cs, dc, 0); epdDat(cs, dc, 0); epdDat(cs, dc, 0xDF); epdDat(cs, dc, 0x01);
  for (int ram : {0x24, 0x26}) {
    epdCmd(cs, dc, 0x4E); epdDat(cs, dc, 0); epdDat(cs, dc, 0); epdCmd(cs, dc, 0x4F); epdDat(cs, dc, 0); epdDat(cs, dc, 0);
    epdCmd(cs, dc, ram); digitalWrite(dc, 1); digitalWrite(cs, 0);
    for (int i = 0; i < 800 / 8 * 480; i++) spi->transfer(black ? 0x00 : 0xFF);
    digitalWrite(cs, 1);
  }
  epdCmd(cs, dc, 0x22); epdDat(cs, dc, 0xF7); epdCmd(cs, dc, 0x20);
  t0 = millis(); bool ok2 = epdWait(busy, 8000); uint32_t upd = millis() - t0;
  spi->endTransaction();
  Serial.printf("{\"t\":\"epd\",\"busyAfterReset\":%d,\"swResetMs\":%u,\"swResetOk\":%d,\"refreshMs\":%u,\"refreshOk\":%d,\"note\":\"a working panel shows BUSY high for ~1-3 s during refresh\"}\n",
    busyAfterReset, swr, ok1, upd, ok2);
}
// Capacitive touch scan (ESP32-S3 touch pads are GPIO1..14). Reports, per pad, the baseline and the range seen.
static void touchScan(uint32_t ms) {
  uint32_t base[15] = {0}, lo[15], hi[15];
  delay(700);   // let the wizard tell the user to keep hands off first
  for (int p = 1; p <= 14; p++) { if (reserved(p)) continue; uint32_t acc = 0; for (int k = 0; k < 8; k++) acc += touchRead(p); base[p] = lo[p] = hi[p] = acc / 8; }
  Serial.printf("{\"t\":\"log\",\"msg\":\"touch scan for %u ms: touch the key now\"}\n", ms);
  delay(600);   // reaction time before measuring
  uint32_t t0 = millis();
  while (millis() - t0 < ms) {
    for (int p = 1; p <= 14; p++) { if (reserved(p)) continue; uint32_t v = touchRead(p); if (v < lo[p]) lo[p] = v; if (v > hi[p]) hi[p] = v; }
    delay(20);
  }
  for (int p = 1; p <= 14; p++) {
    if (reserved(p)) continue;
    Serial.printf("{\"t\":\"touch\",\"pin\":%d,\"base\":%u,\"min\":%u,\"max\":%u}\n", p, base[p], lo[p], hi[p]);
    adcLast[p] = analogReadMilliVolts(p);
  }
  Serial.println("{\"t\":\"log\",\"msg\":\"touch scan done\"}");
}
static void handle(String l) {
  l.trim(); int a[8] = {0}; int n = 0; String cmd = l; int sp = l.indexOf(' ');
  if (sp > 0) { cmd = l.substring(0, sp); String rest = l.substring(sp + 1); while (rest.length() && n < 8) { rest.trim(); int s = rest.indexOf(' '); a[n++] = (s < 0 ? rest : rest.substring(0, s)).toInt(); if (s < 0) break; rest = rest.substring(s + 1); } }
  if (cmd == "info") info();
  else if (cmd == "snap") snapshot();
  else if (cmd == "i2c") i2cScan(l.indexOf("all") > 0);
  else if (cmd == "touch") touchScan(n >= 1 && a[0] > 0 && a[0] < 20000 ? a[0] : 4000);
  else if (cmd == "pwm" && n >= 2 && !reserved(a[0])) { ledcDetach(a[0]); ledcAttach(a[0], 20000, 10); ledcWrite(a[0], a[1]); Serial.printf("{\"t\":\"log\",\"msg\":\"pwm pin %d duty %d/1023\"}\n", a[0], a[1]); }
  else if (cmd == "out" && n >= 2 && !reserved(a[0])) { pinMode(a[0], OUTPUT); digitalWrite(a[0], a[1]); Serial.printf("{\"t\":\"log\",\"msg\":\"pin %d = %d\"}\n", a[0], a[1]); }
  else if (cmd == "in" && n >= 1 && !reserved(a[0])) { ledcDetach(a[0]); if (isDigitalOnly(a[0])) pinMode(a[0], INPUT); else analogReadMilliVolts(a[0]); Serial.printf("{\"t\":\"log\",\"msg\":\"pin %d input\"}\n", a[0]); }
  else if (cmd == "epd" && n >= 6) { bool bad = false; for (int i = 0; i < 6; i++) bad |= reserved(a[i]); if (bad) Serial.println("{\"t\":\"log\",\"msg\":\"reserved pin in epd test\"}"); else epdTest(a[0], a[1], a[2], a[3], a[4], a[5], n > 6 ? a[6] : 0); }
  else Serial.println("{\"t\":\"log\",\"msg\":\"commands: info | snap | i2c | touch MS | pwm PIN DUTY | out PIN 0/1 | in PIN | epd SCK MOSI CS DC RST BUSY [black]\"}");
}
void setup() {
  Serial.begin(115200); uint32_t t = millis(); while (!Serial && millis() - t < 3000) delay(10);
  for (int p = 0; p <= 48; p++) if (isDigitalOnly(p)) { pinMode(p, INPUT); levels[p] = digitalRead(p); }
  analogReadResolution(12);
  for (int p = 1; p <= 20; p++) if (!reserved(p)) adcLast[p] = analogReadMilliVolts(p);
  info(); snapshot();
}
void loop() {
  static String line; static uint32_t lastInfo = 0, lastAdc = 0;
  while (Serial.available()) { char c = Serial.read(); if (c == '\n') { handle(line); line = ""; } else if (line.length() < 120) line += c; }
  for (int p = 0; p <= 48; p++) {
    if (!isDigitalOnly(p)) continue;
    int v = digitalRead(p);
    if (v != levels[p]) { levels[p] = v; Serial.printf("{\"t\":\"edge\",\"pin\":%d,\"v\":%d,\"ms\":%lu}\n", p, v, millis()); }
  }
  if (millis() - lastAdc > 40) {
    lastAdc = millis();
    for (int p = 1; p <= 20; p++) {
      if (reserved(p)) continue; int mv = analogReadMilliVolts(p);
      if (abs(mv - adcLast[p]) > 120) { adcLast[p] = mv; Serial.printf("{\"t\":\"adc\",\"pin\":%d,\"mv\":%d,\"ms\":%lu}\n", p, mv, millis()); }
    }
  }
  if (millis() - lastInfo > 10000) { lastInfo = millis(); info(); }
  delay(2);
}
