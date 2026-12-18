import SwiftUI
import Photos

// Codable snapshot used for export / import
private struct SettingsExport: Codable {
    var profiles: [BlogProfile]
    var selectedProfileID: UUID?
    var appTheme: String
}

// MARK: - Root Settings (tab container)

struct SettingsView: View {
    var body: some View {
        TabView {
            BlogTab()
                .tabItem { Label("Blog", systemImage: "doc.text") }

            OCRSettingsTab()
                .tabItem { Label("OCR", systemImage: "text.viewfinder") }

            RemoteAccessTab()
                .tabItem { Label("Remote", systemImage: "network") }

            UpdatesTab()
                .tabItem { Label("Updates", systemImage: "arrow.down.circle") }
        }
        .font(.body)
        .controlSize(.regular)
        .textFieldStyle(.roundedBorder)
        .frame(width: Theme.Settings.width, height: Theme.Settings.height)
    }
}

private struct OCRSettingsTab: View {
    @AppStorage("ocrWindowMonths") private var months = 1
    @AppStorage(Constants.UserDefaultsKeys.ocrThumbnailSize) private var defaultThumbnailSize = Theme.Layout.ocrThumbnailSize
    @AppStorage("paddleOCRURL") private var paddleURL = "http://127.0.0.1:8080/layout-parsing"

    var body: some View {
        SettingsPage {
            SettingsSection("Screenshot browser") {
                HStack {
                    Text("Date range")
                    Spacer()
                    Stepper("\(months) month\(months == 1 ? "" : "s")", value: $months, in: 1...12)
                        .fixedSize()
                        .accessibilityLabel("Screenshot date range")
                }
                Divider()
                HStack(spacing: Theme.Layout.gap) {
                    Text("Default thumbnail size")
                    Slider(value: Binding(
                        get: { defaultThumbnailSize },
                        set: { defaultThumbnailSize = $0.rounded() }
                    ), in: Theme.Layout.ocrThumbnailRange)
                        .accessibilityLabel("Default thumbnail size")
                    Text("\(defaultThumbnailSize, specifier: "%.0f") pt")
                        .monospacedDigit().fixedSize()
                    Button("Reset") { defaultThumbnailSize = Theme.Layout.ocrThumbnailSize }
                        .help("Restore the default thumbnail size of 200 points")
                        .disabled(defaultThumbnailSize == Theme.Layout.ocrThumbnailSize)
                }
                SettingsHint("Zoom changes in the screenshot browser last only for that session.")
            }
            SettingsSection("OCR comparison") {
                SettingsRow("PaddleOCR URL") {
                    TextField("http://127.0.0.1:8080/layout-parsing", text: $paddleURL)
                        .accessibilityLabel("PaddleOCR layout-parsing URL")
                }
                SettingsHint("Compare Both sends selected screenshots to this service. Apple Vision runs on this Mac.")
            }
        }
    }
}

private struct RemoteAccessTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var drafts: PostDraftStore
    @EnvironmentObject private var service: RemoteCurationService
    @State private var address: String?
    @AppStorage("remoteServiceEnabled") private var remoteServiceEnabled = false

    var body: some View {
        SettingsPage {
            SettingsSection("Remote service") {
                HStack {
                    Label(service.status, systemImage: "network")
                    Spacer()
                    if service.accessCode.isEmpty {
                        Button("Start Service") {
                            remoteServiceEnabled = true
                            service.start(settings: settings, drafts: drafts)
                        }
                    } else {
                        Button("Stop Service") { remoteServiceEnabled = false; service.stop() }
                    }
                }
                SettingsHint("Keep Photo Story running on this Mac to connect from another device through Tailscale Serve.")
            }
            SettingsSection("Tailscale address") {
                if let address {
                    copyRow(address, label: "Copy Address")
                } else {
                    SettingsHint("No /photostory/ address found. Run the setup command below on this Mac, then refresh.")
                }
                Button("Refresh Address") { refreshAddress() }
            }
            SettingsSection("Tailscale setup command") {
                copyRow(TailscaleServeAddress.command, label: "Copy Command")
            }
            if !service.accessCode.isEmpty {
                SettingsSection("Access code") {
                    copyRow(service.accessCode, label: "Copy Access Code")
                }
            }
        }
        .onAppear { refreshAddress() }
    }

    private func copyRow(_ value: String, label: String) -> some View {
        HStack(alignment: .top) {
            Text(value).textSelection(.enabled).monospaced()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(label) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
            }
        }
    }

    private func refreshAddress() {
        DispatchQueue.global(qos: .utility).async {
            let result = TailscaleServeAddress.current()
            DispatchQueue.main.async { address = result }
        }
    }
}

