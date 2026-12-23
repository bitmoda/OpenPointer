package com.openpointer.app.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.view.MotionEvent
import android.view.View
import androidx.compose.ui.geometry.Offset

/// Captures the finger that starts a speak-bar hold, including after it leaves the button.
/// Release and cancel both end the hold, matching the iOS hold surface.
class SpeakHoldView(context: Context) : View(context) {
    var onBegan: ((window: Offset, local: Offset) -> Unit)? = null
    var onMoved: ((window: Offset, local: Offset) -> Unit)? = null
    var onEnded: (() -> Unit)? = null

    private var holding = false
    private var holdPointerId = MotionEvent.INVALID_POINTER_ID

    init {
        isClickable = true
        isFocusable = false
        setBackgroundColor(Color.TRANSPARENT)
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    override fun onDetachedFromWindow() {
        finishHold()
        super.onDetachedFromWindow()
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                parent?.requestDisallowInterceptTouchEvent(true)
                holding = true
                holdPointerId = event.getPointerId(0)
                val window = windowPoint(event, 0)
                val local = Offset(event.x, event.y)
                onBegan?.invoke(window, local)
                onMoved?.invoke(window, local)
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (!holding) return false
                val index = event.findPointerIndex(holdPointerId).takeIf { it >= 0 } ?: 0
                onMoved?.invoke(windowPoint(event, index), Offset(event.getX(index), event.getY(index)))
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                val ended = holding
                finishHold()
                return ended
            }
            MotionEvent.ACTION_POINTER_UP -> {
                if (holding && event.getPointerId(event.actionIndex) == holdPointerId) {
                    finishHold()
                }
                return holding
            }
        }
        return holding
    }

    private fun finishHold() {
        if (!holding) return
        holding = false
        holdPointerId = MotionEvent.INVALID_POINTER_ID
        parent?.requestDisallowInterceptTouchEvent(false)
        onEnded?.invoke()
    }

    private fun windowPoint(event: MotionEvent, index: Int): Offset {
        val location = IntArray(2)
        getLocationInWindow(location)
        return Offset(location[0] + event.getX(index), location[1] + event.getY(index))
    }
}
