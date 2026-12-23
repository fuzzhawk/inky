package dev.inky.companion

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.WebView
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import kotlin.concurrent.thread

/**
 * WebView shell. The UI lives in assets/index.html; this class gives it what a web page can't do on its own:
 * mDNS discovery, HTTP to the device on the LAN (and to the deck feed), local files, the file picker and the
 * PDF renderer. Every call is asynchronous and answers through a JS callback.
 */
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
    web.setBackgroundColor(0xFF15130F.toInt())
    web.addJavascriptInterface(Bridge(), "Native")
    web.loadUrl("file:///android_asset/index.html")
    setContentView(web)
    intent?.let { handleShare(it) }
  }
  override fun onNewIntent(i: Intent) { super.onNewIntent(i); handleShare(i) }
  private fun handleShare(i: Intent) {
    if (i.action != Intent.ACTION_SEND) return
    @Suppress("DEPRECATION") val u = i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: return
    web.postDelayed({ processPicked(u, "auto") }, 1200)
  }
  override fun onDestroy() { stopDiscovery(); super.onDestroy() }
  @Deprecated("plain back handling keeps this free of AndroidX")
  override fun onBackPressed() { web.evaluateJavascript("onBack()") { r -> if (r != "true") @Suppress("DEPRECATION") super.onBackPressed() } }

  private fun js(fn: String, vararg args: Any?) {
    val a = args.joinToString(",") { v ->
      when (v) { null -> "null"; is String -> JSONObject.quote(v); is JSONObject, is JSONArray -> v.toString(); else -> v.toString() }
    }
    runOnUiThread { web.evaluateJavascript("$fn($a)", null) }
  }
  private fun stopDiscovery() {
    discovery?.let { try { nsd?.stopServiceDiscovery(it) } catch (_: Exception) {} }
    discovery = null; lock?.release(); lock = null
  }
  /**
   * The Wi-Fi network, for talking to inky. On inky's own network (no internet) Android keeps mobile data as the
   * default route, so requests to inky must be sent over Wi-Fi explicitly; everything else (the deck feed) uses
   * the default network, i.e. mobile data while the phone is on inky's network.
   */
  private fun wifiNetwork(): Network? {
    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    @Suppress("DEPRECATION")
    return cm.allNetworks.firstOrNull { cm.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true }
  }
  private fun isLan(host: String): Boolean {
    if (host.endsWith(".local")) return true
    val p = host.split('.').mapNotNull { it.toIntOrNull() }; if (p.size != 4) return false
    return p[0] == 10 || p[0] == 127 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && p[1] in 16..31) || (p[0] == 169 && p[1] == 254)
  }
  private fun open(url: String, method: String, token: String, timeout: Int = 20000): HttpURLConnection {
    val u = URL(url)
    val net = if (isLan(u.host)) wifiNetwork() else null
    val c = (net?.openConnection(u) ?: u.openConnection()) as HttpURLConnection
    c.requestMethod = method; c.connectTimeout = 6000; c.readTimeout = timeout
    if (token.isNotEmpty()) c.setRequestProperty("X-Inky-Token", token)
    return c
  }

  private fun cacheFile(rel: String): File {
    val root = File(filesDir, "feed"); val f = File(root, rel)
    if (!f.canonicalPath.startsWith(root.canonicalPath + File.separator)) throw IllegalArgumentException("bad cache path $rel")
    return f
  }

  /** stream a file to the device; reports progress every 5 % and the device's answer (also when it answers early) */
  private fun send(id: Int, f: File, url: String, method: String, token: String, deleteAfter: Boolean) {
    try {
      val c = open(url, method, token, 120000)
      c.doOutput = true; c.setFixedLengthStreamingMode(f.length())
      val buf = ByteArray(32 * 1024); var sent = 0L; var last = -1
      try {
        f.inputStream().use { i -> c.outputStream.use { o ->
          while (true) { val n = i.read(buf); if (n < 0) break; o.write(buf, 0, n); sent += n
            val pct = (sent * 100 / maxOf(1, f.length())).toInt(); if (pct / 5 != last) { last = pct / 5; js("onProgress", id, pct) } } } }
      } catch (e: Exception) {
        // the device may have answered early (an error) and closed the connection: report its answer if there is one
        val code = try { c.responseCode } catch (_: Exception) { -1 }
        val why = if (code > 0) (c.errorStream ?: c.inputStream)?.bufferedReader()?.readText() ?: "" else ""
        js("onUploaded", id, code, if (code > 0) why else "${e.javaClass.simpleName}: ${e.message} after ${sent} of ${f.length()} bytes")
        if (deleteAfter) f.delete(); return
      }
      val code = c.responseCode
      js("onUploaded", id, code, (if (code < 400) c.inputStream else c.errorStream)?.bufferedReader()?.readText() ?: "")
    } catch (e: Exception) { js("onUploaded", id, -1, "${e.javaClass.simpleName}: ${e.message}") }
    if (deleteAfter) f.delete()
  }

  inner class Bridge {
    /** mDNS: the device advertises _inky._tcp while its Phone link page is open. -> onDevice(name, ip, port) */
    @JavascriptInterface fun discover() {
      runOnUiThread {
        stopDiscovery()
        val wm = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
        lock = wm.createMulticastLock("inky").apply { setReferenceCounted(false); acquire() }
        nsd = getSystemService(NSD_SERVICE) as NsdManager
        val l = object : NsdManager.DiscoveryListener {
          override fun onDiscoveryStarted(t: String) { js("onStatus", "Searching for inky on this network…") }
          override fun onDiscoveryStopped(t: String) {}
          override fun onStartDiscoveryFailed(t: String, e: Int) { js("onStatus", "Search failed ($e). Type the address shown on the device.") }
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
    @JavascriptInterface fun stopDiscover() { runOnUiThread { stopDiscovery() } }

    /** text HTTP. -> onHttp(id, status, body); status -1 on a network error */
    @JavascriptInterface fun http(id: Int, method: String, url: String, token: String, body: String) {
      thread {
        try {
          val c = open(url, method, token)
          if (method == "POST" || method == "PUT") { c.doOutput = true; val b = body.toByteArray(); c.setFixedLengthStreamingMode(b.size); c.outputStream.use { it.write(b) } }
          val code = c.responseCode
          js("onHttp", id, code, (if (code < 400) c.inputStream else c.errorStream)?.bufferedReader()?.readText() ?: "")
        } catch (e: Exception) { js("onHttp", id, -1, e.message ?: "network error") }
      }
    }
    /** binary GET as base64 (screenshots). -> onHttp(id, status, base64) */
    @JavascriptInterface fun httpB64(id: Int, url: String, token: String) {
      thread {
        try {
          val c = open(url, "GET", token); val code = c.responseCode
          val bytes = (if (code < 400) c.inputStream else c.errorStream)?.readBytes() ?: ByteArray(0)
          js("onHttp", id, code, Base64.encodeToString(bytes, Base64.NO_WRAP))
        } catch (e: Exception) { js("onHttp", id, -1, e.message ?: "network error") }
      }
    }
    /** download a URL into the app cache (deck sync). -> onFetched(id, status, localPath) */
    @JavascriptInterface fun fetch(id: Int, url: String) {
      thread {
        try {
          val c = open(url, "GET", "", 60000); c.useCaches = false; val code = c.responseCode
          if (code >= 400) { js("onFetched", id, code, ""); return@thread }
          val f = File.createTempFile("dl", ".bin", cacheDir)
          c.inputStream.use { i -> f.outputStream().use { i.copyTo(it) } }
          js("onFetched", id, code, f.absolutePath)
        } catch (e: Exception) { js("onFetched", id, -1, "${e.javaClass.simpleName}: ${e.message}") }
      }
    }
    /** download into the deck cache (filesDir/feed/rel), keeping what is already there. -> onFetched(id, status, localPath) */
    @JavascriptInterface fun fetchTo(id: Int, url: String, rel: String) {
      thread {
        try {
          val f = cacheFile(rel); f.parentFile?.mkdirs()
          val c = open(url, "GET", "", 60000); c.useCaches = false; val code = c.responseCode
          if (code >= 400) { js("onFetched", id, code, ""); return@thread }
          val part = File(f.path + ".part")
          c.inputStream.use { i -> part.outputStream().use { i.copyTo(it) } }
          if (!part.renameTo(f)) { part.delete(); throw java.io.IOException("cannot save ${f.name}") }
          js("onFetched", id, code, f.absolutePath)
        } catch (e: Exception) { js("onFetched", id, -1, "${e.javaClass.simpleName}: ${e.message}") }
      }
    }
    /** the cached file's path if it exists with this size, else "" */
    @JavascriptInterface fun cached(rel: String, size: Long): String { val f = cacheFile(rel); return if (f.isFile && (size < 0 || f.length() == size)) f.absolutePath else "" }
    /** keep only these "<deck>/<build>" folders in the cache */
    @JavascriptInterface fun pruneCache(keepJson: String) {
      val keep = JSONArray(keepJson).let { a -> (0 until a.length()).map { a.getString(it) }.toSet() }
      File(filesDir, "feed").listFiles()?.forEach { d -> d.listFiles()?.forEach { b -> if ("${d.name}/${b.name}" !in keep) b.deleteRecursively() }; if (d.list()?.isEmpty() == true) d.delete() }
    }
    /** stream a local file to the device at dest (SD path under inky/). -> onProgress(id, pct), onUploaded(id, status, body) */
    @JavascriptInterface fun upload(id: Int, localPath: String, base: String, dest: String, token: String, deleteAfter: Boolean) {
      thread { send(id, File(localPath), "$base/api/file?path=" + URLEncoder.encode(dest, "UTF-8"), "PUT", token, deleteAfter) }
    }
    /** POST a local file to a device URL (updates: /api/update/system, /api/update/firmware). Same callbacks as upload. */
    @JavascriptInterface fun postFile(id: Int, localPath: String, url: String, token: String, deleteAfter: Boolean) {
      thread { send(id, File(localPath), url, "POST", token, deleteAfter) }
    }
    /** open a page in the browser (the web console that inky serves) */
    @JavascriptInterface fun openUrl(url: String) {
      runOnUiThread { try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } catch (e: Exception) { js("onStatus", "No browser: ${e.message}") } }
    }
    @JavascriptInterface fun deleteLocal(path: String) { File(path).let { if (it.isDirectory) it.deleteRecursively() else it.delete() } }
    /** kind: book (any file to books/), pdf (render to a page book), file (any file; JS chooses where) */
    @JavascriptInterface fun pick(kind: String) {
      pickKind = kind
      val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "*/*" }
      if (kind == "pdf") i.type = "application/pdf"
      startActivityForResult(i, 42)
    }
    @JavascriptInterface fun appVersion(): String = packageManager.getPackageInfo(packageName, 0).versionName ?: "?"
  }

  @Deprecated("Activity result API needs AndroidX; the plain callback keeps this dependency-free")
  override fun onActivityResult(req: Int, res: Int, data: Intent?) {
    super.onActivityResult(req, res, data)
    if (req == 42 && res == RESULT_OK) data?.data?.let { processPicked(it, pickKind) }
  }
  private fun displayName(u: Uri): String {
    contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) return it.getString(0) }
    return u.lastPathSegment ?: "file"
  }

  /**
   * A picked or shared file. PDFs become page books unless picked as a plain book; everything else is copied to
   * the cache. -> onPicked(kind, name, files) where files = [{local, rel}] to upload, rel relative to the target folder.
   */
  private fun processPicked(u: Uri, kind0: String) {
    thread {
      try {
        val name = displayName(u)
        val ext = name.substringAfterLast('.', "").lowercase()
        val kind = if (kind0 == "auto") (if (ext == "pdf") "pdf" else "book") else kind0
        val files = JSONArray()
        if (kind == "pdf") {
          val base = name.substringBeforeLast('.').replace(Regex("[\\\\/:*?\"<>|]"), "_")
          val dir = Converters.pdfToPages(this, u, base) { p, n -> js("onStatus", "Rendering PDF page $p of $n…") }
          dir.listFiles()!!.sortedBy { if (it.name == "book.json") "zzzz" else it.name }
            .forEach { files.put(JSONObject().put("local", it.absolutePath).put("rel", "${dir.name}/${it.name}")) }
          js("onPicked", "pdf", dir.name, files)
        } else {
          val out = File(cacheDir, name)
          contentResolver.openInputStream(u)!!.use { i -> out.outputStream().use { i.copyTo(it) } }
          files.put(JSONObject().put("local", out.absolutePath).put("rel", name))
          js("onPicked", kind, name, files)
        }
      } catch (e: Exception) { js("onStatus", "Couldn't read that file: ${e.message}") }
    }
  }
}
