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
import android.os.SystemClock
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowManager
import android.widget.Button
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.google.ar.core.Anchor
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Camera
import com.google.ar.core.Config
import com.google.ar.core.DepthPoint
import com.google.ar.core.Frame
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import java.util.concurrent.ConcurrentLinkedQueue
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.abs

/**
 * Mesure guidée ARCore : coins successifs au plancher, hauteur, retour au
 * premier coin, portes et fenêtres; ou simple distance entre deux points.
 * L'image reste sur l'appareil; seules des coordonnées sortent.
 *
 * Le plancher vu est prolongé jusqu'aux murs : un coin se vise sans attendre
 * que la caméra y ait détecté le sol. Chaque mesure est la médiane d'une visée
 * tenue immobile. Aucune précision n'est annoncée ni garantie.
 */
class ArMeasureActivity : Activity(), GLSurfaceView.Renderer {
    private lateinit var surface: GLSurfaceView
    private lateinit var guides: Overlay
    private lateinit var status: TextView
    private lateinit var add: Button
    private lateinit var undo: Button
    private lateinit var ceiling: Button
    private lateinit var loop: Button
    private lateinit var done: Button
    private lateinit var door: Button
    private lateinit var pane: Button
    private lateinit var labels: Map<String, String>
    private var imperial = true

    /** Distance entre deux points visés sur n'importe quelle surface vue. */
    private var twoPoints = false
    private var installRequested = false
    private var finished = false

    private var session: Session? = null
    private val background = CameraBackground()

    /** Gestes de l'utilisateur, exécutés sur le fil OpenGL. */
    private val actions = ConcurrentLinkedQueue<() -> Unit>()

    /** Ce que prend le grand bouton, selon ce qui est visé. */
    private enum class Shot { CORNER, LOOP, HEIGHT, HOLE }

    /** Aimant vers la rencontre des murs vus; l'utilisateur peut le couper. */
    @Volatile
    private var magnet = true

    // État réservé au fil OpenGL.
    private val anchors = mutableListOf<Anchor>()
    private var returnAnchor: Anchor? = null
    private var height: Double? = null
    private var interrupted = false

    /** Ouvertures relevées; [drawing] : genre de celle en cours, fenêtre ou non. */
    private val holes = mutableListOf<Hole>()
    private var drawing: Boolean? = null
    private var holeFrom: SideHit? = null

    private val aimed = Steady()
    private val raised = Steady()
    private var raisedOver = -1
    private var primary: Shot? = null

