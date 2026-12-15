import Foundation

extension Notification.Name {
    /// 界面语言切换后广播，用于刷新 AppKit 层（菜单栏、窗口标题）。
    static let clipPawPawLanguageChanged = Notification.Name("ClipPawPawLanguageChanged")
    /// “在菜单栏显示”开关切换后广播，用于即时显隐状态栏图标。
    static let clipPawPawMenuBarSettingChanged = Notification.Name("ClipPawPawMenuBarSettingChanged")
    /// Finder 文件夹列表变化后广播，面板刷新文件夹胶囊。
    static let clipPawPawFinderFoldersChanged = Notification.Name("ClipPawPawFinderFoldersChanged")
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en

    var id: String { rawValue }

    /// 语言选择器中的固定名称（不随界面语言变化）
    var displayName: String {
        switch self {
        case .system: return "跟随系统 / 跟隨系統"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }
}

/// 标准 i18n 入口：按当前语言加载对应 `.lproj/Localizable.strings`，
/// 内部使用 Foundation 的 `NSLocalizedString(_:tableName:bundle:value:comment:)`。
enum L10n {
    static let languageKey = "appLanguage"
    static let tableName = "Localizable"

    /// 当前语言：App 内选择优先；`system` 时跟随系统首选语言，中文环境优先匹配简/繁。
    static var resolvedLanguage: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: languageKey) ?? AppLanguage.zhHans.rawValue
        switch raw {
        case AppLanguage.zhHans.rawValue: return .zhHans
        case AppLanguage.zhHant.rawValue: return .zhHant
        case AppLanguage.en.rawValue: return .en
        default:
            if let pref = Locale.preferredLanguages.first {
                if pref.hasPrefix("zh-Hant") || pref.contains("-TW") || pref.contains("-HK") || pref.contains("-MO") { return .zhHant }
                if pref.hasPrefix("zh") { return .zhHans }
                if pref.hasPrefix("en") { return .en }
            }
            return .zhHans
        }
    }

    static func localeCode(for language: AppLanguage) -> String {
        switch language {
        case .system: return resolvedLanguage == .en ? "en" : (resolvedLanguage == .zhHant ? "zh-Hant" : "zh-Hans")
        case .zhHans: return "zh-Hans"
        case .zhHant: return "zh-Hant"
        case .en: return "en"
        }
    }

    /// 取得对应语言的本地化 Bundle。
    /// 顺序：App 主包 Contents/Resources/<lang>.lproj（打包后的 .app），
    ///       SwiftPM 资源包 <Package>_<Target>.bundle/<lang>.lproj（`swift run` / 调试），
    ///       最后回退主包。
    static func bundle(for language: AppLanguage) -> Bundle {
        let code = localeCode(for: language)
        for base in [Bundle.main, Bundle.module] {
            if let path = base.path(forResource: code, ofType: "lproj"), let localized = Bundle(path: path) {
                return localized
            }
        }
        return Bundle.main
    }

    /// 本地化字符串。键不存在时返回 key 本身（与 NSLocalizedString 行为一致）。
    static func t(_ key: String) -> String {
        NSLocalizedString(key, tableName: tableName, bundle: bundle(for: resolvedLanguage), value: key, comment: "")
    }

    static func tf(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), arguments: args)
    }
}
