// Pr0gramm/Pr0gramm/Features/Views/Pr0Tok/UnlimitedStyleFeedView+Actions.swift

import SwiftUI
import os
import UIKit

/// Votes, tags, favorites and sharing.
extension UnlimitedStyleFeedView {
    func handleTagVoteTap(tagId: Int, voteType: Int) async {
        guard authService.isLoggedIn else { return }
        await authService.performTagVote(tagId: tagId, voteType: voteType)
    }
    
    private func handleAddTagsToActiveItem(tags: String) async -> String? {
        guard let currentActiveItemID = activeItemID, currentActiveItemID != dummyStartItemID else {
            return "Kein aktives Item ausgewählt."
        }
        guard authService.isLoggedIn, let nonce = authService.userNonce else {
            Self.logger.warning("Tags hinzufügen übersprungen: Benutzer nicht eingeloggt oder Nonce fehlt.")
            return "Nicht eingeloggt."
        }

        let sanitizedTags = tags.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitizedTags.isEmpty else {
            return "Bitte Tags eingeben."
        }

        Self.logger.info("Versuche, Tags '\(sanitizedTags)' zu Item \(currentActiveItemID) hinzuzufügen.")

        do {
            try await apiService.addTags(itemId: currentActiveItemID, tags: sanitizedTags, nonce: nonce)
            Self.logger.info("Tags erfolgreich zu Item \(currentActiveItemID) hinzugefügt. Lade Item-Infos neu.")
            
            if let itemToReload = items.first(where: { $0.id == currentActiveItemID }) {
                await loadItemDetailsIfNeeded(for: itemToReload, forceReload: true)
            }
            return nil
        } catch let error as URLError where error.code == .userAuthenticationRequired {
            Self.logger.error("Fehler beim Hinzufügen von Tags zu Item \(currentActiveItemID): Authentifizierung erforderlich.")
            await authService.logout()
            return "Sitzung abgelaufen. Bitte erneut anmelden."
        } catch {
            Self.logger.error("Fehler beim Hinzufügen von Tags zu Item \(currentActiveItemID): \(error.localizedDescription)")
            if let nsError = error as NSError?, nsError.domain == "APIService.addTags" {
                return nsError.localizedDescription
            }
            return "Ein unbekannter Fehler ist aufgetreten."
        }
    }

    func handleItemVoteTap(voteType: Int) async {
        guard let activeId = activeItemID, activeId != dummyStartItemID else {
            Self.logger.warning("Item Vote: No active item.")
            return
        }
        guard items.contains(where: { $0.id == activeId }) else {
            Self.logger.warning("Item Vote: Active item \(activeId) not found in local items list.")
            return
        }

        let previousVoteStateForRevert = authService.votedItemStates[activeId] ?? 0
        
        await authService.performVote(itemId: activeId, voteType: voteType)

        guard self.activeItemID == activeId, let updatedItemIndex = items.firstIndex(where: { $0.id == activeId }) else {
             Self.logger.warning("Could not update local item score for \(activeId): activeItemID changed or item no longer in list.")
             return
        }

        let newVoteState = authService.votedItemStates[activeId] ?? 0

        if previousVoteStateForRevert != newVoteState {
            var deltaUp = 0
            var deltaDown = 0
            
            if newVoteState == 1 && previousVoteStateForRevert == 0 { deltaUp = 1 }
            else if newVoteState == 1 && previousVoteStateForRevert == -1 { deltaUp = 1; deltaDown = -1 }
            else if newVoteState == 0 && previousVoteStateForRevert == 1 { deltaUp = -1 }
            else if newVoteState == 0 && previousVoteStateForRevert == -1 { deltaDown = -1 }
            else if newVoteState == -1 && previousVoteStateForRevert == 0 { deltaDown = 1 }
            else if newVoteState == -1 && previousVoteStateForRevert == 1 { deltaUp = -1; deltaDown = 1 }

            var mutableItem = items[updatedItemIndex]
            mutableItem.up += deltaUp
            mutableItem.down += deltaDown
            items[updatedItemIndex] = mutableItem
            Self.logger.info("Updated local item \(activeId) score based on final vote state: deltaUp=\(deltaUp), deltaDown=\(deltaDown). New counts: up=\(items[updatedItemIndex].up), down=\(items[updatedItemIndex].down)")
        } else {
            Self.logger.info("Vote state for item \(activeId) did not effectively change. No local score update.")
        }
    }

