package com.openpointer.app.layout

import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

enum class RailID { Speak, Scroll, Utilities, Actions }

data class RailRect(
    val x: Float,
    val y: Float,
    val width: Float,
    val height: Float,
) {
    val minX get() = x
    val minY get() = y
    val maxX get() = x + width
    val maxY get() = y + height
    val midX get() = x + width / 2f
    val midY get() = y + height / 2f

    fun offset(dx: Float, dy: Float) = copy(x = x + dx, y = y + dy)

    fun union(other: RailRect): RailRect {
        val left = min(minX, other.minX)
        val top = min(minY, other.minY)
        val right = max(maxX, other.maxX)
        val bottom = max(maxY, other.maxY)
        return RailRect(left, top, right - left, bottom - top)
    }

    companion object {
        val Zero = RailRect(0f, 0f, 0f, 0f)
    }
}

data class RailGrid(
    val originX: Float,
    val originY: Float,
    val columns: Int,
    val rows: Int,
) {
    val width get() = columns * RailLayout.cell
    val height get() = rows * RailLayout.cell

    fun rect(column: Int, row: Int, columns: Int = 1, rows: Int): RailRect {
        return RailRect(
            x = originX + column * RailLayout.cell,
            y = originY + row * RailLayout.cell,
            width = columns * RailLayout.cell,
            height = rows * RailLayout.cell,
        )
    }
}

object RailLayout {
    const val cell = 48f
    const val controlRows = 5
    const val carouselRows = 0
    const val carouselBand = 68f
    const val speakSideInset = 14f

    fun defaults(landscape: Boolean, canvasWidth: Float, canvasHeight: Float, rightHanded: Boolean = true): Map<RailID, RailRect> {
        val frames = remoteDefaults(canvasWidth, canvasHeight, landscape)
        return if (rightHanded) frames else mirrored(frames, canvasWidth, canvasHeight, landscape)
    }

    fun mirrored(
        frames: Map<RailID, RailRect>,
        canvasWidth: Float,
        canvasHeight: Float,
        landscape: Boolean,
    ): Map<RailID, RailRect> {
        val grid = grid(canvasWidth, canvasHeight)
        val result = mutableMapOf<RailID, RailRect>()
        for ((id, rect) in frames) {
            val snapped = snap(rect, canvasWidth, canvasHeight, landscape)
            val column = ((snapped.minX - grid.originX) / cell).roundToInt().coerceIn(0, max(grid.columns - 1, 0))
            val row = ((snapped.minY - grid.originY) / cell).roundToInt().coerceIn(0, max(grid.rows - 1, 0))
            val span = max(1, (snapped.height / cell).roundToInt())
            val widthCols = max(1, (snapped.width / cell).roundToInt())
            val mirroredColumn = max(grid.columns - widthCols - column, 0)
            result[id] = snap(grid.rect(mirroredColumn, row, widthCols, span), canvasWidth, canvasHeight, landscape)
        }
        return result
    }

    fun grid(canvasWidth: Float, canvasHeight: Float): RailGrid {
        val columns = max(1, (canvasWidth / cell).toInt())
        val rows = max(1, (canvasHeight / cell).toInt())
        return RailGrid(
            originX = ((canvasWidth - columns * cell) / 2f).roundToInt().toFloat(),
            originY = ((canvasHeight - rows * cell) / 2f).roundToInt().toFloat(),
            columns = columns,
            rows = rows,
        )
    }

    fun snap(rect: RailRect, canvasWidth: Float, canvasHeight: Float, landscape: Boolean): RailRect {
        val grid = grid(canvasWidth, canvasHeight)
        val rowSpan = min(max(1, (rect.height / cell).roundToInt()), grid.rows)
        val colSpan = min(max(1, (rect.width / cell).roundToInt()), grid.columns)
        val rawColumn = ((rect.minX - grid.originX) / cell).roundToInt().toFloat()
        val rawRow = ((rect.minY - grid.originY) / cell).roundToInt().toFloat()
        val maxColumn = max(grid.columns - colSpan, 0)
        val column = rawColumn.coerceIn(0f, maxColumn.toFloat()).toInt()
        val usableRows = max(1, grid.rows - carouselRows)
        val maxRow = max(usableRows - rowSpan, 0)
        val firstBottom = max(0, ceil((canvasHeight / 2f - grid.originY) / cell).toInt())
        val minRow = if (landscape) 0 else min(firstBottom, maxRow)
        val row = rawRow.coerceIn(minRow.toFloat(), maxRow.toFloat()).toInt()
        return grid.rect(column, row, colSpan, rowSpan)
    }

