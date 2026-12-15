import Foundation

enum ClipKind: String, CaseIterable, Identifiable {
    case text, url, image, color, file

    var id: String { rawValue }

    var label: String {
        switch self {
        case .text: return L10n.t("kind.text")
        case .url: return L10n.t("kind.url")
        case .image: return L10n.t("kind.image")
        case .color: return L10n.t("kind.color")
        case .file: return L10n.t("kind.file")
        }
    }

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .url: return "link"
        case .image: return "photo"
        case .color: return "paintpalette"
        case .file: return "doc"
        }
    }
}

struct ClipItem: Identifiable, Equatable {
    var id: String
    var rowid: Int64
    var kind: ClipKind
    var contentHash: String
    var title: String
    var customTitle: String?
    var url: String?
    var urlDescription: String?
    var faviconPath: String?
    var imagePath: String?
    var thumbnailPath: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var imageByteCount: Int?
    var sourceAppName: String
    var sourceBundleID: String
    var charCount: Int
    var createdAt: Date
    var lastUsedAt: Date
    var updatedAt: Date
    var pinOrder: Int?
    var generation: Int
    var deletedAt: Date?
    var contentPreview: String?
    var ocrText: String?
    var filePaths: [String]?
    var contentText: String
    var originalText: String?
    var isConcealed: Bool

    var displayTitle: String {
        if let customTitle, !customTitle.isEmpty { return customTitle }
        return title
    }

    var isPinned: Bool { pinOrder != nil }
}

struct SnippetFolder: Identifiable, Equatable {
    var id: String
    var name: String
    var color: String
    var sortOrder: Double
    var createdAt: Date
    var rev: String
    var unknownFields: String?
}

struct Snippet: Identifiable, Equatable {
    var id: String
    var kind: String
    var title: String
    var body: String
    var imageAssetName: String?
    var iconAssetName: String?
    var folderID: String
    var sortOrder: Double
    var createdAt: Date
    var rev: String
    var unknownFields: String?
}

enum SnippetLibraryIOError: Error, LocalizedError {
    case badFormat
    case unsupportedVersion

    var errorDescription: String? {
        switch self {
        case .badFormat: return L10n.t("error.badLibrary")
        case .unsupportedVersion: return L10n.t("error.needNewerVersion")
        }
    }
}
