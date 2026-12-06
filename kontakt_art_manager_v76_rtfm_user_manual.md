# Kontakt Art Manager (`v76`) — Complete User Manual (RTFM)

**Version:** `v76`  
**Platform:** macOS (Cocoa / AppKit + Core Image)  
**Target Output Directory:** `/Users/Shared/NI Resources/image/<Library Name>/`  
**Copyright:** Copyright 2026, Thorsten Quandt and Gemini | `v76`

---

## 1. Quick Start

1. **Choose Your Library Folder:** Click **Select Libraries Folder...** in the top toolbar to scan a parent folder of Kontakt libraries (or switch **Scan as:** to **`Single Library`** first to load a single library folder directly). Sample and documentation folders are skipped automatically.
2. **Find or Drop Artwork:** Select a library on the left, then click **Search Web** (or edit the search keywords and press **Return**) to fetch candidate images into RAM, step through hits with the `<` / `>` arrows or **Search More**, or drag-and-drop / choose your own image file.
3. **Frame & Add an Optional Title:** Drag inside the Tile or Banner preview to pan, scroll or use the zoom sliders to frame the shot, and—if you want text on the artwork—type a title in **Add Library Title to Picture**, select **Tile**, **Banner**, or **All** under **Apply to...**, and click **Burn Text to Pic** to commit it into the preview.
4. **Save to NI Resources:** Click **Save Tile Only** (blue), **Save Banner Only** (green), or **Save Both to Library** (red) to write the PNG files into `/Users/Shared/NI Resources/image/<Library>`.

---

## 2. Overview & Architectural Guarantees

**Kontakt Art Manager (`v76`)** is a native macOS utility built to create, preview, and install custom browser tiles and NKS2 hardware banners for Native Instruments Kontakt libraries—especially third-party and non-player libraries that do not ship with official `NI Resources` artwork.

* **Zero Web Disk Cache:** All web image searches and candidate previews run inside an ephemeral `URLSession` strictly in RAM. Nothing is cached to disk until you explicitly click a **Save** or **Batch** button.
* **Automatic Non-Destructive Backups:** Overwriting existing artwork triggers a confirmation prompt and copies previous PNGs into `/Users/Shared/NI Resources/image/<Library>/_backups/<timestamp>/` before writing new files.
* **GUI-Only Lock Badges:** Locking the Tile or Banner displays a `🔒 LOCKED` badge in the preview window only; badges are never burned into exported files.

---

## 3. Building & Launching `v76`

Assuming `KontaktArtManager-v76.swift` is in `~/Downloads` and your build script is on `~/Desktop`:

```bash
osascript -e 'tell application "Kontakt Art Manager" to quit' 2>/dev/null || true
cp ~/Downloads/KontaktArtManager-v76.swift ~/Desktop/KontaktArtManager.swift
~/Desktop/build_kontakt_art_manager-v8.sh
```

---

## 4. Interface Layout & Controls Reference

### A. Top Toolbar (Scanning & Global Controls)

| Control | Function |
| :--- | :--- |
| **Select Libraries Folder...** | Opens a folder picker to scan a parent directory of libraries (or load a single library directly when **Scan as:** is set to `Single Library`). |
| **`−` / `Scan Depth: N` / `+`** | Sets how many subfolder levels deep (`1` to `10`, default `2`) the scanner searches below your selected root folder. Changing depth automatically rescans the active root. |
| **Scan as: `Parent` / `Single Library`** | Toggle button defaulting to **`Parent`** (scans subfolders for multiple libraries). Switch to **`Single Library`** to load the exact folder you choose as one library entry without prepending its parent directory name to search queries. |
| **Export Vendor CSV** | Exports a CSV file (`Kontakt_Libraries_Vendor_Guide.csv`) listing every scanned library, detected vendor folder, installation status, and full path. |
| **Night Mode / Day Mode** | Switches the entire interface between light-grey Day Mode and dark Night Mode. |

### B. Filter Bar (`Filter List:`)

