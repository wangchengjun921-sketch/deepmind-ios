import Foundation
import UIKit
import UserNotifications
import BackgroundTasks
import WebKit

// 免费 Personal Team 签名不支持 Push Notifications capability / APNs，
// 因此走本地通知退路：后台刷新(BGAppRefreshTask) + 切后台后短时轮询，
// 拉服务器通知收件箱，有新回复就发本地通知。
// 限制：iOS 后台刷新由系统调度（通常 15 分钟以上、看使用习惯），
// App 被用户上滑杀掉后不再刷新；不是 APNs 的秒级推送。
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    static let refreshTaskID = "com.miles.deepmind.refresh"
    private let inboxURL = URL(string: "https://vm-jp3.tail6b378c.ts.net/api/push/inbox")!
    private let lastIDKey = "deepmind.lastNotificationID"
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var pollTimer: Timer?
    private var foregroundTimer: Timer?

    func setup() {
        UNUserNotificationCenter.current().delegate = self
        // 仅未决定时弹权限框；已拒绝时系统不会再弹，需去设置里开
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            }
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
            self.handleRefresh(task as! BGAppRefreshTask)
        }
        scheduleRefresh() // v4: 启动即排后台刷新，旧版只在切后台时排
        startForegroundPolling()
    }

    // 前台周期轮询：旧版前台只在切回前台时拉一次，在 App 里等回复不会弹
    func startForegroundPolling() {
        foregroundTimer?.invalidate()
        foregroundTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { await self.pollInbox() }
        }
        Task { await pollInbox() }
    }

    func stopForegroundPolling() {
        foregroundTimer?.invalidate(); foregroundTimer = nil
    }

    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleRefresh(_ task: BGAppRefreshTask) {
        scheduleRefresh()
        let work = Task {
            let ok = await pollInbox()
            task.setTaskCompleted(success: ok)
        }
        task.expirationHandler = { work.cancel() }
    }

    // 切到后台后争取约 30 秒轮询窗口，覆盖「发完消息立刻切走等回复」
    func beginBackgroundPolling() {
        scheduleRefresh()
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(
            withName: "deepmind-reply-poll") { [weak self] in
            self?.endBackgroundPolling()
        }
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { await self.pollInbox() }
        }
        Task { await pollInbox() }
    }

    func endBackgroundPolling() {
        pollTimer?.invalidate(); pollTimer = nil
        if backgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskID)
            backgroundTaskID = .invalid
        }
    }

    @discardableResult
    func pollInbox() async -> Bool {
        let lastID = UserDefaults.standard.integer(forKey: lastIDKey)
        var components = URLComponents(url: inboxURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "since", value: String(lastID))]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 10
        // 带上 WKWebView 的登录 cookie
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let header = cookies
            .filter { $0.domain.contains("tail6b378c.ts.net") }
            .map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        if !header.isEmpty { request.setValue(header, forHTTPHeaderField: "Cookie") }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["items"] as? [[String: Any]] else { return false }
        var maxID = lastID
        for item in items {
            let id = item["id"] as? Int ?? 0
            maxID = max(maxID, id)
            if lastID == 0 {
                // 首次只补发最近 15 分钟的（旧版全跳过，刚到的回复也漏报），
                // 更旧的只记水位不补发，避免首次打开刷屏
                let created = item["created"] as? String ?? ""
                let fmt = ISO8601DateFormatter()
                fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                let date = fmt.date(from: created)
                    ?? ISO8601DateFormatter().date(from: created)
                if let date, Date().timeIntervalSince(date) > 15 * 60 { continue }
                if date == nil { continue }
            }
            let content = UNMutableNotificationContent()
            content.title = item["title"] as? String ?? "鱼鱼"
            content.body = item["body"] as? String ?? ""
            content.sound = .default
            let req = UNNotificationRequest(
                identifier: "deepmind-\(id)", content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(req)
        }
        if maxID != lastID {
            UserDefaults.standard.set(maxID, forKey: lastIDKey)
        }
        return true
    }

    // 前台也显示通知横幅（网页在看时服务器 presence 会抑制 web push，
    // 本地通知只由后台轮询触发，前台显示无碍）
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
