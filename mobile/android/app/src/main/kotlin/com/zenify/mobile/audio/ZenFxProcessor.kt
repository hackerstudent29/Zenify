package com.zenify.mobile.audio

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.*

/**
 * Real-time FX chain, the native twin of the web ZenAudioEngine:
 *   vocal isolator -> [reorderable: EQ, Filter, Warmth, Chorus, Echo, Reverb]
 *   -> stereo width -> 8D orbit -> compressor (night mode) -> soft clip
 * Runs inside ExoPlayer's AudioSink on 16-bit PCM, so it works with any
 * stream ExoPlayer can decode (Opus/WebM, AAC/M4A, MP3 ...).
 */
const val BANDS = 36
private const val BLOCK = 128
private const val TWO_PI = (2.0 * PI).toFloat()

class FxParams(
    val bypass: Boolean = false,
    val eq: FloatArray = FloatArray(3),
    val reverb: String = "none",
    val reverbAmount: Float = 0.4f,
    val echo: Float = 0f,
    val echoTime: Float = 0.32f,
    val chorus: Float = 0f,
    val filter: Float = 0f,
    val drive: Float = 0f,
    val width: Float = 1f,
    val night: Boolean = false,
    val vocalMode: String = "off",
    val vocalAmount: Float = 0.85f,
    val vocalFocus: Float = 0.5f,
    val chain: List<String> = listOf("eq", "filter", "drive", "chorus", "echo", "reverb"),
    val is8D: Boolean = false,
    val clockwise: Boolean = true,
    val speed8D: Float = 0.15f,
) {
    companion object {
        fun from(m: Map<String, Any?>): FxParams {
            fun f(k: String, d: Float) = (m[k] as? Number)?.toFloat() ?: d
            fun s(k: String, d: String) = (m[k] as? String) ?: d
            fun b(k: String, d: Boolean) = (m[k] as? Boolean) ?: d
            val eq = (m["eq"] as? List<*>)?.map { (it as? Number)?.toFloat() ?: 0f }
            val chain = (m["chain"] as? List<*>)?.mapNotNull { it as? String }
            return FxParams(
                bypass = b("bypass", false),
                eq = FloatArray(3) { eq?.getOrNull(it) ?: 0f },
                reverb = s("reverb", "none"),
                reverbAmount = f("reverbAmount", 0.4f),
                echo = f("echo", 0f),
                echoTime = f("echoTime", 0.32f),
                chorus = f("chorus", 0f),
                filter = f("filter", 0f),
                drive = f("drive", 0f),
                width = f("width", 1f),
                night = b("night", false),
                vocalMode = s("vocalMode", "off"),
                vocalAmount = f("vocalAmount", 0.85f),
                vocalFocus = f("vocalFocus", 0.5f),
                chain = if (chain.isNullOrEmpty()) listOf("eq", "filter", "drive", "chorus", "echo", "reverb") else chain,
                is8D = b("is8D", false),
                clockwise = s("direction8D", "clockwise") == "clockwise",
                speed8D = f("speed8D", 0.15f),
            )
        }
    }

    fun hasActiveEffects(): Boolean {
        if (bypass) return false
        if (is8D) return true
        if (night) return true
        if (vocalMode != "off" && vocalAmount > 0.01f) return true
        if (reverb != "none" && reverbAmount > 0.01f) return true
        if (echo > 0.01f) return true
        if (chorus > 0.01f) return true
        if (abs(filter) > 0.01f) return true
        if (drive > 0.01f) return true
        if (abs(width - 1f) > 0.02f) return true
        if (abs(eq[0]) > 0.05f || abs(eq[1]) > 0.05f || abs(eq[2]) > 0.05f) return true
        return false
    }
}

@UnstableApi
class ZenFxProcessor : BaseAudioProcessor() {
    @Volatile var params: FxParams = FxParams()
    @Volatile var bands: FloatArray = FloatArray(BANDS)
    @Volatile var loudnessDb: Double? = null
        private set
    @Volatile var isMono: Boolean = false
        private set
    @Volatile var hasSpectrumListener: Boolean = false

    private var engine: Engine? = null
    private var inCh = 2

    fun hasActiveProcessing(): Boolean {
        if (isMono) return true
        if (hasSpectrumListener) return true
        if (params.hasActiveEffects()) return true
        val lDb = loudnessDb
        if (lDb != null && abs(lDb) >= 0.25) return true
        return false
    }

    fun setLoudnessDb(db: Double?) {
        loudnessDb = db
        engine?.setLoudnessDb(db)
    }

