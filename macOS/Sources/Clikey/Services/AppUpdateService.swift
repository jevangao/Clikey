import AppKit
import CryptoKit
import Foundation

// MARK: - 语义化版本模型

/// 语义化版本号（支持 `v1.2.0`、`1.2.0-beta.1`、`1.2` 等格式）
struct SemanticVersion: Comparable, Equatable, Hashable, Sendable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: [String]

    var description: String {
        let base = "\(major).\(minor).\(patch)"
        return prerelease.isEmpty ? base : "\(base)-\(prerelease.joined(separator: "."))"
    }

    init(major: Int, minor: Int, patch: Int, prerelease: [String] = []) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        self.prerelease = prerelease
    }

    init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        // 忽略 +build 元数据
        if let plusIdx = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIdx])
        }
        guard !trimmed.isEmpty else { return nil }

        let preParts = trimmed.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreStr = String(preParts[0])
        let preIdentifiers: [String] = preParts.count > 1
            ? String(preParts[1]).split(separator: ".").map(String.init)
            : []

        let nums = coreStr.split(separator: ".").map(String.init)
        guard (2...3).contains(nums.count),
              let maj = Int(nums[0]), maj >= 0,
              let min = Int(nums[1]), min >= 0 else {
            return nil
        }
        let pat: Int
        if nums.count == 3 {
            guard let p = Int(nums[2]), p >= 0 else { return nil }
            pat = p
        } else {
            pat = 0
        }

        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = preIdentifiers
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // 正式版永远高于同号预发布版
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = min(lhs.prerelease.count, rhs.prerelease.count)
        for idx in 0..<count {
            let a = lhs.prerelease[idx]
            let b = rhs.prerelease[idx]
            if a == b { continue }
            if let na = Int(a), let nb = Int(b) {
                return na < nb
            }
            if Int(a) != nil { return true }
            if Int(b) != nil { return false }
            return a < b
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

// MARK: - GitHub Release 模型与纯函数解析器

struct GitHubReleaseAsset: Equatable, Sendable {
    let name: String
    let downloadURL: URL
    let size: Int64
}

struct AppReleaseInfo: Equatable, Sendable {
    let tagName: String
    let version: SemanticVersion
    let title: String
    let notes: String
    let releasePageURL: URL
    let publishedAt: Date?
    let macOSAsset: GitHubReleaseAsset?
    let sha256Asset: GitHubReleaseAsset?

    /// 供界面展示的精简更新说明（去掉过多空行并控制长度）
    var conciseNotes: String {
        let lines = notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if lines.isEmpty {
            return "点击查看 GitHub 发布页了解详细更新内容。"
        }
        let preview = lines.prefix(6).joined(separator: "\n")
        return lines.count > 6 ? preview + "\n..." : preview
    }
}

enum AppUpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String, checkedAt: Date)
    case available(AppReleaseInfo)
    case downloading(AppReleaseInfo, progress: Double)
    case verifying(AppReleaseInfo)
    case installing(AppReleaseInfo)
    case manualInstallRequired(AppReleaseInfo, message: String)
    case failed(message: String)

    var availableRelease: AppReleaseInfo? {
        switch self {
        case .available(let info),
             .downloading(let info, _),
             .verifying(let info),
             .installing(let info),
             .manualInstallRequired(let info, _):
            return info
        default:
            return nil
        }
    }

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }
}

enum AppUpdateError: LocalizedError, Sendable {
    case noReleasePublished
    case invalidResponse
    case rateLimited
    case networkFailure(String)
    case missingMacOSAsset
    case untrustedDownloadURL
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noReleasePublished:
            return "GitHub 仓库尚未发布正式 Release 版本。"
        case .invalidResponse:
            return "无法解析 GitHub Release 响应数据。"
        case .rateLimited:
            return "GitHub API 访问频率暂时受限，请稍后再试或直接打开发布页。"
        case .networkFailure(let detail):
            return "网络请求失败：\(detail)"
        case .missingMacOSAsset:
            return "该版本暂未附带 macOS 安装包（Clikey-macOS-universal.zip），请前往发布页查看。"
        case .untrustedDownloadURL:
            return "更新包下载地址未通过 HTTPS 域名安全校验，已中止下载。"
        case .checksumMismatch:
            return "安装包 SHA-256 校验失败，文件可能已损坏，已中止安装。"
        case .extractionFailed(let detail):
            return "解压更新包失败：\(detail)"
        }
    }
}

