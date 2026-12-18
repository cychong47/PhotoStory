import Foundation
import ImageIO
import CoreImage
import AppKit

enum PhotoExporter {
    static func exportedFilename(originalName: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStr = formatter.string(from: date)

        // Sanitise the original name
        let nameOnly = (originalName as NSString).deletingPathExtension
        let ext = (originalName as NSString).pathExtension
        let sanitised = nameOnly
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_")).inverted)
            .joined()
        let normalised = ext.lowercased() == "jpeg" ? "jpg" : ext.lowercased()
        let filename = "\(dateStr)-\(sanitised)"
        return normalised.isEmpty ? filename : "\(filename).\(normalised)"
    }

    static func markdownImagePath(filename: String, settings: AppSettings) -> String {
        let prefix = settings.imageURLPrefix.hasSuffix("/") ? settings.imageURLPrefix : settings.imageURLPrefix + "/"
        return "\(prefix)\(filename)"
    }

    static func readEXIFDate(from data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return exifDate(from: source)
    }

    // Memory-efficient variant: reads only metadata, not the full image
    static func readEXIFDate(from url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return exifDate(from: source)
    }

    static func readEXIFDate(from props: [String: Any]) -> Date? {
        MetadataIngestionService.exifTimestamp(from: props)?.date
    }

