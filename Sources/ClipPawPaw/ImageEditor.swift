import SwiftUI
import AppKit
import CoreGraphics

enum AnnotationTool: String, CaseIterable, Identifiable {
    case crop, rectangle, ellipse, arrow, line, mosaic, text

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .crop: return "crop"
        case .rectangle: return "annotation-rectangle"
        case .ellipse: return "annotation-ellipse"
        case .arrow: return "annotation-arrow"
        case .line: return "annotation-line"
        case .mosaic: return "annotation-mosaic"
        case .text: return "annotation-text"
        }
    }

    var titleKey: String {
        switch self {
        case .crop: return "editor.crop"
        case .rectangle: return "editor.rectangle"
        case .ellipse: return "editor.ellipse"
        case .arrow: return "editor.arrow"
        case .line: return "editor.line"
        case .mosaic: return "editor.mosaic"
        case .text: return "editor.text"
        }
    }
}

struct AnnotationOp: Identifiable {
    let id = UUID()
    var tool: AnnotationTool
    var start: CGPoint
    var end: CGPoint
    var color: NSColor
    var lineWidth: CGFloat
    var text: String? = nil
    var fontSize: CGFloat = 30
}

enum ImageRenderer {
    static func render(base: CGImage, ops: [AnnotationOp]) -> CGImage {
        let w = base.width, h = base.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return base }

        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(base, in: rect)

