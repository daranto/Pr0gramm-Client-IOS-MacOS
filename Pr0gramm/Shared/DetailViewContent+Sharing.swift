// Pr0gramm/Pr0gramm/Shared/DetailViewContent+Sharing.swift

import SwiftUI
import Kingfisher
import os

/// Sharing and copying.
extension DetailViewContent {
    func triggerCopyFeedback(message: String) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            copyFeedbackMessage = message
        }
        
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 0.3)) {
                if copyFeedbackMessage == message {
                    copyFeedbackMessage = nil
                }
            }
        }
    }
    
    func prepareAndShareMedia() async {
        guard let mediaUrl = item.imageUrl else {
            DetailViewContent.logger.error("Cannot share media: URL is nil for item \(item.id)")
            sharePreparationError = "Medien-URL nicht verfügbar."
            return
        }

        isPreparingShare = true
        sharePreparationError = nil
        defer {
            isPreparingShare = false
        }

        if item.isVideo {
            DetailViewContent.logger.info("Attempting to download video for sharing from URL: \(mediaUrl.absoluteString)")
            do {
                let temporaryDirectory = FileManager.default.temporaryDirectory
                let fileName = mediaUrl.lastPathComponent
                let localUrl = temporaryDirectory.appendingPathComponent(fileName)
                let (downloadedUrl, response) = try await URLSession.shared.download(from: mediaUrl)
                
                guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
                    let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
                    DetailViewContent.logger.error("Video download failed with status code: \(statusCode)")
                    sharePreparationError = "Video-Download fehlgeschlagen (Code: \(statusCode))."
                    return
                }
                
                if FileManager.default.fileExists(atPath: localUrl.path) {
                    try FileManager.default.removeItem(at: localUrl)
                }
                try FileManager.default.moveItem(at: downloadedUrl, to: localUrl)

                DetailViewContent.logger.info("Video downloaded successfully to: \(localUrl.path)")
                itemToShare = ShareableItemWrapper(itemsToShare: [localUrl], temporaryFileUrlToDelete: localUrl)

            } catch {
                DetailViewContent.logger.error("Failed to download video for sharing (item \(item.id)): \(error.localizedDescription)")
                sharePreparationError = "Video-Download fehlgeschlagen."
                itemToShare = ShareableItemWrapper(itemsToShare: [mediaUrl])
            }
        } else {
            DetailViewContent.logger.info("Attempting to download image for sharing from URL: \(mediaUrl.absoluteString)")
            do {
                let result: Result<ImageLoadingResult, KingfisherError> = await withCheckedContinuation { continuation in
                    KingfisherManager.shared.downloader.downloadImage(with: mediaUrl, options: nil) { result in
                        continuation.resume(returning: result)
                    }
                }
                
                switch result {
                case .success(let imageLoadingResult):
                    let downloadedImage = imageLoadingResult.image
                    DetailViewContent.logger.info("Image downloaded and prepared successfully for sharing.")
                    itemToShare = ShareableItemWrapper(itemsToShare: [downloadedImage])
                case .failure(let error):
                    if error.isTaskCancelled || error.isNotCurrentTask {
                        DetailViewContent.logger.info("Image download for sharing cancelled (item \(item.id)).")
                    } else {
                        DetailViewContent.logger.error("Failed to download image for sharing (item \(item.id)): \(error.localizedDescription)")
                        sharePreparationError = "Bild-Download fehlgeschlagen."
                    }
                }
            }
        }
    }

    func deleteTemporaryFile(at url: URL) {
        Task(priority: .background) {
            do {
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                    DetailViewContent.logger.info("Successfully deleted temporary shared file: \(url.path)")
                }
            } catch {
                DetailViewContent.logger.error("Error deleting temporary shared file \(url.path): \(error.localizedDescription)")
            }
        }
    }
}
