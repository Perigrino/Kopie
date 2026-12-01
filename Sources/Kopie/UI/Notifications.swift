import AppKit
import Foundation
import KopieCore
@preconcurrency import UserNotifications

/// Every notification Kopie posts, plus the tap handler that routes an update
/// banner back into Sparkle.
///
/// Notifications matter only in the real app bundle: headless probe runs
/// (`--smoke-*`) have no bundle identifier and `UNUserNotificationCenter`
/// would throw.
enum KopieNotifications {
    /// Stable identifier, so a newer version replaces the old banner instead
    /// of stacking another one next to it.
    private static let updateNotificationID = "kopie.update-available"
    fileprivate static let updateCategoryID = "kopie.update.category"
    private static let updateActionID = "kopie.update.view"
    /// Persisted version we last raised a banner for, so the same release is
    /// never announced twice.
    private static let lastNotifiedVersionKey = "lastNotifiedUpdateVersion"

    /// Weak on `UNUserNotificationCenter` — keep a strong reference here.
    private static let notificationDelegate = NotificationDelegate()
    /// Cached authorization, refreshed at launch. Sparkle asks synchronously
    /// whether a banner can stand in for its own alert, so this has to answer
    /// without awaiting `getNotificationSettings`. A benign race: the value
    /// only ever flips between "banners work" and "fall back to Sparkle's UI".
    nonisolated(unsafe) private static var authorizationAllowsBanners = true

    static func paused() { deliver(title: "Clipboard monitoring paused", body: "New copies will not be saved until you resume.") }
    static func resumed() { deliver(title: "Clipboard monitoring resumed", body: "New copies will be saved again.") }
    static func cleared() { deliver(title: "Clipboard history cleared", body: "All saved clipboard items were removed.") }
    static func show(title: String, message: String) { deliver(title: title, body: message) }

    // MARK: - Setup

    /// Installs the notification delegate and the update category. Called once
    /// at launch; asking for permission stays lazy (see `add` below) so a
    /// first-run onboarding is not interrupted by a system prompt.
    static func prepare() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = notificationDelegate
        let view = UNNotificationAction(
            identifier: updateActionID,
            title: "View Update",
            options: [.foreground])
        let category = UNNotificationCategory(
            identifier: updateCategoryID,
            actions: [view],
            intentIdentifiers: [],
            options: [])
        center.setNotificationCategories([category])
        center.getNotificationSettings { settings in
            authorizationAllowsBanners = settings.authorizationStatus != .denied
        }
    }

    // MARK: - Update banner

    /// Mirrors the Settings toggle. Defaults to on, matching Sparkle's own
    /// automatic-check default.
    static var updateNotificationsEnabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: SettingsStore.Keys.updateNotificationsEnabled) as? Bool ?? true
    }

    /// True when a scheduled update may be announced with a banner; otherwise
    /// Sparkle is left to show its own alert.
    static var canNotifyUpdates: Bool {
        updateNotificationsEnabled && authorizationAllowsBanners
    }

    /// Posts (or replaces) the "new version available" banner. Called from
    /// Sparkle's gentle-reminder delegate for scheduled checks only.
    static func updateAvailable(version: String, notes: String?, force: Bool = false) {
        guard canNotifyUpdates, Bundle.main.bundleIdentifier != nil else { return }
        let defaults = UserDefaults.standard
        guard force || defaults.string(forKey: lastNotifiedVersionKey) != version else { return }
        defaults.set(version, forKey: lastNotifiedVersionKey)

        let content = UNMutableNotificationContent()
        content.title = "Kopie \(version) is available"
        content.body = summary(from: notes)
        content.sound = .default
        content.categoryIdentifier = updateCategoryID
        content.userInfo = ["version": version]
        content.interruptionLevel = .active

        let request = UNNotificationRequest(
            identifier: updateNotificationID,
            content: content,
            trigger: nil)
        add(request)
    }

    /// Removes a posted banner once the user has seen or acted on the update.
    static func clearUpdateNotification() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [updateNotificationID])
        center.removePendingNotificationRequests(withIdentifiers: [updateNotificationID])
    }

    /// Prints the current authorization state for the `--smoke-post-update-notification`
    /// check (`0` not determined, `1` denied, `2` authorized, `3` provisional).
    static func smokeReportStatus() {
        guard Bundle.main.bundleIdentifier != nil else {
            NSLog("SMOKE notify auth=no-bundle")
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            NSLog("SMOKE notify auth=%ld", settings.authorizationStatus.rawValue)
        }
        UNUserNotificationCenter.current().getDeliveredNotifications { notes in
            let ids = notes.map(\.request.identifier).filter { $0.hasPrefix("kopie.update") }
            NSLog("SMOKE notify delivered=%ld update=%ld body=%@",
                  notes.count,
                  ids.count,
                  notes.first?.request.content.body ?? "none")
        }
    }

    // MARK: - Delivery

    private static func deliver(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        add(UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil))
    }

    /// Authorization is requested at most once by the system; afterwards this
    /// resolves immediately with the stored decision, so it is safe on every
    /// post.
    private static func add(_ request: UNNotificationRequest) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            authorizationAllowsBanners = granted
            guard granted else { return }
            center.add(request)
        }
    }

    /// First couple of non-empty release-note lines, trimmed of Markdown
    /// decoration, so the banner says what the update is even when the user
    /// never opens the update window.
    private static func summary(from notes: String?) -> String {
        let fallback = "A new version is ready to download."
        guard let notes, !notes.isEmpty else { return fallback }
        // Strip the Markdown ornaments that would read as noise in a banner
        // ("**bold**", "`code`", list markers) while keeping the words.
        let cleaned = notes
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
        let lines: [String] = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { line in
                var text = line
                while let first = text.first, "-*_>•# ".contains(first) {
                    text.removeFirst()
                }
                while let last = text.last, " *_".contains(last) {
                    text.removeLast()
                }
                return text.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
        let joined = lines.prefix(2).joined(separator: " · ")
        guard !joined.isEmpty else { return fallback }
        return joined.count > 180 ? String(joined.prefix(177)) + "…" : joined
    }
}

/// Routes notification taps back into the app. Kept as a small `NSObject`
/// because `UNUserNotificationCenterDelegate` is not main-actor isolated.
/// Stateless, so the unchecked sendability is accurate.
private final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let isUpdate = response.notification.request.content.categoryIdentifier == KopieNotifications.updateCategoryID
        completionHandler()
        guard isUpdate else { return }
        // Opening the banner should land on Sparkle's update window, which the
        // standard user driver keeps in memory for the update it found.
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            UpdaterCoordinator.shared.checkForUpdates()
        }
    }
}