    /** Mesure demandée, prise dès que la visée se tient. */
    private var wanted: Shot? = null
    private var wantedAt = 0L
    private var notice = ""
    private var noticeUntil = 0L
    private var textureBound = false
    private var width = 1
    private var heightPx = 1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        @Suppress("DEPRECATION", "UNCHECKED_CAST")
        labels = intent.getSerializableExtra(LABELS) as? Map<String, String> ?: emptyMap()
        imperial = intent.getBooleanExtra(IMPERIAL, true)
        twoPoints = intent.getBooleanExtra(TWO_POINTS, false)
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
        guides = Overlay(this)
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
        add = button("addCorner") { actions += { primary?.let(::want) } }
        undo = button("undo") { actions += ::undoLast }
        ceiling = button("ceiling") { actions += { want(Shot.HEIGHT) } }
        loop = button("closeLoop") {
            // Près du coin 1, le grand bouton referme : celui-ci ajoute un coin.
            actions += { want(if (primary == Shot.LOOP) Shot.CORNER else Shot.LOOP) }
        }
        done = button("done") { actions += ::finishWithResult }
        door = button("door") { actions += { startHole(false) } }
        pane = button("window") { actions += { startHole(true) } }
        add.textSize = 18f
        add.minHeight = pad * 5
        val snap = CheckBox(this).apply {
            text = label("magnet")
            isChecked = magnet
            setTextColor(Color.WHITE)
            buttonTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            minHeight = pad * 4
            setOnCheckedChangeListener { _, on -> magnet = on }
        }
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
            if (twoPoints) {
                addView(row(undo))
            } else {
                addView(row(undo, ceiling, loop))
                addView(row(door, pane))
                addView(snap)
            }
            addView(row(close, done))
        }
        val root = FrameLayout(this).apply {
            addView(surface, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
            addView(guides, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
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
                            planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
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
            aimed.clear()
            raised.clear()
            wanted = null
            if (anchors.isNotEmpty()) interrupted = true
            val why = when (camera.trackingFailureReason) {
                TrackingFailureReason.INSUFFICIENT_LIGHT -> "tooDark"
                TrackingFailureReason.EXCESSIVE_MOTION -> "tooFast"
                TrackingFailureReason.INSUFFICIENT_FEATURES -> "tooPlain"
                else -> "searching"
            }
            show(UiState(label(why), corners = anchors.size))
            return
        }
        val aim = if (twoPoints) lookAnywhere(frame, camera) else look(camera)
        while (true) (actions.poll() ?: break)()
        take(aim)
        render(frame, camera, aim)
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

    private fun Pose.vec() = Vec(tx().toDouble(), ty().toDouble(), tz().toDouble())

    /** Ce que vise le réticule dans l'image courante. */
    private class Aim(
        val eye: Vec,
        val floorSeen: Boolean,
        /** Point du plancher sous le réticule, avant l'aimant. */
        val point: Vec?,
        val walls: List<Wall>,
        /** Coin dont la verticale est visée, et hauteur au-dessus de lui. */
        val over: Int,
        val rise: Double?,
        /** Point visé sur un mur relevé, pendant le relevé d'une ouverture. */
        val hit: SideHit? = null,
    ) {
        val corner = point?.let { wallCorner(walls, it) }
        val target = corner ?: point

        /** Le tremblement de la main porte d'autant plus loin que le point l'est. */
        fun tolerance(p: Vec) = 0.01 + 0.01 * eye.distance(p)
    }

    /** Deux points : première surface vue sous le réticule, plan ou relief. */
    private fun lookAnywhere(frame: Frame, camera: Camera): Aim {
        val hit = frame.hitTest(width / 2f, heightPx / 2f).firstOrNull {
            when (val on = it.trackable) {
                is Plane -> on.isPoseInPolygon(it.hitPose)
                is DepthPoint -> true
                else -> false
            }
        }
        val aim = Aim(camera.pose.vec(), hit != null, hit?.hitPose?.vec(), emptyList(), -1, null)
        aimed.add(aim.point)
        primary = if (aim.point != null && anchors.size < 2) Shot.CORNER else null
        return aim
    }

    /** Ouverture : le réticule se lit sur les murs déjà relevés. */
    private fun lookAtSides(camera: Camera): Aim {
        val corners = anchors.map { it.position() }
        val hit = ray(camera)?.let { sideHit(corners, it) }
        val point = hit?.let { onSide(corners, it) }
        val aim = Aim(camera.pose.vec(), true, point, emptyList(), -1, null, hit)
        aimed.add(point)
        primary = if (hit != null) Shot.HOLE else null
        return aim
    }

    private fun look(camera: Camera): Aim {
        if (drawing != null) return lookAtSides(camera)
        val eye = camera.pose.vec()
        val ray = ray(camera)
        val planes = session?.getAllTrackables(Plane::class.java).orEmpty().filter {
            it.trackingState == TrackingState.TRACKING && it.subsumedBy == null
        }
        // Le premier coin fixe le niveau : les suivants y restent.
        val floor = anchors.firstOrNull()?.position()?.y ?: floorLevel(
            planes.filter { it.type == Plane.Type.HORIZONTAL_UPWARD_FACING }
                .map { Level(it.centerPose.ty().toDouble(), (it.extentX * it.extentZ).toDouble()) },
            eye.y,
        )
        val point = floor?.let { ray?.atFloor(it) }
        val walls = if (!magnet || point == null) {
            emptyList()
        } else {
            planes.filter { it.type == Plane.Type.VERTICAL && it.extentX * it.extentZ > 0.25f }.map {
                val n = it.centerPose.yAxis
                Wall(it.centerPose.vec(), Vec(n[0].toDouble(), 0.0, n[2].toDouble()).unit())
            }
        }
        // Hauteur : la verticale du coin que le rayon frôle de plus près.
        val up = if (ray != null && ray.direction.y > 0) {
            anchors.indices.mapNotNull { i ->
                val base = anchors[i].position()
                ray.heightAbove(base)?.let { Triple(i, it, ray.missOf(base)) }
            }.minByOrNull { it.third }
        } else {
            null
        }
        val aim = Aim(eye, floor != null, point, walls, up?.first ?: -1, up?.second)
        aimed.add(point)
        if (aim.over != raisedOver) raised.clear()
        raisedOver = aim.over
        raised.add(aim.rise?.let { Vec(0.0, it, 0.0) })
        primary = when {
            aim.rise != null -> Shot.HEIGHT
            returnAnchor != null || aim.target == null -> null
            anchors.size >= 3 && aim.target.distance(anchors[0].position()) < NEAR_FIRST -> Shot.LOOP
            else -> Shot.CORNER
        }
        return aim
    }

    private fun say(key: String) {
        notice = label(key)
        noticeUntil = SystemClock.uptimeMillis() + 3000
    }

    private fun want(shot: Shot) {
        noticeUntil = 0
        wanted = shot
        wantedAt = SystemClock.uptimeMillis()
    }

    /** Prend la mesure demandée dès que la visée se tient, sinon dit pourquoi. */
    private fun take(aim: Aim) {
        val shot = wanted ?: return
        val taken = if (shot == Shot.HEIGHT) {
            if (aim.rise == null) {
                wanted = null
                return say("aimCeiling")
            }
            val base = anchors[aim.over].position()
            raised.value(aim.tolerance(base))?.let {
                height = it.y
                true
            }
        } else {
            if (aim.point == null) {
                wanted = null
                return say(
                    when {
                        twoPoints -> "aimPoint"
                        shot == Shot.HOLE -> "aimWall"
                        aim.floorSeen -> "aimFloor"
                        else -> "scanFloor"
                    },
                )
            }
            aimed.value(aim.tolerance(aim.point))?.let {
                if (shot == Shot.HOLE) {
                    hole(aim, it)
                } else {
                    corner(shot, wallCorner(aim.walls, it) ?: it)
                }
            }
        }
        if (taken == null) {
            if (SystemClock.uptimeMillis() - wantedAt > 3000) {
                wanted = null
                say("unstable")
            }
            return
        }
        wanted = null
        if (taken) {
            runOnUiThread { guides.performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK) }
        }
    }

    /** Seulement une fois le contour refermé : ses côtés ne bougent plus. */
    private fun startHole(window: Boolean) {
        if (returnAnchor == null) return say("closeFirst")
        wanted = null
        holeFrom = null
        aimed.clear()
        drawing = if (drawing == window) null else window
    }

    /** Coin bas de l'ouverture, puis coin haut opposé. */
    private fun hole(aim: Aim, p: Vec): Boolean {
        val window = drawing ?: return false
        // Point stabilisé, relu sur les murs depuis l'œil.
        val hit = sideHit(anchors.map { it.position() }, Ray(aim.eye, (p - aim.eye).unit())) ?: return false
        aimed.clear()
        val from = holeFrom
        if (from == null) {
            holeFrom = hit
            return true
        }
        val made = Hole(window, from, hit)
        if (!made.valid) {
            say("badOpening")
            return false
        }
        holes += made
        holeFrom = null
        drawing = null
        return true
    }

    private fun corner(shot: Shot, p: Vec): Boolean {
        if (twoPoints && anchors.size >= 2) return false
        if (returnAnchor != null) return false
        if (shot == Shot.CORNER && anchors.any { it.position().distance(p) < 0.08 }) {
            say("tooClose")
            return false
        }
        if (shot == Shot.LOOP && anchors.size < 3) return false
        val a = session?.createAnchor(Pose.makeTranslation(p.x.toFloat(), p.y.toFloat(), p.z.toFloat()))
            ?: return false
        if (shot == Shot.LOOP) returnAnchor = a else anchors += a
        return true
    }

    private fun undoLast() {
        wanted = null
        if (holeFrom != null) {
            holeFrom = null
            return
        }
        if (drawing != null) {
            drawing = null
            return
        }
        if (holes.removeLastOrNull() != null) return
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
        if (anchors.size < if (twoPoints) 2 else 3) return
        // Repère du plan : x vers la droite, y opposé à l'axe z du monde AR.
        fun plan(a: Anchor) = a.position().let { listOf(it.x, -it.z) }
        val data = Intent()
            .putExtra(CORNERS, anchors.flatMap(::plan).toDoubleArray())
            .putExtra(QUALITY, if (interrupted) "limited" else "normal")
        returnAnchor?.let { data.putExtra(RETURN_POINT, plan(it).toDoubleArray()) }
        height?.let { data.putExtra(HEIGHT, it) }
        if (twoPoints) {
            data.putExtra(DISTANCE, anchors[0].position().distance(anchors[1].position()))
        }
        val corners = anchors.map { it.position() }
        data.putExtra(
            OPENINGS,
            holes.flatMap { h ->
                val a = onSide(corners, h.from)
                val b = onSide(corners, h.to)
                listOf(if (h.window) 1.0 else 0.0, a.x, -a.z, b.x, -b.z, h.low, h.high - h.low)
            }.toDoubleArray(),
        )
        runOnUiThread {
            if (finished) return@runOnUiThread
            finished = true
            setResult(RESULT_OK, data)
            finish()
        }
    }

    private fun render(frame: Frame, camera: Camera, aim: Aim) {
        val m = matrix(camera)
        fun project(p: Vec): PointF? {
            val out = FloatArray(4)
            Matrix.multiplyMV(out, 0, m, 0, floatArrayOf(p.x.toFloat(), p.y.toFloat(), p.z.toFloat(), 1f), 0)
            if (out[3] <= 0.05f) return null
            return PointF((out[0] / out[3] + 1) / 2 * width, (1 - out[1] / out[3]) / 2 * heightPx)
        }
        val points = anchors.map { it.position() }
        val back = returnAnchor?.position()
        val live = when {
            drawing != null || aim.rise != null || back != null -> null
            twoPoints && points.size >= 2 -> null
            else -> aim.target
        }
        val path = points + listOfNotNull(back ?: live)
        val segments = path.zipWithNext { a, b ->
            Segment(project(a), project(b), formatLength(a.distance(b), imperial))
        }.toMutableList()
        if (aim.rise != null) {
            val base = points[aim.over]
            val top = Vec(base.x, base.y + aim.rise, base.z)
            segments += Segment(project(base), project(top), formatLength(aim.rise, imperial))
        }
        fun outline(h: Hole) {
            val a = h.from.copy(up = h.low)
            val b = h.to.copy(up = h.low)
            val ring = listOf(a, b, b.copy(up = h.high), a.copy(up = h.high))
                .map { project(onSide(points, it)) }
            val width = formatLength(abs(h.to.along - h.from.along), imperial)
            val tall = formatLength(h.high - h.low, imperial)
            for (i in ring.indices) {
                segments += Segment(ring[i], ring[(i + 1) % 4], if (i == 0) width else if (i == 1) tall else "")
            }
        }
        holes.forEach(::outline)
        val first = holeFrom
        if (first != null && aim.hit?.side == first.side) outline(Hole(drawing == true, first, aim.hit))
        val angles = path.indices.map { i ->
            if (i == 0 || i == path.lastIndex) null else cornerAngle(path[i - 1], path[i], path[i + 1])
        }
        val now = SystemClock.uptimeMillis()
        val hint = when {
            now < noticeUntil -> notice
            wanted != null -> label("holdStill")
            drawing != null -> label(if (aim.hit == null) "aimWall" else if (first == null) "openingLow" else "openingHigh")
            twoPoints && points.size >= 2 -> label("done")
            twoPoints && aim.point == null -> label("aimPoint")
            twoPoints -> label(if (points.isEmpty()) "firstPoint" else "secondPoint")
            !aim.floorSeen -> label("scanFloor")
            aim.rise != null -> label("ceilingReady")
            live != null && aim.eye.distance(live) > FAR -> label("tooFar")
            points.isEmpty() -> label("aimFloor")
            points.size < 3 -> label("aimNext")
            back == null -> label("closure")
            height == null -> label("aimCeiling")
            holes.isEmpty() -> label("addOpenings")
            else -> label("done")
        }
        val measured = height?.let { "\n" + label("height") + formatLength(it, imperial) } ?: ""
        val steady = when {
            aim.rise != null -> raised.value(aim.tolerance(points[aim.over])) != null
            aim.point != null -> aimed.value(aim.tolerance(aim.point)) != null
            else -> false
        }
        // Loupe : le coin visé, agrandi, à côté du réticule.
        val density = resources.displayMetrics.density
        val side = LOUPE * density
        val loupe = if (live == null && aim.rise == null && aim.hit == null) {
            null
        } else {
            PointF(width - side / 2 - 12 * density, heightPx / 2f - 40 * density - side / 2)
        }
        loupe?.let {
            background.magnify(
                frame, width, heightPx, it.x.toInt(), (heightPx - it.y).toInt(), side.toInt(), 3f,
            )
        }
        show(
            UiState(
                hint + measured,
                corners = points.size,
                enough = points.size >= if (twoPoints) 2 else 3,
                drawing = drawing,
                closed = back != null,
                shot = primary,
                tracking = true,
                steady = steady,
                snapped = if (live != null) aim.corner?.let(::project) else null,
                loupe = loupe,
                points = points.map(::project),
                angles = angles.map { it?.let { a -> "${Math.round(a)}°" } },
                segments = segments,
            ),
        )
    }

    // ---- Affichage (fil principal)

    private class Segment(val from: PointF?, val to: PointF?, val text: String)

    private class UiState(
        val message: String,
        val corners: Int = 0,
        val enough: Boolean = false,
        /** Ouverture en cours : fenêtre, porte ou aucune. */
        val drawing: Boolean? = null,
        val closed: Boolean = false,
        val shot: Shot? = null,
        val tracking: Boolean = false,
        /** La main se tient : la mesure peut être prise tout de suite. */
        val steady: Boolean = false,
        val snapped: PointF? = null,
        val loupe: PointF? = null,
        val points: List<PointF?> = emptyList(),
        val angles: List<String?> = emptyList(),
        val segments: List<Segment> = emptyList(),
    )

    private fun Button.name(key: String) = label(key).let { if (text.toString() != it) text = it }

    private fun show(state: UiState) = runOnUiThread {
        // Ne réécrire que les changements : le lecteur d'écran annonce ce texte.
        if (status.text.toString() != state.message) status.text = state.message
        add.name(
            when (state.shot) {
                Shot.HEIGHT -> "takeHeight"
                Shot.LOOP -> "closeLoop"
                Shot.HOLE -> "takePoint"
                else -> if (twoPoints) "takePoint" else "addCorner"
            },
        )
        loop.name(if (state.shot == Shot.LOOP) "addCorner" else "closeLoop")
        add.isEnabled = state.shot != null
        undo.isEnabled = state.corners > 0
        ceiling.isEnabled = state.tracking && state.corners > 0 && state.drawing == null
        door.isEnabled = state.tracking && state.closed && state.drawing != true
        pane.isEnabled = state.tracking && state.closed && state.drawing != false
        loop.isEnabled = state.tracking && !state.closed && state.corners >= 3
        done.isEnabled = state.tracking && state.enough && state.drawing == null
        guides.state = state
        guides.invalidate()
    }

    private inner class Overlay(context: Context) : View(context) {
        var state: UiState? = null
        private val density = resources.displayMetrics.density
        private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = AMBER
            strokeWidth = 4 * density
            style = Paint.Style.STROKE
        }
        private val hair = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            strokeWidth = 1.5f * density
            setShadowLayer(2 * density, 0f, 0f, Color.BLACK)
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
                s.angles.getOrNull(i)?.let { canvas.drawText(it, p.x, p.y + 26 * density, text) }
            }
            if (!s.tracking) return
            val x = width / 2f
            val y = height / 2f
            line.color = if (s.steady) GREEN else AMBER
            line.alpha = if (s.shot != null) 255 else 90
            canvas.drawCircle(x, y, 18 * density, line)
            cross(canvas, x, y, 9 * density)
            s.snapped?.let {
                canvas.drawCircle(it.x, it.y, 9 * density, line)
                canvas.drawText(label("cornerFound"), x, y + 46 * density, text)
            }
            s.loupe?.let {
                val r = LOUPE * density / 2
                canvas.drawRect(it.x - r, it.y - r, it.x + r, it.y + r, line)
                cross(canvas, it.x, it.y, 14 * density)
            }
            line.color = AMBER
            line.alpha = 255
        }

        private fun cross(canvas: Canvas, x: Float, y: Float, r: Float) {
            canvas.drawLine(x - r, y, x + r, y, hair)
            canvas.drawLine(x, y - r, x, y + r, hair)
        }
    }

    companion object {
        const val LABELS = "labels"
        const val IMPERIAL = "imperial"
        const val TWO_POINTS = "twoPoints"
        const val DISTANCE = "distance"

        /** Par ouverture : fenêtre (1) ou porte (0), ax, ay, bx, by, allège, hauteur. */
        const val OPENINGS = "openings"
        const val CORNERS = "corners"
        const val RETURN_POINT = "returnPoint"
        const val HEIGHT = "height"
        const val QUALITY = "quality"
        const val ERROR = "error"
        private const val PANEL = 0xCC16283B.toInt()
        private const val GREEN = 0xFF66E08A.toInt()

        /** À moins de cette distance du coin 1, en mètres, on propose de refermer. */
        private const val NEAR_FIRST = 0.35

        /** Au-delà, en mètres, on invite à s'approcher : choix d'usage. */
        private const val FAR = 4.0
        private const val LOUPE = 116
        private const val AMBER = 0xFFFFB347.toInt()
    }
}
