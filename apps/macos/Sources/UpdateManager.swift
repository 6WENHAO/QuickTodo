import Foundation
import CryptoKit

enum AppVersion {
    static let fallback = "1.6.0"
    static var current: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? fallback
    }
    static var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "11"
    }
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
    private static func parts(_ value: String) -> [Int] {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: ".").prefix(3).map { Int($0) ?? 0 }
    }
}

struct UpdateInfo: Decodable {
    let version: String
    let url: String
    let sha256: String?
    let notes: String?
}

enum UpdateError: Error, LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

final class UpdateManager {
    static let shared = UpdateManager()
    private init() {}

    private(set) var isChecking = false
    private(set) var isDownloading = false

    static func normalizedBase(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/api/sync") { base = String(base.dropLast("/api/sync".count)) }
        return base
    }

    func check(baseURL: String, completion: @escaping (Result<UpdateInfo, UpdateError>) -> Void) {
        guard !isChecking else { completion(.failure(.message("正在检查更新，请稍候"))); return }
        let base = Self.normalizedBase(baseURL)
        guard !base.isEmpty, let url = URL(string: base + "/api/update") else { completion(.failure(.message("尚未配置同步服务端地址"))); return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        isChecking = true
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false
                if let error { completion(.failure(.message("无法连接更新服务：\(error.localizedDescription)"))); return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(code) else {
                    let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["error"] as? String
                    completion(.failure(.message(detail ?? "更新服务返回 \(code)"))); return
                }
                guard let data, let info = try? JSONDecoder().decode(UpdateInfo.self, from: data), !info.version.isEmpty else {
                    completion(.failure(.message("更新信息无法识别"))); return
                }
                completion(.success(info))
            }
        }.resume()
    }

    /// 下载更新 zip，校验哈希、Bundle ID、版本号和代码签名，返回已解压的新 QuickTodo.app。
    func download(_ info: UpdateInfo, baseURL: String, completion: @escaping (Result<URL, UpdateError>) -> Void) {
        guard !isDownloading else { completion(.failure(.message("已经在下载更新，请稍候"))); return }
        let base = Self.normalizedBase(baseURL)
        var url: URL?
        if let absolute = URL(string: info.url), absolute.scheme != nil { url = absolute }
        else if !base.isEmpty { url = URL(string: info.url, relativeTo: URL(string: base + "/"))?.absoluteURL }
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { completion(.failure(.message("更新下载地址无效"))); return }
        isDownloading = true
        URLSession.shared.downloadTask(with: url) { [weak self] temp, response, error in
            DispatchQueue.main.async { guard let self else { return }; self.isDownloading = false }
            if let error { DispatchQueue.main.async { completion(.failure(.message("下载更新失败：\(error.localizedDescription)"))) }; return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code), let temp else { DispatchQueue.main.async { completion(.failure(.message("下载更新失败：服务器返回 \(code)"))) }; return }
            do { let app = try Self.prepareDownloaded(temp, info: info); DispatchQueue.main.async { completion(.success(app)) } }
            catch let e as UpdateError { DispatchQueue.main.async { completion(.failure(e)) } }
            catch { DispatchQueue.main.async { completion(.failure(.message("更新包处理失败：\(error.localizedDescription)"))) } }
        }.resume()
    }

    private static func prepareDownloaded(_ temp: URL, info: UpdateInfo) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("QuickTodoUpdate-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        let zip = work.appendingPathComponent("update.zip")
        try fm.moveItem(at: temp, to: zip)
        if let expected = info.sha256, !expected.isEmpty {
            let got = try sha256(zip)
            guard got.lowercased() == expected.lowercased() else { throw UpdateError.message("更新包校验失败（SHA-256 不一致）") }
        }
        let extract = work.appendingPathComponent("extract", isDirectory: true)
        try fm.createDirectory(at: extract, withIntermediateDirectories: true)
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, extract.path]) == 0 else { throw UpdateError.message("无法解压更新包") }
        let app = extract.appendingPathComponent("QuickTodo.app")
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: app.path, isDirectory: &isDir), isDir.boolValue,
              let bundle = Bundle(path: app.path), bundle.bundleIdentifier == "local.quicktodo",
              let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
              version == info.version else { throw UpdateError.message("更新包内容不正确") }
        guard run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path]) == 0 else { throw UpdateError.message("更新包签名校验失败") }
        return app
    }

    private static func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus } catch { return -1 }
    }

    /// 生成退出 App 后由辅助 shell 执行的安装脚本：替换原 .app，去隔离标记并重新打开。
    static func makeInstallScript(destination: URL, newApp: URL, pid: Int32) -> String {
        let q: (String) -> String = { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let dest = q(destination.path), new = q(newApp.path), work = q(newApp.deletingLastPathComponent().path)
        return """
        #!/bin/sh
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        DEST=\(dest)
        NEW=\(new)
        WORK=\(work)
        OLD="${DEST}.old"
        rm -rf "$OLD"
        if mv "$DEST" "$OLD"; then
          if mv "$NEW" "$DEST"; then
            rm -rf "$OLD"
            xattr -dr com.apple.quarantine "$DEST" >/dev/null 2>&1 || true
            open "$DEST"
          else
            mv "$OLD" "$DEST" 2>/dev/null || true
          fi
        fi
        rm -rf "$WORK"
        """
    }
}