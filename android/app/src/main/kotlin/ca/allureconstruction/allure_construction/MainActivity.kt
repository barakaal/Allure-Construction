package ca.allureconstruction.allure_construction

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import com.google.ar.core.ArCoreApk
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Pont Allure Scan : capacités, puis écran de mesure guidée ARCore. */
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        smoothest()
    }

    /** Demande la cadence la plus rapide de l'écran, à définition égale. */
    private fun smoothest() {
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay ?: return
        val now = display.mode
        val best = display.supportedModes
            .filter {
                it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply {
            preferredDisplayModeId = best.modeId
            preferredRefreshRate = best.refreshRate
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "capabilities" -> capabilities(result)
                    "capture" -> capture(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun capabilities(result: MethodChannel.Result) {
        ArCoreApk.getInstance().checkAvailabilityAsync(this) { availability ->
            result.success(
                mapOf(
                    "support" to if (availability.isSupported) "guidedPoints" else "manualOnly",
                    "device" to deviceName(),
                ),
            )
        }
    }

    private fun capture(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", null, null)
            return
        }
        val mode = call.argument<String>("mode")
        if (mode != "guidedPoints" && mode != "twoPoints") {
            result.error("unsupported", null, null)
            return
        }
        pending = result
        val labels = call.argument<Map<String, String>>("labels") ?: emptyMap()
        @Suppress("DEPRECATION")
        startActivityForResult(
            Intent(this, ArMeasureActivity::class.java)
                .putExtra(ArMeasureActivity.TWO_POINTS, mode == "twoPoints")
                .putExtra(ArMeasureActivity.LABELS, HashMap(labels))
                .putExtra(ArMeasureActivity.IMPERIAL, call.argument<Boolean>("imperial") ?: true),
            REQUEST,
        )
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        pending = null
        val error = data?.getStringExtra(ArMeasureActivity.ERROR)
        val corners = data?.getDoubleArrayExtra(ArMeasureActivity.CORNERS)
        when {
            error != null -> result.error(error, null, null)
            resultCode != Activity.RESULT_OK || corners == null -> result.success(null)
            else -> result.success(
                mapOf(
                    "schema" to "allure.capture",
                    "version" to 1,
                    "source" to "ar",
                    "device" to deviceName(),
                    "quality" to data.getStringExtra(ArMeasureActivity.QUALITY),
                    "corners" to corners.toList().chunked(2),
                    "distance" to data.number(ArMeasureActivity.DISTANCE),
                    "openings" to data.getDoubleArrayExtra(ArMeasureActivity.OPENINGS)
                        ?.toList().orEmpty().chunked(7).map {
                            mapOf(
                                "kind" to if (it[0] == 1.0) "window" else "door",
                                "a" to it.subList(1, 3).toList(),
                                "b" to it.subList(3, 5).toList(),
                                "sill" to it[5],
                                "height" to it[6],
                            )
                        },
                    "returnPoint" to
                        data.getDoubleArrayExtra(ArMeasureActivity.RETURN_POINT)?.toList(),
                    "height" to data.number(ArMeasureActivity.HEIGHT),
                ),
            )
        }
    }

    private fun Intent.number(key: String) =
        getDoubleExtra(key, Double.NaN).takeUnless { it.isNaN() }

    private fun deviceName() = "${Build.MANUFACTURER} ${Build.MODEL}"

    private companion object {
        const val CHANNEL = "ca.allureconstruction/scan"
        const val REQUEST = 4201
    }
}
