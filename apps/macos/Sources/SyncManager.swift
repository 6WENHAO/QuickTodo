import Foundation

extension Notification.Name {
    static let quickTodoStoreChanged = Notification.Name("QuickTodo.storeChanged")
    static let quickTodoSyncChanged = Notification.Name("QuickTodo.syncChanged")
    static let quickTodoRemoteMerged = Notification.Name("QuickTodo.remoteMerged")
}

struct ShareError: Error, ExpressibleByStringLiteral {
    let message: String
    init(stringLiteral value: String) { self.message = value }
    init(message: String) { self.message = message }
}

struct ShareImportResult {
    let items: [TodoItem]
    let tag: String?
}

struct InboxItem: Codable, Equatable {
    let id: String
    let token: String
    let from: String
    let kind: String
    let title: String
    let tag: String
    let count: Int
    let at: Double
    let expiresAt: Int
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
    var onRemoteTagRules: (([TagRule], Double) -> Void)?
    var onRemoteInbox: (([InboxItem]) -> Void)?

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
    private struct TagSettingsPayload: Codable { let user: String; let tagRules: [TagRule]; let updatedAt: Double }
    private struct TagSettingsAnswer: Codable { let tagRules: [TagRule]; let updatedAt: Double }
    private struct ShareStep: Codable { let title: String; let done: Bool }
    private struct ShareSnapshot: Codable {
        let title: String; let done: Bool; let importance: String
        let deadline: String?; let deadlineOverdue: Bool; let completedAt: String?
        let tags: [String]; let progress: [ShareStep]
    }
    private struct SharePayload: Codable { let task: ShareSnapshot; let expiresInDays: Int }
    private struct ShareAnswer: Codable { let token: String; let path: String?; let expiresAt: Int? }
    private struct InboxAnswer: Codable { let inbox: [InboxItem] }
    private struct ShareDeliverPayload: Codable { let from: String; let to: String; let token: String }
    private struct ShareDeliverAnswer: Codable { let ok: Bool?; let id: String?; let already: Bool?; let expiresAt: Int? }
    private struct InboxDismissPayload: Codable { let user: String; let id: String }
    private struct InboxDismissAnswer: Codable { let ok: Bool?; let removed: Bool?; let inbox: [InboxItem]? }

    private struct ShareImportAnswer: Codable { let kind: String?; let task: ShareSnapshot?; let tag: String?; let tasks: [ShareSnapshot]?; let expiresAt: Int? }
    private struct TagSharePayload: Codable { let kind: String; let tag: String; let tasks: [ShareSnapshot]; let expiresInDays: Int }

    private static func shareAPIURL(from link: URL) -> URL? {
        let path = link.path
        guard let r = path.range(of: "/share/", options: .backwards) else { return nil }
        let token = path[r.upperBound...]
        guard !token.isEmpty, !token.contains("/") else { return nil }
        var c = URLComponents(url: link, resolvingAgainstBaseURL: false)
        c?.path = String(path[..<r.lowerBound]) + "/api/share/" + token
        c?.query = nil
        c?.fragment = nil
        return c?.url
    }

    private static func parseShareDate(_ value: String, format: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = .current
        f.dateFormat = format
        return f.date(from: value)
    }

