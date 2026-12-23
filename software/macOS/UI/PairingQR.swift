import AppKit
import CoreImage
import SwiftUI

enum PairingQR {
    private static var cacheKey = ""
    private static var cache: NSImage?

    static func image(for string: String, side: CGFloat) -> NSImage? {
        let key = "\(string)|\(Int(side.rounded()))"
        if key == cacheKey, let cache { return cache }
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator")
        else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent
        let modules = Int(extent.width.rounded())
        guard modules > 0, extent.height > 0 else { return nil }
        let quietModules = 4
        let totalModules = modules + quietModules * 2
        let pixelsPerModule = max(2, Int((side * 2) / CGFloat(totalModules)))
        let quietPixels = quietModules * pixelsPerModule
        let codePixels = modules * pixelsPerModule
        let totalPixels = codePixels + quietPixels * 2
        let shifted = output.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
        let scaled = shifted.transformed(by: CGAffineTransform(scaleX: CGFloat(pixelsPerModule), y: CGFloat(pixelsPerModule)))
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        guard let code = context.createCGImage(scaled, from: CGRect(x: 0, y: 0, width: codePixels, height: codePixels)) else { return nil }
        guard let canvas = CGContext(
            data: nil,
            width: totalPixels,
            height: totalPixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        canvas.interpolationQuality = .none
        canvas.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: totalPixels, height: totalPixels))
        canvas.draw(code, in: CGRect(x: quietPixels, y: quietPixels, width: codePixels, height: codePixels))
        guard let full = canvas.makeImage() else { return nil }
        let points = CGFloat(totalPixels) / 2
        let image = NSImage(cgImage: full, size: NSSize(width: points, height: points))
        image.isTemplate = false
        cacheKey = key
        cache = image
        return image
    }
}

struct PairingQRView: View {
    @ObservedObject var settings: CompanionSettings
    var port: Int
    var side: CGFloat = 180
    var showsCaption: Bool = true

    var body: some View {
        let hosts = LocalAddress.allIPv4().map(\.ip)
        let ticket = PairingTicket(
            name: settings.computerName,
            port: port,
            code: settings.pin,
            hosts: hosts,
            computerId: settings.computerId,
            platform: "macos"
        )
        if let text = ticket.urlString, let image = PairingQR.image(for: text, side: side) {
            VStack(alignment: showsCaption ? .leading : .center, spacing: 8) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .padding(8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                if showsCaption {
                    Text(hosts.isEmpty
                         ? "Scan this in the iPhone app to pair over Bluetooth."
                         : "Scan this in the iPhone app to pair. Wi-Fi is used when both are on the same network.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Text("The pairing code is not ready yet.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
