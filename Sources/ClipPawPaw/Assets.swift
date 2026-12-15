import SwiftUI
import AppKit

/// 加载应用自带的 ClipPawPawUI.bundle 图标资源。
enum Assets {
    private static let bundleFolder = "ClipPawPawUI.bundle"

    private static let devRoot: URL? = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func resourceRoot() -> URL? {
        var candidates: [URL] = []
        if let main = Bundle.main.resourceURL {
            candidates.append(main.appendingPathComponent(bundleFolder))
        }
        if let module = Bundle.module.resourceURL {
            candidates.append(module.appendingPathComponent(bundleFolder))
        }
        if let dev = devRoot {
            candidates.append(dev.appendingPathComponent("Resources/\(bundleFolder)"))
        }
        for bundle in candidates {
            let resources = bundle.appendingPathComponent("Contents/Resources")
            if FileManager.default.fileExists(atPath: resources.path) { return resources }
        }
        return nil
    }

    private static let root: URL? = resourceRoot()

    static func nsImage(_ relativePath: String) -> NSImage? {
        guard let root else { return nil }
        return NSImage(contentsOf: root.appendingPathComponent(relativePath))
    }

    /// 模板图标：自动适配浅色/深色与前景色
    static func icon(_ name: String) -> NSImage? {
        guard let image = nsImage("Icons/\(name).svg") else { return nil }
        image.isTemplate = true
        return image
    }

    static func image(_ fileName: String) -> NSImage? {
        nsImage("Images/\(fileName)")
    }

    /// 应用图标（Resources/app-icon.png，构建时同时复制到 .app 的 Contents/Resources）
    static func appIcon(dark: Bool) -> NSImage? {
        if let url = Bundle.main.url(forResource: "app-icon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        if let dev = devRoot {
            let url = dev.appendingPathComponent("Resources/app-icon.png")
            if let image = NSImage(contentsOf: url) { return image }
        }
        return nil
    }

}

/// 使用原始 SVG 图标的 SwiftUI 视图
struct BrandIcon: View {
    let name: String
    var size: CGFloat = 16
    var color: Color? = nil

    var body: some View {
        if let img = Assets.icon(name) {
            Image(nsImage: img)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .foregroundStyle(color ?? .primary)
        } else {
            Image(systemName: "circle")
                .font(.system(size: size * 0.8))
                .foregroundStyle(color ?? .primary)
                .frame(width: size, height: size)
        }
    }
}

enum Theme {
    /// 主色
    static let accent = Color(red: 0.184, green: 0.478, blue: 0.965)
    static let accentSoft = Color(red: 0.184, green: 0.478, blue: 0.965).opacity(0.14)

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        if scheme == .dark {
            return Color(red: 0.145, green: 0.157, blue: 0.176).opacity(0.92)
        }
        return Color(red: 0.945, green: 0.965, blue: 0.992).opacity(0.94)
    }

    static func rowSelection(_ scheme: ColorScheme) -> Color {
        if scheme == .dark {
            return Color.white.opacity(0.10)
        }
        return Color(red: 0.855, green: 0.890, blue: 0.930).opacity(0.9)
    }

    static func chipBackground(_ scheme: ColorScheme) -> Color {
        if scheme == .dark {
            return Color.white.opacity(0.10)
        }
        return Color.white.opacity(0.86)
    }

    static func fieldBackground(_ scheme: ColorScheme) -> Color {
        if scheme == .dark {
            return Color.white.opacity(0.08)
        }
        return Color.white.opacity(0.80)
    }

    static func border(_ scheme: ColorScheme) -> Color {
        if scheme == .dark { return Color.white.opacity(0.12) }
        return Color.white.opacity(0.85)
    }

    /// 与原始行图标一致的柔和圆角方块
    static func iconTile(_ scheme: ColorScheme) -> Color {
        if scheme == .dark { return Color.white.opacity(0.08) }
        return Color(red: 0.882, green: 0.910, blue: 0.945).opacity(0.9)
    }
}
