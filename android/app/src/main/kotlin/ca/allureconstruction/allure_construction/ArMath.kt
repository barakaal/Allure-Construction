package ca.allureconstruction.allure_construction

import kotlin.math.abs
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
}

/** Rayon partant de la caméra; [direction] est unitaire. */
data class Ray(val origin: Vec, val direction: Vec) {
    /** Rencontre avec le plancher prolongé, devant la caméra, à portée utile. */
    fun atFloor(floorY: Double, reach: Double = 12.0): Vec? {
        if (direction.y > -0.05) return null
        val t = (floorY - origin.y) / direction.y
        return if (t in 0.1..reach) origin + direction * t else null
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

/** Affichage en direct seulement; le moteur Dart refait ses propres arrondis. */
fun formatLength(metres: Double, imperial: Boolean): String {
    if (!imperial) return String.format(java.util.Locale.getDefault(), "%.2f m", metres)
    val halves = Math.round(abs(metres) / 0.0127)
    val feet = floor(halves / 24.0).toLong()
    val rest = halves - feet * 24
    return "$feet' ${rest / 2}${if (rest % 2 == 1L) " 1/2" else ""}\""
}
