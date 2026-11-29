import Cocoa
import CoreImage
import Foundation

struct LibraryEntry {
    let name: String
    let path: URL
    let vendor: String
    var hasNIArtwork: Bool
    var localArtURL: URL?
    var isChecked: Bool
}

struct LogEntry {
    let time: String
    let library: String
    let action: String
    let source: String
    let dest: String
}

enum StatusFilter: Int {
    case all = 0
    case localOnly = 1
    case newOnly = 2
    case okOnly = 3
}

enum ImageSizeFilter: Int {
    case all = 0
    case medium = 1
    case large = 2
}

enum OverlayScope: Int {
    case none = 0
    case tileOnly = 1
    case bannerOnly = 2
    case both = 3
}

enum ActiveViewMode: Int {
    case workspace = 0
    case about = 1
    case help = 2
}

struct FinalizedOverlaySpec {
    var hasOverlay: Bool = false
    var title: String = ""
    var fontName: String = "Arial Bold"
    var basePointSize: CGFloat = 34.0
}

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let appVersion = "v40"

    var window: NSWindow!
    var rootContainer: NSView!
    var workspaceContainer: NSView!
    var infoPageContainer: NSView!
    var infoPageScroll: NSScrollView!
    var infoPageTextView: NSTextView!
    var infoBackBtn: NSButton!

    var tableView: NSTableView!
    var titleLabel: NSTextField!
    var metaLabel: NSTextField!
    var tileCaption: NSTextField!
    var bannerCaption: NSTextField!
    var filterTitle: NSTextField!
    var batchTitleLabel: NSTextField!
    var tileView: NSImageView!
    var bannerView: NSImageView!
    var helpLabel: NSTextField!
    var statusLabel: NSTextField!
    var checkedLabel: NSTextField!
    var aboutBtn: NSButton!
    var helpPageBtn: NSButton!
    var copyrightLabel: NSTextField!
    var scanProgressBar: NSProgressIndicator!

    // Banners & Buttons for Day/Night styling
    var topBarBg: NSView!
    var filterBarBg: NSView!
    var checkBarBg: NSView!
    var historyBarBg: NSView!
    var urlBarBg: NSView!
    var urlTitleLabel: NSTextField!
    var fileUrlField: NSTextField!
    var copyUrlBtn: NSButton!
    var helpBarBg: NSView!
    var selectFolderBtn: NSButton!
    var themeToggleBtn: NSButton!
    var hiResToggleBtn: NSButton!
    var isHiResEnhanced: Bool = true

    // Add Text Overlay Card (to the right of Tile preview, above Save Thumbnail Only)
    var addTextPanelBg: NSView!
    var addTextHeadline: NSTextField!
    var applyToLabel: NSTextField!
    var scopeTileToggleBtn: NSButton!
    var scopeBannerToggleBtn: NSButton!
    var scopeAllToggleBtn: NSButton!
    var printTitleField: NSTextField!
    var fontSizePopup: NSPopUpButton!
    var fontFamilyPopup: NSPopUpButton!
    var revertOriginalBtn: NSButton!
    var finaliseOverlayBtn: NSButton!

    // Primary Coloured Save Buttons
    var saveThumbOnlyBtn: NSButton!
    var saveBannerOnlyBtn: NSButton!
    var saveBtn: NSButton!
    var isNightMode: Bool = false
    var currentViewMode: ActiveViewMode = .workspace

    // Filter Controls
    var filterControl: NSSegmentedControl!
    var filterHintLabel: NSTextField!
    var currentFilter: StatusFilter = .all

    // Web Search Controls
    var searchField: NSTextField!
    var sizeFilterControl: NSSegmentedControl!
    var currentSizeFilter: ImageSizeFilter = .all
    var searchBtn: NSButton!
    var resetSearchBtn: NSButton!
    var prevResultBtn: NSButton!
    var nextResultBtn: NSButton!
    var resultCounterLabel: NSTextField!
    var openBrowserBtn: NSButton!

    // Hover Help Map
    var helpDescriptions: [ObjectIdentifier: String] = [:]
    var hoverMonitor: Any?
    var lastHoveredID: ObjectIdentifier?

    let niRoot = URL(fileURLWithPath: "/Users/Shared/NI Resources/image")
    let minContentSize = NSSize(width: 1410, height: 860)

    var libraries: [LibraryEntry] = []
    var filteredIndices: [Int] = []
    var selectedMainIndex: Int = -1

    // Clean original + independent finalized preview bitmaps kept in RAM
    var cleanOriginalImage: NSImage?
    var finalizedTilePreviewImage: NSImage?
    var finalizedBannerPreviewImage: NSImage?
    var finalizedTileSpec = FinalizedOverlaySpec()
    var finalizedBannerSpec = FinalizedOverlaySpec()
    var activeTargetScope: OverlayScope = .tileOnly

    var stagedImage: NSImage?
    var stagedSource: String = "None"
    var activeFileURLString: String = ""

    var logs: [LogEntry] = []
    var isScanning: Bool = false

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private lazy var ephemeralSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 7.5
        cfg.timeoutIntervalForResource = 10.0
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()

    // Web Search State + In-RAM Prefetch Cache
    var webCandidateURLs: [URL] = []
    var webThumbnailFallbacks: [String: URL] = [:]
    var prefetchedRAMImages: [String: NSImage] = [:]
    var seenWebURLStrings: Set<String> = []
    var webSearchOffset: Int = 0
    var webCandidateIndex: Int = 0
    var isSearchingWeb: Bool = false
    var activeSearchQuery: String = ""
    var activeSearchGeneration: Int = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        URLCache.shared.removeAllCachedResponses()
        try? FileManager.default.createDirectory(at: niRoot, withIntermediateDirectories: true)
        installMainMenu()
        installCustomDockIcon()
        buildUI()
        applyAppearanceMode()
        installHoverHelpMonitor()
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Show Kontakt Art Manager", action: #selector(reopenMainWindow), keyEquivalent: "o"))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Kontakt Art Manager", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu

        let windowMenuItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.zoom(_:)), keyEquivalent: ""))
        windowMenuItem.submenu = windowMenu

        NSApplication.shared.mainMenu = mainMenu
        NSApplication.shared.windowsMenu = windowMenu
    }

    @objc func reopenMainWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func installCustomDockIcon() {
        let size = NSSize(width: 512, height: 512)
        let icon = NSImage(size: size)
        icon.lockFocus()

        let canvasRect = NSRect(origin: .zero, size: size)
        let squircleRect = canvasRect.insetBy(dx: 28, dy: 28)
        let squircle = NSBezierPath(roundedRect: squircleRect, xRadius: 108, yRadius: 108)

        if let grad = NSGradient(colors: [
            NSColor(calibratedRed: 0.13, green: 0.19, blue: 0.34, alpha: 1.0),
            NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.20, alpha: 1.0)
        ]) {
            grad.draw(in: squircle, angle: -65)
        }

        NSColor.white.withAlphaComponent(0.18).setStroke()
        squircle.lineWidth = 5
        squircle.stroke()

        let cardRect = NSRect(x: 92, y: 152, width: 328, height: 208)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 24, yRadius: 24)
        if let cardGrad = NSGradient(colors: [
            NSColor(calibratedRed: 0.16, green: 0.56, blue: 0.88, alpha: 1.0),
            NSColor(calibratedRed: 0.11, green: 0.34, blue: 0.68, alpha: 1.0)
        ]) {
            cardGrad.draw(in: cardPath, angle: -45)
        }

        let wave = NSBezierPath()
        wave.move(to: NSPoint(x: 108, y: 168))
        wave.line(to: NSPoint(x: 175, y: 262))
        wave.line(to: NSPoint(x: 232, y: 215))
        wave.line(to: NSPoint(x: 302, y: 292))
        wave.line(to: NSPoint(x: 404, y: 168))
        wave.close()
        NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.18, alpha: 0.92).setFill()
        wave.fill()

        let sun = NSBezierPath(ovalIn: NSRect(x: 146, y: 288, width: 38, height: 38))
        NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.65, alpha: 0.95).setFill()
        sun.fill()

        let bannerRect = NSRect(x: 92, y: 102, width: 328, height: 34)
        let bannerPath = NSBezierPath(roundedRect: bannerRect, xRadius: 10, yRadius: 10)
        NSColor.white.withAlphaComponent(0.16).setFill()
        bannerPath.fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ]
        let label = NSAttributedString(string: "KONTAKT ART", attributes: titleAttrs)
        let labelSize = label.size()
        label.draw(at: NSPoint(x: (size.width - labelSize.width) / 2.0, y: 107))

        icon.unlockFocus()
        NSApplication.shared.applicationIconImage = icon
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            window.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = hoverMonitor {
            NSEvent.removeMonitor(monitor)
            hoverMonitor = nil
        }
        clearWebMemoryAndCache()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func registerHelp(_ view: NSView, _ text: String) {
        helpDescriptions[ObjectIdentifier(view)] = text
        view.toolTip = nil
    }

    private func installHoverHelpMonitor() {
        hoverMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.updateHoverHelp(for: event)
            return event
        }
    }

    private func updateHoverHelp(for event: NSEvent) {
        guard let win = window, win.isVisible, let contentView = win.contentView else { return }
        let loc = contentView.convert(event.locationInWindow, from: nil)
        guard contentView.bounds.contains(loc), let hitView = contentView.hitTest(loc) else {
            if lastHoveredID != nil {
                lastHoveredID = nil
                helpLabel.stringValue = "Help: Hover over any button, search bar, list, or preview box to see what it does."
            }
            return
        }

        var cursor: NSView? = hitView
        while let current = cursor {
            let oid = ObjectIdentifier(current)
            if let desc = helpDescriptions[oid] {
                if lastHoveredID != oid {
                    lastHoveredID = oid
                    helpLabel.stringValue = "Help: \(desc)"
                }
                return
            }
            cursor = current.superview
        }

        if lastHoveredID != nil {
            lastHoveredID = nil
            helpLabel.stringValue = "Help: Hover over any button, search bar, list, or preview box to see what it does."
        }
    }

    private func makeRowBanner(frame: NSRect) -> NSView {
        let box = NSView(frame: frame)
        box.wantsLayer = true
        box.layer?.borderWidth = 1.0
        box.layer?.cornerRadius = 8.0
        return box
    }

    private func symbolImage(_ name: String, accessibility: String) -> NSImage? {
        if #available(macOS 11.0, *) {
            let img = NSImage(systemSymbolName: name, accessibilityDescription: accessibility)
            img?.isTemplate = true
            return img
        }
        return nil
    }

    private func styleAppleButton(
        _ btn: NSButton,
        symbolName: String? = nil,
        fontSize: CGFloat = 12.0,
        weight: NSFont.Weight = .medium,
        iconOnly: Bool = false
    ) {
        btn.bezelStyle = .rounded
        btn.font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        if let sym = symbolName, let icon = symbolImage(sym, accessibility: btn.title.isEmpty ? sym : btn.title) {
            btn.image = icon
            btn.imagePosition = iconOnly ? .imageOnly : .imageLeading
        }
    }

    private func makeWhiteTintedIcon(symbolName: String, accessibility: String, rightShift: CGFloat = 6.0) -> NSImage? {
        guard let icon = symbolImage(symbolName, accessibility: accessibility) else { return nil }
        let paddedSize = NSSize(width: icon.size.width + rightShift, height: icon.size.height)
        let whiteIcon = NSImage(size: paddedSize)
        whiteIcon.lockFocus()
        let iconRect = NSRect(x: rightShift, y: 0, width: icon.size.width, height: icon.size.height)
        NSColor.white.set()
        iconRect.fill()
        icon.draw(in: iconRect, from: NSRect(origin: .zero, size: icon.size), operation: .destinationIn, fraction: 1.0)
        whiteIcon.unlockFocus()
        whiteIcon.isTemplate = false
        return whiteIcon
    }

    private func primaryDarkBlueColors() -> (bg: NSColor, border: NSColor) {
        return (
            NSColor(calibratedRed: 0.09, green: 0.36, blue: 0.74, alpha: 1.0),
            NSColor(calibratedRed: 0.05, green: 0.23, blue: 0.50, alpha: 1.0)
        )
    }

    private func styleColoredActionButton(
        _ btn: NSButton,
        title: String,
        symbolName: String,
        bgColor: NSColor,
        borderColor: NSColor,
        fontSize: CGFloat = 12.0
    ) {
        btn.bezelStyle = .rounded
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.backgroundColor = bgColor.cgColor
        btn.layer?.cornerRadius = 7.0
        btn.layer?.borderWidth = 1.0
        btn.layer?.borderColor = borderColor.cgColor

        let attrTitle = NSAttributedString(
            string: " \(title)",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: fontSize, weight: .bold)
            ]
        )
        btn.attributedTitle = attrTitle
        btn.attributedAlternateTitle = attrTitle
        btn.alignment = .center

        if let whiteIcon = makeWhiteTintedIcon(symbolName: symbolName, accessibility: title, rightShift: 5.0) {
            btn.image = whiteIcon
            btn.imagePosition = .imageLeading
        }
    }

    private func styleScopeToggleButton(_ btn: NSButton, selected: Bool) {
        btn.bezelStyle = .regularSquare
        btn.isBordered = false
        btn.state = selected ? .on : .off
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 6.0

        let bgColor: NSColor
        let borderColor: NSColor
        let textColor: NSColor

        if selected {
            let blues = primaryDarkBlueColors()
            bgColor = blues.bg
            borderColor = isNightMode ? NSColor.white.withAlphaComponent(0.75) : blues.border
            textColor = NSColor.white
        } else {
            if isNightMode {
                bgColor = NSColor(calibratedWhite: 0.22, alpha: 0.95)
                borderColor = NSColor.white.withAlphaComponent(0.22)
                textColor = NSColor.white.withAlphaComponent(0.88)
            } else {
                bgColor = NSColor(calibratedWhite: 0.96, alpha: 1.0)
                borderColor = NSColor(calibratedWhite: 0.68, alpha: 1.0)
                textColor = NSColor(calibratedWhite: 0.12, alpha: 1.0)
            }
        }

        btn.layer?.backgroundColor = bgColor.cgColor
        btn.layer?.borderColor = borderColor.cgColor
        btn.layer?.borderWidth = selected ? 1.5 : 1.0

        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let attr = NSAttributedString(
            string: btn.title,
            attributes: [
                .foregroundColor: textColor,
                .font: NSFont.systemFont(ofSize: 11.5, weight: selected ? .bold : .medium),
                .paragraphStyle: para
            ]
        )
        btn.attributedTitle = attr
        btn.attributedAlternateTitle = attr
    }

    private func updateScopeToggleVisuals() {
        if let b = scopeTileToggleBtn { styleScopeToggleButton(b, selected: activeTargetScope == .tileOnly) }
        if let b = scopeBannerToggleBtn { styleScopeToggleButton(b, selected: activeTargetScope == .bannerOnly) }
        if let b = scopeAllToggleBtn { styleScopeToggleButton(b, selected: activeTargetScope == .both) }
    }

    private func styleSaveButton() {
        let darkBlue = primaryDarkBlueColors()
        let lighterBlueBg = NSColor(calibratedRed: 0.28, green: 0.56, blue: 0.90, alpha: 1.0)
        let lighterBlueBorder = NSColor(calibratedRed: 0.18, green: 0.42, blue: 0.72, alpha: 1.0)

        if let folderBtn = selectFolderBtn {
            styleColoredActionButton(
                folderBtn,
                title: "Select Libraries Folder...",
                symbolName: "folder.badge.plus",
                bgColor: darkBlue.bg,
                borderColor: darkBlue.border,
                fontSize: 12.0
            )
        }
        if let sBtn = searchBtn {
            styleColoredActionButton(
                sBtn,
                title: sBtn.title,
                symbolName: (sBtn.title == "Search More") ? "plus.magnifyingglass" : "magnifyingglass",
                bgColor: darkBlue.bg,
                borderColor: darkBlue.border,
                fontSize: 12.0
            )
        }
        styleColoredActionButton(
            saveThumbOnlyBtn,
            title: "Save Thumbnail Only",
            symbolName: "photo",
            bgColor: darkBlue.bg,
            borderColor: darkBlue.border
        )
        styleColoredActionButton(
            saveBannerOnlyBtn,
            title: "Save Banner Only",
            symbolName: "rectangle.on.rectangle",
            bgColor: NSColor(calibratedRed: 0.11, green: 0.60, blue: 0.28, alpha: 1.0),
            borderColor: NSColor(calibratedRed: 0.06, green: 0.40, blue: 0.18, alpha: 1.0)
        )
        styleColoredActionButton(
            saveBtn,
            title: "Save Both to Library",
            symbolName: "square.and.arrow.down.fill",
            bgColor: NSColor(calibratedRed: 0.78, green: 0.14, blue: 0.16, alpha: 1.0),
            borderColor: NSColor(calibratedRed: 0.55, green: 0.08, blue: 0.10, alpha: 1.0)
        )
        styleColoredActionButton(
            finaliseOverlayBtn,
            title: "Finalise",
            symbolName: "checkmark.seal.fill",
            bgColor: lighterBlueBg,
            borderColor: lighterBlueBorder,
            fontSize: 11.5
        )
        updateScopeToggleVisuals()
        refreshInfoPageContent()
    }

    private func buildUI() {
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: minContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Kontakt Art Manager (\(appVersion))"
        window.delegate = self
        window.contentMinSize = minContentSize
        window.minSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: minContentSize)).size
        window.isReleasedWhenClosed = true
        window.acceptsMouseMovedEvents = true
        window.center()

        rootContainer = NSView(frame: NSRect(origin: .zero, size: minContentSize))
        rootContainer.autoresizingMask = [.width, .height]
        rootContainer.wantsLayer = true
        window.contentView = rootContainer

        topBarBg = makeRowBanner(frame: NSRect(x: 14, y: 806, width: 1382, height: 40))
        topBarBg.autoresizingMask = [.width, .minYMargin]
        rootContainer.addSubview(topBarBg)

        selectFolderBtn = NSButton(title: "Select Libraries Folder...", target: self, action: #selector(selectFolder))
        selectFolderBtn.frame = NSRect(x: 8, y: 5, width: 218, height: 30)
        registerHelp(selectFolderBtn, "Choose your root Kontakt libraries folder to scan for .nki/.nkm/.nkb libraries.")
        topBarBg.addSubview(selectFolderBtn)

        let csvBtn = NSButton(title: "Export Vendor CSV", target: self, action: #selector(exportVendorCSV))
        csvBtn.frame = NSRect(x: 234, y: 5, width: 170, height: 30)
        styleAppleButton(csvBtn, symbolName: "tablecells")
        registerHelp(csvBtn, "Save a CSV spreadsheet listing all scanned libraries, vendor folders, and artwork status.")
        topBarBg.addSubview(csvBtn)

        hiResToggleBtn = NSButton(title: "HiRes Scale: ON", target: self, action: #selector(toggleHiResScale))
        hiResToggleBtn.frame = NSRect(x: 412, y: 5, width: 145, height: 30)
        styleAppleButton(hiResToggleBtn, symbolName: "sparkles", fontSize: 12, weight: .semibold)
        registerHelp(hiResToggleBtn, "Upscale and sharpen low-resolution or soft source images so tiles and banners look crisp.")
        topBarBg.addSubview(hiResToggleBtn)

        themeToggleBtn = NSButton(title: "Night Mode", target: self, action: #selector(toggleDayNight))
        themeToggleBtn.frame = NSRect(x: 1256, y: 5, width: 118, height: 30)
        themeToggleBtn.autoresizingMask = [.minXMargin]
        styleAppleButton(themeToggleBtn, symbolName: "moon.fill", fontSize: 12, weight: .semibold)
        registerHelp(themeToggleBtn, "Switch between light-grey Day Mode and dark Night Mode.")
        topBarBg.addSubview(themeToggleBtn)

        filterBarBg = makeRowBanner(frame: NSRect(x: 14, y: 756, width: 1382, height: 40))
        filterBarBg.autoresizingMask = [.width, .minYMargin]
        rootContainer.addSubview(filterBarBg)

        filterTitle = NSTextField(labelWithString: "Filter List:")
        filterTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        filterTitle.frame = NSRect(x: 10, y: 11, width: 68, height: 18)
        filterBarBg.addSubview(filterTitle)

        filterControl = NSSegmentedControl(
            labels: ["All (0)", "Local (0)", "New (0)", "OK (0)"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(filterChanged(_:))
        )
        filterControl.selectedSegment = 0
        filterControl.segmentDistribution = .fit
        filterControl.frame = NSRect(x: 80, y: 7, width: 410, height: 26)
        registerHelp(filterControl, "Filter the library list below: All libraries, [Local] folder images ready, [New] missing art, or [OK] already installed.")
        filterBarBg.addSubview(filterControl)

        filterHintLabel = NSTextField(labelWithString: "[Local]: image in folder | [New]: needs art | [OK]: installed in NI Resources")
        filterHintLabel.font = NSFont.systemFont(ofSize: 11.5)
        filterHintLabel.lineBreakMode = .byTruncatingTail
        filterHintLabel.frame = NSRect(x: 502, y: 11, width: 868, height: 18)
        filterBarBg.addSubview(filterHintLabel)

        workspaceContainer = NSView(frame: NSRect(x: 0, y: 78, width: 1410, height: 672))
        workspaceContainer.autoresizingMask = [.width, .height]
        rootContainer.addSubview(workspaceContainer)

        let scroll = NSScrollView(frame: NSRect(x: 14, y: 144, width: 420, height: 524))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.autoresizingMask = [.height]

        tableView = NSTableView(frame: scroll.bounds)
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 24

        let libCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("lib"))
        libCol.title = "Library"
        libCol.width = 344
        libCol.headerCell.alignment = .left
        tableView.addTableColumn(libCol)

        let batchCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("batch"))
        batchCol.title = "Batch"
        batchCol.width = 56
        batchCol.headerCell.alignment = .center
        tableView.addTableColumn(batchCol)

        tableView.dataSource = self
        tableView.delegate = self
        scroll.documentView = tableView
        registerHelp(scroll, "Click a library name to preview/edit it on the right; tick its Batch box on the right side to include it in batch actions below.")
        workspaceContainer.addSubview(scroll)

        checkBarBg = makeRowBanner(frame: NSRect(x: 14, y: 6, width: 420, height: 128))
        checkBarBg.autoresizingMask = [.maxYMargin]
        workspaceContainer.addSubview(checkBarBg)

        batchTitleLabel = NSTextField(labelWithString: "Batch Processing (for Libraries Ticked in the Batch Column):")
        batchTitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        batchTitleLabel.frame = NSRect(x: 10, y: 103, width: 400, height: 17)
        checkBarBg.addSubview(batchTitleLabel)

        let allBtn = NSButton(title: "Tick Shown", target: self, action: #selector(checkAllVisible))
        allBtn.frame = NSRect(x: 8, y: 72, width: 108, height: 24)
        styleAppleButton(allBtn, symbolName: "checkmark.square", fontSize: 11.5)
        registerHelp(allBtn, "Tick the Batch checkbox for every library currently shown under your active filter.")
        checkBarBg.addSubview(allBtn)

        let noneBtn = NSButton(title: "Clear Ticks", target: self, action: #selector(uncheckAll))
        noneBtn.frame = NSRect(x: 120, y: 72, width: 106, height: 24)
        styleAppleButton(noneBtn, symbolName: "square", fontSize: 11.5)
        registerHelp(noneBtn, "Uncheck all Batch checkboxes across every library.")
        checkBarBg.addSubview(noneBtn)

        let missingLocalBtn = NSButton(title: "Tick Local", target: self, action: #selector(checkNeedsWithLocal))
        missingLocalBtn.frame = NSRect(x: 230, y: 72, width: 108, height: 24)
        styleAppleButton(missingLocalBtn, symbolName: "photo", fontSize: 11.5)
        registerHelp(missingLocalBtn, "Automatically tick all visible [Local] libraries that have an image inside their own folder.")
        checkBarBg.addSubview(missingLocalBtn)

        checkedLabel = NSTextField(labelWithString: "0 Ticked")
        checkedLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
        checkedLabel.alignment = .right
        checkedLabel.frame = NSRect(x: 342, y: 75, width: 70, height: 18)
        registerHelp(checkedLabel, "Number of libraries currently ticked in the Batch column.")
        checkBarBg.addSubview(checkedLabel)

        let applyLocalBtn = NSButton(title: "Use Existing Art", target: self, action: #selector(applyLocalToChecked))
        applyLocalBtn.frame = NSRect(x: 8, y: 40, width: 404, height: 26)
        styleAppleButton(applyLocalBtn, symbolName: "photo.on.rectangle", fontSize: 12)
        registerHelp(applyLocalBtn, "For every ticked library, install the image already inside that library's own folder into NI Resources.")
        checkBarBg.addSubview(applyLocalBtn)

        let applyStagedBtn = NSButton(title: "Apply Search Result to All", target: self, action: #selector(applyStagedToChecked))
        applyStagedBtn.frame = NSRect(x: 8, y: 8, width: 404, height: 26)
        styleAppleButton(applyStagedBtn, symbolName: "doc.on.doc", fontSize: 12)
        registerHelp(applyStagedBtn, "Copy the single image currently shown in the right-hand preview pane to every ticked library.")
        checkBarBg.addSubview(applyStagedBtn)

        titleLabel = NSTextField(labelWithString: "Select a Kontakt Libraries Folder")
        titleLabel.font = NSFont.systemFont(ofSize: 19, weight: .bold)
        titleLabel.frame = NSRect(x: 454, y: 634, width: 930, height: 26)
        titleLabel.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(titleLabel)

        metaLabel = NSTextField(labelWithString: "")
        metaLabel.font = NSFont.systemFont(ofSize: 12)
        metaLabel.lineBreakMode = .byTruncatingMiddle
        metaLabel.frame = NSRect(x: 454, y: 610, width: 930, height: 20)
        metaLabel.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(metaLabel)

        searchField = NSTextField(frame: NSRect(x: 454, y: 572, width: 220, height: 24))
        searchField.placeholderString = "Search terms (edit & search)..."
        searchField.target = self
        searchField.action = #selector(searchWebArtwork)
        searchField.autoresizingMask = [.minYMargin]
        registerHelp(searchField, "Edit search keywords for the selected library and press Return or click Search Web.")
        workspaceContainer.addSubview(searchField)

        sizeFilterControl = NSSegmentedControl(
            labels: ["All", "Medium", "Large"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(sizeFilterChanged(_:))
        )
        sizeFilterControl.selectedSegment = 0
        sizeFilterControl.segmentDistribution = .fit
        sizeFilterControl.frame = NSRect(x: 680, y: 571, width: 162, height: 26)
        sizeFilterControl.autoresizingMask = [.minYMargin]
        registerHelp(sizeFilterControl, "Minimum image size filter: All, Medium (at least 600x400 px), or Large (at least 1100x700 px).")
        workspaceContainer.addSubview(sizeFilterControl)

        searchBtn = NSButton(title: "Search Web", target: self, action: #selector(searchWebArtwork))
        searchBtn.frame = NSRect(x: 848, y: 569, width: 118, height: 30)
        searchBtn.autoresizingMask = [.minYMargin]
        registerHelp(searchBtn, "Search the web in RAM with fast prefetching; changes to Search More to load additional unseen hits.")
        workspaceContainer.addSubview(searchBtn)

        resetSearchBtn = NSButton(title: "Reset Web Search", target: self, action: #selector(resetWebSearchClicked))
        resetSearchBtn.frame = NSRect(x: 972, y: 569, width: 146, height: 30)
        resetSearchBtn.autoresizingMask = [.minYMargin]
        resetSearchBtn.isEnabled = false
        styleAppleButton(resetSearchBtn, symbolName: "arrow.counterclockwise", fontSize: 11.5)
        registerHelp(resetSearchBtn, "Reset search results back to 0, clear temporary search memory, and restore the library's own preview.")
        workspaceContainer.addSubview(resetSearchBtn)

        prevResultBtn = NSButton(title: "", target: self, action: #selector(prevWebCandidate))
        prevResultBtn.frame = NSRect(x: 1124, y: 569, width: 32, height: 30)
        prevResultBtn.autoresizingMask = [.minYMargin]
        prevResultBtn.isEnabled = false
        styleAppleButton(prevResultBtn, symbolName: "chevron.left", iconOnly: true)
        registerHelp(prevResultBtn, "Show the previous web search image hit.")
        workspaceContainer.addSubview(prevResultBtn)

        nextResultBtn = NSButton(title: "", target: self, action: #selector(nextWebCandidate))
        nextResultBtn.frame = NSRect(x: 1160, y: 569, width: 32, height: 30)
        nextResultBtn.autoresizingMask = [.minYMargin]
        nextResultBtn.isEnabled = false
        styleAppleButton(nextResultBtn, symbolName: "chevron.right", iconOnly: true)
        registerHelp(nextResultBtn, "Show the next web search image hit.")
        workspaceContainer.addSubview(nextResultBtn)

        resultCounterLabel = NSTextField(labelWithString: "")
        resultCounterLabel.font = NSFont.systemFont(ofSize: 11)
        resultCounterLabel.alignment = .center
        resultCounterLabel.frame = NSRect(x: 1196, y: 574, width: 42, height: 20)
        resultCounterLabel.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(resultCounterLabel)

        openBrowserBtn = NSButton(title: "Browser", target: self, action: #selector(openSearchInBrowser))
        openBrowserBtn.frame = NSRect(x: 1244, y: 569, width: 102, height: 30)
        openBrowserBtn.autoresizingMask = [.minYMargin]
        styleAppleButton(openBrowserBtn, symbolName: "safari", fontSize: 12)
        registerHelp(openBrowserBtn, "Open this image search in your default web browser so you can drag or save any image manually.")
        workspaceContainer.addSubview(openBrowserBtn)

        tileCaption = NSTextField(labelWithString: "Browser Tile (500 x 260) — Drag an Image Onto the Box or Click Choose Image:")
        tileCaption.font = NSFont.systemFont(ofSize: 12)
        tileCaption.frame = NSRect(x: 454, y: 540, width: 548, height: 20)
        tileCaption.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(tileCaption)

        tileView = NSImageView(frame: NSRect(x: 454, y: 242, width: 548, height: 292))
        tileView.imageScaling = .scaleAxesIndependently
        tileView.animates = false
        tileView.wantsLayer = true
        tileView.layer?.borderWidth = 1
        tileView.layer?.cornerRadius = 8.0
        tileView.isEditable = true
        tileView.autoresizingMask = [.minYMargin]
        registerHelp(tileView, "Preview of the Kontakt browser tile. You can drag and drop any image file directly onto this box.")
        workspaceContainer.addSubview(tileView)

        addTextPanelBg = makeRowBanner(frame: NSRect(x: 1014, y: 314, width: 382, height: 234))
        addTextPanelBg.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(addTextPanelBg)

        addTextHeadline = NSTextField(labelWithString: "Add Library Title to Picture")
        addTextHeadline.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        addTextHeadline.frame = NSRect(x: 12, y: 204, width: 358, height: 20)
        addTextPanelBg.addSubview(addTextHeadline)

        applyToLabel = NSTextField(labelWithString: "Apply to...")
        applyToLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        applyToLabel.frame = NSRect(x: 12, y: 173, width: 82, height: 20)
        addTextPanelBg.addSubview(applyToLabel)

        scopeTileToggleBtn = NSButton(title: "Tile", target: self, action: #selector(selectScopeTile))
        scopeTileToggleBtn.setButtonType(.toggle)
        scopeTileToggleBtn.frame = NSRect(x: 96, y: 170, width: 88, height: 26)
        registerHelp(scopeTileToggleBtn, "Select Tile preview to edit/preview text on the tile without altering a previously finalised banner.")
        addTextPanelBg.addSubview(scopeTileToggleBtn)

        scopeBannerToggleBtn = NSButton(title: "Banner", target: self, action: #selector(selectScopeBanner))
        scopeBannerToggleBtn.setButtonType(.toggle)
        scopeBannerToggleBtn.frame = NSRect(x: 190, y: 170, width: 88, height: 26)
        registerHelp(scopeBannerToggleBtn, "Select Banner preview to edit/preview text on the banner without altering a previously finalised tile.")
        addTextPanelBg.addSubview(scopeBannerToggleBtn)

        scopeAllToggleBtn = NSButton(title: "All", target: self, action: #selector(selectScopeAll))
        scopeAllToggleBtn.setButtonType(.toggle)
        scopeAllToggleBtn.frame = NSRect(x: 284, y: 170, width: 86, height: 26)
        registerHelp(scopeAllToggleBtn, "Select All to apply and preview text changes on both Tile and Banner.")
        addTextPanelBg.addSubview(scopeAllToggleBtn)

        printTitleField = NSTextField(frame: NSRect(x: 12, y: 134, width: 358, height: 24))
        printTitleField.placeholderString = "Optional print text (click Finalise to enable)..."
        printTitleField.target = self
        printTitleField.action = #selector(liveOverlaySettingsChanged)
        registerHelp(printTitleField, "Enter text and click Finalise to superimpose it on save; left blank or unfinalised, save writes the clean picture.")
        addTextPanelBg.addSubview(printTitleField)

        fontSizePopup = NSPopUpButton(frame: NSRect(x: 12, y: 98, width: 118, height: 26), pullsDown: false)
        fontSizePopup.addItems(withTitles: [
            "Size: 34 pt",
            "Size: 40 pt",
            "Size: 48 pt",
            "Size: 56 pt",
            "Size: 64 pt",
            "Size: 72 pt",
            "Size: 84 pt",
            "Size: 96 pt"
        ])
        fontSizePopup.selectItem(at: 0)
        fontSizePopup.font = NSFont.systemFont(ofSize: 11.5)
        fontSizePopup.target = self
        fontSizePopup.action = #selector(liveOverlaySettingsChanged)
        registerHelp(fontSizePopup, "Choose print size starting at 34 pt and going higher; updates the selected preview immediately.")
        addTextPanelBg.addSubview(fontSizePopup)

        fontFamilyPopup = NSPopUpButton(frame: NSRect(x: 136, y: 98, width: 234, height: 26), pullsDown: false)
        fontFamilyPopup.addItems(withTitles: [
            "Arial Bold",
            "Arial",
            "Helvetica Neue Bold",
            "Futura Bold",
            "Avenir Next Bold",
            "Impact",
            "Georgia Bold"
        ])
        fontFamilyPopup.selectItem(at: 0)
        fontFamilyPopup.font = NSFont.systemFont(ofSize: 11.5)
        fontFamilyPopup.target = self
        fontFamilyPopup.action = #selector(liveOverlaySettingsChanged)
        registerHelp(fontFamilyPopup, "Choose font typeface; updates the selected preview immediately.")
        addTextPanelBg.addSubview(fontFamilyPopup)

        revertOriginalBtn = NSButton(title: "Revert to Original", target: self, action: #selector(revertOverlayToOriginal))
        revertOriginalBtn.frame = NSRect(x: 12, y: 14, width: 176, height: 30)
        styleAppleButton(revertOriginalBtn, symbolName: "arrow.uturn.backward", fontSize: 11.5)
        registerHelp(revertOriginalBtn, "Clear text overlay for the currently selected 'Apply to...' target (Tile, Banner, or All).")
        addTextPanelBg.addSubview(revertOriginalBtn)

        finaliseOverlayBtn = NSButton(title: "Finalise", target: self, action: #selector(finaliseTextOverlay))
        finaliseOverlayBtn.frame = NSRect(x: 194, y: 14, width: 176, height: 30)
        registerHelp(finaliseOverlayBtn, "Finalise the current preview state into RAM so Save buttons include the text overlay.")
        addTextPanelBg.addSubview(finaliseOverlayBtn)

        saveThumbOnlyBtn = NSButton(title: "Save Thumbnail Only", target: self, action: #selector(saveThumbnailOnly))
        saveThumbOnlyBtn.frame = NSRect(x: 1014, y: 262, width: 205, height: 34)
        saveThumbOnlyBtn.autoresizingMask = [.minYMargin]
        registerHelp(saveThumbOnlyBtn, "Writes only the thumbnail files (MST_artwork.png and MST_plugin.png) to NI Resources.")
        workspaceContainer.addSubview(saveThumbOnlyBtn)

        bannerCaption = NSTextField(labelWithString: "NKS2 Hardware Banner (1280 x 152 Preview):")
        bannerCaption.font = NSFont.systemFont(ofSize: 12)
        bannerCaption.frame = NSRect(x: 454, y: 208, width: 548, height: 20)
        bannerCaption.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(bannerCaption)

        bannerView = NSImageView(frame: NSRect(x: 454, y: 158, width: 548, height: 44))
        bannerView.imageScaling = .scaleAxesIndependently
        bannerView.wantsLayer = true
        bannerView.layer?.borderWidth = 1
        bannerView.layer?.cornerRadius = 8.0
        bannerView.autoresizingMask = [.minYMargin]
        registerHelp(bannerView, "Preview of the 1280 x 152 NKS2 hardware banner generated automatically from the staged image.")
        workspaceContainer.addSubview(bannerView)

        saveBannerOnlyBtn = NSButton(title: "Save Banner Only", target: self, action: #selector(saveBannerOnly))
        saveBannerOnlyBtn.frame = NSRect(x: 1014, y: 163, width: 205, height: 34)
        saveBannerOnlyBtn.autoresizingMask = [.minYMargin]
        registerHelp(saveBannerOnlyBtn, "Writes only NKS2_hardware_banner.png to NI Resources.")
        workspaceContainer.addSubview(saveBannerOnlyBtn)

        let chooseImgBtn = NSButton(title: "Choose Image...", target: self, action: #selector(chooseImage))
        chooseImgBtn.frame = NSRect(x: 454, y: 112, width: 155, height: 32)
        chooseImgBtn.autoresizingMask = [.minYMargin]
        styleAppleButton(chooseImgBtn, symbolName: "photo.badge.plus")
        registerHelp(chooseImgBtn, "Pick an image file (PNG, JPG, WebP, BMP) from your Mac to preview for the selected library.")
        workspaceContainer.addSubview(chooseImgBtn)

        saveBtn = NSButton(title: "Save Both to Library", target: self, action: #selector(saveSelected))
        saveBtn.frame = NSRect(x: 617, y: 112, width: 205, height: 32)
        saveBtn.autoresizingMask = [.minYMargin]
        registerHelp(saveBtn, "Writes MST_artwork, MST_plugin & NKS2 banner to /Users/Shared/NI Resources/image/<Library> (auto-backs up previous files).")
        workspaceContainer.addSubview(saveBtn)

        historyBarBg = makeRowBanner(frame: NSRect(x: 454, y: 58, width: 942, height: 40))
        historyBarBg.autoresizingMask = [.minYMargin]
        workspaceContainer.addSubview(historyBarBg)

        let undoBtn = NSButton(title: "Restore Backup", target: self, action: #selector(restoreBackup))
        undoBtn.frame = NSRect(x: 8, y: 5, width: 152, height: 30)
        styleAppleButton(undoBtn, symbolName: "clock.arrow.circlepath")
        registerHelp(undoBtn, "Revert the currently highlighted library's artwork back to its most recent snapshot in _backups.")
        historyBarBg.addSubview(undoBtn)

        let logBtn = NSButton(title: "Altered Log", target: self, action: #selector(showAlteredLog))
        logBtn.frame = NSRect(x: 168, y: 5, width: 130, height: 30)
        styleAppleButton(logBtn, symbolName: "list.bullet.rectangle")
        registerHelp(logBtn, "View or copy the session log of all libraries whose artwork was saved or batch-updated.")
        historyBarBg.addSubview(logBtn)

        urlBarBg = makeRowBanner(frame: NSRect(x: 454, y: 18, width: 942, height: 28))
        urlBarBg.autoresizingMask = [.width, .maxYMargin]
        workspaceContainer.addSubview(urlBarBg)

        urlTitleLabel = NSTextField(labelWithString: "URL:")
        urlTitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        urlTitleLabel.frame = NSRect(x: 10, y: 5, width: 34, height: 18)
        urlBarBg.addSubview(urlTitleLabel)

        fileUrlField = NSTextField(labelWithString: "")
        fileUrlField.font = NSFont.systemFont(ofSize: 11)
        fileUrlField.lineBreakMode = .byTruncatingMiddle
        fileUrlField.isSelectable = true
        fileUrlField.frame = NSRect(x: 44, y: 5, width: 768, height: 18)
        fileUrlField.autoresizingMask = [.width]
        registerHelp(fileUrlField, "URL or file path of the currently staged image or selected NI library resource.")
        urlBarBg.addSubview(fileUrlField)

        copyUrlBtn = NSButton(title: "Copy URL", target: self, action: #selector(copyActiveURL))
        copyUrlBtn.frame = NSRect(x: 818, y: 2, width: 116, height: 24)
        copyUrlBtn.autoresizingMask = [.minXMargin]
        styleAppleButton(copyUrlBtn, symbolName: "doc.on.clipboard", fontSize: 11, weight: .medium)
        registerHelp(copyUrlBtn, "Copy the displayed file or image URL to the clipboard.")
        urlBarBg.addSubview(copyUrlBtn)

        infoPageContainer = NSView(frame: NSRect(x: 14, y: 84, width: 1382, height: 664))
        infoPageContainer.autoresizingMask = [.width, .height]
        infoPageContainer.wantsLayer = true
        infoPageContainer.layer?.cornerRadius = 8.0
        infoPageContainer.layer?.borderWidth = 1.0
        infoPageContainer.isHidden = true
        rootContainer.addSubview(infoPageContainer)

        infoBackBtn = NSButton(title: "Back to Work View", target: self, action: #selector(returnToWorkspaceView))
        infoBackBtn.frame = NSRect(x: 16, y: 616, width: 175, height: 32)
        styleAppleButton(infoBackBtn, symbolName: "chevron.backward", fontSize: 12.5, weight: .semibold)
        infoPageContainer.addSubview(infoBackBtn)

        infoPageScroll = NSScrollView(frame: NSRect(x: 16, y: 16, width: 1350, height: 590))
        infoPageScroll.hasVerticalScroller = true
        infoPageScroll.borderType = .bezelBorder
        infoPageScroll.autoresizingMask = [.width, .height]

        infoPageTextView = NSTextView(frame: infoPageScroll.bounds)
        infoPageTextView.isEditable = false
        infoPageTextView.isSelectable = true
        infoPageTextView.textContainerInset = NSSize(width: 24, height: 20)
        infoPageScroll.documentView = infoPageTextView
        infoPageContainer.addSubview(infoPageScroll)

        helpBarBg = makeRowBanner(frame: NSRect(x: 14, y: 44, width: 1382, height: 28))
        helpBarBg.autoresizingMask = [.width]
        rootContainer.addSubview(helpBarBg)

        helpLabel = NSTextField(labelWithString: "Help: Hover over any button, search bar, list, or preview box to see what it does.")
        helpLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        helpLabel.lineBreakMode = .byTruncatingTail
        helpLabel.frame = NSRect(x: 10, y: 5, width: 1362, height: 18)
        helpLabel.autoresizingMask = [.width]
        helpBarBg.addSubview(helpLabel)

        scanProgressBar = NSProgressIndicator(frame: NSRect(x: 14, y: 31, width: 1382, height: 8))
        scanProgressBar.style = .bar
        scanProgressBar.isIndeterminate = true
        scanProgressBar.isHidden = true
        scanProgressBar.autoresizingMask = [.width]
        rootContainer.addSubview(scanProgressBar)

        statusLabel = NSTextField(labelWithString: "Ready. Search previews stay strictly in RAM (zero disk cache); only saved PNGs are written to NI Resources.")
        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.frame = NSRect(x: 16, y: 8, width: 938, height: 18)
        statusLabel.autoresizingMask = [.width]
        rootContainer.addSubview(statusLabel)

        aboutBtn = NSButton(title: "About", target: self, action: #selector(showAboutPage))
        aboutBtn.frame = NSRect(x: 964, y: 5, width: 74, height: 24)
        aboutBtn.autoresizingMask = [.minXMargin]
        styleAppleButton(aboutBtn, symbolName: "info.circle", fontSize: 11, weight: .medium)
        registerHelp(aboutBtn, "Switch the work area to the About page (headline, open-source technologies, RTFM disclaimer, copyright).")
        rootContainer.addSubview(aboutBtn)

        helpPageBtn = NSButton(title: "Help", target: self, action: #selector(showHelpPage))
        helpPageBtn.frame = NSRect(x: 1042, y: 5, width: 70, height: 24)
        helpPageBtn.autoresizingMask = [.minXMargin]
        styleAppleButton(helpPageBtn, symbolName: "questionmark.circle", fontSize: 11, weight: .medium)
        registerHelp(helpPageBtn, "Switch the work area to a concise Help guide with Quick Start and Extended Functions.")
        rootContainer.addSubview(helpPageBtn)

        copyrightLabel = NSTextField(labelWithString: "Copyright 2026, Thorsten Quandt and Gemini | \(appVersion)")
        copyrightLabel.font = NSFont.systemFont(ofSize: 11)
        copyrightLabel.alignment = .right
        copyrightLabel.frame = NSRect(x: 1116, y: 8, width: 280, height: 18)
        copyrightLabel.autoresizingMask = [.minXMargin]
        rootContainer.addSubview(copyrightLabel)

        styleSaveButton()
        window.makeKeyAndOrderFront(nil)
    }

    private func setViewMode(_ mode: ActiveViewMode) {
        currentViewMode = mode
        let showingInfo = (mode != .workspace)
        workspaceContainer?.isHidden = showingInfo
        infoPageContainer?.isHidden = !showingInfo
        refreshInfoPageContent()
        if mode == .workspace {
            statusLabel.stringValue = "Returned to Work View."
        } else if mode == .about {
            statusLabel.stringValue = "Viewing About Page. Click Back to Work View to Return."
        } else {
            statusLabel.stringValue = "Viewing Help Page. Click Back to Work View to Return."
        }
    }

    @objc func showAboutPage() {
        setViewMode(.about)
    }

    @objc func showHelpPage() {
        setViewMode(.help)
    }

    @objc func returnToWorkspaceView() {
        setViewMode(.workspace)
    }

    private func refreshInfoPageContent() {
        let primary = isNightMode ? NSColor.white.withAlphaComponent(0.94) : NSColor(calibratedWhite: 0.10, alpha: 1.0)
        let secondary = isNightMode ? NSColor.white.withAlphaComponent(0.76) : NSColor(calibratedWhite: 0.28, alpha: 1.0)
        let cardBg = isNightMode
            ? NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.22, alpha: 1.0)
            : NSColor(calibratedWhite: 0.98, alpha: 1.0)
        let borderCol = isNightMode
            ? NSColor.white.withAlphaComponent(0.20)
            : NSColor(calibratedWhite: 0.72, alpha: 1.0)

        infoPageContainer?.layer?.backgroundColor = cardBg.cgColor
        infoPageContainer?.layer?.borderColor = borderCol.cgColor
        infoPageTextView?.backgroundColor = cardBg

        let out = NSMutableAttributedString()

        let headlinePara = NSMutableParagraphStyle()
        headlinePara.paragraphSpacing = 10.0

        let sectionPara = NSMutableParagraphStyle()
        sectionPara.paragraphSpacingBefore = 8.0
        sectionPara.paragraphSpacing = 6.0

        let blockPara = NSMutableParagraphStyle()
        blockPara.lineSpacing = 4.0
        blockPara.paragraphSpacing = 16.0

        let headlineAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 24, weight: .bold),
            .foregroundColor: primary,
            .paragraphStyle: headlinePara
        ]
        let sectionAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16.5, weight: .bold),
            .foregroundColor: primary,
            .paragraphStyle: sectionPara
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14.5, weight: .regular),
            .foregroundColor: secondary,
            .paragraphStyle: blockPara
        ]

        if currentViewMode == .about {
            out.append(NSAttributedString(string: "Kontakt Art Manager (\(appVersion)) — About\n\n", attributes: headlineAttrs))

            out.append(NSAttributedString(string: "Open-Source Technologies Used\n", attributes: sectionAttrs))
            out.append(NSAttributedString(string: """
• Apple Cocoa / AppKit & Foundation for native macOS windowing, tables, menus, pasteboard, and file management.
• Core Image & CIFilter (CISharpenLuminance) paired with high-interpolation scaling for cleaner previews and exports.
• DuckDuckGo Image JSON endpoint and an ephemeral URLSession for in-memory image lookup without persistent disk caching.

""", attributes: bodyAttrs))

            out.append(NSAttributedString(string: "RTFM / Use-at-Your-Own-Risk Disclaimer\n", attributes: sectionAttrs))
            out.append(NSAttributedString(string: """
• Read the manual and help first, and use this application strictly at your own risk.
• Saving writes artwork files into /Users/Shared/NI Resources/image/<Library>; always keep backups of important libraries and check your results in Kontakt or Komplete Kontrol.
• Provided as-is without warranty of any kind, express or implied, including fitness for a particular purpose or non-infringement.

""", attributes: bodyAttrs))

            out.append(NSAttributedString(string: "Copyright\n", attributes: sectionAttrs))
            out.append(NSAttributedString(string: "Copyright 2026, Thorsten Quandt and Gemini | \(appVersion)\n", attributes: bodyAttrs))
        } else {
            out.append(NSAttributedString(string: "Kontakt Art Manager (\(appVersion)) — Help\n\n", attributes: headlineAttrs))

            out.append(NSAttributedString(string: "Quick Start\n", attributes: sectionAttrs))
            out.append(NSAttributedString(string: """
1. First choose your library folder using the "Select Libraries Folder..." button on top, then the app scans for Kontakt libraries while skipping sample folders.
2. Then search the web for pictures (or pick/drop your own image) using the search function below the large library title, and step through results with the arrows or Search More.
3. Add a title using the "Add Library Title to Picture" box if you want text on the artwork, pick Tile, Banner, or All under "Apply to...", and click Finalise to lock it into the preview.
4. Save either the thumbnail only (blue), the banner only (green), or both to the library (red).

""", attributes: bodyAttrs))

            out.append(NSAttributedString(string: "Extended Functions\n", attributes: sectionAttrs))
            out.append(NSAttributedString(string: """
• Filter List (All / Local / New / OK): Show all scanned libraries, only libraries that already have an image in their own folder ([Local]), libraries still missing artwork ([New]), or libraries already set up in NI Resources ([OK]).
• Web Size Filter (All / Medium / Large): Filter web search results by minimum image size so you can skip small pictures when you want sharper artwork.
• HiRes Scale: Smoothly upscales and sharpens soft or smaller source images so tiles and banners look cleaner.
• Revert to Original: Clears any text overlay on the selected target (Tile, Banner, or All) and brings back the clean picture.
• Batch Processing: Tick libraries in the Batch column, then apply existing folder art or the current staged image to all ticked libraries at once.
• Restore Backup & Altered Log: Undo the last artwork save for the selected library from _backups, or view and copy a list of everything changed in this session.
• Export Vendor CSV & Copy URL: Save a spreadsheet of your scanned libraries and vendor folders, or copy the current image path/URL with one click.
• Day Mode / Night Mode: Switch between light and dark colors whenever you like, and click Back to Work View above to return to your libraries.
""", attributes: bodyAttrs))
        }

        infoPageTextView?.textStorage?.setAttributedString(out)
    }

    private func updateSearchButtonSymbol(isSearchingMore: Bool) {
        let darkBlue = primaryDarkBlueColors()
        if isSearchingMore {
            styleColoredActionButton(
                searchBtn,
                title: "Search More",
                symbolName: "plus.magnifyingglass",
                bgColor: darkBlue.bg,
                borderColor: darkBlue.border,
                fontSize: 12.0
            )
        } else {
            styleColoredActionButton(
                searchBtn,
                title: "Search Web",
                symbolName: "magnifyingglass",
                bgColor: darkBlue.bg,
                borderColor: darkBlue.border,
                fontSize: 12.0
            )
        }
    }

    @objc func toggleHiResScale() {
        isHiResEnhanced.toggle()
        hiResToggleBtn.title = isHiResEnhanced ? "HiRes Scale: ON" : "HiRes Scale: OFF"
        rebuildBasePreviewsFromOriginal()
        statusLabel.stringValue = isHiResEnhanced
            ? "HiRes scaling enabled (CoreImage sharpening on low-res previews and exports)."
            : "HiRes scaling disabled (standard crop)."
    }

    @objc func toggleDayNight() {
        isNightMode.toggle()
        applyAppearanceMode()
    }

    private func applyAppearanceMode() {
        if isNightMode {
            window.appearance = NSAppearance(named: .darkAqua)
            themeToggleBtn.title = "Day Mode"
            if let icon = symbolImage("sun.max.fill", accessibility: "Day Mode") {
                themeToggleBtn.image = icon
            }
            rootContainer.layer?.backgroundColor = NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0).cgColor

            topBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.21, blue: 0.29, alpha: 1.0).cgColor
            topBarBg.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.45).cgColor

            filterBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.15, green: 0.24, blue: 0.25, alpha: 1.0).cgColor
            filterBarBg.layer?.borderColor = NSColor.systemTeal.withAlphaComponent(0.45).cgColor

            checkBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.19, green: 0.18, blue: 0.28, alpha: 1.0).cgColor
            checkBarBg.layer?.borderColor = NSColor.systemIndigo.withAlphaComponent(0.45).cgColor

            addTextPanelBg.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.20, blue: 0.27, alpha: 1.0).cgColor
            addTextPanelBg.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.40).cgColor

            historyBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.22, alpha: 1.0).cgColor
            historyBarBg.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

            urlBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.15, green: 0.19, blue: 0.24, alpha: 1.0).cgColor
            urlBarBg.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

            helpBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.22, green: 0.20, blue: 0.14, alpha: 1.0).cgColor
            helpBarBg.layer?.borderColor = NSColor.systemYellow.withAlphaComponent(0.35).cgColor

            tileView.layer?.backgroundColor = NSColor(calibratedRed: 0.15, green: 0.16, blue: 0.20, alpha: 1.0).cgColor
            tileView.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
            bannerView.layer?.backgroundColor = NSColor(calibratedRed: 0.15, green: 0.16, blue: 0.20, alpha: 1.0).cgColor
            bannerView.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

            let primaryText = NSColor.white.withAlphaComponent(0.94)
            let secondaryText = NSColor.white.withAlphaComponent(0.70)
            titleLabel.textColor = primaryText
            filterTitle.textColor = primaryText
            addTextHeadline.textColor = primaryText
            applyToLabel.textColor = primaryText
            batchTitleLabel.textColor = primaryText
            checkedLabel.textColor = primaryText
            helpLabel.textColor = NSColor(calibratedRed: 1.0, green: 0.94, blue: 0.72, alpha: 1.0)
            metaLabel.textColor = secondaryText
            tileCaption.textColor = secondaryText
            bannerCaption.textColor = secondaryText
            filterHintLabel.textColor = secondaryText
            statusLabel.textColor = secondaryText
            urlTitleLabel.textColor = primaryText
            fileUrlField.textColor = secondaryText
            resultCounterLabel.textColor = secondaryText
            copyrightLabel.textColor = secondaryText
        } else {
            window.appearance = NSAppearance(named: .aqua)
            themeToggleBtn.title = "Night Mode"
            if let icon = symbolImage("moon.fill", accessibility: "Night Mode") {
                themeToggleBtn.image = icon
            }
            rootContainer.layer?.backgroundColor = NSColor(calibratedWhite: 0.93, alpha: 1.0).cgColor

            topBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.84, green: 0.89, blue: 0.96, alpha: 1.0).cgColor
            topBarBg.layer?.borderColor = NSColor(calibratedRed: 0.62, green: 0.74, blue: 0.88, alpha: 1.0).cgColor

            filterBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.84, green: 0.93, blue: 0.92, alpha: 1.0).cgColor
            filterBarBg.layer?.borderColor = NSColor(calibratedRed: 0.60, green: 0.80, blue: 0.78, alpha: 1.0).cgColor

            checkBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.87, green: 0.86, blue: 0.96, alpha: 1.0).cgColor
            checkBarBg.layer?.borderColor = NSColor(calibratedRed: 0.68, green: 0.66, blue: 0.86, alpha: 1.0).cgColor

            addTextPanelBg.layer?.backgroundColor = NSColor(calibratedRed: 0.86, green: 0.91, blue: 0.97, alpha: 1.0).cgColor
            addTextPanelBg.layer?.borderColor = NSColor(calibratedRed: 0.64, green: 0.76, blue: 0.90, alpha: 1.0).cgColor

            historyBarBg.layer?.backgroundColor = NSColor(calibratedWhite: 0.88, alpha: 1.0).cgColor
            historyBarBg.layer?.borderColor = NSColor(calibratedWhite: 0.75, alpha: 1.0).cgColor

            urlBarBg.layer?.backgroundColor = NSColor(calibratedWhite: 0.90, alpha: 1.0).cgColor
            urlBarBg.layer?.borderColor = NSColor(calibratedWhite: 0.76, alpha: 1.0).cgColor

            helpBarBg.layer?.backgroundColor = NSColor(calibratedRed: 0.97, green: 0.94, blue: 0.82, alpha: 1.0).cgColor
            helpBarBg.layer?.borderColor = NSColor(calibratedRed: 0.82, green: 0.75, blue: 0.50, alpha: 1.0).cgColor

            tileView.layer?.backgroundColor = NSColor(calibratedWhite: 0.98, alpha: 1.0).cgColor
            tileView.layer?.borderColor = NSColor(calibratedWhite: 0.72, alpha: 1.0).cgColor
            bannerView.layer?.backgroundColor = NSColor(calibratedWhite: 0.98, alpha: 1.0).cgColor
            bannerView.layer?.borderColor = NSColor(calibratedWhite: 0.72, alpha: 1.0).cgColor

            let primaryText = NSColor(calibratedWhite: 0.10, alpha: 1.0)
            let secondaryText = NSColor(calibratedWhite: 0.34, alpha: 1.0)
            titleLabel.textColor = primaryText
            filterTitle.textColor = primaryText
            addTextHeadline.textColor = primaryText
            applyToLabel.textColor = primaryText
            batchTitleLabel.textColor = primaryText
            checkedLabel.textColor = primaryText
            helpLabel.textColor = NSColor(calibratedRed: 0.25, green: 0.20, blue: 0.05, alpha: 1.0)
            metaLabel.textColor = secondaryText
            tileCaption.textColor = secondaryText
            bannerCaption.textColor = secondaryText
            filterHintLabel.textColor = secondaryText
            statusLabel.textColor = secondaryText
            urlTitleLabel.textColor = primaryText
            fileUrlField.textColor = secondaryText
            resultCounterLabel.textColor = secondaryText
            copyrightLabel.textColor = secondaryText
        }
        styleSaveButton()
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let minFrame = sender.frameRect(forContentRect: NSRect(origin: .zero, size: minContentSize)).size
        return NSSize(
            width: Swift.max(frameSize.width, minFrame.width),
            height: Swift.max(frameSize.height, minFrame.height)
        )
    }

    func windowDidResize(_ notification: Notification) {
        guard let win = window, let content = win.contentView else { return }
        if content.bounds.width < minContentSize.width || content.bounds.height < minContentSize.height {
            let clamped = NSSize(
                width: Swift.max(content.bounds.width, minContentSize.width),
                height: Swift.max(content.bounds.height, minContentSize.height)
            )
            win.setContentSize(clamped)
        }
    }

    @objc func filterChanged(_ sender: NSSegmentedControl) {
        currentFilter = StatusFilter(rawValue: sender.selectedSegment) ?? .all
        rebuildFilteredList(preserveSelection: true)
    }

    @objc func sizeFilterChanged(_ sender: NSSegmentedControl) {
        currentSizeFilter = ImageSizeFilter(rawValue: sender.selectedSegment) ?? .all
        let label: String
        switch currentSizeFilter {
        case .all: label = "All sizes"
        case .medium: label = "Medium (>= 600x400 px)"
        case .large: label = "Large (>= 1100x700 px)"
        }
        statusLabel.stringValue = "Web search minimum size set to \(label)."
    }

    private func rebuildFilteredList(preserveSelection: Bool) {
        let previousMain = selectedMainIndex
        filteredIndices = libraries.indices.filter { idx in
            let lib = libraries[idx]
            switch currentFilter {
            case .all:
                return true
            case .localOnly:
                return !lib.hasNIArtwork && (lib.localArtURL != nil)
            case .newOnly:
                return !lib.hasNIArtwork && (lib.localArtURL == nil)
            case .okOnly:
                return lib.hasNIArtwork
            }
        }

        let localCount = libraries.filter { !$0.hasNIArtwork && $0.localArtURL != nil }.count
        let newCount = libraries.filter { !$0.hasNIArtwork && $0.localArtURL == nil }.count
        let okCount = libraries.filter { $0.hasNIArtwork }.count

        filterControl.setLabel("All (\(libraries.count))", forSegment: 0)
        filterControl.setLabel("Local (\(localCount))", forSegment: 1)
        filterControl.setLabel("New (\(newCount))", forSegment: 2)
        filterControl.setLabel("OK (\(okCount))", forSegment: 3)
        filterControl.sizeToFit()
        if filterControl.frame.width < 410 {
            var f = filterControl.frame
            f.size.width = 410
            filterControl.frame = f
        }
        let hintX = filterControl.frame.maxX + 12
        let availW = Swift.max(180, filterBarBg.bounds.width - hintX - 10)
        filterHintLabel.frame = NSRect(x: hintX, y: 11, width: availW, height: 18)

        switch currentFilter {
        case .all:
            filterHintLabel.stringValue = "[Local]: image in folder | [New]: needs art | [OK]: installed in NI Resources"
        case .localOnly:
            filterHintLabel.stringValue = "[Local]: libraries with an image inside their own folder, not yet in NI Resources."
        case .newOnly:
            filterHintLabel.stringValue = "[New]: libraries without NI Resources artwork or local art — use Search Web or Choose Image."
        case .okOnly:
            filterHintLabel.stringValue = "[OK]: libraries already installed in NI Resources (select one to inspect or replace)."
        }

        tableView.reloadData()
        updateCheckedCount()

        if preserveSelection, let newRow = filteredIndices.firstIndex(of: previousMain) {
            tableView.selectRowIndexes(IndexSet(integer: newRow), byExtendingSelection: false)
        } else if !filteredIndices.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            selectFilteredRow(0)
        } else {
            selectedMainIndex = -1
            titleLabel.stringValue = "No Libraries Match the Selected Filter"
            metaLabel.stringValue = "Switch the filter above to All, Local, New, or OK."
            tileView.image = nil
            bannerView.image = nil
        }
    }

    @objc func selectFolder() {
        if isScanning { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let root = panel.url {
            scanInBackground(root: root)
        }
    }

    private func resolveLibraryFolder(for fileURL: URL, inside root: URL) -> (libDir: URL, vendor: String)? {
        let rootPath = root.standardizedFileURL.path
        var current = fileURL.deletingLastPathComponent().standardizedFileURL

        let commonSubfolders: Set<String> = [
            "instruments", "nki", "nkm", "nkb", "multis", "banks", "presets",
            "patches", "snapshots", "articulations", "maps", "zones", "documentation", "manuals", "misc"
        ]

        while current.path != rootPath && commonSubfolders.contains(current.lastPathComponent.lowercased()) {
            current = current.deletingLastPathComponent().standardizedFileURL
        }

        let rootParts = root.standardizedFileURL.pathComponents
        let curParts = current.pathComponents
        if curParts.count > rootParts.count + 1 {
            let candidateLib = URL(fileURLWithPath: rootParts.plusCount(min(curParts.count, rootParts.count + 2)).joined(separator: "/"))
            current = candidateLib
        }

        guard current.path != rootPath else { return nil }

        let parent = current.deletingLastPathComponent().standardizedFileURL
        let vendor = (parent.path != rootPath) ? parent.lastPathComponent : "Standalone / Root"
        return (current, vendor)
    }

    private func hasAnyNIArtwork(forLibName name: String, fileManager fm: FileManager) -> Bool {
        let dir = niRoot.appendingPathComponent(name)
        return fm.fileExists(atPath: dir.appendingPathComponent("MST_artwork.png").path)
            || fm.fileExists(atPath: dir.appendingPathComponent("NKS2_hardware_banner.png").path)
    }

    private func scanInBackground(root: URL) {
        isScanning = true
        scanProgressBar.isHidden = false
        scanProgressBar.isIndeterminate = true
        scanProgressBar.startAnimation(nil)
        statusLabel.stringValue = "Scanning library folders in background (skipping Samples)..."
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var found: [URL: LibraryEntry] = [:]
            let skipDirs: Set<String> = ["samples", "sample", "audio", "ir", "impulses", "_backups", "documentation", "manuals"]
            let rootDepth = root.standardizedFileURL.pathComponents.count
            var scannedItems = 0

            if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    scannedItems += 1
                    if scannedItems % 250 == 0 {
                        let currentCount = found.count
                        let currentName = url.lastPathComponent
                        DispatchQueue.main.async {
                            if self.isScanning {
                                self.statusLabel.stringValue = "Scanning \(currentName)... (\(currentCount) libraries found)"
                            }
                        }
                    }

                    let stdURL = url.standardizedFileURL
                    let depth = stdURL.pathComponents.count - rootDepth
                    if depth > 5 {
                        enumerator.skipDescendants()
                        continue
                    }

                    var isDirObj: ObjCBool = false
                    if fm.fileExists(atPath: stdURL.path, isDirectory: &isDirObj), isDirObj.boolValue {
                        if skipDirs.contains(stdURL.lastPathComponent.lowercased()) {
                            enumerator.skipDescendants()
                        }
                        continue
                    }

                    let ext = stdURL.pathExtension.lowercased()
                    if ext == "nki" || ext == "nkm" || ext == "nkb" {
                        if let resolved = self.resolveLibraryFolder(for: stdURL, inside: root) {
                            let libDir = resolved.libDir
                            if found[libDir] == nil {
                                let name = libDir.lastPathComponent
                                let hasNI = self.hasAnyNIArtwork(forLibName: name, fileManager: fm)
                                let localArt = self.findLocalImage(in: libDir)
                                found[libDir] = LibraryEntry(
                                    name: name,
                                    path: libDir,
                                    vendor: resolved.vendor,
                                    hasNIArtwork: hasNI,
                                    localArtURL: localArt,
                                    isChecked: false
                                )
                            }
                        }
                    }
                }
            }

            let sorted = found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async {
                self.libraries = sorted
                self.isScanning = false
                self.scanProgressBar.stopAnimation(nil)
                self.scanProgressBar.isHidden = true
                self.rebuildFilteredList(preserveSelection: false)
                self.statusLabel.stringValue = "Found \(self.libraries.count) library folders. Use Filter List to narrow by Local, New, or OK."
            }
        }
    }

    private func findLocalImage(in folder: URL) -> URL? {
        let fm = FileManager.default
        let exts = ["png", "jpg", "jpeg", "webp"]
        let keys = ["mst_artwork", "wallpaper", "artwork", "cover", "banner", "logo"]
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        let scored: [(Int, URL)] = items.filter { exts.contains($0.pathExtension.lowercased()) }.map { url in
            let low = url.lastPathComponent.lowercased()
            var s = 1
            for (i, k) in keys.enumerated() where low.contains(k) { s += (10 - i) }
            return (s, url)
        }
        return scored.sorted { $0.0 > $1.0 }.first?.1
    }

    private func loadFreshImageNoCache(from url: URL) -> NSImage? {
        guard let data = try? Data(contentsOf: url, options: [.uncached]),
              let img = NSImage(data: data),
              img.size.width > 0,
              img.size.height > 0 else {
            return nil
        }
        return img
    }

    private func selectFilteredRow(_ row: Int) {
        guard filteredIndices.indices.contains(row) else { return }
        let idx = filteredIndices[row]
        selectMainIndex(idx)
    }

    private func selectMainIndex(_ idx: Int) {
        guard libraries.indices.contains(idx) else { return }
        selectedMainIndex = idx
        let lib = libraries[idx]
        titleLabel.stringValue = lib.name
        metaLabel.stringValue = "Vendor Folder: \(lib.vendor) | \(lib.path.path)"
        printTitleField?.stringValue = ""
        printTitleField?.placeholderString = "Optional print text (e.g. \(lib.name)) — click Finalise..."

        let vendorPrefix = (lib.vendor != "Standalone / Root" && lib.vendor != "Unknown Vendor") ? "\(lib.vendor) " : ""
        searchField.stringValue = "\(vendorPrefix)\(lib.name) Kontakt"
        resetWebSearchState(restoreLibraryPreview: false)

        let libDir = niRoot.appendingPathComponent(lib.name)
        let existingArt = libDir.appendingPathComponent("MST_artwork.png")
        let existingBanner = libDir.appendingPathComponent("NKS2_hardware_banner.png")
        let fm = FileManager.default

        let hasArt = fm.fileExists(atPath: existingArt.path)
        let hasBanner = fm.fileExists(atPath: existingBanner.path)

        if hasArt || hasBanner {
            let artImg = hasArt ? loadFreshImageNoCache(from: existingArt) : nil
            let bannerImg = hasBanner ? loadFreshImageNoCache(from: existingBanner) : nil
            if let img = artImg {
                setStaged(img, source: "Existing NI Artwork", urlString: existingArt.absoluteString)
                if let bImg = bannerImg {
                    bannerView?.image = bImg
                }
            } else if let bImg = bannerImg {
                setStaged(bImg, source: "Existing NI Banner", urlString: existingBanner.absoluteString)
                bannerView?.image = bImg
            }
        } else if let local = lib.localArtURL, let img = loadFreshImageNoCache(from: local) {
            setStaged(img, source: "Local: \(local.lastPathComponent)", urlString: local.absoluteString)
        } else {
            clearAllImageState()
            setActiveURL(existingArt.absoluteString)
            statusLabel.stringValue = "No local artwork found for \(lib.name). Click Search Web, Choose Image, or drag onto the preview box."
        }
    }

    private func clearAllImageState() {
        cleanOriginalImage = nil
        finalizedTilePreviewImage = nil
        finalizedBannerPreviewImage = nil
        finalizedTileSpec = FinalizedOverlaySpec()
        finalizedBannerSpec = FinalizedOverlaySpec()
        stagedImage = nil
        stagedSource = "None"
        tileView?.image = nil
        bannerView?.image = nil
    }

    private func setActiveURL(_ urlString: String) {
        activeFileURLString = urlString
        fileUrlField?.stringValue = urlString
    }

    @objc func copyActiveURL() {
        guard !activeFileURLString.isEmpty else {
            statusLabel.stringValue = "No file or image URL to copy."
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(activeFileURLString, forType: .string)
        statusLabel.stringValue = "Copied URL to clipboard."
    }

    private func setStaged(_ img: NSImage, source: String, urlString: String? = nil) {
        cleanOriginalImage = img
        stagedImage = img
        stagedSource = source
        finalizedTileSpec = FinalizedOverlaySpec()
        finalizedBannerSpec = FinalizedOverlaySpec()
        if let u = urlString {
            setActiveURL(u)
        }
        rebuildBasePreviewsFromOriginal()
        statusLabel.stringValue = "Staged \(source)\(isHiResEnhanced ? " [HiRes Scaled]" : "")."
    }

    private func selectedOverlayFontSize() -> CGFloat {
        let raw = fontSizePopup?.titleOfSelectedItem ?? "Size: 34 pt"
        let digits = raw.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if let val = Double(digits), val >= 34 {
            return CGFloat(val)
        }
        return 34.0
    }

    private func selectedOverlayFontName() -> String {
        return fontFamilyPopup?.titleOfSelectedItem ?? "Arial Bold"
    }

    private func activeOverlayTitleText() -> String {
        return printTitleField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func scaledFontSize(baseSize: CGFloat, for targetSize: NSSize) -> CGFloat {
        let sizeRatio = max(1.0, baseSize / 34.0)
        let heightFactor: CGFloat
        if targetSize.width > targetSize.height * 4.0 {
            heightFactor = targetSize.height * 0.36
        } else {
            heightFactor = targetSize.height * 0.115
        }
        return max(12.0, heightFactor * sizeRatio)
    }

    private func buildTileImage(from base: NSImage, spec: FinalizedOverlaySpec) -> NSImage {
        let tileSize = NSSize(width: 500, height: 260)
        let baseCropped = crop(base, to: tileSize)
        guard spec.hasOverlay, !spec.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return baseCropped
        }
        return renderWithCustomPrint(
            baseCropped,
            titleText: spec.title,
            fontName: spec.fontName,
            basePointSize: spec.basePointSize,
            targetSize: tileSize
        )
    }

    private func buildBannerImage(from base: NSImage, spec: FinalizedOverlaySpec) -> NSImage {
        let bannerSize = NSSize(width: 1280, height: 152)
        let baseCropped = crop(base, to: bannerSize)
        guard spec.hasOverlay, !spec.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return baseCropped
        }
        return renderWithCustomPrint(
            baseCropped,
            titleText: spec.title,
            fontName: spec.fontName,
            basePointSize: spec.basePointSize,
            targetSize: bannerSize
        )
    }

    private func rebuildBasePreviewsFromOriginal() {
        guard let base = cleanOriginalImage else {
            tileView?.image = nil
            bannerView?.image = nil
            return
        }
        finalizedTilePreviewImage = buildTileImage(from: base, spec: finalizedTileSpec)
        finalizedBannerPreviewImage = buildBannerImage(from: base, spec: finalizedBannerSpec)
        tileView?.image = finalizedTilePreviewImage
        bannerView?.image = finalizedBannerPreviewImage
    }

    private func currentDraftSpec() -> FinalizedOverlaySpec {
        let txt = activeOverlayTitleText()
        return FinalizedOverlaySpec(
            hasOverlay: !txt.isEmpty,
            title: txt,
            fontName: selectedOverlayFontName(),
            basePointSize: selectedOverlayFontSize()
        )
    }

    private func updateSelectedTargetPreview() {
        guard let base = cleanOriginalImage else { return }
        let draft = currentDraftSpec()

        if activeTargetScope == .tileOnly || activeTargetScope == .both {
            tileView?.image = buildTileImage(from: base, spec: draft)
        }
        if activeTargetScope == .bannerOnly || activeTargetScope == .both {
            bannerView?.image = buildBannerImage(from: base, spec: draft)
        }
    }

    @objc func selectScopeTile() {
        activeTargetScope = .tileOnly
        updateScopeToggleVisuals()
        if let base = cleanOriginalImage {
            bannerView?.image = finalizedBannerPreviewImage ?? buildBannerImage(from: base, spec: finalizedBannerSpec)
        }
        updateSelectedTargetPreview()
        statusLabel.stringValue = "Apply to: Tile (Other Finalised Previews Stay Untouched in RAM)."
    }

    @objc func selectScopeBanner() {
        activeTargetScope = .bannerOnly
        updateScopeToggleVisuals()
        if let base = cleanOriginalImage {
            tileView?.image = finalizedTilePreviewImage ?? buildTileImage(from: base, spec: finalizedTileSpec)
        }
        updateSelectedTargetPreview()
        statusLabel.stringValue = "Apply to: Banner (Other Finalised Previews Stay Untouched in RAM)."
    }

    @objc func selectScopeAll() {
        activeTargetScope = .both
        updateScopeToggleVisuals()
        updateSelectedTargetPreview()
        statusLabel.stringValue = "Apply to: All (Tile + Banner)."
    }

    @objc func liveOverlaySettingsChanged() {
        updateSelectedTargetPreview()
    }

    @objc func revertOverlayToOriginal() {
        guard let base = cleanOriginalImage else {
            statusLabel.stringValue = "No Image Staged to Revert."
            return
        }
        if activeTargetScope == .tileOnly || activeTargetScope == .both {
            finalizedTileSpec = FinalizedOverlaySpec()
            finalizedTilePreviewImage = buildTileImage(from: base, spec: finalizedTileSpec)
            tileView?.image = finalizedTilePreviewImage
        }
        if activeTargetScope == .bannerOnly || activeTargetScope == .both {
            finalizedBannerSpec = FinalizedOverlaySpec()
            finalizedBannerPreviewImage = buildBannerImage(from: base, spec: finalizedBannerSpec)
            bannerView?.image = finalizedBannerPreviewImage
        }
        stagedImage = finalizedTilePreviewImage ?? base
        statusLabel.stringValue = "Reverted Selected Target Back to Clean Original."
    }

    @objc func finaliseTextOverlay() {
        guard let base = cleanOriginalImage else {
            statusLabel.stringValue = "Load or Search an Image First Before Finalising."
            return
        }
        let draft = currentDraftSpec()
        guard draft.hasOverlay else {
            statusLabel.stringValue = "Enter Text in the Title Field Before Clicking Finalise."
            return
        }

        if activeTargetScope == .tileOnly || activeTargetScope == .both {
            finalizedTileSpec = draft
            finalizedTilePreviewImage = buildTileImage(from: base, spec: finalizedTileSpec)
            tileView?.image = finalizedTilePreviewImage
        }
        if activeTargetScope == .bannerOnly || activeTargetScope == .both {
            finalizedBannerSpec = draft
            finalizedBannerPreviewImage = buildBannerImage(from: base, spec: finalizedBannerSpec)
            bannerView?.image = finalizedBannerPreviewImage
        }

        stagedImage = finalizedTilePreviewImage ?? base
        statusLabel.stringValue = "Finalised '\(draft.title)' into RAM Preview Ready for Saving."
    }

    private func renderWithCustomPrint(
        _ baseImage: NSImage,
        titleText: String,
        fontName: String,
        basePointSize: CGFloat,
        targetSize: NSSize
    ) -> NSImage {
        let trimmed = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return baseImage }

        let out = NSImage(size: targetSize)
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        baseImage.draw(in: NSRect(origin: .zero, size: targetSize), from: .zero, operation: .copy, fraction: 1.0)

        let horizontalMargin: CGFloat = max(20.0, targetSize.width * 0.05)
        let maxTextWidth = max(40.0, targetSize.width - (horizontalMargin * 2.0))
        let maxTextHeight = max(20.0, targetSize.height * 0.78)

        var chosenPointSize = scaledFontSize(baseSize: basePointSize, for: targetSize)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = max(4.0, chosenPointSize * 0.14)

        func makeAttributes(for pt: CGFloat) -> [NSAttributedString.Key: Any] {
            let font = NSFont(name: fontName, size: pt)
                ?? NSFont(name: "Arial Bold", size: pt)
                ?? NSFont.boldSystemFont(ofSize: pt)
            return [
                .font: font,
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph,
                .shadow: shadow
            ]
        }

        var attrStr = NSAttributedString(string: trimmed, attributes: makeAttributes(for: chosenPointSize))
        var measured = attrStr.boundingRect(
            with: NSSize(width: maxTextWidth, height: 2000),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )

        while (measured.height > maxTextHeight || ceil(measured.width) > maxTextWidth) && chosenPointSize > 11.0 {
            chosenPointSize -= 1.0
            attrStr = NSAttributedString(string: trimmed, attributes: makeAttributes(for: chosenPointSize))
            measured = attrStr.boundingRect(
                with: NSSize(width: maxTextWidth, height: 2000),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
        }

        let boxHeight = ceil(measured.height) + 4.0
        let boxY = max(4.0, (targetSize.height - boxHeight) / 2.0)
        let drawBox = NSRect(x: horizontalMargin, y: boxY, width: maxTextWidth, height: boxHeight)
        attrStr.draw(with: drawBox, options: [.usesLineFragmentOrigin, .usesFontLeading])

        out.unlockFocus()
        return out
    }

    private func clearWebMemoryAndCache() {
        activeSearchGeneration += 1
        webCandidateURLs.removeAll()
        webThumbnailFallbacks.removeAll()
        prefetchedRAMImages.removeAll()
        seenWebURLStrings.removeAll()
        webSearchOffset = 0
        webCandidateIndex = 0
        activeSearchQuery = ""
        URLCache.shared.removeAllCachedResponses()
    }

    private func resetWebSearchState(restoreLibraryPreview: Bool) {
        clearWebMemoryAndCache()
        updateSearchButtonSymbol(isSearchingMore: false)
        resetSearchBtn.isEnabled = false
        updateWebNavControls()

        if restoreLibraryPreview, libraries.indices.contains(selectedMainIndex) {
            let lib = libraries[selectedMainIndex]
            let libDir = niRoot.appendingPathComponent(lib.name)
            let existingArt = libDir.appendingPathComponent("MST_artwork.png")
            let existingBanner = libDir.appendingPathComponent("NKS2_hardware_banner.png")
            if FileManager.default.fileExists(atPath: existingArt.path), let img = loadFreshImageNoCache(from: existingArt) {
                setStaged(img, source: "Existing NI Artwork", urlString: existingArt.absoluteString)
                if FileManager.default.fileExists(atPath: existingBanner.path), let bImg = loadFreshImageNoCache(from: existingBanner) {
                    bannerView?.image = bImg
                }
            } else if FileManager.default.fileExists(atPath: existingBanner.path), let bImg = loadFreshImageNoCache(from: existingBanner) {
                setStaged(bImg, source: "Existing NI Banner", urlString: existingBanner.absoluteString)
                bannerView?.image = bImg
            } else if let local = lib.localArtURL, let img = loadFreshImageNoCache(from: local) {
                setStaged(img, source: "Local: \(local.lastPathComponent)", urlString: local.absoluteString)
            } else {
                clearAllImageState()
            }
            statusLabel.stringValue = "Web Search Reset to 0 and Temporary Memory Cleared."
        }
    }

    @objc func resetWebSearchClicked() {
        resetWebSearchState(restoreLibraryPreview: true)
    }

    private func matchesSizeFilter(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else { return currentSizeFilter == .all }
        switch currentSizeFilter {
        case .all:
            return true
        case .medium:
            return width >= 600 && height >= 400
        case .large:
            return width >= 1100 && height >= 700
        }
    }

    private func makeBrowserRequest(for url: URL, referer: String = "https://duckduckgo.com/") -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 7.5
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/png,image/jpeg,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        return req
    }

    @objc func searchWebArtwork() {
        if isSearchingWeb { return }
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let pageURL = URL(string: "https://duckduckgo.com/?q=\(encoded)&iax=images&ia=images") else {
            statusLabel.stringValue = "Enter Search Terms First."
            return
        }

        let isContinuation = (query.caseInsensitiveCompare(activeSearchQuery) == .orderedSame && !seenWebURLStrings.isEmpty)
        if !isContinuation {
            clearWebMemoryAndCache()
            activeSearchQuery = query
        }

        isSearchingWeb = true
        searchBtn.isEnabled = false
        let currentOffset = webSearchOffset
        let generation = activeSearchGeneration
        statusLabel.stringValue = isContinuation
            ? "Searching More Images for '\(query)'..."
            : "Searching Web Images for '\(query)'..."

        var req = makeBrowserRequest(for: pageURL)
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        ephemeralSession.dataTask(with: req) { [weak self] data, _, error in
            guard let self = self else { return }
            guard let data = data, error == nil, let html = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async {
                    self.isSearchingWeb = false
                    self.searchBtn.isEnabled = true
                    self.statusLabel.stringValue = "Web Search Request Failed. Click Browser or Choose Image."
                }
                return
            }

            guard let token = self.extractVQDToken(from: html),
                  let apiURL = URL(string: "https://duckduckgo.com/i.js?l=us-en&o=json&q=\(encoded)&vqd=\(token)&s=\(currentOffset)") else {
                DispatchQueue.main.async {
                    self.isSearchingWeb = false
                    self.searchBtn.isEnabled = true
                    self.statusLabel.stringValue = "Could Not Parse Search Results. Edit Search Terms or Click Browser."
                }
                return
            }

            var apiReq = self.makeBrowserRequest(for: apiURL)
            apiReq.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")

            self.ephemeralSession.dataTask(with: apiReq) { [weak self] jsonData, _, _ in
                guard let self = self else { return }
                var freshURLs: [URL] = []
                var freshThumbs: [String: URL] = [:]
                var rawResultCount = 0

                if let jsonData = jsonData,
                   let obj = try? JSONSerialization.jsonObject(with: jsonData, options: []) as? [String: Any],
                   let results = obj["results"] as? [[String: Any]] {
                    rawResultCount = results.count
                    for item in results {
                        let w = item["width"] as? Int ?? 0
                        let h = item["height"] as? Int ?? 0
                        guard self.matchesSizeFilter(width: w, height: h) else { continue }
                        if let imgStr = item["image"] as? String,
                           !self.seenWebURLStrings.contains(imgStr),
                           let u = URL(string: imgStr) {
                            self.seenWebURLStrings.insert(imgStr)
                            freshURLs.append(u)
                            if let thumbStr = item["thumbnail"] as? String, let tURL = URL(string: thumbStr) {
                                freshThumbs[imgStr] = tURL
                            }
                        }
                    }
                }

                DispatchQueue.main.async {
                    guard generation == self.activeSearchGeneration else { return }
                    self.isSearchingWeb = false
                    self.searchBtn.isEnabled = true
                    self.updateSearchButtonSymbol(isSearchingMore: true)
                    self.resetSearchBtn.isEnabled = true
                    self.webSearchOffset += Swift.max(rawResultCount, 20)

                    self.webCandidateURLs = Array(freshURLs.prefix(12))
                    for (k, v) in freshThumbs {
                        self.webThumbnailFallbacks[k] = v
                    }
                    self.webCandidateIndex = 0
                    self.updateWebNavControls()

                    if self.webCandidateURLs.isEmpty {
                        self.statusLabel.stringValue = "No Additional Matching Images Found for '\(query)' at This Size Setting. Try All/Medium or Search More."
                    } else {
                        self.prefetchCandidatesInBackground(generation: generation)
                        self.loadWebCandidate(at: 0)
                    }
                }
            }.resume()
        }.resume()
    }

    private func prefetchCandidatesInBackground(generation: Int) {
        let urlsToPrefetch = Array(webCandidateURLs.dropFirst().prefix(5))
        for url in urlsToPrefetch {
            let key = url.absoluteString
            if prefetchedRAMImages[key] != nil { continue }
            let req = makeBrowserRequest(for: url)
            ephemeralSession.dataTask(with: req) { [weak self] data, _, _ in
                guard let self = self else { return }
                if let data = data, let img = NSImage(data: data), img.size.width > 10 {
                    DispatchQueue.main.async {
                        if generation == self.activeSearchGeneration {
                            self.prefetchedRAMImages[key] = img
                        }
                    }
                } else if let fallbackURL = self.webThumbnailFallbacks[key] {
                    let fbReq = self.makeBrowserRequest(for: fallbackURL)
                    self.ephemeralSession.dataTask(with: fbReq) { [weak self] fbData, _, _ in
                        guard let self = self else { return }
                        if let fbData = fbData, let fbImg = NSImage(data: fbData), fbImg.size.width > 10 {
                            DispatchQueue.main.async {
                                if generation == self.activeSearchGeneration && self.prefetchedRAMImages[key] == nil {
                                    self.prefetchedRAMImages[key] = fbImg
                                }
                            }
                        }
                    }.resume()
                }
            }.resume()
        }
    }

    private func extractVQDToken(from html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "vqd=[\"']?([^\"'&]+)", options: []) else { return nil }
        let range = NSRange(location: 0, length: html.utf16.count)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              match.numberOfRanges > 1,
              let tokenRange = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[tokenRange])
    }

    private func loadWebCandidate(at index: Int, autoAdvanceRemaining: Int = 2) {
        guard webCandidateURLs.indices.contains(index) else { return }
        webCandidateIndex = index
        updateWebNavControls()
        let url = webCandidateURLs[index]
        let key = url.absoluteString
        let generation = activeSearchGeneration

        if let cachedImg = prefetchedRAMImages[key] {
            let w = Int(cachedImg.size.width)
            let h = Int(cachedImg.size.height)
            setStaged(cachedImg, source: "Web Hit \(index + 1)/\(webCandidateURLs.count)", urlString: key)
            statusLabel.stringValue = "Loaded Hit \(index + 1)/\(webCandidateURLs.count) (\(w)x\(h) px) Instantly from RAM."
            return
        }

        statusLabel.stringValue = "Loading Hit \(index + 1) of \(webCandidateURLs.count) (RAM Only)..."
        let req = makeBrowserRequest(for: url)

        ephemeralSession.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self else { return }
            if let data = data, let img = NSImage(data: data), img.size.width > 10 {
                DispatchQueue.main.async {
                    guard generation == self.activeSearchGeneration else { return }
                    self.prefetchedRAMImages[key] = img
                    let w = Int(img.size.width)
                    let h = Int(img.size.height)
                    self.setStaged(img, source: "Web Hit \(index + 1)/\(self.webCandidateURLs.count)", urlString: key)
                    self.statusLabel.stringValue = "Loaded Hit \(index + 1)/\(self.webCandidateURLs.count) (\(w)x\(h) px)."
                }
                return
            }

            if let fallbackURL = self.webThumbnailFallbacks[key] {
                let fbReq = self.makeBrowserRequest(for: fallbackURL)
                self.ephemeralSession.dataTask(with: fbReq) { [weak self] fbData, _, _ in
                    guard let self = self else { return }
                    DispatchQueue.main.async {
                        guard generation == self.activeSearchGeneration else { return }
                        if let fbData = fbData, let fbImg = NSImage(data: fbData), fbImg.size.width > 10 {
                            self.prefetchedRAMImages[key] = fbImg
                            let w = Int(fbImg.size.width)
                            let h = Int(fbImg.size.height)
                            self.setStaged(fbImg, source: "Web Hit \(index + 1)/\(self.webCandidateURLs.count) (Proxy)", urlString: key)
                            self.statusLabel.stringValue = "Loaded Hit \(index + 1)/\(self.webCandidateURLs.count) via Proxy (\(w)x\(h) px)."
                        } else if autoAdvanceRemaining > 0 && self.webCandidateURLs.count > 1 {
                            let nextIdx = (index + 1) % self.webCandidateURLs.count
                            self.loadWebCandidate(at: nextIdx, autoAdvanceRemaining: autoAdvanceRemaining - 1)
                        } else {
                            self.statusLabel.stringValue = "Hit \(index + 1)/\(self.webCandidateURLs.count) Blocked by Host. Click Right Arrow or Search More."
                        }
                    }
                }.resume()
            } else {
                DispatchQueue.main.async {
                    guard generation == self.activeSearchGeneration else { return }
                    if autoAdvanceRemaining > 0 && self.webCandidateURLs.count > 1 {
                        let nextIdx = (index + 1) % self.webCandidateURLs.count
                        self.loadWebCandidate(at: nextIdx, autoAdvanceRemaining: autoAdvanceRemaining - 1)
                    } else {
                        self.statusLabel.stringValue = "Hit \(index + 1)/\(self.webCandidateURLs.count) Blocked by Host. Click Right Arrow or Search More."
                    }
                }
            }
        }.resume()
    }

    @objc func prevWebCandidate() {
        guard !webCandidateURLs.isEmpty else { return }
        let prev = (webCandidateIndex - 1 + webCandidateURLs.count) % webCandidateURLs.count
        loadWebCandidate(at: prev)
    }

    @objc func nextWebCandidate() {
        guard !webCandidateURLs.isEmpty else { return }
        let next = (webCandidateIndex + 1) % webCandidateURLs.count
        loadWebCandidate(at: next)
    }

    @objc func openSearchInBrowser() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://duckduckgo.com/?q=\(encoded)&iax=images&ia=images") else { return }
        NSWorkspace.shared.open(url)
    }

    private func updateWebNavControls() {
        let hasResults = !webCandidateURLs.isEmpty
        prevResultBtn.isEnabled = hasResults
        nextResultBtn.isEnabled = hasResults
        resultCounterLabel.stringValue = hasResults ? "\(webCandidateIndex + 1)/\(webCandidateURLs.count)" : ""
    }

    @objc func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedFileTypes = ["png", "jpg", "jpeg", "webp", "bmp"]
        if panel.runModal() == .OK, let url = panel.url, let img = loadFreshImageNoCache(from: url) {
            setStaged(img, source: "File: \(url.lastPathComponent)", urlString: url.absoluteString)
        }
    }

    private func enhanceHiResSourceIfNeeded(_ image: NSImage, target: NSSize) -> NSImage {
        let src = image.size
        guard src.width > 0, src.height > 0 else { return image }
        let scale = max(target.width / src.width, target.height / src.height)
        let workingSize = NSSize(
            width: max(target.width, ceil(src.width * max(scale, 1.0))),
            height: max(target.height, ceil(src.height * max(scale, 1.0)))
        )

        let upscaled = NSImage(size: workingSize)
        upscaled.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: workingSize), from: NSRect(origin: .zero, size: src), operation: .copy, fraction: 1.0)
        upscaled.unlockFocus()

        guard isHiResEnhanced,
              scale > 1.15,
              let tiff = upscaled.tiffRepresentation,
              let ciImg = CIImage(data: tiff) else {
            return upscaled
        }

        let sharpenAmount = min(0.65, max(0.25, (scale - 1.0) * 0.22))
        if let sharpenFilter = CIFilter(name: "CISharpenLuminance") {
            sharpenFilter.setValue(ciImg, forKey: kCIInputImageKey)
            sharpenFilter.setValue(sharpenAmount, forKey: kCIInputSharpnessKey)
            if let outCI = sharpenFilter.outputImage,
               let cgOut = ciContext.createCGImage(outCI, from: outCI.extent) {
                return NSImage(cgImage: cgOut, size: workingSize)
            }
        }
        return upscaled
    }

    private func crop(_ image: NSImage, to target: NSSize) -> NSImage {
        let out = NSImage(size: target)
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        let src = image.size
        guard src.width > 0, src.height > 0 else {
            out.unlockFocus()
            return out
        }

        let prepared = isHiResEnhanced ? enhanceHiResSourceIfNeeded(image, target: target) : image
        let pSrc = prepared.size
        let scale = max(target.width / pSrc.width, target.height / pSrc.height)
        let w = pSrc.width * scale
        let h = pSrc.height * scale
        let rect = NSRect(x: (target.width - w) / 2.0, y: (target.height - h) / 2.0, width: w, height: h)
        prepared.draw(in: rect, from: NSRect(origin: .zero, size: pSrc), operation: .copy, fraction: 1.0)
        out.unlockFocus()
        return out
    }

    private func confirmOverwriteIfNeeded(for libraryNames: [String], checkBannerOnly: Bool = false) -> Bool {
        let fm = FileManager.default
        let targetFile = checkBannerOnly ? "NKS2_hardware_banner.png" : "MST_artwork.png"
        let existingLibs = libraryNames.filter { name in
            fm.fileExists(atPath: niRoot.appendingPathComponent(name).appendingPathComponent(targetFile).path)
        }
        guard !existingLibs.isEmpty else { return true }

        let alert = NSAlert()
        alert.alertStyle = .warning
        if existingLibs.count == 1 {
            alert.messageText = "Replace Existing Artwork for \"\(existingLibs[0])\"?"
            alert.informativeText = "This library already has \(targetFile) installed in NI Resources. Do you really want to replace the existing artwork? (A timestamped backup will be saved in _backups first.)"
        } else {
            let previewList = existingLibs.prefix(6).joined(separator: ", ")
            let suffix = existingLibs.count > 6 ? " (and \(existingLibs.count - 6) more)" : ""
            alert.messageText = "Replace Existing Artwork for \(existingLibs.count) Libraries?"
            alert.informativeText = "The following libraries already have artwork: \(previewList)\(suffix).\n\nDo you really want to replace their existing artwork? (Previous files will be backed up in _backups first.)"
        }
        alert.addButton(withTitle: "Replace Artwork")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    @discardableResult
    private func writeAssets(
        for libName: String,
        baseImage: NSImage,
        action: String,
        source: String,
        saveThumbnail: Bool = true,
        saveBanner: Bool = true,
        tileSpec: FinalizedOverlaySpec = FinalizedOverlaySpec(),
        bannerSpec: FinalizedOverlaySpec = FinalizedOverlaySpec()
    ) -> [URL] {
        let fm = FileManager.default
        let dir = niRoot.appendingPathComponent(libName)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var targets: [String] = []
        if saveThumbnail {
            targets.append(contentsOf: ["MST_artwork.png", "MST_plugin.png"])
        }
        if saveBanner {
            targets.append("NKS2_hardware_banner.png")
        }

        let existing = targets.filter { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
        if !existing.isEmpty {
            let fmtStamp = DateFormatter()
            fmtStamp.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let stamp = fmtStamp.string(from: Date())
            let bDir = dir.appendingPathComponent("_backups").appendingPathComponent(stamp)
            try? fm.createDirectory(at: bDir, withIntermediateDirectories: true)
            for f in existing {
                try? fm.copyItem(at: dir.appendingPathComponent(f), to: bDir.appendingPathComponent(f))
            }
        }

        var writtenURLs: [URL] = []

        if saveThumbnail {
            let artSize = NSSize(width: 500, height: 260)
            let pluginSize = NSSize(width: 268, height: 132)
            var artImg = crop(baseImage, to: artSize)
            var pluginImg = crop(baseImage, to: pluginSize)
            if tileSpec.hasOverlay && !tileSpec.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                artImg = renderWithCustomPrint(artImg, titleText: tileSpec.title, fontName: tileSpec.fontName, basePointSize: tileSpec.basePointSize, targetSize: artSize)
                pluginImg = renderWithCustomPrint(pluginImg, titleText: tileSpec.title, fontName: tileSpec.fontName, basePointSize: tileSpec.basePointSize, targetSize: pluginSize)
            }
            let artURL = dir.appendingPathComponent("MST_artwork.png")
            let pluginURL = dir.appendingPathComponent("MST_plugin.png")
            if savePNG(artImg, to: artURL) { writtenURLs.append(artURL) }
            if savePNG(pluginImg, to: pluginURL) { writtenURLs.append(pluginURL) }
        }

        if saveBanner {
            let bannerSize = NSSize(width: 1280, height: 152)
            var bannerImg = crop(baseImage, to: bannerSize)
            if bannerSpec.hasOverlay && !bannerSpec.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                bannerImg = renderWithCustomPrint(bannerImg, titleText: bannerSpec.title, fontName: bannerSpec.fontName, basePointSize: bannerSpec.basePointSize, targetSize: bannerSize)
            }
            let bannerURL = dir.appendingPathComponent("NKS2_hardware_banner.png")
            if savePNG(bannerImg, to: bannerURL) { writtenURLs.append(bannerURL) }
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        logs.insert(LogEntry(time: fmt.string(from: Date()), library: libName, action: action, source: source, dest: dir.path), at: 0)
        return writtenURLs
    }

    @discardableResult
    private func savePNG(_ img: NSImage, to url: URL) -> Bool {
        guard let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func saveCurrentSelection(saveThumbnail: Bool, saveBanner: Bool, actionName: String, doneMessage: String) {
        guard libraries.indices.contains(selectedMainIndex), let base = cleanOriginalImage else {
            statusLabel.stringValue = "Stage, Search, or Drop an Image First."
            return
        }
        let lib = libraries[selectedMainIndex]
        let bannerOnly = (!saveThumbnail && saveBanner)
        guard confirmOverwriteIfNeeded(for: [lib.name], checkBannerOnly: bannerOnly) else {
            statusLabel.stringValue = "Cancelled Replacing Artwork for \(lib.name)."
            return
        }

        // Only use overlays that have been explicitly committed via "Finalise".
        let effectiveTileSpec = finalizedTileSpec.hasOverlay ? finalizedTileSpec : FinalizedOverlaySpec()
        let effectiveBannerSpec = finalizedBannerSpec.hasOverlay ? finalizedBannerSpec : FinalizedOverlaySpec()

        let usedPrint = (saveThumbnail && effectiveTileSpec.hasOverlay) || (saveBanner && effectiveBannerSpec.hasOverlay)

        let written = writeAssets(
            for: lib.name,
            baseImage: base,
            action: usedPrint ? "\(actionName) + Print" : actionName,
            source: stagedSource,
            saveThumbnail: saveThumbnail,
            saveBanner: saveBanner,
            tileSpec: effectiveTileSpec,
            bannerSpec: effectiveBannerSpec
        )

        if hasAnyNIArtwork(forLibName: lib.name, fileManager: FileManager.default) {
            libraries[selectedMainIndex].hasNIArtwork = true
        }

        if let bURL = written.first(where: { $0.lastPathComponent == "NKS2_hardware_banner.png" }),
           let freshB = loadFreshImageNoCache(from: bURL) {
            bannerView?.image = freshB
            finalizedBannerPreviewImage = freshB
            if bannerOnly {
                setActiveURL(bURL.absoluteString)
            }
        }
        if let aURL = written.first(where: { $0.lastPathComponent == "MST_artwork.png" }),
           let freshA = loadFreshImageNoCache(from: aURL) {
            tileView?.image = freshA
            finalizedTilePreviewImage = freshA
            setActiveURL(aURL.absoluteString)
        }

        clearWebMemoryAndCache()
        updateSearchButtonSymbol(isSearchingMore: false)
        resetSearchBtn.isEnabled = false
        updateWebNavControls()
        tableView.reloadData()
        updateCheckedCount()

        if written.isEmpty {
            statusLabel.stringValue = "Warning: Failed to write files to \(niRoot.appendingPathComponent(lib.name).path)."
        } else {
            let names = written.map { $0.lastPathComponent }.joined(separator: ", ")
            statusLabel.stringValue = "\(doneMessage) (\(names)) for \(lib.name)."
        }
    }

    @objc func saveThumbnailOnly() {
        saveCurrentSelection(
            saveThumbnail: true,
            saveBanner: false,
            actionName: "Saved Thumbnail Only",
            doneMessage: "Saved Thumbnail Artwork"
        )
    }

    @objc func saveBannerOnly() {
        saveCurrentSelection(
            saveThumbnail: false,
            saveBanner: true,
            actionName: "Saved Banner Only",
            doneMessage: "Saved NKS2 Hardware Banner"
        )
    }

    @objc func saveSelected() {
        saveCurrentSelection(
            saveThumbnail: true,
            saveBanner: true,
            actionName: "Saved Both",
            doneMessage: "Saved Thumbnail & Banner Artwork"
        )
    }

    @objc func applyLocalToChecked() {
        let checkedWithLocal = libraries.filter { $0.isChecked && $0.localArtURL != nil }.map { $0.name }
        guard !checkedWithLocal.isEmpty else {
            statusLabel.stringValue = "No Ticked Libraries Have Existing Folder Art."
            return
        }
        guard confirmOverwriteIfNeeded(for: checkedWithLocal) else {
            statusLabel.stringValue = "Batch Existing Art Apply Cancelled."
            return
        }

        var count = 0
        for i in libraries.indices where libraries[i].isChecked {
            if let local = libraries[i].localArtURL, let img = loadFreshImageNoCache(from: local) {
                writeAssets(for: libraries[i].name, baseImage: img, action: "Batch Existing Art", source: local.lastPathComponent)
                libraries[i].hasNIArtwork = true
                libraries[i].isChecked = false
                count += 1
            }
        }
        rebuildFilteredList(preserveSelection: true)
        statusLabel.stringValue = "Used Existing Art for \(count) Ticked Libraries."
    }

    @objc func applyStagedToChecked() {
        guard let base = cleanOriginalImage else {
            statusLabel.stringValue = "Search, Choose, or Drag an Image First."
            return
        }
        let checkedNames = libraries.filter { $0.isChecked }.map { $0.name }
        guard !checkedNames.isEmpty else {
            statusLabel.stringValue = "Tick at Least One Library in the Batch Column First."
            return
        }
        guard confirmOverwriteIfNeeded(for: checkedNames) else {
            statusLabel.stringValue = "Batch Search Result Apply Cancelled."
            return
        }

        // Only apply overlays that were explicitly finalised with "Finalise"
        let effectiveTileSpec = finalizedTileSpec.hasOverlay ? finalizedTileSpec : FinalizedOverlaySpec()
        let effectiveBannerSpec = finalizedBannerSpec.hasOverlay ? finalizedBannerSpec : FinalizedOverlaySpec()

        var count = 0
        for i in libraries.indices where libraries[i].isChecked {
            writeAssets(
                for: libraries[i].name,
                baseImage: base,
                action: "Batch Search/Preview",
                source: stagedSource,
                saveThumbnail: true,
                saveBanner: true,
                tileSpec: effectiveTileSpec,
                bannerSpec: effectiveBannerSpec
            )
            libraries[i].hasNIArtwork = true
            libraries[i].isChecked = false
            count += 1
        }
        clearWebMemoryAndCache()
        updateSearchButtonSymbol(isSearchingMore: false)
        resetSearchBtn.isEnabled = false
        updateWebNavControls()
        rebuildFilteredList(preserveSelection: true)
        statusLabel.stringValue = "Applied Search/Preview Result to \(count) Ticked Libraries and Cleared Temporary Search Memory."
    }

    @objc func restoreBackup() {
        guard libraries.indices.contains(selectedMainIndex) else { return }
        let lib = libraries[selectedMainIndex]
        let fm = FileManager.default
        let dir = niRoot.appendingPathComponent(lib.name)
        let bRoot = dir.appendingPathComponent("_backups")
        guard let snaps = try? fm.contentsOfDirectory(atPath: bRoot.path).sorted(), let latest = snaps.last else {
            statusLabel.stringValue = "No Backup Found for \(lib.name)."
            return
        }
        let snapDir = bRoot.appendingPathComponent(latest)
        if let files = try? fm.contentsOfDirectory(atPath: snapDir.path) {
            for f in files {
                let dest = dir.appendingPathComponent(f)
                try? fm.removeItem(at: dest)
                try? fm.copyItem(at: snapDir.appendingPathComponent(f), to: dest)
            }
        }
        try? fm.removeItem(at: snapDir)
        selectMainIndex(selectedMainIndex)
        statusLabel.stringValue = "Restored Backup for \(lib.name)."
    }

    @objc func checkAllVisible() {
        for idx in filteredIndices {
            libraries[idx].isChecked = true
        }
        tableView.reloadData()
        updateCheckedCount()
    }

    @objc func uncheckAll() {
        for i in libraries.indices { libraries[i].isChecked = false }
        tableView.reloadData()
        updateCheckedCount()
    }

    @objc func checkNeedsWithLocal() {
        for idx in filteredIndices {
            libraries[idx].isChecked = !libraries[idx].hasNIArtwork && (libraries[idx].localArtURL != nil)
        }
        tableView.reloadData()
        updateCheckedCount()
    }

    private func updateCheckedCount() {
        let n = libraries.filter { $0.isChecked }.count
        checkedLabel.stringValue = "\(n) Ticked"
    }

    @objc func showAlteredLog() {
        let alert = NSAlert()
        alert.messageText = "Altered Libraries (\(logs.count))"
        let text = logs.isEmpty ? "No Libraries Altered Yet." : logs.map { "\($0.time) | \($0.library) | \($0.action) (\($0.source))" }.joined(separator: "\n")
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Copy List")
        if alert.runModal() == .alertSecondButtonReturn {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            statusLabel.stringValue = "Copied Altered Log to Clipboard."
        }
    }

    @objc func exportVendorCSV() {
        guard !libraries.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Kontakt_Libraries_Vendor_Guide.csv"
        if panel.runModal() == .OK, let url = panel.url {
            var out = "Library Folder,Detected Vendor Folder,Artwork Installed,Path\n"
            for l in libraries {
                out += "\"\(l.name)\",\"\(l.vendor)\",\"\(l.hasNIArtwork ? "Yes" : "No")\",\"\(l.path.path)\"\n"
            }
            try? out.write(to: url, atomically: true, encoding: .utf8)
            statusLabel.stringValue = "Saved CSV to \(url.lastPathComponent)."
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        return filteredIndices.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let mainIdx = filteredIndices[row]
        let lib = libraries[mainIdx]
        let colID = tableColumn?.identifier.rawValue ?? "lib"

        if colID == "batch" {
            let cell = NSTableCellView()
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(rowCheckboxToggled(_:)))
            box.state = lib.isChecked ? .on : .off
            box.tag = mainIdx
            box.frame = NSRect(x: 19, y: 3, width: 22, height: 18)
            cell.addSubview(box)
            return cell
        } else {
            let cell = NSTableCellView()
            let tagStr = lib.hasNIArtwork ? "[OK]" : (lib.localArtURL != nil ? "[Local]" : "[New]")
            let label = NSTextField(labelWithString: "\(tagStr) \(lib.name)")
            label.font = NSFont.systemFont(ofSize: 12)
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: 6, y: 3, width: 334, height: 18)
            cell.addSubview(label)
            return cell
        }
    }

    @objc func rowCheckboxToggled(_ sender: NSButton) {
        let mainIdx = sender.tag
        if libraries.indices.contains(mainIdx) {
            libraries[mainIdx].isChecked = (sender.state == .on)
            updateCheckedCount()
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        if row >= 0 { selectFilteredRow(row) }
    }
}

private extension Array where Element == String {
    func plusCount(_ count: Int) -> [String] {
        return Array(self.prefix(Swift.max(0, count)))
    }
}

let app = NSApplication.shared
let delegate = AppController()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