    fun setMono(mono: Boolean) {
        isMono = mono
        engine?.setMono(mono)
    }

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT || inputAudioFormat.channelCount !in 1..2) {
            return AudioProcessor.AudioFormat.NOT_SET // leave unusual formats untouched
        }
        inCh = inputAudioFormat.channelCount
        engine = Engine(inputAudioFormat.sampleRate.toFloat()) { bands = it.copyOf() }.also {
            it.setLoudnessDb(loudnessDb)
            it.setMono(isMono)
        }
        return AudioProcessor.AudioFormat(inputAudioFormat.sampleRate, 2, C.ENCODING_PCM_16BIT)
    }

    override fun onFlush() {
        engine?.clear()
    }

    override fun onReset() {
        engine = null
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return

        val eng = engine
        // Ultra-low power zero-copy passthrough when no DSP audio effects are active
        if (eng == null || !hasActiveProcessing()) {
            val out = replaceOutputBuffer(remaining)
            out.put(inputBuffer)
            out.flip()
            return
        }

        val frames = remaining / (2 * inCh)
        val out = replaceOutputBuffer(frames * 4)
        eng.process(params, inputBuffer, inCh, frames, out, hasSpectrumListener)
        out.flip()
    }
}

// =============================================================================
// DSP building blocks
// =============================================================================
private const val LP = 0
private const val HP = 1
private const val BP = 2
private const val PEAK = 3
private const val LSHELF = 4
private const val HSHELF = 5

private fun dbToLin(db: Float) = 10f.pow(db / 20f)
private fun smooth(cur: Float, target: Float, k: Float) = cur + (target - cur) * k

private class Biquad {
    var b0 = 1f; var b1 = 0f; var b2 = 0f; var a1 = 0f; var a2 = 0f
    private var x1 = 0f; private var x2 = 0f; private var y1 = 0f; private var y2 = 0f

    fun run(x: Float): Float {
        val y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        val safeY = if (y.isNaN() || y.isInfinite()) 0f else y
        x2 = x1; x1 = x; y2 = y1; y1 = safeY
        return safeY
    }

    fun clear() { x1 = 0f; x2 = 0f; y1 = 0f; y2 = 0f }

    /** RBJ cookbook coefficients. */
    fun set(type: Int, fs: Float, f0: Float, q: Float, gainDb: Float = 0f) {
        val f = f0.coerceIn(10f, fs * 0.45f)
        val w0 = TWO_PI * f / fs
        val cw = cos(w0); val sw = sin(w0)
        val al = sw / (2f * q)
        val a = 10f.pow(gainDb / 40f)
        var n0 = 1f; var n1 = 0f; var n2 = 0f; var d0 = 1f; var d1 = 0f; var d2 = 0f
        when (type) {
            LP -> { n0 = (1f - cw) / 2f; n1 = 1f - cw; n2 = n0; d0 = 1f + al; d1 = -2f * cw; d2 = 1f - al }
            HP -> { n0 = (1f + cw) / 2f; n1 = -(1f + cw); n2 = n0; d0 = 1f + al; d1 = -2f * cw; d2 = 1f - al }
            BP -> { n0 = al; n1 = 0f; n2 = -al; d0 = 1f + al; d1 = -2f * cw; d2 = 1f - al }
            PEAK -> { n0 = 1f + al * a; n1 = -2f * cw; n2 = 1f - al * a; d0 = 1f + al / a; d1 = -2f * cw; d2 = 1f - al / a }
            LSHELF -> {
                val sa = sqrt(a) * sw / q
                n0 = a * ((a + 1f) - (a - 1f) * cw + sa)
                n1 = 2f * a * ((a - 1f) - (a + 1f) * cw)
                n2 = a * ((a + 1f) - (a - 1f) * cw - sa)
                d0 = (a + 1f) + (a - 1f) * cw + sa
                d1 = -2f * ((a - 1f) + (a + 1f) * cw)
                d2 = (a + 1f) + (a - 1f) * cw - sa
            }
            HSHELF -> {
                val sa = sqrt(a) * sw / q
                n0 = a * ((a + 1f) + (a - 1f) * cw + sa)
                n1 = -2f * a * ((a - 1f) + (a + 1f) * cw)
                n2 = a * ((a + 1f) + (a - 1f) * cw - sa)
                d0 = (a + 1f) - (a - 1f) * cw + sa
                d1 = 2f * ((a - 1f) - (a + 1f) * cw)
                d2 = (a + 1f) - (a - 1f) * cw - sa
            }
        }
        b0 = n0 / d0; b1 = n1 / d0; b2 = n2 / d0; a1 = d1 / d0; a2 = d2 / d0
    }
}

private class DelayLine(size: Int) {
    private val buf = FloatArray(size + 3)
    private var w = 0

