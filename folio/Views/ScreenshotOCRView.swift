import SwiftUI
import Photos
import Vision
import ImageIO
import CoreImage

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
    @State private var previewItems: [OCRPreviewItem] = []
    @State private var showingPreview = false
    @State private var photoPreview: OCRPhotoPreview?

    private var startDate: Date {
        Calendar.current.date(byAdding: .month, value: -max(1, min(windowMonths, 12)), to: endDate) ?? endDate
    }

    @State private var loading = true
    @State private var pendingDeletion: ScreenshotDeletion?

    private var browseBar: some View {
        LibraryHeader(title: "OCR Screenshots", onBack: onBack) {
            Picker("Model", selection: $model) {
                Text("Apple Vision (on-device)").tag("Apple Vision")
                Text("OCR Model").tag("OCR Model")
            }.fixedSize()
        }
        .disabled(busy)
    }

    private var dateBar: some View {
        HStack(spacing: Theme.Layout.gap) {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .help("Previous month").accessibilityLabel("Previous month")
            Text("\(startDate.formatted(date: .abbreviated, time: .omitted)) – \(endDate.formatted(date: .abbreviated, time: .omitted))")
                .font(.body.weight(.medium)).monospacedDigit()
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .help("Next month").accessibilityLabel("Next month")
            Spacer()
            Image(systemName: "minus.magnifyingglass").accessibilityHidden(true)
            Slider(value: $thumbnailSize, in: 80...240)
                .frame(width: Theme.Layout.zoomWidth)
                .accessibilityLabel("Thumbnail size")
            Image(systemName: "plus.magnifyingglass").accessibilityHidden(true)
        }
        .disabled(busy)
        .padding(.horizontal, Theme.Layout.inset)
        .padding(.vertical, Theme.Layout.gap)
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            pendingDeletion = ScreenshotDeletion(selection: selected)
        } label: {
            Label("Delete from Photos", systemImage: "trash").labelStyle(.iconOnly)
        }
        .keyboardShortcut(.delete, modifiers: .command)
        .help("Delete selected screenshots from Photos (⌘Delete)")
        .disabled(selected.isEmpty || showingPreview || showingComparison || photoPreview != nil)
        .alert(item: $pendingDeletion) { request in
            Alert(
                title: Text(request.title),
                message: Text("This removes the selected screenshots from your Photos library and all devices using iCloud Photos. You can recover them in Recently Deleted for 30 days. Saved Markdown notes will be kept."),
                primaryButton: .destructive(Text("Delete from Photos")) {
                    Task { await deleteScreenshots(request) }
                },
                secondaryButton: .cancel()
            )
        }
    }

    @MainActor private func deleteScreenshots(_ request: ScreenshotDeletion) async {
        guard !busy, !loading else { return }
        busy = true
        defer { busy = false }
        do {
            try await request.confirm(currentSelection: selected, delete: ScreenshotOCRService.deleteScreenshots)
            assets.removeAll { request.identifiers.contains($0.localIdentifier) }
            selected.subtract(request.identifiers)
            message = nil
        } catch PHPhotosError.userCancelled, CocoaError.userCancelled, is CancellationError {
            // Keep the selection when the Photos confirmation is dismissed.
        } catch {
            message = "Could not delete screenshots. \(error.localizedDescription)"
        }
    }

    private var batchBar: some View {
        HStack(spacing: Theme.Layout.gap) {
            Text("\(selected.count) of \(assets.count) selected")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if !selected.isEmpty {
                Button("Clear") { selected.removeAll() }.buttonStyle(.borderless)
            }
            deleteButton
            Spacer()
            Button("Compare Both") { Task { await compare() } }
                .help("Send selected screenshots to the configured PaddleOCR service and compare with Apple Vision")
                .disabled(selected.isEmpty)
            Button("Save Without Preview") { Task { await convert(preview: false) } }
                .disabled(selected.isEmpty || model != "Apple Vision")
            Button("Preview OCR") { Task { await convert(preview: true) } }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || model != "Apple Vision")
        }
        .disabled(busy || loading)
        .padding(.horizontal, Theme.Layout.inset)
        .padding(.vertical, Theme.Layout.gap)
        .background(Theme.panel)
    }

    @ViewBuilder private var gallery: some View {
        if loading {
            ProgressView("Loading screenshots…")
        } else if assets.isEmpty {
            VStack(spacing: Theme.Layout.gap) {
                Image(systemName: "text.viewfinder")
                    .font(.largeTitle).foregroundStyle(Theme.scanTint)
                Text(message == nil ? "No screenshots in this date range" : "Photos access required")
                    .font(.headline)
                Text(message ?? "Use the arrows to browse another month.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbnailSize), spacing: Theme.Layout.gap)], spacing: Theme.Layout.gap) {
                    ForEach(assets, id: \.localIdentifier) { asset in
                        ScreenshotThumbnail(asset: asset, size: thumbnailSize, selected: selected.contains(asset.localIdentifier), action: {
                            if selected.contains(asset.localIdentifier) { selected.remove(asset.localIdentifier) }
                            else { selected.insert(asset.localIdentifier) }
                        }, preview: { photoPreview = OCRPhotoPreview(asset: asset) })
                        .disabled(busy)
                    }
                }
                .padding(.horizontal, Theme.Layout.inset)
                .padding(.vertical, Theme.Layout.small)
            }
            .id(endDate)
        }
    }

    private func statusText(_ text: String) -> some View {
        let message = Text(text).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        return ViewThatFits(in: .vertical) {
            message
            ScrollView { message }
        }
        .frame(maxHeight: Theme.Layout.statusHeight)
        .padding(Theme.Layout.gap)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Layout.small))
    }

    var body: some View {
        VStack(spacing: 0) {
            browseBar
            Divider()
            dateBar
            gallery.frame(maxWidth: .infinity, maxHeight: .infinity)
            if busy {
                ProgressView().controlSize(.small).padding(Theme.Layout.small)
            } else if let message, !assets.isEmpty {
                statusText(message).padding(Theme.Layout.gap)
            }
            Divider()
            batchBar
        }
        .background(Theme.background)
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
        .sheet(isPresented: $showingPreview) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Review OCR Text").font(.title2.weight(.semibold))
                    Spacer()
                    Text(previewItems.count == 1 ? "1 note" : "\(previewItems.count) notes").foregroundStyle(.secondary)
                }
                Text("Edit the text before saving. No files are created until you save.").foregroundStyle(.secondary)
                if let message { statusText(message) }
                ScrollView {
                    ForEach($previewItems) { $item in
                        VStack(alignment: .leading) {
                            Text(item.filename).font(.headline)
                            TextEditor(text: $item.text).font(.system(.body, design: .monospaced)).frame(minHeight: 160)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                        }.padding(.bottom, 8)
                    }
                }
                HStack {
                    Spacer()
                    Button("Cancel") { showingPreview = false; previewItems = [] }.disabled(busy)
                    Button("Save Notes") { Task { await savePreview() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || previewItems.isEmpty)
                }
            }
            .padding(Theme.Layout.inset).frame(minWidth: 700, minHeight: 500)
            .background(Theme.background)
            .interactiveDismissDisabled(busy)
        }
        .sheet(item: $photoPreview) { preview in
            OCRPhotoPreviewView(asset: preview.asset) { photoPreview = nil }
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
        loading = true
        defer { if request == generation { loading = false } }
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

    @MainActor private func convert(preview: Bool) async {
        guard preview || !settings.contentPath.isEmpty else { message = "Choose a blog content folder in Settings first."; return }
        busy = true
        defer { busy = false }
        var successes: [PHAsset] = []
        var failures: [String] = []
        var pending: [OCRPreviewItem] = []
        for asset in assets where selected.contains(asset.localIdentifier) {
            let name = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? asset.localIdentifier.replacingOccurrences(of: "/", with: "-")
            do {
                let (data, orientation) = try await ScreenshotOCRService.imageData(asset)
                let text = try await ScreenshotOCRService.apple(data: data, orientation: orientation)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw OCRError.noText }
                if preview {
                    pending.append(OCRPreviewItem(asset: asset, filename: name, text: text))
                    continue
                }
                try ScreenshotOCRDocument.write(text: text, filename: name, date: asset.creationDate ?? Date(), directory: URL(fileURLWithPath: settings.contentPath, isDirectory: true))
                successes.append(asset)
                selected.remove(asset.localIdentifier)
            } catch { failures.append("\(name): \(error.localizedDescription)") }
        }
        if !successes.isEmpty {
            do { try await ScreenshotOCRService.addToAlbum(successes) }
            catch { failures.append("Could not add converted screenshots to OCR album: \(error.localizedDescription)") }
        }
        if preview && !pending.isEmpty {
            previewItems = pending
            message = failures.isEmpty ? nil : failures.joined(separator: "\n")
            showingPreview = true
        } else {
            message = (successes.count == 1 ? "Created 1 note." : "Created \(successes.count) notes.") + (failures.isEmpty ? "" : "\n" + failures.joined(separator: "\n"))
        }
    }

    @MainActor private func savePreview() async {
        guard !settings.contentPath.isEmpty else { message = "Choose a blog content folder in Settings first."; return }
        busy = true
        defer { busy = false }
        var successes: [PHAsset] = []
        var failures: [String] = []
        var remaining: [OCRPreviewItem] = []
        for item in previewItems {
            do {
                guard !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw OCRError.noText }
                try ScreenshotOCRDocument.write(text: item.text, filename: item.filename, date: item.asset.creationDate ?? Date(), directory: URL(fileURLWithPath: settings.contentPath, isDirectory: true))
                successes.append(item.asset)
                selected.remove(item.asset.localIdentifier)
            } catch { failures.append("\(item.filename): \(error.localizedDescription)"); remaining.append(item) }
        }
        if !successes.isEmpty {
            do { try await ScreenshotOCRService.addToAlbum(successes) }
            catch { failures.append("Could not add converted screenshots to OCR album: \(error.localizedDescription)") }
        }
        previewItems = remaining
        message = (successes.count == 1 ? "Created 1 note." : "Created \(successes.count) notes.") + (failures.isEmpty ? "" : "\n" + failures.joined(separator: "\n"))
        if remaining.isEmpty { showingPreview = false }
    }


}