/// 纯函数解析与校验工具（便于单元测试完全覆盖，不依赖真实网络）
enum UpdateReleaseParser {
    static let repoOwner = "jevangao"
    static let repoName = "Clikey"
    static let fallbackVersion = "1.2.0"

    static var latestReleaseAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest")!
    }

    static var releasesPageURL: URL {
        URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases")!
    }

    private struct RawAsset: Decodable {
        let name: String
        let browser_download_url: String
        let size: Int64?
    }

    private struct RawRelease: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let published_at: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [RawAsset]?
    }

    /// 校验下载地址是否为受信的 GitHub HTTPS 域名
    static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host == "api.github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    /// 解析 GitHub `/releases/latest` JSON 并匹配 macOS Universal ZIP 与 SHA-256 文件
    static func parseGitHubRelease(from data: Data) throws -> AppReleaseInfo {
        let raw: RawRelease
        do {
            raw = try JSONDecoder().decode(RawRelease.self, from: data)
        } catch {
            throw AppUpdateError.invalidResponse
        }

        if raw.draft == true || raw.prerelease == true {
            throw AppUpdateError.noReleasePublished
        }

        guard let version = SemanticVersion(parsing: raw.tag_name),
              let pageURL = URL(string: raw.html_url),
              isTrustedDownloadURL(pageURL) else {
            throw AppUpdateError.invalidResponse
        }

        let assets: [GitHubReleaseAsset] = (raw.assets ?? []).compactMap { item in
            guard let url = URL(string: item.browser_download_url),
                  isTrustedDownloadURL(url) else {
                return nil
            }
            return GitHubReleaseAsset(
                name: item.name,
                downloadURL: url,
                size: item.size ?? 0
            )
        }

        // 优先精确匹配 Clikey-macOS-universal.zip，其次匹配含 macos 的 .zip
        let macAsset = assets.first(where: { $0.name.caseInsensitiveCompare("Clikey-macOS-universal.zip") == .orderedSame })
            ?? assets.first(where: {
                let lower = $0.name.lowercased()
                return lower.hasSuffix(".zip") && lower.contains("macos")
            })
            ?? assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })

        let shaAsset: GitHubReleaseAsset?
        if let macAsset {
            let expectedShaName = macAsset.name + ".sha256"
            shaAsset = assets.first(where: { $0.name.caseInsensitiveCompare(expectedShaName) == .orderedSame })
        } else {
            shaAsset = nil
        }

        let publishedDate: Date? = raw.published_at.flatMap { str in
            let iso = ISO8601DateFormatter()
            return iso.date(from: str)
        }

        let cleanTitle = (raw.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? "Clikey \(raw.tag_name)"

        return AppReleaseInfo(
            tagName: raw.tag_name,
            version: version,
            title: cleanTitle,
            notes: raw.body ?? "",
            releasePageURL: pageURL,
            publishedAt: publishedDate,
            macOSAsset: macAsset,
            sha256Asset: shaAsset
        )
    }

    /// 从 `.sha256` 文本内容中提取 64 位小写十六进制摘要
    static func parseSHA256Text(_ text: String) -> String? {
        let tokens = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
        guard let first = tokens.first else { return nil }
        let hex = String(first).lowercased()
        guard hex.count == 64,
              hex.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else {
            return nil
        }
        return hex
    }

    /// 流式计算文件 SHA-256 十六进制字符串（低内存占用）
    static func computeFileSHA256(at fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 256 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 对 POSIX shell 单引号安全转义
    static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}

// MARK: - macOS 原生自动更新服务

final class AppUpdateService: Sendable {
    let currentVersionString: String
    let currentVersion: SemanticVersion

    init(bundle: Bundle = .main) {
        let short = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (short?.isEmpty == false ? short! : UpdateReleaseParser.fallbackVersion)
        self.currentVersionString = resolved
        self.currentVersion = SemanticVersion(parsing: resolved) ?? SemanticVersion(major: 1, minor: 2, patch: 0)
    }