    fun write(x: Float) { buf[w] = x; w++; if (w >= buf.size) w = 0 }

    /** [d] samples back from the most recent write (d >= 1). */
    fun read(d: Float): Float {
        val dd = d.coerceIn(1f, (buf.size - 3).toFloat())
        var rp = w - dd
        if (rp < 0f) rp += buf.size
        val i = rp.toInt()
        val fr = rp - i
        val a = buf[i % buf.size]
        val b = buf[(i + 1) % buf.size]
        return a + (b - a) * fr
    }

    fun clear() = buf.fill(0f)
}

private abstract class Mod {
    var active = false
    abstract fun update(p: FxParams, k: Float)
    abstract fun process(io: FloatArray)
    abstract fun clear()
}

private class EqMod(val fs: Float) : Mod() {
    private val g = FloatArray(3)
    private val bq = Array(3) { Array(2) { Biquad() } }
    private var trim = 1f

    override fun update(p: FxParams, k: Float) {
        var any = false
        for (i in 0..2) { g[i] = smooth(g[i], p.eq[i], k); if (abs(g[i]) > 0.02f) any = true }
        active = any
        if (!any) return
        for (c in 0..1) {
            bq[0][c].set(LSHELF, fs, 110f, 0.8f, g[0])
            bq[1][c].set(PEAK, fs, 1500f, 0.8f, g[1])
            bq[2][c].set(HSHELF, fs, 8000f, 0.8f, g[2])
        }
        val maxBoost = max(0f, max(g[0], max(g[1], g[2])))
        trim = if (maxBoost > 0.1f) dbToLin(-maxBoost * 0.25f) else 1f
    }

    override fun process(io: FloatArray) {
        for (c in 0..1) io[c] = bq[2][c].run(bq[1][c].run(bq[0][c].run(io[c]))) * trim
    }

    override fun clear() { bq.forEach { r -> r.forEach { it.clear() } } }
}

private class FilterMod(val fs: Float) : Mod() {
    private var v = 0f
    private val hp = Array(2) { Biquad() }
    private val lp = Array(2) { Biquad() }

    override fun update(p: FxParams, k: Float) {
        v = smooth(v, p.filter.coerceIn(-1f, 1f), k)
        active = abs(v) > 0.02f
        if (!active) return
        val lpF = 20000f * 0.0125f.pow(max(0f, -v))
        val hpF = 20f * 300f.pow(max(0f, v))
        for (c in 0..1) { hp[c].set(HP, fs, hpF, 0.707f); lp[c].set(LP, fs, lpF, 0.707f) }
    }

    override fun process(io: FloatArray) { for (c in 0..1) io[c] = lp[c].run(hp[c].run(io[c])) }
    override fun clear() { hp.forEach { it.clear() }; lp.forEach { it.clear() } }
}

private class DriveMod(val fs: Float) : Mod() {
    private var d = 0f
    private val tone = FloatArray(2)
    private val toneA = 1f - exp(-TWO_PI * 7500f / fs)
    private val tanhK = tanh(2.5f)

    override fun update(p: FxParams, k: Float) {
        d = smooth(d, p.drive.coerceIn(0f, 1f), k)
        active = d > 0.003f
    }

    override fun process(io: FloatArray) {
        val pre = 1f + 2f * d
        val wetG = d * 0.45f / sqrt(pre)
        val dryG = 1f - d * 0.30f
        for (c in 0..1) {
            val x = io[c]
            val sat = tanh(2.5f * x * pre) / tanhK
            tone[c] += toneA * (sat - tone[c])
            io[c] = x * dryG + tone[c] * wetG
        }
    }

    override fun clear() { tone.fill(0f) }
}

private class ChorusMod(val fs: Float) : Mod() {
    private val lines = arrayOf(DelayLine((fs * 0.06f).toInt()), DelayLine((fs * 0.06f).toInt()))
    private var amt = 0f
    private var pa = 0f
    private var pb = 0f

    override fun update(p: FxParams, k: Float) {
        amt = smooth(amt, p.chorus.coerceIn(0f, 1f), k)
        active = amt > 0.003f
    }

    override fun process(io: FloatArray) {
        val depth = 0.0012f + 0.0028f * amt
        pa += TWO_PI * 0.55f / fs; if (pa > TWO_PI) pa -= TWO_PI
        pb += TWO_PI * 0.73f / fs; if (pb > TWO_PI) pb -= TWO_PI
        lines[0].write(io[0]); lines[1].write(io[1])
        val dry = 1f - amt * 0.25f
        val wet = amt * 0.50f
        io[0] = io[0] * dry + lines[0].read((0.020f + depth * sin(pa)) * fs) * wet
        io[1] = io[1] * dry + lines[1].read((0.026f + depth * sin(pb)) * fs) * wet
    }