private struct OCRPreviewItem: Identifiable {
    var id: String { asset.localIdentifier }
    let asset: PHAsset
    let filename: String
    var text: String
}

private struct OCRPhotoPreview: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

private struct OCRPhotoPreviewView: View {
    let asset: PHAsset
    let close: () -> Void
    @State private var image: NSImage?
    @State private var failed = false
    @State private var zoom: Double = 1

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "Screenshot")
                    .font(.headline).lineLimit(1)
                Spacer()
                if image != nil {
                    Text("Zoom")
                    Slider(value: $zoom, in: 1...4).frame(width: 120)
                    Text("\(Int(zoom * 100))%")
                        .monospacedDigit().frame(width: 42)
                }
                Button("Close", action: close)
            }
            Group {
                if let image {
                    GeometryReader { geometry in
                        ScrollView([.horizontal, .vertical]) {
                            Image(nsImage: image).resizable().scaledToFit()
                                .frame(width: max(1, geometry.size.width) * zoom)
                        }
                    }
                } else if failed {
                    Text("Could not load this screenshot.").foregroundStyle(.secondary)
                } else {
                    ProgressView("Loading screenshot…")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20).frame(minWidth: 600, minHeight: 450)
        .task {
            do {
                let (data, orientation) = try await ScreenshotOCRService.imageData(asset)
                guard let source = CIImage(data: data) else { failed = true; return }
                let representation = NSCIImageRep(ciImage: source.oriented(orientation))
                let fullImage = NSImage(size: representation.size)
                fullImage.addRepresentation(representation)
                image = fullImage
            } catch { failed = true }
        }
    }
}