        func cgPoint(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x, y: CGFloat(h) - p.y)
        }

        for op in ops {
            ctx.saveGState()
            switch op.tool {
            case .rectangle:
                let p1 = cgPoint(op.start), p2 = cgPoint(op.end)
                let r = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                ctx.setStrokeColor(op.color.cgColor)
                ctx.setLineWidth(op.lineWidth)
                ctx.stroke(r)
            case .ellipse:
                let p1 = cgPoint(op.start), p2 = cgPoint(op.end)
                let r = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                ctx.setStrokeColor(op.color.cgColor)
                ctx.setLineWidth(op.lineWidth)
                ctx.strokeEllipse(in: r)
            case .line:
                ctx.setStrokeColor(op.color.cgColor)
                ctx.setLineWidth(op.lineWidth)
                ctx.setLineCap(.round)
                ctx.move(to: cgPoint(op.start))
                ctx.addLine(to: cgPoint(op.end))
                ctx.strokePath()
            case .arrow:
                drawArrow(ctx: ctx, from: cgPoint(op.start), to: cgPoint(op.end), color: op.color, lineWidth: op.lineWidth)
            case .mosaic:
                drawMosaic(ctx: ctx, base: base, imageHeight: h, start: op.start, end: op.end)
            case .text:
                let text = op.text ?? ""
                if !text.isEmpty {
                    let font = NSFont.systemFont(ofSize: op.fontSize, weight: .bold)
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: op.color
                    ]
                    let attr = NSAttributedString(string: text, attributes: attrs)
                    let drawPoint = cgPoint(op.start)
                    ctx.saveGState()
                    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = nsCtx
                    attr.draw(at: CGPoint(x: drawPoint.x, y: drawPoint.y - op.fontSize))
                    NSGraphicsContext.restoreGraphicsState()
                    ctx.restoreGState()
                }
            case .crop:
                break
            }
            ctx.restoreGState()
        }
        return ctx.makeImage() ?? base
    }

    private static func drawArrow(ctx: CGContext, from: CGPoint, to: CGPoint, color: NSColor, lineWidth: CGFloat) {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = sqrt(dx * dx + dy * dy)
        guard length > 1 else { return }
        let angle = atan2(dy, dx)
        let headLength = max(14, lineWidth * 4)
        let headAngle: CGFloat = .pi / 7

        let p1 = CGPoint(x: to.x - headLength * cos(angle - headAngle), y: to.y - headLength * sin(angle - headAngle))
        let p2 = CGPoint(x: to.x - headLength * cos(angle + headAngle), y: to.y - headLength * sin(angle + headAngle))

        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.move(to: from)
        ctx.addLine(to: CGPoint(x: to.x - headLength * 0.6 * cos(angle), y: to.y - headLength * 0.6 * sin(angle)))
        ctx.strokePath()

        ctx.move(to: to)
        ctx.addLine(to: p1)
        ctx.addLine(to: p2)
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawMosaic(ctx: CGContext, base: CGImage, imageHeight h: Int, start: CGPoint, end: CGPoint) {
        let x = min(start.x, end.x), y = min(start.y, end.y)
        let w = abs(end.x - start.x), hh = abs(end.y - start.y)
        guard w > 2, hh > 2 else { return }
        let regionRect = CGRect(x: x, y: CGFloat(h) - y - hh, width: w, height: hh).integral
        guard let region = base.cropping(to: regionRect) else { return }
        let block: CGFloat = 14
        let smallW = max(1, Int(regionRect.width / block))
        let smallH = max(1, Int(regionRect.height / block))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let small = CGContext(data: nil, width: smallW, height: smallH, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .medium
        small.draw(region, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
        guard let pixelated = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.draw(pixelated, in: regionRect)
        ctx.restoreGState()
    }

    static func crop(base: CGImage, topLeftStart: CGPoint, topLeftEnd: CGPoint) -> CGImage? {
        let x = min(topLeftStart.x, topLeftEnd.x)
        let y = min(topLeftStart.y, topLeftEnd.y)
        let w = abs(topLeftEnd.x - topLeftStart.x)
        let hgt = abs(topLeftEnd.y - topLeftStart.y)
        guard w > 4, hgt > 4 else { return nil }
        let rect = CGRect(x: x, y: CGFloat(base.height) - y - hgt, width: w, height: hgt).integral
        return base.cropping(to: rect)
    }
}

final class ImageEditorModel: ObservableObject {
    @Published var baseImage: CGImage
    @Published var ops: [AnnotationOp] = []
    @Published var tool: AnnotationTool = .rectangle
    @Published var color: NSColor = NSColor(calibratedRed: 0.92, green: 0.30, blue: 0.26, alpha: 1)
    @Published var lineWidth: CGFloat = 4
    @Published var textInput: String = ""
    @Published var cropStart: CGPoint?
    @Published var cropEnd: CGPoint?
    @Published var rendered: CGImage

    init(baseImage: CGImage) {
        self.baseImage = baseImage
        self.rendered = baseImage
    }

    func rerender() {
        rendered = ImageRenderer.render(base: baseImage, ops: ops)
    }

    func addOp(_ op: AnnotationOp) {
        ops.append(op)
        rerender()
    }

    func undo() {
        guard !ops.isEmpty else { return }
        ops.removeLast()
        rerender()
    }

    func clearOps() {
        ops.removeAll()
        rerender()
    }

    func applyCrop() {
        guard let s = cropStart, let e = cropEnd,
              let cropped = ImageRenderer.crop(base: baseImage, topLeftStart: s, topLeftEnd: e) else { return }
        baseImage = cropped
        ops.removeAll()
        cropStart = nil
        cropEnd = nil
        rerender()
    }
}

struct ImageEditorView: View {
    @ObservedObject var model: ImageEditorModel
    let onCancel: () -> Void
    let onCopyAndClose: (CGImage) -> Void
    @Environment(\.colorScheme) private var scheme

    @State private var draftStart: CGPoint?
    @State private var draftEnd: CGPoint?

    private let palette: [NSColor] = [
        NSColor(calibratedRed: 0.92, green: 0.30, blue: 0.26, alpha: 1),
        NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.16, alpha: 1),
        NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.18, alpha: 1),
        NSColor(calibratedRed: 0.20, green: 0.72, blue: 0.42, alpha: 1),
        NSColor(calibratedRed: 0.18, green: 0.48, blue: 0.96, alpha: 1),
        NSColor.white,
        NSColor.black
    ]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().opacity(0.4)
            canvas
            Divider().opacity(0.4)
            footer
        }
        .frame(minWidth: 820, minHeight: 620)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            ForEach(AnnotationTool.allCases) { tool in
                let active = model.tool == tool
                Button {
                    model.tool = tool
                } label: {
                    BrandIcon(name: tool.iconName, size: 17, color: active ? .white : .secondary)
                        .frame(width: 34, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(active ? Theme.accent : Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help(L10n.t(tool.titleKey))
            }
            Divider().frame(height: 22).padding(.horizontal, 2)
            ForEach(Array(palette.enumerated()), id: \.offset) { _, color in
                let selected = color == model.color
                Button {
                    model.color = color
                } label: {
                    Circle()
                        .fill(Color(nsColor: color))
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(selected ? Theme.accent : Color.black.opacity(0.15), lineWidth: selected ? 2 : 1))
                }
                .buttonStyle(.plain)
            }
            Slider(value: $model.lineWidth, in: 1...16, step: 1)
                .frame(width: 80)
                .controlSize(.small)
            if model.tool == .text {
                TextField(L10n.t("editor.textPlaceholder"), text: $model.textInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
            }
            Spacer()
            if model.tool == .crop && model.cropStart != nil {
                Button(L10n.t("editor.applyCrop")) { model.applyCrop() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
            }
            Button { model.undo() } label: {
                BrandIcon(name: "turn-back", size: 15, color: model.ops.isEmpty ? Color.secondary.opacity(0.4) : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(model.ops.isEmpty)
            .help(L10n.t("editor.undo"))

            Button { model.clearOps() } label: {
                BrandIcon(name: "trash", size: 14, color: model.ops.isEmpty ? Color.secondary.opacity(0.4) : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(model.ops.isEmpty)
            .help(L10n.t("editor.clear"))
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private var canvas: some View {
        GeometryReader { geo in
            let imgW = CGFloat(model.baseImage.width)
            let imgH = CGFloat(model.baseImage.height)
            let available = CGSize(width: max(1, geo.size.width - 40), height: max(1, geo.size.height - 40))
            let scale = min(available.width / imgW, available.height / imgH, 1.0)
            let fitW = imgW * scale
            let fitH = imgH * scale
            let display = NSImage(cgImage: model.rendered, size: NSSize(width: imgW, height: imgH))

            ZStack {
                Image(nsImage: display)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: fitW, height: fitH)
                    .overlay(
                        ZStack {
                            if let s = model.cropStart, let e = model.cropEnd, model.tool == .crop {
                                let rect = CGRect(x: min(s.x, e.x) * scale, y: min(s.y, e.y) * scale,
                                                  width: abs(e.x - s.x) * scale, height: abs(e.y - s.y) * scale)
                                Rectangle()
                                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                                    .frame(width: rect.width, height: rect.height)
                                    .position(x: rect.midX, y: rect.midY)
                            }
                            if let s = draftStart, let e = draftEnd, model.tool != .crop {
                                let rect = CGRect(x: min(s.x, e.x) * scale, y: min(s.y, e.y) * scale,
                                                  width: abs(e.x - s.x) * scale, height: abs(e.y - s.y) * scale)
                                Rectangle()
                                    .stroke(Color(nsColor: model.color), lineWidth: 1)
                                    .frame(width: rect.width, height: rect.height)
                                    .position(x: rect.midX, y: rect.midY)
                            }
                        }
                    )
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                let s = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                                let p = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                                if model.tool == .crop {
                                    model.cropStart = s
                                    model.cropEnd = p
                                } else if model.tool == .text {
                                    draftStart = p
                                    draftEnd = p
                                } else {
                                    draftStart = s
                                    draftEnd = p
                                }
                            }
                            .onEnded { value in
                                let s = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                                let p = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                                if model.tool == .crop {
                                    model.cropStart = s
                                    model.cropEnd = p
                                } else if model.tool == .text {
                                    if !model.textInput.isEmpty {
                                        model.addOp(AnnotationOp(tool: .text, start: p, end: p, color: model.color, lineWidth: model.lineWidth, text: model.textInput, fontSize: 30))
                                    }
                                    draftStart = nil
                                    draftEnd = nil
                                } else {
                                    if hypot(p.x - s.x, p.y - s.y) > 3 {
                                        model.addOp(AnnotationOp(tool: model.tool, start: s, end: p, color: model.color, lineWidth: model.lineWidth))
                                    }
                                    draftStart = nil
                                    draftEnd = nil
                                }
                            }
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(scheme == .dark ? Color.black.opacity(0.35) : Color.black.opacity(0.06))
    }

    private var footer: some View {
        HStack {
            Text(L10n.t("editor.hint"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Button(L10n.t("common.cancel"), action: onCancel)
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .frame(height: 30)
            Button {
                onCopyAndClose(model.rendered)
            } label: {
                Text(L10n.t("editor.copyAndClose"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
    }
}

final class ImageEditorWindowController {
    let window: NSWindow

    init(imagePath: String, onCancel: @escaping () -> Void, onCopy: @escaping (CGImage) -> Void) {
        // 交互预览限制到最长边 1600px，降低每次绘制与 OCR 的渲染成本
        guard let original = ImageTools.loadCGImage(path: imagePath) else {
            self.window = NSWindow()
            return
        }
        let working: CGImage
        if max(original.width, original.height) > 1600,
           let url = URL(string: "file://" + imagePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!),
           let down = ImageTools.thumbnailFile(at: url, maxPixel: 1600) {
            working = down
        } else {
            working = original
        }
        let model = ImageEditorModel(baseImage: working)
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        w.title = L10n.t("editor.windowTitle")
        w.isReleasedWhenClosed = false
        w.center()
        let view = ImageEditorView(model: model, onCancel: { [weak w] in
            w?.close()
            onCancel()
        }, onCopyAndClose: { [weak w] image in
            w?.close()
            onCopy(image)
        })
        w.contentView = NSHostingView(rootView: view)
        self.window = w
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
