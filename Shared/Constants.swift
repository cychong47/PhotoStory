// Constants.swift — Shared between main app and Share Extension

enum Constants {
    static let appGroupID = "group.com.photostory.app"
    static let urlScheme = "photostory"
    static let newPostURL = "photostory://new-post"

    enum AppGroup {
        static let pendingDirectory = "pending"
        static let pendingMetadataFilename = "pending.json"
    }

    enum UserDefaultsKeys {
        static let blogProfiles = "blogProfiles"
        static let selectedProfileID = "selectedProfileID"
        static let ocrThumbnailSize = "ocrThumbnailSize"
        static let appTheme = "appTheme"
        static let lastSeenVersion = "lastSeenVersion"
        static let recentPhotoBrowseRanges = "recentPhotoBrowseRanges"
    }
}
