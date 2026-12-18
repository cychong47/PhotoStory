# Photo Story architecture

This document describes the implementation in the repository. Photo Story is a macOS application that reads a user's Photos library and writes content to a local Hugo site. A browser and a companion CLI provide remote access to capabilities hosted on the same Mac. The web interface is not a separately deployed backend.

```mermaid
flowchart LR
  Browser[Browser on tailnet] -->|HTTPS /photostory/| TS[Tailscale Serve]
  TS -->|loopback 127.0.0.1:8768| HTTP[Remote HTTP server]
  CLI[photostory CLI] -->|owner-only runtime state| Runtime[Remote service state]
  CLI -->|GitHub releases| Release[Release assets]
  App[SwiftUI macOS app] --> Photos[Photos library]
  App --> Hugo[Hugo content and images]
  App --> Drafts[Local draft store]
  HTTP --> Service[Remote curation service]
  Service --> Photos
  Service --> Drafts
  Service --> Hugo
  App --> OCR[Apple Vision OCR]
  Service --> OCR
  OCR -. optional comparison .-> Paddle[PaddleOCR-VL service]
```

## Components and boundaries

| Component | Responsibility | Entry points |
| --- | --- | --- |
| macOS app | SwiftUI windows, configuration, Photos access, curation, editing, OCR, and publishing | `folio/FolioApp.swift`, `folio/ContentView.swift`, `folio/Views/` |
| Models | Observable state, profiles, photo assets, event clusters, and persisted post drafts | `folio/Models/` |
| Services | Photos and metadata handling, clustering, Markdown generation, OCR, Git and GitHub integration, and updates | `folio/Services/` |
| Remote interface | Loopback HTTP server, authenticated API, browser HTML and JavaScript | `RemoteHTTPServer.swift`, `RemoteCurationService.swift`, `RemoteWebPage.swift` |
| Companion CLI | Version, access code, statistics, sessions, and app/CLI updates | `CLI/main.swift`, `Shared/RemoteRuntimeState.swift` |
| Share extension | Receives shared media and exchanges pending data with the app through a shared container | `FolioShareExtension/`, `Shared/Constants.swift` |
| Build and distribution | XcodeGen project definition and GitHub Actions release workflow | `project.yml`, `.github/workflows/build.yml` |

The Xcode project and scheme retain the internal name `Photolog`. The packaged app is `PhotoStory.app`, its main executable is `PhotoStoryApp`, and the companion command is `photostory`. The app's bundle ID is `com.photostory.app`; shared settings use `group.com.photostory.app`. `IdentityMigration` handles older identifiers and drafts. Migration checks the legacy group preferences file for profiles before falling back to the legacy defaults suite. It copies missing keys and preserves existing values. The legacy group entitlement supports migration; don't remove it without assessing existing installations.

## Main data flows

### Photo curation and post editing

1. The native or remote user chooses a date range. The app reads authorized image assets from Photos and obtains timestamps and location metadata.
2. `CurationStore` uses metadata and `ClusteringEngine` to form suggested events. See [clustering-algorithm.md](clustering-algorithm.md) for the algorithm.
3. Mac and web curation both use `CurationStore.mergeEvents`. The authenticated browser route `POST /api/events/merge` accepts event IDs, a name, and a `selectAll` flag. A stale ID rejects the whole merge. The [clustering guide](clustering-algorithm.md) describes ordering and selection.
4. Export writes selected images to the active Hugo profile. A new draft gets one section per selected event. Adding to an existing post appends image references to the body and preserves the original metadata unless the user edits it.
5. `PostDraftStore` persists draft snapshots. Browser tabs share one remote scan and can edit shared drafts. The Mac editor handles the final post save and optional Git commit and push.

### Import and save boundaries

- `Shared/MediaStaging.swift` assigns distinct filenames to colliding imports from Finder, the picker, and the Share extension. `ExportedPhoto.isStaged` distinguishes pending files from references to published media.
- `PhotoExporter` handles image processing for both curation and editor saves. It writes a temporary file before installing the result. Curation chooses an available name. The editor can reuse identical output and rejects a different file at the same destination.
- Date edits update staged export names and links without moving source files. Saving edits exports new attachments. Reset tracks newly created files separately from reused media.
- `MarkdownGenerator` creates a new post without overwriting an existing path. Explicit edits and subsequent saves of the same preview can update that file.

### Screenshot OCR

The screenshot browser filters Photos assets to screenshots in the selected date range. Apple Vision recognizes the current image data on the Mac. Users may preview/edit recognized text or save directly; each successful save creates `OCR <original filename>.md` in the active profile's content folder and adds the asset to the `OCR` Photos album. Existing notes are not overwritten. A photo preview and zoom are independent of OCR.

The comparison option also sends the selected image to a separately running PaddleOCR-VL `/layout-parsing` endpoint configured in Settings. The service is not bundled or started by Photo Story. The browser calls the Mac's authenticated OCR endpoints; it does not run OCR itself. See [operations.md](operations.md) for prerequisites and failure handling.

The Mac browser reads `ocrThumbnailSize` from app preferences. Its temporary zoom is view state. Both affect thumbnails only. The separate **Delete from Photos** action checks the captured selection, resolves the assets again, and verifies each is a deletable screenshot before submitting one PhotoKit change request. Only a successful request removes items from the grid. The remote API exposes no screenshot deletion route.

### Remote access and authentication

`RemoteHTTPServer` listens on loopback port 8768. Tailscale Serve exposes it on the tailnet under `/photostory/`; the service must be running in the Mac app. The initial HTML page is available without a token so the user can enter an access code. API requests use the `X-Photo-Story-Token` header; browser tabs also identify their session for activity statistics. The service generates its access code at startup. Keep this service behind the intended Tailscale configuration: the code is an application access credential, not a replacement for a public-facing authentication system.

The browser reports service loss after the page loads. If the backend is unavailable before the first page load, the browser or proxy reports the connection failure. Remote access requires a live Mac, a running app/service, Photos authorization where applicable, and an active tailnet connection.

### CLI and updates

The running app writes access and session state into an owner-only application-support directory. The CLI reads this file and validates that the recorded app process is running. The file and counters are runtime state, not a durable audit log. `photostory update app` downloads the official release, validates its archive and app identity, stages the replacement, asks the app to quit, installs, and attempts rollback on failure. `update cli` requires a standalone CLI; a symlink into the app bundle is updated with the app instead. Old `Photolog` installations require the new CLI for the first renamed release; see the README.

## Persistence and external dependencies

- **Profiles and settings:** app-group UserDefaults; profiles include local paths and publishing configuration. Treat exports and preference files as potentially sensitive.
- **Drafts and runtime state:** application support under `PhotoStory`; runtime session data resets when the service restarts.
- **Published content:** Markdown and exported images reside in the user-selected Hugo site. OCR writes into the active content folder; it does not create a missing destination folder.
- **Photos:** PhotoKit provides assets, metadata, image data, and album changes. Access depends on macOS authorization and iCloud availability.
- **Network:** Tailscale provides the intended remote transport. GitHub is used for updates and optional publishing. The configured PaddleOCR endpoint receives screenshot data when comparison is requested.
- **Identity and permissions:** changes to bundle IDs, app-group IDs, signing, or executable names can affect Photos permission, settings migration, CLI detection, and existing update paths. Test upgrades from the previous released app before shipping such changes.

## Further reading

- [User workflows](ux-paths.md)
- [Development and testing](development.md)
- [Operations and troubleshooting](operations.md)
- [Security and data handling](security.md)
- [Feature list](features.md)
- [Release history](../HISTORY.md)
