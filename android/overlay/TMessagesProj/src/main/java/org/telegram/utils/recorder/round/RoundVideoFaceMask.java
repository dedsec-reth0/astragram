package org.telegram.utils.recorder.round;

import android.graphics.Bitmap;
import android.graphics.PointF;
import android.graphics.SurfaceTexture;
import android.opengl.EGL14;
import android.opengl.EGLConfig;
import android.opengl.EGLContext;
import android.opengl.EGLDisplay;
import android.opengl.EGLSurface;
import android.opengl.GLES11Ext;
import android.opengl.GLES20;
import android.opengl.Matrix;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.SystemClock;
import android.util.Size;
import android.view.Surface;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import com.google.android.gms.vision.Frame;
import com.google.android.gms.vision.face.Face;
import com.google.android.gms.vision.face.FaceDetector;
import com.google.android.gms.vision.face.Landmark;

import org.astragram.AstraStudio;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.UserConfig;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.ArrayList;

/**
 * AstraGram: a mask on the face in a round video (makeup, a hidden or blurred face, a meme face). Each camera frame is
 * drawn once more, with the mask, into a texture of its own which takes the camera texture's place, so the screen, the
 * file, the second camera's window and the camera switch all get the same picture. One per camera; GL thread only,
 * except the face search, which runs on its own thread a few times a second.
 */
public final class RoundVideoFaceMask {

    static final int NONE = 0, BEAUTY = 1, HIDE = 2, BLUR = 3, MEME = 4;

    private static final int MAX_FACES = 3;
    private static final int SEARCH_WIDTH = 320;
    private static final long SEARCH_INTERVAL_MS = 90;
    /** A face lost for a moment (a turned head, a hand) keeps its mask where it was. */
    private static final long KEEP_HIDDEN_MS = 1600, KEEP_MS = 500;
    private static final long FADE_MS = 160;

    /** A face in the upright picture: x in parts of its height, y from the bottom, both as the texture counts. */
    private static final class Spot {
        float cx, cy;       // between the eyes
        float rx, ry;       // the unit vector from the left eye of the picture to the right one
        float d;            // the eyes' distance, as it is face on
        float mx, my;       // the mouth
        float k;            // how far the mask has come in
        long seenMs;
        float[] target;     // cx, cy, rx, ry, d, mx, my

        void set(float[] t) {
            cx = t[0]; cy = t[1]; rx = t[2]; ry = t[3]; d = t[4]; mx = t[5]; my = t[6];
        }

        void follow(float a) {
            cx += (target[0] - cx) * a;
            cy += (target[1] - cy) * a;
            rx += (target[2] - rx) * a;
            ry += (target[3] - ry) * a;
            final float l = (float) Math.sqrt(rx * rx + ry * ry);
            if (l > 0.001f) {
                rx /= l;
                ry /= l;
            }
            d += (target[4] - d) * a;
            mx += (target[5] - mx) * a;
            my += (target[6] - my) * a;
        }
    }

    private static final String VERTEX =
            "attribute vec4 aPosition;\n" +
            "varying highp vec2 vRaw;\n" +
            "void main() {\n" +
            "    vRaw = aPosition.xy * 0.5 + 0.5;\n" +
            "    gl_Position = aPosition;\n" +
            "}\n";

