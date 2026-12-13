// inky probe firmware: hardware discovery for X4 Pro bring-up. Talks JSON lines over USB serial (115200).
// Passive by default: reads chip info, GPIO levels and ADC voltages and reports changes (press buttons to find them).
// Active tests only run on command: X4 Pro hardware check (x4), touch stream (tp), front light, display test,
// generic i2c scan, PWM a pin, output toggle.
#include <Arduino.h>
#include <Wire.h>
#include <SPI.h>
#include <esp_chip_info.h>
#include <esp_mac.h>
#include <esp_heap_caps.h>
#include <SD_MMC.h>
#include <driver/gpio.h>

// X4 Pro map from community bring-up notes (see firmware/src/hal/esp32/board.h). Used by the "x4" checks.
namespace x4 {
const int RAIL = 1, TP_PWR = 2, TP_RST = 4, TP_INT = 10, SDA = 39, SCL = 38, TP_ADDR = 0x5D, RTC = 0x51, GAUGE = 0x63;
const int EPD_SCK = 12, EPD_MOSI = 11, EPD_CS = 13, EPD_DC = 18, EPD_RST = 14, EPD_BUSY = 6;
const int FL_COOL = 8, FL_WARM = 9, SD_PWR = 5, SD_CLK = 41, SD_CMD = 42, SD_D0 = 40, CHG = 21;
}
static bool driven[49];   // pins the x4 checks drive or use as a bus: no edge/adc reports for these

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

// ======================= X4 Pro checks =======================
static bool x4Up = false;
static int i2cRd(int addr, uint16_t reg, bool r16, uint8_t* out, int n) {
  Wire.beginTransmission(addr); if (r16) Wire.write(reg >> 8); Wire.write(reg & 0xFF);
  int e = Wire.endTransmission(false); if (e) return -e;
  if (Wire.requestFrom(addr, n) != n) return -9;
  for (int i = 0; i < n; i++) out[i] = Wire.read();
  return n;
}
static void i2cWr16(int addr, uint16_t reg, uint8_t v) { Wire.beginTransmission(addr); Wire.write(reg >> 8); Wire.write(reg & 0xFF); Wire.write(v); Wire.endTransmission(); }
static void x4Power() {
  for (int p : {x4::RAIL, x4::TP_PWR, x4::TP_RST, x4::TP_INT, x4::SDA, x4::SCL, x4::EPD_SCK, x4::EPD_MOSI, x4::EPD_CS, x4::EPD_DC, x4::EPD_RST, x4::EPD_BUSY,
                x4::FL_COOL, x4::FL_WARM, x4::SD_PWR, x4::SD_CLK, x4::SD_CMD, x4::SD_D0}) driven[p] = true;
  pinMode(x4::RAIL, OUTPUT); digitalWrite(x4::RAIL, 1); delay(20);
  // GT911: power on (active low), INT low while RST rises selects address 0x5D
  pinMode(x4::TP_INT, OUTPUT); digitalWrite(x4::TP_INT, 0);
  pinMode(x4::TP_RST, OUTPUT); digitalWrite(x4::TP_RST, 0);
  pinMode(x4::TP_PWR, OUTPUT); digitalWrite(x4::TP_PWR, 0); delay(20);
  digitalWrite(x4::TP_RST, 1); delay(10); pinMode(x4::TP_INT, INPUT); delay(80);
  Wire.end(); Wire.begin(x4::SDA, x4::SCL, 400000); Wire.setTimeOut(20);
  x4Up = true;
}
static String hex(const uint8_t* b, int n) { String s; char t[4]; for (int i = 0; i < n; i++) { snprintf(t, sizeof t, "%02x", b[i]); s += t; } return s; }
static int bcd(uint8_t v) { return (v >> 4) * 10 + (v & 15); }

