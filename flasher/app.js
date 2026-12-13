import { ESPLoader, Transport } from "./esptool.js?v=__V__";
import { md5 } from "./md5.js?v=__V__";

const $ = (id) => document.getElementById(id);
const VID = 0x303a;                      // Espressif native USB
const TOUCH_ADDR = { 0x5d: "GT911", 0x14: "GT911 (alt)", 0x38: "FT6x36 / FT5x06", 0x15: "CST816 / CST328", 0x1a: "CST8xx", 0x48: "TMP/ADS or touch", 0x24: "Cypress touch", 0x0e: "?" };
const OTHER_ADDR = { 0x34: "AXP PMIC", 0x36: "fuel gauge (MAX17048)", 0x55: "BQ27xxx fuel gauge", 0x6b: "BQ25xxx charger", 0x51: "RTC (PCF8563)", 0x68: "RTC / IMU", 0x18: "accelerometer", 0x19: "accelerometer", 0x3c: "OLED?", 0x20: "IO expander", 0x21: "IO expander", 0x40: "LED driver?", 0x60: "LED driver?" };

let port = null, transport = null, loader = null, flashBytes = 0, chipText = "";
let manifest = [];

if ("serial" in navigator) navigator.serial.addEventListener("disconnect", (e) => {
  if (e.target === port || e.target === monPort) {
    term.writeLine("!! The device dropped off USB. It rebooted, went to sleep, or the cable/port lost power or data. Wake it (or use download mode) and Connect again; a backup resumes where it stopped.");
    phase("Device disconnected");
  }
});
if (!("serial" in navigator)) { $("unsupported").classList.remove("hide"); $("bConnect").disabled = true; $("bMon").disabled = true; }

const logEl = $("log");
const term = { clean() { logEl.textContent = ""; }, writeLine(s) { logEl.textContent += s + "\n"; logEl.scrollTop = 1e9; }, write(s) { logEl.textContent += s; logEl.scrollTop = 1e9; } };
function phase(t, v = null, max = 1) { $("phase").textContent = t; if (v !== null) { $("prog").max = max; $("prog").value = v; } }
function busy(b) { for (const id of ["bBackup", "bFlash", "bErase", "bDisconnect"]) $(id).disabled = b || !loader; $("bConnect").disabled = b || !!loader; $("bMon").disabled = b || !!loader; }
function dl(el, rows) { el.innerHTML = rows.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join(""); }
const fmtMB = (n) => (n / 1048576).toFixed(n % 1048576 ? 2 : 0) + " MB";

async function loadManifest() {
  try { manifest = await (await fetch("firmware/manifest.json", { cache: "no-store" })).json(); } catch { manifest = []; }
  const sel = $("image"); sel.innerHTML = "";
  for (const m of manifest) sel.add(new Option(`${m.name}  (${m.version})`, m.id));
  sel.add(new Option("Local file at 0x0 (e.g. restore your backup)…", "local"));
  sel.onchange = () => $("localPick").classList.toggle("hide", sel.value !== "local");
  sel.onchange();
}
loadManifest();

$("bConnect").onclick = async () => {
  try {
    port = await navigator.serial.requestPort({});
    transport = new Transport(port, false);
    // Native USB (303a:1001) ignores baud rate, and esptool-js changes baud by closing and reopening the port,
    // which can lose the device. Only change baud on real USB-UART bridges.
    const native = port.getInfo().usbVendorId === VID;
    loader = new ESPLoader({ transport, baudrate: native ? 115200 : 921600, romBaudrate: 115200, terminal: term });
    busy(true); phase("Connecting…");
    chipText = await loader.main($("resetMode").value);
    const desc = await loader.chip.getChipDescription(loader);
    const feats = await loader.chip.getChipFeatures(loader);
    const mac = await loader.chip.readMac(loader);
    const xtal = await loader.chip.getCrystalFreq(loader);
    const sizeStr = await loader.detectFlashSize();           // e.g. "16MB"
    flashBytes = parseInt(sizeStr) * 1048576 || 0;
    const id = await loader.readFlashId();
    const psram = feats.find((f) => /PSRAM/i.test(f)) || "none reported";
    dl($("chip"), [["Chip", desc], ["Features", feats.join(", ")], ["PSRAM", psram], ["Crystal", xtal + " MHz"], ["MAC", mac],
      ["Flash", `${sizeStr || "?"} (JEDEC id 0x${id.toString(16)})`]]);
    if (!/ESP32-S3/i.test(desc)) term.writeLine("WARNING: this is not an ESP32-S3. Is this really an X4 Pro?");
    const auto = manifest.find((m) => m.firmware && m.flashSize === sizeStr);
    if (auto) $("image").value = auto.id;
    phase("Connected"); loader && busy(false);
  } catch (e) { term.writeLine("Connect failed: " + e.message); phase("Not connected"); await cleanup(); busy(false); }
};
async function cleanup() { try { await transport?.disconnect(); } catch {} loader = null; transport = null; dl($("chip"), []); }
$("bDisconnect").onclick = async () => { await cleanup(); busy(false); phase("Disconnected"); };

