//
//  FriendsScheduleViewModel.swift
//  UFree
//
//  Created by Khang Vu on 07/01/26.
//

import Foundation
import Combine
#if canImport(UIKit)
import UIKit
#endif

@MainActor
public final class FriendsScheduleViewModel: ObservableObject {
    @Published public var friendSchedules: [FriendScheduleDisplay] = []
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String?
    @Published public var successMessage: String?
    @Published public var isNudging: Bool = false
    @Published public var selectedDate: Date?
    /// Local-only sample row so an App Review account can see the loop without a second person.
    @Published public var isShowingSamplePreview = false
    /// Latest nudge replies keyed by `friendId|yyyy-MM-dd`.
    @Published public private(set) var nudgeRepliesByFriendDay: [String: AppNotification.NudgeResponse] = [:]

    private let friendRepository: FriendRepositoryProtocol
    private let availabilityRepository: AvailabilityRepository
    private let notificationRepository: NotificationRepository

    /// Coalesce snapshot bursts before rewriting the grid.
    var scheduleObservationDebounceNanoseconds: UInt64 = 300_000_000
    private var wantsScheduleObservation = false
    private var observedFriendIds: [String] = []
    nonisolated(unsafe) private var scheduleListenTask: Task<Void, Never>?
    nonisolated(unsafe) private var scheduleDebounceTask: Task<Void, Never>?
    nonisolated(unsafe) private var lifecycleCancellables = Set<AnyCancellable>()

    /// Display model combining friend info with their schedule
    public struct FriendScheduleDisplay: Identifiable {
        public let id: String
        public let displayName: String
        public var userSchedule: UserSchedule

        public init(id: String, displayName: String, userSchedule: UserSchedule) {
            self.id = id
            self.displayName = displayName
            self.userSchedule = userSchedule
        }

        /// Get availability status for a specific date
        public func status(for date: Date) -> AvailabilityStatus {
            return userSchedule.status(for: date)?.status ?? .unknown
        }
    }

    /// The days both of us are free, as last drawn on Who's Free.
    public struct MutualFreeSnapshot: Equatable {
        public var hasFriendSchedules: Bool
        /// Local start-of-day for each mutual day.
        public var days: Set<Date>

        public init(hasFriendSchedules: Bool, days: Set<Date>) {
            self.hasFriendSchedules = hasFriendSchedules
            self.days = days
        }

        /// True when a day turned mutual that was not mutual in `previous`.
        ///
        /// The first load of the friend list never counts: those days were already
        /// mutual, the screen just had not drawn them yet.
        public func gainedDay(comparedTo previous: MutualFreeSnapshot) -> Bool {
            previous.hasFriendSchedules && !days.isSubset(of: previous.days)
        }
    }

    public init(
        friendRepository: FriendRepositoryProtocol,
        availabilityRepository: AvailabilityRepository,
        notificationRepository: NotificationRepository,
        /// Off under XCTest. A second window becoming key would restart the listener mid-teardown.
        observesSceneLifecycle: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    ) {
        self.friendRepository = friendRepository
        self.availabilityRepository = availabilityRepository
        self.notificationRepository = notificationRepository
        
        // Default selectedDate to today
        self.selectedDate = Calendar.current.startOfDay(for: Date())
        hydratePersistedReplies()
        if observesSceneLifecycle {
            setupScheduleLifecycleObservers()
        }
    }

    /// Empty `nonisolated` deinit works around a Swift 6.2 / iOS 26.2 XCTest bug where
    /// MainActor-isolated class teardown aborts with "pointer being freed was not allocated".
    nonisolated deinit {}

    // MARK: - Date Selection
    
    public func toggleDate(_ date: Date) {
        let normalizedDate = Calendar.current.startOfDay(for: date)
        if let current = selectedDate, Calendar.current.isDate(current, inSameDayAs: normalizedDate) {
            selectedDate = nil
        } else {
            selectedDate = normalizedDate
        }
    }

