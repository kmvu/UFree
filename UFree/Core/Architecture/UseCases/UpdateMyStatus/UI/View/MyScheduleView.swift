//
//  MyScheduleView.swift
//  UFree
//
//  Created by Khang Vu on 22/12/25.
//

import SwiftUI
import SwiftData
import TipKit

public struct MyScheduleView: View {
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: MyScheduleViewModel
    @ObservedObject var rootViewModel: RootViewModel
    @ObservedObject private var onboardingStore = OnboardingProgressStore.shared
    @State private var isLoaded = true
    @State private var showingSettings = false
    @State private var selectedDayForSheet: DayAvailability?
    @State private var containerWidth: CGFloat?

    /// Layout follows the width this screen really has, so an iPad split column, a folding
    /// phone opened flat, and iPhone landscape all land on the layout that fits.
    private var widthClass: AdaptiveWidthClass {
        AdaptiveWidthClass.resolve(width: containerWidth, horizontalSizeClass: horizontalSizeClass)
    }

    private var isAlone: Bool {
        rootViewModel.friendsScheduleViewModel?.friendSchedules.isEmpty != false
    }

    public init(viewModel: MyScheduleViewModel, rootViewModel: RootViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.rootViewModel = rootViewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Main Content
            if viewModel.weeklySchedule.isEmpty {
                emptyStateSection
            } else {
                ScrollView {
                    scheduleContent
                        .opacity(isLoaded ? 1 : 0)
                        .offset(y: isLoaded ? 0 : 10)
                }
            }
        }
        .readContainerWidth($containerWidth)
        .ufreePageBackground()
        .navigationTitle(navigationTitle)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                // Bell icon with notification badge
                NotificationBellButton(isPresented: .constant(false))
                
                // Settings gear icon
                Button(action: {
                    showingSettings = true
                }) {
                    Image(systemName: "gearshape")
                        .font(.body)
                }
                .accessibilityIdentifier("settings.open")
                
