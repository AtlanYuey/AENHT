import BackgroundTasks
import Observation
import Shared
import UIKit
import UserNotifications

/// Keeps downloads going while another app is in front: from iOS 26 on as a
/// task the system shows with its progress (how many pages, never which
/// galleries), before that for as long as the system allows. A notification
/// tells when they're done while the app is away.
@MainActor
@Observable
final class DownloadWork: NSObject {
    static let shared = DownloadWork()

    /// The notification was tapped: the app opens its downloads.
    var opensList = false

    @ObservationIgnored private var working = false
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var finished = 0
    @ObservationIgnored private var failed = 0
    @ObservationIgnored private var stoppedKind: String?
    /// The system ended the task, or the user did from its display.
    @ObservationIgnored private var cancelled = false
    /// The downloads since the work began: its progress counts the finished ones too.
    @ObservationIgnored private var session = Set<String>()

    /// The system's task (`BGContinuedProcessingTask`) while it runs.
    @ObservationIgnored private var task: BGTask?
    /// Asked for, and not running yet.
    @ObservationIgnored private var asked = false
    @ObservationIgnored private var registered = false
    /// The system had no room for it: not asked for again before this.
    @ObservationIgnored private var askAfter = Date.distantPast
    /// Without that task: the time the system gives after the app is left.
    @ObservationIgnored private var grace = UIBackgroundTaskIdentifier.invalid

