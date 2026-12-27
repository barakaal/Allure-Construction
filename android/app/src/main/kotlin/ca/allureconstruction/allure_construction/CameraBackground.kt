package ca.allureconstruction.allure_construction

import android.opengl.GLES11Ext
import android.opengl.GLES20
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/** Dessine l'image de la caméra ARCore en plein écran (OpenGL ES 2). */
class CameraBackground {
    var texture = 0
        private set
    private var program = 0
    private val screen = buffer(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
    private val image = buffer(FloatArray(8))

    fun create() {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        texture = ids[0]
        val target = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
        GLES20.glBindTexture(target, texture)
        for ((name, value) in listOf(
            GLES20.GL_TEXTURE_WRAP_S to GLES20.GL_CLAMP_TO_EDGE,
            GLES20.GL_TEXTURE_WRAP_T to GLES20.GL_CLAMP_TO_EDGE,
            GLES20.GL_TEXTURE_MIN_FILTER to GLES20.GL_LINEAR,
            GLES20.GL_TEXTURE_MAG_FILTER to GLES20.GL_LINEAR,
        )) {
            GLES20.glTexParameteri(target, name, value)
        }
        program = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, shader(GLES20.GL_VERTEX_SHADER, VERTEX))
            GLES20.glAttachShader(it, shader(GLES20.GL_FRAGMENT_SHADER, FRAGMENT))
            GLES20.glLinkProgram(it)
        }
    }

    fun draw(frame: Frame) {
        if (frame.timestamp == 0L) return
        screen.rewind()
        image.rewind()
        frame.transformCoordinates2d(
            Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
            screen,
            Coordinates2d.TEXTURE_NORMALIZED,
            image,
        )
        screen.rewind()
        image.rewind()
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, texture)
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "u_Texture"), 0)
        val position = GLES20.glGetAttribLocation(program, "a_Position")
        val uv = GLES20.glGetAttribLocation(program, "a_Uv")
        GLES20.glVertexAttribPointer(position, 2, GLES20.GL_FLOAT, false, 0, screen)
        GLES20.glVertexAttribPointer(uv, 2, GLES20.GL_FLOAT, false, 0, image)
        GLES20.glEnableVertexAttribArray(position)
        GLES20.glEnableVertexAttribArray(uv)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(position)
        GLES20.glDisableVertexAttribArray(uv)
    }

    /**
     * Loupe : redessine le centre de l'image, agrandi [zoom] fois, dans un
     * carré de côté [side] centré en ([x], [y]), en pixels depuis le bas.
     */
    fun magnify(frame: Frame, width: Int, height: Int, x: Int, y: Int, side: Int, zoom: Float) {
        val w = (width * zoom).toInt()
        val h = (height * zoom).toInt()
        GLES20.glEnable(GLES20.GL_SCISSOR_TEST)
        GLES20.glScissor(x - side / 2, y - side / 2, side, side)
        GLES20.glViewport(x - w / 2, y - h / 2, w, h)
        draw(frame)
        GLES20.glDisable(GLES20.GL_SCISSOR_TEST)
        GLES20.glViewport(0, 0, width, height)
    }

    private fun shader(type: Int, source: String) = GLES20.glCreateShader(type).also {
        GLES20.glShaderSource(it, source)
        GLES20.glCompileShader(it)
    }

    private companion object {
        fun buffer(values: FloatArray): FloatBuffer =
            ByteBuffer.allocateDirect(values.size * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .put(values)
                .apply { rewind() }

        const val VERTEX = """
            attribute vec4 a_Position;
            attribute vec2 a_Uv;
            varying vec2 v_Uv;
            void main() {
                gl_Position = a_Position;
                v_Uv = a_Uv;
            }
        """
        const val FRAGMENT = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            uniform samplerExternalOES u_Texture;
            varying vec2 v_Uv;
            void main() {
                gl_FragColor = texture2D(u_Texture, v_Uv);
            }
        """
    }
}
