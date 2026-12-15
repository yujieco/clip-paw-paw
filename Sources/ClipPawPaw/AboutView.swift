import SwiftUI
import AppKit

struct AboutPane: View {
    let store: Store
    let settings: AppSettings

    @State private var showLicenses = false
    @State private var statusMessage: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            statementCard
            guideCard
            privacyCard
            creditsCard
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            if let icon = Assets.appIcon(dark: scheme == .dark) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("about.title"))
                    .font(.system(size: 20, weight: .bold))
                Text(L10n.t("about.subtitle"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Text(L10n.t("about.version"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var statementCard: some View {
        AboutCard(title: nil, body: L10n.t("about.statement"))
    }

    private var guideCard: some View {
        AboutCard(title: L10n.t("about.guideTitle"), body: L10n.t("about.guideBody"))
    }

    private var privacyCard: some View {
        AboutCard(title: L10n.t("about.privacyTitle"), body: L10n.t("about.privacyBody"))
    }

    private var creditsCard: some View {
        AboutCard(title: L10n.t("about.creditsTitle"), body: L10n.t("about.creditsBody"))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("about.thanksBody"))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .italic()
            HStack(spacing: 10) {
                Button(L10n.t("about.diagnostics")) {
                    exportDiagnostics()
                }
                Button(L10n.t("about.licenses")) {
                    showLicenses = true
                }
                Spacer()
                if let statusMessage {
                    Text(statusMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.top, 2)
        .sheet(isPresented: $showLicenses) {
            LicensesSheet()
        }
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "clippawpaw-diagnostics.txt"
        panel.title = L10n.t("about.diagnostics")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = DiagnosticsExporter.build(store: store, settings: settings)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            statusMessage = L10n.t("about.diagnosticsDone")
        } catch {
            statusMessage = L10n.t("about.diagnosticsFail")
        }
    }
}

struct AboutCard: View {
    let title: String?
    let text: String
    @Environment(\.colorScheme) private var scheme

    init(title: String?, body: String) {
        self.title = title
        self.text = body
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 12.8))
                .foregroundStyle(title == nil ? .primary : .secondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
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

struct LicensesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("about.licenses"))
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Button(L10n.t("about.close")) { dismiss() }
            }
            Divider()
            ScrollView {
                Text(L10n.t("about.licensesNote"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(width: 520, height: 300)
    }
}

enum DiagnosticsExporter {
    static func build(store: Store, settings: AppSettings) -> String {
        var lines: [String] = []
        lines.append("ClipPawPaw Diagnostics")
        lines.append("Date: \(ISO8601DateFormatter().string(from: Date()))")
        lines.append("App: 1.0.0, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Database: \(store.database.path)")
        lines.append("Language: \(settings.language)")
        lines.append("Shows menu bar icon: \(settings.showsMenuBarIcon)")
        lines.append("Fetch URL metadata: \(settings.fetchesURLMetadata)")
        lines.append("OCR enabled: \(settings.ocrEnabled)")
        lines.append("Capture screenshots: \(settings.capturesScreenshots)")
        lines.append("Image retention days: \(settings.imageRetentionPeriod)")
        lines.append("Text retention days: \(settings.itemRetentionPeriod)")
        lines.append("Max history items: \(settings.maxHistoryItems)")
        lines.append("Multi-paste separator mode: \(settings.multiPasteSeparatorMode)")
        lines.append("Snippet sync enabled: \(settings.snippetSyncEnabled)")
        let historyCount = (try? store.items(limit: 100000).count) ?? 0
        let pinned = (try? store.pinnedCount()) ?? 0
        let folders = (try? store.folders().count) ?? 0
        let snippets = (try? store.snippets().count) ?? 0
        lines.append("History items: \(historyCount)")
        lines.append("Pinned items: \(pinned)")
        lines.append("Snippet folders: \(folders)")
        lines.append("Snippets: \(snippets)")
        lines.append("History contents are intentionally excluded.")
        return lines.joined(separator: "\n") + "\n"
    }
}
