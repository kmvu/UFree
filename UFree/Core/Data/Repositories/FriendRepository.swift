//
//  FriendRepository.swift
//  UFree
//
//  Created by Khang Vu on 05/01/26.
//

import Foundation
import FirebaseFirestore
import FirebaseAuth

// MARK: - Implementation
final class FirebaseFriendRepository: FriendRepositoryProtocol {

    private let db = Firestore.firestore()

    init() {}

    /// Empty on purpose. A MainActor-isolated deallocation path under
    /// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` trips an iOS 26.2 XCTest bug:
    /// `pointer being freed was not allocated`.
    nonisolated deinit {}

    // MARK: - Document ID helpers

    /// Deterministic friend-request document id: `{fromId}_{toId}`.
    static func friendRequestId(fromId: String, toId: String) -> String {
        FriendRequest.documentId(fromId: fromId, toId: toId)
    }

    func getMyFriends() async throws -> [UserProfile] {
        guard let userId = Auth.auth().currentUser?.uid else {
            return []
        }

        let snapshot = try await db.collection("users").document(userId).getDocument()
        guard let data = snapshot.data(),
              let friendIds = data["friendIds"] as? [String],
              !friendIds.isEmpty else {
            return []
        }

        return try await profiles(forFriendIds: friendIds)
    }

    nonisolated func observeFriends() -> AsyncStream<[UserProfile]> {
        AsyncStream { continuation in
            guard let uid = Auth.auth().currentUser?.uid else {
                continuation.finish()
                return
            }

            let generation = SnapshotGeneration()
            let listener = db.collection("users").document(uid)
                .addSnapshotListener { [weak self] snapshot, error in
                    if error != nil {
                        continuation.finish()
                        return
                    }

                    let token = generation.next()
                    let friendIds = snapshot?.data()?["friendIds"] as? [String] ?? []
                    guard !friendIds.isEmpty else {
                        continuation.yield([])
                        return
                    }

                    Task {
                        guard let self else { return }
                        do {
                            let friends = try await self.profiles(forFriendIds: friendIds)
                            guard generation.isCurrent(token) else { return }
                            continuation.yield(friends)
                        } catch {
                            // Keep listening; next snapshot may succeed.
                        }
                    }
                }

            continuation.onTermination = { _ in listener.remove() }
        }
    }

    func findUserByPhoneNumber(_ phoneNumber: String) async throws -> UserProfile? {
        guard let currentUserId = Auth.auth().currentUser?.uid else {
            return nil
        }

        let candidateHashes = CryptoUtils.phoneNumberHashes(for: phoneNumber)
        guard !candidateHashes.isEmpty else {
            throw NSError(
                domain: "FriendRepository",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid phone number"]
            )
        }

        for hash in candidateHashes {
            if let profile = try await profileFromPhoneDirectory(hash: hash, excluding: currentUserId) {
                return profile
            }
        }
        return nil
    }

    /// Direct add is disabled — friendship must go through the handshake.
    /// Kept on the protocol for source compatibility; always throws.
    func addFriend(userId: String) async throws {
        throw NSError(
            domain: "FriendRepository",
            code: 403,
            userInfo: [NSLocalizedDescriptionKey: "Direct add is disabled. Send a friend request instead."]
        )
    }

    func removeFriend(userId: String) async throws {
        guard let currentUserId = Auth.auth().currentUser?.uid else {
            return
        }

        // Owner removes the other from their list.
        try await db.collection("users").document(currentUserId).updateData([
            "friendIds": FieldValue.arrayRemove([userId])
        ])

        // Peer self-remove from the other user's list (allowed by rules without a request).
        try await db.collection("users").document(userId).updateData([
            "friendIds": FieldValue.arrayRemove([currentUserId])
        ])

        // Drop the accepted handshake so either person can invite again.
        let forward = Self.friendRequestId(fromId: currentUserId, toId: userId)
        let reverse = Self.friendRequestId(fromId: userId, toId: currentUserId)
        for requestId in [forward, reverse] {
            let ref = db.collection("friendRequests").document(requestId)
            let snap = try await ref.getDocument()
            if snap.exists {
                try await ref.delete()
            }
        }
    }

