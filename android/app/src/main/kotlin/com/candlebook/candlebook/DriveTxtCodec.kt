package com.candlebook.candlebook

import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.nio.charset.StandardCharsets

/**
 * Kotlin counterpart of `DriveTxtCodec` (`Candlebook/entries/YYYY-MM-DD/entry.txt`)
 * so background Android sync Workers read and write the exact same UTF-8 `.txt` format
 * as Web and Flutter UI.
 */
object DriveTxtCodec {

    data class TxtImageRef(
        val id: String,
        val path: String,
        val preset: String = "M",
        val width: Double = 360.0
    )

    data class ParsedTxtEntry(
        val entryId: String,
        val entryDateKey: String,
        val title: String,
        val mood: String?,
        val showMarginLine: Boolean,
        val tagIds: List<String>,
        val createdAtEpochSec: Long,
        val updatedAtEpochSec: Long,
        val plainText: String,
        val contentJson: String,
        val hasMeaningfulContent: Boolean
    )

    fun hasContentInJsonOrText(
        title: String,
        plainText: String,
        contentJson: String
    ): Boolean {
        if (title.trim().isNotEmpty() || plainText.trim().isNotEmpty()) return true
        return contentJson.contains("candlebook_image") ||
            contentJson.contains("data:image/") ||
            (contentJson.contains("\"canvasImages\"") && !contentJson.contains("\"canvasImages\":[]"))
    }

    fun serializeEntry(
        id: String,
        entryDateKey: String,
        title: String,
        plainText: String,
        contentJson: String,
        mood: String?,
        showMarginLine: Boolean,
        createdAtEpochSec: Long,
        updatedAtEpochSec: Long,
        imageIds: List<String>
    ): String {
        val createdMillis = createdAtEpochSec * 1000L
        val updatedMillis = updatedAtEpochSec * 1000L
        val body = plainTextToMarkdownOrDelta(plainText, contentJson, imageIds)

        val sb = StringBuilder()
        sb.appendLine("---")
        sb.appendLine("format: candlebook-txt-v2")
        sb.appendLine("id: ${JSONObject.quote(id)}")
        sb.appendLine("date: $entryDateKey")
        sb.appendLine("title: ${JSONObject.quote(title)}")
        sb.appendLine("mood: ${if (mood == null) "null" else JSONObject.quote(mood)}")
        sb.appendLine("margin_line: $showMarginLine")
        sb.appendLine("tags: []")
        sb.appendLine("created_at: ${IstDateHelper.formatUtcIso(createdMillis)}")
        sb.appendLine("created_at_ist: ${IstDateHelper.formatIstIso(createdMillis)}")
        sb.appendLine("updated_at: ${IstDateHelper.formatUtcIso(updatedMillis)}")
        sb.appendLine("updated_at_ist: ${IstDateHelper.formatIstIso(updatedMillis)}")
        if (imageIds.isEmpty()) {
            sb.appendLine("images: []")
        } else {
            sb.appendLine("images:")
            for (imgId in imageIds) {
                sb.appendLine("  - id: $imgId | path: images/$imgId.webp | preset: M | width: 360")
            }
        }
        val trimmedContent = contentJson.trim()
        if (trimmedContent.startsWith("[")) {
            val b64 = Base64.encodeToString(
                trimmedContent.toByteArray(StandardCharsets.UTF_8),
                Base64.NO_WRAP
            )
            sb.appendLine("delta_b64: $b64")
        }
        sb.appendLine("---")
        if (body.isNotBlank()) {
            sb.appendLine()
            sb.appendLine(body)
        }
        return sb.toString()
    }

    private fun plainTextToMarkdownOrDelta(
        plainText: String,
        contentJson: String,
        imageIds: List<String>
    ): String {
        if (plainText.isNotBlank()) {
            val out = StringBuilder(plainText.trim())
            for (imgId in imageIds) {
                out.append("\n\n![Chart Screenshot](images/").append(imgId).append(".webp)")
            }
            return out.toString()
        }
        val sb = StringBuilder()
        try {
            val ops = JSONArray(contentJson)
            for (i in 0 until ops.length()) {
                val obj = ops.optJSONObject(i) ?: continue
                val ins = obj.opt("insert")
                if (ins is String) {
                    sb.append(ins)
                }
            }
        } catch (_: Exception) {
        }
        for (imgId in imageIds) {
            if (!sb.contains(imgId)) {
                sb.append("\n![Chart Screenshot](images/").append(imgId).append(".webp)\n")
            }
        }
        return sb.toString().trim()
    }

