package com.messerp.app.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import java.io.ByteArrayOutputStream

/** Digital member profile card (ID-card style PDF) for admin download/share. */
object ProfileCardPdf {

    fun build(p: MemberProfile, messName: String, photoBytes: ByteArray?): ByteArray {
        val doc = PdfDocument()
        val page = doc.startPage(PdfDocument.PageInfo.Builder(420, 595, 1).create())
        val c: Canvas = page.canvas
        val green = Color.parseColor("#1F7A4D")

        val band = Paint().apply { color = green }
        c.drawRect(0f, 0f, 420f, 78f, band)
        val head = Paint().apply { isAntiAlias = true; color = Color.WHITE; textSize = 22f; isFakeBoldText = true }
        c.drawText(messName, 28f, 38f, head)
        val sub = Paint().apply { isAntiAlias = true; color = Color.WHITE; textSize = 13f }
        c.drawText("সদস্য প্রোফাইল কার্ড", 28f, 62f, sub)

        // Photo (top right of the header area below the band)
        val photoBox = RectF(286f, 94f, 392f, 200f)
        val bmp: Bitmap? = photoBytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
        if (bmp != null) {
            val src = Rect(0, 0, bmp.width, bmp.height)
            c.drawBitmap(bmp, src, photoBox, Paint().apply { isAntiAlias = true })
        } else {
            val circle = Paint().apply { color = Color.parseColor("#DDE6DF"); isAntiAlias = true }
            c.drawRect(photoBox, circle)
            val letter = Paint().apply {
                isAntiAlias = true; color = green; textSize = 44f; isFakeBoldText = true; textAlign = Paint.Align.CENTER
            }
            c.drawText(p.fullName.take(1), photoBox.centerX(), photoBox.centerY() + 16f, letter)
        }
        val border = Paint().apply { color = green; style = Paint.Style.STROKE; strokeWidth = 2f }
        c.drawRect(photoBox, border)

        val namePaint = Paint().apply { isAntiAlias = true; color = Color.BLACK; textSize = 20f; isFakeBoldText = true }
        c.drawText(p.fullName.take(26), 28f, 122f, namePaint)
        val codePaint = Paint().apply { isAntiAlias = true; color = Color.parseColor("#4B5B52"); textSize = 13f }
        c.drawText("সদস্য আইডি: " + Money.bn(p.memberCode), 28f, 144f, codePaint)
        val statusPaint = Paint().apply {
            isAntiAlias = true; textSize = 13f; isFakeBoldText = true
            color = if (p.complete) green else Color.parseColor("#B42318")
        }
        c.drawText(if (p.complete) "প্রোফাইল সম্পূর্ণ" else "প্রোফাইল অসম্পূর্ণ", 28f, 166f, statusPaint)
        c.drawText("যোগদান: " + Dates.bnDate(p.joinDate), 28f, 188f, codePaint)

        val label = Paint().apply { isAntiAlias = true; color = Color.parseColor("#4B5B52"); textSize = 12f }
        val value = Paint().apply { isAntiAlias = true; color = Color.BLACK; textSize = 13f; isFakeBoldText = true; textAlign = Paint.Align.RIGHT }
        val line = Paint().apply { color = Color.parseColor("#DDE6DF"); strokeWidth = 1f }

        var y = 232f
        fun row(k: String, v: String?) {
            c.drawText(k, 28f, y, label)
            c.drawText((v?.takeIf { it.isNotBlank() } ?: "—").take(40), 392f, y, value)
            y += 10f
            c.drawLine(28f, y, 392f, y, line)
            y += 20f
        }

        row("ফোন", Money.bn(p.phone))
        row("রুম / সিট", listOfNotNull(p.roomNo, p.seatNo).joinToString(" / ").ifBlank { null })
        row("জন্ম তারিখ", p.dateOfBirth?.let { Dates.bnDate(it) })
        row("রক্তের গ্রুপ", p.bloodGroup)
        row("স্থায়ী ঠিকানা", p.permanentAddress)
        row("জরুরি যোগাযোগ", listOfNotNull(p.emergencyName, p.emergencyRelation).joinToString(" (").let {
            if (it.isBlank()) null else if (p.emergencyRelation.isNullOrBlank()) it else "$it)"
        })
        row("জরুরি ফোন", p.emergencyPhone?.let { Money.bn(it) })
        if (p.guardianWaived) {
            row("অভিভাবক", "ছাড় দেওয়া হয়েছে")
        } else {
            row("বাবা", listOfNotNull(p.fatherName, p.fatherPhone?.let { Money.bn(it) }).joinToString(" · ").ifBlank { null })
            row("মা", listOfNotNull(p.motherName, p.motherPhone?.let { Money.bn(it) }).joinToString(" · ").ifBlank { null })
        }
        row("পেশা / প্রতিষ্ঠান", p.occupation)
        if (!p.complete) {
            row("বাকি আছে", p.missing.joinToString(", ") { missingLabel(it) })
        }

        val foot = Paint().apply { isAntiAlias = true; color = Color.parseColor("#4B5B52"); textSize = 11f; textAlign = Paint.Align.CENTER }
        c.drawText("এটি সিস্টেম থেকে তৈরি ডিজিটাল প্রোফাইল কার্ড।", 210f, 566f, foot)
        c.drawText("কার্ড তৈরির সময়: " + ReceiptPdf.formatLocal(Dates.nowDhakaLocal()), 210f, 582f, foot)

        doc.finishPage(page)
        val out = ByteArrayOutputStream()
        doc.writeTo(out)
        doc.close()
        return out.toByteArray()
    }
}
