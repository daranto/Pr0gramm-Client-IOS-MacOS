// Pr0gramm/Pr0gramm/Shared/DetailViewContent+Info.swift

import SwiftUI
import os

/// Votes, favorite, tags and uploader below the media.
extension DetailViewContent {
    private var actionIconFont: Font { .title2 }

    @ViewBuilder private var voteCounterView: some View {
        let benis = item.up - item.down
        HStack(spacing: 6) {
            Button(action: downvoteAction) {
                Image(systemName: currentVote == -1 ? "minus.circle.fill" : "minus.circle")
                    .symbolRenderingMode(.palette)
                     .foregroundStyle(currentVote == -1 ? Color.white : Color.secondary,
                                      currentVote == -1 ? Color.red : Color.secondary)
                    .font(actionIconFont)
            }
            .buttonStyle(.plain)
            .voteAccessibility("Minus geben", isActive: currentVote == -1)
            .disabled(!authService.isLoggedIn)

            Text(formatBenisCount(benis))
                .font(.title.weight(.bold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("\(benis) Benis")

            Button(action: upvoteAction) {
                Image(systemName: currentVote == 1 ? "plus.circle.fill" : "plus.circle")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(currentVote == 1 ? Color.white : Color.secondary,
                                     currentVote == 1 ? Color.green : Color.secondary)
                    .font(actionIconFont)
            }
            .buttonStyle(.plain)
            .voteAccessibility("Plus geben", isActive: currentVote == 1)
            .disabled(!authService.isLoggedIn)
        }
    }
    
    private func formatBenisCount(_ count: Int) -> String {
        let absCount = abs(count)
        
        if absCount >= 10000 {
            // Für Zahlen >= 10000: zeige mit "k" (z.B. 10.5k, 123k)
            let thousands = Double(count) / 1000.0
            if absCount >= 100000 {
                // Ab 100k keine Dezimalstelle (z.B. 123k)
                return String(format: "%.0fk", thousands)
            } else {
                // 10k-99k mit einer Dezimalstelle (z.B. 10.5k)
                return String(format: "%.1fk", thousands)
            }
        } else {
            // Für Zahlen < 10000: volle Zahl anzeigen
            return "\(count)"
        }
    }

    @ViewBuilder private var voteDistributionView: some View {
        let up = max(0, item.up)
        let down = max(0, item.down)
        let total = up + down
        if total > 0 {
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.gray.opacity(0.4))
                            .frame(height: 4)
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: max(0, CGFloat(up) / CGFloat(total)) * geo.size.width, height: 4)
                    }
                }
                .frame(height: 4)
                Text("\(up) up / \(down) down")
                    .accessibilityLabel("\(up) Plus, \(down) Minus")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var favoriteButton: some View {
        let buttonLabel = Image(systemName: isFavorited ? "heart.fill" : "heart")
            .font(actionIconFont)
            .foregroundColor(isFavorited ? .pink : .secondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())

        buttonLabel
            .onTapGesture {
                Task {
                    isProcessingFavorite = true
                    await toggleFavoriteAction()
                    try? await Task.sleep(for: .milliseconds(100))
                    isProcessingFavorite = false
                }
            }
            .onLongPressGesture(minimumDuration: 0.5) {
                DetailViewContent.logger.info("Long press on favorite button for item \(item.id).")
                showCollectionSelectionAction()
            }
            .disabled(isProcessingFavorite || !authService.isLoggedIn)
            .accessibilityLabel("Favorit")
            .accessibilityAddTraits(isFavorited ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(named: "Sammlung wählen", showCollectionSelectionAction)
    }

    @ViewBuilder
    private var subtitleToggleButton: some View {
        if item.isVideo, let subtitles = item.subtitles, !subtitles.isEmpty {
            Button(action: cycleSubtitleModeAction) {
                Image(systemName: "captions.bubble")
                    .font(actionIconFont)
                    .foregroundColor(settings.subtitleActivationMode == .disabled ? .secondary : .accentColor)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Untertitel")
            .accessibilityValue(settings.subtitleActivationMode == .disabled ? "Aus" : "Ein")
        }
    }

    @ViewBuilder private var shareButton: some View {
        Button {
            pausePlayerForSheet()
            showingShareOptions = true
            sharePreparationError = nil
        }
        label: {
            if isPreparingShare {
                ProgressView()
                    .frame(width: 24, height: 24)
                    .padding(10)
            } else {
                Image(systemName: "square.and.arrow.up")
                    .font(actionIconFont)
                    .foregroundColor(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .disabled(isPreparingShare)
        .accessibilityLabel("Teilen")
    }

    @ViewBuilder private var addCommentButton: some View {
        Button { showCommentInputAction(item.id, 0) }
        label: {
            Image(systemName: "plus.message")
                .font(actionIconFont)
                .foregroundColor(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!authService.isLoggedIn)
        .accessibilityLabel("Kommentar schreiben")
    }

    @ViewBuilder private var uploaderInfoView: some View {
        HStack(spacing: 6) {
            UserMarkView(markValue: item.mark, showName: false)
            Text(item.user)
                .font(UIConstants.subheadlineFont.weight(.medium))
                .foregroundColor(.primary)
            Spacer()
            Text(item.creationDate.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated).locale(Locale(identifier: "de_DE"))))
                .font(UIConstants.captionFont)
                .foregroundColor(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard authService.isLoggedIn else {
                DetailViewContent.logger.info("Uploader info tapped, but user is not logged in. Ignoring.")
                return
            }
            DetailViewContent.logger.info("Uploader info tapped for user: \(item.user)")
            self.userProfileSheetTarget = UserProfileSheetTarget(username: item.user)
        }
    }
    
    @ViewBuilder
    private var tagsFlowLayoutView: some View {
        FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(displayedTags) { tag in
                VotableTagView(
                    tag: tag,
                    currentVote: authService.votedTagStates[tag.id] ?? 0,
                    isVoting: authService.isVotingTag[tag.id] ?? false,
                    onUpvote: { upvoteTagAction(tag.id) },
                    onDownvote: { downvoteTagAction(tag.id) },
                    onTapTag: {
                        if let sheetCallback = onTagTappedInSheetCallback {
                            DetailViewContent.logger.info("Tag '\(tag.tag)' tapped IN SHEET. Calling sheetCallback.")
                            pausePlayerForSheet()
                            sheetCallback(tag.tag)
                        } else {
                            DetailViewContent.logger.info("Tag '\(tag.tag)' tapped (standard). Setting tagForSheetSearch.")
                            pausePlayerForSheet()
                            self.tagForSheetSearch = SheetTagSearchTarget(value: tag.tag)
                        }
                    }
                )
            }
            if !showingAllTags && totalTagCount > displayedTags.count {
                let remainingCount = totalTagCount - displayedTags.count
                Button { showAllTagsAction() } label: { Text("+\(remainingCount) mehr").font(.caption).padding(.horizontal, 8).padding(.vertical, 4).background(Color.accentColor.opacity(0.15)).foregroundColor(.accentColor).clipShape(Capsule()).contentShape(Capsule()).lineLimit(1) }
                .buttonStyle(.plain)
            }
            if authService.isLoggedIn && infoLoadingStatus == .loaded {
                Button {
                    newTagText = ""
                    addTagError = nil
                    isAddingTags = false
                    showingAddTagSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.gray.opacity(0.2))
                        .foregroundColor(.secondary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tags hinzufügen")
            }
        }
    }

    @ViewBuilder var infoAndTagsContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                voteCounterView
                Spacer()
                subtitleToggleButton
                if authService.isLoggedIn { addCommentButton }
                if authService.isLoggedIn { favoriteButton }
                shareButton
            }
            .frame(minHeight: 44)

            voteDistributionView

            uploaderInfoView

            if let shareError = sharePreparationError {
                Text("Fehler beim Vorbereiten: \(shareError)")
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.vertical, 2)
            }

            Group {
                switch infoLoadingStatus {
                case .loaded:
                    tagsFlowLayoutView
                case .loading: ProgressView().frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                case .error: Text("Fehler beim Laden der Tags").font(.caption).foregroundColor(.red).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                case .idle: Text(" ").font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    struct VotableTagView: View {
        let tag: ItemTag
        let currentVote: Int
        let isVoting: Bool
        let onUpvote: () -> Void
        let onDownvote: () -> Void
        let onTapTag: () -> Void

        @Environment(AuthService.self) var authService
        
        @State private var showExcludeConfirmation = false

        private let characterLimit = 25
        private var displayText: String { tag.tag.count > characterLimit ? String(tag.tag.prefix(characterLimit - 1)) + "…" : tag.tag }
        private let tagVoteButtonFont: Font = .caption
        
        private var isTagAlreadyExcluded: Bool {
            authService.isTagBlocked(tag.tag)
        }

        var body: some View {
            HStack(spacing: 4) {
                if authService.isLoggedIn {
                    Button(action: onDownvote) {
                        Image(systemName: currentVote == -1 ? "minus.circle.fill" : "minus.circle")
                            .font(tagVoteButtonFont)
                            .foregroundColor(currentVote == -1 ? .red : .secondary)
                    }
                    .buttonStyle(.plain)
                    .voteAccessibility("Tag \(tag.tag) schlechter bewerten", isActive: currentVote == -1)
                    .disabled(isVoting)
                }

                Text(displayText)
                    .font(.caption)
                    .padding(.horizontal, authService.isLoggedIn ? 2 : 8)
                    .padding(.vertical, 4)
                    .contentShape(Capsule())
                    .onTapGesture(perform: onTapTag)
                    .contextMenu {
                        if isTagAlreadyExcluded {
                            Button(action: {
                                removeTagFromExcludedList()
                            }) {
                                Label("Tag wieder erlauben", systemImage: "checkmark.circle")
                            }
                        } else {
                            Button(action: {
                                showExcludeConfirmation = true
                            }) {
                                Label("Tag ausschließen", systemImage: "xmark.circle")
                            }
                        }
                        
                        Button(action: onTapTag) {
                            Label("Tag suchen", systemImage: "magnifyingglass")
                        }
                    }

                if authService.isLoggedIn {
                    Button(action: onUpvote) {
                        Image(systemName: currentVote == 1 ? "plus.circle.fill" : "plus.circle")
                            .font(tagVoteButtonFont)
                            .foregroundColor(currentVote == 1 ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                    .voteAccessibility("Tag \(tag.tag) besser bewerten", isActive: currentVote == 1)
                    .disabled(isVoting)
                }
            }
            .padding(.horizontal, authService.isLoggedIn ? 6 : 0)
            .background(Color.gray.opacity(0.2))
            .foregroundColor(.primary)
            .clipShape(Capsule())
            .confirmationDialog(
                "Tag '\(tag.tag)' ausschließen?",
                isPresented: $showExcludeConfirmation,
                titleVisibility: .visible
            ) {
                Button("Ausschließen", role: .destructive) {
                    excludeTag()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Posts mit diesem Tag werden nicht mehr im Feed angezeigt. Du kannst dies in den Filtereinstellungen rückgängig machen.")
            }
        }
        
        private func excludeTag() {
            guard !isTagAlreadyExcluded else { return }
            Task {
                await authService.blockTag(tag.tag)
                DetailViewContent.logger.info("Tag '\(tag.tag)' wurde per API blockiert.")
            }
        }
        
        private func removeTagFromExcludedList() {
            Task {
                await authService.unblockTag(tag.tag)
                DetailViewContent.logger.info("Tag '\(tag.tag)' wurde per API entblockt.")
            }
        }
    }

    @ViewBuilder
    func addTagSheetContent() -> some View {
        NavigationStack {
            VStack(spacing: 15) {
                Text("Neue Tags eingeben (kommasepariert):")
                    .font(UIConstants.headlineFont)
                    .padding(.top)

                TextEditor(text: $newTagText)
                    .frame(minHeight: 80, maxHeight: 150)
                    .border(Color.gray.opacity(0.3))
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Neue Tags")
                
                Text("Es kann etwas dauern, bis die neuen Tags angezeigt werden und von anderen Nutzern bewertet werden können.")
                    .font(UIConstants.captionFont)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                
                if let error = addTagError {
                    Text("Fehler: \(error)")
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }

                Spacer()
                
                if isAddingTags {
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
                        .disabled(isAddingTags)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        Task {
                            isAddingTags = true
                            addTagError = nil
                            if let errorMsg = await addTagsAction(newTagText) {
                                addTagError = errorMsg
                                DetailViewContent.logger.error("Fehler beim Hinzufügen von Tags: \(errorMsg)")
                            } else {
                                showingAddTagSheet = false
                            }
                            isAddingTags = false
                        }
                    }
                    .disabled(newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAddingTags)
                }
            }
        }
        .interactiveDismissDisabled(isAddingTags)
    }
}
