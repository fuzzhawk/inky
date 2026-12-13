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
  const r = await fetch("firmware/" + m.file); if (!r.ok) throw new Error("download failed: " + r.status);
  return { name: m.name, data: new Uint8Array(await r.arrayBuffer()) };
}
$("bFlash").onclick = async () => {
  busy(true);
  try {
    const img = await getImage();
    if (flashBytes && img.data.length > flashBytes) throw new Error("image is larger than the flash");
    if (!confirm(`Write ${img.name} (${fmtMB(img.data.length)}) to the device at 0x0?${$("eraseAll").checked ? "\nThe whole flash will be erased first." : ""}\n\nHave you saved a backup of the stock firmware?`)) { busy(false); return; }
    await loader.writeFlash({ fileArray: [{ data: img.data, address: 0 }], flashMode: "keep", flashFreq: "keep", flashSize: "keep",
      eraseAll: $("eraseAll").checked, compress: true, reportProgress: (_i, w, t) => phase(`Writing ${fmtMB(w)} / ${fmtMB(t)}`, w, t) });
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
    try { await monPort.setSignals({ dataTerminalReady: true, requestToSend: false }); } catch {}
    $("bMon").disabled = true; $("bMonStop").disabled = false; $("bConnect").disabled = true; $("monState").textContent = "listening";
    monStop = false; readLoop(); return true;
  } catch (e) { $("monState").textContent = "could not open: " + e.message; return false; }
}
async function restartDevice() {
  if (!monPort) { if (!(await openMonitor())) return; }
  try {
    await monPort.setSignals({ dataTerminalReady: false, requestToSend: true }); await new Promise((r) => setTimeout(r, 120));
    await monPort.setSignals({ dataTerminalReady: false, requestToSend: false });
    monLine("[restart signal sent: the port drops for a moment while the chip reboots]");
  } catch (e) { monLine("[restart failed: " + e.message + "]"); }
}
$("bRestart").onclick = restartDevice;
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
  } catch (e) { monLine("[monitor] " + e.message); }
  try { await monPort.close(); } catch {}
  $("bMon").disabled = false; $("bMonStop").disabled = true; $("bConnect").disabled = false; $("monState").textContent = "closed";
}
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
// Walks through a quiet baseline, each button (press + hold), touch, and an I2C scan; then analyses the
// captured events and downloads one JSON report to share.
const W = { steps: [], i: 0, cap: null, report: null, names: [] };
const wiz = $("wiz");
const esc = (t) => String(t).replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[c]);
listeners.push((m) => {
  if (!W.cap) return;
  if (m.t === "edge" || m.t === "adc") { W.cap.events.push(m); W.cap.lastAt = Date.now(); renderCapture(); }
  if (m.t === "i2c") { W.report.i2c.push(m); renderCapture(); }
  if (m.t === "log" && /I2C (scan over|pair)/.test(m.msg) && W.cap.kind === "i2c") { W.cap.progress = m.msg; renderCapture(); }
  if (m.t === "log" && /I2C scan done/.test(m.msg) && W.cap.kind === "i2c") finishStep();
  if (m.t === "log" && /touch the key now/.test(m.msg) && W.cap.kind === "touch") { W.cap.text = W.cap.touchNow; renderCapture(); }
  if (m.t === "touch" && W.cap.kind === "touch") { W.cap.events.push(m); renderCapture(); }
  if (m.t === "log" && /touch scan done/.test(m.msg) && W.cap.kind === "touch") finishStep();
});
function wizStart() {
  if (!W.names.length) return renderIntro();
  W.steps = [{ id: "baseline", title: "Hands off", text: "Don't touch the device for 5 seconds. This finds pins that change on their own so they can be ignored.", auto: 5000 }];
  for (const n of W.names) {
    const pw = /power/i.test(n);
    W.steps.push({ id: "press", button: n, title: `Press ${n}`, text: `Press and release <b>${esc(n)}</b> once, quickly.${pw ? " <b>Brief press only, never hold the power button.</b>" : ""}`, quiet: 1500 });
    if (!pw) W.steps.push({ id: "hold", button: n, title: `Hold ${n}`, text: `Press and <b>hold ${esc(n)}</b> for about 2 seconds, then let go.`, quiet: 1500 });
  }
  for (const n of W.names) if (/home|touch key|capacitive/i.test(n))
    W.steps.push({ id: "touchkey", kind: "touch", button: n, title: `Touch-key scan: ${n}`, text: `Capacitive check. <b>Keep your hands off ${esc(n)}</b> for a moment while the probe measures it untouched…`, touchNow: `<b>Now touch and keep a finger on ${esc(n)}</b> until this step finishes (about 4 s).` });
  W.steps.push({ id: "tap", title: "Tap the screen", text: "Tap the middle of the screen <b>3 times</b>, about a second apart.", quiet: 2500 });
  W.steps.push({ id: "drag", title: "Drag on the screen", text: "Drag one finger slowly from the top of the screen to the bottom.", quiet: 2500 });
  W.steps.push({ id: "i2c", kind: "i2c", title: "I²C scan", text: "Scanning pin pairs that idle high (I²C has pull-ups) for chips: touch controller, battery gauge… Should take well under a minute. Don't touch anything." });
  W.report = { tool: "inky bring-up wizard", build: "__V__", date: new Date().toISOString(), info: lastInfo, snapshot: lastSnap, layout: W.names, steps: [], i2c: [] };
  W.i = 0; runStep();
}
function runStep() {
  const st = W.steps[W.i]; if (!st) return finishWizard();
  W.cap = { ...st, events: [], start: Date.now(), lastAt: 0 };
  if (st.kind === "i2c") send("i2c");
  if (st.kind === "touch") send("touch 4000");
  const token = W.cap; if (st.auto) setTimeout(() => W.cap === token && finishStep(), st.auto);
  renderCapture();
}
// auto-advance once events arrived and the line has been quiet for a while
setInterval(() => { const c = W.cap; if (c && c.quiet && c.events.length && Date.now() - c.lastAt > c.quiet) finishStep(); }, 200);
function finishStep(skipped = false) {
  const c = W.cap; if (!c) return; W.cap = null;
  W.report.steps.push({ id: c.id, button: c.button || null, skipped, ms: Date.now() - c.start, events: c.events });
  W.i++; runStep();
}
function renderCapture() {
  const c = W.cap; if (!c) return;
  const ev = c.events.slice(-8).map((e) => e.t === "touch" ? `touch pad GPIO ${e.pin}: base ${e.base}, range ${e.min}–${e.max}` : e.t === "edge" ? `GPIO ${e.pin} → ${e.v ? "high" : "low"}` : `ADC GPIO ${e.pin}: ${e.mv} mV`).join("<br>");
  wiz.innerHTML = `<div class="muted">Step ${W.i + 1} of ${W.steps.length}</div><h3 style="margin:4px 0 6px;font-size:20px">${esc(c.title)}</h3><p>${c.text}</p>
    <div style="min-height:60px;background:#faf9f6;border:1px solid var(--line);border-radius:8px;padding:8px;font:13px ui-monospace,Menlo,monospace">${ev || (c.kind === "touch" ? "scanning touch pads…" : c.kind === "i2c" ? `${esc(c.progress || "starting…")}<br>found so far: ${W.report.i2c.length} pin pair(s)` : "waiting for a change…")}</div>
    <p>${c.quiet ? '<button class="primary" id="wNext">Done</button><button id="wRetry">Redo</button><button id="wSkip">Nothing changed, skip</button>' : c.kind ? '<button id="wSkip">Skip</button>' : ""}</p>`;
  $("wNext")?.addEventListener("click", () => finishStep());
  $("wRetry")?.addEventListener("click", () => { c.events = []; c.lastAt = 0; renderCapture(); });
  $("wSkip")?.addEventListener("click", () => finishStep(true));
}
function analyse(r) {
  const noisy = new Set(r.steps.filter((s) => s.id === "baseline").flatMap((s) => s.events.map((e) => e.t + e.pin)));
  const idleAdc = r.snapshot?.adc || {}, idleGpio = r.snapshot?.v || {};
  const out = { noisyPins: [...noisy], buttons: [], touchIrq: [], notes: [] };
  for (const name of r.layout) {
    const ev = r.steps.filter((s) => s.button === name).flatMap((s) => s.events).filter((e) => !noisy.has(e.t + e.pin));
    const gpio = {}; const adc = {};
    for (const e of ev) {
      if (e.t === "edge") (gpio[e.pin] ??= new Set()).add(e.v);
      if (e.t === "adc") { const a = (adc[e.pin] ??= { idle: idleAdc[e.pin] ?? null, values: [] }); a.values.push(e.mv); }
    }
    const b = { name, gpio: [], adc: [] };
    for (const [p, vs] of Object.entries(gpio)) b.gpio.push({ pin: +p, idle: idleGpio[p], activeLow: idleGpio[p] === 1 });
    for (const [p, a] of Object.entries(adc)) {
      const far = a.values.reduce((best, v) => (a.idle == null || Math.abs(v - a.idle) > Math.abs(best - a.idle) ? v : best), a.values[0]);
      b.adc.push({ pin: +p, idleMv: a.idle, pressedMv: far });
    }
    if (!b.gpio.length && !b.adc.length) out.notes.push(`${name}: no pin change seen (could be wired to a chip, or the power button is handled by hardware)`);
    out.buttons.push(b);
  }
  out.touchKeys = r.steps.filter((s) => s.id === "touchkey").map((s) => ({ name: s.button,
    pads: s.events.filter((e) => e.base > 0 && e.max > e.base * 1.25).map((e) => ({ pin: e.pin, base: e.base, max: e.max, rise: +(e.max / e.base).toFixed(2) })).sort((a, b) => b.rise - a.rise) }));
  const touchEv = r.steps.filter((s) => s.id === "tap" || s.id === "drag").flatMap((s) => s.events).filter((e) => e.t === "edge" && !noisy.has("edge" + e.pin));
  const counts = {}; for (const e of touchEv) counts[e.pin] = (counts[e.pin] || 0) + 1;
  out.touchIrq = Object.entries(counts).sort((a, b) => b[1] - a[1]).map(([pin, n]) => ({ pin: +pin, edges: n }));
  return out;
}
function finishWizard() {
  const r = W.report; r.analysis = analyse(r); r.rawLog = rawLog.slice(-5000);
  const a = r.analysis;
  const rows = a.buttons.map((b) => `<tr><td>${esc(b.name)}</td><td>${b.gpio.map((g) => `GPIO ${g.pin} (${g.activeLow ? "active low" : "active high"})`).join(", ") || "-"}</td><td>${b.adc.map((x) => `GPIO ${x.pin}: ${x.idleMv ?? "?"} → ${x.pressedMv} mV`).join(", ") || "-"}</td></tr>`).join("");
  const i2c = r.i2c.map((m) => `SDA ${m.sda} / SCL ${m.scl}: ${m.addr.map((x) => "0x" + x.toString(16)).join(" ")}`).join("<br>") || "nothing found";
  const mac = (r.info?.mac || "x4pro").replace(/:/g, ""), name = `x4pro-probe-report-${mac}.json`;
  const url = URL.createObjectURL(new Blob([JSON.stringify(r, null, 1)], { type: "application/json" }));
  wiz.innerHTML = `<h3 style="margin:0 0 8px;font-size:20px">Done ✓</h3>
    <table><tr><th>Button</th><th>Digital pin</th><th>Analog (ladder)</th></tr>${rows}</table>
    <p><b>Touch interrupt candidates:</b> ${a.touchIrq.map((t) => `GPIO ${t.pin} (${t.edges} edges)`).join(", ") || "none seen"}</p>
    <p><b>Capacitive keys:</b> ${(a.touchKeys || []).map((k) => `${esc(k.name)}: ${k.pads.map((p) => `GPIO ${p.pin} (×${p.rise})`).join(", ") || "no pad reacted"}`).join("<br>") || "not scanned"}</p>
    <p><b>I²C:</b><br>${i2c}</p>
    ${a.noisyPins.length ? `<p class="muted">Ignored as noisy (changed on their own): ${a.noisyPins.map((x) => x.replace("edge", "GPIO ").replace("adc", "ADC GPIO ")).join(", ")}</p>` : ""}
    ${a.notes.length ? `<p class="muted">${a.notes.map(esc).join("<br>")}</p>` : ""}
    <p><a id="wDl" class="primary" href="${url}" download="${name}"><button class="primary">Download ${name}</button></a> <button id="wAgain">Start over</button></p>
    <p class="muted">Upload this file in your chat with Claude. It contains the button map, touch and I²C findings, and the raw log.</p>`;
  $("wDl").click();
  $("wAgain").onclick = renderIntro;
}
function renderIntro() {
  W.cap = null;
  wiz.innerHTML = `<p>Flash the <b>probe</b> firmware first. Then list your device's buttons in an order you can follow, one per line, describing where each is.</p>
    <textarea id="wizNames" rows="6" style="width:100%;font:inherit;padding:8px;border:1px solid var(--line);border-radius:8px" placeholder="for example:&#10;Power (top edge)&#10;Left side, upper&#10;Left side, lower">${esc(W.names.join("\n"))}</textarea>
    <p><button id="wizPreset">Use X4 Pro layout</button> <button class="primary" id="wizGo">Start wizard</button></p>
    <p class="muted">Leave out the <b>Reset</b> button on the top edge: it reboots the chip. It is handy, though: press it once after flashing the probe so the probe starts.</p>`;
  $("wizPreset").onclick = () => { $("wizNames").value = "Previous page (left side)\nPower on/off (right side, upper)\nNext page (right side, lower)\nHome (front, below screen)"; };
  $("wizGo").onclick = async () => {
    W.names = $("wizNames").value.split("\n").map((x) => x.trim()).filter(Boolean);
    if (!W.names.length) return alert("List your buttons first, one per line.");
    if (loader) { term.writeLine("Disconnecting the flasher so the monitor can use the port."); await cleanup(); busy(false); }
    if (!(await openMonitor())) return alert("Could not open the serial port.");
    waitForProbe();
  };
}
async function waitForProbe(tries = 0) {
  lastInfo = null; await send("info"); await send("snap");
  wiz.innerHTML = `<p>Listening for the probe firmware…</p>`;
  const t0 = Date.now();
  while (Date.now() - t0 < 4000 && !lastInfo) await new Promise((r) => setTimeout(r, 200));
  if (lastInfo && lastSnap) return wizStart();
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
