import SwiftUI
import Photos
import Vision
import ImageIO

struct ScreenshotOCRView: View {
    let onBack: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @AppStorage("ocrWindowMonths") private var windowMonths = 1
    @AppStorage("paddleOCRURL") private var paddleURL = "http://127.0.0.1:8080/layout-parsing"
    @State private var endDate = Date()
    @State private var assets: [PHAsset] = []
    @State private var selected: Set<String> = []
    @State private var thumbnailSize: Double = 140
    @State private var model = "Apple Vision"
    @State private var showUnavailable = false
    @State private var busy = false
    @State private var message: String?
    @State private var generation = 0
    @State private var comparisons: [OCRComparison] = []
    @State private var showingComparison = false

    private var startDate: Date {
        Calendar.current.date(byAdding: .month, value: -max(1, min(windowMonths, 12)), to: endDate) ?? endDate
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: onBack) { Label("Back", systemImage: "chevron.left") }.disabled(busy)
                Spacer()
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.disabled(busy)
                Text("\(startDate.formatted(date: .abbreviated, time: .omitted)) – \(endDate.formatted(date: .abbreviated, time: .omitted))")
                Button { move(1) } label: { Image(systemName: "chevron.right") }.disabled(busy)
                Spacer()
                Picker("Model", selection: $model) {
                    Text("Apple Vision (on-device)").tag("Apple Vision")
                    Text("OCR Model").tag("OCR Model")
                }.frame(width: 220)
            }
            HStack {
                Text("\(selected.count) selected · \(assets.count) screenshots")
                Spacer()
                Image(systemName: "minus.magnifyingglass")
                Slider(value: $thumbnailSize, in: 80...240).frame(width: 130)
                Image(systemName: "plus.magnifyingglass")
                Button("Compare Both") { Task { await compare() } }.disabled(selected.isEmpty || busy)
                Button("Convert") { Task { await convert() } }
                    .disabled(selected.isEmpty || busy || model != "Apple Vision")
            }
            if busy { ProgressView() }
            if let message { Text(message).foregroundStyle(.secondary).textSelection(.enabled) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbnailSize), spacing: 10)], spacing: 10) {
                    ForEach(assets, id: \.localIdentifier) { asset in
                        ScreenshotThumbnail(asset: asset, size: thumbnailSize, selected: selected.contains(asset.localIdentifier)) {
                            if !selected.insert(asset.localIdentifier).inserted { selected.remove(asset.localIdentifier) }
                        }.disabled(busy)
                    }
                }.padding(8)
            }
        }
        .padding(20)
        .task { await load() }
        .onChange(of: windowMonths) { _ in Task { await load() } }
        .onChange(of: model) { value in if value == "OCR Model" { showUnavailable = true } }
        .alert("Not implemented yet", isPresented: $showUnavailable) {
            Button("OK") { model = "Apple Vision" }
        } message: { Text("PaddleOCR conversion is not implemented. Use Compare Both to compare it with Apple Vision.") }
        .sheet(isPresented: $showingComparison) {
            VStack(alignment: .leading) {
                HStack { Text("OCR Comparison").font(.title2); Spacer(); Button("Done") { showingComparison = false } }
                ScrollView {
                    ForEach(comparisons) { result in
                        VStack(alignment: .leading) {
                            Text(result.filename).font(.headline)
                            HStack(alignment: .top) {
                                comparisonColumn("Apple Vision", result.apple, result.appleSeconds)
                                comparisonColumn("PaddleOCR-VL", result.paddle, result.paddleSeconds)
                            }
                        }.padding(.vertical, 8)
                    }
                }
            }.padding(20).frame(minWidth: 800, minHeight: 500)
        }
    }

    private func comparisonColumn(_ title: String, _ result: String, _ seconds: Double) -> some View {
        VStack(alignment: .leading) {
            Text("\(title) · \(String(format: "%.2f", seconds)) s").font(.headline)
            Text(result.isEmpty ? "No text recognized." : result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity, alignment: .topLeading).padding(8).background(Color.secondary.opacity(0.08))
    }

    @MainActor private func compare() async {
        busy = true
        comparisons = []
        for asset in assets where selected.contains(asset.localIdentifier) {
            comparisons.append(await ScreenshotOCRService.compare(asset, endpoint: paddleURL))
        }
        busy = false
        showingComparison = true
    }

    private func move(_ months: Int) {
        endDate = Calendar.current.date(byAdding: .month, value: months, to: endDate) ?? endDate
        Task { await load() }
    }

    @MainActor private func load() async {
        generation += 1
        let request = generation
        selected.removeAll()
        message = nil
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard request == generation else { return }
        guard status == .authorized || status == .limited else {
            assets = []
            message = "Allow Photos access in Settings to browse screenshots."
            return
        }
        let options = PHFetchOptions()
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: endDate)) ?? endDate
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", startDate as NSDate, end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var found: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in
            if asset.mediaSubtypes.contains(.photoScreenshot) { found.append(asset) }
        }
        assets = found
    }

    @MainActor private func convert() async {
        guard !settings.contentPath.isEmpty else { message = "Choose a blog content folder in Settings first."; return }
        busy = true
        defer { busy = false }
        var successes: [PHAsset] = []
        var failures: [String] = []
        for asset in assets where selected.contains(asset.localIdentifier) {
            let name = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? asset.localIdentifier.replacingOccurrences(of: "/", with: "-")
            do {
                let (data, orientation) = try await imageData(asset)
                let text = try await Task.detached(priority: .userInitiated) { () throws -> String in
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    try VNImageRequestHandler(data: data, orientation: orientation).perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                }.value
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw OCRError.noText }
                try ScreenshotOCRDocument.write(text: text, filename: name, date: asset.creationDate ?? Date(), directory: URL(fileURLWithPath: settings.contentPath, isDirectory: true))
                successes.append(asset)
                selected.remove(asset.localIdentifier)
            } catch { failures.append("\(name): \(error.localizedDescription)") }
        }
        if !successes.isEmpty {
            do { try await addToAlbum(successes) }
            catch { failures.append("Could not add converted screenshots to OCR album: \(error.localizedDescription)") }
        }
        message = "Created \(successes.count) note(s)." + (failures.isEmpty ? "" : "\n" + failures.joined(separator: "\n"))
    }

    private func imageData(_ asset: PHAsset) async throws -> (Data, CGImagePropertyOrientation) {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, orientation, info in
                if let data { continuation.resume(returning: (data, orientation)) }
                else { continuation.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? OCRError.imageUnavailable) }
            }
        }
    }

    private func addToAlbum(_ items: [PHAsset]) async throws {
        let fetch = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var album: PHAssetCollection?
        fetch.enumerateObjects { item, _, stop in if item.localizedTitle == "OCR" { album = item; stop.pointee = true } }
        if let album {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCollectionChangeRequest(for: album)?.addAssets(items as NSArray)
            }
        } else {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "OCR")
                request.addAssets(items as NSArray)
            }
        }
    }
}