    private static final String FRAGMENT =
            "#extension GL_OES_EGL_image_external : require\n" +
            "#ifdef GL_FRAGMENT_PRECISION_HIGH\n" +
            "precision highp float;\n" +
            "#else\n" +
            "precision mediump float;\n" +
            "#endif\n" +
            "varying highp vec2 vRaw;\n" +
            "uniform samplerExternalOES uCamera;\n" +
            "uniform mat4 uMatrix, uInverse;\n" +
            "uniform float uAspect;\n" +
            "uniform int uMode, uFaces;\n" +
            "uniform float uWhole;\n" +
            "uniform vec4 uEyes[" + MAX_FACES + "];\n" +  // the middle of the eyes, the unit vector along them
            "uniform vec4 uMouth[" + MAX_FACES + "];\n" + // the mouth, the eyes' distance, the mask's strength
            "vec3 at(vec2 p) {\n" +
            "    return texture2D(uCamera, (uMatrix * vec4(p.x / uAspect, p.y, 0.0, 1.0)).xy).rgb;\n" +
            "}\n" +
            "float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }\n" +
            "vec3 blurred(vec2 p, float r) {\n" +
            "    vec3 sum = at(p);\n" +
            "    float weight = 1.0;\n" +
            "    for (int i = 1; i < 40; i++) {\n" +
            "        float k = sqrt(float(i) / 40.0);\n" +
            "        float a = float(i) * 2.39996323;\n" +
            "        float w = exp(-2.2 * k * k);\n" +
            "        sum += at(p + vec2(cos(a), sin(a)) * k * r) * w;\n" +
            "        weight += w;\n" +
            "    }\n" +
            "    return sum / weight;\n" +
            "}\n" +
            "vec3 blocks(vec2 p, vec2 origin, vec2 x, vec2 y, float cell, out vec2 center) {\n" +
            "    vec2 q = p - origin;\n" +
            "    vec2 l = (floor(vec2(dot(q, x), dot(q, y)) / cell) + 0.5) * cell;\n" +
            "    center = l;\n" +
            "    vec2 c = origin + x * l.x + y * l.y;\n" +
            "    float s = cell * 0.25;\n" +
            "    return (at(c + vec2(s, s)) + at(c + vec2(-s, s)) + at(c + vec2(s, -s)) + at(c + vec2(-s, -s))) * 0.25;\n" +
            "}\n" +
            "vec2 bulge(vec2 p, vec2 b, float r, float amount) {\n" +
            "    vec2 v = p - b;\n" +
            "    float k = dot(v, v) / (r * r);\n" +
            "    if (k >= 1.0) return p;\n" +
            "    float s = 1.0 - k;\n" +
            "    return b + v * (1.0 - amount * s * s);\n" +
            "}\n" +
            "vec3 makeup(vec3 color, vec2 p, vec2 q, float d, vec2 mouth, float mask) {\n" +
            // the skin: blotches and the shadows of fine lines go, the edges stay
            "    vec3 sum = color;\n" +
            "    float weight = 1.0;\n" +
            "    for (int i = 0; i < 16; i++) {\n" +
            "        float k = i < 8 ? 0.055 : 0.11;\n" +
            "        float a = float(i) * 0.78539816 + (i < 8 ? 0.0 : 0.39269908);\n" +
            "        vec3 c = at(p + vec2(cos(a), sin(a)) * k * d);\n" +
            "        float e = luma(c) - luma(color);\n" +
            "        float w = exp(-e * e * 130.0);\n" +
            "        sum += c * w;\n" +
            "        weight += w;\n" +
            "    }\n" +
            "    vec3 smoothed = sum / weight;\n" +
            "    vec2 eye = vec2(abs(q.x) - 0.5 * d, q.y) / d;\n" +
            "    vec2 lip = (q - mouth) / d;\n" +
            "    float eyes = 1.0 - smoothstep(0.7, 1.0, length(eye / vec2(0.36, 0.26)));\n" +
            "    float lips = 1.0 - smoothstep(0.55, 1.0, length(lip / vec2(0.52, 0.24)));\n" +
            "    vec3 skin = mix(color, smoothed, 0.8 * (1.0 - eyes) * (1.0 - lips * 0.8));\n" +
            "    skin = mix(skin, pow(skin, vec3(0.9)), 0.7 * (1.0 - eyes) * (1.0 - lips));\n" +
            "    float cheeks = 1.0 - smoothstep(0.0, 1.0, length((vec2(abs(q.x) - 0.66 * d, q.y + 0.62 * d) / d) / vec2(0.42, 0.34)));\n" +
            "    skin = mix(skin, skin * vec3(1.06, 0.80, 0.84), 0.55 * cheeks);\n" +
            // the lips are where the picture is redder than the skin around the mouth
            "    float red = smoothstep(0.02, 0.14, (color.r - color.g) / max(0.15, color.r) - 0.16);\n" +
            "    skin = mix(skin, skin * vec3(1.02, 0.62, 0.70) + vec3(0.03, 0.0, 0.01), 0.75 * lips * red);\n" +
            // the line of the lashes
            "    float lash = 1.0 - smoothstep(0.0, 1.0, abs(eye.y - 0.11 + eye.x * eye.x * 0.9) / 0.05);\n" +
            "    lash *= 1.0 - smoothstep(0.18, 0.27, abs(eye.x));\n" +
            "    skin *= 1.0 - 0.35 * lash;\n" +
            "    return mix(color, clamp(skin, 0.0, 1.0), mask);\n" +
            "}\n" +
            "void main() {\n" +
            "    vec2 p = (uInverse * vec4(vRaw, 0.0, 1.0)).xy * vec2(uAspect, 1.0);\n" +
            "    vec3 color = texture2D(uCamera, vRaw).rgb;\n" +
            "    vec2 cell;\n" +
            "    if (uWhole > 0.5) {\n" +
            "        color = uMode == " + BLUR + " ? blurred(p, 0.09) : blocks(p, vec2(0.5 * uAspect, 0.5), vec2(1.0, 0.0), vec2(0.0, 1.0), 0.07, cell);\n" +
            "        gl_FragColor = vec4(color, 1.0);\n" +
            "        return;\n" +
            "    }\n" +
            "    for (int i = 0; i < " + MAX_FACES + "; i++) {\n" +
            "        if (i >= uFaces) break;\n" +
            "        vec2 x = uEyes[i].zw, y = vec2(-x.y, x.x);\n" +
            "        float d = uMouth[i].z, k = uMouth[i].w;\n" +
            "        vec2 o = uEyes[i].xy, q0 = p - o;\n" +
            "        vec2 q = vec2(dot(q0, x), dot(q0, y));\n" +
            "        float e = length((q + vec2(0.0, 0.42 * d)) / vec2(1.45 * d, 1.95 * d));\n" +
            "        if (e > 1.25) continue;\n" +
            "        if (uMode == " + HIDE + ") {\n" +
            "            vec3 b = blocks(p, o, x, y, 0.42 * d, cell);\n" +
            "            float inside = 1.0 - step(1.02, length((cell + vec2(0.0, 0.42 * d)) / vec2(1.45 * d, 1.95 * d)));\n" +
            "            color = mix(color, b, inside * k);\n" +
            "        } else if (uMode == " + BLUR + ") {\n" +
            "            color = mix(color, blurred(p, 0.95 * d), (1.0 - smoothstep(0.88, 1.15, e)) * k);\n" +
            "        } else if (uMode == " + MEME + ") {\n" +
            "            vec2 to = bulge(p, o + x * 0.5 * d, 0.62 * d, 0.62 * k);\n" +
            "            to = bulge(to, o - x * 0.5 * d, 0.62 * d, 0.62 * k);\n" +
            "            to = bulge(to, uMouth[i].xy, 0.78 * d, 0.66 * k);\n" +
            "            if (to != p) color = at(to);\n" +
            "        } else {\n" +
            "            vec2 m0 = uMouth[i].xy - o;\n" +
            "            color = makeup(color, p, q, d, vec2(dot(m0, x), dot(m0, y)), (1.0 - smoothstep(0.72, 1.0, e)) * k);\n" +
            "        }\n" +
            "    }\n" +
            "    gl_FragColor = vec4(color, 1.0);\n" +
            "}\n";

