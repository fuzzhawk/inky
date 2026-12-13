package dev.inky.companion

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import org.json.JSONObject
import java.io.File

/** Phone-side converters into the device's formats (see docs/FORMATS.md). */
object Converters {
  const val W = 480; const val H = 800

  /** Bitmap (any size) fitted onto a white WxH page, then Floyd-Steinberg to 1 bit: bit set = black, MSB first. */
  fun dither(src: Bitmap, w: Int, h: Int, contrast: Float = 1.0f): ByteArray {
    val page = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val c = Canvas(page); c.drawColor(Color.WHITE)
    val s = minOf(w.toFloat() / src.width, h.toFloat() / src.height)
    val dw = (src.width * s).toInt(); val dh = (src.height * s).toInt()
    c.drawBitmap(src, null, Rect((w - dw) / 2, (h - dh) / 2, (w - dw) / 2 + dw, (h - dh) / 2 + dh), Paint(Paint.FILTER_BITMAP_FLAG))
    val px = IntArray(w * h); page.getPixels(px, 0, w, 0, 0, w, h); page.recycle()
    val g = FloatArray(w * h) { i ->
      val p = px[i]; val l = 0.299f * Color.red(p) + 0.587f * Color.green(p) + 0.114f * Color.blue(p)
      ((l - 128f) * contrast + 128f).coerceIn(0f, 255f)
    }
    val stride = (w + 7) / 8; val out = ByteArray(stride * h)
    for (y in 0 until h) for (x in 0 until w) {
      val i = y * w + x; val v = g[i]; val black = v < 128
      if (black) out[y * stride + (x shr 3)] = (out[y * stride + (x shr 3)].toInt() or (0x80 shr (x and 7))).toByte()
      val e = v - (if (black) 0f else 255f)
      if (x + 1 < w) g[i + 1] += e * 7 / 16
      if (y + 1 < h) { if (x > 0) g[i + w - 1] += e * 3 / 16; g[i + w] += e * 5 / 16; if (x + 1 < w) g[i + w + 1] += e / 16 }
    }
    return out
  }

  /** .ib image: "IMG1", u16 width, u16 height, u8 bits per pixel, 3 reserved bytes, then packed rows. */
  fun ib(bits: ByteArray, w: Int, h: Int): ByteArray {
    val hdr = byteArrayOf('I'.code.toByte(), 'M'.code.toByte(), 'G'.code.toByte(), '1'.code.toByte(),
      w.toByte(), (w shr 8).toByte(), h.toByte(), (h shr 8).toByte(), 1, 0, 0, 0)
    return hdr + bits
  }

  /**
   * PDF -> page-image book: a folder NAME.pages holding book.json and p0001.ib .. pNNNN.ib (480x800, 1-bit).
   * Pages render at twice the panel size first, so small text survives the downscale. Returns the folder.
   */
  fun pdfToPages(ctx: Context, uri: Uri, name: String, progress: (Int, Int) -> Unit): File {
    val dir = File(ctx.cacheDir, "$name.pages"); dir.deleteRecursively(); dir.mkdirs()
    ctx.contentResolver.openFileDescriptor(uri, "r")!!.use { fd ->
      PdfRenderer(fd).use { pdf ->
        val n = pdf.pageCount
        for (i in 0 until n) {
          pdf.openPage(i).use { p ->
            val s = minOf(2f * W / p.width, 2f * H / p.height)
            val bm = Bitmap.createBitmap((p.width * s).toInt().coerceAtLeast(1), (p.height * s).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
            bm.eraseColor(Color.WHITE)
            p.render(bm, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            File(dir, "p%04d.ib".format(i + 1)).writeBytes(ib(dither(bm, W, H, 1.15f), W, H)); bm.recycle()
          }
          progress(i + 1, n)
        }
        File(dir, "book.json").writeText(JSONObject().put("title", name).put("pages", n).put("source", "$name.pdf").toString())
      }
    }
    return dir
  }
}
