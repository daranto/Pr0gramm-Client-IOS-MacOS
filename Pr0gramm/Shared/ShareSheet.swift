// Pr0gramm/Pr0gramm/Shared/ShareSheet.swift

import SwiftUI

struct ShareableItemWrapper: Identifiable {
    let id = UUID()
    let itemsToShare: [Any]
    let temporaryFileUrlToDelete: URL?

    init(itemsToShare: [Any], temporaryFileUrlToDelete: URL? = nil) {
        self.itemsToShare = itemsToShare
        self.temporaryFileUrlToDelete = temporaryFileUrlToDelete
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    let applicationActivities: [UIActivity]? = nil
    var completionHandler: ((UIActivity.ActivityType?, Bool, [Any]?, Error?) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: applicationActivities
        )
        controller.completionWithItemsHandler = completionHandler
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
    }
}
