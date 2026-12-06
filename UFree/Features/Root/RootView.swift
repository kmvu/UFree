//
//  RootView.swift
//  UFree
//
//  Created by Khang Vu on 31/12/25.
//

import SwiftUI
import SwiftData

struct RootView: View {
    let container: ModelContainer
    let authRepository: AuthRepository

    @StateObject private var rootViewModel: RootViewModel
    @StateObject private var scheduleViewModel: MyScheduleViewModel
    @StateObject private var friendsScheduleViewModel: FriendsScheduleViewModel
    @StateObject private var friendsViewModel: FriendsViewModel
    @StateObject private var notificationViewModel: NotificationViewModel
    let friendRepository: FriendRepositoryProtocol
    private let localAvailabilityRepository: SwiftDataAvailabilityRepository
    private let compositeAvailabilityRepository: CompositeAvailabilityRepository

    init(container: ModelContainer, authRepository: AuthRepository) {
        self.container = container
        self.authRepository = authRepository

        // 1. Setup Repositories — local SwiftData is UID-scoped via bind(userId:)
        let localAvailability: SwiftDataAvailabilityRepository
        let availabilityRepo: CompositeAvailabilityRepository
        let friendRepo: FriendRepositoryProtocol
        let notificationRepo: NotificationRepository

        if TestConfiguration.isRunningUITests {
            localAvailability = UITestingBootstrap.makeLocalAvailability(container: container)
            let remoteAvailability = UITestingBootstrap.makeAvailabilityRemote()
            availabilityRepo = CompositeAvailabilityRepository(
                local: localAvailability,
                remote: remoteAvailability
            )
            friendRepo = UITestingBootstrap.makeFriendRepository()
            notificationRepo = UITestingBootstrap.makeNotificationRepository()
        } else {
            localAvailability = SwiftDataAvailabilityRepository(container: container)
            availabilityRepo = CompositeAvailabilityRepository(
                local: localAvailability,
                remote: FirebaseAvailabilityRepository()
            )
            friendRepo = FirebaseFriendRepository()
            notificationRepo = FirebaseNotificationRepository()
        }

        self.localAvailabilityRepository = localAvailability
        self.compositeAvailabilityRepository = availabilityRepo
        self.friendRepository = friendRepo

        // 2. Instantiate ViewModels (Non-StateObject versions for injection)
        let scheduleVM = MyScheduleViewModel(
            updateUseCase: UpdateMyStatusUseCase(repository: availabilityRepo),
            repository: availabilityRepo
        )
        let friendsScheduleVM = FriendsScheduleViewModel(
            friendRepository: friendRepo,
            availabilityRepository: availabilityRepo,
            notificationRepository: notificationRepo
        )
        let friendsVM = FriendsViewModel(friendRepository: friendRepo)
        let notificationVM = NotificationViewModel(repository: notificationRepo)
        let rootVM = RootViewModel(authRepository: authRepository)

        if TestConfiguration.isRunningUITests, TestConfiguration.uiTestingScenario == .login {
            rootVM.authPhase = .unauthenticated
        } else if TestConfiguration.isRunningUITests,
                  (authRepository as? MockAuthRepository)?.isSignedIn == false {
            // Account deletion / sign-out already cleared the mock. Do not
            // resurrect a session if SwiftUI reconstructs RootView.
            rootVM.authPhase = .unauthenticated
        } else if TestConfiguration.isRunningUITests {
            // Deterministic authenticated entry for XCUITest (avoid AsyncStream attach races).
            let uiUser = User(
                id: UITestingBootstrap.uiTestUserId,
                isAnonymous: false,
                displayName: "UI Tester"
            )
            rootVM.currentUser = uiUser
            rootVM.authPhase = .authenticated
        }

        // 3. Inject dependencies into Root
        rootVM.friendsScheduleViewModel = friendsScheduleVM
        rootVM.friendsViewModel = friendsVM
        notificationVM.bind(
            friendsViewModel: friendsVM,
            scheduleViewModel: scheduleVM,
            rootViewModel: rootVM
        )

        // 4. Wrap in StateObjects for SwiftUI lifecycle
        _rootViewModel = StateObject(wrappedValue: rootVM)
        _scheduleViewModel = StateObject(wrappedValue: scheduleVM)
        _friendsScheduleViewModel = StateObject(wrappedValue: friendsScheduleVM)
        _friendsViewModel = StateObject(wrappedValue: friendsVM)
        _notificationViewModel = StateObject(wrappedValue: notificationVM)
    }