    @ViewBuilder
    func addTagSheetContent() -> some View {
        NavigationStack {
            VStack(spacing: 15) {
                Text("Neue Tags eingeben (kommasepariert):")
                    .font(UIConstants.headlineFont)
                    .padding(.top)

                TextEditor(text: $newTagTextForSheet)
                    .frame(minHeight: 80, maxHeight: 150)
                    .border(Color.gray.opacity(0.3))
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Neue Tags")
                
                Text("Es kann etwas dauern, bis die neuen Tags angezeigt werden und von anderen Nutzern bewertet werden können.")
                    .font(UIConstants.captionFont)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                
                if let error = addTagErrorForSheet {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }
                Spacer()
                if isAddingTagsInSheet {
                    ProgressView("Speichere Tags...")
                        .padding(.bottom)
                }
            }
            .padding()
            .navigationTitle("Tags hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { showingAddTagSheet = false }
                        .disabled(isAddingTagsInSheet)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        Task {
                            isAddingTagsInSheet = true
                            addTagErrorForSheet = nil
                            if let errorMsg = await handleAddTagsToActiveItem(tags: newTagTextForSheet) {
                                addTagErrorForSheet = errorMsg
                                Self.logger.error("Fehler beim Hinzufügen von Tags (Sheet): \(errorMsg)")
                            } else {
                                showingAddTagSheet = false
                            }
                            isAddingTagsInSheet = false
                        }
                    }
                    .disabled(newTagTextForSheet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAddingTagsInSheet)
                }
            }
        }
        .interactiveDismissDisabled(isAddingTagsInSheet)
    }

    func toggleFavoriteForActiveItem() async {
        guard let activeId = activeItemID, activeId != dummyStartItemID, let item = items.first(where: { $0.id == activeId }) else {
            Self.logger.warning("Toggle Favorite: No active item or item not found.")
            return
        }
        guard !(isProcessingFavoriteGlobal[item.id] ?? false) else {
            Self.logger.debug("Favorite toggle skipped for item \(item.id): Already processing.")
            return
        }
        guard authService.isLoggedIn,
              let nonce = authService.userNonce,
              let collectionId = settings.selectedCollectionIdForFavorites else {
            Self.logger.warning("Favorite toggle skipped for item \(item.id): User not logged in, nonce missing, or no favorite collection selected in AppSettings.")
            return
        }

        let currentIsFavorited = authService.favoritedItemIDs.contains(item.id)
        let targetFavoriteState = !currentIsFavorited

        isProcessingFavoriteGlobal[item.id] = true

        do {
            if targetFavoriteState {
                try await apiService.addToCollection(itemId: item.id, collectionId: collectionId, nonce: nonce)
            } else {
                try await apiService.removeFromCollection(itemId: item.id, collectionId: collectionId, nonce: nonce)
            }

            if targetFavoriteState { authService.favoritedItemIDs.insert(item.id) }
            else { authService.favoritedItemIDs.remove(item.id) }
            
            await settings.clearFavoritesCache(username: authService.currentUser?.name, collectionId: collectionId)
            Self.logger.info("Favorite toggled successfully for item \(item.id) in collection \(collectionId). Cache cleared.")
        } catch {
            Self.logger.error("Failed to toggle favorite for item \(item.id): \(error.localizedDescription)")
            if targetFavoriteState { authService.favoritedItemIDs.remove(item.id) }
            else { authService.favoritedItemIDs.insert(item.id) }

            if let urlError = error as? URLError, urlError.code == .userAuthenticationRequired {
                 await authService.logout()
            }
        }
        isProcessingFavoriteGlobal[item.id] = false
    }

    func addActiveItemToSelectedCollection(collection: ApiCollection) async {
        guard let activeId = activeItemID, activeId != dummyStartItemID, let item = items.first(where: { $0.id == activeId }) else {
            Self.logger.warning("Add to Collection: No active item or item not found.")
            return
        }
        guard !(isProcessingFavoriteGlobal[item.id] ?? false) else {
            Self.logger.debug("Add to collection '\(collection.name)' skipped: Favorite toggle already processing.")
            return
        }
        guard authService.isLoggedIn, let nonce = authService.userNonce else {
            Self.logger.warning("Add to collection '\(collection.name)' skipped: User not logged in or nonce missing.")
            return
        }

        isProcessingFavoriteGlobal[item.id] = true

        do {
            try await apiService.addToCollection(itemId: item.id, collectionId: collection.id, nonce: nonce)
            if collection.id == settings.selectedCollectionIdForFavorites {
                authService.favoritedItemIDs.insert(item.id)
            }
            await settings.clearFavoritesCache(username: authService.currentUser?.name, collectionId: collection.id)
            Self.logger.info("Successfully added item \(item.id) to collection '\(collection.name)'. Cache cleared.")
        } catch {
            Self.logger.error("Failed to add item \(item.id) to collection '\(collection.name)': \(error.localizedDescription)")
            if let urlError = error as? URLError, urlError.code == .userAuthenticationRequired {
                await authService.logout()
            }
        }
        isProcessingFavoriteGlobal[item.id] = false
    }

    func prepareAndShareMedia(for itemID: Int) async {
        guard let item = items.first(where: { $0.id == itemID }) else {
            Self.logger.error("Cannot share media: Item with ID \(itemID) not found.")
            sharePreparationErrorGlobal = "Item nicht gefunden."
            return
        }

        isPreparingShareGlobal = true
        sharePreparationErrorGlobal = nil
        
        defer {
            Task { @MainActor in self.isPreparingShareGlobal = false }
        }

        let result = await ShareHelper.prepareMediaForSharing(item: item)
        
        switch result {
        case .success(let shareableWrapper):
            itemToShareWrapper = shareableWrapper
        case .failure(let errorMessage):
            sharePreparationErrorGlobal = errorMessage
        }
    }

    func copyPostLink(for itemID: Int) {
        ShareHelper.copyPostLink(for: itemID)
        triggerCopyFeedback(message: "Post-URL kopiert")
    }

    func copyMediaLink(for itemID: Int) {
        guard let item = items.first(where: { $0.id == itemID }) else {
            Self.logger.warning("Failed to copy Media-Link: Item with ID \(itemID) not found.")
            return
        }
        if ShareHelper.copyMediaLink(for: item) {
            triggerCopyFeedback(message: "Direkte Medien-URL kopiert")
        }
    }

    private func triggerCopyFeedback(message: String) {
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

    func deleteTemporaryFile(at url: URL) {
        ShareHelper.deleteTemporaryFile(at: url)
    }
}