    /// 仅向 GitHub Releases API 发送只读 GET 请求查询最新版本（绝不上传任何用户数据）
    func checkLatestRelease() async throws -> AppReleaseInfo? {
        var request = URLRequest(url: UpdateReleaseParser.latestReleaseAPIURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Clikey/\(currentVersionString) (macOS)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AppUpdateError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }
        if http.statusCode == 404 {
            throw AppUpdateError.noReleasePublished
        }
        if http.statusCode == 403 || http.statusCode == 429 {
            throw AppUpdateError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw AppUpdateError.networkFailure("HTTP \(http.statusCode)")
        }

        let release = try UpdateReleaseParser.parseGitHubRelease(from: data)
        return release.version > currentVersion ? release : nil
    }

    enum InstallOutcome: Sendable {
        case willRestartNow
        case manualInstallReady(extractedAppURL: URL, reason: String)
    }

    /// 下载、校验 SHA-256、解压并在可写 `.app` 环境下安全原地替换重启
    func downloadAndInstall(
        release: AppReleaseInfo,
        onProgress: @escaping @Sendable (Double) -> Void,
        onStageChanged: @escaping @Sendable (String) -> Void,
        onBeforeTerminate: @escaping @MainActor () -> Void
    ) async throws -> InstallOutcome {
        guard let asset = release.macOSAsset else {
            throw AppUpdateError.missingMacOSAsset
        }
        guard UpdateReleaseParser.isTrustedDownloadURL(asset.downloadURL) else {
            throw AppUpdateError.untrustedDownloadURL
        }

        let fm = FileManager.default
        let workDir = fm.temporaryDirectory
            .appendingPathComponent("ClikeyUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        let zipURL = workDir.appendingPathComponent(asset.name)
        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)

        // 1. 流式下载安装包并节流回调进度
        try await downloadFile(from: asset.downloadURL, expectedSize: asset.size, to: zipURL, onProgress: onProgress)

        // 2. 若发布页附带 .sha256，执行严格完整性校验
        onStageChanged("verifying")
        if let shaAsset = release.sha256Asset {
            let expectedHash = try await fetchExpectedSHA256(from: shaAsset.downloadURL)
            let actualHash = try UpdateReleaseParser.computeFileSHA256(at: zipURL)
            if actualHash != expectedHash {
                try? fm.removeItem(at: workDir)
                throw AppUpdateError.checksumMismatch(expected: expectedHash, actual: actualHash)
            }
        }

        // 3. 使用 macOS 原生 ditto 解压保留权限与资源分叉
        onStageChanged("installing")
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let dittoResult = try runSubprocess("/usr/bin/ditto", arguments: ["-x", "-k", zipURL.path, extractDir.path])
        guard dittoResult.exitCode == 0 else {
            try? fm.removeItem(at: workDir)
            throw AppUpdateError.extractionFailed(dittoResult.stderr.isEmpty ? "ditto 退出码 \(dittoResult.exitCode)" : dittoResult.stderr)
        }

        guard let extractedAppURL = locateAppBundle(in: extractDir) else {
            try? fm.removeItem(at: workDir)
            throw AppUpdateError.extractionFailed("压缩包中未找到 Clikey.app。")
        }

        // 移除隔离属性避免原地重启被 Gatekeeper 拦截
        _ = try? runSubprocess("/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", extractedAppURL.path])

        // 4. 检测是否可原地原子替换当前运行的 .app
        let currentBundleURL = Bundle.main.bundleURL
        let isRunningFromAppBundle = currentBundleURL.pathExtension.lowercased() == "app"
        let parentDir = currentBundleURL.deletingLastPathComponent()
        let isTargetWritable = isRunningFromAppBundle
            && fm.isWritableFile(atPath: parentDir.path)
            && (!fm.fileExists(atPath: currentBundleURL.path) || fm.isWritableFile(atPath: currentBundleURL.path))

        if !isTargetWritable {
            let reason = isRunningFromAppBundle
                ? "当前安装目录无写入权限，已为你打开新版 Clikey.app 所在文件夹，请手动拖入「应用程序」替换。"
                : "当前处于命令行开发运行模式，已为你下载并解压新版 Clikey.app，请手动移入「应用程序」。"
            return .manualInstallReady(extractedAppURL: extractedAppURL, reason: reason)
        }

        // 5. 刷盘落库并启动独立后台替换脚本，随后优雅退出
        await MainActor.run {
            onBeforeTerminate()
        }

