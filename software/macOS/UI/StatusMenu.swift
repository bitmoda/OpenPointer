import AppKit
import SwiftUI

struct StatusMenu: View {
    @EnvironmentObject private var model: CompanionModel

    private let qrSide: CGFloat = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            PairingQRView(
                settings: model.settings,
                port: model.listeningPort,
                side: qrSide,
                showsCaption: false
            )
            .frame(maxWidth: .infinity)
            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: qrSide + 16, alignment: .leading)
            }
        }
        .padding(14)
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 8) {
            CompanionBrandLockup(detail: headerDetail)
            Spacer(minLength: 8)
            toolbarButton("gearshape", "Settings") {
                CompanionSettingsPresenter.show(model: model)
            }
            if !model.canControlInput {
                toolbarButton("hand.raised", "Enable Accessibility") {
                    model.revealAccessibilitySettings()
                }
            }
            if model.hasClient {
                toolbarButton("iphone.slash", "Disconnect iPhone") {
                    model.disconnectClient()
                }
            }
            toolbarButton("power", "Quit OpenPointer Companion") {
                model.quit()
            }
        }
        .frame(width: qrSide + 16, alignment: .leading)
    }

    private var headerDetail: String {
        if model.hasClient, !model.clientName.isEmpty {
            return model.clientName
        }
        return model.statusLine
    }

    private func toolbarButton(_ systemName: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
