//
//  NudgeReplyTests.swift
//  UFreeTests
//

import XCTest
@testable import UFree

@MainActor
final class NudgeReplyTests: XCTestCase {
    private var mockRepo: GatedNotificationRepository!
    private var sut: NotificationViewModel!
    private var scheduleVM: MyScheduleViewModel!
    private var friendsVM: FriendsViewModel!
    private var rootVM: RootViewModel!
    private var updateSpy: UpdateSpy!
    private var playedHaptics: [HapticManager.Signature] = []

    override func setUp() {
        super.setUp()
        playedHaptics = []
        HapticManager.observer = { [weak self] signature in
            self?.playedHaptics.append(signature)
        }
        mockRepo = GatedNotificationRepository()
        sut = NotificationViewModel(repository: mockRepo, observesSceneLifecycle: false)
        trackForMemoryLeaks(sut)

        updateSpy = UpdateSpy()
        let availabilityRepo = MockAvailabilityRepository()
        scheduleVM = MyScheduleViewModel(updateUseCase: updateSpy, repository: availabilityRepo)
        friendsVM = FriendsViewModel(friendRepository: MockFriendRepository())
        rootVM = RootViewModel(authRepository: MockAuthRepository())
        sut.bind(friendsViewModel: friendsVM, scheduleViewModel: scheduleVM, rootViewModel: rootVM)
    }

    override func tearDown() {
        HapticManager.observer = nil
        sut.stopListening()
        sut = nil
        mockRepo = nil
        scheduleVM = nil
        friendsVM = nil
        rootVM = nil
        updateSpy = nil
        super.tearDown()
    }

    func test_replyToNudge_sendsReply() async {
        let today = scheduleVM.weeklySchedule[0].date
        let note = AppNotification(
            recipientId: "me",
            senderId: "friend1",
            senderName: "Alex",
            type: .nudge,
            date: Date(),
            targetDateString: AppNotification.dateString(from: today)
        )
        mockRepo.mockNotifications = [note]
        sut.notifications = [note]

        await sut.replyToNudge(note, response: .imIn)

        XCTAssertEqual(mockRepo.sentReplies.count, 1)
        XCTAssertEqual(mockRepo.sentReplies.first?.response, .imIn)
        XCTAssertEqual(mockRepo.sentReplies.first?.userId, "friend1")
        XCTAssertEqual(updateSpy.executeCallCount, 1)
        XCTAssertEqual(updateSpy.executedDay?.status, .free)
    }

