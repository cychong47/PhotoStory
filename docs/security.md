# Security and data handling

Photo Story operates on personal photos and a user's local blog. The Mac app is the trust boundary for Photos access and local files; the remote browser is an authenticated client of that running app.

- The remote server listens on loopback and is intended to be reached through Tailscale Serve, not exposed directly to the public internet. API requests require the service access code. Anyone with that code and network access can use the remote interface; protect it accordingly.
- The CLI runtime state includes the access code and session metadata. It is written to an owner-only directory/file. Do not paste it into issues, logs, screenshots, or documentation. Restarting the service changes the code and resets runtime statistics.
- OCR with Apple Vision runs on the Mac. The comparison feature sends screenshot image data to the configured PaddleOCR service; select an endpoint you trust and use an appropriate protected network or HTTPS for remote services.
- Blog profiles and settings exports can include publishing credentials and private filesystem paths. Do not commit exports, preference files, tokens, photos, or test data to the public repository. Review generated logs and test fixtures before sharing them.
- Publishing and optional Git automation can modify the configured Hugo repository and push changes. Review the active profile and destination before saving or enabling automation.
- Releases currently use ad-hoc signing. The updater checks bundle identity and code-signature consistency, but ad-hoc signing does not establish a verified publisher identity. Changing bundle identity or signing can cause macOS to request Photos permission again.
- OCR notes and exported photos are written to the selected blog directories. Preview and comparison should not create notes or change albums. Existing OCR note files are not overwritten.

## Photos and publishing

- The Mac OCR trash action deletes originals from the Photos library and can propagate through iCloud Photos. Saved Markdown notes remain on disk. **Clear**, OCR conversion, and event merging do not delete originals. Browser clients cannot invoke this deletion action.
- When image metadata removal is enabled, processing failures stop export. Photo Story does not fall back to publishing the original image. Videos are copied unchanged and may retain metadata.
- A curation export can write files before the editor opens. Review the Hugo working tree before enabling automatic Git publishing, especially after an interrupted batch.

For a suspected credential exposure, revoke or rotate the affected credential at its provider and review any exposed history and access. Report security-sensitive issues privately to the repository maintainer when a private reporting channel is available; avoid posting secrets in public issues.
