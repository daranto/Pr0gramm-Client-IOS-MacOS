// Pr0gramm/Pr0gramm/Pr0grammApp.swift
// --- START OF COMPLETE FILE ---
import SwiftUI
import AVFoundation
import os
import BackgroundTasks
import UserNotifications

struct DeepLinkData: Identifiable {
    let id: Int
    let itemIDValue: Int
    let commentIDValue: Int?

    init(itemID: Int, commentID: Int?) {
        self.id = itemID
        self.itemIDValue = itemID
        self.commentIDValue = commentID
    }
}

@main
struct Pr0grammApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) var scenePhase

    @State private var appSettings: AppSettings
    @State private var authService: AuthService
    @State private var navigationService = NavigationService()
    @State private var scenePhaseObserver: ScenePhaseObserver
    @State private var appOrientationManager = AppOrientationManager()
    @State private var networkMonitor = NetworkMonitor()


    @State private var activeDeepLinkData: DeepLinkData? = nil

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "Pr0grammApp")

    init() {
        let settings = AppSettings()
        let auth = AuthService(appSettings: settings)
        _appSettings = State(wrappedValue: settings)
        _authService = State(wrappedValue: auth)
        _scenePhaseObserver = State(wrappedValue: ScenePhaseObserver(appSettings: settings, authService: auth))
        
        configureAudioSession()
        Pr0grammApp.logger.info("Pr0grammApp init")
        
        BackgroundNotificationManager.shared.configure(appSettings: settings)
        BackgroundNotificationManager.shared.registerBackgroundTask()
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .tint(appSettings.accentColorChoice.swiftUIColor)
                .accentColor(appSettings.accentColorChoice.swiftUIColor)
                .environment(appSettings)
                .environment(authService)
                .environment(navigationService)
                .environment(scenePhaseObserver)
                .environment(appOrientationManager)
                .environment(networkMonitor)
                .onOpenURL { url in
                    Pr0grammApp.logger.info("App opened with URL: \(url.absoluteString)")
                    handleIncomingURL(url)
                }
                .sheet(item: $activeDeepLinkData) { data in
                    DeepLinkItemLoaderView(
                        itemID: data.itemIDValue,
                        targetCommentID: data.commentIDValue
                    )
                    .environment(appSettings)
                    .environment(authService)
                    .environment(navigationService)
                }
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if newPhase == .background {
                Pr0grammApp.logger.info("App entering background. Scheduling app refresh task if enabled.")
                BackgroundNotificationManager.shared.scheduleAppRefresh()
            } else if newPhase == .active {
                Pr0grammApp.logger.info("App became active. Resetting BG fetch failure count, and clearing delivered notifications.")
                
                UserDefaults.standard.set(0, forKey: BackgroundNotificationManager.backgroundFetchFailureCountKey)
                Pr0grammApp.logger.info("Reset background fetch failure count due to app becoming active.")
                
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                Pr0grammApp.logger.info("Removed all delivered notifications from Notification Center.")
                
                // The badge follows from the fresh counts that ScenePhaseObserver fetches now.
                // Setting it here would bring back the count from before the app was left.
                if appSettings.enableBackgroundFetchForNotifications {
                    BackgroundNotificationManager.shared.scheduleAppRefresh()
                    Pr0grammApp.logger.info("App active and background fetch enabled, ensuring task is scheduled.")
                }
            }
        }
    }
    
    private func configureAudioSession() {
        Self.logger.info("Configuring AVAudioSession...")
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            Self.logger.info("AVAudioSession category set to '.playback' with options '[.mixWithOthers]'.")
            try audioSession.setActive(true)
            Self.logger.info("AVAudioSession activated.")
            do {
                try audioSession.overrideOutputAudioPort(.speaker)
                Self.logger.info("AVAudioSession output successfully overridden to force speaker.")
            } catch let error as NSError {
                if error.code != -50 {
                    Self.logger.error("Failed to override output port to speaker: \(error.localizedDescription) (Code: \(error.code))")
                } else {
                     Self.logger.debug("Speaker output already set or override not possible (e.g. headphones connected). Error code -50 ignored.")
                }
            }
            Self.logger.info("AVAudioSession configuration complete.")
        } catch {
            Self.logger.error("Failed during AVAudioSession configuration (setCategory or setActive): \(error.localizedDescription)")
        }
    }

    private func handleIncomingURL(_ url: URL) {
        Pr0grammApp.logger.debug("Handling incoming URL: \(url.absoluteString)")
        guard url.scheme == "pr0grammapp" else {
            Pr0grammApp.logger.warning("URL scheme is not 'pr0grammapp'. Ignoring.")
            return
        }

        if url.host == "inbox" {
            navigationService.requestInbox()
            return
        }

        guard let host = url.host, host == "item" else {
            Pr0grammApp.logger.warning("URL host is not 'item'. Ignoring.")
            return
        }

        let pathComponents = url.pathComponents
        guard pathComponents.count > 1, let itemIDString = pathComponents.last, let itemID = Int(itemIDString) else {
            Pr0grammApp.logger.error("Could not parse itemID from URL path: \(url.path)")
            return
        }

        var commentID: Int? = nil
        if let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            if let commentIDString = queryItems.first(where: { $0.name == "commentId" })?.value, let cID = Int(commentIDString) {
                commentID = cID
            }
        }
        
        Pr0grammApp.logger.info("Parsed deep link: ItemID = \(itemID), CommentID = \(commentID ?? -1)")
        DispatchQueue.main.async {
           self.activeDeepLinkData = DeepLinkData(itemID: itemID, commentID: commentID)
           Pr0grammApp.logger.info("activeDeepLinkData set. Sheet should present.")
        }
    }
}

