package dev.inky.companion

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Bundle
import android.provider.OpenableColumns
import android.webkit.JavascriptInterface
import android.webkit.WebView
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/** WebView shell. UI lives in assets/index.html; this class gives it discovery, HTTP to the LAN device, files and converters. */
class MainActivity : Activity() {
  private lateinit var web: WebView
  private var nsd: NsdManager? = null
  private var discovery: NsdManager.DiscoveryListener? = null
  private var lock: WifiManager.MulticastLock? = null
  private var pickKind = ""

  override fun onCreate(b: Bundle?) {
    super.onCreate(b)
    web = WebView(this)
    web.settings.javaScriptEnabled = true
    web.settings.domStorageEnabled = true
    web.addJavascriptInterface(Bridge(), "Native")
    web.loadUrl("file:///android_asset/index.html")
    setContentView(web)
    intent?.let { handleShare(it) }
  }
  override fun onNewIntent(i: Intent) { super.onNewIntent(i); handleShare(i) }
  private fun handleShare(i: Intent) {
    if (i.action != Intent.ACTION_SEND) return
    @Suppress("DEPRECATION") val u = i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: return
    web.postDelayed({ processPicked(u, "auto") }, 800)
  }
  override fun onDestroy() { stopDiscovery(); super.onDestroy() }

  private fun js(fn: String, vararg args: Any?) {
    val a = args.joinToString(",") { JSONObject.wrap(it)?.let { w -> if (w is String) JSONObject.quote(w) else w.toString() } ?: "null" }
    runOnUiThread { web.evaluateJavascript("$fn($a)", null) }
  }

  private fun stopDiscovery() {
    discovery?.let { try { nsd?.stopServiceDiscovery(it) } catch (_: Exception) {} }
    discovery = null; lock?.release(); lock = null
  }

  inner class Bridge {
    @JavascriptInterface fun discover() {
      runOnUiThread {
        stopDiscovery()
        val wm = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
        lock = wm.createMulticastLock("inky").apply { setReferenceCounted(false); acquire() }
        nsd = getSystemService(NSD_SERVICE) as NsdManager
        val l = object : NsdManager.DiscoveryListener {
          override fun onDiscoveryStarted(t: String) { js("onStatus", "Searching for inky…") }
          override fun onDiscoveryStopped(t: String) {}
          override fun onStartDiscoveryFailed(t: String, e: Int) { js("onStatus", "Discovery failed ($e). Enter the IP manually.") }
          override fun onStopDiscoveryFailed(t: String, e: Int) {}
          override fun onServiceLost(s: NsdServiceInfo) {}
          @Suppress("DEPRECATION")
          override fun onServiceFound(s: NsdServiceInfo) {
            nsd?.resolveService(s, object : NsdManager.ResolveListener {
              override fun onResolveFailed(s: NsdServiceInfo, e: Int) {}
              override fun onServiceResolved(s: NsdServiceInfo) { js("onDevice", s.serviceName, s.host.hostAddress, s.port) }
            })
          }
        }
        discovery = l
        nsd?.discoverServices("_inky._tcp", NsdManager.PROTOCOL_DNS_SD, l)
      }
    }
    /** generic HTTP; result -> onHttp(id, status, body) */
    @JavascriptInterface fun http(id: Int, method: String, url: String, token: String, body: String) {
      thread {
        try {
          val c = URL(url).openConnection() as HttpURLConnection
          c.requestMethod = method; c.connectTimeout = 5000; c.readTimeout = 20000
          if (token.isNotEmpty()) c.setRequestProperty("X-Inky-Token", token)
          if (method == "POST" || method == "PUT") { c.doOutput = true; c.outputStream.use { it.write(body.toByteArray()) } }
          val code = c.responseCode
          val txt = (if (code < 400) c.inputStream else c.errorStream)?.bufferedReader()?.readText() ?: ""
          js("onHttp", id, code, txt)
        } catch (e: Exception) { js("onHttp", id, -1, e.message ?: "network error") }
      }
    }
    /** stream a local file to the device: PUT /api/file?path=dest ; result -> onUploaded(dest, status, body) */
    @JavascriptInterface fun upload(localPath: String, base: String, dest: String, token: String) {
      thread {
        try {
          val f = File(localPath)
          val c = URL("$base/api/file?path=" + java.net.URLEncoder.encode(dest, "UTF-8")).openConnection() as HttpURLConnection
          c.requestMethod = "PUT"; c.doOutput = true; c.setFixedLengthStreamingMode(f.length()); c.setRequestProperty("X-Inky-Token", token)
          c.connectTimeout = 5000; c.readTimeout = 60000
          val buf = ByteArray(32 * 1024); var sent = 0L; var lastPct = -1
          f.inputStream().use { i -> c.outputStream.use { o ->
            while (true) { val n = i.read(buf); if (n < 0) break; o.write(buf, 0, n); sent += n
              val pct = (sent * 100 / maxOf(1, f.length())).toInt(); if (pct != lastPct) { lastPct = pct; js("onProgress", "Uploading ${f.name}: $pct%") } } } }
          val code = c.responseCode
          js("onUploaded", dest, code, (if (code < 400) c.inputStream else c.errorStream)?.bufferedReader()?.readText() ?: "")
          if (f.parentFile == cacheDir) f.delete()
        } catch (e: Exception) { js("onUploaded", dest, -1, e.message ?: "error") }
      }
    }
    /** kind: book | pdf-render | video | auto */
    @JavascriptInterface fun pick(kind: String) {
      pickKind = kind
      val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "*/*" }
      if (kind == "video") i.type = "video/*"
      if (kind == "pdf-render") i.type = "application/pdf"
      startActivityForResult(i, 42)
    }
  }

  @Deprecated("Activity result API needs AndroidX; plain callback keeps this dependency-free")
  override fun onActivityResult(req: Int, res: Int, data: Intent?) {
    super.onActivityResult(req, res, data)
    if (req == 42 && res == RESULT_OK) data?.data?.let { processPicked(it, pickKind) }
  }

  private fun displayName(u: Uri): String {
    contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) return it.getString(0) }
    return u.lastPathSegment ?: "file"
  }

  /** convert if needed, then hand the file to JS which uploads via uploadFile() */
  private fun processPicked(u: Uri, kind: String) {
    thread {
      try {
        val name = displayName(u)
        val ext = name.substringAfterLast('.', "").lowercase()
        val k = if (kind == "auto") when {
          ext == "pdf" -> "pdf-render"; ext in listOf("mp4", "mkv", "webm", "mov", "gif", "3gp") -> "video"; else -> "book" } else kind
        val out: File; val dest: String
        when (k) {
          "pdf-render" -> { out = File(cacheDir, name.substringBeforeLast('.') + ".ink"); Converters.pdfToInk(this, u, out) { p -> js("onProgress", "Rendering PDF page $p") }; dest = "books/${out.name}" }
          "video" -> { out = File(cacheDir, name.substringBeforeLast('.') + ".ivid"); Converters.videoToIvid(this, u, out) { p -> js("onProgress", "Converting frame $p") }; dest = "video/${out.name}" }
          else -> { out = File(cacheDir, name); contentResolver.openInputStream(u)!!.use { i -> out.outputStream().use { i.copyTo(it) } }; dest = "books/$name" }
        }
        js("onFileReady", out.absolutePath, dest, out.length())
      } catch (e: Exception) { js("onProgress", "Failed: ${e.message}") }
    }
  }

  init { instance = this }
  companion object { var instance: MainActivity? = null }
}