// Backup: 64 KB chunks, each verified against the chip's MD5 and retried. Progress survives a reconnect (resume).
const CHUNK = 0x40000;  // 256 KB per verified read
let backup = null;   // { mac, size, data: Uint8Array, done: bytes }
// Our own READ_FLASH loop, matching Python esptool: at most 64 packets in flight (esptool-js asks for 1024, which
// overruns the native USB link), and it consumes the 16-byte MD5 the stub sends after the data (esptool-js leaves it
// in the buffer, which desyncs the next command). The MD5 also verifies the chunk.
async function readChunk(addr, len) {
  const L = loader, T = L.transport, u32 = (v) => L._intToByteArray(v);
  let pkt = L._appendArray(u32(addr), u32(len)); pkt = L._appendArray(pkt, u32(0x1000)); pkt = L._appendArray(pkt, u32(64));
  const res = await L.checkCommand("read flash", L.ESP_READ_FLASH, pkt);
  if (res != 0) throw new Error("read command rejected: " + res);
  const out = new Uint8Array(len); let got = 0;
  while (got < len) {
    const p = await T.read(3000);
    if (!(p instanceof Uint8Array) || !p.length) continue;
    if (got + p.length > len) throw new Error("too much data");
    out.set(p, got); got += p.length;
    await T.write(u32(got));                       // ack: bytes received so far
  }
  const digest = await T.read(3000);
  const hex = Array.from(digest).map((b) => b.toString(16).padStart(2, "0")).join("");
  if (hex !== md5(out)) throw new Error("checksum mismatch");
  return out;
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
$("bBackup").onclick = async () => {
  if (!flashBytes) return term.writeLine("Unknown flash size; cannot back up.");
  const mac = ($("chip").textContent.match(/([0-9a-f]{2}:){5}[0-9a-f]{2}/i) || ["x4pro"])[0].replace(/:/g, "");
  if (!backup || backup.mac !== mac || backup.size !== flashBytes) backup = { mac, size: flashBytes, data: new Uint8Array(flashBytes), done: 0 };
  else if (backup.done) term.writeLine(`Resuming backup at ${fmtMB(backup.done)}`);
  busy(true); const t0 = performance.now();
  try {
    while (backup.done < backup.size) {
      const addr = backup.done, len = Math.min(CHUNK, backup.size - addr);
      let ok = false, lastErr;
      for (let attempt = 1; attempt <= 6 && !ok; attempt++) {
        try {
          const part = await readChunk(addr, len);
          backup.data.set(part, addr); ok = true;
        } catch (e) {
          lastErr = e; term.writeLine(`0x${addr.toString(16)}: ${e.message} (try ${attempt}/6)`);
          // let any half-sent packet finish arriving, then throw it away so the next command starts clean
          // the stub keeps streaming the aborted read: drain until the line has been quiet for 400 ms
          let quiet = 0; const t0d = Date.now();
          while (quiet < 400 && Date.now() - t0d < 15000) {
            const had = loader.transport.buffer.length; loader.transport.buffer = new Uint8Array(0);
            await sleep(100); quiet = had || loader.transport.buffer.length ? 0 : quiet + 100;
          }
        }
      }
      if (!ok) throw new Error(`${lastErr.message}. Click Disconnect, then Connect, then Back up again: it resumes at ${fmtMB(backup.done)}.`);
      backup.done += len;
      const secs = (performance.now() - t0) / 1000;
      phase(`Reading flash ${fmtMB(backup.done)} / ${fmtMB(backup.size)} · ${(backup.done / 1024 / Math.max(secs, 0.1)).toFixed(0)} KB/s`, backup.done, backup.size);
    }
    const whole = md5(backup.data);
    const hash = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", backup.data))).map((b) => b.toString(16).padStart(2, "0")).join("");
    const name = `x4pro-backup-${mac}-${new Date().toISOString().slice(0, 10)}.bin`;
    const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([backup.data])); a.download = name; a.click();
    term.writeLine(`Backup saved as ${name}\nevery 256 KB chunk matched the chip's MD5\nMD5     ${whole}\nSHA-256 ${hash}`);
    phase("Backup done ✓", 1, 1); backup = null;
  } catch (e) { term.writeLine("Backup paused: " + e.message); phase(`Backup paused at ${fmtMB(backup.done)}`); }
  busy(false);
};