    override fun clear() { lines.forEach { it.clear() } }
}

private class EchoMod(val fs: Float) : Mod() {
    private val lines = arrayOf(DelayLine((fs * 1.6f).toInt()), DelayLine((fs * 1.6f).toInt()))
    private val tone = FloatArray(2)
    private val toneA = 1f - exp(-TWO_PI * 4200f / fs) // every repeat gets darker
    private var amt = 0f
    private var time = 0.32f
    private var tail = 0

    override fun update(p: FxParams, k: Float) {
        amt = smooth(amt, p.echo.coerceIn(0f, 1f), k)
        time = smooth(time, p.echoTime.coerceIn(0.06f, 1f), k * 0.5f)
        if (amt > 0.003f) tail = (fs * 4f).toInt() else if (tail > 0) tail -= BLOCK
        active = amt > 0.003f || tail > 0
    }

    override fun process(io: FloatArray) {
        val fb = 0.25f + 0.30f * amt
        val wet = amt * 0.45f
        val dry = 1f - amt * 0.20f
        val send = if (amt > 0.003f) 1f else 0f
        for (c in 0..1) {
            val d = lines[c].read(time * fs)
            tone[c] += toneA * (d - tone[c])
            lines[c].write(io[c] * send + tone[c] * fb)
            io[c] = io[c] * dry + tone[c] * wet
        }
    }

    override fun clear() { lines.forEach { it.clear() }; tone.fill(0f); tail = 0 }
}

private class Comb(size: Int) {
    private val buf = FloatArray(max(1, size))
    private var i = 0
    private var store = 0f

    fun run(inp: Float, fb: Float, d1: Float, d2: Float): Float {
        val o = buf[i]
        store = o * d2 + store * d1
        buf[i] = inp + store * fb
        if (++i >= buf.size) i = 0
        return o
    }

    fun clear() { buf.fill(0f); store = 0f; i = 0 }
}

private class Allpass(size: Int) {
    private val buf = FloatArray(max(1, size))
    private var i = 0

    fun run(inp: Float): Float {
        val b = buf[i]
        val o = -inp + b
        buf[i] = inp + b * 0.5f
        if (++i >= buf.size) i = 0
        return o
    }

    fun clear() { buf.fill(0f); i = 0 }
}

/** Freeverb with two room types: warehouse (small hall) and cathedral (church). */
private class ReverbMod(val fs: Float) : Mod() {
    private val sc = fs / 44100f
    private val ct = intArrayOf(1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617)
    private val at = intArrayOf(556, 441, 341, 225)
    private val combs = Array(2) { ch -> Array(8) { Comb(((ct[it] + ch * 23) * sc).toInt()) } }
    private val aps = Array(2) { ch -> Array(4) { Allpass(((at[it] + ch * 23) * sc).toInt()) } }
    private val pre = DelayLine((fs * 0.06f).toInt())
    private var amt = 0f
    private var room = 0.65f
    private var damp = 0.5f
    private var preMs = 12f
    private var tail = 0

    override fun update(p: FxParams, k: Float) {
        val on = p.reverb != "none"
        if (!on && p.reverbAmount <= 0.003f) {
            active = false
            amt = 0f
            tail = 0
            return
        }
        amt = smooth(amt, if (on) p.reverbAmount.coerceIn(0f, 1f) else 0f, k)
        when (p.reverb) {
            "cathedral" -> { room = smooth(room, 0.90f, k * 0.3f); damp = smooth(damp, 0.30f, k * 0.3f); preMs = smooth(preMs, 30f, k * 0.3f) }
            "warehouse" -> { room = smooth(room, 0.65f, k * 0.3f); damp = smooth(damp, 0.50f, k * 0.3f); preMs = smooth(preMs, 12f, k * 0.3f) }
        }
        if (amt > 0.003f) tail = (fs * 5f).toInt() else if (tail > 0) tail -= BLOCK
        active = amt > 0.003f || tail > 0
    }

    override fun process(io: FloatArray) {
        pre.write((io[0] + io[1]) * 0.015f)
        val x = pre.read(preMs * 0.001f * fs)
        val fb = room * 0.28f + 0.7f
        val d1 = damp * 0.4f
        val d2 = 1f - d1
        val dry = 1f - amt * 0.30f
        val wetG = amt * 0.55f
        for (c in 0..1) {
            var s = 0f
            for (cb in combs[c]) s += cb.run(x, fb, d1, d2)
            for (ap in aps[c]) s = ap.run(s)
            io[c] = io[c] * dry + s * wetG
        }
    }