    func blockUser(userId: String) async throws {
        guard let currentUserId = Auth.auth().currentUser?.uid, currentUserId != userId else { return }
        try await db.collection("users").document(currentUserId)
            .collection("blocked").document(userId)
            .setData(["createdAt": FieldValue.serverTimestamp()])
        try await removeFriend(userId: userId)
    }

    func reportUser(userId: String, reason: String) async throws {
        guard let currentUserId = Auth.auth().currentUser?.uid, currentUserId != userId else { return }
        let allowed = ["spam", "harassment", "impersonation", "other"]
        guard allowed.contains(reason) else { return }
        try await db.collection("reports").addDocument(data: [
            "reporterId": currentUserId,
            "reportedUserId": userId,
            "reason": reason,
            "createdAt": FieldValue.serverTimestamp()
        ])
    }

    func findUserById(_ userId: String) async throws -> UserProfile? {
        // Prefer public profile for discovery (QR / deep link) — readable by any signed-in user.
        if let publicProfile = try await fetchPublicProfile(userId: userId) {
            return publicProfile
        }
        // Fall back to full user doc when already friends (or owner).
        let snapshot = try await db.collection("users").document(userId).getDocument()
        return decodeUserProfile(from: snapshot)
    }

    func findFriendsFromContactHashes(_ hashes: [String]) async throws -> [UserProfile] {
        guard let currentUserId = Auth.auth().currentUser?.uid else { return [] }
        guard !hashes.isEmpty else { return [] }

        var matchedIds = Set<String>()
        try await withThrowingTaskGroup(of: String?.self) { group in
            for hash in hashes {
                group.addTask {
                    let snap = try await self.db.collection("phoneDirectory").document(hash).getDocument()
                    guard let uid = snap.data()?["uid"] as? String,
                          uid != currentUserId else {
                        return nil
                    }
                    return uid
                }
            }
            for try await uid in group {
                if let uid { matchedIds.insert(uid) }
            }
        }

        guard !matchedIds.isEmpty else { return [] }

        var profiles: [UserProfile] = []
        try await withThrowingTaskGroup(of: UserProfile?.self) { group in
            for uid in matchedIds {
                group.addTask { try await self.fetchPublicProfile(userId: uid) }
            }
            for try await profile in group {
                if let profile { profiles.append(profile) }
            }
        }
        return profiles
    }

    func sendFriendRequest(to user: UserProfile) async throws {
        guard let currentUid = Auth.auth().currentUser?.uid,
              let toId = user.id else {
            throw NSError(
                domain: "FriendRepository",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Missing user information for request"]
            )
        }

        let currentName = Auth.auth().currentUser?.displayName ?? "UFree User"
        let requestId = Self.friendRequestId(fromId: currentUid, toId: toId)
        let reverseId = Self.friendRequestId(fromId: toId, toId: currentUid)
        let existing = try await fetchFriendRequest(id: requestId)
        let reverse = try await fetchFriendRequest(id: reverseId)
        if existing?.status == .accepted || reverse?.status == .accepted {
            throw NSError(
                domain: "FriendRepository",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: "Already connected"]
            )
        }
        if existing?.status == .pending {
            return
        }
        if reverse?.status == .pending {
            throw NSError(
                domain: "FriendRepository",
                code: 410,
                userInfo: [NSLocalizedDescriptionKey: "They already sent you a request"]
            )
        }
        if existing?.status == .declined || reverse?.status == .declined {
            throw NSError(
                domain: "FriendRepository",
                code: 411,
                userInfo: [NSLocalizedDescriptionKey: "This invite can no longer be resent"]
            )
        }

        let request = FriendRequest(
            id: requestId,
            fromId: currentUid,
            fromName: currentName,
            toId: toId,
            status: .pending,
            timestamp: Date()
        )

        // Deterministic ID — enables rules verification and blocks duplicate pending requests.
        try await db.collection("friendRequests").document(requestId).setData([
            "fromId": request.fromId,
            "fromName": request.fromName,
            "toId": request.toId,
            "status": request.status.rawValue,
            "timestamp": Timestamp(date: request.timestamp)
        ])

