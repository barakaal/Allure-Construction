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
    fun lengths() {
        assertEquals("12' 0\"", formatLength(3.6576, true))
        assertEquals("0' 11 1/2\"", formatLength(0.2921, true))
        assertEquals("1' 0\"", formatLength(0.3040, true))
    }
}
