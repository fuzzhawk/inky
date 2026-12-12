package dev.inky.companion

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile

/** Phone-side converters into the device's native formats (see firmware docs/FORMATS.md). */
object Converters {
  const val W = 480; const val H = 800

  /** Bitmap (any size) -> fitted onto WxH white page -> Floyd-Steinberg 1-bit, bit set = black, MSB first. */
  fun dither(src: Bitmap, w: Int, h: Int, fs: Boolean = true): ByteArray {
    val page = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val c = Canvas(page); c.drawColor(Color.WHITE)
    val s = minOf(w.toFloat() / src.width, h.toFloat() / src.height)
    val dw = (src.width * s).toInt(); val dh = (src.height * s).toInt()
    c.drawBitmap(src, null, Rect((w - dw) / 2, (h - dh) / 2, (w - dw) / 2 + dw, (h - dh) / 2 + dh), android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
    val px = IntArray(w * h); page.getPixels(px, 0, w, 0, 0, w, h); page.recycle()
    val g = FloatArray(w * h) { i -> val p = px[i]; 0.299f * Color.red(p) + 0.587f * Color.green(p) + 0.114f * Color.blue(p) }
    val stride = (w + 7) / 8; val out = ByteArray(stride * h)
    val bayer = intArrayOf(0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5)
    for (y in 0 until h) for (x in 0 until w) {
      val i = y * w + x; val v = g[i]
      val black = if (fs) v < 128 else v < (bayer[(y and 3) * 4 + (x and 3)] + 0.5f) * 16
      if (black) out[y * stride + (x shr 3)] = (out[y * stride + (x shr 3)].toInt() or (0x80 shr (x and 7))).toByte()
      if (fs) {
        val e = v - (if (black) 0f else 255f)
        if (x + 1 < w) g[i + 1] += e * 7 / 16
        if (y + 1 < h) { if (x > 0) g[i + w - 1] += e * 3 / 16; g[i + w] += e * 5 / 16; if (x + 1 < w) g[i + w + 1] += e / 16 }
      }
    }
    return out
  }

  private fun le16(v: Int) = byteArrayOf(v.toByte(), (v shr 8).toByte())
  private fun le32(v: Int) = byteArrayOf(v.toByte(), (v shr 8).toByte(), (v shr 16).toByte(), (v shr 24).toByte())

  /** PDF -> .ink: "INKP" u16 ver u16 w u16 h u16 bpp u32 count, then raw 1-bit pages. Text gets an extra contrast boost. */
  fun pdfToInk(ctx: Context, uri: Uri, out: File, progress: (Int) -> Unit) {
    ctx.contentResolver.openFileDescriptor(uri, "r")!!.use { fd ->
      PdfRenderer(fd).use { pdf ->
        RandomAccessFile(out, "rw").use { f ->
          f.setLength(0)
          f.write("INKP".toByteArray()); f.write(le16(1)); f.write(le16(W)); f.write(le16(H)); f.write(le16(1)); f.write(le32(pdf.pageCount))
          for (i in 0 until pdf.pageCount) {
            pdf.openPage(i).use { p ->
              // render at 2x and let dither() downscale: crisper small text
              val s = minOf(2f * W / p.width, 2f * H / p.height)
              val bm = Bitmap.createBitmap((p.width * s).toInt(), (p.height * s).toInt(), Bitmap.Config.ARGB_8888)
              bm.eraseColor(Color.WHITE)
              p.render(bm, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
              f.write(dither(bm, W, H)); bm.recycle()
            }
            progress(i + 1)
          }
        }
      }
    }
  }

  private fun varint(o: ByteArrayOutputStream, n0: Int) { var n = n0; while (true) { val b = n and 0x7F; n = n ushr 7; o.write(if (n != 0) b or 0x80 else b); if (n == 0) return } }
  private fun delta(prev: ByteArray, cur: ByteArray): ByteArray {
    val o = ByteArrayOutputStream(); var i = 0; val n = cur.size
    while (i < n) {
      val s = i; while (i < n && prev[i] == cur[i]) i++
      if (i >= n) break
      val l = i; while (i < n && (prev[i] != cur[i] || (i + 2 < n && prev[i + 1] != cur[i + 1]))) i++
      varint(o, l - s); varint(o, i - l); for (k in l until i) o.write(prev[k].toInt() xor cur[k].toInt())
    }
    return o.toByteArray()
  }

  /** video -> .ivid at 240x400 (shown 2x), Bayer dither (stable between frames, less shimmer than FS). */
  fun videoToIvid(ctx: Context, uri: Uri, out: File, fps: Int = 8, maxSeconds: Int = 90, progress: (Int) -> Unit) {
    val vw = 240; val vh = 400
    val r = MediaMetadataRetriever(); r.setDataSource(ctx, uri)
    val durMs = (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L).coerceAtMost(maxSeconds * 1000L)
    val n = (durMs * fps / 1000).toInt()
    RandomAccessFile(out, "rw").use { f ->
      f.setLength(0)
      f.write("IVID".toByteArray()); f.write(le16(1)); f.write(le16(vw)); f.write(le16(vh)); f.write(le16(fps)); f.write(le32(n))
      var prev = ByteArray(((vw + 7) / 8) * vh)
      for (i in 0 until n) {
        val bm = r.getFrameAtTime(i * 1_000_000L / fps, MediaMetadataRetriever.OPTION_CLOSEST) ?: run { f.write(le32(0)); f.write(1); progress(i + 1); null } ?: continue
        val cur = dither(bm, vw, vh, fs = false); bm.recycle()
        val d = delta(prev, cur)
        val (type, payload) = if (d.size < cur.size) 1 to d else 0 to cur
        f.write(le32(payload.size)); f.write(type); f.write(payload); prev = cur
        progress(i + 1)
      }
    }
    r.release()
  }
}