    /// Focus a day chip without toggling off when already selected.
    public func focusDate(_ date: Date) {
        selectedDate = Calendar.current.startOfDay(for: date)
    }

    /// Next free day for a friend (today or later), if any.
    public func nextFreeDate(forFriendId friendId: String, from reference: Date = Date()) -> Date? {
        let start = Calendar.current.startOfDay(for: reference)
        guard let display = friendSchedules.first(where: { $0.id == friendId }) else { return nil }
        return display.userSchedule.weeklyStatus
            .filter { $0.isAvailable && Calendar.current.startOfDay(for: $0.date) >= start }
            .sorted { $0.date < $1.date }
            .first
            .map { Calendar.current.startOfDay(for: $0.date) }
    }

    /// Resolve friend id by display name for mission-chip targeting.
    /// Returns nil when the name does not match — never falls back to another friend.
    public func friendId(named displayName: String) -> String? {
        friendSchedules.first(where: { $0.displayName == displayName })?.id
    }

    // MARK: - Nudge replies (inviter Who's Free)

    public func nudgeReplyKey(friendId: String, date: Date) -> String {
        nudgeReplyKey(friendId: friendId, dayKey: AppNotification.dateString(from: date))
    }

    public func nudgeReplyKey(friendId: String, dayKey: String) -> String {
        "\(friendId)|\(dayKey)"
    }

    public func nudgeReply(forFriendId friendId: String, date: Date) -> AppNotification.NudgeResponse? {
        nudgeRepliesByFriendDay[nudgeReplyKey(friendId: friendId, date: date)]
    }

    /// Apply an incoming `.nudgeReply` so Who's Free shows In/Maybe/Busy immediately.
    public func applyNudgeReply(from note: AppNotification) {
        guard note.type == .nudgeReply,
              let response = note.nudgeResponse.flatMap(AppNotification.NudgeResponse.init(rawValue:)) else {
            return
        }
        // Keep the UTC day key from the payload — do not parse→local-startOfDay→reformat
        // (that shifts the calendar day in UTC+ timezones).
        applyNudgeReply(
            from: note.senderId,
            response: response,
            targetDayKey: note.targetDateString,
            friendName: note.senderName
        )
    }

    public func applyNudgeReply(
        from senderId: String,
        response: AppNotification.NudgeResponse,
        targetDate: Date?
    ) {
        let dayKey = targetDate.map { AppNotification.dateString(from: $0) }
        applyNudgeReply(from: senderId, response: response, targetDayKey: dayKey)
    }

    public func applyNudgeReply(
        from senderId: String,
        response: AppNotification.NudgeResponse,
        targetDayKey: String?,
        friendName: String? = nil
    ) {
        let dayKey = targetDayKey
            ?? selectedDate.map { AppNotification.dateString(from: $0) }
            ?? AppNotification.dateString(from: Date())

        nudgeRepliesByFriendDay[nudgeReplyKey(friendId: senderId, dayKey: dayKey)] = response
        let name = friendName
            ?? friendSchedules.first(where: { $0.id == senderId })?.displayName
            ?? ""
        NudgeReplyStore.shared.record(
            friendId: senderId,
            friendName: name,
            dayKey: dayKey,
            response: response
        )

        let day = resolveScheduleDate(forDayKey: dayKey)
        focusDate(day)

        if response == .imIn || response == .busy {
            patchFriendAvailability(
                friendId: senderId,
                dayKey: dayKey,
                fallbackDate: day,
                status: response == .imIn ? .free : .busy
            )
        }
    }

    /// Prefer an existing schedule `Date` that already maps to this UTC day key so UI
    /// selection stays on the same local calendar day the user sees.
    private func resolveScheduleDate(forDayKey dayKey: String) -> Date {
        for display in friendSchedules {
            if let match = display.userSchedule.weeklyStatus.first(where: {
                AppNotification.dateString(from: $0.date) == dayKey
            }) {
                return Calendar.current.startOfDay(for: match.date)
            }
        }
        return AppNotification.date(from: dayKey) ?? Date()
    }