* **`All (N)`:** Displays all scanned libraries.
* **`Local (N)`:** Libraries not yet installed in `NI Resources` that already contain an image (`mst_artwork`, `wallpaper`, `artwork`, `cover`, `banner`, `logo`) inside their own folder.
* **`New (N)`:** Libraries missing both `NI Resources` artwork and local folder art.
* **`OK (N)`:** Libraries that already have `MST_artwork.png` or `NKS2_hardware_banner.png` installed in `/Users/Shared/NI Resources/image/<Library>`.

### C. Left Sidebar: Library Table & Batch Processing

* **Library Column:** Shows status tags (`[OK]`, `[Local]`, `[New]`) and library names. An asterisk (`*`) indicates a **bundle-only** folder containing `.nkr` or `.nkc` resource containers without `.nki`/`.nkm`/`.nkb` patch files.
* **Batch Column:** Checkboxes for multi-library operations:
  * **Tick Shown / Clear Ticks / Tick Local:** Quickly select or deselect visible rows.
  * **Use Existing Art:** Installs each ticked library's own local folder image into `NI Resources`.
  * **Apply Search Result to All:** Applies the currently staged preview image (and any **burned** text overlay) to every ticked library at once.

### D. Right Workspace: Search, Previews, Text Overlay & Export

#### 1. Web Image Search Row

* **Search Field:** Auto-populates with `<Vendor> <Library> Kontakt` (or `<Library> Kontakt` in `Single Library` mode). Edit freely and press **Return** or click **Search Web**.
* **Size Filter (`All` / `Medium` / `Large`):**
  * `All`: Any image dimensions.
  * `Medium`: Minimum `600 × 400` px.
  * `Large`: Minimum `1100 × 700` px.
* **Search Web / Search More:** Fetches up to 12 unseen image hits into RAM and prefetches the next 5 hits in the background. After the first search, the button switches to **Search More** to load additional pages.
* **Reset Web Search:** Clears all temporary RAM search results and restores the library's existing `NI Resources` or local artwork.
* **`<` / `>` Arrows & Counter:** Steps through loaded RAM hits (`1/12`, `2/12`, etc.).
* **Browser:** Opens the current query in your default web browser so you can drag-and-drop or save an image manually.

#### 2. Central Preview Area (Tile & Banner)

* **Browser Tile (`500 × 260` px):** Also generates `MST_plugin.png` (`268 × 132` px) on save.
* **NKS2 Hardware Banner (`1280 × 152` px):** Exports `NKS2_hardware_banner.png`.
* **Direct Manipulation:**
  * **Drag & Drop:** Drop local image files (`PNG`, `JPG`, `WebP`, `BMP`) or images dragged straight from a web browser onto either preview box.
  * **Pan:** Click and drag inside either preview box to reposition the image crop.
  * **Zoom:** Scroll with a mouse wheel/trackpad over a preview box or use the **Tile Zoom** / **Banner Zoom** sliders (`100%`–`300%`). Click **Reset** to return to `100%` centered.
  * **Lock Tile / Lock Banner:** Freezes that slot so subsequent searches, drops, or overlay edits only affect the unlocked slot.
* **Choose Image...:** Opens a standard macOS file dialog to load a local image file.
* **HiRes Scale: `ON` / `OFF`:** When `ON`, applies Core Image Lanczos upscaling (`CILanczosScaleTransform`) and luminance sharpening (`CISharpenLuminance`) to low-resolution sources so tiles and banners remain crisp.

#### 3. Add Library Title to Picture (Overlay Card)