// ---- e-paper on the X4 Pro pins: bit-banged so we can also read back on the MOSI line (3-wire read) ----
static int epdCtl = -1;   // -1 unknown, 0 SSD1677, 1 UC81xx
static void bbByte(uint8_t v) { for (int i = 7; i >= 0; i--) { digitalWrite(x4::EPD_MOSI, (v >> i) & 1); digitalWrite(x4::EPD_SCK, 1); digitalWrite(x4::EPD_SCK, 0); } }
static void eCmd(uint8_t c) { digitalWrite(x4::EPD_DC, 0); digitalWrite(x4::EPD_CS, 0); bbByte(c); digitalWrite(x4::EPD_CS, 1); }
static void eDat(uint8_t d) { digitalWrite(x4::EPD_DC, 1); digitalWrite(x4::EPD_CS, 0); bbByte(d); digitalWrite(x4::EPD_CS, 1); }
static String eRead(uint8_t c, int n) {
  digitalWrite(x4::EPD_DC, 0); digitalWrite(x4::EPD_CS, 0); bbByte(c);
  digitalWrite(x4::EPD_DC, 1); pinMode(x4::EPD_MOSI, INPUT); uint8_t b[8] = {0};
  for (int k = 0; k < n && k < 8; k++) for (int i = 7; i >= 0; i--) { digitalWrite(x4::EPD_SCK, 1); delayMicroseconds(2); b[k] |= digitalRead(x4::EPD_MOSI) << i; digitalWrite(x4::EPD_SCK, 0); delayMicroseconds(2); }
  digitalWrite(x4::EPD_CS, 1); pinMode(x4::EPD_MOSI, OUTPUT); return hex(b, n);
}
static void ePins() {
  for (int p : {x4::EPD_SCK, x4::EPD_MOSI, x4::EPD_CS, x4::EPD_DC, x4::EPD_RST}) pinMode(p, OUTPUT);
  pinMode(x4::EPD_BUSY, INPUT); digitalWrite(x4::EPD_CS, 1); digitalWrite(x4::EPD_SCK, 0);
}
static void eReset() { digitalWrite(x4::EPD_RST, 0); delay(10); digitalWrite(x4::EPD_RST, 1); delay(20); }
// time (ms) BUSY stays at level `lvl` after a command, up to `ms`
static int busyFor(int lvl, uint32_t ms) { uint32_t t = millis(); delay(1); while (digitalRead(x4::EPD_BUSY) == lvl && millis() - t < ms) delay(1); return millis() - t; }
static void epdDetect(String& js) {
  ePins(); eReset();
  uint32_t t = millis(); int hi = 0, n = 0; while (millis() - t < 100) { hi += digitalRead(x4::EPD_BUSY); n++; delay(2); }
  int idle = hi * 2 > n;
  String rev = eRead(0x70, 3), flg = eRead(0x71, 1), ssdStatus = eRead(0x2F, 1);
  // confirm by behaviour: SSD1677 raises BUSY during SW reset; UC81xx pulls BUSY_N low during power-on
  int ssdMs = 0, ucMs = 0;
  if (idle == 0) { eCmd(0x12); ssdMs = busyFor(1, 2000); }
  else { eCmd(0x04); ucMs = busyFor(0, 2000); eCmd(0x02); busyFor(0, 2000); }
  epdCtl = idle ? (ucMs > 0 ? 1 : -1) : (ssdMs > 0 ? 0 : -1);
  js += ",\"epd\":{\"busyIdle\":" + String(idle) + ",\"ssdResetMs\":" + ssdMs + ",\"ucPowerOnMs\":" + ucMs + ",\"rev\":\"" + rev + "\",\"flg\":\"" + flg +
        "\",\"ssdStatus\":\"" + ssdStatus + "\",\"ctl\":\"" + (epdCtl == 0 ? "SSD1677" : epdCtl == 1 ? "UC81xx" : "unknown") + "\"}";
}
// Orientation test pattern, in panel-native coordinates (800 wide x 480 high, origin = panel's first pixel):
// a big black square at the origin corner and a small one at the far end of the first row.
static bool patternBlack(int x, int y, int pat) {
  if (pat == 0) return false;
  if (pat == 1) return true;
  return (x < 200 && y < 200) || (x >= 720 && y < 80);
}
static void epdDraw(int pat, int inv) {
  if (!x4Up) x4Power();
  String js; if (epdCtl < 0) epdDetect(js);
  ePins(); uint32_t t0 = millis(); int busyMs = 0;
  if (epdCtl == 1) {
    // UC8279 as wired on the X4 Pro (FreeInk Uc8279X4Driver): 800x600 controller window, visible rows 120..599,
    // gate-scan order 0xE1 0x02, 1 = white in both RAM planes (inv=1 flips that).
    auto plane = [&](uint8_t cmd, bool blank) {
      eCmd(cmd); digitalWrite(x4::EPD_DC, 1); digitalWrite(x4::EPD_CS, 0);
      for (int r = 0; r < 600; r++) for (int xb = 0; xb < 100; xb++) {
        uint8_t v = 0xFF;
        if (!blank && r >= 120) { int y = r - 120; v = 0; for (int k = 0; k < 8; k++) if (!patternBlack(xb * 8 + k, y, pat)) v |= 0x80 >> k; }
        bbByte(inv ? ~v : v);
      }
      digitalWrite(x4::EPD_CS, 1);
    };
    digitalWrite(x4::EPD_RST, 1); delay(10); eReset(); delay(50);
    eCmd(0x00); eDat(0x37); eDat(0x48);
    eCmd(0x61); for (uint8_t d : {0x03, 0x20, 0x02, 0x58}) eDat(d);
    eCmd(0x65); for (int i = 0; i < 4; i++) eDat(0);
    eCmd(0x03); eDat(0x00);
    eCmd(0x30); eDat(0x09);
    eCmd(0xE1); eDat(0x02);
    plane(0x13, false);
    plane(0x10, true);
    eCmd(0x50); eDat(0x97); eCmd(0xE0); eDat(0x02); eCmd(0xE5); eDat(0x1E);
    eCmd(0x04); busyFor(0, 3000); eCmd(0x82); eDat(0x14);
    eCmd(0x00); eDat(0x17); eDat(0x48);
    eCmd(0x12); busyMs = busyFor(0, 15000);
    eCmd(0x02); busyFor(0, 3000);
  } else {
    auto stream = [&]() {
      digitalWrite(x4::EPD_DC, 1); digitalWrite(x4::EPD_CS, 0);
      for (int y = 0; y < 480; y++) for (int xb = 0; xb < 100; xb++) {
        uint8_t v = 0; for (int k = 0; k < 8; k++) if (!patternBlack(xb * 8 + k, y, pat)) v |= 0x80 >> k;
        bbByte(inv ? ~v : v);
      }
      digitalWrite(x4::EPD_CS, 1);
    };
    eReset(); eCmd(0x12); busyFor(1, 2000);
    eCmd(0x18); eDat(0x80);
    eCmd(0x0C); for (uint8_t d : {0xAE, 0xC7, 0xC3, 0xC0, 0x40}) eDat(d);
    eCmd(0x01); eDat(0xDF); eDat(0x01); eDat(0x02);
    eCmd(0x3C); eDat(0x01);
    eCmd(0x11); eDat(0x03);
    eCmd(0x44); eDat(0); eDat(0); eDat(0x1F); eDat(0x03);
    eCmd(0x45); eDat(0); eDat(0); eDat(0xDF); eDat(0x01);
    for (uint8_t ram : {0x24, 0x26}) { eCmd(0x4E); eDat(0); eDat(0); eCmd(0x4F); eDat(0); eDat(0); eCmd(ram); stream(); }
    eCmd(0x22); eDat(0xF7); eCmd(0x20); busyMs = busyFor(1, 15000);
  }
  Serial.printf("{\"t\":\"epddraw\",\"inv\":%d,\"ctl\":\"%s\",\"pattern\":%d,\"busyMs\":%d,\"totalMs\":%lu}\n", inv, epdCtl == 1 ? "UC81xx" : "SSD1677", pat, busyMs, millis() - t0);
}