    fun aboveCarousel(
        frames: Map<RailID, RailRect>,
        canvasWidth: Float,
        canvasHeight: Float,
        keyboardHeight: Float = 0f,
        reserveBand: Boolean = true,
        pinToBottom: Boolean = true,
    ): Map<RailID, RailRect> {
        if (frames.isEmpty()) return frames
        val lowest = frames.values.maxOf { it.maxY }
        val floor = if (keyboardHeight > 1f || !reserveBand) 12f else carouselBand
        val delta = lowest - (canvasHeight - keyboardHeight - floor)
        if (pinToBottom) {
            if (kotlin.math.abs(delta) <= 0.5f) return frames
        } else if (delta <= 0.5f) {
            return frames
        }
        return frames.mapValues { it.value.offset(0f, -delta) }
    }

    fun combinedControls(
        frames: Map<RailID, RailRect>,
        canvasWidth: Float,
        canvasHeight: Float,
        landscape: Boolean,
    ): Map<RailID, RailRect> {
        val next = frames.toMutableMap()
        val utilities = frames[RailID.Utilities] ?: return frames
        val actions = frames[RailID.Actions] ?: utilities
        val box = utilities.union(actions)
        val combined = RailRect(
            x = box.minX,
            y = min(box.maxY - cell * controlRows, box.minY),
            width = cell,
            height = cell * controlRows,
        )
        next[RailID.Utilities] = snap(combined, canvasWidth, canvasHeight, landscape)
        next.remove(RailID.Actions)
        return next
    }

    fun raised(
        frames: Map<RailID, RailRect>,
        keyboardHeight: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        landscape: Boolean,
    ): Map<RailID, RailRect> {
        if (keyboardHeight <= 1f || frames.isEmpty()) return frames
        val grid = grid(canvasWidth, canvasHeight)
        val ceiling = canvasHeight - keyboardHeight - 12f
        if (ceiling - grid.originY < cell * controlRows) {
            return compactRaised(frames, ceiling, grid.originY, canvasWidth)
        }
        val usableRows = max(1, min(grid.rows, floor((ceiling - grid.originY) / cell).toInt()))
        val speakBox = frames[RailID.Speak]?.let { snap(it, canvasWidth, canvasHeight, landscape) }
        val scrollBox = frames[RailID.Scroll]?.let { snap(it, canvasWidth, canvasHeight, landscape) }
        val utilitiesBox = frames[RailID.Utilities]?.let { snap(it, canvasWidth, canvasHeight, landscape) }
        val actionsBox = frames[RailID.Actions]?.let { snap(it, canvasWidth, canvasHeight, landscape) }
        val controlBox = when {
            utilitiesBox != null && actionsBox != null -> utilitiesBox.union(actionsBox)
            utilitiesBox != null -> utilitiesBox
            actionsBox != null -> actionsBox
            else -> RailRect.Zero
        }
        val occupied = mutableSetOf<Int>()

        fun column(of: RailRect): Int {
            return ((of.minX - grid.originX) / cell).roundToInt().coerceIn(0, max(grid.columns - 1, 0))
        }

        fun firstFreeColumn(leftOf: Int): Int {
            for (candidate in (leftOf - 1) downTo 0) {
                if (candidate !in occupied) return candidate
            }
            for (candidate in 0 until grid.columns) {
                if (candidate !in occupied) return candidate
            }
            return max(leftOf - 1, 0)
        }

        fun place(column: Int, span: Int): RailRect {
            val rows = min(max(1, span), usableRows)
            val row = alignedRow(usableRows, rows, landscape)
            occupied.add(column)
            return grid.rect(column, row, 1, rows)
        }

        val result = mutableMapOf<RailID, RailRect>()
        if (controlBox != RailRect.Zero) {
            result[RailID.Utilities] = place(column(controlBox), min(controlRows, usableRows))
        }
        if (scrollBox != null) {
            val speakWide = (speakBox?.width ?: 0f) / cell >= 1.5f
            if (speakWide) {
                result[RailID.Scroll] = place(
                    column(scrollBox),
                    min(max(1, (scrollBox.height / cell).roundToInt()), usableRows),
                )
            } else {
                val speakMid = speakBox?.midX ?: 0f
                val controlMid = (result[RailID.Utilities] ?: controlBox).midX
                val attachToSpeak = kotlin.math.abs(scrollBox.midX - speakMid) < kotlin.math.abs(scrollBox.midX - controlMid)
                val anchor = if (attachToSpeak) (result[RailID.Speak] ?: speakBox) else result[RailID.Utilities]
                val anchorColumn = anchor?.let { column(it) } ?: column(scrollBox)
                val anchorSpan = max(1, ((anchor ?: scrollBox).height / cell).roundToInt())
                result[RailID.Scroll] = place(firstFreeColumn(anchorColumn), anchorSpan)
            }
        }
        if (speakBox != null) {
            val colSpan = min(max(1, (speakBox.width / cell).roundToInt()), grid.columns)
            val rowSpan = min(max(1, (speakBox.height / cell).roundToInt()), usableRows)
            if (colSpan > 1) {
                var start = 0
                while (start < grid.columns && start in occupied) start += 1
                var end = grid.columns - 1
                while (end > start && end in occupied) end -= 1
                val available = max(1, end - start + 1)
                val cols = min(colSpan, available)
                val column = start + max(0, (available - cols) / 2)
                val row = alignedRow(usableRows, rowSpan, landscape)
                result[RailID.Speak] = grid.rect(column, row, cols, rowSpan)
            } else {
                var speakColumn = column(speakBox)
                if (speakColumn in occupied) speakColumn = firstFreeColumn(speakColumn)
                result[RailID.Speak] = place(speakColumn, rowSpan)
            }
        }
        return aboveCarousel(result, canvasWidth, canvasHeight, keyboardHeight, pinToBottom = !landscape)
    }

