//
//  FriendsView.swift
//  UFree
//
//  Created by Khang Vu on 05/01/26.
//

import SwiftUI

public struct FriendsView: View {
    @StateObject private var viewModel: FriendsViewModel
    @ObservedObject var rootViewModel: RootViewModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @FocusState private var isSearchFocused: Bool
    @State private var friendPendingRemoval: UserProfile?
    @State private var containerWidth: CGFloat?

    /// Two columns once the screen is wide enough: my code and invite link stay on the
    /// leading side while requests, friends, and search scroll beside them.
    private var isTwoColumn: Bool {
        AdaptiveWidthClass.resolve(
            width: containerWidth,
            horizontalSizeClass: horizontalSizeClass
        ) == .expanded
    }

    /// Changes whenever a row is added or removed, so the lists animate as one.
    private var listFingerprint: [String] {
        viewModel.incomingRequests.compactMap(\.id)
            + viewModel.friends.compactMap(\.id)
            + viewModel.discoveredUsers.compactMap(\.id)
            + [viewModel.searchResult?.id ?? ""]
    }

    public init(friendRepository: FriendRepositoryProtocol, rootViewModel: RootViewModel) {
        self.init(viewModel: FriendsViewModel(friendRepository: friendRepository), rootViewModel: rootViewModel)
    }

