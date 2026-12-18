# Operations and troubleshooting

## Remote access

Start Photo Story as the user who owns the Photos library, then start the service in **Settings → Remote**. Configure Tailscale Serve as shown in the app or [README](../README.md), and connect to the displayed `/photostory/` address from a device on the tailnet. The app must remain running and the Mac must remain reachable.

```sh
photostory version
photostory auth
photostory stats
photostory sessions
curl -sS -o /dev/null -w 'HTTP %{http_code}\n' http://127.0.0.1:8768/
```

Run the CLI as the same macOS user as the app. The final command performs a GET of the login page; a HEAD request (`curl -I`) can return 401 and is not a valid health check. A successful GET does not confirm Photos permission or authenticated API access. If the page cannot be reached, check the app's Remote status, local port and `tailscale serve status`. If a browser reports an invalid code, get the current code again: it changes when the service restarts. Browser session durations are estimates based on heartbeats, not exact audit records.

## Curation and export

| Symptom | What to check |
| --- | --- |
| A draft has several headings | Select **Merge Events…** before creating the draft to combine groups. Check for selected photos in other events, which still add their own sections. |
| A merge is unavailable or reports changed events | Wait for the scan or export to finish. Refresh the browser to see the shared scan and choose at least two current events. Starting a fresh scan replaces manual groups and selections. |
| A photo appears twice after import | Same-named files receive distinct staging names. Remove the unwanted reference in the editor. |
| A new post or image conflicts with an existing file | Change the new post’s slug or open the original for editing. For conflicting media, rename the incoming file and add it again. |
| Image processing fails | Verify the source opens and can be decoded. Check the export folder for files written earlier in the batch before retrying. Keep metadata removal enabled for sensitive images. |

## OCR

Select screenshots, then preview/edit the recognized text or save immediately. Notes are written to the active profile's **Content** folder; an error naming a missing folder means the profile path must be corrected in Settings → Blog. Existing files are not overwritten. Only successfully saved images are added to the `OCR` album; an album error can occur after the note is already saved.

Apple Vision runs locally. Comparison with PaddleOCR requires a separately installed and running compatible service. Configure its full `/layout-parsing` URL in Settings → OCR. The selected screenshot is sent to that endpoint. The app neither installs the service nor configures its credentials. Check the endpoint and network reachability if comparison fails. Previewing or comparing does not save notes.

### Mac browser controls

- **Settings → OCR → Default thumbnail size** sets the starting size from 80 to 240 points. **Reset** restores 200. Reopen the browser to discard a temporary zoom adjustment.
- **Clear** deselects screenshots. The trash button and **⌘Delete** request deletion from the Photos library. Photo Story sends one batch and leaves confirmation to Photos. Canceling keeps the selection. If an item is unavailable, check Photos access and reload the date range before trying again.
- The Mac review sheet keeps failed items available for retry. If the folder is missing, restore it or correct the profile path. Copy unsaved edits before closing the sheet or restarting the app.

## Updates and recovery

`photostory update app` downloads the latest official GitHub release and attempts to replace and reopen the installed app. A bundled CLI follows app updates; a standalone CLI must be updated separately with `photostory update cli`. During the first migration from `Photolog.app` to `PhotoStory.app`, download the new standalone CLI as described in the README: older CLIs look for the former archive name. The updater stops if the app cannot quit and attempts to restore the previous installation if replacement or relaunch fails. Check the reported backup path if rollback fails.

macOS can request Photos access again after an identity or signing change. Approve it on the Mac or through an already configured remote desktop. A CLI cannot silently grant this permission. If an update displays an unexpected blog profile, check **Settings → Blog** before saving. Migration preserves values already stored in the new profile settings. Back up settings and drafts before attempting recovery.