    private static final String SEARCH_VERTEX =
            "attribute vec4 aPosition;\n" +
            "uniform mat4 uMatrix;\n" +
            "uniform mat2 uTurn;\n" +
            "varying vec2 vTexture;\n" +
            "void main() {\n" +
            // the first row read back is the top of the picture
            "    vec2 t = uTurn * (aPosition.xy * vec2(0.5, -0.5)) + 0.5;\n" +
            "    vTexture = (uMatrix * vec4(t, 0.0, 1.0)).xy;\n" +
            "    gl_Position = aPosition;\n" +
            "}\n";

    private static final String SEARCH_FRAGMENT =
            "#extension GL_OES_EGL_image_external : require\n" +
            "precision mediump float;\n" +
            "varying vec2 vTexture;\n" +
            "uniform samplerExternalOES uCamera;\n" +
            "void main() {\n" +
            "    gl_FragColor = texture2D(uCamera, vTexture);\n" +
            "}\n";

    private final EGLDisplay display;
    private final EGLContext context;
    private final FloatBuffer quad;
    private final int program, searchProgram;
    private final int texture;
    private final SurfaceTexture surfaceTexture;
    private final Surface surface;
    private final EGLSurface eglSurface;
    private final float[] outMatrix = new float[16], inverse = new float[16], result = new float[16];
    private int width, height;

