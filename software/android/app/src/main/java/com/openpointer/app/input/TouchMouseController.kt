package com.openpointer.app.input

import android.os.Handler
import android.os.Looper
import android.view.Choreographer
import com.openpointer.app.Haptics
import com.openpointer.app.connection.ConnectionManager
import com.openpointer.app.protocol.MouseButtonName
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

class TouchMouseController(
    private val connection: ConnectionManager,
    private val haptics: Haptics,
) {
    var onThreeFingerTap: (() -> Unit)? = null

    private val main = Handler(Looper.getMainLooper())
    private var dragging = false
    private var pendingTap: Runnable? = null
    private var tapArmed = false
    private var pendingX = 0f
    private var pendingY = 0f
    private var smoothedSpeed = 0f
    private var draining = false
    private val choreographer = Choreographer.getInstance()
    private val drainFrame = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            drain()
        }
    }

    fun steer(dx: Float, dy: Float) {
        if (dx == 0f && dy == 0f) return
        enqueue(dx, dy, steered = true)
    }

    fun armTapAnchor() {
        if (tapArmed) return
        tapArmed = true
        connection.sendTapAnchor()
    }

    fun cancelTapAnchor() {
        if (!tapArmed) return
        tapArmed = false
        connection.sendTapCancel()
    }

    fun scheduleLeftClick() {
        if (pendingTap != null) {
            cancelScheduledClick()
            doubleClick()
            return
        }
        prepareClick()
        val work = Runnable {
            pendingTap = null
            connection.sendMouseClick(MouseButtonName.Left)
        }
        pendingTap = work
        main.postDelayed(work, 220)
    }

    fun cancelScheduledClick() {
        pendingTap?.let(main::removeCallbacks)
        pendingTap = null
    }

    fun cancelPendingInput() {
        cancelScheduledClick()
        discardPending()
        cancelTapAnchor()
    }

    fun consumePendingTap(): Boolean {
        if (pendingTap == null) return false
        cancelScheduledClick()
        return true
    }

    fun rightClick() {
        prepareClick()
        connection.sendMouseClick(MouseButtonName.Right)
    }

    fun doubleClick() {
        prepareClick()
        connection.sendMouseClick(MouseButtonName.Left, 2)
    }

    fun beginDrag() {
        if (dragging) return
        prepareClick()
        dragging = true
        haptics.tick()
        connection.sendMouseDown(MouseButtonName.Left)
    }

    fun endDrag() {
        if (!dragging) return
        dragging = false
        connection.sendMouseUp(MouseButtonName.Left)
    }

    fun scroll(dx: Float, dy: Float) {
        connection.sendScroll(dx.toDouble(), dy.toDouble())
    }

    fun threeFingerTap() {
        prepareClick()
        haptics.tick()
        onThreeFingerTap?.invoke()
    }

    private fun prepareClick() {
        if (tapArmed) {
            tapArmed = false
            discardPending()
            connection.sendTapRestore()
        } else {
            flushPending()
        }
    }

    private fun enqueue(dx: Float, dy: Float, steered: Boolean) {
        var gain = 1f
        if (steered) {
            val speed = hypot(dx, dy)
            smoothedSpeed = smoothedSpeed * 0.62f + speed * 0.38f
            gain = 1.65f + min(smoothedSpeed * 0.035f, 0.85f)
        }
        pendingX += dx * gain
        pendingY += dy * gain
        startDrain()
    }

    private fun startDrain() {
        if (draining) return
        draining = true
        choreographer.postFrameCallback(drainFrame)
    }

    private fun drain() {
        val distance = hypot(pendingX, pendingY)
        if (distance <= 0f) {
            stopDrain()
            return
        }
        val step = min(1f, max(0.28f, 0.22f + distance * 0.015f))
        var outX = pendingX * step
        var outY = pendingY * step
        pendingX -= outX
        pendingY -= outY
        if (hypot(pendingX, pendingY) < 0.12f) {
            outX += pendingX
            outY += pendingY
            pendingX = 0f
            pendingY = 0f
            smoothedSpeed *= 0.5f
            stopDrain()
        } else {
            choreographer.postFrameCallback(drainFrame)
        }
        connection.sendMouseMove(outX.toDouble(), outY.toDouble())
    }

    private fun discardPending() {
        pendingX = 0f
        pendingY = 0f
        smoothedSpeed = 0f
        stopDrain()
    }

    private fun flushPending() {
        val dx = pendingX
        val dy = pendingY
        pendingX = 0f
        pendingY = 0f
        smoothedSpeed = 0f
        stopDrain()
        if (dx == 0f && dy == 0f) return
        connection.sendMouseMove(dx.toDouble(), dy.toDouble())
    }

    private fun stopDrain() {
        draining = false
        choreographer.removeFrameCallback(drainFrame)
    }
}
