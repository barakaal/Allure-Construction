package ca.allureconstruction.allure_construction

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.sqrt

/** Point ou direction du monde AR, en mètres, y vers le haut. */
data class Vec(val x: Double, val y: Double, val z: Double) {
    operator fun plus(o: Vec) = Vec(x + o.x, y + o.y, z + o.z)
    operator fun minus(o: Vec) = Vec(x - o.x, y - o.y, z - o.z)
    operator fun times(k: Double) = Vec(x * k, y * k, z * k)
    fun dot(o: Vec) = x * o.x + y * o.y + z * o.z
    fun unit() = times(1 / sqrt(dot(this)))
    fun distance(o: Vec) = (this - o).let { sqrt(it.dot(it)) }
}

/** Rayon partant de la caméra; [direction] est unitaire. */
data class Ray(val origin: Vec, val direction: Vec) {
    /** Rencontre avec le plancher prolongé, devant la caméra, à portée utile. */
    fun atFloor(floorY: Double, reach: Double = 12.0): Vec? {
        if (direction.y > -0.05) return null
        val t = (floorY - origin.y) / direction.y
        return if (t in 0.1..reach) origin + direction * t else null
    }

    /** Écart horizontal entre le rayon et la verticale de [base]. */
    fun missOf(base: Vec): Double {
        val h = hypot(direction.x, direction.z)
        if (h < 0.1) return Double.MAX_VALUE
        return abs((base.x - origin.x) * direction.z - (base.z - origin.z) * direction.x) / h
    }

    /**
     * Hauteur, au-dessus de [base], du point de la verticale le plus proche du
     * rayon. Null si le rayon passe à plus de [miss] mètre de la verticale.
     */
    fun heightAbove(base: Vec, miss: Double = 0.25): Double? {
        val horizontal = direction.x * direction.x + direction.z * direction.z
        if (horizontal < 0.01) return null
        val dx = base.x - origin.x
        val dz = base.z - origin.z
        val t = (dx * direction.x + dz * direction.z) / horizontal
        if (t <= 0) return null
        val p = origin + direction * t
        if (hypot(p.x - base.x, p.z - base.z) > miss) return null
        return (p.y - base.y).takeIf { it > 0.5 }
    }
}

/** Plan horizontal vu : son niveau et l'aire, en mètres carrés, de son cadre. */
data class Level(val y: Double, val area: Double)

/**
 * Niveau du plancher parmi les plans vus : le plus étendu près du plus bas.
 * Un dessus de table est ainsi écarté dès que le plancher est aperçu. Null
 * tant qu'aucun plan assez grand n'est sous la caméra.
 */
fun floorLevel(levels: List<Level>, eyeY: Double): Double? {
    val seen = levels.filter { it.area >= 0.3 && eyeY - it.y > 0.5 }
    val lowest = seen.minOfOrNull { it.y } ?: return null
    return seen.filter { it.y - lowest < 0.12 }.maxByOrNull { it.area }?.y
}

/** Mur vu par la caméra : un de ses points et sa normale. */
data class Wall(val point: Vec, val normal: Vec)

/**
 * Coin formé au plancher par les deux murs vus dont la rencontre est la plus
 * proche de [aim]; null si aucune n'est à moins de [near] mètre.
 */
fun wallCorner(walls: List<Wall>, aim: Vec, near: Double = 0.2): Vec? {
    var best: Vec? = null
    for (i in walls.indices) {
        for (j in 0 until i) {
            val (p, n) = walls[i]
            val (q, m) = walls[j]
            // Murs presque parallèles : leur rencontre serait mal définie.
            val cross = n.x * m.z - n.z * m.x
            if (abs(cross) < 0.35) continue
            val a = n.x * p.x + n.z * p.z
            val b = m.x * q.x + m.z * q.z
            val hit = Vec((a * m.z - b * n.z) / cross, aim.y, (n.x * b - m.x * a) / cross)
            if (hit.distance(aim) < (best?.distance(aim) ?: near)) best = hit
        }
    }
    return best
}

/** Point visé sur le côté [side] : [along] depuis son premier coin, [up] du sol. */
data class SideHit(val side: Int, val along: Double, val up: Double)

