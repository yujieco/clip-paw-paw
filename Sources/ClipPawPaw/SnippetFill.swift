import SwiftUI
import AppKit

/// 解析片段中的 `{{占位符}}` / `{{占位符:默认值}}`
enum PlaceholderParser {
    struct Field: Identifiable, Equatable {
        var name: String
        var defaultValue: String
        var id: String { name }
    }

    private static let regex = try! NSRegularExpression(pattern: #"\{\{\s*([^{}:]+?)\s*(?::\s*([^{}]*?))?\s*\}\}"#)

    static func fields(in body: String) -> [Field] {
        var seen = Set<String>()
        var result: [Field] = []
        let ns = body as NSString
        for match in regex.matches(in: body, options: [], range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let defaultValue = match.range(at: 2).location == NSNotFound ? "" : ns.substring(with: match.range(at: 2))
            if !name.isEmpty, !seen.contains(name) {
                seen.insert(name)
                result.append(Field(name: name, defaultValue: defaultValue))
            }
        }
        return result
    }

    static func render(_ body: String, values: [String: String]) -> String {
        let ns = body as NSString
        let matches = regex.matches(in: body, options: [], range: NSRange(location: 0, length: ns.length))
        var output = ""
        var last = 0
        for match in matches {
            output += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let name = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let defaultValue = match.range(at: 2).location == NSNotFound ? "" : ns.substring(with: match.range(at: 2))
            let value = values[name].flatMap { $0.isEmpty ? nil : $0 } ?? defaultValue
            output += value
            last = match.range.location + match.range.length
        }
        output += ns.substring(from: last)
        return output
    }
}

final class SnippetFillModel: ObservableObject {
    let snippet: Snippet
    @Published var values: [String: String] = [:]

    init(snippet: Snippet) {
        self.snippet = snippet
        for field in PlaceholderParser.fields(in: snippet.body) {
            values[field.name] = field.defaultValue
        }
    }
}

struct SnippetFillView: View {
    @ObservedObject var model: SnippetFillModel
    let onCancel: () -> Void
    let onPaste: (String) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.snippet.title)
                .font(.system(size: 18, weight: .bold))
            Text(L10n.t("snippet.fillHint"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(PlaceholderParser.fields(in: model.snippet.body)) { field in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(field.name)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField(field.defaultValue, text: Binding(
                                get: { model.values[field.name] ?? "" },
                                set: { model.values[field.name] = $0 }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button(L10n.t("common.cancel"), action: onCancel)
                Button {
                    onPaste(PlaceholderParser.render(model.snippet.body, values: model.values))
                } label: {
                    Text(L10n.t("common.paste"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 30)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 420, height: 320)
        .background(Theme.cardBackground(scheme))
    }
}

final class SnippetFillWindowController {
    let window: NSWindow

    init(snippet: Snippet, onPaste: @escaping (String) -> Void) {
        let model = SnippetFillModel(snippet: snippet)
        let w = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = snippet.title
        w.isReleasedWhenClosed = false
        w.center()
        let view = SnippetFillView(model: model, onCancel: { [weak w] in w?.close() }, onPaste: { [weak w] text in
            w?.close()
            onPaste(text)
        })
        w.contentView = NSHostingView(rootView: view)
        self.window = w
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
