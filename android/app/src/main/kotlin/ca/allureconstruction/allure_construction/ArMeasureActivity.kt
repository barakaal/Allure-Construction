package ca.allureconstruction.allure_construction

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PointF
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.google.ar.core.Anchor
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Camera
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import java.util.concurrent.ConcurrentLinkedQueue
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

/**
 * Mesure guidée ARCore : coins successifs au plancher, hauteur et retour au
 * premier coin. L'image reste sur l'appareil; seules des coordonnées sortent.
 * Aucune précision n'est annoncée ni garantie.
 */
class ArMeasureActivity : Activity(), GLSurfaceView.Renderer {
    private lateinit var surface: GLSurfaceView
    private lateinit var overlay: Overlay
    private lateinit var status: TextView
    private lateinit var add: Button
    private lateinit var undo: Button
    private lateinit var ceiling: Button
    private lateinit var loop: Button
    private lateinit var done: Button
    private lateinit var labels: Map<String, String>
    private var imperial = true
    private var installRequested = false
    private var finished = false

    private var session: Session? = null
    private val background = CameraBackground()

    /** Gestes de l'utilisateur, exécutés sur le fil OpenGL avec l'image courante. */
    private val actions = ConcurrentLinkedQueue<(Frame) -> Unit>()

    // État réservé au fil OpenGL.
    private val anchors = mutableListOf<Anchor>()
    private var returnAnchor: Anchor? = null
    private var height: Double? = null
    private var interrupted = false
    private var textureBound = false
    private var width = 1
    private var heightPx = 1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        @Suppress("DEPRECATION", "UNCHECKED_CAST")
        labels = intent.getSerializableExtra(LABELS) as? Map<String, String> ?: emptyMap()
        imperial = intent.getBooleanExtra(IMPERIAL, true)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        buildUi()
    }

    private fun label(key: String) = labels[key] ?: key

    private fun buildUi() {
        val pad = (12 * resources.displayMetrics.density).toInt()
        surface = GLSurfaceView(this).apply {
            preserveEGLContextOnPause = true
            setEGLContextClientVersion(2)
            setEGLConfigChooser(8, 8, 8, 8, 16, 0)
            setRenderer(this@ArMeasureActivity)
        }
        overlay = Overlay(this)
        fun panelText(size: Float) = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = size
            setPadding(pad, pad / 2, pad, pad / 2)
        }
        status = panelText(16f).apply { accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        fun button(key: String, onTap: () -> Unit) = Button(this).apply {
            text = label(key)
            isAllCaps = false
            setOnClickListener { onTap() }
        }
        add = button("addCorner") { actions += ::addCorner }
        undo = button("undo") { actions += { _ -> undoLast() } }
        ceiling = button("ceiling") { actions += ::measureHeight }
        loop = button("closeLoop") { actions += ::closeLoop }
        done = button("done") { actions += { _ -> finishWithResult() } }
        val close = button("close") {
            setResult(RESULT_CANCELED)
            finish()
        }
        fun row(vararg views: View) = LinearLayout(this).apply {
            for (v in views) addView(v, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
        }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(PANEL)
            addView(status)
            addView(panelText(12f).apply { text = label("indicative") })
        }
        val bottom = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(PANEL)
            setPadding(pad, pad / 2, pad, pad / 2)
            addView(add, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
            addView(row(undo, ceiling, loop))
            addView(row(close, done))
        }
        val root = FrameLayout(this).apply {
            addView(surface, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
            addView(overlay, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
            addView(top, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.TOP))
            addView(bottom, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.BOTTOM))
            // Bords système : les panneaux évitent les barres et l'encoche.
            setOnApplyWindowInsetsListener { _, insets ->
                @Suppress("DEPRECATION")
                val (t, b) = insets.systemWindowInsetTop to insets.systemWindowInsetBottom
                top.setPadding(0, t, 0, 0)
                bottom.setPadding(pad, pad / 2, pad, pad / 2 + b)
                insets
            }
        }
        setContentView(root)
        show(UiState(label("searching")))
    }

    // ---- Cycle de vie

    override fun onResume() {
        super.onResume()
        if (finished) return
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 1)
            return
        }
        try {
            if (session == null) {
                val install = ArCoreApk.getInstance().requestInstall(this, !installRequested)
                if (install == ArCoreApk.InstallStatus.INSTALL_REQUESTED) {
                    installRequested = true
                    return
                }
                session = Session(this).also { s ->
                    s.configure(
                        Config(s).apply {
                            planeFindingMode = Config.PlaneFindingMode.HORIZONTAL
                            focusMode = Config.FocusMode.AUTO
                            updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                            if (s.isDepthModeSupported(Config.DepthMode.AUTOMATIC)) {
                                depthMode = Config.DepthMode.AUTOMATIC
                            }
                        },
                    )
                }
            }
            session?.resume()
            surface.onResume()
        } catch (e: Exception) {
            // Appareil incompatible, installation refusée ou caméra occupée :
            // l'application revient au relevé au ruban.
            fail("failed")
        }
    }

    override fun onPause() {
        super.onPause()
        surface.onPause()
        session?.pause()
    }

    override fun onDestroy() {
        session?.close()
        session = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        // Un tableau vide signale une demande interrompue : onResume la refera.
        if (results.isNotEmpty() && results[0] != PackageManager.PERMISSION_GRANTED) {
            fail("permission_denied")
        }
    }

    private fun fail(code: String) {
        if (finished) return
        finished = true
        setResult(RESULT_CANCELED, Intent().putExtra(ERROR, code))
        finish()
    }

    // ---- Rendu et mesure (fil OpenGL)

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        background.create()
        textureBound = false
    }

    override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) {
        width = w
        heightPx = h
        GLES20.glViewport(0, 0, w, h)
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
        val s = session ?: return
        val frame = try {
            if (!textureBound) {
                s.setCameraTextureName(background.texture)
                textureBound = true
            }
            @Suppress("DEPRECATION")
            s.setDisplayGeometry(windowManager.defaultDisplay.rotation, width, heightPx)
            s.update()
        } catch (e: Exception) {
            // Session en pause ou caméra momentanément indisponible.
            return
        }
        background.draw(frame)
        val camera = frame.camera
        if (camera.trackingState != TrackingState.TRACKING) {
            actions.clear()
            if (anchors.isNotEmpty()) interrupted = true
            show(UiState(label("searching"), corners = anchors.size))
            return
        }
        while (true) (actions.poll() ?: break)(frame)
        render(frame, camera)
    }

    private fun matrix(camera: Camera): FloatArray {
        val view = FloatArray(16)
        val projection = FloatArray(16)
        camera.getViewMatrix(view, 0)
        camera.getProjectionMatrix(projection, 0, 0.05f, 50f)
        return FloatArray(16).also { Matrix.multiplyMM(it, 0, projection, 0, view, 0) }
    }

    /** Rayon passant par le réticule, au centre de l'écran. */
    private fun ray(camera: Camera): Ray? {
        val inverse = FloatArray(16)
        if (!Matrix.invertM(inverse, 0, matrix(camera), 0)) return null
        fun at(depth: Float): Vec {
            val out = FloatArray(4)
            Matrix.multiplyMV(out, 0, inverse, 0, floatArrayOf(0f, 0f, depth, 1f), 0)
            val w = out[3].toDouble()
            return Vec(out[0] / w, out[1] / w, out[2] / w)
        }
        val near = at(-1f)
        return Ray(near, (at(1f) - near).unit())
    }

    private fun Anchor.position() = pose.let { Vec(it.tx().toDouble(), it.ty().toDouble(), it.tz().toDouble()) }

    /**
     * Point visé au plancher. Le premier coin exige un plan horizontal détecté;
     * les suivants utilisent ce même niveau, même derrière un meuble bas.
     */
    private fun target(frame: Frame): Vec? {
        val first = anchors.firstOrNull()
        if (first != null) return ray(frame.camera)?.atFloor(first.position().y)
        return frame.hitTest(width / 2f, heightPx / 2f).firstOrNull { hit ->
            val plane = hit.trackable as? Plane
            plane != null &&
                plane.type == Plane.Type.HORIZONTAL_UPWARD_FACING &&
                plane.isPoseInPolygon(hit.hitPose)
        }?.hitPose?.let { Vec(it.tx().toDouble(), it.ty().toDouble(), it.tz().toDouble()) }
    }

    private fun anchor(p: Vec): Anchor? =
        session?.createAnchor(Pose.makeTranslation(p.x.toFloat(), p.y.toFloat(), p.z.toFloat()))

    private fun addCorner(frame: Frame) {
        if (returnAnchor != null) return
        target(frame)?.let(::anchor)?.let { anchors += it }
    }

    private fun closeLoop(frame: Frame) {
        if (anchors.size < 3) return
        target(frame)?.let(::anchor)?.let {
            returnAnchor?.detach()
            returnAnchor = it
        }
    }

    private fun measureHeight(frame: Frame) {
        val base = anchors.lastOrNull()?.position() ?: return
        ray(frame.camera)?.heightAbove(base)?.let { height = it }
    }

    private fun undoLast() {
        val back = returnAnchor
        if (back != null) {
            back.detach()
            returnAnchor = null
        } else {
            anchors.removeLastOrNull()?.detach()
            if (anchors.isEmpty()) {
                height = null
                interrupted = false
            }
        }
    }

    private fun finishWithResult() {
        if (anchors.size < 3) return
        // Repère du plan : x vers la droite, y opposé à l'axe z du monde AR.
        fun plan(a: Anchor) = a.position().let { listOf(it.x, -it.z) }
        val data = Intent()
            .putExtra(CORNERS, anchors.flatMap(::plan).toDoubleArray())
            .putExtra(QUALITY, if (interrupted) "limited" else "normal")
        returnAnchor?.let { data.putExtra(RETURN_POINT, plan(it).toDoubleArray()) }
        height?.let { data.putExtra(HEIGHT, it) }
        runOnUiThread {
            if (finished) return@runOnUiThread
            finished = true
            setResult(RESULT_OK, data)
            finish()
        }
    }

    private fun render(frame: Frame, camera: Camera) {
        val m = matrix(camera)
        fun project(p: Vec): PointF? {
            val out = FloatArray(4)
            Matrix.multiplyMV(out, 0, m, 0, floatArrayOf(p.x.toFloat(), p.y.toFloat(), p.z.toFloat(), 1f), 0)
            if (out[3] <= 0.05f) return null
            return PointF((out[0] / out[3] + 1) / 2 * width, (1 - out[1] / out[3]) / 2 * heightPx)
        }
        val points = anchors.map { it.position() }
        val back = returnAnchor?.position()
        val aim = if (back == null) target(frame) else null
        val path = points + listOfNotNull(back ?: aim)
        val segments = path.zipWithNext { a, b ->
            val d = b - a
            Segment(project(a), project(b), formatLength(kotlin.math.sqrt(d.dot(d)), imperial))
        }
        val hint = when {
            points.isEmpty() -> label("aimFloor")
            points.size < 3 -> label("aimNext")
            back == null -> label("closure")
            height == null -> label("aimCeiling")
            else -> label("done")
        }
        val measured = height?.let { "\n" + label("height") + formatLength(it, imperial) } ?: ""
        show(
            UiState(
                hint + measured,
                corners = points.size,
                closed = back != null,
                aiming = aim != null,
                tracking = true,
                points = points.map(::project),
                segments = segments,
            ),
        )
    }

    // ---- Affichage (fil principal)

    private class Segment(val from: PointF?, val to: PointF?, val text: String)

    private class UiState(
        val message: String,
        val corners: Int = 0,
        val closed: Boolean = false,
        val aiming: Boolean = false,
        val tracking: Boolean = false,
        val points: List<PointF?> = emptyList(),
        val segments: List<Segment> = emptyList(),
    )

    private fun show(state: UiState) = runOnUiThread {
        // Ne réécrire que les changements : le lecteur d'écran annonce ce texte.
        if (status.text.toString() != state.message) status.text = state.message
        add.isEnabled = state.aiming && !state.closed
        undo.isEnabled = state.corners > 0
        ceiling.isEnabled = state.tracking && state.corners > 0
        loop.isEnabled = state.aiming && state.corners >= 3
        done.isEnabled = state.tracking && state.corners >= 3
        overlay.state = state
        overlay.invalidate()
    }

    private class Overlay(context: Context) : View(context) {
        var state: UiState? = null
        private val density = resources.displayMetrics.density
        private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = AMBER
            strokeWidth = 4 * density
            style = Paint.Style.STROKE
        }
        private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 18 * resources.displayMetrics.scaledDensity
            textAlign = Paint.Align.CENTER
            setShadowLayer(4 * density, 0f, 0f, Color.BLACK)
        }

        override fun onDraw(canvas: Canvas) {
            val s = state ?: return
            for (g in s.segments) {
                val a = g.from ?: continue
                val b = g.to ?: continue
                canvas.drawLine(a.x, a.y, b.x, b.y, line)
                canvas.drawText(g.text, (a.x + b.x) / 2, (a.y + b.y) / 2 - 10 * density, text)
            }
            for ((i, p) in s.points.withIndex()) {
                if (p == null) continue
                canvas.drawCircle(p.x, p.y, 7 * density, dot)
                canvas.drawText("${i + 1}", p.x, p.y - 14 * density, text)
            }
            if (!s.tracking) return
            val x = width / 2f
            val y = height / 2f
            line.alpha = if (s.aiming) 255 else 90
            canvas.drawCircle(x, y, 16 * density, line)
            canvas.drawCircle(x, y, 2 * density, dot)
            line.alpha = 255
        }
    }

    companion object {
        const val LABELS = "labels"
        const val IMPERIAL = "imperial"
        const val CORNERS = "corners"
        const val RETURN_POINT = "returnPoint"
        const val HEIGHT = "height"
        const val QUALITY = "quality"
        const val ERROR = "error"
        private const val PANEL = 0xCC16283B.toInt()
        private const val AMBER = 0xFFFFB347.toInt()
    }
}
