// inky web console. Served by inky itself (web/ in the system package); talks to the same HTTP API as the phone
// app (docs/PLATFORM.md) plus the Lua routes under /x/. Everything here can be replaced by a system update.
"use strict";
const $ = (id) => document.getElementById(id);
const DEFAULT_MANIFEST = "https://fuzzhawk.github.io/inky/update/manifest.json";
let token = localStorage.getItem("inky_token") || "";
const enc = encodeURIComponent;
const esc = (s) => String(s == null ? "" : s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const kb = (n) => n < 1024 ? n + " B" : n < 1048576 ? Math.round(n / 1024) + " KB" : (n / 1048576).toFixed(1) + " MB";

async function api(path, opt = {}) {
  opt.headers = Object.assign({ "x-inky-token": token }, opt.headers || {});
  const r = await fetch(path, opt);
  if (r.status === 401 && !path.startsWith("/api/pair")) { showPair(true); throw new Error("pair with inky first"); }
  return r;
}
async function J(path, opt) {
  const r = await api(path, opt), t = await r.text(); let v = t;
  try { v = JSON.parse(t); } catch (e) { /* text */ }
  if (!r.ok) throw new Error((v && v.error) || t || r.status);
  return v;
}
const post = (path, body) => J(path, { method: "POST", body: body == null ? "" : body });
function upload(url, blob, onProgress) {   // XHR, for upload progress; resolves {status, body}
  return new Promise((res) => {
    const x = new XMLHttpRequest(); x.open(url.includes("/api/file?") ? "PUT" : "POST", url); x.setRequestHeader("x-inky-token", token);
    x.upload.onprogress = (e) => { if (e.lengthComputable && onProgress) onProgress(e.loaded / e.total); };
    x.onload = () => { let b = x.responseText; try { b = JSON.parse(b); } catch (e) { /* text */ } res({ status: x.status, body: b }); };
    x.onerror = () => res({ status: -1, body: { error: "connection lost (inky may be restarting)" } });
    x.send(blob);
  });
}
function say(el, text, cls) { el = typeof el === "string" ? $(el) : el; el.textContent = text; el.className = cls || ""; }

// ---- pairing
function showPair(on) { $("pair").classList.toggle("hidden", !on); if (on) $("paircode").focus(); }
$("pairbtn").onclick = async () => {
  try {
    const r = await fetch("/api/pair", { method: "POST", body: $("paircode").value.trim() }), j = await r.json();
    if (j.token) { token = j.token; localStorage.setItem("inky_token", token); showPair(false); route(); }
    else say("pairmsg", j.error || "wrong code", "err");
  } catch (e) { say("pairmsg", "" + e, "err"); }
};
$("paircode").onkeydown = (e) => { if (e.key === "Enter") $("pairbtn").click(); };

// ---- generic buttons: data-post="/api/..." [data-confirm="..."]
document.addEventListener("click", async (e) => {
  const b = e.target.closest("button[data-post]"); if (!b) return;
  if (b.dataset.confirm && !confirm(b.dataset.confirm)) return;
  try { const r = await post(b.dataset.post); flash(typeof r === "string" ? r : r.message || (r.moved != null ? `moved ${r.moved} file(s) to ${r.to}` : "done")); }
  catch (err) { flash("" + err.message, true); }
  setTimeout(route, 1200);
});
function flash(t, bad) { const f = $("foot"); f.textContent = t; f.className = bad ? "err" : "ok"; setTimeout(() => { f.className = "muted"; }, 6000); }

// ---- pages
const pages = {};
let timer = null;
function route() {
  clearInterval(timer); timer = null;
  const name = (location.hash || "#home").slice(1);
  document.querySelectorAll(".page").forEach((p) => p.classList.toggle("on", p.id === name));
  document.querySelectorAll("nav a").forEach((a) => a.classList.toggle("on", a.getAttribute("href") === "#" + name));
  if (!token) { showPair(true); return; }
  (pages[name] || pages.home)().catch((e) => flash("" + e.message, true));
}
window.onhashchange = route;

function box(title, value, note) { return `<div class="card"><span class="muted">${esc(title)}</span><b>${esc(value)}</b>${note ? `<span class="muted">${esc(note)}</span>` : ""}</div>`; }
pages.home = async () => {
  const i = await J("/api/info");
  $("dev").textContent = `inky ${i.version} · ${i.system} · ${location.host}`;
  $("homegrid").innerHTML = box("Firmware", `${i.version} (${i.build})`, `${i.variant} · API ${i.api}`) + box("System", i.system, i.system_source === "package" ? "installed package" : "built into the firmware") +
    box("Battery", i.battery + "%" + (i.charging ? " charging" : ""), `up ${Math.round(i.uptime_s / 60)} min`) +
    box("Scripts", `${i.lua_kb} / ${i.lua_limit_kb} KB`, `peak ${i.lua_peak_kb} KB · ${i.script_errors} script errors`) +
    box("Memory", `${i.heap_kb} KB heap`, `${i.psram_kb} KB PSRAM free`) + box("Log", `${i.errors} errors`, `${i.warnings} warnings`) +
    (i.safe_mode ? box("Safe mode", "scripts stopped", "see the Log page; Update → Go back can help") : "");
  try { const s = await J("/x/shell"); $("shell").textContent = "Screens: " + s.stack.join(" › ") + ` · idle ${Math.round(s.idle_ms / 1000)} s`; }
  catch (e) { $("shell").textContent = "The shell isn't answering (" + e.message + ")."; }
  try {
    const d = await J("/x/decks");
    $("decks").innerHTML = d.length ? d.map((x) => `<a class="link" data-deck="${esc(x.id)}">${esc(x.title)}</a> <span class="tag">${x.cards} cards</span>`).join(" &nbsp; ") : "No decks.";
  } catch (e) { $("decks").textContent = "-"; }
};
$("decks").onclick = async (e) => { const a = e.target.closest("[data-deck]"); if (a) { await post("/x/open?deck=" + enc(a.dataset.deck)); flash("opened on inky"); } };
$("toastbtn").onclick = async () => { await post("/x/toast", $("toast").value); flash("shown on inky"); };

// ---- updates
let status = null;
function sysName(s) { return `${s.version} r${s.seq}`; }
pages.update = async () => {
  status = await J("/api/update"); const s = status, f = s.firmware;
  $("upgrid").innerHTML =
    box("Firmware", `${f.version} r${f.seq} (${f.build})`, `${f.variant} · slot ${f.running}${f.trial_boots >= 0 ? " · ON TRIAL" : ""}${f.note ? " · " + f.note : ""}`) +
    box("System", sysName(s.system), (s.system.source === "package" ? "package " + s.system.id : "built into the firmware") + (s.trial ? " · ON TRIAL (try " + s.tries + " of 3)" : "")) +
    box("Firmware's own system", sysName(s.factory), `API ${s.api}`) +
    box("Overrides", s.overrides + " file(s)", s.overrides ? "files in sys/ or web/ on the card win over the system" : "none") +
    (s.packages.length ? box("Installed packages", s.packages.map((p) => p.id + (p.usable ? "" : " (unused)")).join(", "), s.previous ? "previous: " + s.previous : "") : "") +
    (s.note ? box("Note", s.note) : "");
  if (!$("manurl").value) {
    try { const st = await J("/api/settings"); $("manurl").value = st.update_url || DEFAULT_MANIFEST; } catch (e) { $("manurl").value = DEFAULT_MANIFEST; }
  }
};
async function sendUpdate(blob, name, sha) {
  const isZip = /\.zip$/i.test(name);
  const url = (isZip ? "/api/update/system?" : "/api/update/firmware?") + (sha ? "sha256=" + sha + "&" : "") + ($("keepov").checked ? "keep_overrides=1" : "");
  const prog = $("upprog"); prog.classList.remove("hidden"); prog.value = 0;
  say("upmsg", `sending ${name} (${kb(blob.size)})…`);
  const r = await upload(url, blob, (p) => { prog.value = p; if (p >= 1) say("upmsg", isZip ? "unpacking and checking…" : "checking and writing the firmware…"); });
  prog.classList.add("hidden");
  if (r.status !== 200) { say("upmsg", "refused: " + ((r.body && r.body.error) || r.body), "err"); return false; }
  if (isZip) { say("upmsg", "installed system " + r.body.version + "; inky is starting it (on trial).", "ok"); setTimeout(pages.update, 4000); }
  else { say("upmsg", "firmware accepted; inky is restarting into it (on trial)…", "ok"); waitForRestart(); }
  return true;
}
async function waitForRestart() {
  await new Promise((r) => setTimeout(r, 6000));
  for (let i = 0; i < 40; i++) {
    try { const i2 = await J("/api/info"); say("upmsg", `inky is back: firmware ${i2.version} (${i2.build}), system ${i2.system}.`, "ok"); pages.update(); return; }
    catch (e) { await new Promise((r) => setTimeout(r, 3000)); }
  }
  say("upmsg", "inky hasn't come back yet. Rejoin its Wi-Fi if it changed, then reload this page.", "err");
}
$("upbtn").onclick = () => { const f = $("upfile").files[0]; if (!f) { say("upmsg", "Choose a file first.", "err"); return; } sendUpdate(f, f.name, ""); };

// same rule as sys/update.lua: firmware when the native code changed, else the system package
function plan(s, m) {
  const f = s.firmware, fw = m.firmware && m.firmware[f.variant];
  if (fw && m.native && m.native !== f.native && m.seq > f.seq) return ["firmware", fw];
  if ((m.api || 0) > s.api) return [null, null, "the new system needs newer firmware, but none is published for " + f.variant];
  if (m.system && m.seq > s.system.seq) return ["system", m.system];
  return [null, null, "inky is up to date (" + sysName(s.system) + ")"];
}
$("checkbtn").onclick = async () => {
  const url = $("manurl").value.trim(); say("checkmsg", "reading " + url + " …");
  let m; try { m = await (await fetch(url + "?t=" + Date.now(), { cache: "no-store" })).json(); }
  catch (e) { say("checkmsg", "This computer can't reach the internet from here (" + e.message + "). Download the file elsewhere and use Install from a file.", "err"); return; }
  if (!status) status = await J("/api/update");
  const [kind, file, why] = plan(status, m);
  if (!kind) { say("checkmsg", why, "ok"); return; }
  const el = $("checkmsg"); el.className = "";
  el.innerHTML = `${kind} r${m.seq} is available (${esc(m.date || "")}${m.notes ? ", " + esc(m.notes) : ""}), ${kb(file.size || 0)}. <button id="getbtn">Download and install</button>`;
  $("getbtn").onclick = async () => {
    say("checkmsg", "downloading " + file.file + " …");
    try {
      const b = await (await fetch(new URL(file.file, url).href, { cache: "no-store" })).blob();
      say("checkmsg", "downloaded " + kb(b.size));
      await sendUpdate(b, file.file, file.sha256);
    } catch (e) { say("checkmsg", "download failed: " + e.message, "err"); }
  };
};
$("manurl").onchange = () => post("/api/settings?key=update_url&value=" + enc($("manurl").value.trim())).catch(() => {});

// ---- screen
function shot() { $("shot").src = "/api/screen?token=" + enc(token) + "&t=" + Date.now(); }
pages.screen = async () => { shot(); timer = setInterval(() => { if ($("autoshot").checked) shot(); }, 3000); };
async function input(q) { await api("/api/input?" + q, { method: "POST" }); setTimeout(shot, 1300); }
$("shot").onclick = (e) => {
  const im = $("shot"), x = Math.round(e.offsetX * 480 / im.clientWidth), y = Math.round(e.offsetY * 800 / im.clientHeight);
  input(`type=${e.shiftKey ? "longpress" : "tap"}&x=${x}&y=${y}`);
};
document.querySelectorAll("[data-btn]").forEach((b) => { b.onclick = () => input("type=" + (b.dataset.btn === "power" ? "power" : "button") + "&name=" + b.dataset.btn); });
$("shotbtn").onclick = shot;
$("swl").onclick = () => input("type=swipe&name=left&x=240&y=400");
$("swr").onclick = () => input("type=swipe&name=right&x=240&y=400");

// ---- files
let cwd = "";
const LAYER = ["card", "package", "factory"];
const TEXT = /\.(lua|json|md|txt|html|js|css|csv|deck\.md)$/i;
pages.files = async () => {
  $("fpath").textContent = "/" + cwd;
  const list = await J("/api/files?path=" + enc(cwd));
  $("flist").innerHTML = "<tr><th>name</th><th></th><th>size</th><th></th></tr>" + list.map((e) => {
    const p = (cwd ? cwd + "/" : "") + e.name, lay = LAYER[e.layer != null ? e.layer : e.factory ? 2 : 0];
    const acts = e.dir ? "" : `<a class="link" href="/api/file?path=${enc(p)}&token=${enc(token)}" download="${esc(e.name)}">download</a>` +
      (TEXT.test(e.name) && e.size < 262144 ? ` · <a class="link" data-edit="${esc(p)}">edit</a>` : "") + (lay === "card" ? ` · <a class="link" data-del="${esc(p)}">delete</a>` : "");
    return `<tr><td>${e.dir ? `<a class="link" data-cd="${esc(p)}">${esc(e.name)}/</a>` : esc(e.name)}</td><td><span class="tag">${lay}</span></td><td class="n">${e.dir ? "" : kb(e.size)}</td><td>${acts}${e.dir && lay === "card" ? `<a class="link" data-deltree="${esc(p)}">delete folder</a>` : ""}</td></tr>`;
  }).join("");
};
$("flist").onclick = async (e) => {
  const t = e.target, d = t.dataset;
  if (d.cd != null) { cwd = d.cd; pages.files(); }
  else if (d.del && confirm("Delete " + d.del + "?")) { await J("/api/file?path=" + enc(d.del), { method: "DELETE" }); pages.files(); }
  else if (d.deltree && confirm("Delete the folder " + d.deltree + " and everything in it?")) { await J("/api/file?tree=1&path=" + enc(d.deltree), { method: "DELETE" }); pages.files(); }
  else if (d.edit) {
    const r = await api("/api/file?path=" + enc(d.edit)); $("etext").value = await r.text(); $("ename").textContent = d.edit;
    $("editor").classList.remove("hidden"); say("emsg", ""); $("etext").focus();
  }
};
$("fup").onclick = () => { cwd = cwd.includes("/") ? cwd.slice(0, cwd.lastIndexOf("/")) : ""; pages.files(); };
$("fmkdir").onclick = async () => { const n = prompt("Folder name"); if (n) { await post("/api/mkdir?path=" + enc((cwd ? cwd + "/" : "") + n)); pages.files(); } };
$("fsend").onclick = async () => {
  const fs = [...$("ffile").files]; if (!fs.length) return;
  const prog = $("fprog"); prog.classList.remove("hidden");
  for (const f of fs) {
    const r = await upload("/api/file?path=" + enc((cwd ? cwd + "/" : "") + f.name), f, (p) => { prog.value = p; });
    if (r.status !== 200) { flash(f.name + ": " + ((r.body && r.body.error) || r.status), true); break; }
  }
  prog.classList.add("hidden"); pages.files();
};
$("esave").onclick = async () => {
  const p = $("ename").textContent, r = await upload("/api/file?path=" + enc(p), new Blob([$("etext").value]));
  say("emsg", r.status === 200 ? "saved" + (p.startsWith("sys/") ? " (Home → Reload scripts to use it)" : "") : "failed: " + JSON.stringify(r.body), r.status === 200 ? "ok" : "err");
};
$("eclose").onclick = () => $("editor").classList.add("hidden");

// ---- log
let logSeq = 0;
pages.log = async () => {
  const tick = async () => {
    if ($("logpause").checked) return;
    const t = await (await api(`/api/log?since=${logSeq}&level=${$("loglevel").value}&max=400`)).text();
    if (!t) return;
    const lines = t.split("\n").filter((l) => l);
    for (const l of lines) { const n = parseInt(l, 10); if (n > logSeq) logSeq = n; }
    const pre = $("logtext"), atEnd = pre.scrollTop + pre.clientHeight >= pre.scrollHeight - 30;
    pre.textContent += lines.join("\n") + "\n";
    if (pre.textContent.length > 400000) pre.textContent = pre.textContent.slice(-300000);
    if (atEnd) pre.scrollTop = pre.scrollHeight;
  };
  await tick(); timer = setInterval(() => tick().catch(() => {}), 2000);
};
$("loglevel").onchange = () => { logSeq = 0; $("logtext").textContent = ""; };
$("logclear").onclick = () => { $("logtext").textContent = ""; };
$("logcrash").onclick = async () => { const t = await (await api("/api/crash")).text(); alert(t || "No crash recorded."); };

// ---- lua
const hist = JSON.parse(localStorage.getItem("inky_hist") || "[]");
$("run").onclick = async () => {
  const code = $("code").value; hist.push(code); while (hist.length > 30) hist.shift(); localStorage.setItem("inky_hist", JSON.stringify(hist));
  const r = await api("/api/eval", { method: "POST", body: code }); let t = await r.text();
  try { t = JSON.stringify(JSON.parse(t), null, 1); } catch (e) { /* text */ }
  $("out").textContent = t;
};
$("code").onkeydown = (e) => { if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) { e.preventDefault(); $("run").click(); } };
$("examples").onchange = (e) => { if (e.target.value) $("code").value = e.target.value; e.target.value = ""; };
pages.lua = async () => {};

// ---- settings
pages.settings = async () => {
  const s = await J("/api/settings");
  $("setlist").innerHTML = Object.keys(s).sort().map((k) => `<tr><td>${esc(k)}</td><td><input data-key="${esc(k)}" value="${esc(s[k])}" size="34"></td></tr>`).join("");
  if (s.wifi_ssid) $("ssid").value = s.wifi_ssid;
};
$("setlist").onchange = async (e) => { const k = e.target.dataset.key; if (k) { await post(`/api/settings?key=${enc(k)}&value=${enc(e.target.value)}`); flash(k + " saved"); } };
$("setadd").onclick = async () => { const k = $("newkey").value.trim(); if (!k) return; await post(`/api/settings?key=${enc(k)}&value=${enc($("newval").value)}`); pages.settings(); };
$("wifibtn").onclick = async () => { await post("/api/wifi", $("ssid").value + "\n" + $("wpass").value); flash("Wi-Fi network saved"); };
$("timebtn").onclick = async () => { await post("/api/time", Math.floor(Date.now() / 1000) + " " + -new Date().getTimezoneOffset()); flash("clock set"); };
$("forget").onclick = () => { localStorage.removeItem("inky_token"); token = ""; showPair(true); };

route();
