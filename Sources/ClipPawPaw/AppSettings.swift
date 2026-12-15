import Foundation

/// 应用偏好设置。
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    enum Keys {
        static let capturesScreenshots = "capturesScreenshots"
        static let fetchesURLMetadata = "fetchesURLMetadata"
        static let selectionEditTrigger = "selectionEditTrigger"
        static let screenTextCaptureSound = "screenTextCaptureSound"
        static let showsMenuBarIcon = "showsMenuBarIcon"
        static let multiPasteSeparatorMode = "multiPasteSeparatorMode"
        static let multiPasteSeparatorCustomText = "multiPasteSeparatorCustomText"
        static let multiPasteSeparatorWrapsNewlines = "multiPasteSeparatorWrapsNewlines"
        static let multiPasteTrimsWhitespace = "multiPasteTrimsWhitespace"
        static let snippetSyncEnabled = "snippetSyncEnabled"
        static let imageRetentionPeriod = "imageRetentionPeriod"
        static let itemRetentionPeriod = "itemRetentionPeriod"
        static let maxHistoryItems = "maxHistoryItems"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let multilinePreviewSpaceHintsRemaining = "multilinePreviewSpaceHintsRemaining"
        static let selectionEditHotKey = "selectionEditHotKey"
        static let screenTextHotKey = "screenTextHotKey"
        static let editorReturnHotKey = "editorReturnHotKey"
        static let allowConcealed = "allowConcealed"
        static let ocrEnabled = "ocrEnabled"
        static let appearance = "appearance"
        static let language = "appLanguage"
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            Keys.capturesScreenshots: true,
            Keys.fetchesURLMetadata: true,
            Keys.selectionEditTrigger: "doubleCopy",
            Keys.screenTextCaptureSound: true,
            Keys.showsMenuBarIcon: true,
            Keys.multiPasteSeparatorMode: "newline",
            Keys.multiPasteSeparatorCustomText: "",
            Keys.multiPasteSeparatorWrapsNewlines: false,
            Keys.multiPasteTrimsWhitespace: false,
            Keys.snippetSyncEnabled: false,
            Keys.imageRetentionPeriod: 30,
            Keys.itemRetentionPeriod: 0,
            Keys.maxHistoryItems: 500,
            Keys.hasCompletedOnboarding: false,
            Keys.multilinePreviewSpaceHintsRemaining: 3,
            Keys.allowConcealed: true,
            Keys.ocrEnabled: true,
            Keys.appearance: "system",
            Keys.language: AppLanguage.zhHans.rawValue
        ])
    }

    init() { registerDefaults() }

    var capturesScreenshots: Bool {
        get { defaults.bool(forKey: Keys.capturesScreenshots) }
        set { defaults.set(newValue, forKey: Keys.capturesScreenshots); objectWillChange.send() }
    }

    var fetchesURLMetadata: Bool {
        get { defaults.bool(forKey: Keys.fetchesURLMetadata) }
        set { defaults.set(newValue, forKey: Keys.fetchesURLMetadata); objectWillChange.send() }
    }

    var showsMenuBarIcon: Bool {
        get { defaults.bool(forKey: Keys.showsMenuBarIcon) }
        set { defaults.set(newValue, forKey: Keys.showsMenuBarIcon); objectWillChange.send() }
    }

    var screenTextCaptureSound: Bool {
        get { defaults.bool(forKey: Keys.screenTextCaptureSound) }
        set { defaults.set(newValue, forKey: Keys.screenTextCaptureSound); objectWillChange.send() }
    }

    var snippetSyncEnabled: Bool {
        get { defaults.bool(forKey: Keys.snippetSyncEnabled) }
        set { defaults.set(newValue, forKey: Keys.snippetSyncEnabled); objectWillChange.send() }
    }

    var imageRetentionPeriod: Int {
        get { defaults.integer(forKey: Keys.imageRetentionPeriod) }
        set { defaults.set(newValue, forKey: Keys.imageRetentionPeriod); objectWillChange.send() }
    }

    var itemRetentionPeriod: Int {
        get { defaults.integer(forKey: Keys.itemRetentionPeriod) }
        set { defaults.set(newValue, forKey: Keys.itemRetentionPeriod); objectWillChange.send() }
    }

    var maxHistoryItems: Int {
        get { defaults.integer(forKey: Keys.maxHistoryItems) }
        set { defaults.set(newValue, forKey: Keys.maxHistoryItems); objectWillChange.send() }
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Keys.hasCompletedOnboarding) }
        set { defaults.set(newValue, forKey: Keys.hasCompletedOnboarding); objectWillChange.send() }
    }

    var multilinePreviewSpaceHintsRemaining: Int {
        get { defaults.integer(forKey: Keys.multilinePreviewSpaceHintsRemaining) }
        set { defaults.set(newValue, forKey: Keys.multilinePreviewSpaceHintsRemaining) }
    }

    var allowConcealed: Bool {
        get { defaults.bool(forKey: Keys.allowConcealed) }
        set { defaults.set(newValue, forKey: Keys.allowConcealed); objectWillChange.send() }
    }

    var ocrEnabled: Bool {
        get { defaults.bool(forKey: Keys.ocrEnabled) }
        set { defaults.set(newValue, forKey: Keys.ocrEnabled); objectWillChange.send() }
    }

    var multiPasteSeparatorMode: String {
        get { defaults.string(forKey: Keys.multiPasteSeparatorMode) ?? "newline" }
        set { defaults.set(newValue, forKey: Keys.multiPasteSeparatorMode); objectWillChange.send() }
    }

    var multiPasteSeparatorCustomText: String {
        get { defaults.string(forKey: Keys.multiPasteSeparatorCustomText) ?? "" }
        set { defaults.set(newValue, forKey: Keys.multiPasteSeparatorCustomText); objectWillChange.send() }
    }

    var multiPasteSeparatorWrapsNewlines: Bool {
        get { defaults.bool(forKey: Keys.multiPasteSeparatorWrapsNewlines) }
        set { defaults.set(newValue, forKey: Keys.multiPasteSeparatorWrapsNewlines); objectWillChange.send() }
    }

    var multiPasteTrimsWhitespace: Bool {
        get { defaults.bool(forKey: Keys.multiPasteTrimsWhitespace) }
        set { defaults.set(newValue, forKey: Keys.multiPasteTrimsWhitespace); objectWillChange.send() }
    }

    var appearance: String {
        get { defaults.string(forKey: Keys.appearance) ?? "system" }
        set { defaults.set(newValue, forKey: Keys.appearance); objectWillChange.send() }
    }

    /// 界面语言：system / zh-Hans / zh-Hant / en；对应 `L10n.resolvedLanguage`
    var language: String {
        get { defaults.string(forKey: Keys.language) ?? AppLanguage.zhHans.rawValue }
        set { defaults.set(newValue, forKey: Keys.language); objectWillChange.send() }
    }

    func resetAll() {
        for key in [
            Keys.capturesScreenshots, Keys.fetchesURLMetadata, Keys.selectionEditTrigger,
            Keys.screenTextCaptureSound, Keys.showsMenuBarIcon, Keys.multiPasteSeparatorMode,
            Keys.multiPasteSeparatorCustomText, Keys.multiPasteSeparatorWrapsNewlines,
            Keys.multiPasteTrimsWhitespace, Keys.snippetSyncEnabled, Keys.imageRetentionPeriod,
            Keys.itemRetentionPeriod, Keys.maxHistoryItems, Keys.allowConcealed, Keys.ocrEnabled,
            Keys.appearance, Keys.language
        ] {
            defaults.removeObject(forKey: key)
        }
        registerDefaults()
        objectWillChange.send()
    }
}