struct AppRootView: View {
    @Environment(AppSettings.self) var appSettings
    @Environment(AuthService.self) var authService
    @Environment(NavigationService.self) var navigationService
    @Environment(ScenePhaseObserver.self) var scenePhaseObserver
    @Environment(AppOrientationManager.self) var appOrientationManager
    @Environment(NetworkMonitor.self) var networkMonitor
    @Environment(\.scenePhase) var scenePhase

    @AppStorage("lastSeenWhatsNewContentVersion_v1") private var lastSeenWhatsNewContentVersion = 0
    @State private var didPrepareInitialAppState = false
    @State private var isShowingWhatsNew = false

    private let whatsNewContentVersion = 13

    private var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var body: some View {
        ZStack(alignment: .top) {
            if didPrepareInitialAppState {
                MainView()
            } else {
                ProgressView("Lade...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if !networkMonitor.isConnected {
                OfflineConnectionBanner()
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }

            #if os(iOS)
            if appSettings.disableAppSwitcherPreview && scenePhase != .active {
                PrivacyCoverView()
                    .transition(.opacity)
                    .zIndex(100)
            }
            #endif
        }
        .animation(.easeInOut(duration: 0.2), value: networkMonitor.isConnected)
        .animation(.easeInOut(duration: 0.15), value: scenePhase)
        .accentColor(appSettings.accentColorChoice.swiftUIColor)
        .preferredColorScheme(appSettings.colorSchemeSetting.swiftUIScheme)
        .sheet(isPresented: $isShowingWhatsNew, onDismiss: markCurrentWhatsNewAsSeen) {
            WhatsNewView(appVersion: currentAppVersion) {
                markCurrentWhatsNewAsSeen()
                isShowingWhatsNew = false
            }
            .tint(appSettings.accentColorChoice.swiftUIColor)
            .accentColor(appSettings.accentColorChoice.swiftUIColor)
        }
        .task {
            networkMonitor.start()
            await authService.checkInitialLoginStatus()
            didPrepareInitialAppState = true
            presentWhatsNewIfNeeded()
        }
        .onChange(of: scenePhase, initial: true) { oldPhase, newPhase in
            scenePhaseObserver.handleScenePhaseChange(newPhase: newPhase, oldPhase: oldPhase)
        }
        .onChange(of: networkMonitor.isMetered, initial: true) { _, isMetered in
            appSettings.isOnMeteredNetwork = isMetered
        }
        .onChange(of: lastSeenWhatsNewContentVersion) { _, _ in
            guard didPrepareInitialAppState else { return }
            presentWhatsNewIfNeeded()
        }
    }

    private func presentWhatsNewIfNeeded() {
        guard lastSeenWhatsNewContentVersion < whatsNewContentVersion else { return }
        isShowingWhatsNew = true
    }

    private func markCurrentWhatsNewAsSeen() {
        lastSeenWhatsNewContentVersion = whatsNewContentVersion
    }
}

struct WhatsNewView: View {
    let appVersion: String
    let onDone: () -> Void

