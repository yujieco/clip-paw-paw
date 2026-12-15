import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ImageTools {
    static func cgImage(from image: NSImage) -> CGImage? {
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    static func pngData(from cg: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cg)
        return rep.representation(using: .png, properties: [:])
    }

    static func thumbnail(from cg: CGImage, maxDimension: CGFloat = 320) -> CGImage? {
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = min(1, maxDimension / max(w, h))
        let tw = max(1, Int(w * scale)), th = max(1, Int(h * scale))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return cg
        }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: tw, height: th))
        return ctx.makeImage()
    }

    /// Vision 文本识别（屏幕取字 / 图片 OCR）
    static func recognizeText(in cg: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US", "ja-JP"]
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let joined = lines.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    /// 用 ImageIO 直接降采样生成缩略图，避免完整解码大图。
    static func thumbnailFile(at url: URL, maxPixel: Int = 320) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func loadCGImage(path: String) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func writePNG(_ cg: CGImage, to url: URL) throws -> Int {
        guard let data = pngData(from: cg) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
        return data.count
    }
}

/// 颜色识别：解析 #RRGGBB / rgb(r,g,b) / 命名色，返回规范化标题
enum ColorParsing {
    static func normalize(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count <= 64, !s.contains("\n") else { return nil }
        let hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if (hex.count == 6 || hex.count == 8), hex.allSatisfy({ $0.isHexDigit }) {
            return "#" + hex.uppercased()
        }
        let pattern = #"^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([0-9.]+)\s*)?\)$"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)),
           match.numberOfRanges >= 4,
           let rs = Range(match.range(at: 1), in: s), let gs = Range(match.range(at: 2), in: s), let bs = Range(match.range(at: 3), in: s),
           let r = Int(s[rs]), let g = Int(s[gs]), let b = Int(s[bs]),
           (0...255).contains(r), (0...255).contains(g), (0...255).contains(b) {
            var out = String(format: "#%02X%02X%02X", r, g, b)
            if match.numberOfRanges >= 5, let as_ = Range(match.range(at: 4), in: s), let a = Double(s[as_]) {
                out += String(format: "%02X", max(0, min(255, Int(a * 255))))
            }
            return out
        }
        return nil
    }
}

/// 链接元数据与站点图标抓取。
/// 全程异步链式请求，不在 URLSession 回调线程上等待，并限制响应体大小。
final class URLMetadataFetcher {
    private let faviconsDirectory: URL
    private let session: URLSession
    private let maxHTMLBytes = 1_500_000
    private let maxIconBytes = 512 * 1024

    init(faviconsDirectory: URL) {
        self.faviconsDirectory = faviconsDirectory
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: config)
    }

    func fetch(urlString: String, completion: @escaping (_ title: String?, _ description: String?, _ faviconPath: String?) -> Void) {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            completion(nil, nil, nil); return
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { [weak self] data, response, _ in
            guard let self, let data, data.count <= self.maxHTMLBytes,
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                completion(nil, nil, nil); return
            }
            let title = URLMetadataParser.firstMatch(in: html, pattern: #"<title[^>]*>(.*?)</title>"#)
                .map { URLMetadataParser.decodeEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let desc = URLMetadataParser.metaContent(in: html, key: "description")
                ?? URLMetadataParser.metaContent(in: html, key: "og:description")
            let cleanedTitle = (title?.isEmpty ?? true) ? nil : title
            let cleanedDesc = (desc?.isEmpty ?? true) ? nil : desc
            guard let iconURL = URLMetadataParser.faviconURL(in: html, base: url) else {
                completion(cleanedTitle, cleanedDesc, nil)
                return
            }
            self.downloadFavicon(from: iconURL) { path in
                completion(cleanedTitle, cleanedDesc, path)
            }
        }.resume()
    }

    private func downloadFavicon(from url: URL, completion: @escaping (String?) -> Void) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0)", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { [weak self] data, _, _ in
            guard let self, let data, !data.isEmpty, data.count <= self.maxIconBytes else {
                completion(nil); return
            }
            let host = url.host ?? "icon"
            let file = self.faviconsDirectory.appendingPathComponent("\(abs(host.hashValue)).png")
            if let image = NSImage(data: data) {
                let resized = NSImage(size: NSSize(width: 32, height: 32))
                resized.lockFocus()
                image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
                resized.unlockFocus()
                var rect = NSRect(x: 0, y: 0, width: 32, height: 32)
                if let cg = resized.cgImage(forProposedRect: &rect, context: nil, hints: nil),
                   let png = ImageTools.pngData(from: cg) {
                    try? png.write(to: file, options: .atomic)
                    completion(file.path)
                    return
                }
            } else if (try? data.write(to: file, options: .atomic)) != nil {
                completion(file.path)
                return
            }
            completion(nil)
        }.resume()
    }
}

/// 轻量图片缓存：避免列表滚动与详情切换时重复从磁盘解码图片。
enum ImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        return c
    }()

    static func image(path: String) -> NSImage? {
        let key = path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func clear() { cache.removeAllObjects() }
}

enum URLMetadataParser {
    static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        if let regex = try? NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]{1,6});"#) {
            let matches = regex.matches(in: out, options: [], range: NSRange(out.startIndex..., in: out)).reversed()
            for m in matches {
                guard let full = Range(m.range, in: out),
                      let flagR = Range(m.range(at: 1), in: out),
                      let valR = Range(m.range(at: 2), in: out) else { continue }
                let radix = out[flagR].isEmpty ? 10 : 16
                if let code = UInt32(out[valR], radix: radix), let scalar = UnicodeScalar(code) {
                    out.replaceSubrange(full, with: String(scalar))
                }
            }
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }

    static func metaContent(in html: String, key: String) -> String? {
        let pattern = #"<meta\b[^>]*?(?:name|property)\s*=\s*["']\#(key)["'][^>]*?content\s*=\s*["']([^"']*)["']"#
        if let value = firstMatch(in: html, pattern: pattern) { return decodeEntities(value) }
        let reversed = #"<meta\b[^>]*?content\s*=\s*["']([^"']*)["'][^>]*?(?:name|property)\s*=\s*["']\#(key)["']"#
        if let value = firstMatch(in: html, pattern: reversed) { return decodeEntities(value) }
        return nil
    }

    static func faviconURL(in html: String, base: URL) -> URL? {
        let pattern = #"<link\b[^>]*?rel\s*=\s*["'](?:shortcut )?(?:icon|apple-touch-icon)["'][^>]*?href\s*=\s*["']([^"']+)["']"#
        if let href = firstMatch(in: html, pattern: pattern), let url = URL(string: href, relativeTo: base) {
            return url.absoluteURL
        }
        return URL(string: "/favicon.ico", relativeTo: base)?.absoluteURL
    }
}