// MARK: - Blog Tab

private struct BlogTab: View {
    @EnvironmentObject var settings: AppSettings
    @State private var editingProfileID: UUID? = nil
    @State private var profileToDelete: BlogProfile? = nil
    @State private var importError: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                ProfileSidebarPanel(
                    editingProfileID: $editingProfileID,
                    profileToDelete: $profileToDelete
                )
                ProfileDetailPanel(editingProfileID: $editingProfileID)
            }

            Divider()

            PhotosAccessRow()

            Divider()

            HStack(spacing: 8) {
                Button("Export Settings…") { exportSettings() }
                Button("Import Settings…") { importSettings() }
                if let err = importError {
                    Text(err)
                        .foregroundStyle(.red)
                        .font(Theme.Settings.hint)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .onAppear {
            editingProfileID = settings.selectedProfileID ?? settings.profiles.first?.id
        }
        .confirmationDialog(
            "Delete \"\(profileToDelete?.name ?? "")\"?",
            isPresented: Binding(
                get: { profileToDelete != nil },
                set: { if !$0 { profileToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = profileToDelete?.id {
                    settings.profiles.removeAll { $0.id == id }
                    if settings.selectedProfileID == id {
                        settings.selectedProfileID = settings.profiles.first?.id
                    }
                    editingProfileID = settings.profiles.first?.id
                }
                profileToDelete = nil
            }
            Button("Cancel", role: .cancel) { profileToDelete = nil }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private func exportSettings() {
        let snapshot = SettingsExport(
            profiles: settings.profiles,
            selectedProfileID: settings.selectedProfileID,
            appTheme: settings.appTheme
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "photolog-settings.json"
        panel.prompt = "Export"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
        }
    }

    private func importSettings() {
        importError = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let s = try JSONDecoder().decode(SettingsExport.self, from: data)
            settings.profiles = s.profiles
            settings.selectedProfileID = s.selectedProfileID
            settings.appTheme = s.appTheme
            editingProfileID = settings.selectedProfileID
        } catch {
            importError = "Import failed: \(error.localizedDescription)"
        }
    }
}

// MARK: - Profile Sidebar Panel

private struct ProfileSidebarPanel: View {
    @EnvironmentObject var settings: AppSettings
    @Binding var editingProfileID: UUID?
    @Binding var profileToDelete: BlogProfile?

    var body: some View {
        VStack(spacing: 0) {
            Text("Blogs")
                .font(Theme.Settings.heading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Layout.gap)
                .padding(.top, Theme.Layout.inset)
                .padding(.bottom, Theme.Layout.small)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(settings.profiles) { profile in
                        let isActive = profile.id == (settings.selectedProfileID ?? settings.profiles.first?.id)
                        let isEditing = profile.id == editingProfileID
                        ProfileSidebarRow(
                            profile: profile,
                            isActive: isActive,
                            isEditing: isEditing,
                            onSelect: {
                                editingProfileID = profile.id
                                settings.selectedProfileID = profile.id
                            },
                            onDelete: { profileToDelete = profile }
                        )
                        if profile.id != settings.profiles.last?.id {
                            Divider()
                        }
                    }
                }
            }

            Divider()

            Button {
                let newProfile = BlogProfile(name: "")
                settings.profiles.append(newProfile)
                editingProfileID = newProfile.id
            } label: {
                HStack {
                    Image(systemName: "plus")
                    Text("Add Blog")
                    Spacer()
                }
                .font(.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
        .background(Theme.panel)
        .frame(minWidth: 160, idealWidth: 190, maxWidth: 204)
    }
}

// MARK: - Profile Sidebar Row

private struct ProfileSidebarRow: View {
    let profile: BlogProfile
    let isActive: Bool
    let isEditing: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .font(.body)

            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name.isEmpty ? "Unnamed" : profile.name)
                    .font(.body)
                    .lineLimit(1)
                if !profile.blogRoot.isEmpty {
                    Text(profile.blogRoot)
                        .font(Theme.Settings.hint)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isEditing ? Color.accentColor.opacity(0.12) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
        .contextMenu {
            Button("Delete", role: .destructive) { onDelete() }
        }
    }
}

// MARK: - Profile Detail Panel

private struct ProfileDetailPanel: View {
    @EnvironmentObject var settings: AppSettings
    @Binding var editingProfileID: UUID?

    @State private var draft = BlogProfile(name: "")
    @State private var isFixingOrientation = false
    @State private var fixOrientationStatus: String?
    @State private var showTaxonomyManager = false

    var body: some View {
        Group {
            if editingProfileID == nil || settings.profiles.isEmpty {
                SettingsPage {
                    SettingsSection("Blog profile") {
                        SettingsHint(settings.profiles.isEmpty
                            ? "Choose Add Blog to create your first profile."
                            : "Choose a blog in the sidebar to edit its settings.")
                    }
                }
            } else {
                SettingsPage {
                    profilePaths
                    taxonomy
                    imageExport
                    frontmatter
                    publishing
                }
                .id(editingProfileID)
            }
        }
        .onAppear { loadDraft() }
        .onChange(of: editingProfileID) { _ in loadDraft() }
        .onChange(of: settings.isScanning) { scanning in
            if !scanning { loadDraft() }
        }
        .onChange(of: draft) { newDraft in
            guard let idx = settings.profiles.firstIndex(where: { $0.id == newDraft.id }),
                  settings.profiles[idx] != newDraft else { return }
            settings.profiles[idx] = newDraft
        }
        .sheet(isPresented: $showTaxonomyManager) {
            TaxonomyManagerView(contentPath: draft.contentPath)
                .environmentObject(settings)
        }
    }

    @ViewBuilder private var profilePaths: some View {
        SettingsSection("Blog profile") {
            SettingsRow("Blog name") {
                TextField("Blog name", text: $draft.name)
            }
            PathRow(label: "Blog root", placeholder: "/Users/you/blog", path: $draft.blogRoot, onChoose: pickBlogRoot)
        }
        SettingsSection("Hugo paths") {
            PathRow(label: "Content", placeholder: "/Users/you/blog/content/posts", path: $draft.contentPath)
            PathRow(label: "Images", placeholder: "/Users/you/blog/static/images", path: $draft.staticImagesPath)
            if !draft.blogRoot.isEmpty {
                SettingsHint("Photo Story fills in these paths from the blog root. You can edit either path.")
            }
        }
        SettingsSection("Subpath templates") {
            HStack(alignment: .top, spacing: Theme.Layout.gap) {
                SubpathField(label: "Content posts", placeholder: "YYYY/MM", value: $draft.contentSubpath, previewSuffix: "/slug.md")
                SubpathField(label: "Static images", placeholder: "YYYY/MM", value: $draft.staticImagesSubpath, previewSuffix: "/")
            }
            SettingsHint("Use YYYY, MM, and DD for dates. Leave a field blank to skip subfolders.")
        }
    }

    private var taxonomy: some View {
        SettingsSection("Categories, tags, and series") {
            HStack {
                Toggle("Auto-scan", isOn: $draft.autoScanEnabled)
                    .toggleStyle(.checkbox)
                    .disabled(draft.contentPath.isEmpty)
                Spacer()
                Button(settings.isScanning ? "Scanning…" : "Scan Posts") { settings.triggerScan() }
                    .disabled(draft.contentPath.isEmpty || settings.isScanning)
                Button("Manage…") { showTaxonomyManager = true }
                    .disabled(draft.contentPath.isEmpty)
            }
            if let info = settings.lastScanInfo {
                SettingsHint(info.displayText)
            } else {
                SettingsHint("Scan posts to collect terms. Choose Manage to rename or merge them across posts.")
            }
            Divider()
            Text("Categories")
            CategoryTagsEditor(categories: $draft.knownCategories, term: "category")
            Divider()
            HStack {
                Text("Tags")
                Spacer()
                Text("\(draft.knownTags.count) collected").foregroundStyle(.secondary)
            }
            Divider()
            Text("Series")
            CategoryTagsEditor(categories: $draft.knownSeries, term: "series")
        }
    }

    private var imageExport: some View {
        SettingsSection("Image export") {
            SettingsRow("Max size") {
                Toggle("Limit long edge", isOn: Binding(
                    get: { draft.maxImageDimension != nil },
                    set: { draft.maxImageDimension = $0 ? 1024 : nil }
                ))
                .toggleStyle(.checkbox)
                if let dim = draft.maxImageDimension {
                    TextField("px", value: Binding(
                        get: { dim }, set: { draft.maxImageDimension = max(100, $0) }
                    ), formatter: NumberFormatter())
                    .frame(width: Theme.Settings.numberWidth)
                    Text("px").foregroundStyle(.secondary)
                }
            }
            SettingsRow("Privacy") {
                Toggle("Strip GPS and device metadata", isOn: $draft.stripEXIF)
                    .toggleStyle(.checkbox)
            }
            SettingsRow("Existing files") {
                Button(isFixingOrientation ? "Fixing…" : "Fix Orientation") { fixOrientation() }
                    .disabled(isFixingOrientation || draft.staticImagesPath.isEmpty)
            }
            if let status = fixOrientationStatus { SettingsHint(status) }
        }
    }

    private var frontmatter: some View {
        SettingsSection("Custom frontmatter") {
            ForEach($draft.customFrontmatterFields) { $field in
                HStack {
                    TextField("Key", text: $field.key)
                        .frame(width: Theme.Settings.labelWidth)
                    TextField("Value", text: $field.value)
                    Button {
                        draft.customFrontmatterFields.removeAll { $0.id == field.id }
                    } label: {
                        Label("Remove field", systemImage: "minus.circle").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                }
            }
            Button {
                draft.customFrontmatterFields.append(FrontmatterField(key: "", value: ""))
            } label: {
                Label("Add Field", systemImage: "plus")
            }
            SettingsHint("Photo Story adds these fields to the frontmatter of new posts.")
        }
    }

    @ViewBuilder private var publishing: some View {
        SettingsSection("Hugo preview") {
            SettingsRow("Hugo path") {
                TextField("hugo or /opt/homebrew/bin/hugo", text: $draft.hugoPath)
            }
            SettingsHint("Preview uses this executable to start a local Hugo server.")
        }
        SettingsSection("Git") {
            Toggle("Commit and push on Save", isOn: $draft.autoGitCommit)
                .toggleStyle(.checkbox)
            if draft.autoGitCommit {
                SettingsRow("Message") {
                    TextField("Add post: {{title}}", text: $draft.gitCommitTemplate)
                }
                SettingsHint("Use {{title}} for the post title. Save runs git add -A, commit, and push in the blog root.")
            }
        }
    }

    private func loadDraft() {
        guard let id = editingProfileID,
              let profile = settings.profiles.first(where: { $0.id == id }) else { return }
        draft = profile
    }

    private func fixOrientation() {
        let path = draft.staticImagesPath
        guard !path.isEmpty else { return }
        isFixingOrientation = true
        fixOrientationStatus = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let fixed = PhotoExporter.fixOrientationInPlace(directory: path) { done, total in
                // progress updates available if needed
                _ = (done, total)
            }
            DispatchQueue.main.async {
                isFixingOrientation = false
                fixOrientationStatus = fixed == 0 ? "All images already correct" : "\(fixed) image\(fixed == 1 ? "" : "s") fixed"
            }
        }
    }

    private func pickBlogRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let fm = FileManager.default
        let oldRoot = draft.blogRoot
        draft.blogRoot = url.path

        let hugoConfig = HugoConfigReader.read(blogRoot: url.path)
        let contentDir = hugoConfig?.contentDir ?? "content"
        let staticDir  = hugoConfig?.staticDir  ?? "static"

        if draft.contentPath.isEmpty || (!oldRoot.isEmpty && draft.contentPath.hasPrefix(oldRoot)) {
            let postPath  = url.path + "/\(contentDir)/post"
            let postsPath = url.path + "/\(contentDir)/posts"
            draft.contentPath = fm.fileExists(atPath: postPath) ? postPath : postsPath
        }
        if draft.staticImagesPath.isEmpty || (!oldRoot.isEmpty && draft.staticImagesPath.hasPrefix(oldRoot)) {
            draft.staticImagesPath = url.path + "/\(staticDir)/images"
        }
    }

}

// MARK: - Photos Access Row

private struct PhotosAccessRow: View {
    @State private var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: statusIcon)
                .foregroundStyle(statusColor)
                .frame(width: 16)
            Text(statusLabel)
                .font(.body)
                .foregroundStyle(.secondary)
            Spacer()
            if status != .authorized && status != .limited {
                Button("Grant Access") {
                    Task {
                        await PhotoLibraryDate.requestAuthorization()
                        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var statusIcon: String {
        switch status {
        case .authorized, .limited: return "checkmark.circle.fill"
        case .denied, .restricted:  return "xmark.circle.fill"
        default:                    return "photo.circle"
        }
    }

    private var statusColor: Color {
        switch status {
        case .authorized, .limited: return .green
        case .denied, .restricted:  return .red
        default:                    return .secondary
        }
    }

    private var statusLabel: String {
        switch status {
        case .authorized: return "Photos access granted — dates read automatically for non-EXIF images"
        case .limited:    return "Photos access limited — some dates may not be detected"
        case .denied:     return "Photos access denied — open System Settings to enable"
        case .restricted: return "Photos access restricted by system policy"
        default:          return "Photos access not granted — enable to fix screenshot dates"
        }
    }
}

// MARK: - Updates Tab

private struct UpdatesTab: View {
    @EnvironmentObject private var checker: UpdateChecker

    var body: some View {
        SettingsPage {
            SettingsSection("Software update") {
                HStack {
                    Text("Installed version")
                    Spacer()
                    Text(checker.currentVersion).monospacedDigit().textSelection(.enabled)
                }
                Divider()
                statusView
            }
            SettingsSection("Release notes") {
                Link(destination: URL(string: "https://cychong47.github.io/PhotoStory/")!) {
                    Label("View Photo Story release notes", systemImage: "arrow.up.right.square")
                }
            }
        }
        .onAppear { checker.checkForUpdates() }
    }

    @ViewBuilder
    private var statusView: some View {
        switch checker.state {
        case .idle:
            EmptyView()

        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking for updates…").foregroundStyle(.secondary)
            }

        case .upToDate:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Photo Story is up to date.")
                Spacer()
                Button("Check Again") { checker.checkForUpdates() }
            }

        case .available(let tagName, let downloadURL):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                    Text("Version \(tagName) is available").fontWeight(.medium)
                }
                if downloadURL.isEmpty {
                    Text("No download asset is attached to this release yet. Check the GitHub releases page.")
                        .font(Theme.Settings.hint)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Download Update") {
                        checker.downloadAndInstall(downloadURL: downloadURL)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

        case .downloading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Downloading update…").foregroundStyle(.secondary)
            }

        case .readyToInstall(let newAppURL):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    Text("Update ready to install").fontWeight(.medium)
                }
                Text("Photo Story will quit, replace itself, and reopen automatically.")
                    .font(Theme.Settings.hint)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Quit & Install") {
                    checker.installAndRelaunch(from: newAppURL)
                }
                .buttonStyle(.borderedProminent)
            }

        case .error(let message):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Update check failed")
                }
                Text(message)
                    .font(Theme.Settings.hint)
                    .foregroundStyle(.secondary)
                Button("Try Again") { checker.checkForUpdates() }
            }
        }
    }
}

