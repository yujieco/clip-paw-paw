import SwiftUI
import AppKit

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, history, statistics, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L10n.t("settings.general")
        case .history: return L10n.t("settings.history")
        case .statistics: return L10n.t("settings.statistics")
        case .about: return L10n.t("settings.about")
        }
    }

    var iconName: String {
        switch self {
        case .general: return "settings"
        case .history: return "history"
        case .statistics: return "chart"
        case .about: return "question"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let store: Store

    @State private var section: SettingsSection = .general
    @State private var topApps: [Store.AppStat] = []
    @State private var dailyStats: [Store.DailyStat] = []
    @State private var confirmReset = false
    @State private var indexStatus: String?
    @State private var finderPaths: [String] = []
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 196)
            Divider().opacity(0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(section.title)
                        .font(.system(size: 22, weight: .bold))
                    content
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 700, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            finderPaths = (UserDefaults.standard.array(forKey: "finderFolderPaths") as? [String]) ?? []
            NotificationCenter.default.post(name: .clipPawPawLanguageChanged, object: nil)
        }
        .onChange(of: section) { _, newValue in
            if newValue == .statistics { loadStatistics() }
        }
        .onChange(of: settings.language) { _, _ in
            NotificationCenter.default.post(name: .clipPawPawLanguageChanged, object: nil)
        }
        .onChange(of: settings.showsMenuBarIcon) { _, _ in
            NotificationCenter.default.post(name: .clipPawPawMenuBarSettingChanged, object: nil)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if let icon = Assets.appIcon(dark: scheme == .dark) {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 5, x: 0, y: 2)
                }
                Text(L10n.t("app.name"))
                    .font(.system(size: 18, weight: .bold))
                Text(L10n.t("settings.windowTitle"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 24)
            .padding(.bottom, 18)

            VStack(spacing: 3) {
                ForEach(SettingsSection.allCases) { item in
                    let active = section == item
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 9) {
                            BrandIcon(name: item.iconName, size: 16, color: active ? Theme.accent : .secondary)
                            Text(item.title)
                                .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? Theme.accent : Color.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(active ? Theme.accentSoft : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            Text(L10n.t("about.version"))
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(scheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.025))
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .general: generalContent
        case .history: historyContent
        case .statistics: statisticsContent
        case .about: AboutPane(store: store, settings: settings)
        }
    }

    private var generalContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                SettingsRow {
                    Text(L10n.t("settings.language"))
                    Spacer()
                    Picker("", selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }
            }

            SettingsGroup {
                VStack(alignment: .leading, spacing: 0) {
                    if finderPaths.isEmpty {
                        SettingsRow {
                            Text(L10n.t("settings.noFinderFolders"))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    } else {
                        ForEach(finderPaths, id: \.self) { path in
                            SettingsRow {
                                BrandIcon(name: "folder", size: 13, color: .secondary)
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                Spacer()
                                Button {
                                    removeFinderFolder(path)
                                } label: {
                                    BrandIcon(name: "x", size: 11, color: .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            SettingsDivider()
                        }
                    }
                    SettingsRow {
                        Button {
                            addFinderFolder()
                        } label: {
                            HStack(spacing: 6) {
                                BrandIcon(name: "folder-plus", size: 13, color: Theme.accent)
                                Text(L10n.t("settings.addFinderFolder"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                }
            }

            SettingsGroup {
                SettingsToggleRow(title: L10n.t("settings.showMenuBar"), isOn: $settings.showsMenuBarIcon)
                SettingsDivider()
                SettingsToggleRow(title: L10n.t("settings.urlMetadata"), isOn: $settings.fetchesURLMetadata)
                SettingsDivider()
                SettingsToggleRow(title: L10n.t("settings.saveSensitive"), isOn: $settings.allowConcealed)
                SettingsDivider()
                SettingsToggleRow(title: L10n.t("settings.ocr"), isOn: $settings.ocrEnabled)
                SettingsDivider()
                SettingsToggleRow(title: L10n.t("settings.captureSound"), isOn: $settings.screenTextCaptureSound)
            }

            SettingsGroup {
                SettingsRow {
                    Text(L10n.t("settings.separator"))
                    Spacer()
                    Picker("", selection: $settings.multiPasteSeparatorMode) {
                        Text(L10n.t("settings.sepNewline")).tag("newline")
                        Text(L10n.t("settings.sepBlankLine")).tag("blankLine")
                        Text(L10n.t("settings.sepCustom")).tag("custom")
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                SettingsDivider()
                SettingsRow {
                    Text(L10n.t("settings.customSeparator"))
                    Spacer()
                    TextField("", text: $settings.multiPasteSeparatorCustomText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 170)
                        .disabled(settings.multiPasteSeparatorMode != "custom")
                }
                SettingsDivider()
                SettingsToggleRow(title: L10n.t("settings.wrapSeparator"), isOn: $settings.multiPasteSeparatorWrapsNewlines)
                SettingsDivider()
                SettingsToggleRow(title: L10n.t("settings.trimWhitespace"), isOn: $settings.multiPasteTrimsWhitespace)
            }
        }
    }

    private func addFinderFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, !finderPaths.contains(url.path) {
            finderPaths.append(url.path)
            saveFinderFolders()
        }
    }

    private func removeFinderFolder(_ path: String) {
        finderPaths.removeAll { $0 == path }
        saveFinderFolders()
    }

    private func saveFinderFolders() {
        UserDefaults.standard.set(finderPaths, forKey: "finderFolderPaths")
        NotificationCenter.default.post(name: .clipPawPawFinderFoldersChanged, object: nil)
    }

    private var historyContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                SettingsRow {
                    Text(L10n.tf("settings.imageRetention", settings.imageRetentionPeriod))
                    Spacer()
                    Stepper("", value: $settings.imageRetentionPeriod, in: 0...3650)
                        .labelsHidden()
                }
                SettingsDivider()
                SettingsRow {
                    Text(L10n.tf("settings.textRetention", settings.itemRetentionPeriod))
                    Spacer()
                    Stepper("", value: $settings.itemRetentionPeriod, in: 0...3650)
                        .labelsHidden()
                }
                SettingsDivider()
                SettingsRow {
                    Text(L10n.tf("settings.maxItems", settings.maxHistoryItems))
                    Spacer()
                    Stepper("", value: $settings.maxHistoryItems, in: 50...10000, step: 50)
                        .labelsHidden()
                }
            }

            Text(L10n.t("settings.pinnedNote"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button(L10n.t("settings.applyNow")) {
                    try? store.purgeExpired(
                        itemRetentionDays: settings.itemRetentionPeriod,
                        imageRetentionDays: settings.imageRetentionPeriod,
                        maxItems: settings.maxHistoryItems
                    )
                }
                Button(L10n.t("settings.resetAll")) {
                    confirmReset = true
                }
                Button(L10n.t("settings.rebuildIndex")) {
                    if let count = try? store.rebuildSearchIndex() {
                        indexStatus = L10n.tf("settings.rebuildIndexDone", count)
                    }
                }
                if let indexStatus {
                    Text(indexStatus)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .confirmationDialog(L10n.t("settings.resetTitle"), isPresented: $confirmReset) {
            Button(L10n.t("settings.resetButton"), role: .destructive) { settings.resetAll() }
            Button(L10n.t("common.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.t("settings.resetMessage"))
        }
    }

    private func loadStatistics() {
        topApps = (try? store.topApps()) ?? []
        dailyStats = (try? store.dailyStats(days: 7)) ?? []
    }

    private var statisticsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("settings.weeklyActivity"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    DailyBarChart(stats: dailyStats)
                }
                .padding(14)
            }
            SettingsGroup {
                if topApps.isEmpty {
                    SettingsRow {
                        Text(L10n.t("settings.noActivity")).foregroundStyle(.secondary)
                        Spacer()
                    }
                } else {
                    ForEach(Array(topApps.enumerated()), id: \.element.id) { index, stat in
                        if index > 0 { SettingsDivider() }
                        SettingsRow {
                            Text(stat.name)
                            Spacer()
                            Text("\(stat.count)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button(L10n.t("settings.resetStats")) {
                try? store.resetStats()
                topApps = []
                dailyStats = (try? store.dailyStats(days: 7)) ?? []
            }
        }
        .onAppear { loadStatistics() }
    }
}

struct DailyBarChart: View {
    let stats: [Store.DailyStat]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let maxValue = max(stats.map(\.count).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(stats) { stat in
                VStack(spacing: 4) {
                    Text("\(stat.count)")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.accent.opacity(0.78))
                        .frame(height: max(4, CGFloat(stat.count) / CGFloat(maxValue) * 96))
                    Text(dayLabel(stat.day))
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 128)
    }

    private func dayLabel(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count == 3 else { return day }
        return "\(parts[1])/\(parts[2])"
    }
}

// MARK: - 设置分组控件

struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.black.opacity(scheme == .dark ? 0.25 : 0.05), lineWidth: 1)
        )
    }
}

struct SettingsRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: 8) {
            content()
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14)
        .frame(minHeight: 38)
    }
}

struct SettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        SettingsRow {
            Text(title)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 14)
    }
}

final class SettingsWindowController {
    let window: NSWindow
    init(store: Store, settings: AppSettings) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 520),
                         styleMask: [.titled, .closable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = L10n.t("settings.windowTitle")
        w.isReleasedWhenClosed = false
        w.center()
        w.contentView = NSHostingView(rootView: SettingsView(settings: settings, store: store))
        self.window = w
    }
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
