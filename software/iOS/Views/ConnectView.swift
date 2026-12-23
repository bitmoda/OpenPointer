import SwiftUI

struct ConnectView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            if model.settings.savedComputers.isEmpty || scanning {
                PairScanView(
                    onClose: {
                        if scanning, !model.settings.savedComputers.isEmpty {
                            scanning = false
                        } else {
                            dismiss()
                        }
                    },
                    onPaired: { dismiss() }
                )
            } else {
                MachinesView(
                    showsClose: true,
                    onClose: { dismiss() },
                    onScan: {
                        model.connection.beginPairScan()
                        scanning = true
                    }
                )
            }
        }
    }
}
