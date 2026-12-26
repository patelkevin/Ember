package com.kevinpatel.ember

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.CookieManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    private val channel = "com.saragama/battery"
    private val installerChannel = "com.saragama/installer"
    private val systemSettingsChannel = "com.saragama/system_settings"
    private val ytCookiesChannel = "com.ember/yt_cookies"
    private val backupPickerChannel = "com.ember/backup_picker"
    private val localAudioChannel = "com.ember/local_audio"
    private var pendingBackupResult: MethodChannel.Result? = null
    private var pendingAudioPermResult: MethodChannel.Result? = null
    private val pickBackupRequestCode = 9421
    private val audioPermRequestCode = 9422

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isIgnoringBatteryOptimizations" ->
                        result.success(isIgnoringBatteryOptimizations())
                    "requestIgnoreBatteryOptimizations" -> {
                        requestIgnoreBatteryOptimizations()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── In-app updater: install the downloaded APK ──────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, installerChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canInstallPackages" -> result.success(canInstallPackages())
                    "openInstallPermissionSettings" -> {
                        openInstallPermissionSettings()
                        result.success(null)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("no_path", "APK path missing", null)
                        } else {
                            try {
                                installApk(path)
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("install_failed", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // ── System settings we can't change ourselves ───────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemSettingsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openAccessibilitySettings" -> {
                        openAccessibilitySettings()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ytCookiesChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCookies" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(null)
                        } else {
                            result.success(CookieManager.getInstance().getCookie(url))
                        }
                    }
                    "clearCookies" -> {
                        val cm = CookieManager.getInstance()
                        cm.removeAllCookies { _ ->
                            cm.flush()
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, localAudioChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasAudioPermission())
                    "requestPermission" -> {
                        if (hasAudioPermission()) {
                            result.success(true)
                        } else if (pendingAudioPermResult != null) {
                            result.error("busy", "Permission prompt already open", null)
                        } else {
                            pendingAudioPermResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(audioPermissionName()),
                                audioPermRequestCode,
                            )
                        }
                    }
                    "querySongs" -> {
                        if (!hasAudioPermission()) {
                            result.success(emptyList<Map<String, Any>>())
                        } else {
                            val offset = call.argument<Int>("offset") ?: 0
                            val limit = (call.argument<Int>("limit") ?: 100).coerceIn(1, 500)
                            Thread {
                                val songs = queryLocalAudioPage(offset, limit)
                                runOnUiThread { result.success(songs) }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, backupPickerChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickBackupJson" -> {
                        if (pendingBackupResult != null) {
                            result.error("busy", "File picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingBackupResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream"),
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, pickBackupRequestCode)
                        } catch (e: Exception) {
                            pendingBackupResult = null
                            result.error("picker_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == pickBackupRequestCode) {
            val cb = pendingBackupResult
            pendingBackupResult = null
            if (cb == null) return
            if (resultCode != RESULT_OK || data?.data == null) {
                cb.success(null)
                return
            }
            try {
                val maxBytes = 10 * 1024 * 1024 // 10 MiB hard cap
                val text = contentResolver.openInputStream(data.data!!)?.use { input ->
                    val buf = java.io.ByteArrayOutputStream()
                    val chunk = ByteArray(16 * 1024)
                    var total = 0
                    while (true) {
                        val read = input.read(chunk)
                        if (read <= 0) break
                        total += read
                        if (total > maxBytes) {
                            throw IllegalStateException("Backup file is too large (max 10 MiB).")
                        }
                        buf.write(chunk, 0, read)
                    }
                    buf.toString(Charsets.UTF_8.name())
                }
                cb.success(text)
            } catch (e: Exception) {
                cb.error("read_failed", e.message, null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    // Mono audio is an Android accessibility setting (Settings.Secure
    // "master_mono"). Writing it needs WRITE_SECURE_SETTINGS, a signature
    // permission we can't hold, so the most an app can do is open the screen
    // that owns the switch.
    private fun openAccessibilitySettings() {
        try {
            startActivity(
                Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (e: Exception) {
            // Some OEM ROMs rename or remove the accessibility activity —
            // fall back to the top-level settings app rather than nothing.
            try {
                startActivity(
                    Intent(Settings.ACTION_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (_: Exception) {
            }
        }
    }

    // Android 8+ gates sideloaded installs behind a per-app "install unknown
    // apps" permission; below 8 it's always allowed.
    private fun canInstallPackages(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return packageManager.canRequestPackageInstalls()
    }

    private fun openInstallPermissionSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                    data = Uri.parse("package:$packageName")
                }
            )
        } catch (_: Exception) {
        }
    }

    // Hand the downloaded APK to the system package installer via a FileProvider
    // content:// URI (a file:// URI throws FileUriExposedException on N+).
    private fun installApk(path: String) {
        val file = File(path)
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        startActivity(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        )
    }

    private fun audioPermissionName(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun hasAudioPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, audioPermissionName()) ==
            PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == audioPermRequestCode) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingAudioPermResult?.success(granted)
            pendingAudioPermResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun queryLocalAudioPage(offset: Int, limit: Int): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val sort = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"
        try {
            contentResolver.query(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                projection,
                selection,
                null,
                sort,
            )?.use { cursor ->
                if (!cursor.moveToPosition(offset)) return out
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                val durCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                var count = 0
                do {
                    val id = cursor.getLong(idCol)
                    val uri = ContentUris.withAppendedId(
                        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                        id,
                    ).toString()
                    out.add(
                        mapOf(
                            "id" to id,
                            "title" to (cursor.getString(titleCol) ?: "Unknown title"),
                            "artist" to (cursor.getString(artistCol) ?: ""),
                            "album" to (cursor.getString(albumCol) ?: ""),
                            "durationMs" to cursor.getLong(durCol),
                            "uri" to uri,
                        )
                    )
                    count++
                } while (count < limit && cursor.moveToNext())
            }
        } catch (_: Exception) {
        }
        return out
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    // Opens the system "allow this app to ignore battery optimizations?" dialog.
    // The exemption stops Doze from freezing the process and cutting network
    // while the screen is off, which is what stalls streamed playback.
    private fun requestIgnoreBatteryOptimizations() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (isIgnoringBatteryOptimizations()) return
        try {
            startActivity(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
            )
        } catch (e: Exception) {
            // Some OEM ROMs reject the direct request intent — fall back to the
            // battery-optimization settings list so the user can toggle it.
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            } catch (_: Exception) {
            }
        }
    }
}
