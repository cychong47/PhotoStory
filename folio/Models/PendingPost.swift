import Foundation

struct ExportedPhoto: Identifiable, Codable, Equatable {
    var id: String { filename }
    let filename: String        // e.g. "2026-03-05-photo.jpg"
    let markdownPath: String    // e.g. "/images/2026-03-05-photo.jpg"
    let localURL: URL           // file URL in App Group /pending/
    let exifDate: Date
    var isVideo: Bool = false
    var exportDate: Date? = nil

    static var stagingDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Photolog/pending", isDirectory: true)
    }

    // Older drafts contain both staging paths and references into live Hugo sites.
    var isStaged: Bool {
        let parent = localURL.deletingLastPathComponent().standardizedFileURL.path
        return parent == Self.stagingDirectory.standardizedFileURL.path ||
            parent == SharedContainerService.pendingDirectoryURL?.standardizedFileURL.path
    }

    func dated(_ date: Date, profile: BlogProfile) -> ExportedPhoto {
        guard isStaged else { return self }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let rest = filename.count > 11 ? String(filename.dropFirst(11)) : filename
        let name = formatter.string(from: date) + "-" + rest
        let path = CurationStore.curationMarkdownImagePath(filename: name, captureDate: date, profile: profile)
        return ExportedPhoto(filename: name, markdownPath: path, localURL: localURL,
                             exifDate: exifDate, isVideo: isVideo, exportDate: date)
    }
}

struct PendingPostMetadata: Codable {
    let photos: [PhotoMetadata]

    struct PhotoMetadata: Codable {
        let filename: String
        let markdownPath: String
        let localPath: String   // relative path inside App Group container
        let exifDate: Date
    }
}

struct PublishedRecord {
    let markdownURL: URL
    let imageURLs: [URL]
    let title: String
}

class PendingPost: ObservableObject {
    @Published var photos: [ExportedPhoto] = []
    @Published var title: String = ""
    @Published var slug: String = ""
    @Published var markdownBody: String = ""
    @Published var categories: [String] = []
    @Published var tags: [String] = []
    @Published var series: String = ""
    @Published var dateOverride: Date? = nil
    @Published var lastPublished: PublishedRecord? = nil
    /// Set when re-editing an existing post; save() will overwrite this URL directly.
    @Published var existingFileURL: URL? = nil
    /// The date shown when an existing post was opened, including a fallback for missing dates.
    var originalPostDate: Date? = nil

    var isEmpty: Bool { photos.isEmpty && title.isEmpty && slug.isEmpty && existingFileURL == nil }

    /// The effective post date: user override if set, otherwise first photo's EXIF date, otherwise today.
    var postDate: Date { dateOverride ?? photos.first?.exifDate ?? Date() }

    func clear() {
        photos = []
        title = ""
        slug = ""
        markdownBody = ""
        categories = []
        tags = []
        series = ""
        dateOverride = nil
        existingFileURL = nil
        originalPostDate = nil
        // lastPublished intentionally preserved so the user can still cancel
    }
}
