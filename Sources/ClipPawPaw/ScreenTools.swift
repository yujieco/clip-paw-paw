import AppKit
import CoreGraphics
import ApplicationServices

/// 屏幕能力：区域截图、屏幕取字（Vision OCR）、屏幕取色（NSColorSampler）。
enum ScreenTools {
    private static var activeSampler: NSColorSampler?

    static func captureRegionToClipboard() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-c"]
        try? p.run()
        p.waitUntilExit()
    }

    static func captureText(completion: @escaping (String?) -> Void) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("clippawpaw-screen-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", tmp.path]
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try p.run()
                p.waitUntilExit()
            } catch {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard p.terminationStatus == 0,
                  FileManager.default.fileExists(atPath: tmp.path),
                  let cg = ImageTools.loadCGImage(path: tmp.path),
                  let text = ImageTools.recognizeText(in: cg) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { completion(text) }
        }
    }

    static func pickColor(completion: @escaping (String?) -> Void) {
        let sampler = NSColorSampler()
        activeSampler = sampler
        sampler.show { color in
            activeSampler = nil
            guard let srgb = color?.usingColorSpace(.sRGB) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let hex = String(
                format: "#%02X%02X%02X",
                Int(round(srgb.redComponent * 255)),
                Int(round(srgb.greenComponent * 255)),
                Int(round(srgb.blueComponent * 255))
            )
            DispatchQueue.main.async { completion(hex) }
        }
    }

    static func sendPasteKeystroke() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    static func sendCopyKeystroke() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let cKey: CGKeyCode = 8
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: cKey, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: cKey, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