    private func patchFriendAvailability(
        friendId: String,
        date: Date,
        status: AvailabilityStatus
    ) {
        patchFriendAvailability(
            friendId: friendId,
            dayKey: AppNotification.dateString(from: date),
            fallbackDate: date,
            status: status
        )
    }

    private func patchFriendAvailability(
        friendId: String,
        dayKey: String,
        fallbackDate: Date,
        status: AvailabilityStatus
    ) {
        guard let index = friendSchedules.firstIndex(where: { $0.id == friendId }) else { return }
        var display = friendSchedules[index]
        var schedule = display.userSchedule
        if let dayIndex = schedule.weeklyStatus.firstIndex(where: {
            AppNotification.dateString(from: $0.date) == dayKey
        }) {
            // Optimistic Who's Free overlay from their reply — replace displayed status.
            // (Own-schedule nudge side effects use applyStatusPreservingTimeBlocks separately.)
            schedule.weeklyStatus[dayIndex].status = status
        } else {
            schedule.weeklyStatus.append(DayAvailability(date: fallbackDate, status: status))
        }
        display.userSchedule = schedule
        friendSchedules[index] = display
    }

    public func hydratePersistedReplies() {
        for record in NudgeReplyStore.shared.records {
            guard let response = AppNotification.NudgeResponse(rawValue: record.response) else { continue }
            nudgeRepliesByFriendDay[nudgeReplyKey(friendId: record.friendId, dayKey: record.dayKey)] = response
        }
    }

    private func reapplyNudgeReplyPatches() {
        for (key, response) in nudgeRepliesByFriendDay {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2,
                  response == .imIn || response == .busy else { continue }
            let dayKey = parts[1]
            patchFriendAvailability(
                friendId: parts[0],
                dayKey: dayKey,
                fallbackDate: resolveScheduleDate(forDayKey: dayKey),
                status: response == .imIn ? .free : .busy
            )
        }
    }

    // MARK: - Live schedules

    /// Start while Who's Free is on screen. No-op during integration tests so the
    /// host app does not hold Firestore watches that stall the emulator clear.
    public func setScheduleObservationActive(_ active: Bool) {
        // The integration test host must not keep watches open (they stall the
        // emulator clear). Layer B/C sets the same flag and still needs this listen.
        guard !TestConfiguration.isRunningIntegrationTests || TestConfiguration.isLiveUIAutomation else {
            return
        }
        wantsScheduleObservation = active
        if !active {
            stopScheduleObservation()
            return
        }
        scheduleListenTask?.cancel()
        scheduleListenTask = Task { [weak self] in
            guard let self else { return }
            if self.observedFriendIds.isEmpty {
                let friends = (try? await self.friendRepository.getMyFriends()) ?? []
                self.observedFriendIds = friends.compactMap(\.id).sorted()
            }
            guard self.wantsScheduleObservation, !Task.isCancelled else { return }
            self.attachScheduleObservation(self.observedFriendIds)
        }
    }

    /// Restart the listen when the friend set changes. Ignored until observation is active.
    public func observeFriendSet(_ ids: [String]) {
        let sorted = ids.sorted()
        guard sorted != observedFriendIds else { return }
        observedFriendIds = sorted
        guard wantsScheduleObservation else { return }
        attachScheduleObservation(sorted)
    }

    private func setupScheduleLifecycleObservers() {
        #if canImport(UIKit)
        NotificationCenter.default.publisher(for: UIScene.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                self?.stopScheduleObservation()
            }
            .store(in: &lifecycleCancellables)

        NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
            .sink { [weak self] _ in
                guard let self, self.wantsScheduleObservation else { return }
                self.attachScheduleObservation(self.observedFriendIds)
            }
            .store(in: &lifecycleCancellables)
        #endif
    }

