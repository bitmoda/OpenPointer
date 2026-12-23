import SwiftUI
import UIKit

struct FocusCarousel: View {
    var targets: [FocusTarget]
    var favorites: [SavedFocusFavorite]
    var axis: Axis = .horizontal
    var onSelect: (FocusTarget) -> Void
    var onToggleFavorite: (FocusTarget) -> Void
    var onClose: () -> Void = {}

    private let chipWidth: CGFloat = 40
    private let chipHeight: CGFloat = 44
    private let chipLabelSize: CGFloat = 8
    @State private var pinnedCurrent: String?

    var body: some View {
        let favoriteItems = resolvedFavorites
        let recentItems = targets.filter { target in
            !favorites.contains { $0.key == target.identity }
        }

        Group {
            if axis == .vertical {
                VStack(spacing: 6) {
                    closeButton
                    chipScroller(favoriteItems: favoriteItems, recentItems: recentItems)
                }
                .padding(4)
            } else {
                HStack(spacing: 6) {
                    closeButton
                    chipScroller(favoriteItems: favoriteItems, recentItems: recentItems)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: targets) { _, items in
            if let pinned = pinnedCurrent, items.contains(where: { $0.isCurrent && $0.identity == pinned }) {
                pinnedCurrent = nil
            }
        }
    }

    private var closeButton: some View {
        Button {
            Haptics.tap()
            onClose()
        } label: {
            GeometryReader { geo in
                let side = max(1, min(geo.size.width, geo.size.height, 40))
                ZStack {
                    Circle()
                        .fill(Theme.surfaceRaised)
                    Circle()
                        .stroke(Theme.hairline, lineWidth: 0.8)
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
                .frame(width: side, height: side)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .buttonStyle(.plain)
        .frame(width: 40, height: 40)
        .accessibilityLabel("Close Recent Apps")
    }

    @ViewBuilder
    private func chipScroller(favoriteItems: [FocusTarget], recentItems: [FocusTarget]) -> some View {
        if favoriteItems.isEmpty && recentItems.isEmpty {
            Text(axis == .vertical ? "No open apps" : "No recent apps")
                .font(ThemeFont.body(13))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if axis == .vertical {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    chipStack(favoriteItems: favoriteItems, recentItems: recentItems)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chipStack(favoriteItems: favoriteItems, recentItems: recentItems)
                }
            }
        }
    }

    @ViewBuilder
    private func chipStack(favoriteItems: [FocusTarget], recentItems: [FocusTarget]) -> some View {
        ForEach(favoriteItems) { target in
            chipButton(target, favorite: true)
        }
        if !favoriteItems.isEmpty, !recentItems.isEmpty {
            Rectangle()
                .fill(Theme.hairline)
                .frame(maxWidth: axis == .vertical ? .infinity : 1)
                .frame(width: axis == .vertical ? nil : 1, height: axis == .vertical ? 1 : 24)
                .padding(.horizontal, axis == .vertical ? 8 : 0)
        }
        ForEach(recentItems) { target in
            chipButton(target, favorite: false)
        }
    }

    private var resolvedFavorites: [FocusTarget] {
        favorites.compactMap { saved in
            targets.first { $0.identity == saved.key }
        }
    }

    private func chipButton(_ target: FocusTarget, favorite: Bool) -> some View {
        chip(target, favorite: favorite)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel(target.app)
            .onTapGesture {
                pinnedCurrent = target.identity
                onSelect(target)
            }
            .onLongPressGesture(minimumDuration: 0.5) {
                onToggleFavorite(target)
                Haptics.ready()
            }
    }

    private func chip(_ target: FocusTarget, favorite: Bool) -> some View {
        VStack(spacing: 2) {
            icon(for: target, favorite: favorite, side: 20)
            Text(target.app)
                .font(ThemeFont.body(chipLabelSize))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(width: chipWidth, height: chipHeight)
        .glassPlate(radius: 12, interactive: false)
        .overlay {
            if isHighlighted(target) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.row)
            }
        }
    }

    @ViewBuilder
    private func icon(for target: FocusTarget, favorite: Bool, side: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            if let data = target.icon, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: side > 20 ? 7 : 4, style: .continuous))
            } else {
                Text(letter(for: target.app))
                    .font(ThemeFont.body(side > 20 ? 15 : 10))
                    .foregroundStyle(Theme.text)
                    .frame(width: side, height: side)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: side > 20 ? 7 : 4, style: .continuous))
            }
            if favorite {
                Image(systemName: "star.fill")
                    .font(.system(size: side > 20 ? 9 : 7, weight: .bold))
                    .foregroundStyle(Theme.warning)
                    .offset(x: 6, y: -5)
            }
        }
    }

    private func isHighlighted(_ target: FocusTarget) -> Bool {
        if let pinned = pinnedCurrent {
            return target.identity == pinned
        }
        return target.isCurrent
    }

    private func letter(for name: String) -> String {
        String(name.prefix(1)).uppercased()
    }
}
