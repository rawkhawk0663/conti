package app.conti.conti

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate.InstallState
import com.google.mlkit.vision.documentscanner.GmsDocumentScanner
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Startet den Dokumentenscanner von Google Play (Belege scannen). Fehlt das
/// Scanner-Modul noch, wird es zuerst geladen und dann gescannt. Fehler gehen
/// mit dem genauen Grund an Conti zurück.
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "conti/scanner").setMethodCallHandler { call, result ->
            when (call.method) {
                "scan" -> scan(OnceResult(result))
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "conti/mail").setMethodCallHandler { call, result ->
            when (call.method) {
                "compose" -> compose(
                    call.argument<String>("to") ?: "",
                    call.argument<String>("subject") ?: "",
                    call.argument<String>("body") ?: "",
                    call.argument<String>("path"),
                    result,
                )
                else -> result.notImplemented()
            }
        }
    }

    /// E-Mail-Entwurf im Standard-Mailprogramm: Empfänger, Betreff, Text und PDF.
    /// Gibt false zurück, wenn kein Mailprogramm da ist (dann allgemeines Teilen).
    private fun compose(to: String, subject: String, body: String, path: String?, result: MethodChannel.Result) {
        try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = if (path == null) "text/plain" else "application/pdf"
                if (to.isNotBlank()) putExtra(Intent.EXTRA_EMAIL, arrayOf(to))
                putExtra(Intent.EXTRA_SUBJECT, subject)
                putExtra(Intent.EXTRA_TEXT, body)
                if (path != null) {
                    val uri = FileProvider.getUriForFile(this@MainActivity, "$packageName.contifiles", File(path))
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newRawUri("", uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                // Nur Mailprogramme anbieten (bzw. direkt das Standard-Mailprogramm).
                selector = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:"))
            }
            try {
                startActivity(send)
                result.success(true)
            } catch (e: ActivityNotFoundException) {
                send.selector = null
                startActivity(Intent.createChooser(send, subject))
                result.success(false)
            }
        } catch (e: Throwable) {
            result.error("mail", describe(e), null)
        }
    }

    private fun scan(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "Der Scanner ist schon offen.", null)
            return
        }
        try {
            val options = GmsDocumentScannerOptions.Builder()
                .setGalleryImportAllowed(true)
                .setPageLimit(10)
                .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_PDF)
                .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
                .build()
            val scanner = GmsDocumentScanning.getClient(options)
            try {
                // Modul zuerst laden. Geht das nicht, trotzdem direkt versuchen.
                ensureModule(scanner, { start(scanner, result, 0) }, { start(scanner, result, 0) })
            } catch (e: Throwable) {
                start(scanner, result, 0)
            }
        } catch (e: Throwable) {
            result.error("prepare", describe(e), null)
        }
    }

    /// Fehler mit Art und Ort, damit man den Grund sieht.
    private fun describe(e: Throwable): String {
        val frames = e.stackTrace
            .filter { !it.className.startsWith("java.") && !it.className.startsWith("kotlin.") }
            .take(3)
            .joinToString(" < ") { "${it.className.substringAfterLast('.')}.${it.methodName}:${it.lineNumber}" }
        val cause = e.cause?.let { " (Ursache: ${it.javaClass.simpleName}: ${it.message})" } ?: ""
        return "${e.javaClass.simpleName}: ${e.message} bei $frames$cause"
    }

    /// Scanner-Modul bei Bedarf laden und erst danach weitermachen.
    private fun ensureModule(scanner: GmsDocumentScanner, onReady: () -> Unit, onError: (String) -> Unit) {
        val client = ModuleInstall.getClient(this)
        var done = false
        val listener = object : InstallStatusListener {
            override fun onInstallStatusUpdated(update: ModuleInstallStatusUpdate) {
                if (done) return
                when (update.installState) {
                    InstallState.STATE_COMPLETED -> {
                        done = true
                        client.unregisterListener(this)
                        onReady()
                    }
                    InstallState.STATE_FAILED, InstallState.STATE_CANCELED -> {
                        done = true
                        client.unregisterListener(this)
                        onError("Laden des Scanners fehlgeschlagen (Code ${update.errorCode})")
                    }
                }
            }
        }
        val request = ModuleInstallRequest.newBuilder().addApi(scanner).setListener(listener).build()
        client.installModules(request)
            .addOnSuccessListener { response ->
                if (response.areModulesAlreadyInstalled() && !done) {
                    done = true
                    client.unregisterListener(listener)
                    onReady()
                }
            }
            .addOnFailureListener { e ->
                if (!done) {
                    done = true
                    client.unregisterListener(listener)
                    onError(e.toString())
                }
            }
    }

    /// Scanner öffnen. Lädt Google Play das Modul noch, bis zu 12 Mal alle 5 Sekunden nochmals versuchen.
    private fun start(scanner: GmsDocumentScanner, result: MethodChannel.Result, attempt: Int) {
        try {
            scanner.getStartScanIntent(this)
                .addOnSuccessListener { sender ->
                    pending = result
                    try {
                        startIntentSenderForResult(sender, REQUEST_SCAN, null, 0, 0, 0)
                    } catch (e: Throwable) {
                        pending = null
                        result.error("start", describe(e), null)
                    }
                }
                .addOnFailureListener { e ->
                    val text = "${e.message}".lowercase()
                    val loading = text.contains("download") || text.contains("waiting") || text.contains("unavailable")
                    if (loading && attempt < 12) {
                        Handler(Looper.getMainLooper()).postDelayed({ start(scanner, result, attempt + 1) }, 5000)
                    } else {
                        result.error("start", describe(e), null)
                    }
                }
        } catch (e: Throwable) {
            result.error("start", describe(e), null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_SCAN) return
        val result = pending ?: return
        pending = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        try {
            val uri = GmsDocumentScanningResult.fromActivityResultIntent(data)?.pdf?.uri
            result.success(uri?.let { toFile(it) })
        } catch (e: Exception) {
            result.error("result", e.toString(), null)
        }
    }

    /// Pfad zur PDF-Datei; Inhalte von anderen Apps zuerst in den Cache kopieren.
    private fun toFile(uri: Uri): String? {
        if (uri.scheme == null || uri.scheme == "file") return uri.path
        val target = File(cacheDir, "scan-${System.currentTimeMillis()}.pdf")
        contentResolver.openInputStream(uri)?.use { input -> target.outputStream().use { input.copyTo(it) } } ?: return null
        return target.path
    }

    companion object {
        private const val REQUEST_SCAN = 4711
    }
}

/// Antwortet nur einmal (eine zweite Antwort würde Conti abstürzen lassen).
private class OnceResult(private val inner: MethodChannel.Result) : MethodChannel.Result {
    private var answered = false

    override fun success(result: Any?) {
        if (answered) return
        answered = true
        inner.success(result)
    }

    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
        if (answered) return
        answered = true
        inner.error(errorCode, errorMessage, errorDetails)
    }

    override fun notImplemented() {
        if (answered) return
        answered = true
        inner.notImplemented()
    }
}
