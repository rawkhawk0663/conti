package app.conti.conti

import android.app.Activity
import android.content.Intent
import android.net.Uri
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
                "scan" -> scan(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun scan(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "Der Scanner ist schon offen.", null)
            return
        }
        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(10)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_PDF)
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
            .build()
        val scanner = GmsDocumentScanning.getClient(options)
        ensureModule(scanner, { start(scanner, result) }, { reason -> result.error("module", reason, null) })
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

    private fun start(scanner: GmsDocumentScanner, result: MethodChannel.Result) {
        scanner.getStartScanIntent(this)
            .addOnSuccessListener { sender ->
                pending = result
                try {
                    startIntentSenderForResult(sender, REQUEST_SCAN, null, 0, 0, 0)
                } catch (e: Exception) {
                    pending = null
                    result.error("start", e.toString(), null)
                }
            }
            .addOnFailureListener { e -> result.error("start", e.toString(), null) }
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
