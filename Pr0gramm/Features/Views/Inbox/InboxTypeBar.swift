// Pr0gramm/Pr0gramm/Features/Views/Inbox/InboxTypeBar.swift

import SwiftUI

/// Switches between the kinds of inbox messages. Every kind shows its own unread badge.
struct InboxTypeBar: View {
    @Binding var selection: InboxViewMessageType
    let counts: InboxUnreadCounts

    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(InboxViewMessageType.allCases) { type in
                button(for: type)
            }
        }
        .padding(4)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 18))
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func button(for type: InboxViewMessageType) -> some View {
        let isSelected = selection == type
        let unread = type.unreadCount(in: counts)

        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selection = type }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: type.systemImage)
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.body)
                    .frame(height: 22)
                    .overlay(alignment: .topTrailing) {
                        if unread > 0 {
                            InboxCountBadge(count: unread)
                                .fixedSize()
                                .offset(x: 13, y: -6)
                        }
                    }
                Text(type.baseDisplayName)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(uiColor: .systemBackground))
                        .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                        .matchedGeometryEffect(id: "selection", in: selectionNamespace)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(type.baseDisplayName)
        .accessibilityValue(unread > 0 ? "\(unread) ungelesen" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct InboxCountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.red, in: .capsule)
            .fixedSize()
    }
}