    override fun clear() {
        combs.forEach { r -> r.forEach { it.clear() } }
        aps.forEach { r -> r.forEach { it.clear() } }
        pre.clear(); tail = 0
    }
}

/**
 * Studio real-time Mid/Side + 3-band complementary vocal separator & karaoke.
 * Uses a fast center-vs-side coherence envelope detector inside the full vocal
 * band (180Hz - 4.8kHz) so:
 * - Isolate mode pulls out center-panned vocals cleanly while suppressing
 *   bass, cymbals, and wide stereo instruments down to ~5% (not 50%).
 * - Karaoke mode subtracts only the detected vocal core, preserving bass,
 *   drums, air, and wide stereo instruments with zero hollow bandpass artifact.
 */
private class VocalStage(val fs: Float) {
    private val midLo = Biquad()
    private val midHi = Biquad()
    private val sideLo = Biquad()
    private val sideHi = Biquad()
    private val presence = Biquad()

    private var mix = 0f
    private var amount = 0.85f
    private var focus = 0.5f
    private var mode = 0 // 0 = off, 1 = isolate, 2 = karaoke

    // Fast/smooth energy envelopes for adaptive center-coherence gating
    private var envMid = 0f
    private var envSide = 0f
    private var mask = 0f
    private val atk = 1f - exp(-1f / (0.008f * fs))
    private val rel = 1f - exp(-1f / (0.065f * fs))

    var active = false

    init {
        // Complementary crossover around the full human vocal range
        midLo.set(LP, fs, 180f, 0.707f)
        midHi.set(HP, fs, 4800f, 0.707f)
        sideLo.set(LP, fs, 180f, 0.707f)
        sideHi.set(HP, fs, 4800f, 0.707f)
        presence.set(PK, fs, 2600f, 1.1f, 3.0f)
    }

    fun update(p: FxParams, k: Float) {
        val nextMode = when (p.vocalMode) {
            "isolate", "vocals" -> 1
            "karaoke", "instrumental" -> 2
            else -> 0
        }
        mode = nextMode
        val targetMix = if (mode == 0) 0f else 1f
        mix = smooth(mix, targetMix, k * 2.4f)
        if (mode != 0) {
            amount = smooth(amount, p.vocalAmount.coerceIn(0f, 1f), k * 2f)
            focus = smooth(focus, p.vocalFocus.coerceIn(0f, 1f), k * 2f)
            // Focus shifts the vocal presence/formant contour cleanly (1.5kHz - 3.6kHz)
            val freq = 1500f + focus * 2100f
            val gainDb = if (mode == 1) 2.5f + focus * 2.5f else 1.5f
            presence.set(PK, fs, freq, 0.9f + focus * 0.6f, gainDb)
        }
        active = mix > 0.003f
        if (!active) {
            envMid = 0f
            envSide = 0f
            mask = 0f
        }
    }

    fun process(io: FloatArray) {
        if (!active) return
        val l = io[0]
        val r = io[1]
        val m = (l + r) * 0.5f
        val s = (l - r) * 0.5f

        // Complementary 3-band split of Mid & Side (sums back accurately to original)
        val mBass = midLo.run(m)
        val mAir = midHi.run(m)
        val mVocal = m - mBass - mAir

        val sBass = sideLo.run(s)
        val sAir = sideHi.run(s)
        val sVocal = s - sBass - sAir

        // Adaptive center-panned coherence detector in the vocal band
        val eM = abs(mVocal)
        val eS = abs(sVocal)
        envMid += (if (eM > envMid) atk else rel) * (eM - envMid)
        envSide += (if (eS > envSide) atk else rel) * (eS - envSide)

        // Ratio near 1.0 = strongly center-panned vocal; near 0.0 = wide stereo instrument
        val rawCoh = envMid / (envMid + envSide * (1.25f + focus * 1.15f) + 1e-6f)
        // Sharpness curve driven by focus slider
        val steep = 1.6f + focus * 2.6f
        val targetMask = rawCoh.coerceIn(0f, 1f).let { c ->
            var v = c
            // Fast power curve without slow pow() per sample
            if (steep > 2.5f) v = v * v * v else v *= v
            v.coerceIn(0f, 1f)
        }
        mask += (if (targetMask > mask) atk else rel) * (targetMask - mask)

        val a = amount
        val outL: Float
        val outR: Float

        if (mode == 2) {
            // Karaoke: subtract only the detected center-panned vocal core.
            // Keep bass, air, side stereo width, and non-vocal instruments intact.
            val cut = (mask * a * 1.08f).coerceIn(0f, 1f)
            val mOut = mBass + mAir + mVocal * (1f - cut)
            val sideBoost = 1f + 0.18f * a
            val sOut = s * sideBoost
            outL = mOut + sOut
            outR = mOut - sOut
        } else {
            // Isolate (Voice Only): pull out detected center vocal with strong
            // suppression of bass, cymbals, and wide stereo instruments.
            val bleed = (1f - a * 0.94f).coerceIn(0.06f, 1f)
            val vClean = presence.run(mVocal) * (0.35f + 0.65f * mask) * (1.0f + 0.55f * a)
            val mOut = vClean + (mBass * bleed * 0.55f) + (mAir * bleed * 0.65f)
            val sOut = (sVocal + sBass + sAir) * (bleed * 0.45f)
            outL = mOut + sOut
            outR = mOut - sOut
        }

        io[0] = l + (outL - l) * mix
        io[1] = r + (outR - r) * mix
    }

