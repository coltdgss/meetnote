package com.meetnote.lite

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.os.Build
import android.os.LocaleList
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.StyleSpan
import java.io.File
import java.io.FileOutputStream
import java.util.Locale

/**
 * Turns the app's Markdown report into a PDF with Android's own text engine.
 *
 * The phone's text engine shapes every script the phone can show (Thai,
 * Arabic and the other right-to-left scripts, Indic scripts, Myanmar, Khmer,
 * Lao, Sinhala, Chinese, Japanese, Korean...) and picks a fallback font per
 * character from the phone's own fonts, so a transcript that mixes
 * languages comes out right and the app carries no font files.
 *
 * Handles the same Markdown as the Dart version: "# " and "## " headings,
 * "- " list items, **bold**, a line wrapped in _underscores_ (grey) and
 * "---". A4 pages, 48 pt margins, page numbers "n/N" at the bottom.
 */
class MarkdownPdf(
    private val preferJapanese: Boolean = false,
) {
    private sealed class Block(val top: Float, val bottom: Float)

    private class TextBlock(
        val layout: StaticLayout,
        val x: Float,
        val bullet: StaticLayout?,
        top: Float,
        bottom: Float,
    ) : Block(top, bottom)

    private class Rule(top: Float, bottom: Float) : Block(top, bottom)

    /** One piece of a block drawn on one page. */
    private class Piece(val block: Block, val first: Int, val last: Int, val y: Float)

    /** Writes the PDF for [markdown] to [out]. Returns the page count. */
    fun write(markdown: String, out: File): Int {
        val blocks = parse(markdown)
        val pages = paginate(blocks)
        val doc = PdfDocument()
        try {
            for ((i, pieces) in pages.withIndex()) {
                val page = doc.startPage(PdfDocument.PageInfo.Builder(PAGE_W, PAGE_H, i + 1).create())
                val c = page.canvas
                for (p in pieces) draw(c, p)
                footer(c, "${i + 1}/${pages.size}")
                doc.finishPage(page)
            }
            out.parentFile?.mkdirs()
            val tmp = File(out.path + ".part")
            FileOutputStream(tmp).use { doc.writeTo(it) }
            if (!tmp.renameTo(out)) {
                tmp.copyTo(out, overwrite = true)
                tmp.delete()
            }
        } finally {
            doc.close()
        }
        return pages.size
    }

    // ---------------- parsing ----------------

    private fun parse(markdown: String): List<Block> {
        val blocks = ArrayList<Block>()
        for (raw in markdown.lines()) {
            val line = raw.trimEnd()
            if (line.isEmpty()) continue
            when {
                line == "---" -> blocks.add(Rule(6f, 6f))
                line.startsWith("# ") -> blocks.add(text(line.substring(2), 20f, bold = true, bottom = 6f))
                line.startsWith("## ") -> blocks.add(
                    text(line.substring(3), 14f, bold = true, color = HEADING, top = 12f, bottom = 4f),
                )
                line.startsWith("- ") -> blocks.add(text(line.substring(2), BODY, bullet = true, bottom = 3f))
                else -> blocks.add(text(line, BODY, bottom = 4f))
            }
        }
        return blocks
    }

    private fun text(
        source: String,
        size: Float,
        bold: Boolean = false,
        color: Int = Color.BLACK,
        bullet: Boolean = false,
        top: Float = 0f,
        bottom: Float = 0f,
    ): TextBlock {
        var t = source
        var muted = false
        if (t.length > 2 && t.startsWith("_") && t.endsWith("_")) {
            muted = true
            t = t.substring(1, t.length - 1).trimEnd()
        }
        // "**[00:01] Lan:** words": the line runs in the direction of its
        // words, so an Arabic line reads right to left with its label on
        // the right, and each part is kept whole (isolated) inside it.
        var rtl: Boolean? = null
        LABEL.matchEntire(t)?.let { m ->
            val (label, gap, words) = m.destructured
            val r = startsRtl(words)
            rtl = r
            // Right-to-left words: the label is embedded left to right and
            // the words follow as the line's own direction (isolates in a
            // right-to-left line moved the closing punctuation on Android).
            t = if (r) "**$LRE$label$PDF**$gap$words" else "**$FSI$label$PDI**$gap$FSI$words$PDI"
        }
        val sb = SpannableStringBuilder()
        for ((i, part) in t.split("**").withIndex()) {
            if (part.isEmpty()) continue
            val start = sb.length
            sb.append(part)
            if (bold || i % 2 == 1) {
                sb.setSpan(StyleSpan(Typeface.BOLD), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
        val paint = paint(if (muted) size - 1.5f else size, if (muted) MUTED else color)
        val indent = if (bullet) 20f else 0f
        val layout = layout(sb, paint, CONTENT_W - indent, rtl)
        val bulletLayout = if (bullet) layout("•", paint(size, color), 10f, false) else null
        return TextBlock(layout, indent, bulletLayout, top, bottom)
    }

    private fun paint(size: Float, color: Int) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        // Chinese characters take Japanese shapes in a Japanese meeting.
        if (preferJapanese) {
            textLocales = LocaleList(Locale.JAPANESE, Locale.getDefault())
        }
    }

    private fun layout(text: CharSequence, paint: TextPaint, width: Float, rtl: Boolean? = null): StaticLayout {
        val b = StaticLayout.Builder.obtain(text, 0, text.length, paint, width.toInt())
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            // Each paragraph takes the direction of its first strong letter,
            // so Arabic, Persian, Urdu, Pashto and Uyghur lines run right to left.
            .setTextDirection(
                when (rtl) {
                    true -> TextDirectionHeuristics.RTL
                    false -> TextDirectionHeuristics.LTR
                    null -> TextDirectionHeuristics.FIRSTSTRONG_LTR
                },
            )
            .setLineSpacing(2f, 1f)
            // Room for tall marks above and below (Myanmar, Thai, Indic, Lao).
            .setIncludePad(true)
            .setBreakStrategy(Layout.BREAK_STRATEGY_HIGH_QUALITY)
        if (Build.VERSION.SDK_INT >= 28) b.setUseLineSpacingFromFallbacks(true)
        return b.build()
    }

    // ---------------- pages ----------------

    private fun paginate(blocks: List<Block>): List<List<Piece>> {
        val pages = ArrayList<MutableList<Piece>>()
        var page = ArrayList<Piece>().also { pages.add(it) }
        var y = MARGIN
        fun newPage() {
            page = ArrayList<Piece>().also { pages.add(it) }
            y = MARGIN
        }
        for (b in blocks) {
            if (y > MARGIN) y += b.top
            when (b) {
                is Rule -> {
                    if (y + 1 > BOTTOM) newPage()
                    page.add(Piece(b, 0, 0, y))
                    y += 1
                }
                is TextBlock -> {
                    val l = b.layout
                    var first = 0
                    while (first < l.lineCount) {
                        // As many lines as fit on this page.
                        var last = first
                        while (last < l.lineCount &&
                            y + (l.getLineBottom(last) - l.getLineTop(first)) <= BOTTOM
                        ) {
                            last++
                        }
                        if (last == first) {
                            if (y > MARGIN) {
                                newPage()
                                continue
                            }
                            last = first + 1 // A line taller than a page still goes somewhere.
                        }
                        page.add(Piece(b, first, last, y))
                        y += (l.getLineBottom(last - 1) - l.getLineTop(first)).toFloat()
                        first = last
                        if (first < l.lineCount) newPage()
                    }
                }
            }
            y += b.bottom
        }
        return pages
    }

    private fun draw(c: Canvas, p: Piece) {
        when (val b = p.block) {
            is Rule -> c.drawLine(MARGIN, p.y, PAGE_W - MARGIN, p.y, Paint().apply {
                color = RULE
                strokeWidth = 0.8f
            })
            is TextBlock -> {
                val l = b.layout
                val rtl = l.getParagraphDirection(0) == Layout.DIR_RIGHT_TO_LEFT
                // Indent on the side the line starts from.
                val x = if (rtl) MARGIN else MARGIN + b.x
                val top = l.getLineTop(p.first).toFloat()
                val bottom = l.getLineBottom(p.last - 1).toFloat()
                c.save()
                c.translate(x, p.y - top)
                c.clipRect(0f, top, l.width.toFloat(), bottom)
                l.draw(c)
                c.restore()
                if (b.bullet != null && p.first == 0) {
                    val bx = if (rtl) PAGE_W - MARGIN - 18f else MARGIN + 10f
                    // Line the bullet up with the first line's baseline.
                    val dy = l.getLineBaseline(0) - b.bullet.getLineBaseline(0)
                    c.save()
                    c.translate(bx, p.y + dy)
                    b.bullet.draw(c)
                    c.restore()
                }
            }
        }
    }

    private fun footer(c: Canvas, text: String) {
        val paint = paint(9f, FOOTER).apply { textAlign = Paint.Align.RIGHT }
        c.drawText(text, PAGE_W - MARGIN, PAGE_H - 24f, paint)
    }

    private fun startsRtl(text: String): Boolean {
        for (c in text) {
            when (Character.getDirectionality(c)) {
                Character.DIRECTIONALITY_RIGHT_TO_LEFT,
                Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC -> return true
                Character.DIRECTIONALITY_LEFT_TO_RIGHT -> return false
            }
        }
        return false
    }

    companion object {
        private val LABEL = Regex("""^\*\*([^*]+)\*\*(\s+)(.+)$""")
        private const val FSI = "\u2068"
        private const val PDI = "\u2069"
        private const val LRE = "\u202A"
        private const val PDF = "\u202C"
        // A4 in points.
        const val PAGE_W = 595
        const val PAGE_H = 842
        const val MARGIN = 48f
        const val CONTENT_W = PAGE_W - 2 * MARGIN
        const val BOTTOM = PAGE_H - MARGIN
        const val BODY = 10.5f
        val HEADING = Color.rgb(0x1f, 0x4e, 0x79)
        val MUTED = Color.rgb(0x61, 0x61, 0x61)
        val RULE = Color.rgb(0xbd, 0xbd, 0xbd)
        val FOOTER = Color.rgb(0x75, 0x75, 0x75)
    }
}
