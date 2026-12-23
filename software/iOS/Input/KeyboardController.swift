import Foundation
import UIKit

@MainActor
final class KeyboardController {
    private let connection: ConnectionManager

    init(connection: ConnectionManager) {
        self.connection = connection
    }

    func press(_ key: String, modifiers: [ModifierName] = []) {
        connection.sendKey(key, modifiers: modifiers)
    }

    func enter() { press("ENTER") }
    func backspace() { press("BACKSPACE") }
    func space() { press("SPACE") }

    func typeCharacters(_ text: String) {
        guard !text.isEmpty else { return }
        if text.allSatisfy(\.isNewline) {
            enter()
            return
        }
        if text.allSatisfy(\.isWhitespace) {
            for _ in text { space() }
            return
        }
        connection.sendTypedText(text)
    }

    func sendPhoto(_ image: UIImage) {
        guard let data = PhotoPayload.jpeg(from: image) else { return }
        connection.sendImage(data)
    }

    /// Command-Space on a Mac. The Windows key on a PC. The Super key on Linux.
    /// An older Mac companion does not report its platform, so that case uses
    /// the Mac combination.
    func openSearch() {
        if connection.computerPlatform == "windows" || connection.computerPlatform == "linux" {
            connection.sendKey("META")
        } else {
            connection.sendKey("SPACE", modifiers: [.meta])
        }
    }
}

enum PhotoPayload {
    static func jpeg(from image: UIImage) -> Data? {
        let maxSide: CGFloat = 1600
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        var quality: CGFloat = 0.76
        var data = rendered.jpegData(compressionQuality: quality)
        while let bytes = data, bytes.count > 1_250_000, quality > 0.38 {
            quality -= 0.12
            data = rendered.jpegData(compressionQuality: quality)
        }
        return data
    }
}