    fun clear() {
        midLo.clear(); midHi.clear()
        sideLo.clear(); sideHi.clear()
        presence.clear()
        envMid = 0f; envSide = 0f; mask = 0f
    }
}

/** 8D orbit: interaural delay + level + head-shadow filtering on a rotating azimuth. */
private class Spatial(val fs: Float) {
    private val line = DelayLine((fs * 0.002f).toInt() + 8)
    private val lp = FloatArray(2)
    private var theta = 0f
    private var mix = 0f
    private var dir = 1f
    private var freq = 0.15f

    fun update(p: FxParams, k: Float) {
        mix = smooth(mix, if (p.is8D) 1f else 0f, k * 1.5f)
        dir = if (p.clockwise) 1f else -1f
        freq = p.speed8D.coerceIn(0.03f, 0.6f)
    }

    fun process(io: FloatArray) {
        if (mix < 0.002f) return
        theta += TWO_PI * freq / fs * dir
        if (theta > TWO_PI) theta -= TWO_PI else if (theta < 0f) theta += TWO_PI
        val s = sin(theta); val c = cos(theta); val a = abs(s)
        val mono = (io[0] + io[1]) * 0.5f
        val side = (io[0] - io[1]) * 0.5f
        line.write(mono)
        val far = line.read(1f + a * 0.00066f * fs) // up to about 0.66 ms
        val back = (1f - c) * 0.5f
        val bg = 1f - 0.2f * back
        val gNear = (1f + 0.25f * a) * bg
        val gFar = (1f - 0.5f * a) * bg
        val bf = 1f - 0.6f * back
        val aFar = 1f - exp(-TWO_PI * (20000f * (1f - a) + 2500f * a) * bf / fs)
        val aNear = 1f - exp(-TWO_PI * 20000f * bf / fs)
        val rightNear = s >= 0f
        lp[0] += (if (rightNear) aFar else aNear) * ((if (rightNear) far else mono) - lp[0])
        lp[1] += (if (rightNear) aNear else aFar) * ((if (rightNear) mono else far) - lp[1])
        val l = (lp[0] * (if (rightNear) gFar else gNear) + side * 0.6f) * 1.05f
        val r = (lp[1] * (if (rightNear) gNear else gFar) - side * 0.6f) * 1.05f
        io[0] += (l - io[0]) * mix
        io[1] += (r - io[1]) * mix
    }

    fun clear() { line.clear(); lp.fill(0f) }
}

private class Comp(val fs: Float) {
    var active = false
    private var env = 0f
    private var gain = 1f
    private var th = -14f
    private var ratio = 2.2f
    private var knee = 10f
    private var makeup = 1.15f
    private var attC = exp(-1f / (fs * 0.01f))
    private var relC = exp(-1f / (fs * 0.18f))

    fun set(night: Boolean, k: Float) {
        active = night
        if (!night) {
            gain = 1f
            env = 0f
            return
        }
        th = smooth(th, -14f, k)
        ratio = smooth(ratio, 2.2f, k)
        knee = smooth(knee, 10f, k)
        makeup = smooth(makeup, 1.15f, k)
        relC = exp(-1f / (fs * 0.18f))
    }

    fun run(io: FloatArray) {
        if (!active) return
        val peak = max(abs(io[0]), abs(io[1]))
        env = if (peak > env) attC * env + (1f - attC) * peak else relC * env + (1f - relC) * peak
        val over = 20f * log10(env + 1e-6f) - th
        val slope = 1f / ratio - 1f
        val gr = when {
            2f * over < -knee -> 0f
            2f * abs(over) <= knee -> slope * (over + knee / 2f).pow(2) / (2f * knee)
            else -> slope * over
        }
        val target = dbToLin(gr)
        gain += (target - gain) * (if (target < gain) 0.05f else 0.001f)
        io[0] *= gain * makeup
        io[1] *= gain * makeup
    }