    /// 从只读分享链接读取快照，重建为本地待办（旧格式 1 条；新标签分享可多条）。不覆盖已有任务。
    func importShareLink(_ link: URL, completion: @escaping (Result<ShareImportResult, ShareError>) -> Void) {
        guard let api = Self.shareAPIURL(from: link), api.host != nil else { completion(.failure("分享链接无效")); return }
        var request = URLRequest(url: api)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(ShareError(message: "无法连接服务器：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200..<300).contains(code) {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(ShareError(message: detail ?? "分享链接已失效（\(code)）")))
                    return
                }
                guard let data, let answer = try? JSONDecoder().decode(ShareImportAnswer.self, from: data) else {
                    completion(.failure("分享内容无法识别")); return
                }
                let snaps: [ShareSnapshot]
                var tag: String? = nil
                if answer.kind == "tag" {
                    tag = answer.tag
                    snaps = answer.tasks ?? []
                } else if let task = answer.task {
                    snaps = [task]
                } else {
                    completion(.failure("分享内容无法识别")); return
                }
                let items = snaps.map { Self.makeTodoItem(from: $0) }
                if items.isEmpty { completion(.failure("分享里没有待办")); return }
                completion(.success(ShareImportResult(items: items, tag: tag)))
            }
        }.resume()
    }

    private static func makeTodoItem(from snap: ShareSnapshot) -> TodoItem {
        let imp = Importance.allCases.first { $0.label == snap.importance } ?? .medium
        let deadline = snap.deadline.flatMap { Self.parseShareDate($0, format: "yyyy-MM-dd") }
        let completed = snap.done ? snap.completedAt.flatMap { Self.parseShareDate($0, format: "yyyy-MM-dd HH:mm") } : nil
        let steps = snap.progress.map { ProgressStep(title: $0.title, done: $0.done) }
        return TodoItem(title: snap.title, deadline: deadline, importance: imp, done: snap.done,
                        tags: snap.tags, completedAt: completed, progress: steps)
    }

    private static func shareDate(_ date: Date, time: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = .current
        f.dateFormat = time ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func shareSnapshot(_ item: TodoItem) -> ShareSnapshot {
        ShareSnapshot(title: item.title, done: item.done, importance: item.importance.label,
                      deadline: item.deadline.map { shareDate($0, time: false) },
                      deadlineOverdue: !item.done && qtIsOverdue(item.deadline),
                      completedAt: item.done ? item.completedAt.map { shareDate($0, time: true) } : nil,
                      tags: item.tags,
                      progress: item.progress.map { ShareStep(title: $0.title, done: $0.done) })
    }

    /// 生成只读分享链接：只发送任务快照，不包含同步用户名；链接 7 天后失效。
    func createShareLink(for item: TodoItem, completion: @escaping (Result<String, ShareError>) -> Void) {
        var base = syncURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/api/sync") { base = String(base.dropLast("/api/sync".count)) }
        guard !base.isEmpty else { completion(.failure("请先在设置里填写同步服务端地址")); return }
        guard let url = URL(string: base + "/api/share") else { completion(.failure("服务端地址无效")); return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do { request.httpBody = try JSONEncoder().encode(SharePayload(task: Self.shareSnapshot(item), expiresInDays: 7)) }
        catch { completion(.failure("无法生成分享内容")); return }
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(ShareError(message: "无法连接服务器：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200..<300).contains(code) {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(ShareError(message: detail ?? "服务端返回 \(code)")))
                    return
                }
                guard let data, let answer = try? JSONDecoder().decode(ShareAnswer.self, from: data) else {
                    completion(.failure("服务器返回内容无法识别")); return
                }
                completion(.success(base + (answer.path ?? "/share/" + answer.token)))
            }
        }.resume()
    }

    /// 生成整个标签的只读分享链接：只发送该标签下快照，不含同步用户名；链接 7 天后失效。
    func createShareLink(tag: String, items: [TodoItem], completion: @escaping (Result<String, ShareError>) -> Void) {
        var base = syncURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/api/sync") { base = String(base.dropLast("/api/sync".count)) }
        guard !base.isEmpty else { completion(.failure("请先在设置里填写同步服务端地址")); return }
        guard !items.isEmpty else { completion(.failure("该标签下没有可分享的未完成待办")); return }
        guard let url = URL(string: base + "/api/share") else { completion(.failure("服务端地址无效")); return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = TagSharePayload(kind: "tag", tag: tag, tasks: items.map { Self.shareSnapshot($0) }, expiresInDays: 7)
        do { request.httpBody = try JSONEncoder().encode(payload) }
        catch { completion(.failure("无法生成分享内容")); return }
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(ShareError(message: "无法连接服务器：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200..<300).contains(code) {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(ShareError(message: detail ?? "服务端返回 \(code)")))
                    return
                }
                guard let data, let answer = try? JSONDecoder().decode(ShareAnswer.self, from: data) else {
                    completion(.failure("服务器返回内容无法识别")); return
                }
                completion(.success(base + (answer.path ?? "/share/" + answer.token)))
            }
        }.resume()
    }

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
                self.pullTagRules()
                self.pullInbox()
            }
        }.resume()
    }

    private func settingsBaseURL() -> String? {
        var base = syncURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/api/sync") { base = String(base.dropLast("/api/sync".count)) }
        if base.hasSuffix("/api/settings") { base = String(base.dropLast("/api/settings".count)) }
        return base.isEmpty ? nil : base
    }

    /// 拉取当前用户的最新自动标签规则（/api/settings）。
    private func pullTagRules() {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, let base = settingsBaseURL(),
              var comps = URLComponents(string: base + "/api/settings") else { return }
        comps.queryItems = [URLQueryItem(name: "user", value: user)]
        guard let url = comps.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let r = response as? HTTPURLResponse,
                  (200..<300).contains(r.statusCode), let data,
                  let answer = try? JSONDecoder().decode(TagSettingsAnswer.self, from: data) else { return }
            DispatchQueue.main.async { self.onRemoteTagRules?(answer.tagRules, answer.updatedAt) }
        }.resume()
    }

    /// 把本地规则推送给服务端。服务端按 updatedAt 决定是否采用，并返回当前权威规则。
    func pushTagRules(_ rules: [TagRule], updatedAt: Double) {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, let base = settingsBaseURL(),
              let url = URL(string: base + "/api/settings") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do { request.httpBody = try JSONEncoder().encode(TagSettingsPayload(user: user, tagRules: rules, updatedAt: updatedAt)) }
        catch { return }
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let r = response as? HTTPURLResponse,
                  (200..<300).contains(r.statusCode), let data,
                  let answer = try? JSONDecoder().decode(TagSettingsAnswer.self, from: data) else { return }
            DispatchQueue.main.async { self.onRemoteTagRules?(answer.tagRules, answer.updatedAt) }
        }.resume()
    }

    func shareWebURL(for token: String) -> URL? {
        guard let base = settingsBaseURL(), let enc = token.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: base + "/share/" + enc)
    }

    private func pullInbox() {
        loadInbox { [weak self] result in
            if case .success(let items) = result { self?.onRemoteInbox?(items) }
        }
    }

    /// 读取当前用户的分享收件箱。返回未过期、未导入的分享摘要。
    func loadInbox(completion: @escaping (Result<[InboxItem], ShareError>) -> Void) {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, let base = settingsBaseURL(),
              var comps = URLComponents(string: base + "/api/inbox") else {
            completion(.failure("请先配置同步服务端")); return
        }
        comps.queryItems = [URLQueryItem(name: "user", value: user)]
        guard let url = comps.url else { completion(.failure("服务端地址无效")); return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(ShareError(message: "无法连接服务器：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200..<300).contains(code) {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(ShareError(message: detail ?? "服务端返回 \(code)")))
                    return
                }
                guard let data, let answer = try? JSONDecoder().decode(InboxAnswer.self, from: data) else {
                    completion(.failure("服务器返回内容无法识别")); return
                }
                completion(.success(answer.inbox))
            }
        }.resume()
    }

    /// 把一个已生成的只读分享 token 直接投递给其他 QuickTodo 用户名。Bool 表示对方收件箱是否已有同一分享。
    func deliverShare(token: String, to recipient: String, completion: @escaping (Result<Bool, ShareError>) -> Void) {
        let from = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let to = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !from.isEmpty else { completion(.failure("请先填写同步用户名")); return }
        guard !to.isEmpty else { completion(.failure("请输入对方用户名")); return }
        guard let base = settingsBaseURL(), let url = URL(string: base + "/api/share/deliver") else {
            completion(.failure("服务端地址无效")); return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"; request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do { request.httpBody = try JSONEncoder().encode(ShareDeliverPayload(from: from, to: to, token: token)) }
        catch { completion(.failure("无法生成发送数据")); return }
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(ShareError(message: "无法连接服务器：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200..<300).contains(code) {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(ShareError(message: detail ?? "服务端返回 \(code)")))
                    return
                }
                guard let data, let answer = try? JSONDecoder().decode(ShareDeliverAnswer.self, from: data) else {
                    completion(.failure("服务器返回内容无法识别")); return
                }
                completion(.success(answer.already ?? false))
            }
        }.resume()
    }

    /// 从收件箱移除一条分享（导入后或忽略时）。
    func dismissInbox(_ id: String, completion: @escaping (Result<[InboxItem], ShareError>) -> Void) {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, let base = settingsBaseURL(), let url = URL(string: base + "/api/inbox/dismiss") else {
            completion(.failure("请先配置同步服务端")); return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"; request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do { request.httpBody = try JSONEncoder().encode(InboxDismissPayload(user: user, id: id)) }
        catch { completion(.failure("无法生成请求")); return }
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(ShareError(message: "无法连接服务器：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200..<300).contains(code) {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(ShareError(message: detail ?? "服务端返回 \(code)")))
                    return
                }
                guard let data, let answer = try? JSONDecoder().decode(InboxDismissAnswer.self, from: data) else {
                    completion(.failure("服务器返回内容无法识别")); return
                }
                completion(.success(answer.inbox ?? []))
            }
        }.resume()
    }

}