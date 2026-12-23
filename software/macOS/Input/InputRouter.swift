import Foundation

final class InputRouter: @unchecked Sendable {
    private let mouse: MacMouseController
    private let keyboard = MacKeyboardController()
    private let audio = MacAudioController()

    init(mouse: MacMouseController) {
        self.mouse = mouse
    }

    func restoreAudio() {
        audio.restoreIfNeeded()
    }

    /// Let go of anything the phone left held when its session ends or is replaced.
    func releaseHeldInput() {
        mouse.flushMoves()
        mouse.releaseButtons()
        mouse.cancelTapAnchor()
    }

    func handle(_ command: Command) {
        switch command {
        case .mouseMove(let dx, let dy):
            mouse.enqueueMove(dx: dx, dy: dy)
        case .mouseClick(let button, let count):
            mouse.flushMoves()
            mouse.click(button: button, count: count)
        case .tapAnchor:
            mouse.noteTapAnchor()
        case .tapRestore:
            mouse.restoreTapAnchor()
        case .tapCancel:
            mouse.cancelTapAnchor()
        case .mouseDown(let button):
            mouse.flushMoves()
            mouse.down(button: button)
        case .mouseUp(let button):
            mouse.flushMoves()
            mouse.up(button: button)
        case .scroll(let dx, let dy):
            mouse.flushMoves()
            mouse.scrollAtCursor(dx: dx, dy: dy)
        case .text(let text, let mode):
            keyboard.type(text, mode: mode)
        case .key(let key, let modifiers):
            keyboard.press(key, modifiers: modifiers)
        case .undoInsert:
            keyboard.undoInsert()
        case .image(_, let data):
            keyboard.pasteImage(data)
        case .search:
            keyboard.openSearch()
        case .mute(let on):
            audio.setSessionMuted(on)
        default:
            break
        }
    }
}
