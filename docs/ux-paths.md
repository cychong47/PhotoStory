# Photo Story workflows

The Mac welcome screen starts with **Curate Photos**, followed by **Drag Photos**, **OCR Screenshots**, **New Post**, and **Browse Posts**. **Resume Draft** opens the latest autosaved draft when one exists. **Resume Curation** returns to the current scan without asking for dates again.

[Light appearance](images/welcome-light.png) · [Dark appearance](images/welcome-dark.png) · [Troubleshooting](operations.md)

```mermaid
flowchart TD
    Start[Welcome]
    Start -->|Drag Photos or New Post| Main[Main editor]
    Start -->|Browse Posts| Browse[Post list]
    Browse -->|Open a post| Editor[Separate editor window]
    Start -->|Curate Photos| Scan[Choose dates and scan]
    Scan --> Events[Events]
    Start -->|Resume Curation| Events
    Events -->|Merge Events| Events
    Events -->|Create Post or Add to Existing Post| Editor
    Start -->|OCR Screenshots| OCR[Screenshot browser]
    OCR -->|Preview OCR| Review[Review and edit text]
    Review -->|Save Notes| Notes[Markdown notes]
    OCR -->|Save Without Preview| Notes
    OCR -->|Delete from Photos| Photos[Photos library]
```

## Appearance and settings

Use the half-filled circle immediately left of the Settings gear to choose **System**, **Light**, or **Dark**. The same menu is available in curation. The gear opens four tabs for blog profiles, OCR, remote access, and updates.

## Choose a post workflow

| Goal | Start here | What happens |
| --- | --- | --- |
| Write with files from Photos or Finder | Drag Photos | The main editor opens with staged files and image links. |
| Start with text | New Post (`⌘N`) | A blank post opens in the main editor. |
| Edit a saved post | Browse Posts (`⌘B`) | The list shows the post count and highlights the hovered row. Selecting a row opens a separate editor. |
| Write from a date range | Curate Photos (`⌘K`) | Choose dates and select photos. Create Post opens a separate editor and keeps curation available. |
| Append images to an existing post | Curate Photos → Add to Existing Post | Choose the post and click **Edit**. New links appear at the bottom. The title, date, and categories stay unchanged unless edited. |

## Combine events on Mac or web

For example, a walk and dinner might appear as separate events. To keep both headings in a single draft, select photos in each event and create the draft directly. To use one heading for the day, merge the events first.

1. On Mac, choose **Merge Events…** above the event list. In a browser, scan under **Find events**, then choose **Merge Events…**.
2. Check two or more events. On Mac, the active event starts checked. Events can be on different days or separated by other events.
3. Enter a heading, or leave the field blank for **Merged Event**. Keep your existing photo picks or check **Select all photos in the merged event**.
4. Click **Merge Events**. Review the combined timeline and any selections outside the group. Those other selections will appear under their own headings.
5. Choose **Create Post** on Mac or **Create draft from selected photos** on the web. The merged heading uses the date of the earliest photo in the group. Finish saving the post on the Mac.

Merging changes the current scan only. Scanning again rebuilds the suggested events and clears selections. A merge leaves Photos originals, albums, and existing drafts untouched. See [how events are grouped](clustering-algorithm.md).

## Save, preview, and reset

- **Save** writes the post and any new attachments. The main editor shows a confirmation. A separate editor closes after a successful save and any configured Git push.
- **Preview** saves locally before opening Hugo in a browser. It skips Git automation.
- **Reset** discards the new draft and its staging files. After a save or preview, confirming Reset can also delete the newly saved post and media it created. Reused images stay in place.
- **Discard Changes** abandons unsaved edits to an existing post. Changing a post date leaves already published image files in place.

## OCR Screenshots

Choose a date range and select screenshots. The Mac action bar keeps the selection count visible as you scroll. Double-click a thumbnail to inspect the full-resolution image. Set **Settings → OCR → Default thumbnail size** to 80–240 points. **Reset** restores 200 points. Zoom changes made in the browser apply only until you leave it.

| Action | Result |
| --- | --- |
| Clear (Mac) | Deselects the screenshots. |
| Preview OCR | Opens recognized text for editing. On Mac, **Save Notes** writes the reviewed batch. On the web, save each preview separately. |
| Save Without Preview | Writes one Markdown note per successful screenshot to the active profile’s content folder. |
| Compare Both | Sends selected images to the configured PaddleOCR service and displays results alongside Apple Vision. No notes are written. |
| Delete from Photos (Mac only) | The trash button or `⌘Delete` sends the selection to Photos in a single request. Photo Story adds no extra confirmation. |

Saving a note adds its screenshot to the **OCR** album. Saving never deletes the original. **Delete from Photos** affects the library and devices using iCloud Photos. Saved notes remain on disk. See [OCR troubleshooting](operations.md#ocr).