    private int searchTexture, searchFrameBuffer, searchWidth, searchHeight;
    private ByteBuffer pixels;
    private final HandlerThread searchThread;
    private final Handler searchHandler;
    private final Search search = new Search(); // search thread
    private long searchStartedMs;

    private final Object lock = new Object();
    private boolean searching;           // lock
    private ArrayList<float[]> found;    // lock: what the last search gave, not yet taken
    private int generation;              // lock: a search begun before a camera switch says nothing about the new camera
    private boolean released;            // lock

    private final ArrayList<Spot> spots = new ArrayList<>();
    private boolean searchedOnce;
    private long lastDrawMs;
    private int lastMode;

    private static RoundVideoFaceMask create(EGLDisplay display, EGLContext context, EGLConfig config, Size size) {
        return new RoundVideoFaceMask(display, context, config, size);
    }

    /** Null where the mask's texture cannot be made: the picture stays as the camera gives it. */
    @Nullable
    static RoundVideoFaceMask createOrNull(@NonNull EGLDisplay display, @NonNull EGLContext context, @NonNull EGLConfig config, @NonNull Size size) {
        try {
            return create(display, context, config, size);
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    private RoundVideoFaceMask(EGLDisplay display, EGLContext context, EGLConfig config, Size size) {
        this.display = display;
        this.context = context;
        quad = ByteBuffer.allocateDirect(8 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        quad.put(new float[]{-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f}).position(0);
        program = program(VERTEX, FRAGMENT);
        searchProgram = program(SEARCH_VERTEX, SEARCH_FRAGMENT);

        final int[] ids = new int[1];
        GLES20.glGenTextures(1, ids, 0);
        texture = ids[0];
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, texture);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
        surfaceTexture = new SurfaceTexture(texture);
        width = size.getWidth();
        height = size.getHeight();
        surfaceTexture.setDefaultBufferSize(width, height);
        surface = new Surface(surfaceTexture);
        eglSurface = EGL14.eglCreateWindowSurface(display, config, surface, new int[]{EGL14.EGL_NONE}, 0);
        if (eglSurface == EGL14.EGL_NO_SURFACE) {
            throw new IllegalStateException("no surface for the face mask: 0x" + Integer.toHexString(EGL14.eglGetError()));
        }
        searchThread = new HandlerThread("RoundVideoFaceSearch");
        searchThread.start();
        searchHandler = new Handler(searchThread.getLooper());
    }

    private static int program(String vertex, String fragment) {
        return RoundVideoOverlayRenderer.createProgram(
                RoundVideoOverlayRenderer.createShader(GLES20.GL_VERTEX_SHADER, vertex),
                RoundVideoOverlayRenderer.createShader(GLES20.GL_FRAGMENT_SHADER, fragment));
    }

    /** Another camera gives the frames now: its faces are not the last one's. */
    void onCameraChanged() {
        synchronized (lock) {
            generation++;
            found = null;
        }
        spots.clear();
        searchedOnce = false;
    }

    int textureId() {
        return texture;
    }

    /**
     * Draws {@code camera} with the mask into {@link #textureId()} and makes {@code matrix} the one to draw that with.
     * False: nothing was drawn. The caller makes its own surface current again.
     */
    boolean draw(int mode, int camera, @NonNull float[] matrix, @NonNull Size size, int displayRotation) {
        final long now = SystemClock.uptimeMillis();
        if (!Matrix.invertM(inverse, 0, matrix, 0)) return false;
        // the upright picture's sides in pixels: the matrix may turn the camera's picture
        final float pictureWidth = length(matrix[0] * size.getWidth(), matrix[1] * size.getHeight());
        final float pictureHeight = length(matrix[4] * size.getWidth(), matrix[5] * size.getHeight());
        if (pictureWidth < 1f || pictureHeight < 1f) return false;
        final float aspect = pictureWidth / pictureHeight;
        if (mode != lastMode) {
            lastMode = mode;
            for (Spot spot : spots) spot.k = Math.min(spot.k, mode == HIDE || mode == BLUR ? 1f : 0f);
        }
        takeFound(now, mode);
        move(now, mode);
        lastDrawMs = now;

        if (width != size.getWidth() || height != size.getHeight()) {
            width = size.getWidth();
            height = size.getHeight();
            surfaceTexture.setDefaultBufferSize(width, height);
        }
        if (!EGL14.eglMakeCurrent(display, eglSurface, eglSurface, context)) return false;
        search(now, camera, matrix, aspect, displayRotation);

        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0);
        // after a change of the size the first buffer may still be of the old one
        final int[] side = new int[2];
        EGL14.eglQuerySurface(display, eglSurface, EGL14.EGL_WIDTH, side, 0);
        EGL14.eglQuerySurface(display, eglSurface, EGL14.EGL_HEIGHT, side, 1);
        GLES20.glViewport(0, 0, side[0] > 0 ? side[0] : width, side[1] > 0 ? side[1] : height);
        GLES20.glDisable(GLES20.GL_BLEND);
        GLES20.glUseProgram(program);
        bindQuad(program);
        bindCamera(program, camera);
        GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(program, "uMatrix"), 1, false, matrix, 0);
        GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(program, "uInverse"), 1, false, inverse, 0);
        GLES20.glUniform1f(GLES20.glGetUniformLocation(program, "uAspect"), aspect);
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "uMode"), mode);
        // a face to hide is never shown, not even while it is looked for the first time
        final boolean whole = (mode == HIDE || mode == BLUR) && !searchedOnce;
        GLES20.glUniform1f(GLES20.glGetUniformLocation(program, "uWhole"), whole ? 1f : 0f);
        final float[] eyes = new float[MAX_FACES * 4], mouth = new float[MAX_FACES * 4];
        final int count = Math.min(MAX_FACES, spots.size());
        for (int i = 0; i < count; i++) {
            final Spot s = spots.get(i);
            eyes[i * 4] = s.cx;
            eyes[i * 4 + 1] = s.cy;
            eyes[i * 4 + 2] = s.rx;
            eyes[i * 4 + 3] = s.ry;
            mouth[i * 4] = s.mx;
            mouth[i * 4 + 1] = s.my;
            mouth[i * 4 + 2] = s.d;
            mouth[i * 4 + 3] = s.k;
        }
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "uFaces"), count);
        GLES20.glUniform4fv(GLES20.glGetUniformLocation(program, "uEyes"), MAX_FACES, eyes, 0);
        GLES20.glUniform4fv(GLES20.glGetUniformLocation(program, "uMouth"), MAX_FACES, mouth, 0);
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4);
        if (!EGL14.eglSwapBuffers(display, eglSurface)) return false;
        surfaceTexture.updateTexImage();
        surfaceTexture.getTransformMatrix(outMatrix);
        Matrix.multiplyMM(result, 0, outMatrix, 0, matrix, 0);
        System.arraycopy(result, 0, matrix, 0, 16);
        return true;
    }

    private static float length(float x, float y) {
        return (float) Math.sqrt(x * x + y * y);
    }

    private void bindQuad(int program) {
        final int position = GLES20.glGetAttribLocation(program, "aPosition");
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0);
        GLES20.glEnableVertexAttribArray(position);
        GLES20.glVertexAttribPointer(position, 2, GLES20.GL_FLOAT, false, 8, quad);
    }

    private void bindCamera(int program, int camera) {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, camera);
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "uCamera"), 0);
    }

    /** What the search gave moves the faces there are, each to the nearest one. */
    private void takeFound(long now, int mode) {
        final ArrayList<float[]> faces;
        synchronized (lock) {
            faces = found;
            found = null;
        }
        if (faces == null) return;
        searchedOnce = true;
        final ArrayList<Spot> left = new ArrayList<>(spots);
        for (float[] face : faces) {
            Spot nearest = null;
            float best = Float.MAX_VALUE;
            for (Spot spot : left) {
                final float distance = length(spot.cx - face[0], spot.cy - face[1]);
                if (distance < best && distance < 2.5f * Math.max(spot.d, face[4])) {
                    best = distance;
                    nearest = spot;
                }
            }
            if (nearest == null) {
                if (spots.size() >= MAX_FACES) continue;
                nearest = new Spot();
                nearest.set(face);
                if (mode == HIDE || mode == BLUR) nearest.k = 1f;
                spots.add(nearest);
            } else {
                left.remove(nearest);
            }
            nearest.target = face;
            nearest.seenMs = now;
        }
    }

    private void move(long now, int mode) {
        final float dt = lastDrawMs == 0 ? 16f : Math.min(100f, now - lastDrawMs);
        final boolean hides = mode == HIDE || mode == BLUR;
        for (int i = spots.size() - 1; i >= 0; i--) {
            final Spot spot = spots.get(i);
            spot.follow(1f - (float) Math.exp(-dt / 45f));
            final boolean kept = now - spot.seenMs < (hides ? KEEP_HIDDEN_MS : KEEP_MS);
            spot.k = Math.max(0f, Math.min(1f, spot.k + (kept ? dt : -dt) / FADE_MS));
            if (!kept && spot.k <= 0f) spots.remove(i);
        }
    }

    // The search

    private void search(long now, int camera, float[] matrix, float aspect, int displayRotation) {
        final int from;
        synchronized (lock) {
            if (searching || released || now - searchStartedMs < SEARCH_INTERVAL_MS) return;
            from = generation;
        }
        searchStartedMs = now;
        final int turn = ((displayRotation % 360) + 360) % 360;
        final boolean swapped = turn == 90 || turn == 270;
        // the face stands upright in the searched picture, however the device is held
        final float searchAspect = swapped ? 1f / aspect : aspect;
        final int w = SEARCH_WIDTH, h = Math.max(2, Math.round(SEARCH_WIDTH / searchAspect) & ~1);
        if (!prepareSearch(w, h)) return;
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, searchFrameBuffer);
        GLES20.glViewport(0, 0, w, h);
        GLES20.glDisable(GLES20.GL_BLEND);
        GLES20.glUseProgram(searchProgram);
        bindQuad(searchProgram);
        bindCamera(searchProgram, camera);
        final double angle = Math.toRadians(-turn);
        final float cos = Math.round(Math.cos(angle)), sin = Math.round(Math.sin(angle));
        GLES20.glUniformMatrix2fv(GLES20.glGetUniformLocation(searchProgram, "uTurn"), 1, false, new float[]{cos, sin, -sin, cos}, 0);
        GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(searchProgram, "uMatrix"), 1, false, matrix, 0);
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4);
        pixels.position(0);
        GLES20.glPixelStorei(GLES20.GL_PACK_ALIGNMENT, 4);
        GLES20.glReadPixels(0, 0, w, h, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels);
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0);
        final Bitmap bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        pixels.position(0);
        bitmap.copyPixelsFromBuffer(pixels);
        synchronized (lock) {
            searching = true;
        }
        searchHandler.post(() -> {
            ArrayList<float[]> faces = null;
            try {
                faces = find(bitmap);
                for (float[] face : faces) toPicture(face, w, h, aspect, cos, sin);
            } catch (Throwable e) {
                FileLog.e(e);
            }
            bitmap.recycle();
            synchronized (lock) {
                searching = false;
                if (faces != null && from == generation) found = faces;
            }
        });
    }

    private boolean prepareSearch(int w, int h) {
        if (searchFrameBuffer != 0 && searchWidth == w && searchHeight == h) return true;
        releaseSearch();
        final int[] ids = new int[1];
        GLES20.glGenTextures(1, ids, 0);
        searchTexture = ids[0];
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, searchTexture);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, h, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null);
        GLES20.glGenFramebuffers(1, ids, 0);
        searchFrameBuffer = ids[0];
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, searchFrameBuffer);
        GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, searchTexture, 0);
        final boolean complete = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER) == GLES20.GL_FRAMEBUFFER_COMPLETE;
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0);
        if (!complete) {
            releaseSearch();
            return false;
        }
        searchWidth = w;
        searchHeight = h;
        pixels = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder());
        return true;
    }

    private void releaseSearch() {
        if (searchFrameBuffer != 0) GLES20.glDeleteFramebuffers(1, new int[]{searchFrameBuffer}, 0);
        if (searchTexture != 0) GLES20.glDeleteTextures(1, new int[]{searchTexture}, 0);
        searchFrameBuffer = searchTexture = 0;
    }

    /** From the searched picture's pixels (y down) to the upright picture as the texture counts. */
    private static void toPicture(float[] f, int w, int h, float aspect, float cos, float sin) {
        final float[] eyes = point(f[0], f[1], w, h, aspect, cos, sin);
        final float[] side = point(f[0] + f[2] * f[4], f[1] + f[3] * f[4], w, h, aspect, cos, sin);
        final float[] mouth = point(f[5], f[6], w, h, aspect, cos, sin);
        final float dx = side[0] - eyes[0], dy = side[1] - eyes[1], d = Math.max(0.0001f, length(dx, dy));
        f[0] = eyes[0];
        f[1] = eyes[1];
        f[2] = dx / d;
        f[3] = dy / d;
        f[4] = d;
        f[5] = mouth[0];
        f[6] = mouth[1];
    }

    private static float[] point(float x, float y, int w, int h, float aspect, float cos, float sin) {
        final float a = x / w - 0.5f, b = 0.5f - y / h;
        return new float[]{(cos * a - sin * b + 0.5f) * aspect, sin * a + cos * b + 0.5f};
    }

    private ArrayList<float[]> find(Bitmap bitmap) {
        final ArrayList<float[]> faces = search.detect(bitmap);
        if (faces.isEmpty() && AstraStudio.isStudio(UserConfig.selectedAccount)) {
            // the emulator's camera has no faces: the invented account shows the masks on a made-up place
            final float d = bitmap.getWidth() * 0.17f, x = bitmap.getWidth() / 2f, y = bitmap.getHeight() * 0.45f;
            faces.add(new float[]{x, y, 1f, 0f, d, x, y + d * 1.1f});
        }
        return faces;
    }

    /** For the checks: what the search says about a picture from a file, in parts of its sides. */
    public static String searchFile(String path) {
        final Bitmap full = android.graphics.BitmapFactory.decodeFile(path);
        if (full == null) return "no picture";
        final int w = SEARCH_WIDTH, h = Math.round(w * full.getHeight() / (float) full.getWidth()) & ~1;
        final Bitmap bitmap = Bitmap.createScaledBitmap(full, w, h, true).copy(Bitmap.Config.ARGB_8888, false);
        final Search search = new Search();
        final long start = SystemClock.uptimeMillis();
        final StringBuilder text = new StringBuilder();
        try {
            final ArrayList<float[]> faces = search.detect(bitmap);
            text.append(search.google() ? "google" : "system").append(' ').append(faces.size());
            for (float[] f : faces) {
                text.append(String.format(java.util.Locale.US, " eyes %.2f,%.2f distance %.2f mouth %.2f,%.2f", f[0] / w, f[1] / h, f[4] / w, f[5] / w, f[6] / h));
            }
        } catch (Throwable e) {
            FileLog.e(e);
            text.append(e);
        }
        text.append(' ').append(SystemClock.uptimeMillis() - start).append(" ms");
        search.release();
        return text.toString();
    }

    /** The detectors, on one thread. */
    private static final class Search {
        private FaceDetector detector;
        private boolean detectorAsked;

        boolean google() {
            return detector != null && detector.isOperational();
        }

        void release() {
            if (detector != null) detector.release();
            detector = null;
        }

        /** Faces in the picture's pixels: the middle of the eyes, the vector along them, their distance, the mouth. */
        ArrayList<float[]> detect(Bitmap bitmap) {
            final ArrayList<float[]> faces = new ArrayList<>();
            if (!detectorAsked) {
                detectorAsked = true;
                try {
                    detector = new FaceDetector.Builder(ApplicationLoader.applicationContext)
                            .setMode(FaceDetector.FAST_MODE)
                            .setLandmarkType(FaceDetector.ALL_LANDMARKS)
                            .setTrackingEnabled(false)
                            .build();
                } catch (Throwable e) {
                    FileLog.e(e);
                }
            }
            if (google()) {
                final android.util.SparseArray<Face> result = detector.detect(new Frame.Builder().setBitmap(bitmap).build());
                for (int i = 0; i < result.size(); i++) faces.add(face(result.valueAt(i)));
                return faces;
            }
            // without Google's detector: the system's own, which gives the eyes only
            final Bitmap plain = bitmap.copy(Bitmap.Config.RGB_565, false);
            final android.media.FaceDetector.Face[] result = new android.media.FaceDetector.Face[MAX_FACES];
            final int count = new android.media.FaceDetector(plain.getWidth(), plain.getHeight(), MAX_FACES).findFaces(plain, result);
            plain.recycle();
            final PointF middle = new PointF();
            for (int i = 0; i < count; i++) {
                result[i].getMidPoint(middle);
                final float d = result[i].eyesDistance();
                faces.add(new float[]{middle.x, middle.y, 1f, 0f, d, middle.x, middle.y + d * 1.1f});
            }
            return faces;
        }

        private static float[] face(Face face) {
            PointF left = null, right = null, mouth = null, mouthLeft = null, mouthRight = null;
            for (Landmark landmark : face.getLandmarks()) {
                switch (landmark.getType()) {
                    case Landmark.LEFT_EYE: left = landmark.getPosition(); break;
                    case Landmark.RIGHT_EYE: right = landmark.getPosition(); break;
                    case Landmark.BOTTOM_MOUTH: mouth = landmark.getPosition(); break;
                    case Landmark.LEFT_MOUTH: mouthLeft = landmark.getPosition(); break;
                    case Landmark.RIGHT_MOUTH: mouthRight = landmark.getPosition(); break;
                }
            }
            if (mouthLeft != null && mouthRight != null) {
                mouth = new PointF((mouthLeft.x + mouthRight.x) / 2f, (mouthLeft.y + mouthRight.y) / 2f);
            }
            if (left == null || right == null) {
                // a face from the side: the box, as eyes stand in a face seen from the front
                final float x = face.getPosition().x + face.getWidth() / 2f, d = face.getWidth() * 0.4f;
                final float y = face.getPosition().y + face.getHeight() * 0.46f;
                return new float[]{x, y, 1f, 0f, d, mouth != null ? mouth.x : x, mouth != null ? mouth.y : y + d * 1.1f};
            }
            if (left.x > right.x) {
                final PointF t = left;
                left = right;
                right = t;
            }
            final float x = (left.x + right.x) / 2f, y = (left.y + right.y) / 2f;
            final float dx = right.x - left.x, dy = right.y - left.y, apart = Math.max(0.001f, length(dx, dy));
            // turned aside the eyes come together, the distance to the mouth does not
            final float d = mouth == null ? apart : Math.max(apart, length(mouth.x - x, mouth.y - y) * 0.85f);
            final float ux = dx / apart, uy = dy / apart;
            return new float[]{x, y, ux, uy, d, mouth != null ? mouth.x : x - uy * d * 1.1f, mouth != null ? mouth.y : y + ux * d * 1.1f};
        }
    }

    void release() {
        synchronized (lock) {
            released = true;
        }
        searchHandler.post(search::release);
        searchThread.quitSafely();
        releaseSearch();
        GLES20.glDeleteProgram(program);
        GLES20.glDeleteProgram(searchProgram);
        EGL14.eglDestroySurface(display, eglSurface);
        surface.release();
        surfaceTexture.release();
        GLES20.glDeleteTextures(1, new int[]{texture}, 0);
    }
}
