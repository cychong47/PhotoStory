import Foundation

enum IdentityMigration {
    static func perform() {
        let defaults = UserDefaults.standard
        let appGroup = UserDefaults(suiteName: Constants.appGroupID)
        let profilesExist = appGroup?.data(forKey: Constants.UserDefaultsKeys.blogProfiles) != nil
        // A prior launch could set the completion flag before the app-group profile
        // copy succeeded. Retry the profile migration whenever the destination is empty.
        guard !defaults.bool(forKey: "photoStoryIdentityMigrated") || !profilesExist else { return }
        if let old = defaults.persistentDomain(forName: "com.folio.app") { copyDefaults(old, to: defaults) }
        if !profilesExist, let old = legacySharedDefaults(), let appGroup {
            copyDefaults(old, to: appGroup)
            guard appGroup.data(forKey: Constants.UserDefaultsKeys.blogProfiles) != nil else {
                NSLog("[PhotoStory] Legacy profile migration did not populate the app-group settings.")
                return
            }
        }
        let fm = FileManager.default
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let old = support.appendingPathComponent("Photolog/post-drafts.json")
            let target = support.appendingPathComponent("PhotoStory/post-drafts.json")
            if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: target.path) {
                do {
                    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.copyItem(at: old, to: target)
                } catch { NSLog("Photo Story draft migration failed: %@", error.localizedDescription); return }
            }
        }
        if let old = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.com.folio.app"),
           let target = fm.containerURL(forSecurityApplicationGroupIdentifier: Constants.appGroupID) {
            for name in ["pending", "pending.json"] {
                let source = old.appendingPathComponent(name), destination = target.appendingPathComponent(name)
                if fm.fileExists(atPath: source.path), !fm.fileExists(atPath: destination.path) {
                    do { try fm.copyItem(at: source, to: destination) }
                    catch { NSLog("Photo Story pending import migration failed: %@", error.localizedDescription); return }
                }
            }
        }
        defaults.set(true, forKey: "photoStoryIdentityMigrated")
    }

    static func copyDefaults(_ source: [String: Any], to target: UserDefaults) {
        for (key, value) in source where target.object(forKey: key) == nil { target.set(value, forKey: key) }
    }

    static func legacySharedDefaults() -> [String: Any]? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.folio.app/Library/Preferences/group.com.folio.app.plist")
        return legacySharedDefaults(fileURL: url) {
            UserDefaults(suiteName: "group.com.folio.app")?.persistentDomain(forName: "group.com.folio.app")
        }
    }

    static func legacySharedDefaults(fileURL url: URL, fallback: () -> [String: Any]?) -> [String: Any]? {
        if let data = try? Data(contentsOf: url),
           let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           values[Constants.UserDefaultsKeys.blogProfiles] != nil {
            return values
        }
        return fallback()
    }
}
