package com.zenify.mobile.audio

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*

internal class FxPlan {
    var vol = 1f
    var dry = 1f
    var hp = 20f
    var lp = 20000f
    var q = 0.707f
    var lowFreq = 340f
    var lowDb = 0f
    var verb = 0f
    var echo = 0f
    var echoMs = 285f
    var flange = 0f
    var speed = 1f
    var gateHz = 0f
    var gateDepth = 0f
    var hold = 1
    var crushBits = 16
}

@UnstableApi
internal class XfFxProcessor : BaseAudioProcessor() {
    @Volatile private var plan: FxPlan? = null
    private var channels = emptyArray<Channel>()
    private var rate = 44100
    private var frame = 0
    private var gatePhase = 0f
    private var flangePhase = 0f
    private var processing = false

    fun apply(value: FxPlan) { plan = value }
    fun resetFx() { plan = null }

    override fun onConfigure(format: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat =
        if (format.encoding == C.ENCODING_PCM_16BIT) format else AudioProcessor.AudioFormat.NOT_SET

    override fun onFlush() {
        rate = inputAudioFormat.sampleRate.coerceAtLeast(1)
        channels = Array(inputAudioFormat.channelCount.coerceAtLeast(0)) {
            Channel((rate / 2).coerceAtLeast(2))
        }
        resetHistory()
    }

    private fun resetHistory() {
        channels.forEach { it.clear() }
        frame = 0
        gatePhase = 0f
        flangePhase = 0f
        processing = false
    }

    override fun queueInput(input: ByteBuffer) {
        val n = input.remaining()
        if (n == 0) return
        val output = replaceOutputBuffer(n).order(ByteOrder.nativeOrder())
        val p = plan
        if (p == null || channels.isEmpty() || !requiresPcm(p)) {
            if (processing) resetHistory()
            if (output !== input) {
                output.put(input)
            } else {
                output.position(input.position() + n)
            }
            output.flip()
            return
        }
        processing = true
        val hp = if (p.hp > 21f) coefficient(p.hp) else 0f
        val lp = if (p.lp < 19990f) coefficient(p.lp) else 0f
        val shelf = coefficient(p.lowFreq)
        val shelfGain = 10f.pow(p.lowDb / 20f) - 1f
        val echoFrames = (p.echoMs * rate / 1000).toInt()
        val roomA = max(1, rate * 37 / 1000)
        val roomB = max(1, rate * 71 / 1000)
        val levelSteps = (1 shl (p.crushBits - 1)).toFloat()
        val stride = channels.size * 2
        input.order(ByteOrder.nativeOrder())
        while (input.remaining() >= stride) {
            val gate = if (p.gateHz > 0f) {
                val edge = min((0.54f - gatePhase) * 24f, (gatePhase + 0.045f) * 24f)
                1f - p.gateDepth * (1f - edge.coerceIn(0f, 1f))
            } else 1f
            val flangeDelay = if (p.flange > 0f) {
                max(1, ((0.003f + 0.002f * sin(flangePhase * 2f * PI.toFloat())) * rate).toInt())
            } else 1
            for (ch in channels) {
                var sample = input.short / 32768f
                if (hp > 0f) {
                    ch.highMemory += hp * (sample - ch.highMemory)
                    sample -= ch.highMemory
                }
                if (lp > 0f) {
                    ch.lowMemory += lp * (sample - ch.lowMemory)
                    val presence = ((p.q - 0.707f) * 0.15f).coerceIn(0f, 0.35f)
                    sample = ch.lowMemory + (sample - ch.lowMemory) * presence
                }
                if (p.lowDb != 0f) {
                    ch.shelfMemory += shelf * (sample - ch.shelfMemory)
                    sample += ch.shelfMemory * shelfGain
                }
                if (p.hold > 1) {
                    if (frame % p.hold == 0) ch.held = round(sample * levelSteps) / levelSteps
                    sample = ch.held
                }
                val echo = if (p.echo > 0f) ch.tap(echoFrames) else 0f
                val room = if (p.verb > 0f) (ch.tap(roomA) + ch.tap(roomB)) * 0.22f else 0f
                val flange = if (p.flange > 0f) ch.tap(flangeDelay) * (p.flange * 0.38f) else 0f
                // Feed only the dry signal and bounded feedback into the delay.
                ch.push(sample * p.dry + echo * 0.32f + room * 0.55f)
                val mixed = sample * p.dry * gate + echo * p.echo + room * p.verb + flange
                output.putShort((mixed.coerceIn(-1f, 0.9999695f) * 32768f).toInt().toShort())
            }
            frame = (frame + 1) and Int.MAX_VALUE
            gatePhase += p.gateHz / rate
            if (gatePhase >= 1f) gatePhase -= 1f
            flangePhase += 0.31f / rate
            if (flangePhase >= 1f) flangePhase -= 1f
        }
        if (output !== input && input.hasRemaining()) {
            output.put(input)
        }
        output.flip()
    }

    private fun requiresPcm(p: FxPlan): Boolean =
        p.hp > 21f || p.lp < 19990f || p.lowDb != 0f || p.dry != 1f ||
            p.verb > 0f || p.echo > 0f || p.flange > 0f || p.hold > 1 || p.gateHz > 0f

    private fun coefficient(hz: Float): Float =
        1f - exp(-2f * PI.toFloat() * hz.coerceAtMost(rate * 0.45f) / rate)

    private class Channel(length: Int) {
        private val history = FloatArray(length)
        private var head = 0
        var highMemory = 0f
        var lowMemory = 0f
        var shelfMemory = 0f
        var held = 0f

        fun tap(delay: Int): Float =
            history[(head - delay.coerceIn(1, history.lastIndex) + history.size) % history.size]

        fun push(sample: Float) {
            history[head] = sample
            if (++head == history.size) head = 0
        }

        fun clear() {
            history.fill(0f)
            head = 0
            highMemory = 0f
            lowMemory = 0f
            shelfMemory = 0f
            held = 0f
        }
    }
}
