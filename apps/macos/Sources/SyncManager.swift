import Foundation

extension Notification.Name {
    static let quickTodoStoreChanged = Notification.Name("QuickTodo.storeChanged")
    static let quickTodoSyncChanged = Notification.Name("QuickTodo.syncChanged")
    static let quickTodoRemoteMerged = Notification.Name("QuickTodo.remoteMerged")
}

final class SyncManager {
    static let shared = SyncManager()
    private(set) var status = "未配置同步服务端"
    private(set) var isSyncing = false
    private var syncURL = ""
    private var username = ""
    private var auto = false
    private var interval = 60
    private var periodic: Timer?
    private var debounce: Timer?
    private var applyingRemote = false
    private(set) var requestCount = 0

    private init() {
        NotificationCenter.default.addObserver(self, selector: #selector(localStoreChanged),
                                               name: .quickTodoStoreChanged, object: nil)
    }

    @objc private func localStoreChanged() {
        guard !applyingRemote else { return }
        requestSync()
    }

    /// 任意界面操作都调用这里；短时间多次操作合并成一次同步。
    func requestSync(after delay: TimeInterval = 0.35) {
        guard !applyingRemote else { return }
        // 同步进行中收到的新请求直接丢弃，等当前这次同步完成后不再补发。
        if isSyncing { return }
        requestCount += 1
        if debounce != nil { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.debounce = nil
            self?.syncNow()
        }
        debounce = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func configure(_ p: Prefs) {
        let oldIdentity = syncURL + "\n" + username
        syncURL = p.syncURL; username = p.syncUser; auto = p.autoSync; interval = max(10, p.syncInterval)
        periodic?.invalidate(); periodic = nil
        let trimmed = syncURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { setStatus("未配置同步服务端"); return }
        if username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { setStatus("请设置用户名"); return }
        guard auto else { return }
        let timer = Timer(timeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in self?.syncNow() }
        periodic = timer
        RunLoop.main.add(timer, forMode: .common)
        if trimmed + "\n" + username != oldIdentity { requestSync() }
    }

    private func setStatus(_ value: String) {
        status = value
        NotificationCenter.default.post(name: .quickTodoSyncChanged, object: nil)
    }

    private struct Payload: Codable { let user: String; let tasks: [TodoItem] }
    private struct Answer: Codable { let tasks: [TodoItem]; let revision: Int? }

    func syncNow() {
        debounce?.invalidate()
        debounce = nil
        let base = syncURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { setStatus("未配置同步服务端"); return }
        guard !user.isEmpty else { setStatus("请设置用户名"); return }
        guard !isSyncing else { return }
        var path = base
        while path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/api/sync") { path += "/api/sync" }
        guard let url = URL(string: path) else { setStatus("服务端地址无效"); return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do { request.httpBody = try JSONEncoder().encode(Payload(user: user, tasks: Store.shared.items)) }
        catch { setStatus("无法生成同步数据"); return }
        isSyncing = true
        setStatus("正在同步…")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isSyncing = false
                if let error { self.setStatus("同步失败：\(error.localizedDescription)"); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(code) else { self.setStatus("同步失败：服务器返回 \(code)"); return }
                guard let data, let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
                    self.setStatus("同步失败：服务器返回内容无法识别"); return
                }
                self.applyingRemote = true
                let changed = Store.shared.mergeRemote(answer.tasks)
                self.applyingRemote = false
                let f = DateFormatter(); f.dateFormat = "HH:mm"
                self.setStatus("已同步 \(f.string(from: Date())) · \(user) · \(Store.shared.items.count) 条")
                if changed { NotificationCenter.default.post(name: .quickTodoRemoteMerged, object: nil) }
            }
        }.resume()
    }
}
