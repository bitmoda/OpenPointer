import SwiftUI

/// Full-screen wait while the saved computer connection is coming up.
struct ConnectingSplashView: View {
    var computerName: String?

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ProgressView()
                .controlSize(.large)
                .tint(Theme.accent)
            Text("Connecting")
                .font(ThemeFont.display(28))
                .foregroundStyle(Theme.text)
            Text(detail)
                .font(ThemeFont.body(16))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassBackground())
    }

    private var detail: String {
        if let computerName, !computerName.isEmpty {
            return "Looking for \(computerName)"
        }
        return "Looking for your computer"
    }
}