    /// Accepts a pre-built ViewModel so callers can supply their own contacts repository
    /// instead of the `AppleContactsRepository` default.
    public init(viewModel: FriendsViewModel, rootViewModel: RootViewModel) {
        self.rootViewModel = rootViewModel
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // `AnyLayout` keeps the QR card's identity when the columns change.
                let layout = isTwoColumn
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                    : AnyLayout(VStackLayout(spacing: 24))

                layout {
                    if let userId = rootViewModel.currentUser?.id {
                        VStack(spacing: 24) {
                            DiscoveryCardView(viewModel: viewModel, userId: userId)

                            shareInviteLinkButton(userId: userId)
                        }
                        .frame(
                            maxWidth: isTwoColumn
                                ? AdaptiveLayout.leadingColumnWidth
                                : AdaptiveLayout.readableContentMaxWidth
                        )
                    }

                    VStack(spacing: 12) {
                        if let name = viewModel.qrConfirmationName {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Request sent to \(name)")
                                    .font(.headline)
                                Text("They’ll see it the next time they open UFree.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Button("OK") { viewModel.qrConfirmationName = nil }
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .ufreeCard()
                            .accessibilityIdentifier("friends.qrConfirmation")
                        }
                        incomingRequestsSection
                        myFriendsSection
                        suggestedFromContactsSection
                            .id("bottomOfPage")
                    }
                    .frame(maxWidth: AdaptiveLayout.readableContentMaxWidth)
                    .ufreeAnimation(UFreeMotion.fluid, value: listFingerprint)
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .readContainerWidth($containerWidth)
            .ufreePageBackground()
            .onChange(of: isSearchFocused) { _, focused in
                if focused {
                    // Small delay to allow keyboard to begin appearing and ScrollView to adjust
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo("bottomOfPage", anchor: .bottom)
                        }
                    }
                }
            }
        }
        .navigationTitle("Friends")
        .overlay { if viewModel.isLoading { ProgressView() } }
        .onAppear {
            Task { await viewModel.refreshFriends() }
        }
        .task {
            // Warm listeners if this tab is opened before MainAppView.onAppear finishes.
            // The integration host must not attach them; they stall the emulator clear.
            guard !TestConfiguration.isRunningIntegrationTests || TestConfiguration.isLiveUIAutomation else {
                return
            }
            viewModel.listenToRequests()
            viewModel.listenToFriends()
            await viewModel.loadFriends()
            if let scanned = TestConfiguration.uiTestScannedProfileId {
                await viewModel.handleScannedCode(scanned)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NotificationBellButton(isPresented: .constant(false))
            }
        }
        .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            if let error = viewModel.errorMessage { Text(error) }
        }
        .alert("Report sent", isPresented: .constant(viewModel.successMessage != nil)) {
            Button("OK") { viewModel.successMessage = nil }
        } message: {
            if let message = viewModel.successMessage { Text(message) }
        }
        .alert("Permission Needed", isPresented: $viewModel.showPermissionAlert) {
            Button("Settings", role: .cancel) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .destructive) {}
        } message: {
            Text("Please allow Contacts access in Settings to find friends.")
        }
        .alert("Remove Friend?", isPresented: removalConfirmationIsPresented) {
            Button("Remove", role: .destructive) {
                if let friend = friendPendingRemoval {
                    Task { await viewModel.removeFriend(friend) }
                }
                friendPendingRemoval = nil
            }
            Button("Cancel", role: .cancel) {
                friendPendingRemoval = nil
            }
        } message: {
            if let friend = friendPendingRemoval {
                Text("\(friend.displayName) will be removed from your trusted circle. You can add them again anytime.")
            }
        }
    }

    private var removalConfirmationIsPresented: Binding<Bool> {
        Binding(
            get: { friendPendingRemoval != nil },
            set: { isPresented in
                if !isPresented {
                    friendPendingRemoval = nil
                }
            }
        )
    }

    @ViewBuilder
    private func shareInviteLinkButton(userId: String) -> some View {
        if let inviteURL = AppLinks.profileInvite(userId: userId) {
            shareInviteLinkContent(inviteURL: inviteURL)
        }
    }

    @ViewBuilder
    private func shareInviteLinkContent(inviteURL: URL) -> some View {
        ShareLink(
            item: inviteURL,
            subject: Text("Join me on UFree"),
            message: Text("Add me on UFree so we can find a free night: \(inviteURL.absoluteString)")
        ) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.2))
                        .frame(width: 44, height: 44)

                    Image(systemName: "link")
                        .font(.title3)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Share Invite Link")
                        .font(.headline)
                    Text("Add me on UFree so we can find a free night")
                        .font(.caption)
                        .opacity(0.9)
                }

                Spacer()

                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [Color.accentColor, Color.accentColor.opacity(0.8)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .foregroundColor(.white)
            .clipShape(UFreeRadius.shape(UFreeRadius.card))
            .shadow(color: Color.accentColor.opacity(0.3), radius: 10, x: 0, y: 5)
        }
        .ufreePressable(scale: 0.97)
        .simultaneousGesture(TapGesture().onEnded {
            HapticManager.medium()
        })
    }

    @ViewBuilder
    private var incomingRequestsSection: some View {
        if !viewModel.incomingRequests.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Friend Requests")
                    .font(.subheadline).bold()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                
                ForEach(viewModel.incomingRequests) { request in
                    HStack(spacing: 12) {
                        Circle().fill(Color.green.opacity(0.2)).frame(width: 40, height: 40)
                            .overlay { Text(String(request.fromName.prefix(1))).font(.headline).foregroundColor(.green) }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text(request.fromName).font(.headline)
                            Text("wants to be friends").font(.caption).foregroundStyle(.secondary)
                        }
                        
                        Spacer()
                        
                        HStack(spacing: 8) {
                            Button {
                                Task { await viewModel.acceptRequest(request) }
                            } label: {
                                if viewModel.isProcessingRequest(request) {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Text("Accept")
                                }
                            }
                            .ufreeCompactButton(tint: .green)
                            .disabled(viewModel.hasActiveRequestAction)
                            .accessibilityIdentifier("friends.accept")

                            Button(role: .destructive) {
                                Task { await viewModel.declineRequest(request) }
                            } label: {
                                if viewModel.isProcessingRequest(request) {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "xmark")
                                }
                            }
                            .accessibilityIdentifier("friends.decline")
                            .accessibilityLabel("Decline")
                            .ufreeCompactButton(prominent: false, tint: .secondary)
                            .disabled(viewModel.hasActiveRequestAction)
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .ufreeCard()
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
        }
    }

    @ViewBuilder
    private var myFriendsSection: some View {
        if !viewModel.friends.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("My Trusted Circle")
                    .font(.subheadline).bold()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                
                ForEach(viewModel.friends) { friend in
                    friendRow(for: friend, isDiscovered: false)
                }
            }
        }
    }

    @ViewBuilder
    private var suggestedFromContactsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Suggested from Contacts")
                .font(.subheadline).bold()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 12)
            
            VStack(spacing: 8) {
                // Search by Phone
                HStack(spacing: 12) {
                    Image(systemName: "phone.fill")
                        .foregroundColor(.secondary)
                        .font(.subheadline)
                    
                    TextField("Find by Phone Number", text: $viewModel.searchText)
                        .keyboardType(.phonePad)
                        .submitLabel(.search)
                        .focused($isSearchFocused)
                        .onSubmit { Task { await viewModel.performPhoneSearch() } }
                        .disabled(viewModel.isSearching)
                        .accessibilityIdentifier("friends.searchPhone")

                    if let seededPhone = TestConfiguration.uiTestSearchPhone {
                        Button("Search") {
                            viewModel.searchText = seededPhone
                            Task { await viewModel.performPhoneSearch() }
                        }
                        .accessibilityIdentifier("friends.searchSeededPhone")
                    }
                    
                    if !viewModel.searchText.isEmpty {
                        Button(action: {
                            HapticManager.medium()
                            Task { await viewModel.performPhoneSearch() }
                        }) {
                            if viewModel.isSearching {
                                ProgressView().frame(width: 20, height: 20)
                            } else {
                                Image(systemName: "arrow.right.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .disabled(viewModel.isSearching)
                    }
                }
                .id("searchField")
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .ufreeCard()
                
                // Search result or empty state button
                if let result = viewModel.searchResult {
                    friendRow(for: result, isDiscovered: true, source: "manual")
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else if viewModel.discoveredUsers.isEmpty {
                    Button(action: {
                        Task { await viewModel.findFriendsFromContacts() }
                    }) {
                        Label("Sync Contacts", systemImage: "person.2.badge.gearshape")
                            .frame(maxWidth: .infinity)
                    }
                    .ufreeSecondaryButton()
                    .accessibilityIdentifier("friends.syncContacts")
                } else {
                    ForEach(viewModel.discoveredUsers) { user in
                        friendRow(for: user, isDiscovered: true, source: "contact_sync")
                    }
                }
                
                Text("Secure, anonymous matching. Your phone numbers never leave your device.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
        }
    }

    private func friendRow(for user: UserProfile, isDiscovered: Bool, source: String = "manual") -> some View {
        HStack(spacing: 12) {
            Circle().fill(isDiscovered ? Color.green.opacity(0.2) : Color.blue.opacity(0.2))
                .frame(width: 40, height: 40)
                .overlay { 
                    Text(String(user.displayName.prefix(1)))
                        .font(.headline)
                        .foregroundColor(isDiscovered ? .green : .blue) 
                }
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(user.displayName).font(.headline)
                    if isDiscovered && viewModel.isContactMatched(user) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                            .help("In your contacts")
                    }
                }
                Text(
                    viewModel.isAlreadyFriend(user) || !isDiscovered
                        ? "Connected"
                        : "UFree Member"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            if isDiscovered {
                if viewModel.isAlreadyFriend(user) {
                    removeFriendButton(for: user)
                } else if viewModel.isProcessing && viewModel.isSearching {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Request") { 
                        Task { await viewModel.sendFriendRequest(to: user, source: source) } 
                    }
                    .ufreeCompactButton(tint: .green)
                    .disabled(viewModel.isProcessing)
                    .accessibilityIdentifier("friends.request")
                }
            } else {
                removeFriendButton(for: user)
                safetyMenu(for: user)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .ufreeCard()
        .transition(.scale(scale: 0.96).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("friends.friend.\(user.id ?? "")")
    }

    private func removeFriendButton(for user: UserProfile) -> some View {
        Button("Remove") {
            HapticManager.warning()
            friendPendingRemoval = user
        }
        .ufreeCompactButton(prominent: false, tint: .red)
        .disabled(viewModel.isProcessing)
        .accessibilityIdentifier("friends.remove")
        .accessibilityHint("Removes \(user.displayName) from your trusted circle")
    }

    private func safetyMenu(for user: UserProfile) -> some View {
        Menu {
            Button("Block", role: .destructive) {
                Task { await viewModel.blockFriend(user) }
            }
            Button("Report spam") { Task { await viewModel.reportFriend(user, reason: "spam") } }
            Button("Report harassment") { Task { await viewModel.reportFriend(user, reason: "harassment") } }
            Button("Report impersonation") { Task { await viewModel.reportFriend(user, reason: "impersonation") } }
            Button("Report other") { Task { await viewModel.reportFriend(user, reason: "other") } }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel("Safety options for \(user.displayName)")
        .accessibilityIdentifier("friends.safety")
    }
}

#Preview {
    let incomingRequest = FriendRequest(
        id: "req1",
        fromId: "user4",
        fromName: "Diana",
        toId: "currentUser",
        status: .pending,
        timestamp: Date()
    )
    
    let mockRepo = MockFriendRepository(
        discoveredUsers: [
            UserProfile(id: "user1", displayName: "Alice", hashedPhoneNumber: "abc123"),
            UserProfile(id: "user2", displayName: "Bob", hashedPhoneNumber: "def456")
        ],
        myFriends: [UserProfile(id: "user3", displayName: "Charlie", hashedPhoneNumber: "ghi789")],
        incomingRequests: [incomingRequest]
    )
    FriendsView(
        friendRepository: mockRepo,
        rootViewModel: RootViewModel(authRepository: MockAuthRepository())
    )
}