enum ScreenshotOCRDocument {
    enum SaveError: LocalizedError {
        case invalidDirectory(String)

        var errorDescription: String? {
            switch self {
            case .invalidDirectory(let path):
                return "The blog content folder does not exist or is not a folder: \(path). Choose a valid content folder in Settings → Blog."
            }
        }
    }

    static func write(text: String, filename: String, date: Date, directory: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw SaveError.invalidDirectory(directory.path)
        }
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
    case noText
    var errorDescription: String? {
        switch self {
        case .noText: return "No text was recognized."
        }
    }
}

private struct ScreenshotThumbnail: View {
    let asset: PHAsset
    let size: Double
    let selected: Bool
    let action: () -> Void
    let preview: () -> Void
    @State private var image: NSImage?

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                GeometryReader { geometry in
                    Group {
                        if let image { Image(nsImage: image).resizable().scaledToFill() }
                        else { Color.secondary.opacity(0.15) }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped().allowsHitTesting(false)
                }
                .frame(height: size)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2).foregroundStyle(.white, Theme.selection)
                        .background(.white, in: Circle())
                        .padding(Theme.Layout.small).allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Layout.gap))
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: Theme.Layout.gap)
                .strokeBorder(selected ? Theme.selection : Theme.hairline, lineWidth: selected ? 3 : 1)
                .allowsHitTesting(false))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { preview() })
        .accessibilityLabel(PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "Screenshot")
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityHint("Click to select; double-click to preview.")
        .task(id: size) {
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: size * 2, height: size * 2), contentMode: .aspectFill, options: options) { result, _ in
                if let result { DispatchQueue.main.async { image = result } }
            }
        }
    }
}
