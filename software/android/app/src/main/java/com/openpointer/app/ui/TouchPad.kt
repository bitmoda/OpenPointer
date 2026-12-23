package com.openpointer.app.ui

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import com.openpointer.app.Haptics
import com.openpointer.app.input.TouchMouseController
import com.openpointer.app.layout.RailRect
import kotlin.math.hypot

class TouchPadView(context: Context) : View(context) {
    var controller: TouchMouseController? = null
    var haptics: Haptics? = null
    var zoomHolding = false
        set(value) {
            field = value
            if (value) stopFingerSteering()
        }
    var pointerLive = false
    var excludedFrames: List<RailRect> = emptyList()
    var ignoreTouches = false
    var onAirClutch: ((Boolean) -> Unit)? = null
    var onFingerSteering: ((Boolean) -> Unit)? = null
    var onFingerShift: ((Float, Float) -> Unit)? = null

    private val main = Handler(Looper.getMainLooper())
    private val density = resources.displayMetrics.density
    private val slop = 14f * density
    private val quickTapLimit = 280L
    private val clickHoldDelay = 180L

    private var airClutchOn = false
    private var fingerSteering = false
    private var fingerStillWork: Runnable? = null
    private var airMaxTouches = 0
    private var airScrolling = false
    private var doubleHoldArmed = false
    private var clickHolding = false
    private var clickHoldWork: Runnable? = null
    private var airTouchBeganAt = 0L
    private val active = mutableMapOf<Int, Pair<Float, Float>>()
    private val startPoints = mutableMapOf<Int, Pair<Float, Float>>()
    private var moved = false
    private var gestureOwned = false

    init {
        isClickable = true
    }

