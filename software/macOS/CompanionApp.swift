import AppKit
import SwiftUI

@main
struct CompanionApp: App {
    @StateObject private var model = CompanionModel()

    var body: some Scene {
        MenuBarExtra {
            StatusMenu()
                .environmentObject(model)
        } label: {
            MenuBarIcon(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var model: CompanionModel

    var body: some View {
        Image(nsImage: MenuBarMarkImage.make(connected: model.hasClient))
    }
}

private enum MenuBarMarkImage {
    static var side: CGFloat {
        min(18, max(14, NSStatusBar.system.thickness - 6))
    }

    static func make(connected: Bool) -> NSImage {
        let side = Self.side
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            draw(in: rect, connected: connected)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "OpenPointer"
        return image
    }

    private static let cropOrigin: CGFloat = 164
    private static let cropSize: CGFloat = 696
    private static let center: CGFloat = 512
    private static let outerRadius: CGFloat = 334
    private static let innerRadius: CGFloat = 169.2359
    private static let joinRadius: CGFloat = 172.6206
    private static let tip = CGPoint(x: 275.8263, y: 275.8263)
    private static let lineA = CGPoint(x: 348.0866, y: 554.1852)
    private static let joinA = CGPoint(x: 353.5395, y: 571.4228)
    private static let joinB = CGPoint(x: 571.4228, y: 353.5395)
    private static let lineB = CGPoint(x: 554.1852, y: 348.0866)
    private static let joinCenterA = CGPoint(x: 515.1692, y: 510.8115)
    private static let joinCenterB = CGPoint(x: 510.8115, y: 515.1692)

    static func draw(in rect: NSRect, connected: Bool) {
        let side = min(rect.width, rect.height)
        guard side > 0, let context = NSGraphicsContext.current else { return }

        NSGraphicsContext.saveGraphicsState()
        context.cgContext.setAlpha(connected ? 1 : 0.45)

        let scale = side / cropSize
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + (x - cropOrigin) * scale,
                y: rect.minY + side - (y - cropOrigin) * scale
            )
        }

        let c = point(center, center)
        let outer = outerRadius * scale
        let inner = innerRadius * scale

        func angle(_ p: CGPoint, around center: CGPoint) -> CGFloat {
            atan2(p.y - center.y, p.x - center.x) * 180 / .pi
        }

        let joinA = point(Self.joinA.x, Self.joinA.y)
        let joinB = point(Self.joinB.x, Self.joinB.y)
        let joinCenterA = point(Self.joinCenterA.x, Self.joinCenterA.y)
        let joinCenterB = point(Self.joinCenterB.x, Self.joinCenterB.y)
        let joinRadius = Self.joinRadius * scale
        // Same silhouette as the mark: the ring, with the droplet cut out of it.
        let mark = NSBezierPath()
        mark.appendOval(in: CGRect(x: c.x - outer, y: c.y - outer, width: outer * 2, height: outer * 2))
        mark.move(to: point(tip.x, tip.y))
        mark.line(to: point(lineA.x, lineA.y))
        mark.appendArc(
            withCenter: joinCenterA,
            radius: joinRadius,
            startAngle: angle(point(lineA.x, lineA.y), around: joinCenterA),
            endAngle: angle(joinA, around: joinCenterA),
            clockwise: false
        )
        mark.appendArc(
            withCenter: c,
            radius: inner,
            startAngle: angle(joinA, around: c),
            endAngle: angle(joinB, around: c),
            clockwise: false
        )
        mark.appendArc(
            withCenter: joinCenterB,
            radius: joinRadius,
            startAngle: angle(joinB, around: joinCenterB),
            endAngle: angle(point(lineB.x, lineB.y), around: joinCenterB),
            clockwise: false
        )
        mark.close()
        mark.windingRule = .evenOdd
        NSColor.black.setFill()
        mark.fill()

        NSGraphicsContext.restoreGraphicsState()
    }
}
