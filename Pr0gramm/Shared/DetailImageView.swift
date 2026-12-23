// Pr0gramm/Pr0gramm/Shared/DetailImageView.swift

import SwiftUI
import Kingfisher
import os

// MARK: - DetailImageView
@MainActor
struct DetailImageView: View {
    let item: Item
    let logger: Logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "DetailImageView")
    let horizontalSizeClass: UserInterfaceSizeClass?
    @Binding var fullscreenImageTarget: FullscreenImageTarget?

    var body: some View {
        Group {
            if item.image.lowercased().hasSuffix(".gif") {
                KFAnimatedImage(item.imageUrl)
                    .placeholder { Rectangle().fill(.secondary.opacity(0.1)).overlay(ProgressView()) }
                    .onFailure { error in logger.error("Failed to load animated image for item \(item.id): \(error.localizedDescription)") }
                    .cancelOnDisappear(false)
                    .configure { view in
                        view.contentMode = .scaleAspectFit
                        view.framePreloadCount = 3
                    }
                    .scaledToFit()
            } else {
                KFImage(item.imageUrl)
                    .placeholder { Rectangle().fill(.secondary.opacity(0.1)).overlay(ProgressView()) }
                    .onFailure { error in logger.error("Failed to load image for item \(item.id): \(error.localizedDescription)") }
                    .cancelOnDisappear(false)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .id(item.id)
        .background(Color.black)
        .clipped()
        .onTapGesture {
            if !item.isVideo {
                logger.info("Image tapped for item \(item.id), setting fullscreen target.")
                fullscreenImageTarget = FullscreenImageTarget(item: item)
            }
        }
        .accessibilityAddTraits(item.isVideo ? [] : .isButton)
        .disabled(item.isVideo)
    }
}
