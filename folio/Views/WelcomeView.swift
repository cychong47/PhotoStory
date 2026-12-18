import SwiftUI
import Photos

struct WelcomeView: View {
    var isDragTargeted: Bool = false
    var hasCurationSession: Bool = false
    var onBrowse: (() -> Void)? = nil
    var onOCR: (() -> Void)? = nil
    var onCurate: (() -> Void)? = nil
    var onResumeCuration: (() -> Void)? = nil
    var onResumeDraft: (() -> Void)? = nil
    @EnvironmentObject var pendingPost: PendingPost
    @EnvironmentObject var postDraftStore: PostDraftStore
    @State private var showCancelConfirm = false
    @State private var photosStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    static let bookIcon = Bundle.main.url(forResource: "PhotoStoryFavicon", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: Theme.Layout.inset) {
                HStack(spacing: Theme.Layout.gap) {
                    if let icon = Self.bookIcon {
                        Image(nsImage: icon)
                            .resizable().interpolation(.high).scaledToFit()
                            .frame(width: Theme.Layout.brandSize, height: Theme.Layout.brandSize)
                            .background(Theme.brandGround, in: RoundedRectangle(cornerRadius: Theme.Layout.radius))
                            .accessibilityHidden(true)
                    }
                    Text("Photo Story")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                }
                .padding(.bottom, Theme.Layout.brandGap - Theme.Layout.inset)
                HStack(spacing: Theme.Layout.gap) {
                    WelcomeActionTile(title: "Curate Photos", symbol: "photo.stack", tint: Theme.curateTint) { onCurate?() }
                        .keyboardShortcut("k", modifiers: .command)
                        .help("Curate Photos (⌘K)")
                    ActionFace(title: isDragTargeted ? "Drop Photos" : "Drag Photos",
                               symbol: isDragTargeted ? "tray.and.arrow.down.fill" : "photo.on.rectangle.angled",
                               tint: Theme.photoTint, dropTarget: true, highlighted: isDragTargeted)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Drop photos anywhere in this window.")
                        .help("Drag photos here from Photos or Finder")
                    WelcomeActionTile(title: "OCR Screenshots", symbol: "text.viewfinder", tint: Theme.scanTint) { onOCR?() }
                        .help("Recognize text in screenshots")
                    WelcomeActionTile(title: "New Post", symbol: "square.and.pencil", tint: Theme.composeTint,
                                      action: startTextPost)
                        .keyboardShortcut("n", modifiers: .command)
                        .help("New Post (⌘N)")
                    WelcomeActionTile(title: "Browse Posts", symbol: "doc.text.magnifyingglass", tint: Theme.libraryTint) { onBrowse?() }
                        .keyboardShortcut("b", modifiers: .command)
                        .help("Browse Posts (⌘B)")
                }
                .frame(maxWidth: Theme.Layout.actionWidth)

                if hasSecondaryActions {
                    HStack(spacing: Theme.Layout.inset) {
                        if postDraftStore.latestDraftID != nil {
                            Button {
                                onResumeDraft?()
                            } label: {
                                Label(resumeDraftLabel, systemImage: "doc.badge.clock")
                            }
                            .keyboardShortcut("r", modifiers: .command)
                        }

                        if hasCurationSession {
                            Button {
                                onResumeCuration?()
                            } label: {
                                Label("Resume Curation", systemImage: "arrow.uturn.forward.circle")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(Theme.Layout.inset)
            Spacer()
            if pendingPost.lastPublished != nil {
                Button("Cancel last post", role: .destructive) { showCancelConfirm = true }
                    .buttonStyle(.borderless)
                    .padding(.bottom, Theme.Layout.inset)
            }
            if photosStatus != .authorized && photosStatus != .limited {
                PhotosAccessBanner(status: photosStatus) {
                    photosStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .overlay {
            if isDragTargeted {
                RoundedRectangle(cornerRadius: Theme.Layout.radius)
                    .strokeBorder(Theme.photoTint, style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
                    .padding(Theme.Layout.gap)
                    .allowsHitTesting(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            photosStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        }
        .confirmationDialog("Cancel last post?", isPresented: $showCancelConfirm, titleVisibility: .visible) {
            Button("Delete Files", role: .destructive) { cancelLastPost() }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("The markdown file and imported images will be permanently deleted.")
        }
    }

    private var hasSecondaryActions: Bool {
        hasCurationSession || postDraftStore.latestDraftID != nil
    }

    private var resumeDraftLabel: String {
        postDraftStore.autosavedDraftCount > 1 ? "Resume Latest Draft" : "Resume Draft"
    }

    private func startTextPost() {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        pendingPost.slug = f.string(from: Date())
    }

    private func cancelLastPost() {
        guard let last = pendingPost.lastPublished else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: last.markdownURL)
        for url in last.imageURLs {
            try? fm.removeItem(at: url)
        }
        pendingPost.lastPublished = nil
    }
}

private struct WelcomeActionTile: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ActionFace(title: title, symbol: symbol, tint: tint, highlighted: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct ActionFace: View {
    let title: String
    let symbol: String
    let tint: Color
    var dropTarget = false
    let highlighted: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Layout.radius, style: .continuous)
        VStack(spacing: Theme.Layout.small) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Layout.symbolSize, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint)
                .frame(width: Theme.Layout.iconBox, height: Theme.Layout.iconBox)
                .background(tint.opacity(0.11), in: Circle())
                .accessibilityHidden(true)
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.9)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Theme.Layout.actionHeight)
        .background(shape.fill(Theme.card).shadow(color: Theme.shadow, radius: 3, y: 2))
        .overlay {
            shape.fill(tint.opacity(highlighted ? 0.08 : 0))
            shape.strokeBorder(highlighted ? tint : (dropTarget ? tint.opacity(0.65) : Theme.hairline.opacity(0.55)),
                               style: StrokeStyle(lineWidth: 1, dash: dropTarget ? [5, 4] : []))
        }
        .contentShape(shape)
        .animation(.easeOut(duration: 0.14), value: highlighted)
    }
}

// MARK: - Photos Access Banner

private struct PhotosAccessBanner: View {
    let status: PHAuthorizationStatus
    let onStatusChanged: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.circle")
                .foregroundStyle(Theme.accent)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(actionLabel) { performAction() }
                .font(.caption)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.panel)
    }

    private var message: String {
        switch status {
        case .denied, .restricted:
            return "Photos access is denied. Enable it in System Settings → Privacy & Security → Photos."
        default:
            return "Allow Photos access to curate photos, browse screenshots, and read capture dates."
        }
    }

    private var actionLabel: String {
        switch status {
        case .denied, .restricted: return "Open Settings"
        default: return "Grant Access"
        }
    }

    private func performAction() {
        switch status {
        case .denied, .restricted:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
        default:
            Task {
                await PhotoLibraryDate.requestAuthorization()
                onStatusChanged()
            }
        }
    }
}
