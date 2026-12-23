import SwiftUI

enum CompanionChrome {
    static let accent = Color(red: 0.384, green: 0.659, blue: 0.941)
}

struct CompanionBrandLockup: View {
    var detail: String

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image("Mark")
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("OpenPointer")
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("OpenPointer, \(detail)")
    }
}
