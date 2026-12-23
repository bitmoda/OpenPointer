import Foundation
import SwiftUI

enum RailID: String, CaseIterable, Identifiable {
    case speak
    case scroll
    case utilities
    case actions

    var id: String { rawValue }
}

struct RailGrid: Equatable {
    var origin: CGPoint
    var columns: Int
    var rows: Int

    var size: CGSize {
        CGSize(width: CGFloat(columns) * RailLayout.cell, height: CGFloat(rows) * RailLayout.cell)
    }

    func rect(column: Int, row: Int, columns: Int = 1, rows: Int) -> CGRect {
        CGRect(
            x: origin.x + CGFloat(column) * RailLayout.cell,
            y: origin.y + CGFloat(row) * RailLayout.cell,
            width: CGFloat(columns) * RailLayout.cell,
            height: CGFloat(rows) * RailLayout.cell
        )
    }
}

enum RailLayout {
    static let cell: CGFloat = 48
    static let controlRows: Int = 5
    static let carouselRows = 0
    static let carouselBand: CGFloat = 68
    static let speakSideInset: CGFloat = 14

    static func defaults(landscape: Bool, canvas: CGSize, rightHanded: Bool = true) -> [RailID: CGRect] {
        let frames = remoteDefaults(canvas, landscape: landscape)
        return rightHanded ? frames : mirrored(frames, in: canvas, landscape: landscape)
    }

    static func mirrored(_ frames: [RailID: CGRect], in canvas: CGSize, landscape: Bool) -> [RailID: CGRect] {
        let grid = grid(in: canvas)
        var result: [RailID: CGRect] = [:]
        for (id, rect) in frames {
            let snapped = snap(rect, in: canvas, landscape: landscape)
            let column = Int(min(max(((snapped.minX - grid.origin.x) / cell).rounded(), 0), CGFloat(max(grid.columns - 1, 0))))
            let row = Int(min(max(((snapped.minY - grid.origin.y) / cell).rounded(), 0), CGFloat(max(grid.rows - 1, 0))))
            let span = max(1, Int((snapped.height / cell).rounded()))
            let widthCols = max(1, Int((snapped.width / cell).rounded()))
            let mirroredColumn = max(grid.columns - widthCols - column, 0)
            result[id] = snap(grid.rect(column: mirroredColumn, row: row, columns: widthCols, rows: span), in: canvas, landscape: landscape)
        }
        return result
    }

    static func grid(in canvas: CGSize) -> RailGrid {
        let columns = max(1, Int(canvas.width / cell))
        let rows = max(1, Int(canvas.height / cell))
        return RailGrid(
            origin: CGPoint(
                x: ((canvas.width - CGFloat(columns) * cell) / 2).rounded(),
                y: ((canvas.height - CGFloat(rows) * cell) / 2).rounded()
            ),
            columns: columns,
            rows: rows
        )
    }

    static func snap(_ rect: CGRect, in canvas: CGSize, landscape: Bool) -> CGRect {
        let grid = grid(in: canvas)
        let rowSpan = min(max(1, Int((rect.height / cell).rounded())), grid.rows)
        let colSpan = min(max(1, Int((rect.width / cell).rounded())), grid.columns)
        let rawColumn = ((rect.minX - grid.origin.x) / cell).rounded()
        let rawRow = ((rect.minY - grid.origin.y) / cell).rounded()
        let maxColumn = max(grid.columns - colSpan, 0)
        let column = Int(min(max(rawColumn, 0), CGFloat(maxColumn)))
        let usableRows = max(1, grid.rows - carouselRows)
        let maxRow = max(usableRows - rowSpan, 0)
        let firstBottom = max(0, Int(ceil((canvas.height / 2 - grid.origin.y) / cell)))
        let minRow = landscape ? 0 : min(firstBottom, maxRow)
        let row = Int(min(max(rawRow, CGFloat(minRow)), CGFloat(maxRow)))
        return grid.rect(column: column, row: row, columns: colSpan, rows: rowSpan)
    }

    static func aboveCarousel(
        _ frames: [RailID: CGRect],
        in canvas: CGSize,
        keyboardHeight: CGFloat = 0,
        reserveBand: Bool = true,
        pinToBottom: Bool = true
    ) -> [RailID: CGRect] {
        guard !frames.isEmpty else { return frames }
        let lowest = frames.values.map(\.maxY).max() ?? 0
        // The keyboard covers the carousel, and speech hides it, so those states only need a small gap.
        let floor = keyboardHeight > 1 || !reserveBand ? 12 : carouselBand
        let delta = lowest - (canvas.height - keyboardHeight - floor)
        if pinToBottom {
            guard abs(delta) > 0.5 else { return frames }
        } else {
            guard delta > 0.5 else { return frames }
        }
        return frames.mapValues { $0.offsetBy(dx: 0, dy: -delta) }
    }

