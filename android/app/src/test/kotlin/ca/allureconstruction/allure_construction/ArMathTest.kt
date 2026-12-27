package ca.allureconstruction.allure_construction

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ArMathTest {
    private val eye = Vec(0.0, 1.5, 0.0)

    @Test
    fun floorPoint() {
        val p = Ray(eye, Vec(0.0, -1.5, -2.0).unit()).atFloor(0.0)!!
        assertEquals(-2.0, p.z, 1e-9)
        assertEquals(0.0, p.y, 1e-9)
        assertNull("vers le haut", Ray(eye, Vec(0.0, 1.0, -1.0).unit()).atFloor(0.0))
        assertNull("trop loin", Ray(eye, Vec(0.0, -0.06, -1.0).unit()).atFloor(0.0))
    }

    @Test
    fun ceilingHeight() {
        val corner = Vec(0.0, 0.0, -2.0)
        val h = Ray(eye, Vec(0.0, 0.94, -2.0).unit()).heightAbove(corner)!!
        assertEquals(2.44, h, 1e-9)
        assertNull("à côté du coin", Ray(eye, Vec(1.0, 0.94, -2.0).unit()).heightAbove(corner))
        assertNull("derrière", Ray(eye, Vec(0.0, 0.94, 2.0).unit()).heightAbove(corner))
    }

    @Test
    fun floorIsNotTheTable() {
        val table = Level(0.75, 2.0)
        assertEquals(0.75, floorLevel(listOf(table), 1.6)!!, 1e-9)
        assertEquals(0.01, floorLevel(listOf(table, Level(0.0, 0.4), Level(0.01, 3.0)), 1.6)!!, 1e-9)
        assertNull("trop petit", floorLevel(listOf(Level(0.0, 0.1)), 1.6))
        assertNull("plafond", floorLevel(listOf(Level(2.4, 5.0)), 1.6))
    }

    @Test
    fun cornerOfTwoWalls() {
        val back = Wall(Vec(1.0, 1.0, -3.0), Vec(0.0, 0.0, 1.0))
        val side = Wall(Vec(2.0, 1.2, -1.0), Vec(-1.0, 0.0, 0.0))
        val hit = wallCorner(listOf(back, side), Vec(1.9, 0.0, -2.9))!!
        assertEquals(2.0, hit.x, 1e-9)
        assertEquals(0.0, hit.y, 1e-9)
        assertEquals(-3.0, hit.z, 1e-9)
        assertNull("trop loin", wallCorner(listOf(back, side), Vec(1.0, 0.0, -2.0)))
        assertNull("parallèles", wallCorner(listOf(back, back), Vec(1.0, 0.0, -3.0)))
        // Mur oblique : aucun angle droit n'est supposé.
        val slant = Wall(Vec(2.0, 0.0, -3.0), Vec(-1.0, 0.0, 1.0).unit())
        val o = wallCorner(listOf(back, slant), Vec(2.05, 0.0, -3.05))!!
        assertEquals(2.0, o.x, 1e-9)
        assertEquals(-3.0, o.z, 1e-9)
    }

    @Test
    fun angles() {
        val o = Vec(0.0, 0.0, 0.0)
        assertEquals(90.0, cornerAngle(Vec(2.0, 0.0, 0.0), o, Vec(0.0, 0.0, 3.0))!!, 1e-9)
        assertEquals(135.0, cornerAngle(Vec(1.0, 0.0, 0.0), o, Vec(-1.0, 0.0, 1.0))!!, 1e-9)
        assertNull(cornerAngle(Vec(1.0, 0.0, 0.0), o, o))
    }

    @Test
    fun steadyAim() {
        val s = Steady(5)
        repeat(4) { s.add(Vec(1.0, 0.0, 2.0)) }
        assertNull("pas assez de points", s.value(0.02))
        s.add(Vec(1.01, 0.0, 2.0))
        assertEquals(1.0, s.value(0.02)!!.x, 1e-9)
        s.add(Vec(1.3, 0.0, 2.0))
        assertNull("la main bouge", s.value(0.02))
        repeat(5) { s.add(Vec(1.3, 0.0, 2.0)) }
        assertEquals(1.3, s.value(0.02)!!.x, 1e-9)
        s.add(null)
        assertNull("visée perdue", s.value(0.02))
    }

    @Test
    fun lengths() {
        assertEquals("12' 0\"", formatLength(3.6576, true))
        assertEquals("0' 11 1/2\"", formatLength(0.2921, true))
        assertEquals("1' 0\"", formatLength(0.3040, true))
    }
}