    fun clear() { env = 0f; gain = 1f; active = false }
}

/** 2048-point FFT -> 36 log bands (40 Hz..16 kHz) with auto-gain, for the UI spectrum. */
private class Analyzer(val fs: Float, val out: (FloatArray) -> Unit) {
    private val n = 2048
    private val hop = 1024
    private val ring = FloatArray(n)
    private var wp = 0
    private var cnt = 0
    private val win = FloatArray(n) { (0.5 - 0.5 * cos(2.0 * PI * it / (n - 1))).toFloat() }
    private val re = FloatArray(n)
    private val im = FloatArray(n)
    private val rev = IntArray(n).also { r ->
        val bits = 11
        for (i in 0 until n) { var x = i; var y = 0; for (b in 0 until bits) { y = (y shl 1) or (x and 1); x = x shr 1 }; r[i] = y }
    }
    private val levels = FloatArray(BANDS)
    private val vals = FloatArray(BANDS)
    private var refDb = -50f

    fun push(x: Float) {
        ring[wp] = x; wp = (wp + 1) and (n - 1)
        if (++cnt >= hop) { cnt = 0; compute() }
    }

    private fun fft() {
        for (i in 0 until n) { val j = rev[i]; if (j > i) { val t = re[i]; re[i] = re[j]; re[j] = t; val u = im[i]; im[i] = im[j]; im[j] = u } }
        var len = 2
        while (len <= n) {
            val ang = (-2.0 * PI / len)
            val wr = cos(ang).toFloat(); val wi = sin(ang).toFloat()
            val half = len / 2
            var i = 0
            while (i < n) {
                var cr = 1f; var ci = 0f
                for (j in 0 until half) {
                    val a = i + j; val b = a + half
                    val vr = re[b] * cr - im[b] * ci
                    val vi = re[b] * ci + im[b] * cr
                    re[b] = re[a] - vr; im[b] = im[a] - vi
                    re[a] += vr; im[a] += vi
                    val ncr = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = ncr
                }
                i += len
            }
            len = len shl 1
        }
    }

    private fun compute() {
        for (i in 0 until n) { re[i] = ring[(wp + i) and (n - 1)] * win[i]; im[i] = 0f }
        fft()
        val binHz = fs / n
        var curMax = -200f
        for (i in 0 until BANDS) {
            val f0 = 40f * (16000f / 40f).pow(i.toFloat() / BANDS)
            val f1 = 40f * (16000f / 40f).pow((i + 1).toFloat() / BANDS)
            val b0 = max(1, floor(f0 / binHz).toInt())
            val b1 = max(b0 + 1, ceil(f1 / binHz).toInt())
            var p = 0f; var cntB = 0
            var b = b0
            while (b < b1 && b < n / 2) {
                val mag = sqrt(re[b] * re[b] + im[b] * im[b]) / (n / 4f)
                p += mag * mag; cntB++; b++
            }
            val avgDb = 10f * log10((if (cntB > 0) p / cntB else 0f) + 1e-12f)
            val v = avgDb + 3.5f * log2(sqrt(f0 * f1) / 500f) // compensate the natural spectral slope
            vals[i] = v
            if (v > curMax) curMax = v
        }
        refDb += (curMax - refDb) * (if (curMax > refDb) 0.35f else 0.02f)
        for (i in 0 until BANDS) {
            val t = ((vals[i] - (refDb - 38f)) / 38f).coerceIn(0f, 1f).pow(1.25f)
            levels[i] += (t - levels[i]) * (if (t > levels[i]) 0.6f else 0.16f)
        }
        out(levels)
    }
}

// =============================================================================
// Engine: owns all modules, smooths parameters, renders frames
// =============================================================================
private class Engine(val fs: Float, onBands: (FloatArray) -> Unit) {
    private val eq = EqMod(fs)
    private val filter = FilterMod(fs)
    private val drive = DriveMod(fs)
    private val chorus = ChorusMod(fs)
    private val echo = EchoMod(fs)
    private val reverb = ReverbMod(fs)
    private val mods: Map<String, Mod> = mapOf(
        "eq" to eq, "filter" to filter, "drive" to drive,
        "chorus" to chorus, "echo" to echo, "reverb" to reverb,
    )
    private var order: Array<Mod> = arrayOf(eq, filter, drive, chorus, echo, reverb)
    private var orderKey = ""
    private val vocal = VocalStage(fs)
    private val spatial = Spatial(fs)
    private val comp = Comp(fs)
    private val analyzer = Analyzer(fs, onBands)
    private val io = FloatArray(2)
    private var width = 1f
    private var bypassMix = 1f
    private var limPeak = 0f
    private var limGain = 1f
    private val limAtt = exp(-1f / (fs * 0.001f))
    private val limRel = exp(-1f / (fs * 0.060f))
    private var targetLoudnessGain = 1f
    private var currentLoudnessGain = 1f
    private var isMono: Boolean = false