// MARK: - Shared sub-components

private struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Layout.inset) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Layout.inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SettingsSection<Content: View>: View {
    let title: String
    let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.small) {
            Text(title).font(Theme.Settings.heading).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Theme.Layout.gap) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Settings.cardInset)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Settings.radius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Settings.radius)
                    .strokeBorder(Theme.hairline.opacity(0.5))
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct SettingsHint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(Theme.Settings.hint)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SettingsRow<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: Theme.Layout.gap) {
            Text(title).frame(width: Theme.Settings.labelWidth, alignment: .leading)
            content
        }
    }
}

private struct PathRow: View {
    let label: String
    let placeholder: String
    @Binding var path: String
    var onChoose: (() -> Void)? = nil

    var body: some View {
        SettingsRow(label) {
            TextField(placeholder, text: $path)
                .accessibilityLabel(label)
                .truncationMode(.middle)
            Button("Choose…", action: onChoose ?? pickFolder)
                .accessibilityLabel("Choose \(label) folder")
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            path = url.path
        }
    }
}

private struct SubpathField: View {
    let label: String
    let placeholder: String
    @Binding var value: String
    let previewSuffix: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
            TextField(placeholder, text: $value)
            if !value.isEmpty {
                let resolved = AppSettings.resolveSubpath(value, for: Date())
                Text("→ …/\(resolved)\(previewSuffix)")
                    .font(Theme.Settings.hint)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct CategoryTagsEditor: View {
    @Binding var categories: [String]
    let term: String
    @State private var newText = ""
    @State private var showInput = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(categories, id: \.self) { cat in
                    HStack(spacing: 3) {
                        Text(cat)
                        Button {
                            categories.removeAll { $0 == cat }
                        } label: {
                            Image(systemName: "xmark").font(Theme.Settings.hint.weight(.medium))
                                .accessibilityLabel("Remove \(cat)")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.15))
                    .cornerRadius(4)
                }
            }
            HStack(spacing: 6) {
                if showInput {
                    TextField("New \(term)", text: $newText)
                        .frame(width: 160)
                        .onSubmit { commitNew() }
                    Button("Add") { commitNew() }
                    Button("Cancel") { showInput = false; newText = "" }
                        .foregroundStyle(.secondary)
                } else {
                    Button { showInput = true } label: {
                        Label("Add \(term)", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func commitNew() {
        let quoteChars = CharacterSet(charactersIn: "\"\'\u{201C}\u{201D}\u{2018}\u{2019}")
        let trimmed = newText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: quoteChars)
        let alreadyExists = categories.contains { $0.lowercased() == trimmed.lowercased() }
        if !trimmed.isEmpty && !alreadyExists {
            categories = (categories + [trimmed]).sorted()
        }
        newText = ""
        showInput = false
    }
}