static void x4Check() {
  x4Power();
  String js = "{\"t\":\"hw\",\"rail\":" + String(digitalRead(x4::RAIL)) + ",\"chg\":" + String(digitalRead(x4::CHG)) + ",\"i2c\":[";
  int cnt = 0;
  for (int a = 8; a < 120; a++) { Wire.beginTransmission(a); if (Wire.endTransmission() == 0) { js += (cnt++ ? "," : "") + String(a); } }
  js += "]";
  uint8_t b[16];
  if (i2cRd(x4::TP_ADDR, 0x8140, true, b, 11) == 11) {
    char id[5] = {(char)b[0], (char)b[1], (char)b[2], (char)b[3], 0};
    js += ",\"gt911\":{\"id\":\"" + String(id) + "\",\"fw\":" + String(b[4] | b[5] << 8) + ",\"xres\":" + String(b[6] | b[7] << 8) + ",\"yres\":" + String(b[8] | b[9] << 8) + "}";
  } else js += ",\"gt911\":null";
  if (i2cRd(x4::GAUGE, 0x00, false, b, 9) == 9)
    js += ",\"gauge\":{\"raw\":\"" + hex(b, 9) + "\",\"mv\":" + String(((b[2] << 8) | b[3]) * 5 / 16) + ",\"soc\":" + String(b[4]) + "}";
  else js += ",\"gauge\":null";
  if (i2cRd(x4::RTC, 0x02, false, b, 7) == 7) {
    char t[40]; snprintf(t, sizeof t, "20%02d-%02d-%02d %02d:%02d:%02d", bcd(b[6]), bcd(b[5] & 0x1F), bcd(b[3] & 0x3F), bcd(b[2] & 0x3F), bcd(b[1] & 0x7F), bcd(b[0] & 0x7F));
    js += ",\"rtc\":{\"time\":\"" + String(t) + "\",\"lowVoltage\":" + String(b[0] >> 7) + "}";
  } else js += ",\"rtc\":null";
  // SD: power-cycle the slot (active low) and mount 1-bit SDMMC
  pinMode(x4::SD_PWR, OUTPUT); SD_MMC.end(); SD_MMC.setPins(x4::SD_CLK, x4::SD_CMD, x4::SD_D0); bool sd = false;
  for (int i = 0; i < 3 && !sd; i++) { digitalWrite(x4::SD_PWR, 1); delay(50); digitalWrite(x4::SD_PWR, 0); delay(50); sd = SD_MMC.begin("/sd", true, false, 20000); }
  if (sd) {
    js += ",\"sd\":{\"ok\":1,\"mb\":" + String((uint32_t)(SD_MMC.cardSize() >> 20)) + ",\"type\":" + String(SD_MMC.cardType()) + ",\"files\":[";
    File root = SD_MMC.open("/"); int k = 0;
    for (File f = root.openNextFile(); f && k < 12; f = root.openNextFile(), k++) { String n = f.name(); n.replace("\"", "'"); js += (k ? ",\"" : "\"") + n + (f.isDirectory() ? "/" : "") + "\""; }
    js += "]}";
    SD_MMC.end();
  } else js += ",\"sd\":{\"ok\":0}";
  epdDetect(js);
  js += "}";
  Serial.println(js);
}
// stream touch points and the GT911 status byte (Home key bit) for `ms`
static void tpStream(uint32_t ms) {
  if (!x4Up) x4Power();
  uint32_t t0 = millis(); uint8_t lastSt = 0; int lastX = -99, lastY = -99;
  Serial.printf("{\"t\":\"log\",\"msg\":\"touch stream for %u ms\"}\n", ms);
  while (millis() - t0 < ms) {
    uint8_t st, p[8];
    if (i2cRd(x4::TP_ADDR, 0x814E, true, &st, 1) == 1 && (st & 0x80)) {
      int n = st & 0x0F, x = -1, y = -1;
      if (n && i2cRd(x4::TP_ADDR, 0x814F, true, p, 8) == 8) { x = p[1] | p[2] << 8; y = p[3] | p[4] << 8; }
      i2cWr16(x4::TP_ADDR, 0x814E, 0);
      if ((st & 0x7F) != (lastSt & 0x7F) || abs(x - lastX) + abs(y - lastY) > 6) {
        Serial.printf("{\"t\":\"tp\",\"st\":%d,\"n\":%d,\"key\":%d,\"x\":%d,\"y\":%d,\"int\":%d,\"ms\":%lu}\n", st, n, (st >> 4) & 1, x, y, digitalRead(x4::TP_INT), millis());
        lastSt = st; lastX = x; lastY = y;
      }
    }
    delay(10);
  }
  Serial.println("{\"t\":\"log\",\"msg\":\"touch stream done\"}");
}
// 0 and 1023 drive the pin as a plain digital output (LOW / HIGH); anything in between uses LEDC PWM.
static bool lightPwm[49];
static void lightPin(int p, int v) {
  if (lightPwm[p]) { ledcDetach(p); lightPwm[p] = false; }
  pinMode(p, OUTPUT);   // take the pad back from the ADC first
  if (v <= 0 || v >= 1023) { digitalWrite(p, v > 0); return; }
  lightPwm[p] = ledcAttach(p, 19000, 10);
  if (lightPwm[p]) ledcWrite(p, v); else Serial.printf("{\"t\":\"log\",\"msg\":\"ledcAttach failed on pin %d\"}\n", p);
}
// Front-light hunt: drive each candidate pin HIGH for 2.5 s at the weakest drive strength (~5 mA, safe even if
// another chip drives the same line), then release it. The wizard asks the user to click when the light comes on.
static void lightSweep() {
  if (!x4Up) x4Power();
  lightPin(x4::FL_COOL, 0); lightPin(x4::FL_WARM, 0);
  for (int p : {8, 9, 15, 16, 17, 45, 46, 47, 48}) {
    driven[p] = true; Serial.printf("{\"t\":\"sweep\",\"pin\":%d}\n", p);
    pinMode(p, OUTPUT); gpio_set_drive_capability((gpio_num_t)p, GPIO_DRIVE_CAP_0); digitalWrite(p, 1);
    delay(2500);
    digitalWrite(p, 0); pinMode(p, INPUT); gpio_set_drive_capability((gpio_num_t)p, GPIO_DRIVE_CAP_2);
    delay(300);
  }
  Serial.println("{\"t\":\"log\",\"msg\":\"light sweep done\"}");
}
static void light(int cool, int warm) {
  if (!x4Up) x4Power();
  lightPin(x4::FL_COOL, cool); lightPin(x4::FL_WARM, warm);
  Serial.printf("{\"t\":\"log\",\"msg\":\"light cool %d warm %d (of 1023), pins read %d/%d\"}\n", cool, warm, digitalRead(x4::FL_COOL), digitalRead(x4::FL_WARM));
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
  else if (cmd == "x4") x4Check();
  else if (cmd == "tp") tpStream(n >= 1 && a[0] > 0 && a[0] < 60000 ? a[0] : 8000);
  else if (cmd == "light" && n >= 2) light(constrain(a[0], 0, 1023), constrain(a[1], 0, 1023));
  else if (cmd == "lightsweep") lightSweep();
  else if (cmd == "epdtest") epdDraw(n >= 1 ? a[0] : 2, n >= 2 ? a[1] : 0);
  else Serial.println("{\"t\":\"log\",\"msg\":\"commands: x4 | tp MS | light COOL WARM | lightsweep | epdtest 0/1/2 [inv] | info | snap | i2c | touch MS | pwm PIN DUTY | out PIN 0/1 | in PIN | epd SCK MOSI CS DC RST BUSY [black]\"}");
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
    if (!isDigitalOnly(p) || driven[p]) continue;
    int v = digitalRead(p);
    if (v != levels[p]) { levels[p] = v; Serial.printf("{\"t\":\"edge\",\"pin\":%d,\"v\":%d,\"ms\":%lu}\n", p, v, millis()); }
  }
  if (millis() - lastAdc > 40) {
    lastAdc = millis();
    for (int p = 1; p <= 20; p++) {
      if (reserved(p) || driven[p]) continue; int mv = analogReadMilliVolts(p);
      if (abs(mv - adcLast[p]) > 120) { adcLast[p] = mv; Serial.printf("{\"t\":\"adc\",\"pin\":%d,\"mv\":%d,\"ms\":%lu}\n", p, mv, millis()); }
    }
  }
  if (millis() - lastInfo > 10000) { lastInfo = millis(); info(); }
  delay(2);
}
