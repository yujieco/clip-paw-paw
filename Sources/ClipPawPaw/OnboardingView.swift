import SwiftUI
import AppKit

struct OnboardingView: View {
    @ObservedObject var settings: AppSettings
    let onFinish: () -> Void

    @State private var page = 0
    @Environment(\.colorScheme) private var scheme

    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch page {
                case 0: welcomePage
                case 1: historyPage
                default: snippetPage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 40)
            .padding(.top, 34)

            HStack(spacing: 10) {
                if page > 0 {
                    Button(L10n.t("onboarding.back")) { withAnimation(.easeInOut(duration: 0.18)) { page -= 1 } }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.chipBackground(scheme)))
                        .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        Circle()
                            .fill(index == page ? Theme.accent : Color.primary.opacity(0.18))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                Button {
                    if page < pageCount - 1 {
                        withAnimation(.easeInOut(duration: 0.18)) { page += 1 }
                    } else {
                        settings.hasCompletedOnboarding = true
                        onFinish()
                    }
                } label: {
                    Text(page < pageCount - 1 ? L10n.t("onboarding.next") : L10n.t("onboarding.start"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 30)
            .padding(.bottom, 24)
        }
        .frame(width: 600, height: 470)
        .background(
            ZStack {
                VisualEffectBackground()
                Theme.cardBackground(scheme)
            }
        )
    }

    private var welcomePage: some View {
        VStack(spacing: 14) {
            if let icon = Assets.appIcon(dark: scheme == .dark) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 10, x: 0, y: 5)
            } else {
                Image(systemName: "pawprint.fill").font(.system(size: 56)).foregroundStyle(Theme.accent)
            }
            Text(L10n.t("onboarding.title"))
                .font(.system(size: 24, weight: .bold))
            Text(L10n.t("onboarding.body"))
                .font(.system(size: 13.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 420)
            Image(systemName: "tray.full.fill")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent.opacity(0.85))
        }
    }

    private var historyPage: some View {
        VStack(spacing: 16) {
            // 模仿原始主面板的示意图
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    miniChip(L10n.t("common.all"), active: true)
                    miniChip(L10n.t("kind.text"), active: false)
                    miniChip(L10n.t("kind.url"), active: false)
                    miniChip(L10n.t("kind.image"), active: false)
                    Spacer()
                }
                miniRow(icon: "text", title: L10n.t("onboarding.demoTitle1"), subtitle: L10n.t("onboarding.demoSub1"), selected: true)
                miniRow(icon: "link", title: "example.com", subtitle: L10n.t("onboarding.demoSub2"), selected: false)
                miniRow(icon: "image", title: L10n.t("onboarding.demoTitle3"), subtitle: L10n.t("onboarding.demoSub3"), selected: false)
            }
            .padding(14)
            .frame(width: 420)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.chipBackground(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 4)

            VStack(spacing: 6) {
                Text(L10n.t("onboarding.p2Title"))
                    .font(.system(size: 22, weight: .bold))
                Text(L10n.t("onboarding.p2Body"))
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 430)
            }
        }
    }

    private var snippetPage: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 46))
                .foregroundStyle(Theme.accent)
            Text(L10n.t("onboarding.p3Title"))
                .font(.system(size: 22, weight: .bold))
            Text(L10n.t("onboarding.p3Body"))
                .font(.system(size: 13.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 430)
                .lineSpacing(3)
            VStack(alignment: .leading, spacing: 8) {
                Label(L10n.t("onboarding.f1"), systemImage: "doc.on.clipboard")
                Label(L10n.t("onboarding.f2"), systemImage: "pin")
                Label(L10n.t("onboarding.f3"), systemImage: "square.on.square")
                Label(L10n.t("onboarding.f4"), systemImage: "text.viewfinder")
            }
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
        }
    }

    private func miniChip(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.system(size: 11, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(active ? Theme.accent : Theme.chipBackground(scheme)))
    }

    private func miniRow(icon: String, title: String, subtitle: String, selected: Bool) -> some View {
        HStack(spacing: 9) {
            BrandIcon(name: icon, size: 15, color: .secondary)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.iconTile(scheme)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Theme.rowSelection(scheme) : Color.clear)
        )
    }
}

final class OnboardingWindowController {
    let window: NSWindow
    init(settings: AppSettings) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 470),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = L10n.t("onboarding.windowTitle")
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.center()
        self.window = w
        let view = OnboardingView(settings: settings) { [weak w] in w?.close() }
        w.contentView = NSHostingView(rootView: view)
    }
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
