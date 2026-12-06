//
//  MockFriendRepository.swift
//  UFree
//
//  Created by Khang Vu on 05/01/26.
//

import Foundation

public final class MockFriendRepository: FriendRepositoryProtocol {
     
    private var discoveredUsers: [UserProfile]
    private var myFriends: [UserProfile]
    private var incomingRequests: [FriendRequest]
    public private(set) var sentRequests: [FriendRequest]
    private var allUsers: [UserProfile]

    /// Number of `sendFriendRequest` calls recorded by this mock.
    public var sendFriendRequestCallCount: Int { sentRequests.count }
    /// Test hook: delay inside `sendFriendRequest` so concurrent taps can race the guard.
    public var simulatedSendDelayNanoseconds: UInt64 = 0
    
    public init(discoveredUsers: [UserProfile] = [], myFriends: [UserProfile] = [], incomingRequests: [FriendRequest] = [], allUsers: [UserProfile] = []) {
        self.discoveredUsers = discoveredUsers
        self.myFriends = myFriends
        self.incomingRequests = incomingRequests
        self.sentRequests = []
        self.allUsers = allUsers
    }

    /// Empty `nonisolated` deinit works around a Swift 6.2 / iOS 26.2 XCTest bug where
    /// MainActor-isolated class teardown aborts with "pointer being freed was not allocated".
    nonisolated deinit {}
    
    public func getMyFriends() async throws -> [UserProfile] {
        return myFriends
    }

    public func observeFriends() -> AsyncStream<[UserProfile]> {
        let friends = myFriends
        return AsyncStream { continuation in
            continuation.yield(friends)
            continuation.finish()
        }
    }
    
    public func findUserByPhoneNumber(_ phoneNumber: String) async throws -> UserProfile? {
        // Generate candidate hashes the same way as the real implementation
        let candidateHashes = CryptoUtils.phoneNumberHashes(for: phoneNumber)
        guard !candidateHashes.isEmpty else { return nil }

        // Search against the new array field first, then the legacy single-hash field
        return allUsers.first { user in
            let matchesArray = user.hashedPhoneNumbers.contains { candidateHashes.contains($0) }
            let matchesLegacy = user.hashedPhoneNumber.map { candidateHashes.contains($0) } ?? false
            return matchesArray || matchesLegacy
        }
    }

    public func findUserById(_ userId: String) async throws -> UserProfile? {
        return allUsers.first { $0.id == userId }
    }

    public func findFriendsFromContactHashes(_ hashes: [String]) async throws -> [UserProfile] {
        guard !hashes.isEmpty else { return [] }
        // Return any mock discovered user whose hashes overlap with the input
        // (falls back to returning all discoveredUsers if none have hashes set,
        //  preserving pre-existing mock behaviour for tests that don't care about hashes)
        let matched = discoveredUsers.filter { user in
            user.hashedPhoneNumbers.contains { hashes.contains($0) }
        }
        return matched.isEmpty ? discoveredUsers : matched
    }
    
    public func addFriend(userId: String) async throws {
        throw NSError(
            domain: "MockFriendRepository",
            code: 403,
            userInfo: [NSLocalizedDescriptionKey: "Direct add is disabled. Send a friend request instead."]
        )
    }
    
    public private(set) var blockedUserIds: [String] = []
    public private(set) var reports: [(userId: String, reason: String)] = []

    public func removeFriend(userId: String) async throws {
        myFriends.removeAll { $0.id == userId }
    }

    public func blockUser(userId: String) async throws {
        blockedUserIds.append(userId)
        try await removeFriend(userId: userId)
    }

    public func reportUser(userId: String, reason: String) async throws {
        reports.append((userId, reason))
    }
    
    public func sendFriendRequest(to user: UserProfile) async throws {
        if simulatedSendDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: simulatedSendDelayNanoseconds)
        }
        guard let userId = user.id else { return }
        let request = FriendRequest(
            id: UUID().uuidString,
            fromId: "currentUser",
            fromName: "Current User",
            toId: userId,
            status: .pending,
            timestamp: Date()
        )
        sentRequests.append(request)
    }
    
    public func observeIncomingRequests() -> AsyncStream<[FriendRequest]> {
        let requests = incomingRequests
        return AsyncStream { continuation in
            continuation.yield(requests)
            continuation.finish()
        }
    }

    public func pendingFriendRequest(from fromId: String) async throws -> FriendRequest? {
        incomingRequests.first { $0.fromId == fromId && $0.status == .pending }
    }

    public func fetchFriendRequest(id: String) async throws -> FriendRequest? {
        if let match = incomingRequests.first(where: { $0.id == id }) {
            return match
        }
        if let match = sentRequests.first(where: { $0.id == id }) {
            return match
        }
        return nil
    }

    public func acceptFriendRequest(_ request: FriendRequest) async throws {
        if let index = incomingRequests.firstIndex(where: { $0.id == request.id }) {
            incomingRequests[index].status = .accepted
        } else if let index = incomingRequests.firstIndex(where: {
            $0.fromId == request.fromId && $0.status == .pending
        }) {
            incomingRequests[index].status = .accepted
        } else if request.id != nil {
            // Accept-by-id path (Notification Center with relatedRequestId) when
            // the in-memory list was never populated by the listener.
            var accepted = request
            accepted.status = .accepted
            incomingRequests.append(accepted)
        } else {
            return
        }

        if !myFriends.contains(where: { $0.id == request.fromId }) {
            let profile = UserProfile(id: request.fromId, displayName: request.fromName, hashedPhoneNumber: "")
            myFriends.append(profile)
        }
    }
    
    public func declineFriendRequest(_ request: FriendRequest) async throws {
        guard let index = incomingRequests.firstIndex(where: { $0.id == request.id }) else { return }
        incomingRequests[index].status = .declined
    }
    
    public func saveUserProfile(displayName: String, hashedPhoneNumbers: [String]) async throws {
        // Mock: no-op
    }

    public func deleteAccountData() async throws {
        // Mock: wipe in-memory friend graph for this session.
        clearMockData()
    }
    
    /// Adds a mock discovered user for testing
    public func addDiscoveredUser(_ user: UserProfile) {
        discoveredUsers.append(user)
    }
    
    /// Adds a mock friend for testing
    public func addFriend(_ user: UserProfile) {
        myFriends.append(user)
    }
    
    /// Adds a mock incoming request for testing
    public func addIncomingRequest(_ request: FriendRequest) {
        incomingRequests.append(request)
    }
    
    /// Adds a mock user to the all users list for phone search
    public func addUser(_ user: UserProfile) {
        allUsers.append(user)
    }
    
    /// Clears all mock data
    public func clearMockData() {
        discoveredUsers.removeAll()
        myFriends.removeAll()
        incomingRequests.removeAll()
        sentRequests.removeAll()
        allUsers.removeAll()
    }
}
