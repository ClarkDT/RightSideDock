import Cocoa

/// Zero-dependency GitHub Releases update checker for RightSideDock.
final class UpdateChecker {
    static let shared = UpdateChecker()

    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/ClarkDT/RightSideDock/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/ClarkDT/RightSideDock/releases")!

    struct ReleaseInfo: Equatable {
        let tagName: String
        let version: String
        let htmlURL: URL
        let downloadURL: URL
        let releaseNotes: String
    }

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let html_url: String
        let body: String?
        let assets: [Asset]?
    }

    private var isChecking = false

    private init() {}

    static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? appDefaultVersion
    }

    /// Normalizes a version string by trimming whitespace and a leading "v"/"V".
    static func normalizedVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    /// Semver-aware version comparison (`1.3.0` < `1.10.0`, `1.3` == `1.3.0`, `1.3.0-beta.1` < `1.3.0`).
    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func splitVersion(_ raw: String) -> (nums: [Int], prerelease: String?) {
            let clean = normalizedVersion(raw)
            let noBuild = clean.split(separator: "+", maxSplits: 1).first.map(String.init) ?? clean
            let parts = noBuild.split(separator: "-", maxSplits: 1)
            let core = String(parts[0])
            let pre = parts.count > 1 ? String(parts[1]) : nil
            let nums = core.split(separator: ".").map { Int($0) ?? 0 }
            return (nums, pre)
        }

        let a = splitVersion(lhs)
        let b = splitVersion(rhs)
        let maxCount = max(a.nums.count, b.nums.count)
        for i in 0..<maxCount {
            let av = i < a.nums.count ? a.nums[i] : 0
            let bv = i < b.nums.count ? b.nums[i] : 0
            if av < bv { return .orderedAscending }
            if av > bv { return .orderedDescending }
        }

        switch (a.prerelease, b.prerelease) {
        case (nil, nil): return .orderedSame
        case (nil, .some): return .orderedDescending
        case (.some, nil): return .orderedAscending
        case let (.some(ap), .some(bp)):
            return ap.compare(bp, options: .numeric)
        }
    }

    /// Parses a GitHub `/releases/latest` JSON payload into a `ReleaseInfo`.
    static func parseLatestRelease(from data: Data) -> ReleaseInfo? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data),
              let htmlURL = URL(string: payload.html_url) else {
            return nil
        }

        let version = normalizedVersion(payload.tag_name)
        guard !version.isEmpty else { return nil }

        let assets = payload.assets ?? []
        let preferredAsset = assets.first(where: {
            let lower = $0.name.lowercased()
            return (lower.hasSuffix(".zip") || lower.hasSuffix(".dmg")) && lower.contains("arm64")
        }) ?? assets.first(where: {
            let lower = $0.name.lowercased()
            return lower.hasSuffix(".zip") || lower.hasSuffix(".dmg")
        })

        let downloadURL = preferredAsset.flatMap { URL(string: $0.browser_download_url) } ?? htmlURL
        let notes = (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return ReleaseInfo(
            tagName: payload.tag_name,
            version: version,
            htmlURL: htmlURL,
            downloadURL: downloadURL,
            releaseNotes: notes
        )
    }

    func checkForUpdates(presentingWindow: NSWindow? = nil, onStateChange: ((Bool) -> Void)? = nil) {
        guard !isChecking else { return }
        isChecking = true
        onStateChange?(true)

        let currentVersion = Self.currentAppVersion
        var request = URLRequest(
            url: Self.latestReleaseAPIURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 12
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("RightSideDock/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false
                onStateChange?(false)

                if let error {
                    self.presentErrorAlert(
                        message: error.localizedDescription,
                        presentingWindow: presentingWindow
                    )
                    return
                }

                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    let msg = tr(
                        "GitHub 服务器返回状态码 \(http.statusCode)，请稍后重试或直接前往 Releases 页面查看。",
                        "GitHub returned HTTP \(http.statusCode). Please try again later or open the Releases page."
                    )
                    self.presentErrorAlert(message: msg, presentingWindow: presentingWindow)
                    return
                }

                guard let data, let release = Self.parseLatestRelease(from: data) else {
                    let msg = tr(
                        "无法解析最新版本信息，请前往 GitHub Releases 页面查看。",
                        "Unable to parse the latest release info. Please check the GitHub Releases page."
                    )
                    self.presentErrorAlert(message: msg, presentingWindow: presentingWindow)
                    return
                }

                if Self.compareVersions(currentVersion, release.version) == .orderedAscending {
                    self.presentUpdateAvailableAlert(
                        currentVersion: currentVersion,
                        release: release,
                        presentingWindow: presentingWindow
                    )
                } else {
                    self.presentUpToDateAlert(
                        currentVersion: currentVersion,
                        latestVersion: release.version,
                        presentingWindow: presentingWindow
                    )
                }
            }
        }.resume()
    }

    private func presentAlert(
        _ alert: NSAlert,
        presentingWindow: NSWindow?,
        completion: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        if let window = presentingWindow, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            AppFocus.activateForAuxiliaryUI()
            let response = alert.runModal()
            completion(response)
        }
    }

    private func presentUpdateAvailableAlert(
        currentVersion: String,
        release: ReleaseInfo,
        presentingWindow: NSWindow?
    ) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = tr(
            "发现新版本 v\(release.version)",
            "Update Available: v\(release.version)"
        )

        var detail = tr(
            "当前版本：v\(currentVersion)\n最新版本：v\(release.version)",
            "Current version: v\(currentVersion)\nLatest version: v\(release.version)"
        )
        if !release.releaseNotes.isEmpty {
            let excerpt = String(release.releaseNotes.prefix(260))
            let suffix = release.releaseNotes.count > 260 ? "…" : ""
            detail += "\n\n" + excerpt + suffix
        }
        alert.informativeText = detail
        alert.addButton(withTitle: tr("前往下载", "Download"))
        alert.addButton(withTitle: tr("查看发布说明", "Release Notes"))
        alert.addButton(withTitle: tr("稍后", "Later"))

        presentAlert(alert, presentingWindow: presentingWindow) { response in
            switch response {
            case .alertFirstButtonReturn:
                NSWorkspace.shared.open(release.downloadURL)
            case .alertSecondButtonReturn:
                NSWorkspace.shared.open(release.htmlURL)
            default:
                break
            }
        }
    }

    private func presentUpToDateAlert(
        currentVersion: String,
        latestVersion: String,
        presentingWindow: NSWindow?
    ) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = tr("已是最新版本", "You're Up to Date")
        alert.informativeText = tr(
            "RightSideDock v\(currentVersion) 已是当前最新正式版本（最新线上版本 v\(latestVersion)）。",
            "RightSideDock v\(currentVersion) is currently the newest version available (latest release: v\(latestVersion))."
        )
        alert.addButton(withTitle: tr("好", "OK"))
        presentAlert(alert, presentingWindow: presentingWindow) { _ in }
    }

    private func presentErrorAlert(message: String, presentingWindow: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tr("检查更新失败", "Update Check Failed")
        alert.informativeText = message
        alert.addButton(withTitle: tr("打开发布页", "Open Releases"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        presentAlert(alert, presentingWindow: presentingWindow) { response in
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(Self.releasesPageURL)
            }
        }
    }
}