        _ = try await db.collection("users").document(toId).collection("notifications")
            .addDocument(data: [
                "recipientId": toId,
                "senderId": currentUid,
                "senderName": currentName,
                "type": AppNotification.NotificationType.friendRequest.rawValue,
                "date": Timestamp(date: Date()),
                "isRead": false,
                "relatedRequestId": requestId
            ])
    }

    func pendingFriendRequest(from fromId: String) async throws -> FriendRequest? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        let requestId = Self.friendRequestId(fromId: fromId, toId: uid)
        guard let request = try await fetchFriendRequest(id: requestId),
              request.toId == uid,
              request.status == .pending else {
            return nil
        }
        return request
    }

    func fetchFriendRequest(id: String) async throws -> FriendRequest? {
        let snapshot: DocumentSnapshot
        do {
            snapshot = try await db.collection("friendRequests").document(id).getDocument()
        } catch {
            // Missing docs evaluate `resource.data` as null, so get is PERMISSION_DENIED
            // rather than exists=false. Treat that as "no request".
            let nsError = error as NSError
            if nsError.domain == FirestoreErrorDomain,
               nsError.code == FirestoreErrorCode.permissionDenied.rawValue {
                return nil
            }
            throw error
        }
        guard snapshot.exists else { return nil }
        var request = try snapshot.data(as: FriendRequest.self)
        if request.id == nil {
            request.id = snapshot.documentID
        }
        return request
    }

    nonisolated func observeIncomingRequests() -> AsyncStream<[FriendRequest]> {
        AsyncStream { continuation in
            guard let uid = Auth.auth().currentUser?.uid else {
                continuation.finish()
                return
            }

            let listener = db.collection("friendRequests")
                .whereField("toId", isEqualTo: uid)
                .whereField("status", isEqualTo: FriendRequest.RequestStatus.pending.rawValue)
                .addSnapshotListener { snapshot, error in
                    if error != nil {
                        continuation.finish()
                        return
                    }

                    let requests = snapshot?.documents.compactMap { doc -> FriendRequest? in
                        try? doc.data(as: FriendRequest.self)
                    } ?? []
                    continuation.yield(requests)
                }

            continuation.onTermination = { _ in listener.remove() }
        }
    }

    func acceptFriendRequest(_ request: FriendRequest) async throws {
        guard let currentUid = Auth.auth().currentUser?.uid else { return }

        // Always server-read the request — never trust client-built notification fields alone.
        let requestId = request.id
            ?? Self.friendRequestId(fromId: request.fromId, toId: request.toId)
        guard let serverRequest = try await fetchFriendRequest(id: requestId) else {
            throw NSError(
                domain: "FriendRepository",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Friend request not found"]
            )
        }
        let toIdMatch = serverRequest.toId == currentUid
        if toIdMatch, serverRequest.status == .accepted {
            await markRecipientFriendRequestNotificationsAccepted(
                toId: serverRequest.toId,
                fromId: serverRequest.fromId,
                requestId: requestId
            )
            return
        }
        guard toIdMatch, serverRequest.status == .pending else {
            throw NSError(
                domain: "FriendRepository",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: "Not allowed to accept this request"]
            )
        }

        let fromId = serverRequest.fromId
        let toId = serverRequest.toId

        let batch = db.batch()
        let requestRef = db.collection("friendRequests").document(requestId)
        let myRef = db.collection("users").document(toId)
        let theirRef = db.collection("users").document(fromId)

        batch.updateData(
            ["status": FriendRequest.RequestStatus.accepted.rawValue],
            forDocument: requestRef
        )
        batch.updateData(["friendIds": FieldValue.arrayUnion([fromId])], forDocument: myRef)
        batch.updateData(["friendIds": FieldValue.arrayUnion([toId])], forDocument: theirRef)

        do {
            try await batch.commit()
        } catch {
            // A concurrent accept can commit first. The loser must not throw
            // once the request is already accepted.
            if let current = try await fetchFriendRequest(id: requestId),
               current.status == .accepted {
                await markRecipientFriendRequestNotificationsAccepted(
                    toId: toId,
                    fromId: fromId,
                    requestId: requestId
                )
                return
            }
            throw error
        }

        let acceptorName = Auth.auth().currentUser?.displayName ?? "Your friend"
        _ = try await db.collection("users").document(fromId).collection("notifications")
            .addDocument(data: [
                "recipientId": fromId,
                "senderId": toId,
                "senderName": acceptorName,
                "type": AppNotification.NotificationType.friendAccepted.rawValue,
                "date": Timestamp(date: Date()),
                "isRead": false,
                "relatedRequestId": requestId
            ])
        await markRecipientFriendRequestNotificationsAccepted(
            toId: toId,
            fromId: fromId,
            requestId: requestId
        )
    }

    /// Keeps the recipient inbox from showing Accept after the handshake is done.
    private func markRecipientFriendRequestNotificationsAccepted(
        toId: String,
        fromId: String,
        requestId: String
    ) async {
        let snapshot = try? await db.collection("users").document(toId).collection("notifications")
            .whereField("type", isEqualTo: AppNotification.NotificationType.friendRequest.rawValue)
            .getDocuments()
        guard let documents = snapshot?.documents, !documents.isEmpty else { return }

        let batch = db.batch()
        var writes = 0
        for document in documents {
            let data = document.data()
            let relatedId = data["relatedRequestId"] as? String
            let senderId = data["senderId"] as? String
            guard relatedId == requestId || senderId == fromId else { continue }
            batch.updateData(
                [
                    "type": AppNotification.NotificationType.friendAccepted.rawValue,
                    "isRead": true
                ],
                forDocument: document.reference
            )
            writes += 1
        }
        guard writes > 0 else { return }
        try? await batch.commit()
    }

    func declineFriendRequest(_ request: FriendRequest) async throws {
        guard let currentUid = Auth.auth().currentUser?.uid else { return }
        let requestId = request.id
            ?? Self.friendRequestId(fromId: request.fromId, toId: request.toId)

        guard let serverRequest = try await fetchFriendRequest(id: requestId),
              serverRequest.toId == currentUid,
              serverRequest.status == .pending else {
            throw NSError(
                domain: "FriendRepository",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: "Not allowed to decline this request"]
            )
        }

        try await db.collection("friendRequests").document(requestId).updateData([
            "status": FriendRequest.RequestStatus.declined.rawValue
        ])
    }

    func saveUserProfile(displayName: String, hashedPhoneNumbers: [String]) async throws {
        guard let userId = Auth.auth().currentUser?.uid else {
            throw NSError(
                domain: "FriendRepository",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No authenticated user"]
            )
        }

        guard let displayName = DisplayNamePolicy.normalized(displayName) else {
            throw NSError(
                domain: "FriendRepository",
                code: 400,
                userInfo: [NSLocalizedDescriptionKey: DisplayNamePolicy.invalidMessage]
            )
        }
        var data: [String: Any] = ["displayName": displayName]

        if !hashedPhoneNumbers.isEmpty {
            data["hashedPhoneNumbers"] = hashedPhoneNumbers
            // Legacy single-hash field for any leftover clients / debugging.
            data["hashedPhoneNumber"] = hashedPhoneNumbers[0]
        }

        try await db.collection("users").document(userId).setData(data, merge: true)

        // Discovery projections (Phase 1 privacy model).
        try await db.collection("publicProfiles").document(userId).setData([
            "displayName": displayName
        ])

        for hash in hashedPhoneNumbers {
            try await claimPhoneDirectoryEntry(hash: hash, userId: userId)
        }
    }

    func deleteAccountData() async throws {
        guard let userId = Auth.auth().currentUser?.uid else {
            throw NSError(
                domain: "FriendRepository",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No authenticated user"]
            )
        }

        let userRef = db.collection("users").document(userId)

        // Read hashes + friend graph before wiping the user doc.
        let userSnap = try await userRef.getDocument()
        var hashes = Set(userSnap.data()?["hashedPhoneNumbers"] as? [String] ?? [])
        if let legacy = userSnap.data()?["hashedPhoneNumber"] as? String {
            hashes.insert(legacy)
        }
        let friendIds = userSnap.data()?["friendIds"] as? [String] ?? []

        try await deleteCollectionDocuments(userRef.collection("availability"))
        try await deleteCollectionDocuments(userRef.collection("notifications"))

        let sent = try await db.collection("friendRequests")
            .whereField("fromId", isEqualTo: userId)
            .getDocuments()
        let received = try await db.collection("friendRequests")
            .whereField("toId", isEqualTo: userId)
            .getDocuments()
        var requestRefs = Set<DocumentReference>()
        for doc in sent.documents + received.documents {
            requestRefs.insert(doc.reference)
        }
        for ref in requestRefs {
            try await ref.delete()
        }

        // Clear orphan friend entries: peer self-remove is allowed by rules (same as removeFriend).
        for chunk in friendIds.chunked(into: 450) {
            let batch = db.batch()
            for friendId in chunk {
                batch.updateData(
                    ["friendIds": FieldValue.arrayRemove([userId])],
                    forDocument: db.collection("users").document(friendId)
                )
            }
            try await batch.commit()
        }

        for hash in hashes {
            let dirRef = db.collection("phoneDirectory").document(hash)
            let dirSnap = try await dirRef.getDocument()
            if dirSnap.data()?["uid"] as? String == userId {
                try await dirRef.delete()
            }
        }

        try await db.collection("publicProfiles").document(userId).delete()
        try await userRef.delete()
    }

    private func deleteCollectionDocuments(_ query: CollectionReference) async throws {
        let snapshot = try await query.getDocuments()
        for doc in snapshot.documents {
            try await doc.reference.delete()
        }
    }

    // MARK: - Private Helpers

    private func claimPhoneDirectoryEntry(hash: String, userId: String) async throws {
        let ref = db.collection("phoneDirectory").document(hash)
        let existing = try await ref.getDocument()
        if existing.exists {
            // First-writer-wins: only keep our claim; skip if owned by someone else.
            if existing.data()?["uid"] as? String == userId {
                return
            }
            return
        }
        try await ref.setData(["uid": userId])
    }

    private func fetchPublicProfile(userId: String) async throws -> UserProfile? {
        let snapshot = try await db.collection("publicProfiles").document(userId).getDocument()
        guard snapshot.exists,
              let displayName = snapshot.data()?["displayName"] as? String else {
            return nil
        }
        return UserProfile(id: userId, displayName: displayName)
    }

    private func profileFromPhoneDirectory(hash: String, excluding currentUserId: String) async throws -> UserProfile? {
        let snap = try await db.collection("phoneDirectory").document(hash).getDocument()
        guard let uid = snap.data()?["uid"] as? String, uid != currentUserId else {
            return nil
        }
        return try await fetchPublicProfile(userId: uid)
    }

    private func profiles(forFriendIds friendIds: [String]) async throws -> [UserProfile] {
        guard !friendIds.isEmpty else { return [] }
        // Individual gets — collection `in` queries fail under friend-gated list:false rules.
        var friends: [UserProfile] = []
        try await withThrowingTaskGroup(of: UserProfile?.self) { group in
            for id in friendIds {
                group.addTask {
                    let snap = try await self.db.collection("users").document(id).getDocument()
                    return self.decodeUserProfile(from: snap)
                }
            }
            for try await user in group {
                if let user { friends.append(user) }
            }
        }
        return friends
    }

    private func decodeUserProfile(from snapshot: DocumentSnapshot) -> UserProfile? {
        guard var user = try? snapshot.data(as: UserProfile.self) else { return nil }
        if user.id == nil {
            user.id = snapshot.documentID
        }
        guard user.id != nil else { return nil }
        return user
    }
}

/// Increments on each friends snapshot so an in-flight profile fetch cannot
/// overwrite a newer empty list (account deletion / unfriend).
private final class SnapshotGeneration: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }

    func isCurrent(_ token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token == value
    }
}

// MARK: - Helper Extension for Chunking
extension Array {
    func chunked(into size: Int) -> [[Element]] {
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
