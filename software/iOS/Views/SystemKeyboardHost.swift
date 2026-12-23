import SwiftUI
import UIKit

struct KeyboardToggleButton: View {
    @Binding var isActive: Bool

    var body: some View {
        Button {
            isActive.toggle()
        } label: {
            Image(systemName: isActive ? "keyboard.chevron.compact.down" : "keyboard")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isActive ? "Hide Keyboard" : "Keyboard")
    }
}

/// Owns the system text field so bar layout changes cannot dismiss the keyboard.
struct KeyboardFocusHost: UIViewRepresentable {
    @Binding var isActive: Bool
    var onText: (String) -> Void
    var onDelete: () -> Void
    var onReturn: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isActive: $isActive, onText: onText, onDelete: onDelete, onReturn: onReturn)
    }

    func makeUIView(context: Context) -> KeyboardHostView {
        let view = KeyboardHostView()
        view.coordinator = context.coordinator
        view.field.delegate = context.coordinator
        view.field.onDelete = { context.coordinator.onDelete() }
        view.field.text = KeyboardField.sentinel
        return view
    }

    func updateUIView(_ uiView: KeyboardHostView, context: Context) {
        context.coordinator.isActive = $isActive
        context.coordinator.onText = onText
        context.coordinator.onDelete = onDelete
        context.coordinator.onReturn = onReturn
        uiView.coordinator = context.coordinator
        uiView.field.onDelete = { context.coordinator.onDelete() }
        uiView.syncFocus(isActive: isActive)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: KeyboardHostView, context: Context) -> CGSize {
        CGSize(width: 1, height: 1)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var isActive: Binding<Bool>
        var onText: (String) -> Void
        var onDelete: () -> Void
        var onReturn: () -> Void

        init(
            isActive: Binding<Bool>,
            onText: @escaping (String) -> Void,
            onDelete: @escaping () -> Void,
            onReturn: @escaping () -> Void
        ) {
            self.isActive = isActive
            self.onText = onText
            self.onDelete = onDelete
            self.onReturn = onReturn
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if string == "\n" {
                onReturn()
                textField.text = KeyboardField.sentinel
                return false
            }
            if string.isEmpty {
                onDelete()
                textField.text = KeyboardField.sentinel
                return false
            }
            onText(string)
            textField.text = KeyboardField.sentinel
            return false
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            onReturn()
            return false
        }
    }
}

final class KeyboardHostView: UIView {
    let field = KeyboardField()
    var coordinator: KeyboardFocusHost.Coordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        field.alpha = 0.01
        field.isUserInteractionEnabled = false
        addSubview(field)
        field.onDismiss = { [weak self] in
            self?.coordinator?.isActive.wrappedValue = false
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        field.frame = CGRect(x: 0, y: 0, width: max(bounds.width, 1), height: max(bounds.height, 1))
    }

    func syncFocus(isActive: Bool) {
        if isActive {
            if !field.isFirstResponder {
                focusKeyboard()
            }
        } else if field.isFirstResponder {
            _ = field.resignFirstResponder()
        }
    }

    func focusKeyboard() {
        field.text = KeyboardField.sentinel
        attemptFocus(retries: 12)
    }

    private func attemptFocus(retries: Int) {
        field.window?.makeKey()
        if field.becomeFirstResponder() {
            return
        }
        guard retries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self, self.coordinator?.isActive.wrappedValue == true else { return }
            self.attemptFocus(retries: retries - 1)
        }
    }
}

final class KeyboardField: UITextField {
    static let sentinel = "\u{200B}"

    var onDismiss: (() -> Void)?
    var onDelete: (() -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override func caretRect(for position: UITextPosition) -> CGRect { .zero }

    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }

    override func deleteBackward() {
        onDelete?()
        text = Self.sentinel
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            onDismiss?()
        }
        return resigned
    }
}