        try launchDetachedReplaceScript(
            workDir: workDir,
            newAppURL: extractedAppURL,
            targetAppURL: currentBundleURL,
            pid: ProcessInfo.processInfo.processIdentifier
        )

        return .willRestartNow
    }

    // MARK: - 内部辅助方法

    private func downloadFile(
        from url: URL,
        expectedSize: Int64,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 180
        request.setValue("Clikey/\(currentVersionString) (macOS)", forHTTPHeaderField: "User-Agent")

        let (asyncBytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (asyncBytes, response) = try await URLSession.shared.bytes(for: request)
        } catch {
            throw AppUpdateError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw AppUpdateError.networkFailure("下载失败（HTTP \(code)）")
        }

        let totalBytes = http.expectedContentLength > 0 ? http.expectedContentLength : expectedSize
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(128 * 1024)
        var received: Int64 = 0
        var lastReportedProgress: Double = -1

        do {
            for try await byte in asyncBytes {
                buffer.append(byte)
                if buffer.count >= 64 * 1024 {
                    try handle.write(contentsOf: buffer)
                    received += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    if totalBytes > 0 {
                        let ratio = min(1.0, Double(received) / Double(totalBytes))
                        if ratio - lastReportedProgress >= 0.02 || ratio >= 1.0 {
                            lastReportedProgress = ratio
                            onProgress(ratio)
                        }
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll()
            }
            onProgress(1.0)
        } catch {
            throw AppUpdateError.networkFailure(error.localizedDescription)
        }
    }

    private func fetchExpectedSHA256(from url: URL) async throws -> String {
        guard UpdateReleaseParser.isTrustedDownloadURL(url) else {
            throw AppUpdateError.untrustedDownloadURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Clikey/\(currentVersionString) (macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8),
              let hash = UpdateReleaseParser.parseSHA256Text(text) else {
            throw AppUpdateError.invalidResponse
        }
        return hash
    }

    private func locateAppBundle(in extractDir: URL) -> URL? {
        let direct = extractDir.appendingPathComponent("Clikey.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: direct.appendingPathComponent("Contents/MacOS/Clikey").path) {
            return direct
        }
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: extractDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        return items.first { url in
            url.pathExtension.lowercased() == "app"
                && FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/MacOS").path)
        }
    }

    private func runSubprocess(_ launchPath: String, arguments: [String]) throws -> (exitCode: Int32, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let errStr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (process.terminationStatus, errStr)
    }

    private func launchDetachedReplaceScript(
        workDir: URL,
        newAppURL: URL,
        targetAppURL: URL,
        pid: Int32
    ) throws {
        let backupURL = workDir.appendingPathComponent("Clikey.backup.app", isDirectory: true)
        let scriptURL = workDir.appendingPathComponent("apply_update.sh")

        let qTarget = UpdateReleaseParser.shellSingleQuote(targetAppURL.path)
        let qNew = UpdateReleaseParser.shellSingleQuote(newAppURL.path)
        let qBackup = UpdateReleaseParser.shellSingleQuote(backupURL.path)
        let qWork = UpdateReleaseParser.shellSingleQuote(workDir.path)

        let script = """
        #!/bin/sh
        PID=\(pid)
        TARGET=\(qTarget)
        NEW_APP=\(qNew)
        BACKUP=\(qBackup)
        WORKDIR=\(qWork)

        i=0
        while kill -0 "$PID" 2>/dev/null; do
            sleep 0.25
            i=$((i + 1))
            if [ "$i" -ge 80 ]; then
                break
            fi
        done

        sleep 0.3

        if [ -d "$TARGET" ]; then
            mv "$TARGET" "$BACKUP" || exit 1
        fi

        if mv "$NEW_APP" "$TARGET"; then
            rm -rf "$BACKUP"
            /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
            /usr/bin/open -n "$TARGET"
            rm -rf "$WORKDIR"
        else
            if [ -d "$BACKUP" ]; then
                mv "$BACKUP" "$TARGET"
            fi
            /usr/bin/open -n "$TARGET"
            exit 1
        fi
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = ["-c", "nohup /bin/sh \(UpdateReleaseParser.shellSingleQuote(scriptURL.path)) >/dev/null 2>&1 &"]
        launcher.standardInput = FileHandle.nullDevice
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        try launcher.run()
        launcher.waitUntilExit()
    }
}
