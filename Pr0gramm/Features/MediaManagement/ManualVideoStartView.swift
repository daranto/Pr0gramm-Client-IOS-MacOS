// Pr0gramm/Pr0gramm/Features/MediaManagement/ManualVideoStartView.swift

import SwiftUI
import Kingfisher

/// Stands in for a video that data saving has not loaded. Tapping it loads and starts the video.
struct ManualVideoStartView: View {
    let item: Item
    let onStart: () -> Void

    var body: some View {
        Button(action: onStart) {
            Color.black
                .overlay {
                    // The thumbnail is tiny and square. Blurred, it hints at the content without looking broken.
                    KFImage(item.thumbnailUrl)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 14)
                        .opacity(0.6)
                }
                .clipped()
                .overlay {
                    VStack(spacing: 12) {
                        Image(systemName: "play.fill")
                            .font(.title)
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(.black.opacity(0.55), in: .circle)
                        Label("Datensparmodus", systemImage: "leaf.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.55), in: .capsule)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Video laden und abspielen")
        .accessibilityHint("Der Datensparmodus ist aktiv.")
    }
}
