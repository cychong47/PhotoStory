import Foundation
import Photos
import Vision
import CoreImage
import ImageIO

struct OCRComparison: Identifiable {
    let id = UUID()
    let filename: String
    let apple: String
    let paddle: String
    let appleSeconds: Double
    let paddleSeconds: Double
}

/// The confirmation applies only to this exact selection.
struct ScreenshotDeletion: Identifiable {
    let id = UUID()
    let identifiers: Set<String>

    init?(selection: Set<String>) {
        guard !selection.isEmpty else { return nil }
        identifiers = selection
    }

    var title: String {
        identifiers.count == 1 ? "Delete 1 screenshot from Photos?" : "Delete \(identifiers.count) screenshots from Photos?"
    }

    func confirm(currentSelection: Set<String>,
                 delete: (Set<String>) async throws -> Void) async throws {
        guard identifiers == currentSelection else {
            throw ScreenshotOCRService.Error.message("The selection changed. Review the screenshots and try again.")
        }
        try await delete(identifiers)
    }
}

enum ScreenshotOCRService {
    static func deleteScreenshots(_ identifiers: Set<String>) async throws {
        guard !identifiers.isEmpty else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            throw Error.message("Allow Photos access in System Settings to delete screenshots.")
        }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(identifiers), options: nil)
        let items = result.objects(at: IndexSet(integersIn: 0..<result.count))
        guard Set(items.map(\.localIdentifier)) == identifiers,
              items.allSatisfy({ $0.mediaType == .image && $0.mediaSubtypes.contains(.photoScreenshot) && $0.canPerform(.delete) }) else {
            throw Error.message("Some screenshots are unavailable or cannot be deleted. Refresh the date range and try again.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(items as NSArray)
        }
    }

    static func addToAlbum(_ items: [PHAsset]) async throws {
        let fetch = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var album: PHAssetCollection?
        fetch.enumerateObjects { item, _, stop in if item.localizedTitle == "OCR" { album = item; stop.pointee = true } }
        if let album {
            try await PHPhotoLibrary.shared().performChanges { PHAssetCollectionChangeRequest(for: album)?.addAssets(items as NSArray) }
        } else {
            try await PHPhotoLibrary.shared().performChanges { PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "OCR").addAssets(items as NSArray) }
        }
    }

    static func imageData(_ asset: PHAsset) async throws -> (Data, CGImagePropertyOrientation) {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, orientation, info in
                if let data { continuation.resume(returning: (data, orientation)) }
                else { continuation.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? Error.message("Screenshot could not be loaded.")) }
            }
        }
    }

    static func apple(data: Data, orientation: CGImagePropertyOrientation) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(data: data, orientation: orientation).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }

    static func paddle(data: Data, orientation: CGImagePropertyOrientation, endpoint: String) async throws -> String {
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { throw Error.message("Configure a valid PaddleOCR service URL in Settings → OCR.") }
        guard let image = CIImage(data: data)?.oriented(orientation),
              let png = CIContext().pngRepresentation(of: image, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()) else {
            throw Error.message("Could not prepare the screenshot for PaddleOCR.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["file": png.base64EncodedString(), "fileType": 1, "visualize": false, "returnMarkdownImages": false])
        let (body, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Error.message("PaddleOCR service returned HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0).")
        }
        return try parse(body)
    }

    static func parse(_ data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Error.message("Invalid PaddleOCR response.") }
        if let code = root["errorCode"] as? Int, code != 0 { throw Error.message(root["errorMsg"] as? String ?? "PaddleOCR failed.") }
        guard let result = root["result"] as? [String: Any], let pages = result["layoutParsingResults"] as? [[String: Any]], !pages.isEmpty else {
            throw Error.message("PaddleOCR response contains no pages.")
        }
        let text = pages.compactMap { ($0["markdown"] as? [String: Any])?["text"] as? String }.joined(separator: "\n\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Error.message("PaddleOCR recognized no text.") }
        return text
    }

    static func compare(_ asset: PHAsset, endpoint: String) async -> OCRComparison {
        let filename = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? asset.localIdentifier
        do {
            let (data, orientation) = try await imageData(asset)
            let startApple = Date()
            let appleResult: String
            do { appleResult = try await apple(data: data, orientation: orientation) }
            catch { appleResult = "Error: \(error.localizedDescription)" }
            let appleTime = Date().timeIntervalSince(startApple)
            let startPaddle = Date()
            let paddleResult: String
            do { paddleResult = try await paddle(data: data, orientation: orientation, endpoint: endpoint) }
            catch { paddleResult = "Error: \(error.localizedDescription)" }
            return OCRComparison(filename: filename, apple: appleResult, paddle: paddleResult, appleSeconds: appleTime, paddleSeconds: Date().timeIntervalSince(startPaddle))
        } catch {
            return OCRComparison(filename: filename, apple: "Error: \(error.localizedDescription)", paddle: "Error: \(error.localizedDescription)", appleSeconds: 0, paddleSeconds: 0)
        }
    }

    enum Error: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
    }
}
