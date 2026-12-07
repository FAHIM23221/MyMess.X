package com.messerp.app.data

import android.content.ContentValues
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.ByteArrayOutputStream
import java.io.File

/** Builds a simple one-page PDF receipt on the device. Nothing is uploaded anywhere. */
object ReceiptPdf {

    fun methodLabel(m: String) = when (m) {
        "CASH" -> "হাতে নগদ"
        "BKASH" -> "বিকাশ"
        "NAGAD" -> "নগদ (Nagad)"
        "BANK" -> "ব্যাংক"
        else -> "অন্যান্য"
    }

    /** "2026-10-25 21:36" (Dhaka time) -> "২৫ অক্টোবর ২০২৬, রাত ৯:৩৬" */
    fun formatLocal(local: String): String {
        val parts = local.split(" ")
        if (parts.size != 2) return Money.bn(local)
        val hm = parts[1].split(":")
        val h = hm[0].toIntOrNull() ?: return Money.bn(local)
        val period = when (h) {
            in 4..11 -> "সকাল"
            in 12..15 -> "দুপুর"
            in 16..17 -> "বিকাল"
            in 18..19 -> "সন্ধ্যা"
            else -> "রাত"
        }
        val h12 = if (h % 12 == 0) 12 else h % 12
        return Dates.bnDate(parts[0]) + ", " + period + " " + Money.bn(h12.toString() + ":" + hm.getOrElse(1) { "00" })
    }

    fun build(r: Receipt): ByteArray {
        val doc = PdfDocument()
        val page = doc.startPage(PdfDocument.PageInfo.Builder(420, 595, 1).create())
        val c: Canvas = page.canvas
        val green = Color.parseColor("#1F7A4D")

        val band = Paint().apply { color = green }
        c.drawRect(0f, 0f, 420f, 78f, band)
        val head = Paint().apply { isAntiAlias = true; color = Color.WHITE; textSize = 22f; isFakeBoldText = true }
        c.drawText(r.messName, 28f, 38f, head)
        val sub = Paint().apply { isAntiAlias = true; color = Color.WHITE; textSize = 13f }
        val isRefund = r.receiptNo.startsWith("RFND-")
        c.drawText(
            when {
                isRefund && r.book == "UTILITY" -> "বিদ্যুৎ ও রাঁধুনি বিল: অগ্রিম ফেরত রসিদ"
                isRefund -> "অগ্রিম ফেরত রসিদ"
                r.book == "UTILITY" -> "বিদ্যুৎ ও রাঁধুনি বিল: পেমেন্ট রসিদ"
                else -> "পেমেন্ট রসিদ"
            }, 28f, 62f, sub)

        val label = Paint().apply { isAntiAlias = true; color = Color.parseColor("#4B5B52"); textSize = 12f }
        val value = Paint().apply { isAntiAlias = true; color = Color.BLACK; textSize = 14f; isFakeBoldText = true; textAlign = Paint.Align.RIGHT }
        val line = Paint().apply { color = Color.parseColor("#DDE6DF"); strokeWidth = 1f }

        var y = 118f
        fun row(k: String, v: String) {
            c.drawText(k, 28f, y, label)
            c.drawText(v.take(38), 392f, y, value)
            y += 12f
            c.drawLine(28f, y, 392f, y, line)
            y += 22f
        }

        row("রসিদ নম্বর", r.receiptNo)
        row(if (isRefund) "ফেরতের তারিখ" else "পেমেন্টের তারিখ", Dates.bnDate(r.paidDate))
        row(if (isRefund) "ফেরতের সময়" else "পেমেন্ট গ্রহণের সময়", formatLocal(r.createdLocal))
        row("সদস্য", "${r.memberName} (${r.memberCode})")
        row("ফোন", Money.bn(r.memberPhone))
        row("পেমেন্টের মাধ্যম", methodLabel(r.method))
        if (!r.txnRef.isNullOrBlank()) row("ট্রানজ্যাকশন রেফারেন্স", r.txnRef)
        if (!r.note.isNullOrBlank()) row("নোট", r.note)
        row(if (isRefund) "ফেরত দিয়েছেন" else "গ্রহণকারী", r.receivedBy ?: "—")

        y += 8f
        val amountLabel = Paint().apply { isAntiAlias = true; color = Color.parseColor("#4B5B52"); textSize = 13f }
        c.drawText(if (isRefund) "ফেরত টাকা" else "প্রাপ্ত টাকা", 28f, y, amountLabel)
        val amount = Paint().apply { isAntiAlias = true; color = green; textSize = 30f; isFakeBoldText = true; textAlign = Paint.Align.RIGHT }
        c.drawText(Money.format(r.amountMinor), 392f, y + 6f, amount)

        if (r.status == "REVERSED") {
            val stamp = Paint().apply { isAntiAlias = true; color = Color.parseColor("#B42318"); textSize = 54f; isFakeBoldText = true; textAlign = Paint.Align.CENTER }
            c.save()
            c.rotate(-18f, 210f, 495f)
            c.drawText("বাতিল", 210f, 495f, stamp)
            c.restore()
            val why = Paint().apply { isAntiAlias = true; color = Color.parseColor("#B42318"); textSize = 12f; textAlign = Paint.Align.CENTER }
            c.drawText("কারণ: " + (r.reversalReason ?: "—").take(40), 210f, 522f, why)
            if (r.reversedLocal != null) c.drawText("বাতিলের সময়: " + formatLocal(r.reversedLocal), 210f, 538f, why)
        }

        val foot = Paint().apply { isAntiAlias = true; color = Color.parseColor("#4B5B52"); textSize = 11f; textAlign = Paint.Align.CENTER }
        c.drawText("এটি সিস্টেম থেকে তৈরি ডিজিটাল রসিদ।", 210f, 566f, foot)
        c.drawText("রসিদ ডাউনলোডের সময়: " + formatLocal(Dates.nowDhakaLocal()), 210f, 582f, foot)

        doc.finishPage(page)
        val out = ByteArrayOutputStream()
        doc.writeTo(out)
        doc.close()
        return out.toByteArray()
    }

    /** One-click save into the Downloads folder. Works on Android 10 and newer. Returns false otherwise. */
    fun saveToDownloads(context: Context, name: String, bytes: ByteArray, mime: String = "application/pdf"): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return false
        val stream = resolver.openOutputStream(uri) ?: return false
        stream.use { it.write(bytes) }
        values.clear()
        values.put(MediaStore.Downloads.IS_PENDING, 0)
        resolver.update(uri, values, null, null)
        return true
    }

    fun cacheUri(context: Context, name: String, bytes: ByteArray): Uri {
        val dir = File(context.cacheDir, "receipts")
        dir.mkdirs()
        val file = File(dir, name)
        file.writeBytes(bytes)
        return FileProvider.getUriForFile(context, context.packageName + ".fileprovider", file)
    }
}
