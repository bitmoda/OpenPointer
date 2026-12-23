import SwiftUI

struct CalibrationView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.ready

    enum Phase {
        case ready
        case holding
        case done
    }

    var body: some View {
        VStack(spacing: 22) {
            Text("Air Mouse Calibration")
                .font(ThemeFont.display(24))
                .foregroundStyle(Theme.text)

            Text(instruction)
                .font(ThemeFont.body(16))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)

            Spacer()

            Image(systemName: phase == .done ? "checkmark.circle.fill" : "dot.scope")
                .font(.system(size: 56, weight: .medium))
                .foregroundStyle(phase == .done ? Theme.connected : Theme.accent)

            Spacer()

            Button(action: calibrate) {
                Text(buttonTitle)
                    .font(ThemeFont.body(17))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(phase == .done ? Theme.connected : Theme.accent)
        }
        .padding(28)
        .background(GlassBackground())
    }

    private var instruction: String {
        switch phase {
        case .ready:
            return "Point your phone at the center of the screen, then tap Calibrate and keep it still."
        case .holding:
            return "Keep the phone still…"
        case .done:
            return "Centered. You can recenter anytime with a three-finger tap."
        }
    }

    private var buttonTitle: String {
        switch phase {
        case .ready: return "Calibrate"
        case .holding: return "Hold still"
        case .done: return "Done"
        }
    }

    private func calibrate() {
        switch phase {
        case .ready:
            phase = .holding
            model.calibrateAirMouse()
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                phase = .done
            }
        case .holding:
            break
        case .done:
            dismiss()
        }
    }
}
