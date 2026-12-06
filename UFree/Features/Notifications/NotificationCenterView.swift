//
//  NotificationCenterView.swift
//  UFree
//
//  Created by Khang Vu on 08/01/26.
//

import SwiftUI

public struct NotificationCenterView: View {
    @ObservedObject var viewModel: NotificationViewModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    public init(viewModel: NotificationViewModel) {
        self.viewModel = viewModel
    }
    
    public var body: some View {
        NavigationStack {
            List {
                if viewModel.notifications.isEmpty {
                    ContentUnavailableView(
                        "All Caught Up",
                        systemImage: "bell.slash",
                        description: Text("No new notifications.")
                    )
                } else {
                    ForEach(viewModel.notifications) { note in
                        NotificationRow(note: note, viewModel: viewModel)
                            .listRowBackground(rowBackground(for: note))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    viewModel.clearNotification(note)
                                } label: {
                                    Label("Clear", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                if note.isRead {
                                    Button {
                                        viewModel.markUnread(note)
                                    } label: {
                                        Label("Unread", systemImage: "envelope.badge")
                                    }
                                    .tint(.blue)
                                } else {
                                    Button {
                                        viewModel.markRead(note)
                                    } label: {
                                        Label("Read", systemImage: "envelope.open")
                                    }
                                    .tint(.gray)
                                }
                            }
                            .contextMenu {
                                if note.isRead {
                                    Button("Mark as Unread") {
                                        viewModel.markUnread(note)
                                    }
                                } else {
                                    Button("Mark as Read") {
                                        viewModel.markRead(note)
                                    }
                                }
                                Button("Clear", role: .destructive) {
                                    viewModel.clearNotification(note)
                                }
                            }
                            .onAppear {
                                if !note.isRead && note.type == .nudgeReply {
                                    viewModel.markRead(note)
                                    if let response = note.nudgeResponse {
                                        AnalyticsManager.logNudgeReplyReceived(response: response)
                                    }
                                }
                            }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .adaptiveContentWidth(640)
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(horizontalSizeClass == .regular ? .large : .inline)
            .accessibilityIdentifier("notifications.root")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if viewModel.unreadCount > 0 {
                        Button("Mark All Read") {
                            viewModel.markAllRead()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
                Button("OK") { viewModel.errorMessage = nil }
            } message: {
                if let error = viewModel.errorMessage { Text(error) }
            }
        }
    }

    private func rowBackground(for note: AppNotification) -> Color {
        if note.type == .friendAccepted
            || (note.type == .friendRequest && !viewModel.isFriendRequestActionable(note)) {
            return Color.green.opacity(0.08)
        }
        return note.isRead ? Color.clear : Color.blue.opacity(0.1)
    }
}

struct NotificationRow: View {
    let note: AppNotification
    @ObservedObject var viewModel: NotificationViewModel

    private var isRowProcessing: Bool {
        viewModel.isProcessingNotification(note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(iconBackground)
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: iconName)
                        .foregroundStyle(iconColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.inboxMessage)
                        .font(.body)
                        .foregroundStyle(.primary)
                    
                    Text(note.date.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
            }

            if viewModel.isFriendRequestActionable(note) {
                Button(action: {
                    Task { await viewModel.acceptFriendRequest(from: note) }
                }) {
                    if isRowProcessing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Accept")
                    }
                }
                .ufreeCompactButton(tint: .green)
                .disabled(viewModel.hasActiveNotificationAction)
                .accessibilityIdentifier("notifications.accept")
            } else if note.type == .friendRequest || note.type == .friendAccepted {
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
            }

            if note.type == .nudge {
                nudgeReplyArea
            }
        }
        .padding(.vertical, 4)
    }

    /// One tap answers the nudge. The row swaps its buttons for the stamp straight away;
    /// the view model keeps the choice on screen while the reply is delivered.
    @ViewBuilder
    private var nudgeReplyArea: some View {
        let displayed = viewModel.displayedNudgeResponse(for: note)
        Group {
            if let displayed {
                NudgeReplyStamp(response: displayed)
                    .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
            } else {
                HStack(spacing: 8) {
                    ForEach(AppNotification.NudgeResponse.allCases, id: \.rawValue) { response in
                        Button {
                            Task { await viewModel.replyToNudge(note, response: response) }
                        } label: {
                            Text(response.displayLabel)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                // 24 + the style's vertical padding = a 44-point tap target.
                                .frame(maxWidth: .infinity, minHeight: 24)
                        }
                        .ufreeCompactButton(prominent: response == .imIn, tint: response.tint)
                        .disabled(viewModel.hasActiveNotificationAction)
                        .accessibilityIdentifier("notifications.reply.\(response.rawValue)")
                        .accessibilityLabel("Reply \(response.displayLabel)")
                    }
                }
                .transition(.opacity)
            }
        }
        .ufreeAnimation(UFreeMotion.bouncy, value: displayed)
        .onChange(of: displayed) { _, newValue in
            if let newValue {
                AccessibilityNotification.Announcement("You replied: \(newValue.displayLabel)").post()
            }
        }
    }

    private var iconName: String {
        switch note.type {
        case .nudge: return "hand.wave.fill"
        case .nudgeReply: return "checkmark.bubble.fill"
        case .friendRequest: return "person.badge.plus"
        case .friendAccepted: return "person.2.fill"
        case .hangoutConfirmed: return "sparkles"
        }
    }

    private var iconColor: Color {
        switch note.type {
        case .nudge: return .orange
        case .nudgeReply: return .green
        case .friendRequest: return .blue
        case .friendAccepted: return .green
        case .hangoutConfirmed: return .green
        }
    }

    private var iconBackground: Color {
        iconColor.opacity(0.2)
    }

    var message: String {
        note.inboxMessage
    }
}

/// The answer stamped on a nudge row once the user has replied.
private struct NudgeReplyStamp: View {
    let response: AppNotification.NudgeResponse

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: response.symbolName)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(response.tint, in: Circle())
                .accessibilityHidden(true)

            Text("You replied: \(response.displayLabel)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .background(response.tint.opacity(0.14), in: Capsule())
    }
}

#Preview {
    let mockRepo = MockNotificationRepository(
        notifications: [
            AppNotification(
                recipientId: "user1",
                senderId: "sender1",
                senderName: "Alice",
                type: .friendRequest,
                date: Date(),
                isRead: false
            ),
            AppNotification(
                recipientId: "user1",
                senderId: "sender2",
                senderName: "Bob",
                type: .nudge,
                date: Date().addingTimeInterval(-3600),
                isRead: true,
                targetDateString: AppNotification.dateString(from: Date())
            )
        ]
    )
    
    NotificationCenterView(viewModel: NotificationViewModel(repository: mockRepo))
}