    private fun compactRaised(
        frames: Map<RailID, RailRect>,
        ceiling: Float,
        top: Float,
        canvasWidth: Float,
    ): Map<RailID, RailRect> {
        val bandTop = max(6f, top)
        val bandHeight = max(cell, ceiling - bandTop)
        val speakHeight = min(cell, bandHeight)
        val speakY = ceiling - speakHeight
        val control = frames[RailID.Utilities] ?: frames[RailID.Actions]
        val scroll = frames[RailID.Scroll]
        val speak = frames[RailID.Speak]
        val result = mutableMapOf<RailID, RailRect>()
        if (control != null) result[RailID.Utilities] = RailRect(control.minX, bandTop, cell, bandHeight)
        if (scroll != null) result[RailID.Scroll] = RailRect(scroll.minX, bandTop, cell, bandHeight)
        if (speak != null && speak.width <= cell * 1.5f) {
            result[RailID.Speak] = RailRect(speak.minX, bandTop, cell, bandHeight)
            return result
        }
        if (speak != null) {
            val rails = listOfNotNull(result[RailID.Utilities], result[RailID.Scroll])
            val left = rails.minByOrNull { it.minX }
            val right = rails.maxByOrNull { it.minX }
            val speakX = (left?.maxX ?: 0f) + 8f
            val speakMax = (right?.minX ?: canvasWidth) - 8f
            result[RailID.Speak] = RailRect(speakX, speakY, max(speakMax - speakX, cell), speakHeight)
        }
        return result
    }

    private fun remoteDefaults(canvasWidth: Float, canvasHeight: Float, landscape: Boolean): Map<RailID, RailRect> {
        val grid = grid(canvasWidth, canvasHeight)
        val usableRows = max(1, grid.rows - carouselRows)
        val rows = min(controlRows, usableRows)
        val controlRow = alignedRow(usableRows, rows, landscape)
        if (landscape) {
            return mapOf(
                RailID.Utilities to grid.rect(0, controlRow, 1, rows),
                RailID.Actions to grid.rect(0, controlRow + 2, 1, 3),
                RailID.Scroll to grid.rect(max(grid.columns - 2, 0), controlRow, 1, rows),
                RailID.Speak to grid.rect(max(grid.columns - 1, 0), controlRow, 1, rows),
            )
        }
        val speakRows = 1
        val speakRow = max(usableRows - speakRows, 0)
        val speakCols = max(1, grid.columns - 2)
        return mapOf(
            RailID.Utilities to grid.rect(0, controlRow, 1, rows),
            RailID.Actions to grid.rect(0, controlRow + 2, 1, 3),
            RailID.Speak to grid.rect(1, speakRow, speakCols, speakRows),
            RailID.Scroll to grid.rect(max(grid.columns - 1, 0), controlRow, 1, controlRows),
        )
    }

    private fun alignedRow(usableRows: Int, span: Int, landscape: Boolean): Int {
        val room = max(usableRows, 1)
        val height = min(max(span, 1), room)
        if (landscape) {
            return min(room - height, max(0, ((room - height) / 2.0).roundToInt()))
        }
        return max(room - height, 0)
    }

    fun fitSpeak(frames: Map<RailID, RailRect>, canvasWidth: Float): Map<RailID, RailRect> {
        val speak = frames[RailID.Speak] ?: return frames
        if (speak.width <= cell * 2f) return frames
        var minX = speak.minX + speakSideInset
        var maxX = speak.maxX - speakSideInset
        frames[RailID.Scroll]?.let { scroll ->
            val clearance = 8f
            if (scroll.midX < canvasWidth / 2f) {
                minX = max(minX, scroll.maxX + clearance)
            } else {
                maxX = min(maxX, scroll.minX - clearance)
            }
        }
        val next = frames.toMutableMap()
        next[RailID.Speak] = RailRect(minX, speak.minY, max(maxX - minX, cell), speak.height)
        return next
    }
}
