import SwiftUI

struct PointingCalibrationView: View {
    @EnvironmentObject private var model: AppModel
    @State private var index = 0
    @State private var message = "Stand where you usually use the phone. Point the top of the phone at this computer, hold still, then tap Save."
    @State private var saving = false
    @State private var aimReady = false

    var body: some View {
        VStack(spacing: 22) {
            Text("Pointing Calibration")
                .font(ThemeFont.display(24))
                .foregroundStyle(Theme.text)

            Text(computerName)
                .font(ThemeFont.body(20))
                .foregroundStyle(Theme.accent)

            Text(instruction)
                .font(ThemeFont.body(16))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)

            Spacer()

            Image(systemName: finished ? "checkmark.circle.fill" : "location.north.line")
                .font(.system(size: 56, weight: .medium))
                .foregroundStyle(finished ? Theme.connected : Theme.accent)

            Spacer()

            Text(progress)
                .font(ThemeFont.body(13))
                .foregroundStyle(Theme.secondary)

            Button(action: save) {
                Text(finished ? "Done" : (saving ? "Hold still…" : "Save"))
                    .font(ThemeFont.body(17))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(finished ? Theme.connected : Theme.accent)
            .disabled(saving)

            if !finished {
                Button("Skip") {
                    advance()
                }
                .font(ThemeFont.body(15))
                .foregroundStyle(Theme.secondary)
            }
        }
        .padding(28)
        .background(GlassBackground())
        .onAppear {
            model.airMouse.start()
        }
        .task {
            while !Task.isCancelled {
                aimReady = model.airMouse.currentAim() != nil
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private var ids: [String] { model.pointingCalibrationIds }

    private var finished: Bool { index >= ids.count }

    private var computerName: String {
        guard !finished, let computer = model.settings.computer(id: ids[index]) else {
            return "All set"
        }
        return computer.name
    }

    private var instruction: String {
        if finished { return message }
        if !aimReady {
            return "Move the phone in a figure eight so it can sense direction, then point at this computer and hold still."
        }
        return message
    }

    private var progress: String {
        guard !ids.isEmpty else { return "" }
        if finished { return "Point at a computer, then hold to control it." }
        return "Computer \(index + 1) of \(ids.count)"
    }

    private func save() {
        if finished {
            model.finishPointingCalibration()
            return
        }
        let computerId = ids[index]
        saving = true
        Task {
            let result = await model.capturePointingCalibration(for: computerId)
            saving = false
            switch result {
            case .saved:
                advance()
            case .moved:
                message = "Hold the phone still while it records this direction, then tap Save again."
            case .notReady:
                message = "The phone could not read its compass yet. Move it in a figure eight, then point at this computer and tap Save again."
            }
        }
    }

    private func advance() {
        index += 1
        if finished {
            let overlapping = AimMath.overlappingNames(model.settings.savedComputers)
            if overlapping.isEmpty {
                message = "Point at a computer, then hold to control it. Let go before you choose another."
            } else {
                message = "\(overlapping.joined(separator: " and ")) sit close together from here. Recalibrate from your usual spot, pointing clearly at each screen."
            }
        } else {
            message = "Stand where you usually use the phone. Point the top of the phone at this computer, hold still, then tap Save."
        }
    }
}