    /// Best available date for any image:
    ///  1. EXIF DateTimeOriginal (camera photos)
    ///  2. PHAsset creationDate via UUID in the exported filename (Photos.app drags, when authorized)
    ///  3. File creation date
    ///  4. Today as last resort
    static func readDate(from url: URL) -> Date {
        if let d = readEXIFDate(from: url) { return d }
        if let d = PhotoLibraryDate.creationDate(forExportedFile: url) { return d }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.creationDate] as? Date) ?? Date()
    }

    private static func exifDate(from source: CGImageSource) -> Date? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else { return nil }
        return readEXIFDate(from: props)
    }

    /// Scans `directory` for JPEG/PNG images whose EXIF orientation is not `.up`,
    /// bakes the correct rotation into the pixel data, and overwrites the file.
    /// Returns the number of files that were actually corrected.
    @discardableResult
    static func fixOrientationInPlace(directory: String,
                                      progress: @escaping (Int, Int) -> Void) -> Int {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: directory)
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return 0 }

        let imageExts = Set(["jpg", "jpeg", "png"])
        var files: [URL] = []
        for case let fileURL as URL in enumerator
            where imageExts.contains(fileURL.pathExtension.lowercased()) {
            files.append(fileURL)
        }

        let total = files.count
        var fixed = 0
        let ciCtx = CIContext(options: [.useSoftwareRenderer: false])

        for (i, fileURL) in files.enumerated() {
            progress(i, total)
            guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                  let rawOrientation = props[kCGImagePropertyOrientation as String] as? UInt32,
                  let orientation = CGImagePropertyOrientation(rawValue: rawOrientation),
                  orientation != .up,
                  let rawCGImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                continue
            }
            let ci = CIImage(cgImage: rawCGImage).oriented(orientation)
            guard let corrected = ciCtx.createCGImage(ci, from: ci.extent) else { continue }
            let uti: CFString = fileURL.pathExtension.lowercased() == "png"
                ? "public.png" as CFString : "public.jpeg" as CFString
            let out = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(out, uti, 1, nil) else { continue }
            CGImageDestinationAddImage(dest, corrected,
                [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { continue }
            guard (try? (out as Data).write(to: fileURL, options: .atomic)) != nil else { continue }
            fixed += 1
        }
        progress(total, total)
        return fixed
    }

    @discardableResult
    static func exportStagedPhotos(photos: [ExportedPhoto], settings: AppSettings) throws -> [URL] {
        let base = URL(fileURLWithPath: settings.staticImagesPath)
        let maxDim = settings.activeProfile?.maxImageDimension
        let strip = settings.activeProfile?.stripEXIF ?? true
        var written: [URL] = []
        for photo in photos where photo.isStaged {
            let subpath = AppSettings.resolveSubpath(settings.staticImagesSubpath, for: photo.exportDate ?? photo.exifDate)
            let destDir = subpath.isEmpty ? base : base.appendingPathComponent(subpath, isDirectory: true)
            try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
            let dest = destDir.appendingPathComponent(photo.filename)
            if try exportMedia(from: photo.localURL, to: dest, maxDimension: maxDim,
                               stripEXIF: strip, isVideo: photo.isVideo, reuseIdentical: true) {
                written.append(dest)
            }
        }
        return written
    }

    enum ExportError: LocalizedError {
        case processing(String)
        case collision(String)

        var errorDescription: String? {
            switch self {
            case .processing(let name):
                return "Could not process \(name) with the selected image settings. The original was not copied."
            case .collision(let name):
                return "An image named \(name) already exists. Rename the source and add it again."
            }
        }
    }

    /// Only newly installed files belong to this save. Never delete reused images on Reset.
    @discardableResult
    static func exportMedia(from source: URL, to destination: URL, maxDimension: Int?,
                            stripEXIF: Bool, isVideo: Bool = false, reuseIdentical: Bool = false) throws -> Bool {
        let fm = FileManager.default
        let temp = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: temp) }
        if !isVideo, stripEXIF || maxDimension != nil {
            if let data = try processedImage(url: source, maxDimension: maxDimension, stripEXIF: stripEXIF) {
                try data.write(to: temp, options: .withoutOverwriting)
            } else {
                try fm.copyItem(at: source, to: temp)
            }
        } else {
            try fm.copyItem(at: source, to: temp)
        }
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: temp.path)
        do {
            try fm.moveItem(at: temp, to: destination)
            return true
        } catch CocoaError.fileWriteFileExists {
            if reuseIdentical && fm.contentsEqual(atPath: temp.path, andPath: destination.path) { return false }
            throw ExportError.collision(destination.lastPathComponent)
        }
    }

    /// Returns a CGImage with EXIF orientation baked into the pixel data.
    /// When images are re-encoded (strip/resize), the orientation tag is lost,
    /// so we must rotate/flip the pixels before writing.
    private static func orientationCorrected(_ cgImage: CGImage, from source: CGImageSource) -> CGImage {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let raw = props[kCGImagePropertyOrientation as String] as? UInt32,
              let orientation = CGImagePropertyOrientation(rawValue: raw),
              orientation != .up else {
            return cgImage
        }
        let ci = CIImage(cgImage: cgImage).oriented(orientation)
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        return ctx.createCGImage(ci, from: ci.extent) ?? cgImage
    }

    /// nil means an unchanged copy is permitted. Processing failures must never bypass privacy settings.
    private static func processedImage(url: URL, maxDimension: Int?, stripEXIF: Bool) throws -> Data? {
        let failure = ExportError.processing(url.lastPathComponent)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw failure }
        let limit = maxDimension ?? max(raw.width, raw.height)
        guard limit > 0 else { throw failure }
        let resize = max(raw.width, raw.height) > limit
        guard resize || stripEXIF else { return nil }
        var image = orientationCorrected(raw, from: source)
        let png = url.pathExtension.lowercased() == "png"
        if resize {
            let scale = CGFloat(limit) / CGFloat(max(image.width, image.height))
            let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
            let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
            let alpha: CGImageAlphaInfo = png ? .premultipliedLast : .noneSkipLast
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: alpha.rawValue) else { throw failure }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let resized = ctx.makeImage() else { throw failure }
            image = resized
        }
        let out = NSMutableData()
        let uti = (png ? "public.png" : "public.jpeg") as CFString
        guard let dest = CGImageDestinationCreateWithData(out, uti, 1, nil) else { throw failure }
        // Encode pixels once, without copying source metadata.
        CGImageDestinationAddImage(dest, image, [
            kCGImageDestinationLossyCompressionQuality: resize ? 0.85 : 0.92,
            kCGImageMetadataShouldExcludeGPS: true,
            kCGImageMetadataShouldExcludeXMP: true
        ] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw failure }
        return out as Data
    }
}
