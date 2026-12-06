//
//  FriendsScheduleView.swift
//  UFree
//
//  Created by Khang Vu on 07/01/26.
//

import SwiftUI
import TipKit

public struct FriendsScheduleView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var viewModel: FriendsScheduleViewModel
    @ObservedObject var scheduleViewModel: MyScheduleViewModel
    @ObservedObject var rootViewModel: RootViewModel
    @ObservedObject private var onboardingStore = OnboardingProgressStore.shared
    @State private var containerWidth: CGFloat?

    // Display next 5 days
    private var daysToShow: [Date] {
        let today = Date()
        return (0..<5).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    /// Friends-by-days matrix once the screen is wide enough for it; stacked cards below
    /// that. Decided by measured width, so a narrow iPad split column still gets cards.
    private var usesMatrix: Bool {
        !dynamicTypeSize.isAccessibilitySize && AdaptiveWidthClass.resolve(
            width: containerWidth,
            horizontalSizeClass: horizontalSizeClass
        ) >= .medium
    }

    private func nudgeAllTitle(_ count: Int) -> String {
        String(format: String(localized: "nudge-all-count"), locale: .current, count)
    }

    private var mutualFreeSnapshot: FriendsScheduleViewModel.MutualFreeSnapshot {
        viewModel.mutualFreeSnapshot(days: daysToShow, mySchedule: scheduleViewModel.weeklySchedule)
    }

    private var showsWaitingForFriendsCopy: Bool {
        viewModel.hasUnknownOnlyFriends(in: viewModel.friendSchedules, days: daysToShow)
    }

    public init(
        viewModel: FriendsScheduleViewModel,
        scheduleViewModel: MyScheduleViewModel,
        rootViewModel: RootViewModel
    ) {
        self.viewModel = viewModel
        self.scheduleViewModel = scheduleViewModel
        self.rootViewModel = rootViewModel
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !viewModel.friendSchedules.isEmpty {
                    dayFilterSection
                }

                if showsWaitingForFriendsCopy {
                    Text("Waiting for them to mark free days.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                }

                if viewModel.isShowingSamplePreview {
                    HStack {
                        Text("Sample friend. Not a real person, and nothing is saved.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Dismiss") { viewModel.dismissSamplePreview() }
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal)
                    .accessibilityIdentifier("whosFree.sampleBanner")
                }

                notFreeHintSection
                nudgeAllSection

                if viewModel.friendSchedules.isEmpty {
                    // Keep the hero mounted while loading so large title / layout don't
                    // collapse to a blank screen with a truncated "Who's Free?" title.
                    WhoIsFreeEmptyHeroView(
                        onInvite: {
                            rootViewModel.activeTab = .friends
                        },
                        onPreviewSample: {
                            viewModel.showSamplePreview()
                        }
                    )
                    .padding(.top, 16)
                    .adaptiveContentWidth()
                    .overlay(alignment: .top) {
                        if viewModel.isLoading {
                            ProgressView()
                                .padding(.top, 8)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("whosFree.empty")
                } else if usesMatrix {
                    friendsMatrixSection
                } else {
                    ForEach(viewModel.friendSchedules) { friendDisplay in
                        FriendScheduleRow(
                            display: friendDisplay,
                            days: daysToShow,
                            viewModel: viewModel,
                            mySchedule: scheduleViewModel.weeklySchedule
                        )
                    }
                }
            }
            .padding(.vertical)
            .frame(maxWidth: usesMatrix ? AdaptiveLayout.matrixMaxWidth : .infinity)
            .frame(maxWidth: .infinity)
            .ufreeAnimation(UFreeMotion.snappy, value: viewModel.selectedDate)
        }
        .readContainerWidth($containerWidth)
        .ufreePageBackground()
        .navigationTitle("Who's Free?")
        .navigationBarTitleDisplayMode(.large)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("whosFree.root")
        .onChange(of: mutualFreeSnapshot) { previous, current in
            // A day just became free for both of us while this tab is on screen.
            guard rootViewModel.activeTab == .feed,
                  current.gainedDay(comparedTo: previous) else { return }
            HapticManager.play(.mutualFree)
            AccessibilityNotification.Announcement("A day just became free for both of you.").post()
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NotificationBellButton(isPresented: .constant(false))
            }
        }
        .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            if let error = viewModel.errorMessage {
                Text(error)
            }
        }
        .alert("Success", isPresented: .constant(viewModel.successMessage != nil)) {
            Button("OK") { viewModel.successMessage = nil }
        } message: {
            if let message = viewModel.successMessage {
                Text(message)
            }
        }
        .popoverTip(BothFreeTip())
        .refreshable {
            await viewModel.loadFriendsSchedules()
        }
        .task(id: rootViewModel.activeTab) {
            guard rootViewModel.activeTab == .feed else {
                viewModel.setScheduleObservationActive(false)
                return
            }
            await viewModel.loadFriendsSchedules(
                showLoading: viewModel.friendSchedules.isEmpty
            )
            viewModel.setScheduleObservationActive(true)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            OnboardingBottomCue(
                rootViewModel: rootViewModel,
                onboardingStore: onboardingStore,
                showsPairBanner: true
            )
        }
    }

    // MARK: - Day Filter

    @ViewBuilder
    private var dayFilterSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Who's free on...")
                .font(.headline)
                .padding(.horizontal)

            if usesMatrix {
                HStack(spacing: 12) {
                    ForEach(daysToShow, id: \.self) { date in
                        dayFilterButton(for: date)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(daysToShow, id: \.self) { date in
                            dayFilterButton(for: date)
                        }
                    }
                    .padding(.horizontal)
                    // Room for the selected chip's shadow, which the scroll view would clip.
                    .padding(.vertical, 10)
                }
                .padding(.vertical, -10)
            }
        }
    }

    private func dayFilterButton(for date: Date) -> some View {
        let freeCount = viewModel.freeFriendCount(for: date, friendsSchedules: viewModel.friendSchedules)
        let isMutualFree = freeCount > 0
            && viewModel.isMeFree(on: date, mySchedule: scheduleViewModel.weeklySchedule)
        return DayFilterButtonView(
            date: date,
            isSelected: viewModel.selectedDate.map { Calendar.current.isDate($0, inSameDayAs: date) } ?? false,
            freeCount: freeCount,
            isMutualFree: isMutualFree,
            expandsHorizontally: usesMatrix,
            action: {
                viewModel.toggleDate(date)
            }
        )
    }

    // MARK: - Not-free hint

    @ViewBuilder
    private var notFreeHintSection: some View {
        if let selectedDate = viewModel.selectedDate {
            let freeCount = viewModel.freeFriendCount(
                for: selectedDate,
                friendsSchedules: viewModel.friendSchedules
            )
            let meFree = viewModel.isMeFree(
                on: selectedDate,
                mySchedule: scheduleViewModel.weeklySchedule
            )
            if freeCount > 0 && !meFree {
                Text("You're not free this day — mark Schedule to match.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
            }
        }
    }

    // MARK: - Nudge All

    @ViewBuilder
    private var nudgeAllSection: some View {
        if let selectedDate = viewModel.selectedDate {
            let freeCount = viewModel.freeFriendCount(for: selectedDate, friendsSchedules: viewModel.friendSchedules)

            if freeCount > 0 {
                Button(action: {
                    Task {
                        await viewModel.nudgeAllFree(for: selectedDate)
                    }
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.wave.fill")
                            .font(.ufree(size: 16, weight: .semibold))
                            .ufreeSymbolBounce(value: viewModel.isNudging)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Free \(selectedDate.formatted(.dateTime.weekday(.abbreviated)))?")
                                .fontWeight(.bold)

                            Text(nudgeAllTitle(freeCount))
                                .font(.caption)
                                .opacity(0.8)
                        }

                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        viewModel.isNudging ? Color.gray : Color.accentColor,
                        in: UFreeRadius.shape(UFreeRadius.row)
                    )
                    .foregroundColor(.white)
                    .shadow(
                        color: Color.accentColor.opacity(viewModel.isNudging ? 0 : 0.28),
                        radius: 10,
                        y: 5
                    )
                }
                .ufreePressable(scale: 0.97)
                .disabled(viewModel.isNudging)
                .padding(.horizontal)
                .adaptiveContentWidth()
                .accessibilityIdentifier("whosFree.nudgeAll")
                .popoverTip(BatchNudgeTip())
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - Regular Matrix

    private var friendsMatrixSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Friend")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .frame(width: FriendScheduleMatrixRow.nameColumnWidth, alignment: .leading)

                ForEach(daysToShow, id: \.self) { date in
                    Text(date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(minWidth: AdaptiveLayout.dayCellMinWidth)
                }

                Color.clear
                    .frame(width: FriendScheduleMatrixRow.trailingActionWidth)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            // My own week first, so overlap with each friend reads straight down a column.
            MyAvailabilityMatrixRow(
                days: daysToShow,
                selectedDate: viewModel.selectedDate,
                statusForDate: { date in
                    scheduleViewModel.weeklySchedule.first(where: {
                        Calendar.current.isDate($0.date, inSameDayAs: date)
                    })?.status ?? .unknown
                }
            )

            ForEach(viewModel.friendSchedules) { friendDisplay in
                FriendScheduleMatrixRow(
                    display: friendDisplay,
                    days: daysToShow,
                    selectedDate: viewModel.selectedDate,
                    isNudging: viewModel.isNudging,
                    isBothFree: { date in
                        viewModel.isBothFree(
                            friendDisplay: friendDisplay,
                            on: date,
                            mySchedule: scheduleViewModel.weeklySchedule
                        )
                    },
                    replyForDate: { date in
                        viewModel.nudgeReply(forFriendId: friendDisplay.id, date: date)
                    },
                    onNudge: {
                        HapticManager.medium()
                        Task {
                            await viewModel.sendNudge(
                                to: friendDisplay.id,
                                targetDate: viewModel.selectedDate
                            )
                        }
                    }
                )
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - Compact Friend Schedule Row

private struct FriendScheduleRow: View {
    let display: FriendsScheduleViewModel.FriendScheduleDisplay
    let days: [Date]
    let viewModel: FriendsScheduleViewModel
    let mySchedule: [DayAvailability]
    @State private var waveCount = 0

    private var selectedDayReplyCaption: String? {
        guard let selected = viewModel.selectedDate,
              let reply = viewModel.nudgeReply(forFriendId: display.id, date: selected) else {
            return nil
        }
        let weekday = selected.formatted(.dateTime.weekday(.abbreviated))
        switch reply {
        case .imIn: return "In for \(weekday)"
        case .maybe: return "Maybe for \(weekday)"
        case .busy: return "Busy for \(weekday)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.blue.opacity(0.2))
                    .frame(width: 40, height: 40)
                    .overlay {
                        Text(String(display.displayName.prefix(1)))
                            .font(.headline)
                            .foregroundColor(.blue)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(display.displayName)
                        .font(.headline)
                    if let caption = selectedDayReplyCaption {
                        Text(caption)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(replyCaptionColor)
                    }
                }

                Spacer()

                Button(action: {
                    HapticManager.medium()
                    waveCount += 1
                    Task {
                        await viewModel.sendNudge(
                            to: display.id,
                            targetDate: viewModel.selectedDate
                        )
                    }
                }) {
                    NudgeWaveIcon(font: .body, size: 44, waveCount: waveCount)
                }
                .ufreePressable(scale: 0.88)
                .disabled(viewModel.isNudging)
                .opacity(viewModel.isNudging ? 0.5 : 1.0)
                .accessibilityLabel("Nudge \(display.displayName)")
                .accessibilityIdentifier("whosFree.nudge.\(display.id)")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(days, id: \.self) { date in
                        let status = display.status(for: date)
                        let reply = viewModel.nudgeReply(forFriendId: display.id, date: date)
                        let bothFree = viewModel.isBothFree(
                            friendDisplay: display,
                            on: date,
                            mySchedule: mySchedule
                        )
                        FriendStatusPill(
                            date: date,
                            status: status,
                            reply: reply,
                            isBothFree: bothFree
                        )
                    }
                }
            }
        }
        .padding()
        .ufreeCard()
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("whosFree.friend.\(display.id)")
    }

    private var replyCaptionColor: Color {
        guard let selected = viewModel.selectedDate,
              let reply = viewModel.nudgeReply(forFriendId: display.id, date: selected) else {
            return .secondary
        }
        return reply.tint
    }
}

/// The orange wave on a friend's row. It bounces once each time a nudge is sent.
private struct NudgeWaveIcon: View {
    let font: Font
    let size: CGFloat
    let waveCount: Int

    var body: some View {
        Image(systemName: "hand.wave.fill")
            .font(font)
            .foregroundColor(.orange)
            .ufreeSymbolBounce(value: waveCount)
            .frame(width: size, height: size)
            .background(Color.orange.opacity(0.12), in: UFreeRadius.shape(UFreeRadius.control))
    }
}

// MARK: - Regular Matrix Row

private struct FriendScheduleMatrixRow: View {
    let display: FriendsScheduleViewModel.FriendScheduleDisplay
    let days: [Date]
    let selectedDate: Date?
    let isNudging: Bool
    let isBothFree: (Date) -> Bool
    let replyForDate: (Date) -> AppNotification.NudgeResponse?
    let onNudge: () -> Void
    @State private var waveCount = 0

    /// Width kept for the nudge button, matched by the header and the "You" row.
    static let trailingActionWidth: CGFloat = 44
    static let nameColumnWidth: CGFloat = 140

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.blue.opacity(0.2))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Text(String(display.displayName.prefix(1)))
                            .font(.subheadline.bold())
                            .foregroundColor(.blue)
                    }

                Text(display.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(width: Self.nameColumnWidth, alignment: .leading)

            ForEach(days, id: \.self) { date in
                let status = display.status(for: date)
                let isSelected = selectedDate.map { Calendar.current.isDate($0, inSameDayAs: date) } ?? false
                FriendMatrixStatusCell(
                    status: status,
                    reply: replyForDate(date),
                    isSelected: isSelected,
                    isBothFree: isBothFree(date)
                )
                    .frame(maxWidth: .infinity)
                    .frame(minWidth: AdaptiveLayout.dayCellMinWidth)
            }

            Button(action: {
                waveCount += 1
                onNudge()
            }) {
                NudgeWaveIcon(font: .subheadline, size: Self.trailingActionWidth, waveCount: waveCount)
            }
            .ufreePressable(scale: 0.88)
            .disabled(isNudging)
            .opacity(isNudging ? 0.5 : 1.0)
            .accessibilityLabel("Nudge \(display.displayName)")
            .accessibilityIdentifier("whosFree.nudge.\(display.id)")
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .ufreeCard()
        .padding(.bottom, 8)
        .accessibilityIdentifier("whosFree.friend.\(display.id)")
    }
}

/// Read-only row with my own week, drawn with the same cells as a friend's row.
private struct MyAvailabilityMatrixRow: View {
    let days: [Date]
    let selectedDate: Date?
    let statusForDate: (Date) -> AvailabilityStatus

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.accentColor.opacity(0.2))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.subheadline.bold())
                            .foregroundColor(.accentColor)
                    }

                Text("You")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(width: FriendScheduleMatrixRow.nameColumnWidth, alignment: .leading)

            ForEach(days, id: \.self) { date in
                FriendMatrixStatusCell(
                    status: statusForDate(date),
                    reply: nil,
                    isSelected: selectedDate.map { Calendar.current.isDate($0, inSameDayAs: date) } ?? false,
                    isBothFree: false
                )
                .frame(maxWidth: .infinity)
                .frame(minWidth: AdaptiveLayout.dayCellMinWidth)
            }

            Color.clear
                .frame(width: FriendScheduleMatrixRow.trailingActionWidth, height: 1)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Color.accentColor.opacity(0.08), in: UFreeRadius.shape(UFreeRadius.row))
        .overlay {
            UFreeRadius.shape(UFreeRadius.row)
                .strokeBorder(Color.accentColor.opacity(0.18))
        }
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Your week")
        .accessibilityIdentifier("whosFree.me")
    }
}

