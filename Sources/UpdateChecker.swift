import Cocoa

/// Zero-dependency GitHub Releases update checker for RightSideDock.
final class UpdateChecker {
    static let shared = UpdateChecker()

    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/ClarkDT/RightSideDock/releases/latest")!
    static let latestReleaseWebURL = URL(string: "https://github.com/ClarkDT/RightSideDock/releases/latest")!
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

    /// Fallback parser for GitHub's `/releases/latest` web redirect URL
    /// (e.g. `https://github.com/ClarkDT/RightSideDock/releases/tag/v1.3.0`),
    /// which is not subject to `api.github.com`'s 60 req/hr unauthenticated IP rate limit.
    static func parseRelease(fromRedirectURL url: URL) -> ReleaseInfo? {
        let components = url.pathComponents
        guard let tagIndex = components.firstIndex(of: "tag"),
              tagIndex + 1 < components.count else {
            return nil
        }
        let rawTag = components[tagIndex + 1]
        let version = normalizedVersion(rawTag)
        guard !version.isEmpty else { return nil }
        let downloadURL = URL(
            string: "https://github.com/ClarkDT/RightSideDock/releases/download/\(rawTag)/RightSideDock-\(rawTag)-macos-arm64.zip"
        ) ?? url
        return ReleaseInfo(
            tagName: rawTag,
            version: version,
            htmlURL: url,
            downloadURL: downloadURL,
            releaseNotes: ""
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
            timeoutInterval: 10
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("RightSideDock/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }

            if error == nil,
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let data,
               let release = Self.parseLatestRelease(from: data) {
                self.finishCheck(
                    currentVersion: currentVersion,
                    release: release,
                    errorMessage: nil,
                    presentingWindow: presentingWindow,
                    onStateChange: onStateChange
                )
                return
            }

            // Fallback to rate-limit-free GitHub web `/releases/latest` redirect
            // (handles shared proxy/VPN 403 rate limits on api.github.com).
            self.checkViaWebRedirect(
                currentVersion: currentVersion,
                primaryError: error,
                primaryStatusCode: (response as? HTTPURLResponse)?.statusCode,
                presentingWindow: presentingWindow,
                onStateChange: onStateChange
            )
        }.resume()
    }

    private func checkViaWebRedirect(
        currentVersion: String,
        primaryError: Error?,
        primaryStatusCode: Int?,
        presentingWindow: NSWindow?,
        onStateChange: ((Bool) -> Void)?
    ) {
        var req = URLRequest(
            url: Self.latestReleaseWebURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 12
        )
        req.httpMethod = "HEAD"
        req.setValue("RightSideDock/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] _, response, error in
            guard let self else { return }
            if error == nil,
               let http = response as? HTTPURLResponse,
               (200...399).contains(http.statusCode),
               let finalURL = http.url,
               let release = Self.parseRelease(fromRedirectURL: finalURL) {
                self.finishCheck(
                    currentVersion: currentVersion,
                    release: release,
                    errorMessage: nil,
                    presentingWindow: presentingWindow,
                    onStateChange: onStateChange
                )
                return
            }

            let msg: String
            if let err = error ?? primaryError {
                msg = err.localizedDescription
            } else if let code = primaryStatusCode {
                msg = tr(
                    "GitHub 服务器返回状态码 \(code)，请稍后重试或直接前往 Releases 页面查看。",
                    "GitHub returned HTTP \(code). Please try again later or open the Releases page."
                )
            } else {
                msg = tr(
                    "无法获取最新版本信息，请前往 GitHub Releases 页面查看。",
                    "Unable to fetch the latest release info. Please check the GitHub Releases page."
                )
            }
            self.finishCheck(
                currentVersion: currentVersion,
                release: nil,
                errorMessage: msg,
                presentingWindow: presentingWindow,
                onStateChange: onStateChange
            )
        }.resume()
    }

    private func finishCheck(
        currentVersion: String,
        release: ReleaseInfo?,
        errorMessage: String?,
        presentingWindow: NSWindow?,
        onStateChange: ((Bool) -> Void)?
    ) {
        DispatchQueue.main.async {
            self.isChecking = false
            onStateChange?(false)

            if let release {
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
            } else {
                self.presentErrorAlert(
                    message: errorMessage ?? tr("检查更新失败。", "Update check failed."),
                    presentingWindow: presentingWindow
                )
            }
        }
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