async function getImage() {
  const sel = $("image").value;
  if (sel === "local") { const f = $("file").files[0]; if (!f) throw new Error("Choose a .bin file first"); return { name: f.name, data: new Uint8Array(await f.arrayBuffer()) }; }
  const m = manifest.find((x) => x.id === sel);
  if (m.flashSize && flashBytes && parseInt(m.flashSize) * 1048576 > flashBytes) throw new Error(`${m.name} needs ${m.flashSize} flash but this device has ${fmtMB(flashBytes)}`);
  phase(`Downloading ${m.file}…`);
  // never reuse a cached image: a stale copy silently flashed an old build once
  const r = await fetch(`firmware/${m.file}?v=__V__`, { cache: "no-store" }); if (!r.ok) throw new Error("download failed: " + r.status);
  const data = new Uint8Array(await r.arrayBuffer());
  term.writeLine(`Downloaded ${m.file} from build __V__ (${fmtMB(data.length)}, MD5 ${md5(data)})`);
  return { name: m.name, data };
}
// Flash in 512 KB pieces. Each piece is checked against the chip's own MD5 after writing (esptool-js only verifies
// when asked to), retried on a stall, and progress survives a reconnect: a failed flash resumes at the failed piece.
const PIECE = 0x80000;
let flashJob = null;   // { name, data, done }
async function drainSerial() {
  let quiet = 0; const t0 = Date.now();
  while (quiet < 400 && Date.now() - t0 < 15000) {
    const had = loader.transport.buffer.length; loader.transport.buffer = new Uint8Array(0);
    await sleep(100); quiet = had || loader.transport.buffer.length ? 0 : quiet + 100;
  }
}
$("bFlash").onclick = async () => {
  busy(true);
  try {
    const img = await getImage();
    if (flashBytes && img.data.length > flashBytes) throw new Error("image is larger than the flash");
    const resume = flashJob && flashJob.name === img.name && flashJob.data.length === img.data.length && flashJob.done > 0;
    if (!confirm(resume ? `Resume writing ${img.name} at ${fmtMB(flashJob.done)}?`
        : `Write ${img.name} (${fmtMB(img.data.length)}) to the device at 0x0?${$("eraseAll").checked ? "\nThe whole flash will be erased first." : ""}\n\nHave you saved a backup of the stock firmware?`)) { busy(false); return; }
    if (!resume) {
      flashJob = { name: img.name, data: img.data, done: 0 };
      if ($("eraseAll").checked) { phase("Erasing whole flash (can take ~30 s)…"); await loader.eraseFlash(); }
    } else term.writeLine(`Resuming at ${fmtMB(flashJob.done)}`);
    const total = flashJob.data.length, t0 = performance.now();
    while (flashJob.done < total) {
      const addr = flashJob.done, part = flashJob.data.subarray(addr, Math.min(total, addr + PIECE));
      let ok = false, lastErr;
      for (let attempt = 1; attempt <= 4 && !ok; attempt++) {
        try {
          await loader.writeFlash({ fileArray: [{ data: part, address: addr }], flashMode: "keep", flashFreq: "keep", flashSize: "keep",
            eraseAll: false, compress: true, calculateMD5Hash: (b) => md5(b),
            reportProgress: (_i, w, t) => phase(`Writing ${fmtMB(addr + part.length * w / t)} / ${fmtMB(total)}`, addr + part.length * w / t, total) });
          ok = true;
        } catch (e) {
          lastErr = e; term.writeLine(`write 0x${addr.toString(16)}: ${e.message} (try ${attempt}/4)`);
          await drainSerial();
        }
      }
      if (!ok) throw new Error(`${lastErr.message.replace(/\.$/, "")}. The device will not boot until this finishes: click Disconnect, then Connect, then Flash again; it resumes at ${fmtMB(flashJob.done)}.`);
      flashJob.done += part.length;
    }
    term.writeLine(`Wrote ${fmtMB(total)} in ${((performance.now() - t0) / 1000).toFixed(0)} s; every piece matched the chip's MD5.`);
    flashJob = null;
    phase("Verified. Rebooting…", 1, 1);
    await loader.after("hard_reset");
    await cleanup(); term.writeLine("Done. Click “Open monitor” to see the firmware's output.");
    phase("Flashed ✓");
  } catch (e) { term.writeLine("Flash failed: " + e.message); phase("Flash failed"); }
  busy(false);
};
$("bErase").onclick = async () => {
  if (!confirm("Erase the entire flash? The device will not boot until you flash something.")) return;
  busy(true); phase("Erasing (can take ~30 s)…");
  try { await loader.eraseFlash(); phase("Erased", 1, 1); } catch (e) { term.writeLine("Erase failed: " + e.message); }
  busy(false);
};

