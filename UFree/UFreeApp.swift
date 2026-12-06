//
//  UFreeApp.swift
//  UFree
//
//  Created by Khang Vu on 19/12/25.
//

import SwiftUI
import SwiftData
import FirebaseAuth
import FirebaseCore
import FirebaseCrashlytics
import FirebaseAnalytics
import UserNotifications
import TipKit


class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // App Check provider must be installed before FirebaseApp.configure().
        AppCheckConfigurator.configureIfNeeded()

        // Configure Firebase when needed (including unit test host so Firestore doesn't throw)
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        // Integration tests: point Auth/Firestore at local emulators before any SDK use.
        FirebaseEmulatorBootstrap.connectIfRequested()
        if TestConfiguration.uiTestResetAuth {
            try? Auth.auth().signOut()
        }

        // Skip analytics/crashlytics and app launch log in unit test runs to avoid SDK noise
        if !TestConfiguration.isRunningUnitTests {
            // Enable Crashlytics crash reporting for distribution builds
            #if !DEBUG
            Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(true)
            Analytics.setAnalyticsCollectionEnabled(true)
            #else
            // Debug builds: disable analytics to avoid noise during development
            Analytics.setAnalyticsCollectionEnabled(false)
            #endif

            // Log app launch
            AnalyticsManager.log(.appLaunched)

            // Foreground in-app notifications only. APNs / FCM push is deferred to Phase 7 (Blaze).
            UNUserNotificationCenter.current().delegate = self
        }

        return true
    }
    
    // MARK: - UNUserNotificationCenterDelegate
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Show notifications even when app is in foreground
        completionHandler([[.banner, .list, .sound]])
    }
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        
        // Local / future push payloads may carry senderId for deep-link routing.
        if let route = userInfo["route"] as? String {
            if let kind = userInfo["kind"] as? String {
                AnalyticsManager.logLocalNotificationOpened(kind: kind)
            }
            NotificationCenter.default.post(name: .didReceiveLocalRoute, object: route)
        } else if let senderId = userInfo["senderId"] as? String {
            NotificationCenter.default.post(
                name: .didReceiveProfileDeepLink,
                object: userIdFromSenderId(senderId)
            )
        }
        
        completionHandler()
    }
    
    private func userIdFromSenderId(_ senderId: String) -> String {
        return senderId
    }
}


@main
struct UFreeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    
    // 1. Initialize SwiftData container for persistence
    let container: ModelContainer
    
    // 2. Initialize auth repository
    let authRepository: AuthRepository
    
    init() {
        // Ensure Application Support directory exists (fixes CI simulator issues).
        // Skip if running unit tests (they use in-memory containers).
        if !TestConfiguration.isRunningUnitTests {
            let paths = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            if let applicationSupport = paths.first {
                try? FileManager.default.createDirectory(
                    at: applicationSupport,
                    withIntermediateDirectories: true,
                    attributes: nil
                )
            }
        }

        // In-memory for unit + UI tests so XCUITest launches stay hermetic
        // (disk leftovers from HappyPath were slowing the next launch).
        let isInMemory = TestConfiguration.isRunningUnitTests
            || TestConfiguration.isRunningUITests
        container = Self.openScheduleContainer(inMemory: isInMemory)

        // Initialize auth repository
        // Configure Firebase if not already done (AppDelegate usually does this; needed for Firestore in test host)
        AppCheckConfigurator.configureIfNeeded()
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }

        // In unit tests use mock auth so tests don't depend on network/Firebase Auth.
        // UI tests launch with UI_TESTING_MODE and a deterministic signed-in mock user.
        if TestConfiguration.isRunningUnitTests {
            authRepository = MockAuthRepository()
        } else if TestConfiguration.isRunningUITests {
            authRepository = UITestingBootstrap.makeAuthRepository()
        } else if FirebaseApp.app() != nil {
            authRepository = FirebaseAuthRepository()
        } else {
            authRepository = MockAuthRepository()
        }

        UFreeCoachTips.configureIfNeeded()
    }

    /// Opens the schedule store. A disk failure is reported and the app keeps running in memory
    /// so a damaged store cannot trap launch in `fatalError`.
    private static func openScheduleContainer(inMemory: Bool) -> ModelContainer {
        do {
            return try LocalScheduleStore.makeContainer(inMemory: inMemory)
        } catch {
            UFreeLog.debug("Schedule store failed to open: \(error.localizedDescription)")
            if !TestConfiguration.isRunningUnitTests && !TestConfiguration.isRunningUITests && FirebaseApp.app() != nil {
                Crashlytics.crashlytics().record(error: error)
            }
            if !inMemory {
                return openScheduleContainer(inMemory: true)
            }
            let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(
                    for: PersistentDayAvailability.self,
                    configurations: configuration
                )
            } catch {
                preconditionFailure("Unable to open an in-memory schedule store: \(error)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(
                container: container,
                authRepository: authRepository
            )
            .onAppear {
                // This allows dismissing keyboard by tapping anywhere outside
                UIApplication.shared.addTapGestureRecognizerToWindow()
            }
        }
    }
}

extension Notification.Name {
    static let didReceiveProfileDeepLink = Notification.Name("didReceiveProfileDeepLink")
    static let didReceiveLocalRoute = Notification.Name("didReceiveLocalRoute")
    static let didDeleteAccount = Notification.Name("didDeleteAccount")
}

// MARK: - Keyboard Dismissal Helper
extension UIApplication {
    func addTapGestureRecognizerToWindow() {
        guard let windowScene = connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else { return }
        let tapGesture = UITapGestureRecognizer(target: window, action: #selector(UIView.endEditing))
        tapGesture.requiresExclusiveTouchType = false
        tapGesture.cancelsTouchesInView = false
        tapGesture.delegate = self
        window.addGestureRecognizer(tapGesture)
    }
}

extension UIApplication: UIGestureRecognizerDelegate {
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
}