    private let features: [WhatsNewFeature] = [
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "bubble.left.and.bubble.right.fill",
            title: "Private Nachrichten im neuen Design",
            description: "Moderner Chat mit Vorschau für verlinkte Posts, Nutzersuche und einem Knopf für neue Nachrichten."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "square.grid.2x2.fill",
            title: "Widgets",
            description: "Neu für Home- und Sperrbildschirm: die neuesten beliebten Posts (immer nur SFW) und deine ungelesenen Nachrichten."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "text.magnifyingglass",
            title: "Schneller durch Kommentare",
            description: "Springe per Knopf zum nächsten Hauptkommentar oder durchsuche die Kommentare nach Text und Nutzern."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "leaf.fill",
            title: "Datensparmodus",
            description: "In den Einstellungen wählbar: Videos laden erst beim Antippen, und die App lädt weniger im Voraus – nur bei mobilen Daten oder immer."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "rectangle.landscape.rotate",
            title: "Videos im Querformat",
            description: "Drehst du das iPhone, füllt das Video den ganzen Bildschirm. Tags und Kommentare erreichst du weiterhin durch Runterscrollen."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "arrow.uturn.backward.circle.fill",
            title: "Beim letzten Post weiterschauen",
            description: "In den Einstellungen kann jetzt aktiviert werden, dass die App beim Start den zuletzt im Feed angesehenen Post wieder öffnet."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "pin.circle.fill",
            title: "Angepinnte Posts erkennen",
            description: "Angepinnte Posts sind in der Postübersicht jetzt mit einem Pin-Symbol gekennzeichnet."
        ),
        WhatsNewFeature(
            date: "23.12.2026",
            iconName: "wrench.and.screwdriver.fill",
            title: "Bugfixes",
            description: "Diverse Fehler wurden behoben."
        ),
        WhatsNewFeature(
            date: "05.09.2026",
            iconName: "at",
            title: "Nutzer markieren",
            description: "Erwähnungen mit @nutzername sind in Kommentaren und Nachrichten antippbar und öffnen das Profil direkt in der App. Danke @VladimirObama."
        ),
        WhatsNewFeature(
            date: "05.09.2026",
            iconName: "play.circle.fill",
            title: "Zuverlässige Videowiedergabe",
            description: "Videos starten nach der Rückkehr zur App wieder zuverlässig und laufen nach dem Schließen einer Tagsuche weiter in der Schleife. Danke @VladimirObama."
        ),
        WhatsNewFeature(
            date: "14.08.2026",
            iconName: "line.3.horizontal.decrease.circle.fill",
            title: "Filter zuverlässig anwenden",
            description: "Feed und Suche werden nach dem Schließen der Filterauswahl mit den neuen Einstellungen aktualisiert."
        ),
        WhatsNewFeature(
            date: "14.08.2026",
            iconName: "tag.circle.fill",
            title: "Verbesserte Tag-Ansicht",
            description: "Scrollposition und iOS-Scrollverhalten bleiben erhalten; Überschriften und Bildtitel laden stabil und lesbar."
        ),
        WhatsNewFeature(
            date: "11.08.2026",
            iconName: "rectangle.on.rectangle.slash.fill",
            title: "App-Vorschau verbergen",
            description: "In den Einstellungen kann jetzt eine neutrale Ansicht für den App-Umschalter aktiviert werden, damit sensible Inhalte dort nicht sichtbar sind. Danke @fwillo."
        ),
        WhatsNewFeature(
            date: "02.08.2026",
            iconName: "arrow.clockwise.circle.fill",
            title: "Bugfix: Pull to Refresh",
            description: "Pull to Refresh funktioniert wieder zuverlässig und aktualisiert den Feed korrekt."
        ),
        WhatsNewFeature(
            date: "31.07.2026",
            iconName: "eye.circle.fill",
            title: "Gesehen-Status vom Server",
            description: "Die App lädt den aktuellen Gesehen-Status beim Start und bei Feed-Refreshes vom Server."
        ),
        WhatsNewFeature(
            date: "31.07.2026",
            iconName: "arrow.up.arrow.down.circle.fill",
            title: "Migration lokaler Markierungen",
            description: "Alte lokale Gesehen-Markierungen können in den Einstellungen einmalig zum Server übertragen werden."
        ),
        WhatsNewFeature(
            date: "31.07.2026",
            iconName: "link.circle.fill",
            title: "pr0.app-Links",
            description: "pr0.app-Links werden jetzt von App und Safari-Erweiterung erkannt."
        )
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Neu in dieser Version")
                            .font(.title.bold())
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Version \(appVersion)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(features) { feature in
                            WhatsNewFeatureRow(feature: feature)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
            }
            .navigationTitle("Neuigkeiten")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SheetDoneButton(action: onDone)
            }
        }
    }
}

private struct WhatsNewFeatureRow: View {
    let feature: WhatsNewFeature

    private let iconWidth: CGFloat = 30
    private let iconSpacing: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.date)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(feature.title)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            WhatsNewDescriptionText(text: feature.description)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, iconWidth + iconSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topLeading) {
            Image(systemName: feature.iconName)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: iconWidth)
        }
    }
}

private struct WhatsNewFeature: Identifiable {
    let id = UUID()
    let date: String
    let iconName: String
    let title: String
    let description: String
}