// ---------------- monitor / probe ----------------
let monPort = null, monReader = null, monStop = false, levels = {}, adc = {};
const monEl = $("mon");
function monLine(s) { monEl.textContent += s + "\n"; if (monEl.textContent.length > 200000) monEl.textContent = monEl.textContent.slice(-150000); monEl.scrollTop = 1e9; }
async function findPort() {
  for (let i = 0; i < 20; i++) {           // the chip re-enumerates after reset: wait for it
    const ports = (await navigator.serial.getPorts()).filter((p) => p.getInfo().usbVendorId === VID);
    if (ports.length) return ports[0];
    await new Promise((r) => setTimeout(r, 300));
  }
  return navigator.serial.requestPort({});
}
$("bMon").onclick = () => openMonitor();
async function openMonitor() {
  if (monPort?.readable) return true;
  try {
    monPort = await findPort(); await monPort.open({ baudRate: 115200 });
    // keep DTR low: on the ESP32-S3's built-in USB, DTR high at the moment of a reset means "boot into download mode"
    try { await monPort.setSignals({ dataTerminalReady: false, requestToSend: false }); } catch {}
    $("bMon").disabled = true; $("bMonStop").disabled = false; $("bConnect").disabled = true; $("monState").textContent = "listening";
    monStop = false; note("[monitor] opened"); readLoop(); return true;
  } catch (e) { $("monState").textContent = "could not open: " + e.message; return false; }
}
async function restartDevice() {
  if (!monPort) { if (!(await openMonitor())) return; }
  try {
    await monPort.setSignals({ dataTerminalReady: false, requestToSend: false }); await new Promise((r) => setTimeout(r, 50));
    await monPort.setSignals({ dataTerminalReady: false, requestToSend: true }); await new Promise((r) => setTimeout(r, 120));
    await monPort.setSignals({ dataTerminalReady: false, requestToSend: false });
    note("[restart signal sent: the port drops for a moment while the chip reboots]");
  } catch (e) { note("[restart failed: " + e.message + "]"); }
}
$("bRestart").onclick = restartDevice;
$("bSaveLog").onclick = () => {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([rawLog.map((l) => { const i = l.indexOf(" "); return new Date(+l.slice(0, i)).toISOString().slice(11, 23) + " " + l.slice(i + 1); }).join("\n")], { type: "text/plain" }));
  a.download = `x4pro-log-${new Date().toISOString().slice(0, 19).replace(/[:T]/g, "-")}.txt`; a.click();
};
$("bMonStop").onclick = async () => { monStop = true; try { await monReader?.cancel(); } catch {} };
async function readLoop() {
  const dec = new TextDecoder(); let buf = "";
  try {
    while (monPort.readable && !monStop) {
      monReader = monPort.readable.getReader();
      try {
        for (;;) { const { value, done } = await monReader.read(); if (done) break; buf += dec.decode(value, { stream: true });
          let i; while ((i = buf.indexOf("\n")) >= 0) { const l = buf.slice(0, i).replace(/\r$/, ""); buf = buf.slice(i + 1); handleLine(l); } }
      } finally { monReader.releaseLock(); }
    }
  } catch (e) { note("[monitor] " + e.message); }
  try { await monPort.close(); } catch {}
  $("bMon").disabled = false; $("bMonStop").disabled = true; $("bConnect").disabled = false; $("monState").textContent = "closed";
  if (!monStop) reconnectMonitor();
}
// The device's USB port vanishes whenever the chip resets (Reset button, Restart device, a crash, deep sleep).
// Keep looking for it for a minute and reopen the monitor as soon as it is back, so boot output isn't lost.
async function reconnectMonitor() {
  note("[monitor] device disconnected; waiting for it to come back…"); $("monState").textContent = "waiting for the device…";
  const t0 = Date.now();
  while (Date.now() - t0 < 60000) {
    if (monStop || monPort?.readable) return;   // closed by the user, or already reopened elsewhere
    const ports = (await navigator.serial.getPorts()).filter((p) => p.getInfo().usbVendorId === VID);
    for (const p of ports) {
      try {
        await p.open({ baudRate: 115200 }); monPort = p;
        try { await monPort.setSignals({ dataTerminalReady: false, requestToSend: false }); } catch {}
        note(`[monitor] reconnected after ${((Date.now() - t0) / 1000).toFixed(1)} s`);
        $("bMon").disabled = true; $("bMonStop").disabled = false; $("bConnect").disabled = true; $("monState").textContent = "listening";
        readLoop(); return;
      } catch {}
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  note("[monitor] the device did not come back within 60 s (no USB port). It may be stuck before USB starts, or asleep.");
  $("monState").textContent = "device gone";
}
function note(l) { monLine(l); rawLog.push(`${Date.now()} ${l}`); }
async function send(cmd) {
  if (!monPort?.writable) return monLine("[open the monitor first]");
  const w = monPort.writable.getWriter(); await w.write(new TextEncoder().encode(cmd + "\n")); w.releaseLock(); monLine("> " + cmd);
}
const listeners = []; const rawLog = []; let lastInfo = null, lastSnap = null;
function handleLine(l) {
  monLine(l); rawLog.push(`${Date.now()} ${l}`); if (rawLog.length > 20000) rawLog.shift();
  if (!l.startsWith("{")) return;
  let m; try { m = JSON.parse(l); } catch { return; }
  if (m.t === "info") lastInfo = m; if (m.t === "gpio") lastSnap = structuredClone(m);
  for (const f of listeners) f(m);
  if (m.t === "info") dl($("pinfo"), [["Chip", `${m.chip} rev ${m.rev}, ${m.cores} cores @ ${m.cpuMHz} MHz`], ["Flash", fmtMB(m.flash)], ["PSRAM", `${fmtMB(m.psram)} (${fmtMB(m.psramFree)} free)`], ["MAC", m.mac], ["IDF", m.sdk]]);
  if (m.t === "gpio") { levels = m.v; adc = m.adc; drawPins(); drawAdc(); }
  if (m.t === "edge") { levels[m.pin] = m.v; drawPins(m.pin); event(m.ms, "GPIO " + m.pin, m.v ? "→ high" : "→ low"); }
  if (m.t === "adc") { const was = adc[m.pin]; adc[m.pin] = m.mv; drawAdc(m.pin); event(m.ms, "ADC GPIO " + m.pin, `${was ?? "?"} → ${m.mv} mV`); }
  if (m.t === "i2c") { const names = m.addr.map((a) => `0x${a.toString(16)}`).join(" ");
    const guess = m.addr.map((a) => TOUCH_ADDR[a] || OTHER_ADDR[a]).filter(Boolean).join(", ");
    $("i2c").insertAdjacentHTML("beforeend", `<tr><td>${m.sda}</td><td>${m.scl}</td><td>${names}</td><td>${guess}</td></tr>`); }
  if (m.t === "epd") $("epd").textContent = `BUSY after reset: ${m.busyAfterReset}\nSW reset: ${m.swResetMs} ms ${m.swResetOk ? "(ok)" : "(timeout)"}\nFull refresh: ${m.refreshMs} ms ${m.refreshOk ? "(ok)" : "(timeout)"}\n` +
    (m.refreshMs > 500 && m.refreshOk ? "BUSY behaved like a real panel. Look at the screen!" : "BUSY did not look like a panel refresh. Try other pins.");
}
function event(ms, what, change) {
  const t = $("events"); t.rows[0].insertAdjacentHTML("afterend", `<tr><td>${(ms / 1000).toFixed(2)} s</td><td>${what}</td><td>${change}</td></tr>`);
  while (t.rows.length > 30) t.deleteRow(-1);
}
function drawPins(changed) {
  const g = $("gpio");
  if (g.children.length !== Object.keys(levels).length) g.innerHTML = Object.keys(levels).map((p) => `<div class="pin" id="p${p}">GPIO<b>${p}</b><span></span></div>`).join("");
  for (const [p, v] of Object.entries(levels)) { const el = $("p" + p); el.classList.toggle("hi", !!v); el.querySelector("span").textContent = v ? "high" : "low"; }
  if (changed !== undefined) { const el = $("p" + changed); el?.classList.add("flash"); setTimeout(() => el?.classList.remove("flash"), 50); }
}
function drawAdc(changed) {
  $("adc").innerHTML = "<tr><th>GPIO</th><th>mV</th><th></th></tr>" + Object.entries(adc).map(([p, v]) =>
    `<tr${+p === changed ? ' style="background:#ffd76a"' : ""}><td>${p}</td><td>${v}</td><td><div style="height:8px;background:#151515;width:${Math.round(v / 33)}%"></div></td></tr>`).join("");
}
document.querySelectorAll(".tabs button").forEach((b) => (b.onclick = () => {
  document.querySelectorAll(".tabs button").forEach((x) => x.classList.toggle("on", x === b));
  document.querySelectorAll("[data-p]").forEach((p) => p.classList.toggle("hide", p.dataset.p !== b.dataset.t));
}));
$("tInfo").onclick = () => send("info"); $("tSnap").onclick = () => send("snap");
$("tI2c").onclick = () => { $("i2c").innerHTML = "<tr><th>SDA</th><th>SCL</th><th>addresses</th><th>likely</th></tr>"; send("i2c"); };
let pwmT; $("pwmDuty").oninput = () => { $("pwmVal").textContent = $("pwmDuty").value; clearTimeout(pwmT); pwmT = setTimeout(() => send(`pwm ${$("pwmPin").value} ${$("pwmDuty").value}`), 120); };
$("pwmOff").onclick = () => send(`in ${$("pwmPin").value}`);
const epd = (black) => send(`epd ${["eSck", "eMosi", "eCs", "eDc", "eRst", "eBusy"].map((i) => $(i).value || -1).join(" ")} ${black}`);
$("eWhite").onclick = () => epd(0); $("eBlack").onclick = () => epd(1);
$("cmdSend").onclick = () => { send($("cmd").value); $("cmd").value = ""; };
$("cmd").onkeydown = (e) => { if (e.key === "Enter") $("cmdSend").click(); };

// ---------------- bring-up wizard ----------------
// 1) a quiet baseline and each physical button, 2) the X4 Pro hardware check (I2C chips, touch, battery, RTC, SD,
// display controller), 3) touch + Home key, 4) front light and display tests that ask what you saw.
// Ends by downloading one JSON report to share.
const W = { steps: [], i: 0, cap: null, report: null, names: [] };
const wiz = $("wiz");
const esc = (t) => String(t).replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[c]);
const X4_BUTTONS = ["Previous page (left side)", "Power on/off (right side, upper)", "Next page (right side, lower)"];
// an event counts as a press only if a pin moves AWAY from its idle level (a leftover release from the step before doesn't)
function isActivation(e) {
  if (e.t === "edge") { const idle = lastSnapIdle.v?.[e.pin]; return idle === undefined ? e.v === 0 : e.v !== idle; }
  if (e.t === "adc") { const idle = lastSnapIdle.adc?.[e.pin]; return idle !== undefined && Math.abs(e.mv - idle) > 800; }
  return false;
}
let lastSnapIdle = {};
listeners.push((m) => {
  if (!W.cap) return;
  const c = W.cap;
  if ((m.t === "edge" || m.t === "adc") && c.quiet) { c.events.push(m); if (isActivation(m)) c.active = true; c.lastAt = Date.now(); renderCapture(); }
  if (c.until && c.until(m)) { c.result = m; c.waiting = false; renderCapture(); return; }
  if (m.t === "tp" && c.kind === "tp") { c.events.push(m); renderCapture(); }
  if (m.t === "sweep" && c.kind === "sweep") { c.pin = m.pin; c.events.push(m); renderCapture(); }
  if (m.t === "log" && /light sweep done/.test(m.msg) && c.kind === "sweep") finishStep(false, c.hits.join(",") || "none");
  if (m.t === "log" && /touch stream done/.test(m.msg) && c.kind === "tp") finishStep();
});
function wizStart(quick = false) {
  lastSnapIdle = structuredClone(lastSnap || {});
  W.steps = [];
  if (!quick) {
    W.steps.push({ id: "baseline", title: "Hands off", text: "Don't touch the device for 5 seconds. This finds pins that change on their own so they can be ignored.", auto: 5000 });
    for (const n of W.names) {
      const pw = /power/i.test(n);
      W.steps.push({ id: "press", button: n, title: `Press ${n}`, text: `Press and release <b>${esc(n)}</b> once, quickly.${pw ? " <b>Brief press only, never hold the power button.</b>" : ""}`, quiet: 1200 });
    }
  }
  W.steps.push({ id: "hw", title: "Hardware check", text: "Powering up the touch controller, battery gauge, clock, SD card and display controller, and asking each one for its ID. Takes a few seconds; don't touch anything.",
    cmd: "x4", until: (m) => m.t === "hw", timeout: 30000 });
  if (!quick) W.steps.push({ id: "tp", kind: "tp", title: "Touch and Home", cmd: "tp 15000", text: "Within 15 seconds: <b>tap the top-left corner</b> of the screen, then <b>the bottom-right corner</b>, then <b>touch the Home key</b> below the screen. Hold the reader upright, Home key at the bottom." });
  const ans = (id) => W.report.steps.find((s) => s.id === id)?.answer || "";
  const lightSeen = () => ans("lightCool") === "Yes" || /^On/.test(ans("lightWarm"));
  W.steps.push({ id: "lightCool", title: "Front light (1 of 3)", cmd: "light 1023 0", ask: "Did the front light come on?", options: ["Yes", "No"] });
  W.steps.push({ id: "lightWarm", title: "Front light (2 of 3)", cmd: "light 0 1023", ask: "Is it on now, and a different colour from a moment ago (warmer, more orange)?", options: ["On, and warmer", "On, but same colour", "On, but colder", "Off"] });
  W.steps.push({ id: "lightPwm", title: "Front light (3 of 3)", cmd: "light 250 250", ask: "Is it on now, and dimmer?", options: ["On, and dimmer", "On, same brightness", "Off"], skipIf: () => !lightSeen() });
  W.steps.push({ id: "lightSweep", kind: "sweep", title: "Find the front light", cmd: "lightsweep", skipIf: lightSeen, hits: [],
    text: "The light didn't respond on the expected pins, so the probe now switches on other unused pins one at a time, 2.5 seconds each, gently. <b>Watch the screen and click “It's on now” whenever the light comes on.</b>" });
  W.steps.push({ id: "lightOff", cmd: "light 0 0", title: "Front light off", text: "Turning the light off…", auto: 600 });
  W.steps.push({ id: "display", title: "Display test", cmd: "epdtest 2", until: (m) => m.t === "epddraw", timeout: 90000,
    ask: "Hold the reader upright, Home key at the bottom. The screen should be white with two black squares. Where is the <b>big</b> black square?",
    waitText: "Drawing a test pattern on the screen. This takes up to a minute because the probe drives the panel slowly; the screen will flash.",
    options: ["Top left", "Top right", "Bottom left", "Bottom right", "Squares are split or garbled", "Screen is mostly black", "Nothing changed"] });
  W.steps.push({ id: "display2", title: "Display test", ask: "And where is the <b>small</b> black square?", options: ["Top left", "Top right", "Bottom left", "Bottom right", "There isn't one"],
    skipIf: () => !/^(Top|Bottom)/.test(ans("display")) });
  W.report = { tool: "inky bring-up wizard", build: "__V__", date: new Date().toISOString(), quick, info: lastInfo, snapshot: lastSnap, layout: quick ? [] : W.names, steps: [] };
  W.i = 0; runStep();
}
function runStep() {
  const st = W.steps[W.i]; if (!st) return finishWizard();
  if (st.skipIf && st.skipIf()) { W.i++; return runStep(); }
  W.cap = { ...st, events: [], start: Date.now(), lastAt: 0, active: false, waiting: !!st.until };
  if (st.cmd) send(st.cmd);
  const token = W.cap;
  if (st.auto) setTimeout(() => W.cap === token && finishStep(), st.auto);
  if (st.timeout) setTimeout(() => { if (W.cap === token && token.waiting) { token.timedOut = true; token.waiting = false; renderCapture(); } }, st.timeout);
  renderCapture();
}
// auto-advance a button step once a real press was seen and the line has been quiet for a while
setInterval(() => { const c = W.cap; if (c && c.quiet && c.active && Date.now() - c.lastAt > c.quiet) finishStep(); }, 200);
function finishStep(skipped = false, answer = null) {
  const c = W.cap; if (!c) return; W.cap = null;
  W.report.steps.push({ id: c.id, button: c.button || null, skipped, answer, timedOut: !!c.timedOut, result: c.result || null, ms: Date.now() - c.start, events: c.events });
  W.i++; runStep();
}
const fmtEv = (e) => e.t === "tp" ? `touch: ${e.n ? `x ${e.x}, y ${e.y}` : "released"}${e.key ? " · <b>Home key</b>" : ""}` : e.t === "edge" ? `GPIO ${e.pin} → ${e.v ? "high" : "low"}` : `ADC GPIO ${e.pin}: ${e.mv} mV`;
function hwSummary(h) {
  if (!h) return "no answer";
  const hx = (a) => "0x" + a.toString(16);
  const names = { 0x5d: "touch (GT911)", 0x14: "touch (GT911 alt)", 0x51: "clock (BM8563)", 0x63: "battery gauge (CW2017)" };
  const e = h.epd || {};
  return `<table>
    <tr><td>I²C chips</td><td>${h.i2c.length ? h.i2c.map((a) => `${hx(a)} ${names[a] || ""}`).join(", ") : "none"}</td></tr>
    <tr><td>Touch controller</td><td>${h.gt911 ? `GT${esc(h.gt911.id)}, ${h.gt911.xres}×${h.gt911.yres}` : "no answer"}</td></tr>
    <tr><td>Battery</td><td>${h.gauge ? `${h.gauge.soc}% · ${h.gauge.mv} mV` : "no answer"}</td></tr>
    <tr><td>Clock</td><td>${h.rtc ? esc(h.rtc.time) : "no answer"}</td></tr>
    <tr><td>SD card</td><td>${h.sd?.ok ? `${h.sd.mb} MB · ${h.sd.files.map(esc).join(", ") || "empty"}` : "not mounted (is a card inserted?)"}</td></tr>
    <tr><td>Display controller</td><td>${esc(e.ctl || "?")} (BUSY idle ${e.busyIdle}, ${e.ucPowerOnMs || e.ssdResetMs || 0} ms)</td></tr></table>`;
}
function renderCapture() {
  const c = W.cap; if (!c) return;
  let body = "", buttons = "";
  if (c.ask && c.waiting) body = `<p>${c.waitText || "Working…"}</p>`;
  else if (c.ask) {
    body = `${c.timedOut ? '<p class="muted">The probe didn\'t report back in time; answer from what you see.</p>' : ""}${c.result?.t === "epddraw" ? `<p class="muted">Panel driven as ${esc(c.result.ctl)}, refresh took ${c.result.busyMs} ms.</p>` : ""}<p>${c.ask}</p>`;
    buttons = c.options.map((o, k) => `<button class="${k ? "" : "primary"}" data-ans="${esc(o)}">${esc(o)}</button>`).join("");
  } else if (c.kind === "sweep") {
    body = `<p>${c.text}</p><div style="font:15px ui-monospace,Menlo,monospace;padding:8px;background:#faf9f6;border:1px solid var(--line);border-radius:8px">${c.pin != null ? `now trying GPIO ${c.pin}` : "starting…"}${c.hits.length ? `<br>you saw the light on: GPIO ${c.hits.join(", ")}` : ""}</div>`;
    buttons = '<button class="primary" id="wHit">It\'s on now</button>';
  } else if (c.id === "hw") {
    body = c.waiting ? `<p>${c.text}</p>` : hwSummary(c.result);
    if (!c.waiting) buttons = '<button class="primary" id="wNext">Continue</button>';
  }
  else {
    const ev = c.events.slice(-8).map(fmtEv).join("<br>");
    body = `<p>${c.text}</p><div style="min-height:60px;background:#faf9f6;border:1px solid var(--line);border-radius:8px;padding:8px;font:13px ui-monospace,Menlo,monospace">${ev || (c.kind === "tp" ? "waiting for touches…" : c.auto ? "" : "waiting for a change…")}</div>`;
    buttons = c.quiet ? '<button class="primary" id="wNext">Done</button><button id="wRetry">Redo</button><button id="wSkip">Nothing changed, skip</button>' : c.kind ? '<button class="primary" id="wNext">Done</button>' : "";
  }
  wiz.innerHTML = `<div class="muted">Step ${W.i + 1} of ${W.steps.length}</div><h3 style="margin:4px 0 6px;font-size:20px">${esc(c.title)}</h3>${body}<p>${buttons}</p>`;
  $("wNext")?.addEventListener("click", () => finishStep());
  $("wRetry")?.addEventListener("click", () => { c.events = []; c.lastAt = 0; c.active = false; renderCapture(); });
  $("wSkip")?.addEventListener("click", () => finishStep(true));
  $("wHit")?.addEventListener("click", () => { if (c.pin != null && !c.hits.includes(c.pin)) c.hits.push(c.pin); renderCapture(); });
  wiz.querySelectorAll("[data-ans]").forEach((b) => (b.onclick = () => finishStep(false, b.dataset.ans)));
}
function analyse(r) {
  const noisy = new Set(r.steps.filter((s) => s.id === "baseline").flatMap((s) => s.events.map((e) => e.t + e.pin)));
  const idleAdc = r.snapshot?.adc || {}, idleGpio = r.snapshot?.v || {};
  const out = { noisyPins: [...noisy], buttons: [], notes: [] };
  for (const name of r.layout) {
    const ev = r.steps.filter((s) => s.button === name).flatMap((s) => s.events).filter((e) => !noisy.has(e.t + e.pin));
    const gpio = new Set(), adc = {};
    for (const e of ev) {
      if (e.t === "edge" && idleGpio[e.pin] !== undefined && e.v !== idleGpio[e.pin]) gpio.add(e.pin);
      if (e.t === "adc" && idleAdc[e.pin] !== undefined && Math.abs(e.mv - idleAdc[e.pin]) > 800) adc[e.pin] = { pin: e.pin, idleMv: idleAdc[e.pin], pressedMv: e.mv };
    }
    const b = { name, gpio: [...gpio].map((p) => ({ pin: p, activeLow: idleGpio[p] === 1 })), adc: Object.values(adc) };
    if (!b.gpio.length && !b.adc.length) out.notes.push(`${name}: no press seen`);
    out.buttons.push(b);
  }
  out.hw = r.steps.find((s) => s.id === "hw")?.result || null;
  const tp = r.steps.find((s) => s.id === "tp")?.events || [];
  const pts = tp.filter((e) => e.n > 0);
  out.touch = { reports: tp.length, homeKey: tp.some((e) => e.key), first: pts[0] ? { x: pts[0].x, y: pts[0].y } : null,
    xMin: Math.min(...pts.map((e) => e.x)), xMax: Math.max(...pts.map((e) => e.x)), yMin: Math.min(...pts.map((e) => e.y)), yMax: Math.max(...pts.map((e) => e.y)),
    statusBytes: [...new Set(tp.map((e) => e.st))] };
  if (!pts.length) Object.assign(out.touch, { xMin: null, xMax: null, yMin: null, yMax: null });
  for (const id of ["lightCool", "lightWarm", "lightPwm", "lightSweep", "display", "display2"]) out[id] = r.steps.find((s) => s.id === id)?.answer ?? null;
  out.displayDraw = r.steps.find((s) => s.id === "display")?.result || null;
  return out;
}
function finishWizard() {
  const r = W.report; r.analysis = analyse(r); r.rawLog = rawLog.slice(-5000);
  const a = r.analysis;
  const rows = a.buttons.map((b) => `<tr><td>${esc(b.name)}</td><td>${[...b.gpio.map((g) => `GPIO ${g.pin}`), ...b.adc.map((x) => `GPIO ${x.pin} (${x.idleMv} → ${x.pressedMv} mV)`)].join(", ") || "-"}</td></tr>`).join("");
  const t = a.touch || {};
  const mac = (r.info?.mac || "x4pro").replace(/:/g, ""), name = `x4pro-probe-report-${mac}.json`;
  const url = URL.createObjectURL(new Blob([JSON.stringify(r, null, 1)], { type: "application/json" }));
  wiz.innerHTML = `<h3 style="margin:0 0 8px;font-size:20px">Done ✓</h3>
    ${r.quick ? "" : `<table><tr><th>Button</th><th>Pin</th></tr>${rows}</table>`}
    <h3 style="margin:12px 0 4px;font-size:16px">Hardware</h3>${hwSummary(a.hw)}
    ${r.quick ? "" : `<p><b>Touch:</b> ${t.xMin == null ? "no touches seen" : `x ${t.xMin}–${t.xMax}, y ${t.yMin}–${t.yMax}`} · Home key ${t.homeKey ? "seen ✓" : "not seen"}</p>`}
    <p><b>Front light:</b> ${esc(a.lightCool ?? "-")} / ${esc(a.lightWarm ?? "-")}${a.lightPwm ? ` / dimmed: ${esc(a.lightPwm)}` : ""}${a.lightSweep ? ` / sweep: GPIO ${esc(a.lightSweep)}` : ""}<br><b>Display:</b> big square ${esc(a.display ?? "-")}${a.display2 ? `, small square ${esc(a.display2)}` : ""}</p>
    ${a.notes.length ? `<p class="muted">${a.notes.map(esc).join("<br>")}</p>` : ""}
    <p><a id="wDl" class="primary" href="${url}" download="${name}"><button class="primary">Download ${name}</button></a> <button id="wAgain">Start over</button></p>
    <p class="muted">Upload this file in your chat with Claude. If the screen looks wrong, a photo of it helps too.</p>`;
  $("wDl").click();
  $("wAgain").onclick = renderIntro;
}
function renderIntro() {
  W.cap = null;
  if (!W.names.length) W.names = [...X4_BUTTONS];
  wiz.innerHTML = `<p>Flash the <b>probe</b> firmware first, then press <b>Reset</b> on the top edge once so it starts.</p>
    <p>The wizard asks you to press each side button, then checks the touchscreen, Home key, battery gauge, clock, SD card, front light and display. Put a microSD card in if you have one. About 3 minutes.</p>
    <details><summary class="muted">Buttons to test</summary>
    <textarea id="wizNames" rows="4" style="width:100%;font:inherit;padding:8px;border:1px solid var(--line);border-radius:8px">${esc(W.names.join("\n"))}</textarea>
    <p class="muted">One per line, in the order you'll press them. Home isn't listed: it's a touch key, tested with the touchscreen. Leave out Reset, which reboots the chip.</p></details>
    <p><button class="primary" id="wizGo">Start full check</button> <button id="wizQuick">Display &amp; light only</button></p>
    <p class="muted"><b>Display &amp; light only</b> skips the buttons and touchscreen (about 2 minutes).</p>`;
  const go = async (quick) => {
    W.names = $("wizNames").value.split("\n").map((x) => x.trim()).filter(Boolean); W.quick = quick;
    if (loader) { term.writeLine("Disconnecting the flasher so the monitor can use the port."); await cleanup(); busy(false); }
    if (!(await openMonitor())) return alert("Could not open the serial port.");
    waitForProbe();
  };
  $("wizGo").onclick = () => go(false); $("wizQuick").onclick = () => go(true);
}
async function waitForProbe(tries = 0) {
  lastInfo = null; await send("info"); await send("snap");
  wiz.innerHTML = `<p>Listening for the probe firmware…</p>`;
  const t0 = Date.now();
  while (Date.now() - t0 < 4000 && !lastInfo) await new Promise((r) => setTimeout(r, 200));
  if (lastInfo && lastSnap) return wizStart(W.quick);
  wiz.innerHTML = `<h3 style="margin:0 0 8px;font-size:20px">No answer from the probe</h3>
    <p>The device isn't printing anything, so there's nothing to record yet. Usually the chip is still sitting in its USB bootloader after flashing, or the probe was never flashed (the screen gives no clue either way, because the probe doesn't draw on it).</p>
    <ol><li>Press the <b>Reset</b> button on the device's top edge (or click <b>Restart device</b>), wait 3 seconds, then <b>Try again</b>.</li>
    <li>If that fails, unplug the USB cable, plug it back in, click <b>Close</b> and then <b>Open monitor</b> in the Monitor card, and try again.</li>
    <li>If the Raw tab still stays empty, flash <b>probe: hardware discovery</b> again and check the progress log says “Flashed ✓”.</li></ol>
    <p><button class="primary" id="wRestart">Restart device</button><button id="wTry">Try again</button><button id="wBack">Back</button></p>`;
  $("wRestart").onclick = async () => { await restartDevice(); setTimeout(async () => { if (!monPort?.readable) await openMonitor(); }, 2500); };
  $("wTry").onclick = async () => { if (!monPort?.readable) await openMonitor(); waitForProbe(tries + 1); };
  $("wBack").onclick = renderIntro;
}
renderIntro();