    fun parseTxt(
        rawTxt: String,
        fallbackDateKey: String
    ): ParsedTxtEntry? {
        val normalized = rawTxt.replace("\r\n", "\n")
        var frontmatter = ""
        var body = normalized
        if (normalized.startsWith("---\n")) {
            val end = normalized.indexOf("\n---\n", 4)
            if (end > 0) {
                frontmatter = normalized.substring(4, end)
                body = normalized.substring(end + 5).trimStart('\n')
            } else if (normalized.endsWith("\n---")) {
                frontmatter = normalized.substring(4, normalized.length - 4)
                body = ""
            }
        }

        val meta = mutableMapOf<String, String>()
        val imgRefs = mutableListOf<TxtImageRef>()
        var readingImages = false

        for (line in frontmatter.split('\n')) {
            val trimmed = line.trim()
            if (trimmed.isEmpty()) continue
            if (readingImages && trimmed.startsWith("- ")) {
                val kv = mutableMapOf<String, String>()
                for (part in trimmed.substring(2).split("|")) {
                    val colon = part.indexOf(':')
                    if (colon > 0) {
                        kv[part.substring(0, colon).trim()] = part.substring(colon + 1).trim()
                    }
                }
                val id = kv["id"] ?: ""
                if (id.isNotEmpty()) {
                    imgRefs.add(
                        TxtImageRef(
                            id = id,
                            path = kv["path"] ?: "images/$id.webp",
                            preset = kv["preset"] ?: "M",
                            width = kv["width"]?.toDoubleOrNull() ?: 360.0
                        )
                    )
                }
                continue
            }
            readingImages = false
            val colon = line.indexOf(':')
            if (colon <= 0) continue
            val key = line.substring(0, colon).trim()
            val value = line.substring(colon + 1).trim()
            if (key == "images") {
                if (value.isEmpty() || value != "[]") {
                    readingImages = value.isEmpty()
                }
                continue
            }
            meta[key] = value
        }

        fun unquote(raw: String?, fallback: String = ""): String {
            if (raw == null || raw == "null") return fallback
            if (raw.startsWith("\"") && raw.endsWith("\"")) {
                return try {
                    JSONArray("[$raw]").getString(0)
                } catch (_: Exception) {
                    raw.trim('"')
                }
            }
            return raw
        }

        val dateKey = unquote(meta["date"], fallbackDateKey).ifEmpty { fallbackDateKey }
        if (dateKey.isEmpty()) return null
        val entryId = unquote(meta["id"], "gdrive-$dateKey")
        val title = unquote(meta["title"])
        val moodRaw = meta["mood"]
        val mood = if (moodRaw == null || moodRaw == "null" || moodRaw.isEmpty()) null else unquote(moodRaw)
        val marginLine = meta["margin_line"] != "false"
        val nowSec = System.currentTimeMillis() / 1000L

        var contentJson = "[{\"insert\":\"\\n\"}]"
        val deltaB64 = meta["delta_b64"]
        if (!deltaB64.isNullOrEmpty()) {
            try {
                val decoded = String(Base64.decode(deltaB64, Base64.DEFAULT), StandardCharsets.UTF_8)
                if (decoded.trim().startsWith("[")) {
                    contentJson = decoded
                }
            } catch (_: Exception) {
            }
        }
        val cleanPlain = body.replace(Regex("!\\[[^\\]]*\\]\\([^)]+\\)"), "").trim()
        if (contentJson == "[{\"insert\":\"\\n\"}]" && (cleanPlain.isNotEmpty() || imgRefs.isNotEmpty())) {
            val ops = JSONArray()
            if (cleanPlain.isNotEmpty()) {
                ops.put(JSONObject().put("insert", "$cleanPlain\n"))
            }
            for (im in imgRefs) {
                val inner = JSONObject()
                    .put("imageId", im.id)
                    .put("storagePath", "entries/$dateKey/images/${im.id}.webp")
                    .put("displayWidth", im.width)
                    .put("sizePreset", im.preset)
                    .toString()
                val custom = JSONObject().put("candlebook_image", inner).toString()
                ops.put(JSONObject().put("insert", JSONObject().put("custom", custom)))
                ops.put(JSONObject().put("insert", "\n"))
            }
            if (ops.length() == 0) ops.put(JSONObject().put("insert", "\n"))
            contentJson = ops.toString()
        }

        val meaningful = title.trim().isNotEmpty() ||
            cleanPlain.isNotEmpty() ||
            imgRefs.isNotEmpty() ||
            hasContentInJsonOrText(title, cleanPlain, contentJson)

        return ParsedTxtEntry(
            entryId = entryId,
            entryDateKey = dateKey,
            title = title,
            mood = mood,
            showMarginLine = marginLine,
            tagIds = emptyList(),
            createdAtEpochSec = nowSec,
            updatedAtEpochSec = nowSec,
            plainText = cleanPlain,
            contentJson = contentJson,
            hasMeaningfulContent = meaningful
        )
    }
}
