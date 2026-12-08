package com.candlebook.candlebook

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.util.Base64
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import com.google.android.gms.tasks.Tasks
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.util.concurrent.TimeUnit
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Shared native background SQLite (Drift WAL) + silent Google Drive sync helper
 * used by WorkManager (`JournalSyncWorker`, `EveningReminderWorker`) and Alarms.
 */
object BackgroundSyncHelper {
    private const val PREFS_NAME = "candlebook_bg_prefs"
    private const val KEY_USER_ID = "user_id"
    private const val KEY_DB_PATH = "db_path"
    private const val KEY_NOTIF_ENABLED = "notifications_enabled"
    private const val KEY_BG_SYNC_ENABLED = "background_sync_enabled"
    private const val DRIVE_SCOPE = "https://www.googleapis.com/auth/drive.file"
    private const val DRIVE_API = "https://www.googleapis.com/drive/v3/files"
    private const val DRIVE_UPLOAD = "https://www.googleapis.com/upload/drive/v3/files"
    private const val FOLDER_MIME = "application/vnd.google-apps.folder"
    private const val GZIP_PREFIX = "gz:"

    fun saveConfig(
        context: Context,
        userId: String?,
        dbPath: String?,
        notificationsEnabled: Boolean?,
        backgroundSyncEnabled: Boolean?
    ) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().apply {
            if (userId != null) putString(KEY_USER_ID, userId)
            if (dbPath != null) putString(KEY_DB_PATH, dbPath)
            if (notificationsEnabled != null) putBoolean(KEY_NOTIF_ENABLED, notificationsEnabled)
            if (backgroundSyncEnabled != null) putBoolean(KEY_BG_SYNC_ENABLED, backgroundSyncEnabled)
        }.apply()
    }

    fun isNotificationsEnabled(context: Context): Boolean {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_NOTIF_ENABLED, true)
    }

    fun isBackgroundSyncEnabled(context: Context): Boolean {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_BG_SYNC_ENABLED, true)
    }

    fun getActiveUserId(context: Context): String {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val saved = prefs.getString(KEY_USER_ID, null)?.trim()
        if (!saved.isNullOrEmpty() && saved != "local-guest") return saved

        // Fallback: inspect local_app_preferences inside SQLite for google_auth_user_id
        val dbFile = resolveDatabaseFile(context) ?: return "local-guest"
        try {
            SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery("PRAGMA busy_timeout = 3000", null).close()
                db.rawQuery(
                    "SELECT value FROM local_app_preferences WHERE key = 'google_auth_user_id' LIMIT 1",
                    null
                ).use { c ->
                    if (c.moveToFirst()) {
                        val v = c.getString(0)?.trim()
                        if (!v.isNullOrEmpty()) return v
                    }
                }
            }
        } catch (_: Exception) {
        }
        return saved ?: "local-guest"
    }

    private fun resolveDatabaseFile(context: Context): File? {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val explicit = prefs.getString(KEY_DB_PATH, null)
        if (!explicit.isNullOrEmpty()) {
            val f = File(explicit)
            if (f.exists()) return f
        }
        val dataDir = context.applicationContext.dataDir
        val appFlutter = File(dataDir, "app_flutter/candlebook_journal_db.sqlite")
        if (appFlutter.exists()) return appFlutter
        val filesCandidate = File(context.applicationContext.filesDir, "../app_flutter/candlebook_journal_db.sqlite")
        if (filesCandidate.exists()) return filesCandidate
        return null
    }

    private fun decompressIfNeeded(stored: String): String {
        if (!stored.startsWith(GZIP_PREFIX)) return stored
        return try {
            val raw = Base64.decode(stored.substring(GZIP_PREFIX.length), Base64.DEFAULT)
            GZIPInputStream(raw.inputStream()).use { gis ->
                gis.readBytes().toString(StandardCharsets.UTF_8)
            }
        } catch (_: Exception) {
            stored
        }
    }

    private fun compressForDrift(rawText: String): String {
        if (rawText.length < 256) return rawText
        return try {
            val bos = ByteArrayOutputStream()
            GZIPOutputStream(bos).use { gos ->
                gos.write(rawText.toByteArray(StandardCharsets.UTF_8))
            }
            "$GZIP_PREFIX${Base64.encodeToString(bos.toByteArray(), Base64.NO_WRAP)}"
        } catch (_: Exception) {
            rawText
        }
    }

    /**
     * Checks local SQLite first; if today's IST entry is missing or blank locally,
     * checks Google Drive (`entries/<today>/entry.txt` and legacy `.candlebook.v1.json`)
     * before triggering the 10:00 PM IST journal reminder.
     */
    fun hasTodayEntryLocallyOrOnDrive(context: Context, todayIst: String): Boolean {
        val userId = getActiveUserId(context)
        if (hasMeaningfulLocalEntry(context, userId, todayIst)) {
            return true
        }
        if (userId == "local-guest") return false

        val token = obtainSilentDriveToken(context) ?: return false
        return checkAndCacheTodayEntryFromDrive(context, token, userId, todayIst)
    }

    private fun hasMeaningfulLocalEntry(
        context: Context,
        userId: String,
        dateKey: String
    ): Boolean {
        val dbFile = resolveDatabaseFile(context) ?: return false
        return try {
            SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery("PRAGMA busy_timeout = 3000", null).close()
                db.rawQuery(
                    "SELECT title, content_json, plain_text FROM local_journal_entries WHERE user_id = ? AND entry_date_key = ? AND deleted_at IS NULL LIMIT 1",
                    arrayOf(userId, dateKey)
                ).use { c ->
                    if (!c.moveToFirst()) return false
                    val title = c.getString(0) ?: ""
                    val contentJson = decompressIfNeeded(c.getString(1) ?: "")
                    val plainText = decompressIfNeeded(c.getString(2) ?: "")
                    DriveTxtCodec.hasContentInJsonOrText(title, plainText, contentJson)
                }
            }
        } catch (_: Exception) {
            false
        }
    }

    fun obtainSilentDriveToken(context: Context): String? {
        return try {
            val req = AuthorizationRequest.builder()
                .setRequestedScopes(listOf(Scope(DRIVE_SCOPE)))
                .build()
            val result = Tasks.await(
                Identity.getAuthorizationClient(context.applicationContext).authorize(req),
                12,
                TimeUnit.SECONDS
            )
            if (!result.hasResolution() && !result.accessToken.isNullOrEmpty()) {
                result.accessToken
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun checkAndCacheTodayEntryFromDrive(
        context: Context,
        token: String,
        userId: String,
        todayIst: String
    ): Boolean {
        try {
            val root = findChild(token, "Candlebook", null, FOLDER_MIME) ?: return false
            // 1. Check new V2 path: Candlebook/entries/YYYY-MM-DD/entry.txt
            val entriesDir = findChild(token, "entries", root, FOLDER_MIME)
            if (entriesDir != null) {
                val dateDir = findChild(token, todayIst, entriesDir, FOLDER_MIME)
                if (dateDir != null) {
                    val txtId = findChild(token, "entry.txt", dateDir, null)
                    if (txtId != null) {
                        val rawTxt = downloadText(token, txtId)
                        if (rawTxt != null) {
                            val parsed = DriveTxtCodec.parseTxt(rawTxt, todayIst)
                            if (parsed != null && parsed.hasMeaningfulContent) {
                                upsertSyncedEntryIntoLocalDb(context, userId, parsed)
                                return true
                            }
                        }
                    }
                }
            }

            // 2. Fallback: Check legacy path Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>/
            val yearDir = findChild(token, todayIst.substring(0, 4), root, FOLDER_MIME)
                ?: return false
            val monthDir = findChild(token, todayIst.substring(0, 7), yearDir, FOLDER_MIME)
                ?: return false
            val legacyDateDir = findChild(token, todayIst, monthDir, FOLDER_MIME)
            val jsonId = (if (legacyDateDir != null) findChild(token, "$todayIst.candlebook.v1.json", legacyDateDir, null) else null)
                ?: findChild(token, "$todayIst.candlebook.v1.json", monthDir, null)
                ?: return false
            val rawJson = downloadText(token, jsonId) ?: return false
            val rootObj = JSONObject(rawJson)
            val entryObj = rootObj.optJSONObject("entry") ?: return false
            val title = entryObj.optString("title", "")
            val plain = entryObj.optString("plainText", "")
            val contentJson = entryObj.optString("contentJson", "[{\"insert\":\"\\n\"}]")
            return DriveTxtCodec.hasContentInJsonOrText(title, plain, contentJson)
        } catch (_: Exception) {
            return false
        }
    }

    private fun upsertSyncedEntryIntoLocalDb(
        context: Context,
        userId: String,
        parsed: DriveTxtCodec.ParsedTxtEntry
    ) {
        val dbFile = resolveDatabaseFile(context) ?: return
        try {
            SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                db.rawQuery("PRAGMA busy_timeout = 5000", null).close()
                var existingId: String? = null
                db.rawQuery(
                    "SELECT id FROM local_journal_entries WHERE user_id = ? AND entry_date_key = ? LIMIT 1",
                    arrayOf(userId, parsed.entryDateKey)
                ).use { c ->
                    if (c.moveToFirst()) existingId = c.getString(0)
                }
                val values = ContentValues().apply {
                    put("id", existingId ?: parsed.entryId)
                    put("user_id", userId)
                    put("entry_date_key", parsed.entryDateKey)
                    put("title", parsed.title)
                    put("content_json", compressForDrift(parsed.contentJson))
                    put("plain_text", compressForDrift(parsed.plainText))
                    if (parsed.mood != null) put("mood", parsed.mood) else putNull("mood")
                    put("show_margin_line", if (parsed.showMarginLine) 1 else 0)
                    put("created_at", parsed.createdAtEpochSec)
                    put("updated_at", parsed.updatedAtEpochSec)
                    put("base_updated_at", parsed.updatedAtEpochSec)
                    put("sync_status", "synced")
                    putNull("conflict_payload_json")
                    putNull("deleted_at")
                }
                db.insertWithOnConflict(
                    "local_journal_entries",
                    null,
                    values,
                    SQLiteDatabase.CONFLICT_REPLACE
                )
            }
        } catch (_: Exception) {
        }
    }

    /**
     * Flushes any local `pendingUpsert` entries and images to Google Drive V2
     * (`entries/YYYY-MM-DD/entry.txt` + `.webp`) cleanly from WorkManager.
     */
    fun flushPendingUploadsInBackground(context: Context): Boolean {
        val userId = getActiveUserId(context)
        if (userId == "local-guest") return true

        val dbFile = resolveDatabaseFile(context) ?: return true
        val token = obtainSilentDriveToken(context) ?: return false

        try {
            data class PendingRow(
                val id: String,
                val dateKey: String,
                val title: String,
                val contentJson: String,
                val plainText: String,
                val mood: String?,
                val showMarginLine: Boolean,
                val createdAtSec: Long,
                val updatedAtSec: Long
            )

            val pending = mutableListOf<PendingRow>()
            SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery("PRAGMA busy_timeout = 5000", null).close()
                db.rawQuery(
                    """
                    SELECT id, entry_date_key, title, content_json, plain_text, mood,
                           show_margin_line, created_at, updated_at
                    FROM local_journal_entries
                    WHERE user_id = ? AND sync_status = 'pendingUpsert' AND deleted_at IS NULL
                    """.trimIndent(),
                    arrayOf(userId)
                ).use { c ->
                    while (c.moveToNext()) {
                        pending.add(
                            PendingRow(
                                id = c.getString(0),
                                dateKey = c.getString(1),
                                title = c.getString(2) ?: "",
                                contentJson = decompressIfNeeded(c.getString(3) ?: "[{\"insert\":\"\\n\"}]"),
                                plainText = decompressIfNeeded(c.getString(4) ?: ""),
                                mood = c.getString(5),
                                showMarginLine = c.getInt(6) != 0,
                                createdAtSec = c.getLong(7),
                                updatedAtSec = c.getLong(8)
                            )
                        )
                    }
                }
            }

            if (pending.isNotEmpty()) {
                val rootId = ensureFolder(token, "Candlebook", null) ?: return false
                val entriesDirId = ensureFolder(token, "entries", rootId) ?: return false

                for (row in pending) {
                    val dateDirId = ensureFolder(token, row.dateKey, entriesDirId) ?: continue
                    val uploadedImgIds = mutableListOf<String>()

                    // Upload any pending images belonging to this entry
                    val pendingImgs = mutableListOf<Pair<String, ByteArray>>()
                    SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                        db.rawQuery("PRAGMA busy_timeout = 4000", null).close()
                        db.rawQuery(
                            "SELECT id, local_bytes FROM local_journal_images WHERE entry_id = ? AND deleted_at IS NULL",
                            arrayOf(row.id)
                        ).use { ic ->
                            while (ic.moveToNext()) {
                                val imgId = ic.getString(0)
                                val bytes = ic.getBlob(1)
                                uploadedImgIds.add(imgId)
                                if (bytes != null && bytes.isNotEmpty()) {
                                    pendingImgs.add(imgId to bytes)
                                }
                            }
                        }
                    }

                    if (pendingImgs.isNotEmpty()) {
                        val imgsDirId = ensureFolder(token, "images", dateDirId)
                        if (imgsDirId != null) {
                            for ((imgId, rawBytes) in pendingImgs) {
                                val webpBytes = convertBytesToWebp(rawBytes)
                                upsertMultipart(
                                    token = token,
                                    name = "$imgId.webp",
                                    parentId = imgsDirId,
                                    mimeType = "image/webp",
                                    bytes = webpBytes
                                )
                            }
                        }
                    }

                    val txtBody = DriveTxtCodec.serializeEntry(
                        id = row.id,
                        entryDateKey = row.dateKey,
                        title = row.title,
                        plainText = row.plainText,
                        contentJson = row.contentJson,
                        mood = row.mood,
                        showMarginLine = row.showMarginLine,
                        createdAtEpochSec = row.createdAtSec,
                        updatedAtEpochSec = row.updatedAtSec,
                        imageIds = uploadedImgIds
                    )
                    val ok = upsertMultipart(
                        token = token,
                        name = "entry.txt",
                        parentId = dateDirId,
                        mimeType = "text/plain; charset=utf-8",
                        bytes = txtBody.toByteArray(StandardCharsets.UTF_8)
                    )
                    if (ok) {
                        SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                            db.rawQuery("PRAGMA busy_timeout = 5000", null).close()
                            val cv = ContentValues().apply {
                                put("sync_status", "synced")
                                put("base_updated_at", row.updatedAtSec)
                            }
                            db.update(
                                "local_journal_entries",
                                cv,
                                "id = ? AND sync_status = 'pendingUpsert'",
                                arrayOf(row.id)
                            )
                        }
                    }
                }
            }

            // Also ensure today's IST entry from Drive is pulled locally if missing
            val todayKey = IstDateHelper.todayIstKey()
            if (!hasMeaningfulLocalEntry(context, userId, todayKey)) {
                checkAndCacheTodayEntryFromDrive(context, token, userId, todayKey)
            }
            return true
        } catch (_: Exception) {
            return false
        }
    }

    private fun convertBytesToWebp(rawBytes: ByteArray): ByteArray {
        val isWebp = rawBytes.size >= 12 &&
            rawBytes[0] == 0x52.toByte() && rawBytes[1] == 0x49.toByte() &&
            rawBytes[8] == 0x57.toByte() && rawBytes[9] == 0x45.toByte()
        if (isWebp && rawBytes.size <= 350 * 1024) return rawBytes
        return try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts)
            val maxDim = max(opts.outWidth, opts.outHeight)
            var sample = 1
            while (maxDim / sample > 1920 * 2) sample *= 2
            val bmp = BitmapFactory.decodeByteArray(
                rawBytes,
                0,
                rawBytes.size,
                BitmapFactory.Options().apply { inSampleSize = sample }
            ) ?: return rawBytes
            val scaled = if (bmp.width > 1920 || bmp.height > 1920) {
                val ratio = 1920.0 / max(bmp.width, bmp.height).toDouble()
                val nw = max(1, (bmp.width * ratio).roundToInt())
                val nh = max(1, (bmp.height * ratio).roundToInt())
                Bitmap.createScaledBitmap(bmp, nw, nh, true).also {
                    if (it != bmp) bmp.recycle()
                }
            } else {
                bmp
            }
            val out = ByteArrayOutputStream()
            @Suppress("DEPRECATION")
            val fmt = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Bitmap.CompressFormat.WEBP_LOSSY
            } else {
                Bitmap.CompressFormat.WEBP
            }
            scaled.compress(fmt, 81, out)
            scaled.recycle()
            val encoded = out.toByteArray()
            if (encoded.isNotEmpty()) encoded else rawBytes
        } catch (_: Exception) {
            rawBytes
        }
    }

    // -------------------------------------------------------------------------
    // Minimal Drive REST v3 Primitives
    // -------------------------------------------------------------------------

    private fun findChild(
        token: String,
        name: String,
        parentId: String?,
        mimeType: String?
    ): String? {
        val escaped = name.replace("'", "\\'")
        val parentClause = if (parentId != null) " and '$parentId' in parents" else " and 'root' in parents"
        val mimeClause = if (mimeType != null) " and mimeType = '$mimeType'" else ""
        val q = URLEncoder.encode(
            "name = '$escaped' and trashed = false$parentClause$mimeClause",
            "UTF-8"
        )
        val url = URL("$DRIVE_API?q=$q&spaces=drive&fields=files(id)&pageSize=1")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            setRequestProperty("Authorization", "Bearer $token")
            connectTimeout = 8000
            readTimeout = 8000
        }
        return try {
            if (conn.responseCode !in 200..299) return null
            val body = conn.inputStream.bufferedReader().readText()
            val files = JSONObject(body).optJSONArray("files") ?: return null
            if (files.length() == 0) null else files.getJSONObject(0).optString("id")
        } finally {
            conn.disconnect()
        }
    }

    private fun ensureFolder(token: String, name: String, parentId: String?): String? {
        findChild(token, name, parentId, FOLDER_MIME)?.let { return it }
        val payload = JSONObject()
            .put("name", name)
            .put("mimeType", FOLDER_MIME)
            .apply {
                if (parentId != null) put("parents", JSONArray().put(parentId))
            }
            .toString()
        val conn = (URL("$DRIVE_API?fields=id").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Content-Type", "application/json; charset=UTF-8")
            connectTimeout = 8000
            readTimeout = 8000
        }
        return try {
            conn.outputStream.use { it.write(payload.toByteArray(StandardCharsets.UTF_8)) }
            if (conn.responseCode !in 200..299) return null
            JSONObject(conn.inputStream.bufferedReader().readText()).optString("id")
        } finally {
            conn.disconnect()
        }
    }

    private fun downloadText(token: String, fileId: String): String? {
        val conn = (URL("$DRIVE_API/$fileId?alt=media").openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            setRequestProperty("Authorization", "Bearer $token")
            connectTimeout = 8000
            readTimeout = 10000
        }
        return try {
            if (conn.responseCode !in 200..299) return null
            conn.inputStream.bufferedReader(StandardCharsets.UTF_8).readText()
        } finally {
            conn.disconnect()
        }
    }

    private fun upsertMultipart(
        token: String,
        name: String,
        parentId: String,
        mimeType: String,
        bytes: ByteArray
    ): Boolean {
        val existingId = findChild(token, name, parentId, null)
        val boundary = "candlebook_bg_boundary_8a3e1"
        val meta = JSONObject()
            .put("name", name)
            .put("mimeType", mimeType)
            .apply {
                if (existingId == null) put("parents", JSONArray().put(parentId))
            }
            .toString()

        val bos = ByteArrayOutputStream()
        bos.write("--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".toByteArray())
        bos.write(meta.toByteArray(StandardCharsets.UTF_8))
        bos.write("\r\n--$boundary\r\nContent-Type: $mimeType\r\n\r\n".toByteArray())
        bos.write(bytes)
        bos.write("\r\n--$boundary--\r\n".toByteArray())
        val bodyBytes = bos.toByteArray()

        val endpoint = if (existingId != null) {
            "$DRIVE_UPLOAD/$existingId?uploadType=multipart"
        } else {
            "$DRIVE_UPLOAD?uploadType=multipart"
        }
        val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = if (existingId != null) "PATCH" else "POST"
            doOutput = true
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Content-Type", "multipart/related; boundary=$boundary")
            connectTimeout = 12000
            readTimeout = 15000
        }
        return try {
            conn.outputStream.use { it.write(bodyBytes) }
            conn.responseCode in 200..299
        } finally {
            conn.disconnect()
        }
    }
}
