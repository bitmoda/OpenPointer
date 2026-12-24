import SwiftUI

struct PreviewHistoryMenu: View {
    @ObservedObject var history: PreviewHistoryStore
    var onSelect: (PreviewHistoryItem) -> Void
    var onClose: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("History")
                        .font(ThemeFont.display(22))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Button {
                        Haptics.tap()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Theme.surfaceRaised))
                            .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close history")
                }

                if history.items.isEmpty {
                    Text("Your text previews appear here.")
                        .font(ThemeFont.body(15))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(history.items) { item in
                                Button {
                                    Haptics.tap()
                                    onSelect(item)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.text)
                                            .font(ThemeFont.body(15))
                                            .foregroundStyle(Theme.text)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(3)
                                        Text(item.insertMode == .replace ? "Replace" : "Insert")
                                            .font(ThemeFont.body(12))
                                            .foregroundStyle(Theme.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Theme.row)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(Theme.hairline, lineWidth: 0.8)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(item.text)
                                .accessibilityHint("Open this preview")
                            }
                        }
                        .padding(.trailing, 14)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
