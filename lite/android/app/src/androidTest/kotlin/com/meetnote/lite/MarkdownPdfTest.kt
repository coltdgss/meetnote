package com.meetnote.lite

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.io.FileOutputStream

/**
 * Renders the per-script samples to PDF with [MarkdownPdf], then draws each
 * page back to a PNG so a person can check the shaping by eye. CI copies
 * the files/golden folder out of the emulator and uploads it.
 */
@RunWith(AndroidJUnit4::class)
class MarkdownPdfTest {
    private val app = InstrumentationRegistry.getInstrumentation().targetContext
    private val samples = InstrumentationRegistry.getInstrumentation().context.assets
        .open("script_samples.md").bufferedReader().use { it.readText() }
    private val out = File(app.filesDir, "golden").apply { mkdirs() }

    @Test
    fun everyScriptSample() {
        val pages = render("samples", samples, preferJapanese = false)
        assertTrue(pages >= 1)
    }

    @Test
    fun japaneseShapesForChinese() {
        val pages = render("samples_ja", samples, preferJapanese = true)
        assertTrue(pages >= 1)
    }

    @Test
    fun longTranscriptSplitsIntoPages() {
        val long = (1..8).joinToString("\n") { samples }
        val pages = render("long", long, preferJapanese = false, keepPngs = 2)
        assertTrue("pages: $pages", pages >= 6)
    }

    @Test
    fun emptyReportStillMakesAPage() {
        assertEquals(1, render("empty", "", preferJapanese = false))
    }

    private fun render(name: String, markdown: String, preferJapanese: Boolean, keepPngs: Int = 99): Int {
        val pdf = File(out, "$name.pdf")
        val pages = MarkdownPdf(preferJapanese).write(markdown, pdf)
        ParcelFileDescriptor.open(pdf, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { r ->
                assertEquals(pages, r.pageCount)
                for (i in 0 until minOf(r.pageCount, keepPngs)) {
                    r.openPage(i).use { page ->
                        val bmp = Bitmap.createBitmap(page.width * 2, page.height * 2, Bitmap.Config.ARGB_8888)
                        bmp.eraseColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        assertTrue("page ${i + 1} of $name is blank", inked(bmp))
                        FileOutputStream(File(out, "${name}_${i + 1}.png")).use {
                            bmp.compress(Bitmap.CompressFormat.PNG, 100, it)
                        }
                        bmp.recycle()
                    }
                }
            }
        }
        return pages
    }

    /** Some dark pixels: at least the page number is drawn. */
    private fun inked(bmp: Bitmap): Boolean {
        for (y in 0 until bmp.height step 3) {
            for (x in 0 until bmp.width step 3) {
                if (Color.red(bmp.getPixel(x, y)) < 160) return true
            }
        }
        return false
    }
}