    private func stopScheduleObservation() {
        scheduleListenTask?.cancel()
        scheduleListenTask = nil
        scheduleDebounceTask?.cancel()
        scheduleDebounceTask = nil
    }

    private func attachScheduleObservation(_ ids: [String]) {
        stopScheduleObservation()
        guard wantsScheduleObservation else { return }
        let ids = ids
        scheduleListenTask = Task { [weak self] in
            guard let self else { return }
            let friends = (try? await self.friendRepository.getMyFriends()) ?? []
            var names: [String: String] = [:]
            for friend in friends {
                if let id = friend.id {
                    names[id] = friend.displayName
                }
            }
            guard !Task.isCancelled else { return }
            for await schedules in self.availabilityRepository.observeSchedules(for: ids) {
                guard !Task.isCancelled else { return }
                self.enqueueScheduleApply(schedules, names: names)
            }
        }
    }

    private func enqueueScheduleApply(_ schedules: [UserSchedule], names: [String: String]) {
        scheduleDebounceTask?.cancel()
        let delay = scheduleObservationDebounceNanoseconds
        scheduleDebounceTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled else { return }
            self?.applyObservedSchedules(schedules, names: names)
        }
    }

    private func applyObservedSchedules(_ schedules: [UserSchedule], names: [String: String]) {
        if schedules.isEmpty, isShowingSamplePreview { return }
        if !schedules.isEmpty { isShowingSamplePreview = false }
        let existingNames = Dictionary(uniqueKeysWithValues: friendSchedules.map { ($0.id, $0.displayName) })
        friendSchedules = schedules.map { schedule in
            FriendScheduleDisplay(
                id: schedule.id,
                displayName: existingNames[schedule.id] ?? names[schedule.id] ?? schedule.name,
                userSchedule: schedule
            )
        }
        reapplyNudgeReplyPatches()
    }

    // MARK: - Data Loading

    /// Counts friends with any free window on a specific date (full-day or partial).
    public func freeFriendCount(for date: Date, friendsSchedules: [FriendScheduleDisplay]) -> Int {
        let normalizedDate = Calendar.current.startOfDay(for: date)
        
        return friendsSchedules.filter { display in
            guard let day = display.userSchedule.weeklyStatus.first(where: {
                Calendar.current.isDate($0.date, inSameDayAs: normalizedDate)
            }) else {
                return false
            }
            return day.isAvailable
        }.count
    }

    /// True when my schedule has any free window on `date`.
    public func isMeFree(on date: Date, mySchedule: [DayAvailability]) -> Bool {
        guard let day = mySchedule.first(where: {
            Calendar.current.isDate($0.date, inSameDayAs: date)
        }) else {
            return false
        }
        return day.isAvailable
    }

    /// True when the friend is available on `date` and I am also free that day.
    public func isBothFree(
        friendDisplay: FriendScheduleDisplay,
        on date: Date,
        mySchedule: [DayAvailability]
    ) -> Bool {
        guard isMeFree(on: date, mySchedule: mySchedule) else { return false }
        guard let day = friendDisplay.userSchedule.weeklyStatus.first(where: {
            Calendar.current.isDate($0.date, inSameDayAs: date)
        }) else {
            return false
        }
        return day.isAvailable
    }

    /// Shows one labelled sample friend. Nothing is written to Firestore.
    public func showSamplePreview() {
        let today = Calendar.current.startOfDay(for: Date())
        let day = DayAvailability(date: today, status: .free)
        let schedule = UserSchedule(
            id: "sample-alex",
            name: "Alex (sample)",
            weeklyStatus: [day]
        )
        friendSchedules = [
            FriendScheduleDisplay(id: "sample-alex", displayName: "Alex (sample)", userSchedule: schedule)
        ]
        isShowingSamplePreview = true
    }

    public func dismissSamplePreview() {
        guard isShowingSamplePreview else { return }
        isShowingSamplePreview = false
        friendSchedules = []
    }

    /// Which of `days` are free for me and for at least one friend.
    public func mutualFreeSnapshot(
        days: [Date],
        mySchedule: [DayAvailability]
    ) -> MutualFreeSnapshot {
        let mutualDays = days.filter { date in
            isMeFree(on: date, mySchedule: mySchedule)
                && freeFriendCount(for: date, friendsSchedules: friendSchedules) > 0
        }
        .map { Calendar.current.startOfDay(for: $0) }

        return MutualFreeSnapshot(
            hasFriendSchedules: !friendSchedules.isEmpty,
            days: Set(mutualDays)
        )
    }

    /// True when friends exist but every day in `days` is still unset (unknown).
    public func hasUnknownOnlyFriends(
        in friendsSchedules: [FriendScheduleDisplay],
        days: [Date]
    ) -> Bool {
        guard !friendsSchedules.isEmpty, !days.isEmpty else { return false }
        return friendsSchedules.allSatisfy { display in
            days.allSatisfy { date in
                let day = display.userSchedule.weeklyStatus.first(where: {
                    Calendar.current.isDate($0.date, inSameDayAs: date)
                })
                let status = day?.status ?? .unknown
                let blocks = day?.timeBlocks ?? []
                return status == .unknown
                    && !AvailabilityTruth.isAvailable(status: status, timeBlocks: blocks)
            }
        }
    }
    
    public func loadFriendsSchedules(showLoading: Bool = true) async {
        hydratePersistedReplies()
        if showLoading {
            isLoading = true
        }
        errorMessage = nil
        defer {
            if showLoading {
                isLoading = false
            }
        }

        do {
            // 1. Get my friends list
            let friends = try await friendRepository.getMyFriends()
            let friendIds = friends.compactMap { $0.id }

            if friendIds.isEmpty {
                if !isShowingSamplePreview {
                    self.friendSchedules = []
                }
                return
            }
            isShowingSamplePreview = false

            // 2. Fetch their schedules in parallel
            let schedules = try await availabilityRepository.getSchedules(for: friendIds)

            // 3. Merge friend profiles with their schedules
            self.friendSchedules = friends.compactMap { friend in
                guard let friendId = friend.id,
                      let userSchedule = schedules.first(where: { $0.id == friendId }) else {
                    return nil
                }
                return FriendScheduleDisplay(
                    id: friendId,
                    displayName: friend.displayName,
                    userSchedule: userSchedule
                )
            }

            // Keep optimistic In/Busy patches if the remote schedule is still catching up.
            reapplyNudgeReplyPatches()

            // If no schedules found for any friends, log it but don't error
            if friendSchedules.isEmpty && !friends.isEmpty {
                #if DEBUG
                UFreeLog.debug("⚠️ No schedules found for \(friends.count) friends")
                #endif
            }

        } catch {
            // Quota Resilience: Handle Firestore Quota Exhaustion (code 8)
            let nsError = error as NSError
            if nsError.domain == "FirestoreErrorDomain" && nsError.code == 8 {
                errorMessage = "Quota exhausted. Discovery functions are currently limited."
            } else {
                self.errorMessage = "Failed to load friends' schedules: \(error.localizedDescription)"
            }
            #if DEBUG
            UFreeLog.debug("❌ Error loading friends schedules: \(error)")
            #endif
        }
    }

    public func sendNudge(to userId: String, targetDate: Date? = nil) async {
        // Rapid-tap protection: guard against concurrent nudges
        guard !isNudging else { return }

        isNudging = true
        errorMessage = nil
        defer { isNudging = false }

        do {
            let day = targetDate ?? selectedDate
            try await notificationRepository.sendNudge(to: userId, targetDate: day)
            AnalyticsManager.logNudgeSent(isBatch: false)
            BondProgressStore.shared.incrementNudge(friendId: userId)
            OnboardingProgressStore.shared.recordWeekendActivity()
            OnboardingProgressStore.shared.dismissPostConnectCoach()
            HapticManager.success()
        } catch {
            self.errorMessage = "Failed to send nudge: \(error.localizedDescription)"
            HapticManager.warning()
            #if DEBUG
            UFreeLog.debug("❌ Error sending nudge to \(userId): \(error)")
            #endif
        }
    }

    /// Sends nudge notifications to all friends who are free on a specific day (Phase 3 - Sprint 6)
    /// Uses parallel processing with TaskGroup for performance
    public func nudgeAllFree(for date: Date) async {
        // Rapid-tap protection: guard against concurrent group nudges
        guard !isNudging else { return }

        isNudging = true
        errorMessage = nil
        successMessage = nil
        defer { isNudging = false }

        // Normalize date
        let normalizedDate = Calendar.current.startOfDay(for: date)

        // Filter friends who have any free window on this date
        let freeFriendIds = friendSchedules
            .filter { display in
                guard let day = display.userSchedule.weeklyStatus.first(where: {
                    Calendar.current.isDate($0.date, inSameDayAs: normalizedDate)
                }) else {
                    return false
                }
                return day.isAvailable
            }
            .map { $0.id }

        // Early exit if no friends are free
        guard !freeFriendIds.isEmpty else {
            self.errorMessage = "No friends available to nudge on this day"
            HapticManager.warning()
            return
        }

        // Haptic feedback: immediate medium feedback on tap
        HapticManager.medium()

        // Parallel processing: use TaskGroup to send nudges concurrently
        do {
            var successCount = 0

            try await withThrowingTaskGroup(of: Bool.self) { group in
                for friendId in freeFriendIds {
                    group.addTask {
                        do {
                            try await self.notificationRepository.sendNudge(
                                to: friendId,
                                targetDate: normalizedDate
                            )
                            await MainActor.run {
                                BondProgressStore.shared.incrementNudge(friendId: friendId)
                            }
                            return true  // Success
                        } catch {
                            #if DEBUG
                            UFreeLog.debug("⚠️ Failed to nudge \(friendId): \(error)")
                            #endif
                            return false  // Failure
                        }
                    }
                }

                // Wait for all tasks to complete and count successes
                for try await success in group {
                    if success {
                        successCount += 1
                    }
                }
            }

            // Set success message with count
            let totalCount = freeFriendIds.count
            
            // Log analytics if any nudges succeeded
            if successCount > 0 {
                AnalyticsManager.logNudgeSent(isBatch: true)
                AnalyticsManager.logBatchNudge(recipientCount: successCount)
                OnboardingProgressStore.shared.dismissPostConnectCoach()
            }
            
            let dayLabel = normalizedDate.formatted(.dateTime.weekday(.abbreviated))
            if successCount == totalCount {
                // All succeeded
                let friendWord = totalCount == 1 ? "friend" : "friends"
                self.successMessage = "Asked all \(totalCount) \(friendWord) about \(dayLabel)"
                OnboardingProgressStore.shared.recordWeekendActivity()
                HapticManager.success()
            } else if successCount > 0 {
                // Partial success
                self.successMessage = "Nudged \(successCount) of \(totalCount) friends for \(dayLabel)"
                OnboardingProgressStore.shared.recordWeekendActivity()
                HapticManager.warning()
            } else {
                // All failed
                self.errorMessage = "Failed to nudge friends. Please try again."
                HapticManager.warning()
            }

            #if DEBUG
            UFreeLog.debug("✅ Group nudge complete: \(successCount) of \(freeFriendIds.count) succeeded")
            #endif

        } catch {
            self.errorMessage = "Failed to send group nudges: \(error.localizedDescription)"
            HapticManager.warning()
            #if DEBUG
            UFreeLog.debug("❌ Error in group nudge: \(error)")
            #endif
        }
    }
}
