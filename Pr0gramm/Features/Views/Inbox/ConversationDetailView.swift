// Pr0gramm/Pr0gramm/Features/Views/Inbox/ConversationDetailView.swift

import SwiftUI

/// A private conversation with one user.
struct ConversationDetailView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AuthService.self) private var authService
    @Environment(VideoPlayerManager.self) private var playerManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var model: ConversationModel
    @State private var draft = ""
    @State private var scrollPosition = ScrollPosition(edge: .bottom)
    @State private var isNearBottom = true
    @State private var sentMessageCount = 0
    @State private var isShowingProfile = false
    @State private var linkTarget: PreviewLinkTarget?
    @State private var composerHeight: CGFloat = 0
    @FocusState private var isComposerFocused: Bool

    init(partnerUsername: String) {
        _model = State(initialValue: ConversationModel(partnerName: partnerUsername))
    }

    var body: some View {
        messageList
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer
                    .frame(maxWidth: .infinity)
                    .background { composerFade }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                    .simultaneousGesture(keyboardDismissGesture)
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle(model.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { header }
            }
            .task { await model.refresh(using: authService) }
            .onChange(of: scenePhase) { oldPhase, newPhase in
                guard newPhase == .active, oldPhase != .active, model.hasLoaded else { return }
                Task { await model.refresh(using: authService) }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: sentMessageCount)
            .environment(\.openURL, OpenURLAction { url in
                guard let (itemID, commentID) = Pr0grammLinkParser.parse(url: url) else { return .systemAction }
                linkTarget = PreviewLinkTarget(itemID: itemID, commentID: commentID)
                return .handled
            })
            .sheet(item: $linkTarget) { target in
                LinkedItemPreviewView(itemID: target.itemID, targetCommentID: target.commentID)
                    .environment(settings)
                    .environment(authService)
            }
            .sheet(isPresented: $isShowingProfile) {
                UserProfileSheetView(username: model.displayName)
                    .environment(settings)
                    .environment(authService)
                    .environment(playerManager)
            }
    }

    // MARK: - Header

    private var header: some View {
        Button { isShowingProfile = true } label: {
            HStack(spacing: 8) {
                InboxAvatar(name: model.displayName, mark: model.partner?.mark ?? 0, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let partner = model.partner {
                        Text(Mark(rawValue: partner.mark).displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
            .padding(.leading, 5)
            .padding(.trailing, 14)
            .padding(.vertical, 5)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .modifier(ConversationGlass(shape: .capsule))
        .accessibilityLabel(model.displayName)
        .accessibilityHint("Öffnet das Profil")
    }

    // MARK: - Messages

    private var messageList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if model.canLoadMore {
                    ProgressView()
                        .padding(.vertical, 16)
                        .task(id: model.messages.first?.id) { await model.loadOlder(using: authService) }
                } else if model.hasLoaded {
                    introduction
                }

                if let error = model.errorMessage, !model.messages.isEmpty {
                    InboxErrorBanner(message: error) { model.errorMessage = nil }
                }

                ForEach(ConversationMessageLayout.make(for: model.messages)) { entry in
                    if let dayTitle = entry.dayTitle {
                        Text(dayTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color(uiColor: .secondarySystemBackground), in: .capsule)
                            .padding(.top, 22)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    row(for: entry)
                        .padding(.top, entry.startsGroup ? 12 : 3)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($scrollPosition)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY > geometry.contentSize.height - 160
        } action: { _, isNear in
            isNearBottom = isNear
        }
        .onChange(of: model.messages.last?.id) { oldID, newID in
            // Keep the reading position when new messages arrive while the user reads older ones.
            guard oldID != nil, newID != nil, isNearBottom || (newID ?? 0) < 0 else { return }
            scrollToBottom()
        }
        .overlay { placeholder }
        .overlay(alignment: .bottomTrailing) {
            if !isNearBottom, !model.messages.isEmpty {
                scrollToBottomButton
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isNearBottom)
    }

    private func row(for entry: ConversationMessageLayout) -> some View {
        ConversationMessageRow(
            entry: entry,
            partnerName: model.displayName,
            delivery: model.deliveries[entry.id],
            linkedPost: { model.linkedPosts[$0] },
            onOpenPost: { linkTarget = PreviewLinkTarget(itemID: $0.itemID, commentID: $0.commentID) },
            onRetry: { Task { await model.retry(entry.id, using: authService) } },
            onDiscard: { model.discard(entry.id) }
        )
        .task {
            guard let link = ConversationMessageContent(entry.message.message ?? "").postLink else { return }
            await model.loadPost(link.itemID, flags: settings.apiFlags)
        }
    }

    /// Opens the history of the conversation, or invites to write the first message.
    private var introduction: some View {
        VStack(spacing: 6) {
            InboxAvatar(name: model.displayName, mark: model.partner?.mark ?? 0, size: 76)
                .padding(.bottom, 6)
            Text(model.displayName)
                .font(.title3.weight(.semibold))
            Text(model.messages.isEmpty ? "Noch keine Nachrichten. Schreib die erste." : "Hier beginnt eure Unterhaltung.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var placeholder: some View {
        if !model.hasLoaded, model.messages.isEmpty {
            if let error = model.errorMessage {
                ContentUnavailableView {
                    Label("Das hat nicht geklappt", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Erneut versuchen") { Task { await model.refresh(using: authService) } }
                }
            } else {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel("Unterhaltung wird geladen")
            }
        }
    }

    private var scrollToBottomButton: some View {
        Button("Zu den neuesten Nachrichten", systemImage: "chevron.down", action: scrollToBottom)
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .frame(width: 42, height: 42)
            .contentShape(.circle)
            .buttonStyle(.plain)
            .modifier(ConversationGlass(shape: .circle))
            .padding(14)
            .transition(.scale(scale: 0.7).combined(with: .opacity))
    }

    private func scrollToBottom() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            scrollPosition.scrollTo(edge: .bottom)
        }
    }

    // MARK: - Composer

    @ViewBuilder
    private var composer: some View {
        if let obstacle = model.sendingObstacle {
            Label(obstacle, systemImage: "nosign")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .modifier(ConversationGlass(shape: .capsule))
                .padding(.bottom, 8)
        } else {
            HStack(alignment: .bottom, spacing: 4) {
                TextField("Nachricht an \(model.displayName)", text: $draft, axis: .vertical)
                    .focused($isComposerFocused)
                    .lineLimit(1...6)
                    .padding(.leading, 18)
                    .padding(.vertical, 12)

                Button(action: sendDraft) {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(canSend ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary))
                        .frame(width: 36, height: 36)
                        .background(canSend ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.quaternary), in: .circle)
                        .padding(5)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Nachricht senden")
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: canSend)
            }
            .modifier(ConversationGlass(shape: .rect(cornerRadius: 23)))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
    }

    /// Swiping from the text field down onto the keyboard hides it. Scrolling within a long draft does not.
    private var keyboardDismissGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if value.location.y > composerHeight { isComposerFocused = false }
            }
    }

    /// Messages fade out below the text field, so that they do not shine through its text.
    private var composerFade: some View {
        LinearGradient(
            stops: [
                .init(color: Color(uiColor: .systemBackground).opacity(0), location: 0),
                .init(color: Color(uiColor: .systemBackground).opacity(0.92), location: 0.35)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(false)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraft() {
        let text = draft
        draft = ""
        sentMessageCount += 1
        Task { await model.send(text, using: authService) }
    }
}

private struct ConversationGlass<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay { shape.stroke(.separator, lineWidth: 0.5) }
        }
    }
}