    var body: some View {
        Group {
            switch rootViewModel.authPhase {
            case .loading:
                SplashView()
                    .transition(.opacity)

            case .unauthenticated:
                LoginView(viewModel: LoginViewModel(
                    authRepository: authRepository,
                    friendRepository: friendRepository
                ))
                    .transition(.opacity)

            case .authenticated:
                // Wait for displayName to be available before showing main app
                if let user = rootViewModel.currentUser,
                   let displayName = user.displayName, !displayName.isEmpty {
                    MainAppView(
                        authRepository: authRepository,
                        rootViewModel: rootViewModel,
                        user: user,
                        friendRepository: friendRepository,
                        scheduleViewModel: scheduleViewModel,
                        friendsScheduleViewModel: friendsScheduleViewModel,
                        friendsViewModel: friendsViewModel,
                        notificationViewModel: notificationViewModel
                    )
                    .transition(.opacity)
                } else {
                    // Still waiting for displayName to load
                    SplashView()
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.3), value: rootViewModel.authPhase)
        .animation(.easeOut(duration: 0.3), value: rootViewModel.currentUser?.displayName)
        .onChange(of: rootViewModel.authPhase) { oldPhase, newPhase in
            if newPhase == .authenticated {
                Task {
                    await friendsScheduleViewModel.loadFriendsSchedules()
                    await friendsViewModel.loadFriends()
                }
            }
        }
        .onChange(of: rootViewModel.currentUser?.id) { _, newId in
            bindLocalUserScope(newId)
        }
        .onAppear {
            bindLocalUserScope(rootViewModel.currentUser?.id)
        }
    }

    /// Scope SwiftData + onboarding prefs to the signed-in UID; flush pending sync.
    private func bindLocalUserScope(_ userId: String?) {
        if let userId, !userId.isEmpty {
            localAvailabilityRepository.bind(userId: userId)
            OnboardingProgressStore.shared.bind(userId: userId)
            NudgeReplyStore.shared.bind(userId: userId)
            BondProgressStore.shared.bind(userId: userId)
            friendsScheduleViewModel.hydratePersistedReplies()
            Task {
                await compositeAvailabilityRepository.retryPendingSync()
            }
        } else {
            OnboardingProgressStore.shared.bind(userId: nil)
            NudgeReplyStore.shared.bind(userId: nil)
            BondProgressStore.shared.bind(userId: nil)
            LocalNotificationScheduler.shared.cancelAll()
        }
    }
}

// MARK: - Main App View (after login)

struct MainAppView: View {
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    let authRepository: AuthRepository
    @ObservedObject var rootViewModel: RootViewModel
    let user: User
    let friendRepository: FriendRepositoryProtocol
    let scheduleViewModel: MyScheduleViewModel
    let friendsScheduleViewModel: FriendsScheduleViewModel
    let friendsViewModel: FriendsViewModel
    @ObservedObject var notificationViewModel: NotificationViewModel
    @ObservedObject private var onboardingStore = OnboardingProgressStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                adaptiveSidebarLayout
            } else {
                tabBarLayout
            }
        }
        .background { keyboardShortcutCatcher }
        .sheet(isPresented: $rootViewModel.showPairOnboardingSheet) {
            PairOnboardingChecklistView(
                hasInvited: !friendsViewModel.friends.isEmpty,
                hasMarkedFree: onboardingStore.hasMarkedFreeDay,
                hasHandshake: onboardingStore.hasCompletedFirstHandshake,
                onInvite: {
                    rootViewModel.showPairOnboardingSheet = false
                    rootViewModel.activeTab = .friends
                },
                onMarkFree: {
                    rootViewModel.showPairOnboardingSheet = false
                    rootViewModel.activeTab = .schedule
                    rootViewModel.showWeekendCTA = true
                },
                onNotNow: {
                    rootViewModel.showPairOnboardingSheet = false
                },
                onDontShowAgain: {
                    onboardingStore.dismissPairChecklistPermanently()
                    rootViewModel.showPairOnboardingSheet = false
                    rootViewModel.showPairOnboardingBanner = false
                }
            )
            .onAppear {
                AnalyticsManager.logOnboardingChecklistShown()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(.regularMaterial)
        }
        .sheet(item: $rootViewModel.deepLinkProfileId) { userId in
            // Profile Card View for Deep Links
            VStack(spacing: 20) {
                ProfileResolutionView(userId: userId, friendsViewModel: friendsViewModel)
                
                Button("Cancel") { rootViewModel.deepLinkProfileId = nil }.foregroundStyle(.secondary)
            }
            .padding()
            .adaptiveContentWidth(AdaptiveLayout.formContentMaxWidth)
            .presentationDetents([.medium, .large])
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("deepLink.profile")
        }
        .sheet(isPresented: $rootViewModel.showWeekendCTA) {
            WeekendFreePromptView(
                onMarkWeekendFree: {
                    Task {
                        await scheduleViewModel.markWeekendFree()
                        AnalyticsManager.logWeekendCTAAccepted()
                        OnboardingProgressStore.shared.consumeWeekendCTA()
                        rootViewModel.showWeekendCTA = false
                        rootViewModel.activeTab = .feed
                        onboardingStore.activatePostConnectCoach()
                    }
                },
                onDismiss: {
                    AnalyticsManager.logWeekendCTADismissed()
                    OnboardingProgressStore.shared.consumeWeekendCTA()
                    rootViewModel.showWeekendCTA = false
                    // Stay on Schedule with a soft next-mission chip.
                    rootViewModel.activeTab = .schedule
                    onboardingStore.activatePostConnectCoach()
                }
            )
            .adaptiveContentWidth(AdaptiveLayout.formContentMaxWidth)
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $rootViewModel.hangoutPrompt) { prompt in
            HangoutConfirmSheet(
                friendName: prompt.friendName,
                weekdayLabel: hangoutWeekdayLabel(for: prompt.dayKey),
                onConfirm: {
                    Task {
                        await notificationViewModel.confirmHangoutPrompt()
                    }
                },
                onDismiss: {
                    notificationViewModel.dismissHangoutPrompt()
                }
            )
            .adaptiveContentWidth(AdaptiveLayout.formContentMaxWidth)
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $notificationViewModel.showNotificationCenter) {
            NotificationCenterView(viewModel: notificationViewModel)
                .adaptiveNotificationCenterPresentation()
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if let banner = notificationViewModel.incomingBanner {
                    NotificationBannerView(notification: banner) {
                        notificationViewModel.handleIncomingBannerTap()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let toast = rootViewModel.celebrationToast {
                    CelebrationToastCard(message: toast)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .animation(
            .spring(response: 0.35, dampingFraction: 0.86),
            value: notificationViewModel.incomingBanner.map {
                "\($0.senderId)-\($0.type.rawValue)-\($0.date.timeIntervalSince1970)"
            }
        )
        .animation(
            .spring(response: 0.4, dampingFraction: 0.78),
            value: rootViewModel.celebrationToast
        )
        .environment(\.notificationViewModel, notificationViewModel)
        .onOpenURL { url in
            handleUniversalLink(url)
        }
        .onAppear {
            // Seeded Alex friend would otherwise look like a live 0→1 accept and open
            // the weekend CTA sheet, which blocks Who's Free tab switches in XCUITest.
            if TestConfiguration.isRunningUITests || TestConfiguration.isLiveUIAutomation {
                LocalEngagementReset.resetAll()
                if TestConfiguration.isLiveUIAutomation
                    || TestConfiguration.uiTestingScenario != .firstConnect {
                    onboardingStore.prepareForUITestingWithSeededFriends()
                }
            }
            wireHandshakeCallback()
            // The integration host must not keep watches open — they stall the
            // emulator clear. Layer B/C sets the same flag and still needs them.
            if !TestConfiguration.isRunningIntegrationTests || TestConfiguration.isLiveUIAutomation {
                friendsViewModel.listenToRequests()
                friendsViewModel.listenToFriends()
                // RootView builds the VM while signed out (`UI_TEST_RESET_AUTH` / Login).
                // `listenToNotifications` finishes immediately with no uid — restart now.
                notificationViewModel.startListening()
            }
            onboardingStore.trackReopenIfNeeded()
            if rootViewModel.deepLinkProfileId == nil,
               let raw = TestConfiguration.uiTestOpenURL,
               let url = URL(string: raw) {
                handleUniversalLink(url)
            }
            Task {
                if friendsViewModel.friends.isEmpty {
                    await friendsViewModel.loadFriends()
                }
                syncPairChecklistVisibility()
            }
            // Present pending weekend CTA only when no celebration toast is active
            // (avoids stacking with first-connection toast).
            if TestConfiguration.isLiveUIAutomation {
                // Simulator UserDefaults can migrate leftover pendingWeekendCTA onto
                // a new anonymous UID and cover Friends / Accept during Layer B/C.
                rootViewModel.showWeekendCTA = false
                rootViewModel.showPairOnboardingSheet = false
            } else if (!TestConfiguration.isRunningUITests
                || TestConfiguration.uiTestingScenario == .firstConnect),
               onboardingStore.shouldPresentWeekendCTAAfterConnection,
               rootViewModel.celebrationToast == nil {
                rootViewModel.showWeekendCTA = true
            }
            refreshWeekendReminders()
            notificationViewModel.presentNextHangoutPromptIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshWeekendReminders()
            notificationViewModel.presentNextHangoutPromptIfNeeded()
        }
        .onChange(of: friendsViewModel.friends.count) { oldCount, newCount in
            handleFriendsCountChange(from: oldCount, to: newCount)
            refreshWeekendReminders()
        }
        .onChange(of: friendsViewModel.friends.compactMap(\.id).sorted().joined(separator: ",")) { _, _ in
            friendsScheduleViewModel.observeFriendSet(friendsViewModel.friends.compactMap(\.id))
        }
        .onChange(of: onboardingStore.hasInvitedFriend) { wasInvited, isInvited in
            if !wasInvited && isInvited {
                rootViewModel.presentOnboardingStepFeedback(
                    OnboardingProgressStore.inviteStepToastMessage
                )
            }
        }
        .onChange(of: onboardingStore.hasMarkedFreeDay) { wasMarked, isMarked in
            if (!TestConfiguration.isRunningUITests
                || TestConfiguration.uiTestingScenario == .firstConnect),
               !wasMarked && isMarked {
                rootViewModel.presentOnboardingStepFeedback(
                    OnboardingProgressStore.freeDayStepToastMessage
                )
            }
        }
    }

    private func handleFriendsCountChange(from oldCount: Int, to newCount: Int) {
        if TestConfiguration.isLiveUIAutomation
            || (TestConfiguration.isRunningUITests
                && TestConfiguration.uiTestingScenario != .firstConnect) {
            syncPairChecklistVisibility()
            return
        }
        if onboardingStore.shouldCelebrateFirstConnection(
            previousFriendCount: oldCount,
            newFriendCount: newCount
        ) {
            onboardingStore.markFirstHandshake()
            let friendName = friendsViewModel.friends.first?.displayName
            rootViewModel.celebrateFirstConnection(friendName: friendName, store: onboardingStore)
            Task {
                await friendsScheduleViewModel.loadFriendsSchedules()
            }
            return
        }
        syncPairChecklistVisibility()
    }

    private func syncPairChecklistVisibility() {
        let friendCount = friendsViewModel.friends.count
        if friendCount > 0 {
            // Returning users / already-connected: sync progress without celebration.
            onboardingStore.acknowledgeExistingFriends()
            rootViewModel.showPairOnboardingBanner = false
            rootViewModel.showPairOnboardingSheet = false
            return
        }
        let show = onboardingStore.shouldShowPairOnboardingBanner(friendCount: friendCount)
        rootViewModel.showPairOnboardingBanner = show
        if !show {
            rootViewModel.showPairOnboardingSheet = false
        }
    }

    private func wireHandshakeCallback() {
        friendsViewModel.onAcceptCompleted = { friendName, wasFirstFriend in
            rootViewModel.handlePostAccept(
                friendName: friendName,
                wasFirstFriend: wasFirstFriend,
                store: onboardingStore
            )
            Task {
                await friendsScheduleViewModel.loadFriendsSchedules()
            }
        }
    }

    /// Hidden buttons so an iPad keyboard can switch sections and refresh without a menu bar.
    private var keyboardShortcutCatcher: some View {
        Group {
            Button("Schedule") { rootViewModel.activeTab = .schedule }
                .keyboardShortcut("1", modifiers: .command)
            Button("Who's Free?") { rootViewModel.activeTab = .feed }
                .keyboardShortcut("2", modifiers: .command)
            Button("Add Friends") { rootViewModel.activeTab = .friends }
                .keyboardShortcut("3", modifiers: .command)
            Button("Refresh") {
                Task {
                    await friendsViewModel.refreshFriends()
                    await friendsScheduleViewModel.loadFriendsSchedules(showLoading: false)
                }
            }
            .keyboardShortcut("r", modifiers: .command)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func refreshWeekendReminders() {
        LocalNotificationScheduler.shared.refresh(friendCount: friendsViewModel.friends.count)
    }

    private func hangoutWeekdayLabel(for dayKey: String) -> String? {
        guard let date = AppNotification.date(from: dayKey) else { return nil }
        return date.formatted(.dateTime.weekday(.wide))
    }

    // MARK: - Layouts

    @ViewBuilder
    private var tabBarLayout: some View {
        TabView(selection: $rootViewModel.activeTab) {
            // MARK: - Schedule Tab
            NavigationStack {
                MyScheduleView(viewModel: scheduleViewModel, rootViewModel: rootViewModel)
                    .navigationBarTitleDisplayMode(.large)
            }
            .tabItem {
                Label("Schedule", systemImage: "calendar")
                    .accessibilityIdentifier("tab.schedule")
            }
            .tag(RootViewModel.Tab.schedule)

            // MARK: - Friends Feed Tab
            NavigationStack {
                FriendsScheduleView(
                    viewModel: friendsScheduleViewModel,
                    scheduleViewModel: scheduleViewModel,
                    rootViewModel: rootViewModel
                )
                .navigationTitle("Who's Free?")
                .navigationBarTitleDisplayMode(.large)
            }
            .tabItem {
                Label("Who's Free?", systemImage: "person.2.fill")
                    .accessibilityIdentifier("tab.whosFree")
            }
            .tag(RootViewModel.Tab.feed)

            // MARK: - Add Friends Tab
            NavigationStack {
                FriendsView(
                    viewModel: friendsViewModel,
                    rootViewModel: rootViewModel
                )
                .navigationTitle("Friends")
                .navigationBarTitleDisplayMode(.large)
            }
            .tabItem {
                Label("Add Friends", systemImage: "person.badge.plus")
                    .accessibilityIdentifier("tab.friends")
            }
            .tag(RootViewModel.Tab.friends)
        }
    }

    @ViewBuilder
    private var adaptiveSidebarLayout: some View {
        NavigationSplitView {
            List(selection: Binding(
                get: { rootViewModel.activeTab },
                set: { if let newValue = $0 { rootViewModel.activeTab = newValue } }
            )) {
                NavigationLink(value: RootViewModel.Tab.schedule) {
                    Label("Schedule", systemImage: "calendar")
                }
                .accessibilityIdentifier("tab.schedule")
                NavigationLink(value: RootViewModel.Tab.feed) {
                    Label("Who's Free?", systemImage: "person.2.fill")
                }
                .accessibilityIdentifier("tab.whosFree")
                NavigationLink(value: RootViewModel.Tab.friends) {
                    Label("Add Friends", systemImage: "person.badge.plus")
                }
                .accessibilityIdentifier("tab.friends")
            }
            .navigationTitle("UFree")
        } detail: {
            switch rootViewModel.activeTab {
            case .schedule:
                NavigationStack {
                    MyScheduleView(viewModel: scheduleViewModel, rootViewModel: rootViewModel)
                }
            case .feed:
                NavigationStack {
                    FriendsScheduleView(
                        viewModel: friendsScheduleViewModel,
                        scheduleViewModel: scheduleViewModel,
                        rootViewModel: rootViewModel
                    )
                    .navigationTitle("Who's Free?")
                }
            case .friends:
                NavigationStack {
                    FriendsView(
                        viewModel: friendsViewModel,
                        rootViewModel: rootViewModel
                    )
                    .navigationTitle("Friends")
                }
            }
        }
    }
    
    // MARK: - Universal Links Handler
    
    /// Handles incoming Universal Links (App Site Association)
    /// Example: https://ufree-313a2.web.app/notification/user123
    private func handleUniversalLink(_ url: URL) {
        let deepLink = DeepLink.parse(url)
        AnalyticsManager.logLinkOpened(route: deepLink.analyticsRoute)
        
        switch deepLink {
        case .notification(let userId):
            notificationViewModel.highlightedSenderId = userId
            notificationViewModel.openNotificationCenter()
            
        case .profile(let userId):
            // Trigger profile sheet via RootViewModel
            rootViewModel.deepLinkProfileId = userId
            
        case .unknown:
            #if DEBUG
            UFreeLog.debug("Unknown deep link route")
            #endif
        }
    }
}

// MARK: - Universal Link host

/// Host for invite links and Universal Links.
/// Keep `applinks:` in `UFree.entitlements` and the Firebase Hosting AASA on this host.
enum AppLinks {
    static let host = "ufree-313a2.web.app"

    static func profileInvite(userId: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/profile/\(userId)"
        return components.url
    }
}

// MARK: - Deep Link Parser

enum DeepLink {
    case notification(senderId: String)
    case profile(userId: String)
    case unknown

    /// Analytics-safe route label (no UID).
    var analyticsRoute: String {
        switch self {
        case .notification: return "notification"
        case .profile: return "profile"
        case .unknown: return "unknown"
        }
    }
    
    /// Parses Universal Link URLs into navigation actions
    /// - Parameter url: Universal Link URL (e.g., https://ufree-313a2.web.app/notification/user123)
    static func parse(_ url: URL) -> DeepLink {
        let components = url.pathComponents.filter { $0 != "/" }
        
        guard components.count >= 2 else {
            return .unknown
        }
        
        let pathType = components[0]
        let parameter = components[1]
        
        switch pathType {
        case "notification":
            return .notification(senderId: parameter)
        case "profile":
            return .profile(userId: parameter)
        default:
            return .unknown
        }
    }
}

// MARK: - Profile Resolution for Deep Links

struct ProfileResolutionView: View {
    let userId: String
    @ObservedObject var friendsViewModel: FriendsViewModel
    @State private var resolvedUser: UserProfile?
    @State private var isLoading = true
    @State private var errorMessage: String?
    
    var body: some View {
        VStack(spacing: 20) {
            if isLoading {
                ProgressView("Finding user...")
            } else if let user = resolvedUser {
                Circle().fill(Color.blue.opacity(0.1)).frame(width: 80, height: 80)
                    .overlay {
                        Text(String(user.displayName.prefix(1)))
                            .font(.ufree(size: 40, weight: .bold))
                            .foregroundColor(.blue)
                    }
                
                Text(user.displayName).font(.headline)
                Text("Connect on UFree").font(.subheadline).foregroundStyle(.secondary)
                
                Button("Send Friend Request") {
                    Task {
                        await friendsViewModel.sendFriendRequest(to: user, source: "deep_link")
                    }
                }
                .ufreePrimaryButton(isEnabled: !friendsViewModel.isProcessing)
                .disabled(friendsViewModel.isProcessing)
                .accessibilityIdentifier("deepLink.sendRequest")
            } else {
                Image(systemName: "person.fill.questionmark")
                    .font(.ufree(size: 40))
                    .foregroundColor(.gray)
                
                Text(errorMessage ?? "User not found").font(.headline)
                Text("The link might be invalid or the user may have deleted their account.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            await resolveUser()
        }
    }
    
    private func resolveUser() async {
        do {
            resolvedUser = try await friendsViewModel.friendRepository.findUserById(userId)
            isLoading = false
        } catch {
            errorMessage = "Failed to load profile"
            isLoading = false
        }
    }
}

#Preview {
    RootView(
        container: {
            do {
                let config = ModelConfiguration(isStoredInMemoryOnly: true)
                return try ModelContainer(for: PersistentDayAvailability.self, configurations: config)
            } catch {
                fatalError("Failed to create preview container")
            }
        }(),
        authRepository: MockAuthRepository()
    )
}