#if os(iOS)
private struct PrivacyCoverView: View {
    var body: some View {
        Color(.systemBackground)
            .ignoresSafeArea()
            .overlay {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
            }
    }
}
#endif

struct OfflineConnectionBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.headline)
                .foregroundStyle(.orange)

            Text("Keine Internetverbindung. Einige Funktionen stehen derzeit nur eingeschränkt zur Verfügung.")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct DeepLinkItemLoaderView: View {
    let itemID: Int
    let targetCommentID: Int?
    @Environment(\.dismiss) var dismissSheet

    @Environment(AppSettings.self) var settings
    @Environment(AuthService.self) var authService
    @Environment(NavigationService.self) var navigationService
    @State private var playerManager = VideoPlayerManager()
    
    @State private var fetchedItem: Item? = nil
    @State private var isLoading: Bool = true
    @State private var errorMessage: String? = nil
    @State private var isFilterMismatch: Bool = false

    private let apiService = APIService()
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "DeepLinkItemLoaderView")

    private var isShowingPost: Bool {
        !isLoading && errorMessage == nil && !isFilterMismatch && fetchedItem != nil
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Post \(itemID)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // The loaded post brings its own button.
                    if !isShowingPost {
                        SheetDoneButton { dismissSheet() }
                    }
                }
        }
        .tint(settings.accentColorChoice.swiftUIColor)
    }

    private var content: some View {
        Group {
            if isLoading {
                ProgressView("Lade Post \(itemID)...")
            } else if let error = errorMessage {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.largeTitle)
                    Text("Fehler beim Laden").font(.headline)
                    Text(error).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Erneut versuchen") { Task { await loadItem() } }.padding(.top)
                }
                .padding()
            } else if isFilterMismatch, let item = fetchedItem {
                VStack(spacing: 15) {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("Post ausgeblendet")
                        .font(.title2.bold())
                    Text("Dieser Post (ID: \(item.id)) ist mit deinen aktuellen Filtern nicht sichtbar.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    Button("Trotzdem anzeigen") {
                        isFilterMismatch = false
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top)
                }
                .padding(30)
            } else if let item = fetchedItem {
                PagedDetailViewWrapperForItem(
                    item: item,
                    playerManager: playerManager,
                    targetCommentID: targetCommentID,
                    isPresentedInSheet: true
                )
                .environment(settings)
                .environment(authService)
                .environment(navigationService)
            } else {
                Text("Post nicht gefunden oder nicht für aktuelle Filter sichtbar.")
                    .onAppear {
                        DeepLinkItemLoaderView.logger.error("Fetched item was nil after loading for ID \(itemID).")
                    }
            }
        }
        .accentColor(settings.accentColorChoice.swiftUIColor)
        .task {
            playerManager.configure(settings: settings)
            await loadItem()
        }
        .onAppear {
            DeepLinkItemLoaderView.logger.info("DeepLinkItemLoaderView appeared for itemID: \(itemID), targetCommentID: \(targetCommentID ?? -1)")
        }
    }

    private func loadItem() async {
        DeepLinkItemLoaderView.logger.info("Loading item for deep link: ID \(itemID)")
        isLoading = true
        errorMessage = nil
        fetchedItem = nil
        isFilterMismatch = false

        do {
            let flagsToFetchWith = authService.isLoggedIn ? settings.apiFlags : 1
            let itemWithCurrentFilters = try await apiService.fetchItem(id: itemID, flags: flagsToFetchWith)

            if let item = itemWithCurrentFilters {
                DeepLinkItemLoaderView.logger.info("Item \(itemID) found with current filters.")
                fetchedItem = item
                isFilterMismatch = false
            } else if authService.isLoggedIn {
                DeepLinkItemLoaderView.logger.warning("Item \(itemID) not found with flags \(flagsToFetchWith). Retrying with flags 31.")
                let itemWithAllFlags = try await apiService.fetchItem(id: itemID, flags: 31)

                if let item = itemWithAllFlags {
                    DeepLinkItemLoaderView.logger.info("Item \(itemID) exists but is hidden by current filters. Setting isFilterMismatch to true.")
                    fetchedItem = item
                    isFilterMismatch = true
                } else {
                    DeepLinkItemLoaderView.logger.warning("Item \(itemID) could not be fetched for deep link, even with broad flags.")
                    errorMessage = "Post konnte nicht gefunden werden."
                }
            } else {
                DeepLinkItemLoaderView.logger.warning("Item \(itemID) not found with public flags and user is not logged in. Skipping broad flags retry.")
                errorMessage = "Post konnte nicht gefunden werden oder ist nur angemeldet sichtbar."
            }
        } catch {
            DeepLinkItemLoaderView.logger.error("Error loading item ID \(itemID) for deep link: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
// --- END OF COMPLETE FILE ---