private struct FriendMatrixStatusCell: View {
    let status: AvailabilityStatus
    let reply: AppNotification.NudgeResponse?
    let isSelected: Bool
    let isBothFree: Bool

    private static let bothFreeColor = Color(hex: "2fbf71")

    var body: some View {
        VStack(spacing: 4) {
            Circle()
                .fill(circleColor)
                .frame(width: 28, height: 28)
                .bothFreeHalo(isBothFree && reply == nil, color: Self.bothFreeColor)
                .overlay {
                    if let reply {
                        Image(systemName: reply.symbolName)
                            .font(.ufree(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    } else if isBothFree || status == .free {
                        Image(systemName: "checkmark")
                            .font(.ufree(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    } else if status == .busy {
                        Image(systemName: "xmark")
                            .font(.ufree(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

            Text(shortStatusLabel)
                .font(.caption2)
                .foregroundStyle(labelColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.accentColor.opacity(0.12) : Color.clear,
            in: UFreeRadius.shape(UFreeRadius.control)
        )
        .ufreeAnimation(UFreeMotion.bouncy, value: isBothFree)
        .ufreeAnimation(UFreeMotion.snappy, value: status)
        .ufreeAnimation(UFreeMotion.snappy, value: reply)
    }

    private var circleColor: Color {
        if let reply { return reply.tint }
        if isBothFree { return Self.bothFreeColor }
        return status.displayColor
    }

    private var labelColor: Color {
        if reply != nil { return circleColor }
        if isBothFree { return Self.bothFreeColor }
        return .secondary
    }

    private var shortStatusLabel: String {
        if let reply { return reply.shortLabel }
        if isBothFree { return "Both" }
        switch status {
        case .free: return "Free"
        case .busy: return "Busy"
        case .morningOnly: return "AM"
        case .afternoonOnly: return "PM"
        case .eveningOnly: return "Eve"
        case .mixed: return "Mix"
        case .unknown: return "—"
        }
    }
}

// MARK: - Status Pill Component

private struct FriendStatusPill: View {
    let date: Date
    let status: AvailabilityStatus
    let reply: AppNotification.NudgeResponse?
    let isBothFree: Bool
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private static let bothFreeColor = Color(hex: "2fbf71")

    init(
        date: Date,
        status: AvailabilityStatus,
        reply: AppNotification.NudgeResponse? = nil,
        isBothFree: Bool = false
    ) {
        self.date = date
        self.status = status
        self.reply = reply
        self.isBothFree = isBothFree
    }

    private var shortWeekday: String {
        date.formatted(.dateTime.weekday(.abbreviated))
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(shortWeekday)
                .font(.caption2)
                .foregroundStyle(.secondary)

            Circle()
                .fill(circleColor)
                .frame(width: 32, height: 32)
                .bothFreeHalo(isBothFree && reply == nil, color: Self.bothFreeColor)
                .overlay {
                    if let reply {
                        Image(systemName: reply.symbolName)
                            .font(.ufree(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    } else if isBothFree || status == .free {
                        Image(systemName: "checkmark")
                            .font(.ufree(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    } else if status == .busy || differentiateWithoutColor {
                        Image(systemName: status == .busy ? "xmark" : status.statusSymbol)
                            .font(.ufree(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

            Text(statusLabel)
                .font(.caption)
                .foregroundStyle(labelColor)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(shortWeekday), \(status.displayName)")
        .frame(width: 50)
        .ufreeAnimation(UFreeMotion.bouncy, value: isBothFree)
        .ufreeAnimation(UFreeMotion.snappy, value: status)
        .ufreeAnimation(UFreeMotion.snappy, value: reply)
    }

    private var circleColor: Color {
        if let reply { return reply.tint }
        if isBothFree { return Self.bothFreeColor }
        return status.displayColor
    }

    private var labelColor: Color {
        if reply != nil { return circleColor }
        if isBothFree { return Self.bothFreeColor }
        return .secondary
    }

    private var statusLabel: String {
        if let reply { return reply.shortLabel }
        if isBothFree { return "Both" }
        return status.displayName
    }
}

private extension View {
    /// Soft ring around a day we are both free. It springs in when the day turns mutual.
    func bothFreeHalo(_ isShown: Bool, color: Color) -> some View {
        background {
            Circle()
                .stroke(color.opacity(0.3), lineWidth: 3)
                .padding(-4)
                .scaleEffect(isShown ? 1 : 0.6)
                .opacity(isShown ? 1 : 0)
        }
    }
}

#Preview {
    let mockFriendRepo = MockFriendRepository(
        discoveredUsers: [],
        myFriends: [
            UserProfile(id: "friend1", displayName: "Alice", hashedPhoneNumber: "hash1"),
            UserProfile(id: "friend2", displayName: "Bob", hashedPhoneNumber: "hash2")
        ]
    )

    let mockAvailabilityRepo = MockAvailabilityRepository()
    let mockNotificationRepo = MockNotificationRepository()
    let viewModel = FriendsScheduleViewModel(
        friendRepository: mockFriendRepo,
        availabilityRepository: mockAvailabilityRepo,
        notificationRepository: mockNotificationRepo
    )
    let scheduleViewModel = MyScheduleViewModel(
        updateUseCase: UpdateMyStatusUseCase(repository: mockAvailabilityRepo),
        repository: mockAvailabilityRepo
    )

    return FriendsScheduleView(
        viewModel: viewModel,
        scheduleViewModel: scheduleViewModel,
        rootViewModel: RootViewModel(authRepository: MockAuthRepository())
    )
}