    static func combinedControls(_ frames: [RailID: CGRect], in canvas: CGSize, landscape: Bool) -> [RailID: CGRect] {
        var next = frames
        guard let utilities = frames[.utilities] else { return frames }
        let actions = frames[.actions] ?? utilities
        let box = utilities.union(actions)
        let combined = CGRect(
            x: box.minX,
            y: min(box.maxY - cell * CGFloat(controlRows), box.minY),
            width: cell,
            height: cell * CGFloat(controlRows)
        )
        next[.utilities] = snap(combined, in: canvas, landscape: landscape)
        next.removeValue(forKey: .actions)
        return next
    }

    /// Keyboard layout: merge the two icon pills into one bar, lift everything above the keys,
    /// and park the scrollbar in the first free column to the left of speak or that combined bar.
    static func raised(
        _ frames: [RailID: CGRect],
        keyboardHeight: CGFloat,
        in canvas: CGSize,
        landscape: Bool
    ) -> [RailID: CGRect] {
        guard keyboardHeight > 1, !frames.isEmpty else { return frames }

        let grid = grid(in: canvas)
        let ceiling = canvas.height - keyboardHeight - 12
        // Landscape with the keyboard open is shorter than five 44pt rows. Keep every
        // control on screen by letting the side rails share the band above the keys.
        if ceiling - grid.origin.y < cell * CGFloat(controlRows) {
            return compactRaised(frames, ceiling: ceiling, top: grid.origin.y, in: canvas)
        }
        let usableRows = max(1, min(grid.rows, Int(floor((ceiling - grid.origin.y) / cell))))

        let speakBox = frames[.speak].map { snap($0, in: canvas, landscape: landscape) }
        let scrollBox = frames[.scroll].map { snap($0, in: canvas, landscape: landscape) }
        let utilitiesBox = frames[.utilities].map { snap($0, in: canvas, landscape: landscape) }
        let actionsBox = frames[.actions].map { snap($0, in: canvas, landscape: landscape) }

        let controlBox: CGRect = {
            switch (utilitiesBox, actionsBox) {
            case let (utilities?, actions?): return utilities.union(actions)
            case let (utilities?, nil): return utilities
            case let (nil, actions?): return actions
            default: return .zero
            }
        }()

        var occupied = Set<Int>()

        func column(of rect: CGRect) -> Int {
            Int(min(max(((rect.minX - grid.origin.x) / cell).rounded(), 0), CGFloat(max(grid.columns - 1, 0))))
        }

        func firstFreeColumn(leftOf anchor: Int) -> Int {
            for candidate in stride(from: anchor - 1, through: 0, by: -1) where !occupied.contains(candidate) {
                return candidate
            }
            for candidate in 0..<grid.columns where !occupied.contains(candidate) {
                return candidate
            }
            return max(anchor - 1, 0)
        }

        func place(column: Int, span: Int) -> CGRect {
            let rows = min(max(1, span), usableRows)
            let row = alignedRow(usableRows: usableRows, span: rows, landscape: landscape)
            occupied.insert(column)
            return grid.rect(column: column, row: row, rows: rows)
        }

        var result: [RailID: CGRect] = [:]

        if controlBox != .zero {
            let combinedSpan = min(controlRows, usableRows)
            result[.utilities] = place(column: column(of: controlBox), span: combinedSpan)
        }

        if let scrollBox {
            let speakWide = speakBox.map { $0.width / cell >= 1.5 } ?? false
            if speakWide {
                result[.scroll] = place(column: column(of: scrollBox), span: min(max(1, Int((scrollBox.height / cell).rounded())), usableRows))
            } else {
                let speakMid = speakBox?.midX ?? 0
                let controlMid = (result[.utilities] ?? controlBox).midX
                let attachToSpeak = abs(scrollBox.midX - speakMid) < abs(scrollBox.midX - controlMid)
                let anchor = attachToSpeak ? (result[.speak] ?? speakBox) : result[.utilities]
                let anchorColumn = anchor.map { column(of: $0) } ?? column(of: scrollBox)
                let anchorSpan = max(1, Int(((anchor ?? scrollBox).height / cell).rounded()))
                result[.scroll] = place(column: firstFreeColumn(leftOf: anchorColumn), span: anchorSpan)
            }
        }

        if let speakBox {
            let colSpan = min(max(1, Int((speakBox.width / cell).rounded())), grid.columns)
            let rowSpan = min(max(1, Int((speakBox.height / cell).rounded())), usableRows)
            if colSpan > 1 {
                var start = 0
                while start < grid.columns, occupied.contains(start) { start += 1 }
                var end = grid.columns - 1
                while end > start, occupied.contains(end) { end -= 1 }
                let available = max(1, end - start + 1)
                let cols = min(colSpan, available)
                let column = start + max(0, (available - cols) / 2)
                let row = alignedRow(usableRows: usableRows, span: rowSpan, landscape: landscape)
                result[.speak] = grid.rect(column: column, row: row, columns: cols, rows: rowSpan)
            } else {
                var speakColumn = column(of: speakBox)
                if occupied.contains(speakColumn) {
                    speakColumn = firstFreeColumn(leftOf: speakColumn)
                }
                result[.speak] = place(column: speakColumn, span: rowSpan)
            }
        }

        return aboveCarousel(result, in: canvas, keyboardHeight: keyboardHeight, pinToBottom: !landscape)
    }

