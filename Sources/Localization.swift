import Foundation

/// User-selectable UI language preference for RightSideDock.
enum AppLanguage: String, Codable, CaseIterable, Equatable {
    case system = "system"
    case zhHans = "zh-Hans"
    case english = "en"

    var segmentTitle: String {
        switch self {
        case .system: return tr("跟随系统", "System")
        case .zhHans: return "中文"
        case .english: return "English"
        }
    }
}

/// Lightweight, zero-dependency, live-switching localization engine.
enum L10n {
    private static let lock = NSLock()
    private static var storedPreference: AppLanguage = .system

    static var preference: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedPreference
        }
        set {
            lock.lock()
            storedPreference = newValue
            lock.unlock()
        }
    }

    static var systemPrefersChinese: Bool {
        guard let primary = Locale.preferredLanguages.first?.lowercased() else { return false }
        return primary.hasPrefix("zh")
    }

    static var isEnglish: Bool {
        switch preference {
        case .english:
            return true
        case .zhHans:
            return false
        case .system:
            return !systemPrefersChinese
        }
    }
}

/// Returns `en` when RightSideDock's active UI language is English, otherwise `zh`.
@inline(__always)
func tr(_ zh: String, _ en: String) -> String {
    L10n.isEnglish ? en : zh
}