enum ScreenshotOCRDocument {
    static func write(text: String, filename: String, date: Date, directory: URL) throws {
        let safeName = URL(fileURLWithPath: filename).lastPathComponent
        let destination = directory.appendingPathComponent("OCR \(safeName).md")
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let markdown = "---\ncreated: \(formatter.string(from: date))\ntags: [\"ocr\"]\ncategories: [\"note\"]\n---\n\n\(text)\n"
        try Data(markdown.utf8).write(to: destination, options: .withoutOverwriting)
    }
}

private enum OCRError: LocalizedError {
    case noText, imageUnavailable
    var errorDescription: String? {
        switch self {
        case .noText: return "No text was recognized."
        case .imageUnavailable: return "The screenshot could not be loaded."
        }
    }
}

private struct ScreenshotThumbnail: View {
    let asset: PHAsset
    let size: Double
    let selected: Bool
    let action: () -> Void
    @State private var image: NSImage?

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image { Image(nsImage: image).resizable().scaledToFill() }
                    else { Color.secondary.opacity(0.15) }
                }
                .frame(height: size).frame(maxWidth: .infinity).clipped()
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .blue).padding(6) }
            }
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
        }
        .buttonStyle(.plain)
        .task(id: size) {
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: size * 2, height: size * 2), contentMode: .aspectFill, options: options) { result, _ in
                if let result { DispatchQueue.main.async { image = result } }
            }
        }
    }
}