    func test_replyToNudge_preservesExistingTimeBlocks() async {
        let today = scheduleVM.weeklySchedule[0].date
        let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: today)!
        let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: today)!
        let detailed = DayAvailability(
            id: scheduleVM.weeklySchedule[0].id,
            date: today,
            timeBlocks: [TimeBlock(startTime: morning, endTime: noon, status: .free)]
        )
        scheduleVM.weeklySchedule[0] = detailed

        let note = AppNotification(
            recipientId: "me",
            senderId: "friend1",
            senderName: "Alex",
            type: .nudge,
            date: Date(),
            targetDateString: AppNotification.dateString(from: today)
        )
        sut.notifications = [note]

        await sut.replyToNudge(note, response: .busy)

        XCTAssertEqual(mockRepo.sentReplies.count, 1)
        XCTAssertEqual(updateSpy.executeCallCount, 0, "Must not wipe detailed blocks via status setter")
        XCTAssertEqual(scheduleVM.weeklySchedule.first?.timeBlocks.count, 1)
        XCTAssertEqual(scheduleVM.weeklySchedule.first?.timeBlocks.first?.status, .free)
    }

    func test_sendNudge_includesTargetDate() async throws {
        let day = Calendar.current.startOfDay(for: Date())
        try await mockRepo.sendNudge(to: "friend2", targetDate: day)
        XCTAssertEqual(mockRepo.sentNudges.count, 1)
        XCTAssertEqual(
            mockRepo.sentNudges.first?.targetDate.map { Calendar.current.startOfDay(for: $0) },
            day
        )
    }

    func test_replyToNudge_emptyDisplayName_surfacesError() async {
        mockRepo.senderDisplayName = ""
        let today = scheduleVM.weeklySchedule[0].date
        let note = AppNotification(
            recipientId: "me",
            senderId: "friend1",
            senderName: "Alex",
            type: .nudge,
            date: Date(),
            targetDateString: AppNotification.dateString(from: today)
        )
        sut.notifications = [note]

        await sut.replyToNudge(note, response: .imIn)

        XCTAssertEqual(sut.errorMessage, "Couldn't send reply. Try again.")
        XCTAssertTrue(mockRepo.sentReplies.isEmpty)
        XCTAssertEqual(updateSpy.executeCallCount, 0)
    }

    func test_replyToNudge_matchesUTCDayKey_whenLocalCalendarDayDiffers() async {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let lateUTC = utcCalendar.date(
            from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 30)
        )!
        let utcKey = DateFormatter.yyyyMMdd.string(from: lateUTC)
        XCTAssertEqual(utcKey, "2026-06-15")

        scheduleVM.weeklySchedule = [
            DayAvailability(date: lateUTC, status: .unknown)
        ]

        let note = AppNotification(
            recipientId: "me",
            senderId: "friend1",
            senderName: "Alex",
            type: .nudge,
            date: Date(),
            targetDateString: utcKey
        )
        sut.notifications = [note]

        await sut.replyToNudge(note, response: .imIn)

        XCTAssertEqual(mockRepo.sentReplies.count, 1)
        XCTAssertEqual(updateSpy.executeCallCount, 1)
        XCTAssertEqual(updateSpy.executedDay?.status, .free)
        XCTAssertEqual(
            DateFormatter.yyyyMMdd.string(from: updateSpy.executedDay?.date ?? Date.distantPast),
            utcKey
        )
    }

    // MARK: - Optimistic reply

    func test_replyToNudge_showsChoiceWhileDeliveryIsInFlight() async {
        let note = await seedNudge()
        mockRepo.holdsReplies = true

        let reply = Task { await sut.replyToNudge(note, response: .maybe) }
        await waitUntil("the reply reaches the repository") { self.mockRepo.isHoldingReply }

        XCTAssertEqual(sut.displayedNudgeResponse(for: note), .maybe)
        XCTAssertTrue(sut.isNudgeReplyPending(note))
        XCTAssertNil(sut.notifications.first?.nudgeResponse, "Stored reply waits for the write")
        XCTAssertTrue(mockRepo.sentReplies.isEmpty)

        mockRepo.releaseReply()
        await reply.value

        XCTAssertEqual(sut.notifications.first?.nudgeResponse, AppNotification.NudgeResponse.maybe.rawValue)
        XCTAssertEqual(sut.displayedNudgeResponse(for: sut.notifications[0]), .maybe)
        XCTAssertFalse(sut.isNudgeReplyPending(note))
    }

    func test_replyToNudge_ignoresSecondTapWhileDeliveryIsInFlight() async {
        let note = await seedNudge()
        mockRepo.holdsReplies = true

        let reply = Task { await sut.replyToNudge(note, response: .imIn) }
        await waitUntil("the reply reaches the repository") { self.mockRepo.isHoldingReply }

        await sut.replyToNudge(note, response: .busy)
        XCTAssertEqual(sut.displayedNudgeResponse(for: note), .imIn, "First choice stays on the row")

        mockRepo.releaseReply()
        await reply.value

        XCTAssertEqual(mockRepo.sentReplies.map(\.response), [.imIn])
    }

    func test_replyToNudge_failure_rollsBackChoice() async {
        mockRepo.senderDisplayName = ""
        let note = await seedNudge()

        await sut.replyToNudge(note, response: .imIn)

        XCTAssertNil(sut.displayedNudgeResponse(for: note), "Row offers the reply buttons again")
        XCTAssertFalse(sut.isNudgeReplyPending(note))
        XCTAssertNil(sut.notifications.first?.nudgeResponse)
        XCTAssertEqual(sut.errorMessage, "Couldn't send reply. Try again.")
    }

    func test_replyToNudge_playsChosenThenConfirmedHaptics() async {
        let note = await seedNudge()

        await sut.replyToNudge(note, response: .imIn)

        XCTAssertEqual(playedHaptics, [.replyChosen(.imIn), .replyConfirmed(.imIn)])
    }

    func test_replyToNudge_failure_playsChosenThenFailedHaptics() async {
        mockRepo.senderDisplayName = ""
        let note = await seedNudge()

        await sut.replyToNudge(note, response: .busy)

        XCTAssertEqual(playedHaptics, [.replyChosen(.busy), .replyFailed])
    }

    func test_displayedNudgeResponse_readsStoredReply() {
        var note = makeNudge()
        note.nudgeResponse = AppNotification.NudgeResponse.busy.rawValue

        XCTAssertEqual(sut.displayedNudgeResponse(for: note), .busy)
        XCTAssertFalse(sut.isNudgeReplyPending(note))
    }

    // MARK: - Helpers

    /// Lets the listener started in `init` deliver its (empty) first snapshot before seeding.
    /// Otherwise that snapshot lands on the first suspension inside the test and replaces
    /// `notifications` while the reply is in flight.
    private func seedNudge() async -> AppNotification {
        await drainPendingTasks()
        let note = makeNudge()
        mockRepo.mockNotifications = [note]
        sut.notifications = [note]
        return note
    }

    private func makeNudge() -> AppNotification {
        var note = AppNotification(
            recipientId: "me",
            senderId: "friend1",
            senderName: "Alex",
            type: .nudge,
            date: Date(),
            targetDateString: AppNotification.dateString(from: scheduleVM.weeklySchedule[0].date)
        )
        note.id = "nudge-1"
        return note
    }

    private final class UpdateSpy: UpdateMyStatusUseCaseProtocol {
        var executeCallCount = 0
        var executedDay: DayAvailability?

        func execute(day: DayAvailability) async throws {
            executeCallCount += 1
            executedDay = day
        }
    }
}

/// Holds `sendNudgeReply` open on demand so a test can look at the view model mid-flight.
@MainActor
private final class GatedNotificationRepository: MockNotificationRepository {
    var holdsReplies = false
    private(set) var isHoldingReply = false
    private var release: CheckedContinuation<Void, Never>?

    nonisolated deinit {}

    override func sendNudgeReply(
        to userId: String,
        targetDateString: String?,
        response: AppNotification.NudgeResponse
    ) async throws {
        if holdsReplies {
            isHoldingReply = true
            await withCheckedContinuation { release = $0 }
            isHoldingReply = false
        }
        try await super.sendNudgeReply(to: userId, targetDateString: targetDateString, response: response)
    }

    func releaseReply() {
        release?.resume()
        release = nil
    }
}