    private static let resultID = "downloads.result"
    private static var taskID: String? {
        (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first
    }

    /// At launch (the system wants its tasks named before the launch ends).
    func start() {
        UNUserNotificationCenter.current().delegate = self
        if #available(iOS 26.0, *), let id = Self.taskID {
            registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
                MainActor.assumeIsolated { DownloadWork.shared.began(task) }
            }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DownloadWork.shared.left() }
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DownloadWork.shared.returned() }
        }
    }

    private var isAway: Bool { UIApplication.shared.applicationState == .background }

    /// The user started a download: the app asks once whether it may send notifications.
    func userStarted() {
        guard AppSettings.shared.downloadNotices, !UserDefaults.standard.bool(forKey: "downloadsAskedNotices") else { return }
        UserDefaults.standard.set(true, forKey: "downloadsAskedNotices")
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    /// A download came to its end (finished or failed).
    func ended(_ record: DownloadRecord) {
        if record.state == .finished { finished += 1 } else { failed += 1 }
    }

    /// E-Hentai's downloads were all paused ([kind]: `DownloadRecord.errorKind`).
    func stopped(_ kind: String) { stoppedKind = kind }

    /// A download changed: what shows follows, once a second at most.
    func changed() {
        guard !pending else { return }
        pending = true
        Task {
            try? await Task.sleep(for: .milliseconds(working ? 1000 : 100))
            pending = false
            follow()
        }
    }

    private func follow() {
        let active = DownloadManager.shared.records.filter(\.isActive)
        if !active.isEmpty {
            if !working {
                working = true
                finished = 0
                failed = 0
                stoppedKind = nil
                cancelled = false
                session = []
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.resultID])
            }
            session.formUnion(active.map(\.uid))
            if AppSettings.shared.downloadInBackground {
                if task == nil, !asked { begin() }
                showProgress()
            } else {
                endTask(success: true)
            }
        } else if working {
            working = false
            if isAway, AppSettings.shared.downloadNotices { notify() }
            endTask(success: failed == 0 && stoppedKind == nil && !cancelled)
            endGrace()
        }
    }

    // MARK: The system's task

    private func begin() {
        // The system begins it only while the app is in front.
        guard registered, !isAway, Date() > askAfter, let id = Self.taskID else { return }
        if #available(iOS 26.0, *) {
            let (title, subtitle) = texts()
            let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
            request.strategy = .fail
            do {
                try BGTaskScheduler.shared.submit(request)
                asked = true
            } catch {
                // Not now: the time after the app is left has to do.
                askAfter = Date().addingTimeInterval(60)
                Diagnostics.shared.log(category: "downloads", message: "background: \(error.localizedDescription)")
            }
        }
    }

    private func began(_ started: BGTask) {
        asked = false
        guard working, AppSettings.shared.downloadInBackground else {
            started.setTaskCompleted(success: true)
            return
        }
        task = started
        started.expirationHandler = {
            DispatchQueue.main.async { MainActor.assumeIsolated { DownloadWork.shared.expired() } }
        }
        showProgress()
        endGrace()
    }

    /// The user stopped it, or the system needs what it uses: the downloads wait for the user.
    private func expired() {
        guard task != nil else { return }
        // No room for it while the app is in front: the downloads go on without it.
        if UIApplication.shared.applicationState == .active {
            askAfter = Date().addingTimeInterval(60)
            endTask(success: false)
            return
        }
        cancelled = true
        DownloadManager.shared.pauseAll()
        working = false
        if isAway, AppSettings.shared.downloadNotices { notify() }
        endTask(success: false)
    }

    private func endTask(success: Bool) {
        if asked, let id = Self.taskID { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
        asked = false
        task?.setTaskCompleted(success: success)
        task = nil
    }

    private func counts() -> (galleries: Int, done: Int, total: Int) {
        let records = DownloadManager.shared.records
        let all = records.filter { session.contains($0.uid) }
        return (records.filter(\.isActive).count, all.reduce(0) { $0 + $1.completed }, all.reduce(0) { $0 + $1.totalPages })
    }

    private func texts() -> (title: String, subtitle: String) {
        let counts = counts()
        return (String(localized: "Downloading") + " · \(counts.galleries)",
                Connectivity.shared.isOnline ? "\(counts.done) / \(counts.total)" : String(localized: "Waiting for Network"))
    }

    private func showProgress() {
        guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
        let counts = counts()
        task.progress.totalUnitCount = Int64(max(1, counts.total))
        task.progress.completedUnitCount = Int64(counts.done)
        let (title, subtitle) = texts()
        if task.title != title || task.subtitle != subtitle { task.updateTitle(title, subtitle: subtitle) }
    }

    // MARK: Leaving and coming back

    private func left() {
        guard DownloadManager.shared.records.contains(where: \.isActive), task == nil else { return }
        guard AppSettings.shared.downloadInBackground else {
            DownloadManager.shared.suspend()
            return
        }
        guard grace == .invalid else { return }
        grace = UIApplication.shared.beginBackgroundTask(withName: "downloads") {
            MainActor.assumeIsolated {
                // The time is up: the downloads go on when the app is opened again.
                DownloadManager.shared.suspend()
                DownloadWork.shared.endGrace()
            }
        }
        if grace == .invalid { DownloadManager.shared.suspend() }
    }

    private func returned() {
        endGrace()
        DownloadManager.shared.resumeSuspended()
        DownloadManager.shared.checkNewer()
        if working { changed() }
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }

    // MARK: The notification

    /// The downloads are over: how many were saved, what failed, or why they wait.
    private func notify() {
        guard finished > 0 || failed > 0 || stoppedKind != nil || cancelled else { return } // The user paused them.
        let content = UNMutableNotificationContent()
        content.title = stoppedKind != nil || cancelled ? String(localized: "Downloads Paused") : String(localized: "Downloads Finished")
        var lines: [String] = []
        if let stoppedKind { lines.append(Self.stoppedText(stoppedKind)) }
        if finished > 0 { lines.append(String(localized: "Galleries downloaded: \(finished)")) }
        if failed > 0 { lines.append(String(localized: "\(failed) couldn't be downloaded")) }
        content.body = lines.joined(separator: "\n")
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.resultID, content: content, trigger: nil))
    }

    /// Why E-Hentai's downloads wait, for the user.
    static func stoppedText(_ kind: String) -> String {
        kind == DownloadRecord.ehLimit
            ? String(localized: "The image limit of your E-Hentai account is used up. Resume the downloads once it has recovered.")
            : String(localized: "E-Hentai has paused access from this network for a while. Resume the downloads later.")
    }
}

extension DownloadWork: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DownloadWork.shared.opensList = true }
            completionHandler()
        }
    }
}