/**
 * Premier côté de la pièce rencontré par [ray]. Les murs montent à la verticale
 * des coins relevés : une porte se vise sur ce plan, même si l'ouverture est
 * vide ou le mur trop uni pour être détecté.
 */
fun sideHit(corners: List<Vec>, ray: Ray, reach: Double = 12.0): SideHit? {
    var best: SideHit? = null
    var nearest = reach
    for (i in corners.indices) {
        val a = corners[i]
        val b = corners[(i + 1) % corners.size]
        val length = hypot(b.x - a.x, b.z - a.z)
        if (length < 0.05) continue
        val ux = (b.x - a.x) / length
        val uz = (b.z - a.z) / length
        val cross = ray.direction.x * uz - ray.direction.z * ux
        // Mur vu presque par la tranche : la visée serait mal définie.
        if (abs(cross) < 0.1) continue
        val t = ((a.x - ray.origin.x) * uz - (a.z - ray.origin.z) * ux) / cross
        if (t <= 0.1 || t >= nearest) continue
        val p = ray.origin + ray.direction * t
        val along = (p.x - a.x) * ux + (p.z - a.z) * uz
        if (along < 0 || along > length) continue
        nearest = t
        best = SideHit(i, along, p.y - a.y)
    }
    return best?.takeIf { it.up > -0.15 }
}

/** Point du monde correspondant à [hit] sur le contour [corners]. */
fun onSide(corners: List<Vec>, hit: SideHit): Vec {
    val a = corners[hit.side]
    val b = corners[(hit.side + 1) % corners.size]
    val length = hypot(b.x - a.x, b.z - a.z)
    val k = hit.along / length
    return Vec(a.x + (b.x - a.x) * k, a.y + hit.up, a.z + (b.z - a.z) * k)
}

/** Porte ou fenêtre donnée par deux coins opposés, sur un même côté. */
data class Hole(val window: Boolean, val from: SideHit, val to: SideHit) {
    val low get() = if (window) maxOf(0.0, minOf(from.up, to.up)) else 0.0
    val high get() = maxOf(from.up, to.up)
    val valid get() = from.side == to.side && abs(from.along - to.along) > 0.2 && high - low > 0.2
}

/** Angle en degrés, vu de dessus, entre [from]–[at] et [at]–[to]. */
fun cornerAngle(from: Vec, at: Vec, to: Vec): Double? {
    val ux = from.x - at.x
    val uz = from.z - at.z
    val vx = to.x - at.x
    val vz = to.z - at.z
    if (hypot(ux, uz) < 0.1 || hypot(vx, vz) < 0.1) return null
    return Math.toDegrees(abs(atan2(ux * vz - uz * vx, ux * vx + uz * vz)))
}

/**
 * Visée stabilisée : garde les derniers points visés et n'en rend la médiane
 * que lorsqu'ils se tiennent, pour qu'un tremblement ne déplace pas la mesure.
 */
class Steady(private val size: Int = 12) {
    private val points = ArrayDeque<Vec>()

    fun clear() = points.clear()

    fun add(p: Vec?) {
        if (p == null) return clear()
        points.addLast(p)
        if (points.size > size) points.removeFirst()
    }

    private fun median(of: (Vec) -> Double) = points.map(of).sorted().let {
        (it[(it.size - 1) / 2] + it[it.size / 2]) / 2
    }

    /** Médiane si tous les points gardés en sont à moins de [tolerance]. */
    fun value(tolerance: Double): Vec? {
        if (points.size < size) return null
        val m = Vec(median { it.x }, median { it.y }, median { it.z })
        return m.takeIf { points.all { p -> p.distance(m) <= tolerance } }
    }
}

/** Affichage en direct seulement; le moteur Dart refait ses propres arrondis. */
fun formatLength(metres: Double, imperial: Boolean): String {
    if (!imperial) return String.format(java.util.Locale.getDefault(), "%.2f m", metres)
    val halves = Math.round(abs(metres) / 0.0127)
    val feet = floor(halves / 24.0).toLong()
    val rest = halves - feet * 24
    return "$feet' ${rest / 2}${if (rest % 2 == 1L) " 1/2" else ""}\""
}