    /// Side rails fill the band above the keyboard. Portrait speak stays on the bottom row;
    /// landscape speak stays a vertical column beside the scroll bar.
    private static func compactRaised(
        _ frames: [RailID: CGRect],
        ceiling: CGFloat,
        top: CGFloat,
        in canvas: CGSize
    ) -> [RailID: CGRect] {
        let bandTop = max(6, top)
        let bandHeight = max(cell, ceiling - bandTop)
        let speakHeight = min(cell, bandHeight)
        let speakY = ceiling - speakHeight

        let control = frames[.utilities] ?? frames[.actions]
        let scroll = frames[.scroll]
        let speak = frames[.speak]
        var result: [RailID: CGRect] = [:]
        if let control {
            result[.utilities] = CGRect(x: control.minX, y: bandTop, width: cell, height: bandHeight)
        }
        if let scroll {
            result[.scroll] = CGRect(x: scroll.minX, y: bandTop, width: cell, height: bandHeight)
        }
        if let speak, speak.width <= cell * 1.5 {
            result[.speak] = CGRect(x: speak.minX, y: bandTop, width: cell, height: bandHeight)
            return result
        }
        if speak != nil {
            let rails = [result[.utilities], result[.scroll]].compactMap { $0 }
            let left = rails.min(by: { $0.minX < $1.minX })
            let right = rails.max(by: { $0.minX < $1.minX })
            let speakX = (left?.maxX ?? 0) + 8
            let speakMax = (right?.minX ?? canvas.width) - 8
            result[.speak] = CGRect(
                x: speakX,
                y: speakY,
                width: max(speakMax - speakX, cell),
                height: speakHeight
            )
        }
        return result
    }

    /// Portrait keeps the controls along the bottom. Landscape centers the side controls,
    /// scrollbar, and speak column. Speak stays on the outer side of the scrollbar.
    private static func remoteDefaults(_ canvas: CGSize, landscape: Bool) -> [RailID: CGRect] {
        let grid = grid(in: canvas)
        let usableRows = max(1, grid.rows - carouselRows)
        let rows = min(controlRows, usableRows)
        let controlRow = alignedRow(usableRows: usableRows, span: rows, landscape: landscape)
        if landscape {
            return [
                .utilities: grid.rect(column: 0, row: controlRow, rows: rows),
                .actions: grid.rect(column: 0, row: controlRow + 2, rows: 3),
                .scroll: grid.rect(column: max(grid.columns - 2, 0), row: controlRow, rows: rows),
                .speak: grid.rect(column: max(grid.columns - 1, 0), row: controlRow, rows: rows)
            ]
        }
        let speakRows = 1
        let speakRow = max(usableRows - speakRows, 0)
        let speakCols = max(1, grid.columns - 2)
        return [
            .utilities: grid.rect(column: 0, row: controlRow, rows: rows),
            .actions: grid.rect(column: 0, row: controlRow + 2, rows: 3),
            .speak: grid.rect(column: 1, row: speakRow, columns: speakCols, rows: speakRows),
            .scroll: grid.rect(column: max(grid.columns - 1, 0), row: controlRow, rows: controlRows)
        ]
    }

    /// Landscape bars sit in the middle of the available rows. Portrait bars sit on the bottom.
    private static func alignedRow(usableRows: Int, span: Int, landscape: Bool) -> Int {
        let room = max(usableRows, 1)
        let height = min(max(span, 1), room)
        if landscape {
            return min(room - height, max(0, Int((Double(room - height) / 2).rounded())))
        }
        return max(room - height, 0)
    }

    static func fitSpeak(_ frames: [RailID: CGRect], in canvas: CGSize) -> [RailID: CGRect] {
        guard let speak = frames[.speak], speak.width > cell * 2 else { return frames }
        var minX = speak.minX + speakSideInset
        var maxX = speak.maxX - speakSideInset
        if let scroll = frames[.scroll] {
            let clearance: CGFloat = 8
            if scroll.midX < canvas.width / 2 {
                minX = max(minX, scroll.maxX + clearance)
            } else {
                maxX = min(maxX, scroll.minX - clearance)
            }
        }
        var next = frames
        next[.speak] = CGRect(x: minX, y: speak.minY, width: max(maxX - minX, cell), height: speak.height)
        return next
    }
}