                // Menu with sign out
                Menu {
                    Button(role: .destructive, action: {
                        rootViewModel.signOut()
                    }) {
                        Label("Sign Out", systemImage: "arrow.left.square")
                    }
                    .accessibilityIdentifier("settings.signOut")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                }
                .accessibilityIdentifier("settings.menu")
            }
        }
        .adaptiveSheet(isPresented: $showingSettings, detents: [.large]) {
            if let friendRepo = rootViewModel.friendsViewModel?.friendRepository {
                SettingsView(
                    viewModel: SettingsViewModel(
                        authRepository: rootViewModel.authRepository,
                        friendRepository: friendRepo,
                        wipeLocalData: { [modelContext] in
                            if TestConfiguration.isRunningUITests
                                || TestConfiguration.isLiveUIAutomation {
                                // SwiftData `delete(model:)` tears down the XCUITest process.
                                LocalEngagementReset.resetAll()
                                return
                            }
                            do {
                                try modelContext.delete(model: PersistentDayAvailability.self)
                                try modelContext.save()
                            } catch {
                                #if DEBUG
                                UFreeLog.debug("⚠️ Failed to wipe local SwiftData: \(error)")
                                #endif
                            }
                            await LocalEngagementReset.resetAll()
                        }
                    ),
                    onFinished: { showingSettings = false },
                    onAccountDeleted: {
                        rootViewModel.currentUser = nil
                        rootViewModel.authPhase = .unauthenticated
                    }
                )
            }
        }
        .task {
            await viewModel.loadSchedule()
            ScheduleSnapshotStore.write(viewModel.weeklySchedule)
            if ScheduleSnapshotStore.consumePendingFreeToday(),
               let today = viewModel.weeklySchedule.first(where: { Calendar.current.isDateInToday($0.date) }) {
                var updated = today
                updated.status = .free
                viewModel.updateStatus(for: updated)
            }
            if UserDefaults.standard.string(forKey: ScheduleSnapshotStore.pendingTabKey) == "feed" {
                UserDefaults.standard.removeObject(forKey: ScheduleSnapshotStore.pendingTabKey)
                rootViewModel.activeTab = .feed
            }

            // Trigger staggered animations after content loads
            withAnimation(.easeOut(duration: 0.4).delay(0.1)) {
                isLoaded = true
            }
        }
        .adaptiveSheet(item: $selectedDayForSheet) { day in
            DayDetailsBottomSheet(day: day) { updatedDay in
                viewModel.updateStatus(for: updatedDay)
            }
        }
        .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") {
                viewModel.errorMessage = nil
            }
        } message: {
            if let error = viewModel.errorMessage {
                Text(error)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            OnboardingBottomCue(
                rootViewModel: rootViewModel,
                onboardingStore: onboardingStore,
                showsPairBanner: false
            )
        }
    }

    // MARK: - Computed Properties

    private var navigationTitle: String {
        if let name = rootViewModel.currentUser?.displayName, !name.isEmpty {
            return "Hello, \(name)"
        }
        return "Hello"
    }

    // MARK: - Sections

    /// One column until the screen is wide enough for two. On a wide screen the status
    /// banner stays in a fixed leading column and the week fills the rest.
    ///
    /// `AnyLayout` keeps the banner's identity across the switch, so rotating or resizing
    /// the window does not reset an open status drawer.
    private var scheduleContent: some View {
        let isTwoColumn = widthClass == .expanded && !dynamicTypeSize.isAccessibilitySize
        let layout = isTwoColumn
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))

        return layout {
            VStack(spacing: 0) {
                StatusBannerView(scheduleViewModel: viewModel)
                    .padding()

                if isTwoColumn, isAlone {
                    inviteHintButton
                }
            }
            .frame(width: isTwoColumn ? AdaptiveLayout.leadingColumnWidth : nil)

            // My Week - availability editing only
            myWeekCarouselSection
                .padding(.vertical, isTwoColumn ? 16 : 24)

            // Light invite hint when still alone (first-hangout coach lives on Who's Free)
            if !isTwoColumn, isAlone {
                inviteHintButton
            }
        }
        .frame(
            maxWidth: isTwoColumn
                ? AdaptiveLayout.twoColumnMaxWidth
                : (widthClass == .medium ? AdaptiveLayout.scheduleContentMaxWidth : .infinity)
        )
        .frame(maxWidth: .infinity)
    }

    private var inviteHintButton: some View {
        Button {
            HapticManager.medium()
            rootViewModel.activeTab = .friends
        } label: {
            Label("Invite a friend to plan together", systemImage: "person.badge.plus")
                .frame(maxWidth: .infinity)
        }
        .ufreeSecondaryButton()
        .padding(.horizontal)
        .padding(.bottom, 24)
    }

    private var myWeekCarouselSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("My Week")
                .font(.headline)
                .padding(.horizontal)

            if widthClass >= .medium {
                LazyVGrid(
                    columns: [
                        GridItem(
                            .adaptive(
                                minimum: AdaptiveLayout.scheduleDayCardMinWidth,
                                maximum: AdaptiveLayout.scheduleDayCardMaxWidth
                            ),
                            spacing: 12
                        )
                    ],
                    alignment: .leading,
                    spacing: 12
                ) {
                    ForEach(viewModel.weeklySchedule) { day in
                        dayCard(for: day)
                    }
                }
                .padding(.horizontal)
                // Same identifier as the carousel: UI tests look the week up by it.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("schedule.weekCarousel")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(viewModel.weeklySchedule) { day in
                            dayCard(for: day)
                        }
                    }
                    .padding(.horizontal)
                    // Room for the selected card's shadow, which the scroll view would clip.
                    .padding(.vertical, 14)
                }
                .padding(.vertical, -6)
                .accessibilityIdentifier("schedule.weekCarousel")
            }
        }
    }

    @ViewBuilder
    private func dayCard(for day: DayAvailability) -> some View {
        let dayKey = DateFormatter.yyyyMMdd.string(from: day.date)
        DayStatusCardView(
            day: day,
            isSelected: Calendar.current.isDate(day.date, inSameDayAs: viewModel.selectedDate),
            color: day.status.displayColor,
            onTap: {
                UFreeMotion.animate(UFreeMotion.snappy) {
                    viewModel.selectedDate = day.date
                }
                HapticManager.light()
                selectedDayForSheet = day
            }
        )
        // One hittable element for XCUITest — avoid matching child StaticText ("Sat").
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("schedule.day.\(dayKey)")
        .accessibilityLabel(
            "\(day.date.formatted(.dateTime.weekday(.wide))), \(day.status.displayName)"
        )
        .onLongPressGesture {
            HapticManager.medium()
            selectedDayForSheet = day
        }
        .popoverTip(PartialDayWindowTip())
    }

    private var emptyStateSection: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "person.crop.circle.badge.plus")
                .font(.ufree(size: 64))
                .foregroundColor(.gray)

            VStack(spacing: 8) {
                Text("No Friends Yet")
                    .font(.headline)
                Text("Invite friends to see their availability")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button(action: {
                HapticManager.medium()
                rootViewModel.activeTab = .friends
            }) {
                Text("Find Friends")
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color.accentColor)
                    .cornerRadius(20)
                    .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)
            }
            .buttonStyle(InteractiveButtonStyle())
            .padding()

            Spacer()
        }
        .padding()
    }
}

#Preview {
    MyScheduleView(
        viewModel: MyScheduleViewModel(
            updateUseCase: UpdateMyStatusUseCase(repository: MockAvailabilityRepository()),
            repository: MockAvailabilityRepository()
        ),
        rootViewModel: RootViewModel(authRepository: MockAuthRepository())
    )
}