    override fun onDetachedFromWindow() {
        fingerStillWork?.let(main::removeCallbacks)
        clickHoldWork?.let(main::removeCallbacks)
        if (clickHolding) controller?.endDrag()
        if (clickHolding || doubleHoldArmed || active.isNotEmpty()) {
            controller?.cancelTapAnchor()
        }
        if (airClutchOn) onAirClutch?.invoke(false)
        super.onDetachedFromWindow()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (ignoreTouches) {
            if (gestureOwned) abandonGesture()
            return false
        }
        val xDp = event.x / density
        val yDp = event.y / density
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (hitsExcluded(xDp, yDp)) return false
                gestureOwned = true
                began(event)
                return true
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                if (!gestureOwned) return false
                began(event)
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (!gestureOwned) return false
                moved(event)
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_CANCEL -> {
                if (!gestureOwned) return false
                ended(event)
                if (event.actionMasked != MotionEvent.ACTION_POINTER_UP || active.isEmpty()) {
                    gestureOwned = false
                }
                return true
            }
        }
        return gestureOwned
    }

    private fun abandonGesture() {
        gestureOwned = false
        active.clear()
        startPoints.clear()
        fingerStillWork?.let(main::removeCallbacks)
        fingerStillWork = null
        clickHoldWork?.let(main::removeCallbacks)
        clickHoldWork = null
        if (clickHolding) controller?.endDrag()
        clickHolding = false
        doubleHoldArmed = false
        setFingerSteering(false)
        setAirClutch(false)
        controller?.cancelTapAnchor()
        controller?.cancelScheduledClick()
    }

    private fun hitsExcluded(x: Float, y: Float): Boolean {
        return excludedFrames.any { frame ->
            x >= frame.minX - 4f && x <= frame.maxX + 4f && y >= frame.minY - 4f && y <= frame.maxY + 4f
        }
    }

    private fun began(event: MotionEvent) {
        val starting = active.isEmpty()
        if (starting) {
            moved = false
            airScrolling = false
            airMaxTouches = 0
            airTouchBeganAt = SystemClock.uptimeMillis()
            haptics?.tap()
        }
        val index = event.actionIndex
        val id = event.getPointerId(index)
        val point = event.getX(index) / density to event.getY(index) / density
        active[id] = point
        startPoints[id] = point
        airMaxTouches = maxOf(airMaxTouches, active.size)
        if (active.size >= 2) {
            if (airClutchOn) setAirClutch(false)
            releaseClickHold()
            controller?.cancelScheduledClick()
        } else if (active.size == 1 && starting) {
            if (claimSecondTap()) {
                doubleHoldArmed = true
                armTapAnchor()
                scheduleClickHold()
            } else {
                armTapAnchor()
            }
            engageAirClutch()
        }
    }

    private fun moved(event: MotionEvent) {
        if (active.size >= 2) {
            var totalX = 0f
            var totalY = 0f
            var samples = 0
            for (i in 0 until event.pointerCount) {
                val id = event.getPointerId(i)
                val previous = active[id] ?: continue
                val point = event.getX(i) / density to event.getY(i) / density
                totalX += point.first - previous.first
                totalY += point.second - previous.second
                samples += 1
                active[id] = point
                startPoints[id]?.let { start ->
                    if (hypot(point.first - start.first, point.second - start.second) > slop / density) {
                        noteTapMoved()
                    }
                }
            }
            if (samples <= 0 || !moved) return
            airScrolling = true
            controller?.cancelScheduledClick()
            val dx = (totalX / samples) * 0.35f
            val dy = -(totalY / samples) * 0.35f
            controller?.scroll(dx, dy)
            return
        }
        for (i in 0 until event.pointerCount) {
            val id = event.getPointerId(i)
            val previous = active[id] ?: (event.getX(i) / density to event.getY(i) / density)
            val point = event.getX(i) / density to event.getY(i) / density
            val dx = point.first - previous.first
            val dy = point.second - previous.second
            active[id] = point
            startPoints[id]?.let { start ->
                if (hypot(point.first - start.first, point.second - start.second) > slop / density) {
                    noteTapMoved()
                }
            }
            if (!zoomHolding && pointerLive && (dx != 0f || dy != 0f) && !(doubleHoldArmed && !clickHolding)) {
                val speed = hypot(dx, dy)
                if (speed > 0.45f) beginFingerSteering()
                if (fingerSteering) onFingerShift?.invoke(dx, dy)
                controller?.steer(dx, dy)
            }
        }
    }

    private fun ended(event: MotionEvent) {
        val countAtEnd = active.size
        if (event.actionMasked == MotionEvent.ACTION_CANCEL) {
            active.clear()
            startPoints.clear()
        } else {
            val id = event.getPointerId(event.actionIndex)
            active.remove(id)
            startPoints.remove(id)
        }
        fingerStillWork?.let(main::removeCallbacks)
        fingerStillWork = null
        val duration = SystemClock.uptimeMillis() - airTouchBeganAt
        if (active.isEmpty()) {
            setFingerSteering(false)
            setAirClutch(false)
        } else {
            return
        }
        if (clickHolding || (doubleHoldArmed && duration >= clickHoldDelay)) {
            if (!clickHolding) controller?.beginDrag()
            clickHolding = false
            doubleHoldArmed = false
            clickHoldWork?.let(main::removeCallbacks)
            clickHoldWork = null
            controller?.endDrag()
            airMaxTouches = 0
            airScrolling = false
            return
        }
        if (doubleHoldArmed) {
            doubleHoldArmed = false
            clickHoldWork?.let(main::removeCallbacks)
            clickHoldWork = null
            controller?.doubleClick()
            airMaxTouches = 0
            airScrolling = false
            return
        }
        val maxTouches = airMaxTouches
        airMaxTouches = 0
        val scrolling = airScrolling
        airScrolling = false
        if (scrolling) {
            cancelTapAnchor()
            return
        }
        if (!moved && (maxTouches >= 3 || countAtEnd >= 3)) {
            controller?.cancelScheduledClick()
            controller?.threeFingerTap()
            return
        }
        if (moved) {
            cancelTapAnchor()
            return
        }
        if (maxTouches == 2 || countAtEnd == 2) {
            controller?.cancelScheduledClick()
            controller?.rightClick()
            return
        }
        if (duration >= quickTapLimit) {
            cancelTapAnchor()
            return
        }
        controller?.scheduleLeftClick()
    }

    fun stopFingerSteering() {
        fingerStillWork?.let(main::removeCallbacks)
        fingerStillWork = null
        setFingerSteering(false)
    }

    private fun armTapAnchor() {
        controller?.armTapAnchor()
    }

    private fun noteTapMoved() {
        if (doubleHoldArmed || clickHolding) return
        if (!moved) cancelTapAnchor()
        moved = true
    }

    private fun cancelTapAnchor() {
        controller?.cancelTapAnchor()
    }

    private fun claimSecondTap(): Boolean = controller?.consumePendingTap() == true

    private fun scheduleClickHold() {
        clickHoldWork?.let(main::removeCallbacks)
        val work = Runnable { beginClickHold() }
        clickHoldWork = work
        main.postDelayed(work, clickHoldDelay)
    }

    private fun beginClickHold() {
        if (!doubleHoldArmed || clickHolding || active.size != 1) return
        clickHolding = true
        clickHoldWork?.let(main::removeCallbacks)
        clickHoldWork = null
        controller?.beginDrag()
    }

    private fun releaseClickHold() {
        clickHoldWork?.let(main::removeCallbacks)
        clickHoldWork = null
        val holding = clickHolding
        clickHolding = false
        doubleHoldArmed = false
        if (holding) controller?.endDrag()
    }

    private fun beginFingerSteering() {
        setFingerSteering(true)
        fingerStillWork?.let(main::removeCallbacks)
        val work = Runnable { setFingerSteering(false) }
        fingerStillWork = work
        main.postDelayed(work, 120)
    }

    private fun setFingerSteering(on: Boolean) {
        if (fingerSteering == on) return
        fingerSteering = on
        onFingerSteering?.invoke(on)
    }

    private fun engageAirClutch() = setAirClutch(true)

    private fun setAirClutch(on: Boolean) {
        if (airClutchOn == on) return
        airClutchOn = on
        onAirClutch?.invoke(on)
    }
}
