import Foundation

enum MediaStaging {
    /// Reserve names by copying, so concurrent imports can't replace another draft's source.
    static func stage(_ source: URL, named name: String, in directory: URL, move: Bool = false) throws -> URL {
        let fm = FileManager.default
        let initial = directory.appendingPathComponent(name)
        var target = initial
        var suffix = 1
        while true {
            if move && source.standardizedFileURL == target.standardizedFileURL { return source }
            do {
                if move { try fm.moveItem(at: source, to: target) }
                else { try fm.copyItem(at: source, to: target) }
                return target
            } catch CocoaError.fileWriteFileExists {
                suffix += 1
                let stem = initial.deletingPathExtension().lastPathComponent
                let ext = initial.pathExtension.isEmpty ? "" : "." + initial.pathExtension
                target = directory.appendingPathComponent("\(stem)-\(suffix)\(ext)")
            }
        }
    }
}
