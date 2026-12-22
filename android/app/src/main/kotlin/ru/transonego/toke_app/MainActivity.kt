package ru.transonego.toke_app

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Установка обновления из приложения.
 *
 * Android не разрешает ставить APK молча: система показывает обычное окно
 * «Установить обновление?», пользователь подтверждает. Здесь только передаём
 * скачанный файл системному установщику.
 *
 * На Android 8+ для этого нужно разрешение «Установка неизвестных приложений»
 * (REQUEST_INSTALL_PACKAGES). Если его нет — открываем экран настроек, чтобы
 * включить одним движением.
 */
class MainActivity : FlutterActivity() {

    private val channelName = "ru.transonego.toke/installer"

    private companion object {
        const val UPDATE_FOLDER_URL =
            "https://drive.google.com/drive/folders/1NX6vsIgMjfAC_jXnlkvq-85qbRXekKUx"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("BAD_ARGS", "Путь к APK не передан", null)
                            return@setMethodCallHandler
                        }
                        result.success(installApk(path))
                    }
                    // Энергосбережение: Android усыпляет приложения, и тогда
                    // трек обрывается, а сообщения не приходят. Здесь просим
                    // систему не трогать именно нас (без этого «всегда писать
                    // и всегда получать» невозможно).
                    // Открыть папку со сборками в браузере. Универсальный
                    // путь обновления: работает даже если автообновление не
                    // смогло скачать APK само.
                    "openUpdateFolder" -> {
                        try {
                            startActivity(
                                Intent(Intent.ACTION_VIEW, Uri.parse(UPDATE_FOLDER_URL))
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                            result.success(true)
                        } catch (error: Exception) {
                            result.success(false)
                        }
                    }
                    "isBatteryUnrestricted" -> result.success(isBatteryUnrestricted())
                    "requestBatteryUnrestricted" -> {
                        requestBatteryUnrestricted()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Сохранение треков в общую папку Загрузки/TOKE: файлы видны в
        // файловом менеджере и не пропадают при очистке кэша приложения.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.transonego.toke/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val name = call.argument<String>("name")
                        val content = call.argument<String>("content")
                        if (name.isNullOrEmpty() || content == null) {
                            result.error("BAD_ARGS", "Имя или содержимое не переданы", null)
                        } else {
                            result.success(saveToDownloads(name, content))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Записать файл в Загрузки/TOKE. Возвращает путь или null при ошибке. */
    private fun saveToDownloads(name: String, content: String): String? {
        val bytes = content.toByteArray(Charsets.UTF_8)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, name)
                    put(MediaStore.Downloads.MIME_TYPE, "application/gpx+xml")
                    put(MediaStore.Downloads.RELATIVE_PATH, "Download/TOKE")
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return null
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return null
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                "Загрузки/TOKE/$name"
            } else {
                @Suppress("DEPRECATION")
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                    "TOKE",
                )
                dir.mkdirs()
                val file = File(dir, name)
                file.writeBytes(bytes)
                "Загрузки/TOKE/$name"
            }
        } catch (error: Exception) {
            null
        }
    }

    /** Разрешено ли приложению работать без ограничений батареи. */
    private fun isBatteryUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    /**
     * Показать системное окно «не ограничивать расход батареи».
     *
     * Не «оптимизация ради оптимизации»: при включённой экономии Android
     * засыпает сеть и GPS, и команда пропадает с карты — именно та проблема,
     * из-за которой трек рвётся в кармане.
     */
    private fun requestBatteryUnrestricted() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || isBatteryUnrestricted()) return
        runOnUiThread {
            try {
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                    .setData(Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
            } catch (_: Exception) {
                try {
                    startActivity(
                        Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun installApk(path: String): Boolean {
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return false

        // Android 8+: без этого разрешения установщик не откроется.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            runOnUiThread {
                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                    .setData(Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
            }
            return false
        }

        return try {
            val uri: Uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runOnUiThread { startActivity(intent) }
            true
        } catch (error: Exception) {
            false
        }
    }
}