    fun setMono(enabled: Boolean) {
        isMono = enabled
    }

    fun setLoudnessDb(db: Double?) {
        targetLoudnessGain = if (db != null) {
            val clampedDb = (-db).coerceIn(-2.0, 10.0).toFloat()
            10f.pow(clampedDb / 20f)
        } else {
            1f
        }
    }

    fun clear() {
        mods.values.forEach { it.clear() }
        vocal.clear(); spatial.clear(); comp.clear()
        limPeak = 0f
        limGain = 1f
    }

    private fun update(p: FxParams, n: Int) {
        val k = 1f - exp(-n / (fs * 0.05f))
        val kb = 1f - exp(-n / (fs * 0.02f))
        val key = p.chain.joinToString(",")
        if (key != orderKey) {
            orderKey = key
            val list = p.chain.mapNotNull { mods[it] }.toMutableList()
            mods.values.forEach { if (it !in list) list.add(it) }
            order = list.toTypedArray()
        }
        bypassMix = smooth(bypassMix, if (p.bypass) 0f else 1f, kb)
        currentLoudnessGain = smooth(currentLoudnessGain, targetLoudnessGain, k)
        vocal.update(p, k)
        for (m in order) m.update(p, k)
        width = smooth(width, p.width.coerceIn(0f, 2f), k)
        spatial.update(p, k)
        comp.set(p.night, k)
    }

    private fun frame() {
        if (isMono) {
            val m = (io[0] + io[1]) * 0.5f
            io[0] = m
            io[1] = m
        }
        if (abs(currentLoudnessGain - 1f) > 0.001f) {
            io[0] *= currentLoudnessGain
            io[1] *= currentLoudnessGain
        }
        vocal.process(io)
        for (i in order.indices) { val m = order[i]; if (m.active) m.process(io) }
        if (isMono) {
            val m = (io[0] + io[1]) * 0.5f
            io[0] = m
            io[1] = m
        } else if (abs(width - 1f) > 0.01f) {
            val mid = (io[0] + io[1]) * 0.5f
            val side = (io[0] - io[1]) * 0.5f * width
            io[0] = mid + side; io[1] = mid - side
        }
        spatial.process(io)
        comp.run(io)
        limit(io)
        if (isMono) {
            val m = (io[0] + io[1]) * 0.5f
            io[0] = m
            io[1] = m
        }
    }

    private fun limit(io: FloatArray) {
        val peak = max(abs(io[0]), abs(io[1]))
        limPeak = if (peak > limPeak) limAtt * limPeak + (1f - limAtt) * peak
                  else limRel * limPeak + (1f - limRel) * peak
        val target = if (limPeak > 0.95f) 0.95f / limPeak else 1f
        limGain += (target - limGain) * (if (target < limGain) 0.25f else 0.005f)

        io[0] *= limGain
        io[1] *= limGain

        io[0] = soft(io[0])
        io[1] = soft(io[1])

        if (bypassMix > 0.01f) {
            val makeup = 1f + 0.20f * bypassMix
            io[0] = (io[0] * makeup).coerceIn(-1f, 1f)
            io[1] = (io[1] * makeup).coerceIn(-1f, 1f)
        }
    }

    private fun soft(x: Float): Float {
        val a = abs(x)
        if (a <= 0.85f) return x
        return sign(x) * (0.85f + 0.14f * tanh((a - 0.85f) / 0.35f))
    }

    private fun toShort(x: Float): Short = (x.coerceIn(-1f, 1f) * 32767f).toInt().toShort()

    fun process(p: FxParams, src: ByteBuffer, inCh: Int, frames: Int, out: ByteBuffer, withSpectrum: Boolean = false) {
        var done = 0
        while (done < frames) {
            val n = min(BLOCK, frames - done)
            update(p, n)
            for (i in 0 until n) {
                val a = src.getShort() / 32768f
                val b = if (inCh == 2) src.getShort() / 32768f else a
                io[0] = a; io[1] = b
                if (bypassMix > 0.001f) {
                    frame()
                    if (bypassMix < 0.999f) {
                        io[0] = a + (io[0] - a) * bypassMix
                        io[1] = b + (io[1] - b) * bypassMix
                    }
                }
                if (withSpectrum) {
                    analyzer.push((io[0] + io[1]) * 0.5f)
                }
                out.putShort(toShort(io[0])); out.putShort(toShort(io[1]))
            }
            done += n
        }
    }
}
