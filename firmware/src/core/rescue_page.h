#pragma once
// /rescue: a small page built into the firmware, for when the web console (web/ in the system package) is broken.
// Pair with the code on the screen, then install a firmware image or a system package, go back, or restart.
static const char kRescuePage[] = R"HTML(<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>inky rescue</title><style>
body{font:16px/1.45 system-ui,sans-serif;max-width:640px;margin:0 auto;padding:16px;background:#f4f1ea;color:#111}
h1{font-size:22px;margin:.2em 0}fieldset{border:2px solid #111;border-radius:10px;margin:14px 0;padding:10px 14px}
button,input[type=file]{font:inherit;margin:4px 0}button{padding:8px 14px;border:2px solid #111;border-radius:8px;background:#fff;cursor:pointer}
pre{white-space:pre-wrap;background:#fff;border:1px solid #999;padding:8px;max-height:320px;overflow:auto;font-size:13px}
progress{width:100%}small{color:#555}</style></head><body>
<h1>inky &middot; rescue</h1><small>Built into the firmware. The full web console is at <a href="/">/</a>.</small>
<fieldset id="pair"><legend>Pair</legend>Code shown on inky: <input id="code" size="5" inputmode="numeric"> <button onclick="pair()">Pair</button></fieldset>
<fieldset><legend>Install an update</legend>
<p>Firmware <small>(inky-app-*.bin, or a whole inky-*.bin flash image)</small><br><input type="file" id="fw" accept=".bin"> <button onclick="up('fw','/api/update/firmware')">Install firmware</button></p>
<p>System <small>(inky-system-*.zip: scripts, fonts, web console)</small><br><input type="file" id="sy" accept=".zip"> <button onclick="up('sy','/api/update/system')">Install system</button></p>
<progress id="pg" max="1" value="0"></progress></fieldset>
<fieldset><legend>Recover</legend>
<button onclick="post('/api/update/rollback?what=system')">Previous system</button>
<button onclick="post('/api/update/rollback?what=factory')">Factory system</button>
<button onclick="post('/api/update/rollback?what=firmware')">Previous firmware</button>
<button onclick="post('/api/update/restart')">Restart inky</button>
<button onclick="get('/api/update')">Status</button> <button onclick="get('/api/log?max=120')">Log</button></fieldset>
<pre id="out">Not paired yet.</pre>
<script>
var T=localStorage.getItem('inky_token')||'';function $(i){return document.getElementById(i)}
function say(t){$('out').textContent=t}
function pair(){fetch('/api/pair',{method:'POST',body:$('code').value}).then(r=>r.json()).then(j=>{if(j.token){T=j.token;localStorage.setItem('inky_token',T);say('Paired.');get('/api/update')}else say(j.error||'wrong code')}).catch(e=>say(''+e))}
function hdr(){return{'x-inky-token':T}}
function get(p){fetch(p,{headers:hdr()}).then(r=>r.text()).then(t=>{try{t=JSON.stringify(JSON.parse(t),null,1)}catch(e){}say(t)}).catch(e=>say(''+e))}
function post(p){fetch(p,{method:'POST',headers:hdr()}).then(r=>r.text()).then(say).catch(e=>say(''+e))}
function up(id,p){var f=$(id).files[0];if(!f){say('Choose a file first.');return}
 var x=new XMLHttpRequest();x.open('POST',p);x.setRequestHeader('x-inky-token',T);
 x.upload.onprogress=function(e){if(e.lengthComputable)$('pg').value=e.loaded/e.total};
 x.onload=function(){say(x.status+' '+x.responseText)};x.onerror=function(){say('upload failed (inky restarting?)')};
 say('sending '+f.name+' ('+Math.round(f.size/1024)+' KB)...');x.send(f)}
if(T)get('/api/update')
</script></body></html>)HTML";