1. **Apply to... (`Tile` / `Banner` / `All`):** Choose which preview receives the live text overlay. Selecting `Tile` or `Banner` independently preserves any previously burned overlay on the other preview.
2. **Text Field:** Type the title text you want superimposed (centered with automatic word-wrapping, auto-fit downscaling, and drop shadow).
3. **Size Dropdown (`34 pt` – `96 pt`):** Base point size scaled proportionally for Tile and Banner dimensions.
4. **Font Family Dropdown (Alphabetical):** Includes base families (`American Typewriter`, `Arial`, `Avenir Next`, `Baskerville`, `Brush Script MT`, `Chalkboard SE`, `Comic Sans MS`, `Copperplate`, `Courier New`, `Didot`, `Futura`, `Georgia`, `Gill Sans`, `Helvetica Neue`, `Impact`, `Marker Felt`, `Optima`, `Papyrus`, `Pixel (Retro)`, `Snell Roundhand`, `Trebuchet MS`, `Zapfino`).
   * *Note on `Pixel (Retro)`:* Renders on an integer pixel grid with nearest-neighbor interpolation and zero anti-aliasing for authentic retro bitmap lettering.
5. **Bold & Italic Toggles:** Control weight and slant independently of the font family (synthesizing bold stroke or italic obliqueness if a typeface lacks a native variant).
6. **Burn Text to Pic:** Commits the active text overlay into the RAM preview specification. **Important:** Unburned text in the input box is treated as a draft preview only and will **not** be written to disk until you click **Burn Text to Pic**.
7. **Revert to Original:** Clears the text overlay for the active **Apply to...** target (`Tile`, `Banner`, or `All`).

#### 4. Saving, History & URL Bar

* **Save Tile Only (Blue):** Writes `MST_artwork.png` and `MST_plugin.png`.
* **Save Banner Only (Green):** Writes `NKS2_hardware_banner.png`.
* **Save Both to Library (Red):** Writes all three PNG files (`MST_artwork.png`, `MST_plugin.png`, `NKS2_hardware_banner.png`).
* **Restore Backup:** Restores the most recent timestamped snapshot from `_backups` for the currently selected library.
* **Altered Log:** Displays a session log of every save/batch action with a **Copy List** button.
* **URL Bar & Copy URL:** Displays the active file or web source URL and copies it to the clipboard.

---

## 5. Folder Scanning Rules & Troubleshooting

### Why a Library Might Not Appear in `Parent` Mode

1. **Scan Depth Too Shallow:** Many libraries store `.nki` files inside `<Library>/Instruments/` (depth 3 from a root folder) or `<Vendor>/<Library>/Instruments/` (depth 4). Increase **Scan Depth** with `+` to `3` or `4`.
2. **Skipped Subfolders:** To keep scans fast, directories named `samples`, `sample`, `audio`, `ir`, `impulses`, `_backups`, `documentation`, and `manuals` are automatically skipped.
3. **Selecting a Library Folder Directly in `Parent` Mode:** `Parent` mode expects the folder *containing* your libraries. If you select an individual library folder while in `Parent` mode, switch **Scan as:** to **`Single Library`**.
4. **Filter Active:** If a library already has artwork, it appears under **`All`** or **`OK`**, not **`New`** or **`Local`**.

---

## 6. Open-Source & System Technologies Used

* **Apple Cocoa / AppKit & Foundation:** Native macOS windowing, tables, menus, pasteboard, and file management.
* **Core Image & CIFilter (`CILanczosScaleTransform`, `CISharpenLuminance`):** High-interpolation upscaling and luminance sharpening for previews and exported PNGs.
* **DuckDuckGo Image JSON Endpoint & Ephemeral `URLSession`:** In-memory image lookup without persistent disk caching.

---

## 7. RTFM / Non-Liability & Use-at-Your-Own-Risk Disclaimer

* **Read the Manual First (RTFM):** Review the Quick Start and workflow rules above before running single or batch writes.
* **Use Strictly at Your Own Risk:** Saving writes PNG artwork files and `_backups` subdirectories directly into `/Users/Shared/NI Resources/image/<Library>`. Always maintain independent backups of your important Kontakt libraries and verify the resulting artwork in Kontakt or Komplete Kontrol.
* **No Warranty / Limitation of Liability:** This software and documentation are provided **"as is"**, without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose, and non-infringement. In no event shall the authors or copyright holders be liable for any claim, data loss, corrupted library assets, or other damages arising from the use of this software.

---

## 8. Copyright

**Copyright 2026, Thorsten Quandt and Gemini | `v76`**