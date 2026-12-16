// Atlas PDF 1.0.0 — lightweight native PDF reader/editor for Intel Macs on macOS Catalina+.
// Single-file AppKit + PDFKit app. No third-party dependencies.
import AppKit
import PDFKit
import Vision
import Quartz

enum Tool: String, CaseIterable {
    case select = "Select / Fill forms"
    case highlight = "Highlight text"
    case underline = "Underline text"
    case strike = "Strikethrough text"
    case note = "Sticky note"
    case text = "Text box"
    case replace = "Edit text (cover + type)"
    case draw = "Draw / pen"
    case line = "Line / arrow"
    case rect = "Rectangle"
    case ellipse = "Ellipse"
    case redact = "Redact (black out)"
    case crop = "Crop page"
    case signature = "Place signature"
    case stamp = "Stamp"
    case image = "Place image"
    case eraser = "Erase annotation"
}

final class EditorPDFView: PDFView {
    weak var controller: AppController?
    override func mouseDown(with event: NSEvent) {
        if controller?.handleMouseDown(event, in: self) == true { return }
        super.mouseDown(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        if controller?.handleMouseDragged(event, in: self) == true { return }
        super.mouseDragged(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        if controller?.handleMouseUp(event, in: self) == true { return }
        super.mouseUp(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) == true { return }
        super.keyDown(with: event)
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { return .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
        if let u = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) {
            controller?.openURL(u); return true
        }
        return false
    }
}

final class SignaturePadView: NSView {
    var strokes: [[NSPoint]] = []
    private var current: [NSPoint] = []
    override var isFlipped: Bool { return false }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill(); bounds.fill()
        NSColor.lightGray.setStroke(); bounds.frame()
        NSColor.black.setStroke()
        for s in strokes + [current] where s.count > 1 {
            let p = NSBezierPath(); p.lineWidth = 2.5; p.lineCapStyle = .round; p.lineJoinStyle = .round
            p.move(to: s[0]); for pt in s.dropFirst() { p.line(to: pt) }; p.stroke()
        }
    }
    override func mouseDown(with e: NSEvent) { current = [convert(e.locationInWindow, from: nil)]; needsDisplay = true }
    override func mouseDragged(with e: NSEvent) { current.append(convert(e.locationInWindow, from: nil)); needsDisplay = true }
    override func mouseUp(with e: NSEvent) {
        if current.count > 1 { strokes.append(current) }; current = []; needsDisplay = true
    }
    func clear() { strokes = []; current = []; needsDisplay = true }
    func normalizedStrokes() -> [[NSPoint]] {
        return strokes.map { s in s.map { NSPoint(x: $0.x / max(bounds.width, 1), y: $0.y / max(bounds.height, 1)) } }
    }
}

struct OutlineEntry { let label: String; let depth: Int; let destination: PDFDestination? }

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var window: NSWindow!
    var pdfView: EditorPDFView!
    var thumbnailView: PDFThumbnailView!
    var outlineView: NSScrollView!
    var outlineTable: NSTableView!
    var outlineEntries: [OutlineEntry] = []
    var sidebar: NSView!
    var statusLabel: NSTextField!
    var pageField: NSTextField!
    var searchField: NSSearchField!
    var toolPopup: NSPopUpButton!
    var colorWell: NSColorWell!
    var sizePopup: NSPopUpButton!
    var stampPopup: NSPopUpButton!

    var document: PDFDocument? { return pdfView.document }
    var currentURL: URL?
    var modified = false
    var tool: Tool = .select
    var undoStack: [Data] = []
    var redoStack: [Data] = []
    var searchResults: [PDFSelection] = []
    var searchIndex = -1
    var signatureStrokes: [[NSPoint]] = []
    var pendingImage: NSImage?
    var autosaveTimer: Timer?

    // drag state
    var dragPage: PDFPage?
    var dragStart: NSPoint = .zero
    var dragPoints: [NSPoint] = []
    var tempAnnotation: PDFAnnotation?
    var movingAnnotation: PDFAnnotation?
    var moveOffset: NSPoint = .zero
    var selectedAnnotation: PDFAnnotation?
    var selectedPage: PDFPage?

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenus()
        buildWindow()
        loadSignature()
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.writeRecovery() }
        if let path = ProcessInfo.processInfo.arguments.dropFirst().first, path.hasSuffix(".pdf") {
            openURL(URL(fileURLWithPath: path))
        } else {
            checkRecovery()
        }
        updateStatus()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { return true }
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        openURL(URL(fileURLWithPath: filename)); return true
    }
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        if let f = filenames.first { openURL(URL(fileURLWithPath: f)) }
        sender.reply(toOpenOrPrint: .success)
    }

    // MARK: UI construction
    func button(_ title: String, _ action: Selector, tip: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded; b.font = NSFont.systemFont(ofSize: 11); b.toolTip = tip
        b.setContentHuggingPriority(.required, for: .horizontal)
        return b
    }
    func label(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s); l.font = NSFont.systemFont(ofSize: 11); return l
    }
    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Atlas PDF"
        window.minSize = NSSize(width: 860, height: 560)
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("AtlasPDFMain")

        pdfView = EditorPDFView()
        pdfView.controller = self
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displayBox = .cropBox
        pdfView.backgroundColor = NSColor(calibratedWhite: 0.22, alpha: 1)
        pdfView.registerForDraggedTypes([.fileURL])
        pdfView.translatesAutoresizingMaskIntoConstraints = false

        thumbnailView = PDFThumbnailView()
        thumbnailView.pdfView = pdfView
        thumbnailView.thumbnailSize = NSSize(width: 118, height: 152)
        thumbnailView.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 1)
        outlineTable = NSTableView()
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("outline"))
        col.title = "Bookmarks"; col.width = 220
        outlineTable.addTableColumn(col)
        outlineTable.headerView = nil
        outlineTable.dataSource = self
        outlineTable.delegate = self
        outlineTable.target = self
        outlineTable.action = #selector(outlineClicked)
        outlineView = NSScrollView()
        outlineView.documentView = outlineTable
        outlineView.hasVerticalScroller = true
        outlineView.isHidden = true
        for v in [thumbnailView, outlineView] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        sidebar = NSView()
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(thumbnailView); sidebar.addSubview(outlineView)
        NSLayoutConstraint.activate([
            thumbnailView.topAnchor.constraint(equalTo: sidebar.topAnchor),
            thumbnailView.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            thumbnailView.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            thumbnailView.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            outlineView.topAnchor.constraint(equalTo: sidebar.topAnchor),
            outlineView.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            outlineView.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            outlineView.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
        ])

        toolPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        toolPopup.addItems(withTitles: Tool.allCases.map { $0.rawValue })
        toolPopup.target = self; toolPopup.action = #selector(toolChanged)
        toolPopup.font = NSFont.systemFont(ofSize: 11)
        colorWell = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 22))
        colorWell.color = NSColor(calibratedRed: 1, green: 0.85, blue: 0.2, alpha: 1)
        sizePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        sizePopup.addItems(withTitles: ["10", "12", "14", "18", "24", "36"])
        sizePopup.selectItem(withTitle: "14"); sizePopup.font = NSFont.systemFont(ofSize: 11)
        stampPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        stampPopup.addItems(withTitles: ["APPROVED", "PAID", "DRAFT", "CONFIDENTIAL", "RECEIVED", "✓", "✗", "Date"])
        stampPopup.font = NSFont.systemFont(ofSize: 11)

        searchField = NSSearchField(frame: NSRect(x: 0, y: 0, width: 170, height: 24))
        searchField.placeholderString = "Search PDF"
        searchField.target = self; searchField.action = #selector(searchAction)
        pageField = NSTextField(frame: NSRect(x: 0, y: 0, width: 52, height: 22))
        pageField.alignment = .center; pageField.target = self; pageField.action = #selector(goToPageField)
        pageField.font = NSFont.systemFont(ofSize: 11)

        let row1 = NSStackView(views: [
            button("Open", #selector(openAction), tip: "Open PDF (Cmd+O)"),
            button("Save", #selector(saveAction), tip: "Save (Cmd+S)"),
            button("Save As", #selector(saveAsAction), tip: "Save a copy"),
            button("Print", #selector(printAction), tip: "Print (Cmd+P)"),
            label("│"),
            button("◀", #selector(prevPage), tip: "Previous page"),
            pageField,
            button("▶", #selector(nextPage), tip: "Next page"),
            button("−", #selector(zoomOut), tip: "Zoom out"),
            button("Fit", #selector(zoomFit), tip: "Fit width"),
            button("+", #selector(zoomIn), tip: "Zoom in"),
            label("│"),
            button("Pages", #selector(showThumbnails), tip: "Page thumbnails"),
            button("Outline", #selector(showOutline), tip: "Bookmarks / outline"),
            button("Hide side", #selector(toggleSidebar), tip: "Show/hide sidebar"),
            label("│"),
            searchField,
            button("Find next", #selector(findNext), tip: "Next search result"),
        ])
        row1.orientation = .horizontal; row1.spacing = 5; row1.alignment = .centerY
        let row2 = NSStackView(views: [
            label("Tool:"), toolPopup,
            label("Color:"), colorWell,
            label("Size:"), sizePopup,
            label("Stamp:"), stampPopup,
            button("Highlight selection", #selector(highlightSelection), tip: "Select text first, then click"),
            button("Sign…", #selector(signAction), tip: "Draw your signature, then place it"),
            button("Undo", #selector(undoAction), tip: "Undo (Cmd+Z)"),
            button("Redo", #selector(redoAction), tip: "Redo (Cmd+Shift+Z)"),
            button("Delete selected", #selector(deleteSelected), tip: "Delete clicked annotation"),
        ])
        row2.orientation = .horizontal; row2.spacing = 5; row2.alignment = .centerY

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle

        let split = NSSplitView()
        split.isVertical = true; split.dividerStyle = .thin
        split.translatesAutoresizingMaskIntoConstraints = false
        split.addSubview(sidebar); split.addSubview(pdfView)

        let content = NSView()
        content.addSubview(row1); content.addSubview(row2); content.addSubview(split); content.addSubview(statusLabel)
        for v in [row1, row2, statusLabel] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            row1.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            row1.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            row1.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -8),
            row2.topAnchor.constraint(equalTo: row1.bottomAnchor, constant: 5),
            row2.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            row2.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -8),
            split.topAnchor.constraint(equalTo: row2.bottomAnchor, constant: 6),
            split.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            split.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            split.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -4),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            statusLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -5),
            sidebar.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            pdfView.widthAnchor.constraint(greaterThanOrEqualToConstant: 420),
        ])
        window.contentView = content
        window.makeKeyAndOrderFront(nil)
        split.setPosition(168, ofDividerAt: 0)
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged),
            name: Notification.Name.PDFViewPageChanged, object: pdfView)
        NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged),
            name: Notification.Name.PDFViewScaleChanged, object: pdfView)
    }

    func menuItem(_ title: String, _ action: Selector?, key: String = "", mod: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mod
        if action != nil { i.target = self }
        return i
    }
    func buildMenus() {
        let main = NSMenu()
        let appMenu = NSMenu(title: "Atlas PDF")
        appMenu.addItem(menuItem("About Atlas PDF", #selector(aboutAction)))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem("Quit Atlas PDF", #selector(NSApplication.terminate(_:)), key: "q"))
        appMenu.items.last?.target = NSApp
        let appItem = NSMenuItem(); appItem.submenu = appMenu; main.addItem(appItem)

        let file = NSMenu(title: "File")
        file.addItem(menuItem("Open…", #selector(openAction), key: "o"))
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "Open Recent"); recentMenu.delegate = self
        recent.submenu = recentMenu; file.addItem(recent)
        file.addItem(menuItem("New Blank PDF", #selector(newBlank)))
        file.addItem(menuItem("New PDF from Images…", #selector(imagesToPDF)))
        file.addItem(.separator())
        file.addItem(menuItem("Save", #selector(saveAction), key: "s"))
        file.addItem(menuItem("Save As…", #selector(saveAsAction), key: "s", mod: [.command, .shift]))
        file.addItem(menuItem("Flatten & Save As… (burn annotations/forms)", #selector(flattenSaveAs)))
        file.addItem(menuItem("Compress & Save As…", #selector(compressSaveAs)))
        file.addItem(menuItem("Password Protect & Save As…", #selector(passwordSaveAs)))
        file.addItem(.separator())
        file.addItem(menuItem("Merge PDFs into This…", #selector(mergeAction)))
        file.addItem(menuItem("Insert PDF Pages Here…", #selector(insertPDFAction)))
        file.addItem(menuItem("Extract Pages…", #selector(extractAction)))
        file.addItem(menuItem("Split into Single Pages…", #selector(splitAction)))
        file.addItem(.separator())
        file.addItem(menuItem("Export Pages as Images…", #selector(exportImages)))
        file.addItem(menuItem("Export All Text…", #selector(exportText)))
        file.addItem(menuItem("OCR This Page (copy text)", #selector(ocrPage)))
        file.addItem(menuItem("OCR Whole PDF…", #selector(ocrAll)))
        file.addItem(.separator())
        file.addItem(menuItem("Document Info / Metadata…", #selector(metadataAction)))
        file.addItem(menuItem("Print…", #selector(printAction), key: "p"))
        let fi = NSMenuItem(); fi.submenu = file; main.addItem(fi)

        let edit = NSMenu(title: "Edit")
        edit.addItem(menuItem("Undo", #selector(undoAction), key: "z"))
        edit.addItem(menuItem("Redo", #selector(redoAction), key: "z", mod: [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(menuItem("Copy Selected Text", #selector(copySelection), key: "c"))
        edit.addItem(menuItem("Select All Text on Page", #selector(selectAllPage), key: "a"))
        edit.addItem(menuItem("Delete Selected Annotation", #selector(deleteSelected), key: "\u{7f}", mod: []))
        edit.addItem(.separator())
        edit.addItem(menuItem("Highlight Selection", #selector(highlightSelection), key: "h", mod: [.command, .shift]))
        edit.addItem(menuItem("Draw Signature…", #selector(signAction)))
        edit.addItem(menuItem("Insert Image… (then click page)", #selector(insertImageAction)))
        let ei = NSMenuItem(); ei.submenu = edit; main.addItem(ei)

        let view = NSMenu(title: "View")
        view.addItem(menuItem("Zoom In", #selector(zoomIn), key: "+"))
        view.addItem(menuItem("Zoom Out", #selector(zoomOut), key: "-"))
        view.addItem(menuItem("Fit Width", #selector(zoomFit), key: "0"))
        view.addItem(menuItem("Actual Size", #selector(zoomActual), key: "1"))
        view.addItem(.separator())
        view.addItem(menuItem("Continuous Scroll", #selector(modeContinuous)))
        view.addItem(menuItem("Single Page", #selector(modeSingle)))
        view.addItem(menuItem("Two Pages", #selector(modeTwoUp)))
        view.addItem(.separator())
        view.addItem(menuItem("Night Mode (invert)", #selector(nightMode)))
        view.addItem(menuItem("Sepia Background", #selector(sepiaMode)))
        view.addItem(menuItem("Normal Background", #selector(normalMode)))
        view.addItem(.separator())
        view.addItem(menuItem("Show/Hide Sidebar", #selector(toggleSidebar), key: "b", mod: [.command, .shift]))
        let vi = NSMenuItem(); vi.submenu = view; main.addItem(vi)

        let pages = NSMenu(title: "Pages")
        pages.addItem(menuItem("Rotate Page Right", #selector(rotatePage), key: "r", mod: [.command, .shift]))
        pages.addItem(menuItem("Rotate All Pages Right", #selector(rotateAll)))
        pages.addItem(menuItem("Delete Page", #selector(deletePage)))
        pages.addItem(menuItem("Duplicate Page", #selector(duplicatePage)))
        pages.addItem(menuItem("Insert Blank Page After", #selector(insertBlank)))
        pages.addItem(menuItem("Move Page Earlier", #selector(movePageEarlier)))
        pages.addItem(menuItem("Move Page Later", #selector(movePageLater)))
        pages.addItem(.separator())
        pages.addItem(menuItem("Reset Crop on Page", #selector(resetCrop)))
        pages.addItem(menuItem("Add Page Numbers to All Pages", #selector(addPageNumbers)))
        pages.addItem(menuItem("Add Watermark to All Pages…", #selector(addWatermark)))
        pages.addItem(menuItem("Remove All Annotations on Page", #selector(clearAnnotationsPage)))
        let pi = NSMenuItem(); pi.submenu = pages; main.addItem(pi)

        let win = NSMenu(title: "Window")
        win.addItem(menuItem("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        win.items.last?.target = nil
        let wi = NSMenuItem(); wi.submenu = win; main.addItem(wi)
        NSApp.mainMenu = main
        NSApp.windowsMenu = win
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.title == "Open Recent" else { return }
        menu.removeAllItems()
        for u in NSDocumentController.shared.recentDocumentURLs.prefix(12) {
            let i = NSMenuItem(title: u.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = u; i.toolTip = u.path
            menu.addItem(i)
        }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No Recent PDFs", action: nil, keyEquivalent: "")) }
    }
    @objc func openRecent(_ sender: NSMenuItem) {
        if let u = sender.representedObject as? URL { openURL(u) }
    }
    @objc func aboutAction() {
        alert("Atlas PDF 1.0.0", "Lightweight native PDF reader & editor for Intel Macs (macOS Catalina and later).\n\nRead, search, highlight, annotate, edit text, fill forms, sign, stamp, redact, crop, merge, split, extract, compress, password-protect, OCR and export — no account, no subscription, works offline.")
    }

    // MARK: Helpers
    func alert(_ title: String, _ msg: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = msg
        a.addButton(withTitle: "OK"); a.runModal()
    }
    func confirm(_ title: String, _ msg: String, ok: String = "OK") -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = msg
        a.addButton(withTitle: ok); a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn
    }
    func promptText(_ title: String, _ msg: String, initial: String = "", multiline: Bool = false) -> String? {
        let a = NSAlert(); a.messageText = title; a.informativeText = msg
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        if multiline {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: 110))
            let tv = NSTextView(frame: scroll.bounds)
            tv.string = initial; tv.font = NSFont.systemFont(ofSize: 13)
            tv.isRichText = false; tv.autoresizingMask = [.width, .height]
            scroll.documentView = tv; scroll.hasVerticalScroller = true
            a.accessoryView = scroll
            a.window.initialFirstResponder = tv
            if a.runModal() == .alertFirstButtonReturn { return tv.string }
            return nil
        } else {
            let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
            tf.stringValue = initial
            a.accessoryView = tf
            a.window.initialFirstResponder = tf
            if a.runModal() == .alertFirstButtonReturn { return tf.stringValue }
            return nil
        }
    }
    var fontSize: CGFloat { return CGFloat(Double(sizePopup.titleOfSelectedItem ?? "14") ?? 14) }
    var currentPage: PDFPage? { return pdfView.currentPage }
    var currentPageIndex: Int {
        guard let d = document, let p = currentPage else { return 0 }
        return d.index(for: p)
    }
    func markModified() { modified = true; updateStatus() }
    func pushUndo() {
        guard let d = document, let data = d.dataRepresentation() else { return }
        undoStack.append(data)
        if undoStack.count > 25 { undoStack.removeFirst() }
        redoStack.removeAll()
    }
    func restore(data: Data) {
        let idx = currentPageIndex
        guard let d = PDFDocument(data: data) else { return }
        pdfView.document = d
        if idx < d.pageCount, let p = d.page(at: idx) { pdfView.go(to: p) }
        selectedAnnotation = nil; markModified()
    }
    @objc func undoAction() {
        guard let data = undoStack.popLast(), let cur = document?.dataRepresentation() else { return }
        redoStack.append(cur); restore(data: data)
    }
    @objc func redoAction() {
        guard let data = redoStack.popLast(), let cur = document?.dataRepresentation() else { return }
        undoStack.append(cur); restore(data: data)
    }
    @objc func pageChanged() { updateStatus() }
    @objc func scaleChanged() { updateStatus() }
    func updateStatus() {
        guard statusLabel != nil else { return }
        if let d = document {
            let name = currentURL?.lastPathComponent ?? "Untitled.pdf"
            statusLabel.stringValue = "\(name)\(modified ? "  •  unsaved changes" : "")   —   Page \(currentPageIndex + 1) of \(d.pageCount)   •   \(Int(pdfView.scaleFactor * 100))%   •   Tool: \(tool.rawValue)"
            pageField.stringValue = "\(currentPageIndex + 1)"
            window.title = "Atlas PDF — \(name)\(modified ? " •" : "")"
        } else {
            statusLabel.stringValue = "Open a PDF (Cmd+O) or drag one into this window. File ▸ New Blank PDF / New PDF from Images also work."
            window.title = "Atlas PDF"
        }
    }
    func requireDocument() -> PDFDocument? {
        if let d = document { return d }
        alert("No PDF open", "Open a PDF first (Cmd+O).")
        return nil
    }
    func confirmDiscardIfNeeded() -> Bool {
        if !modified || document == nil { return true }
        let a = NSAlert(); a.messageText = "Unsaved changes"
        a.informativeText = "Save changes before continuing?"
        a.addButton(withTitle: "Save"); a.addButton(withTitle: "Discard"); a.addButton(withTitle: "Cancel")
        let r = a.runModal()
        if r == .alertFirstButtonReturn { return saveDocument() }
        return r == .alertSecondButtonReturn
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { return confirmDiscardIfNeeded() }

    // MARK: Open / save
    @objc func openAction() {
        let p = NSOpenPanel(); p.allowedFileTypes = ["pdf"]; p.allowsMultipleSelection = false
        p.message = "Choose a PDF to open"
        if p.runModal() == .OK, let u = p.url { openURL(u) }
    }
    func openURL(_ url: URL) {
        guard confirmDiscardIfNeeded() else { return }
        guard let d = PDFDocument(url: url) else {
            alert("Could not open", "Atlas PDF could not read \(url.lastPathComponent). It may be damaged or not a real PDF.")
            return
        }
        if d.isLocked {
            for _ in 0..<3 {
                guard let pw = promptText("Password required", "This PDF is password protected. Enter its password:") else { return }
                if d.unlock(withPassword: pw) { break }
            }
            if d.isLocked { alert("Still locked", "That password did not unlock the PDF."); return }
        }
        pdfView.document = d
        currentURL = url; modified = false
        undoStack.removeAll(); redoStack.removeAll(); searchResults = []; searchIndex = -1
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        reloadOutline()
        pdfView.autoScales = true
        if let p = d.page(at: 0) { pdfView.go(to: p) }
        updateStatus()
    }
    func setNewDocument(_ d: PDFDocument) {
        guard confirmDiscardIfNeeded() else { return }
        pdfView.document = d; currentURL = nil; modified = true
        reloadOutline()
        undoStack.removeAll(); redoStack.removeAll()
        if let p = d.page(at: 0) { pdfView.go(to: p) }
        updateStatus()
    }
    @objc func newBlank() {
        let d = PDFDocument()
        let page = PDFPage()
        page.setBounds(NSRect(x: 0, y: 0, width: 595, height: 842), for: .mediaBox)
        page.setBounds(NSRect(x: 0, y: 0, width: 595, height: 842), for: .cropBox)
        d.insert(page, at: 0)
        setNewDocument(d)
    }
    @objc func imagesToPDF() {
        let p = NSOpenPanel(); p.allowedFileTypes = ["png", "jpg", "jpeg", "heic", "tiff", "gif"]
        p.allowsMultipleSelection = true; p.message = "Choose images — each becomes one page, in name order"
        guard p.runModal() == .OK, !p.urls.isEmpty else { return }
        let d = PDFDocument()
        for u in p.urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let img = NSImage(contentsOf: u), img.size.width > 0 else { continue }
            let maxW: CGFloat = 595, maxH: CGFloat = 842
            let scale = min(maxW / img.size.width, maxH / img.size.height, 1)
            let size = NSSize(width: img.size.width * scale, height: img.size.height * scale)
            if let page = PDFPage(image: img) {
                page.setBounds(NSRect(origin: .zero, size: size), for: .mediaBox)
                page.setBounds(NSRect(origin: .zero, size: size), for: .cropBox)
                d.insert(page, at: d.pageCount)
            }
        }
        if d.pageCount > 0 { setNewDocument(d) } else { alert("No images", "None of those files could be read as images.") }
    }
    @discardableResult
    func saveDocument() -> Bool {
        guard let d = document else { return false }
        if let u = currentURL {
            if d.write(to: u) { modified = false; clearRecovery(); updateStatus(); return true }
            alert("Save failed", "Could not write to \(u.path). Try Save As to another folder.")
            return false
        }
        return saveAs()
    }
    @discardableResult
    func saveAs() -> Bool {
        guard let d = document else { return false }
        let p = NSSavePanel(); p.allowedFileTypes = ["pdf"]
        p.nameFieldStringValue = currentURL?.lastPathComponent ?? "Untitled.pdf"
        guard p.runModal() == .OK, let u = p.url else { return false }
        if d.write(to: u) {
            currentURL = u; modified = false; clearRecovery()
            NSDocumentController.shared.noteNewRecentDocumentURL(u)
            updateStatus(); return true
        }
        alert("Save failed", "Could not write the PDF there.")
        return false
    }
    @objc func saveAction() { saveDocument() }
    @objc func saveAsAction() { saveAs() }
    @objc func printAction() {
        guard requireDocument() != nil else { return }
        let op = NSPrintOperation(view: pdfView)
        op.printInfo.horizontalPagination = .fit
        op.printInfo.verticalPagination = .fit
        op.run()
    }
    func recoveryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AtlasPDF", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("recovery.pdf")
    }
    func writeRecovery() {
        guard modified, let d = document else { return }
        d.write(to: recoveryURL())
    }
    func clearRecovery() { try? FileManager.default.removeItem(at: recoveryURL()) }
    func checkRecovery() {
        let u = recoveryURL()
        guard FileManager.default.fileExists(atPath: u.path), let d = PDFDocument(url: u), d.pageCount > 0 else { return }
        if confirm("Recover unsaved PDF?", "Atlas PDF found an autosaved copy from last time (the app may have closed without saving). Open it?", ok: "Open recovered copy") {
            pdfView.document = d; currentURL = nil; modified = true; updateStatus()
        } else {
            clearRecovery()
        }
    }

    // MARK: View / navigation / search
    @objc func prevPage() { pdfView.goToPreviousPage(nil); updateStatus() }
    @objc func nextPage() { pdfView.goToNextPage(nil); updateStatus() }
    @objc func goToPageField() {
        guard let d = document, let n = Int(pageField.stringValue), n >= 1, n <= d.pageCount,
              let p = d.page(at: n - 1) else { updateStatus(); return }
        pdfView.go(to: p); updateStatus()
    }
    @objc func zoomIn() { pdfView.autoScales = false; pdfView.scaleFactor = min(pdfView.scaleFactor * 1.25, 8); updateStatus() }
    @objc func zoomOut() { pdfView.autoScales = false; pdfView.scaleFactor = max(pdfView.scaleFactor / 1.25, 0.1); updateStatus() }
    @objc func zoomFit() { pdfView.autoScales = true; updateStatus() }
    @objc func zoomActual() { pdfView.autoScales = false; pdfView.scaleFactor = 1; updateStatus() }
    @objc func modeContinuous() { pdfView.displayMode = .singlePageContinuous }
    @objc func modeSingle() { pdfView.displayMode = .singlePage }
    @objc func modeTwoUp() { pdfView.displayMode = .twoUpContinuous }
    @objc func nightMode() {
        pdfView.wantsLayer = true
        pdfView.layer?.filters = [CIFilter(name: "CIColorInvert")].compactMap { $0 }
        pdfView.backgroundColor = .black
    }
    @objc func sepiaMode() {
        pdfView.layer?.filters = []
        pdfView.backgroundColor = NSColor(calibratedRed: 0.93, green: 0.87, blue: 0.74, alpha: 1)
    }
    @objc func normalMode() {
        pdfView.layer?.filters = []
        pdfView.backgroundColor = NSColor(calibratedWhite: 0.22, alpha: 1)
    }
    @objc func toggleSidebar() { sidebar.isHidden = !sidebar.isHidden }
    @objc func showThumbnails() { sidebar.isHidden = false; thumbnailView.isHidden = false; outlineView.isHidden = true }
    @objc func showOutline() { sidebar.isHidden = false; thumbnailView.isHidden = true; outlineView.isHidden = false }
    @objc func searchAction() {
        guard let d = document else { return }
        let q = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        searchResults = q.isEmpty ? [] : d.findString(q, withOptions: [.caseInsensitive])
        pdfView.highlightedSelections = searchResults
        searchIndex = -1
        if searchResults.isEmpty {
            if !q.isEmpty { statusLabel.stringValue = "No matches for “\(q)”" }
        } else { findNext() }
    }
    @objc func findNext() {
        guard !searchResults.isEmpty else { searchAction(); return }
        searchIndex = (searchIndex + 1) % searchResults.count
        let sel = searchResults[searchIndex]
        pdfView.setCurrentSelection(sel, animate: true)
        pdfView.go(to: sel)
        statusLabel.stringValue = "Match \(searchIndex + 1) of \(searchResults.count) for “\(searchField.stringValue)”"
    }
    @objc func copySelection() {
        if let s = pdfView.currentSelection?.string, !s.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(s, forType: .string)
        }
    }
    @objc func selectAllPage() {
        guard let p = currentPage else { return }
        pdfView.setCurrentSelection(p.selection(for: p.bounds(for: .cropBox)), animate: false)
    }

    // MARK: Tools
    @objc func toolChanged() {
        tool = Tool(rawValue: toolPopup.titleOfSelectedItem ?? "") ?? .select
        if tool == .signature && signatureStrokes.isEmpty { signAction() }
        if tool == .image && pendingImage == nil { insertImageAction() }
        updateStatus()
    }
    func setTool(_ t: Tool) {
        tool = t; toolPopup.selectItem(withTitle: t.rawValue); updateStatus()
    }
    func makeAnnotation(_ bounds: NSRect, _ type: PDFAnnotationSubtype, page: PDFPage) -> PDFAnnotation {
        let a = PDFAnnotation(bounds: bounds, forType: type, withProperties: nil)
        page.addAnnotation(a)
        return a
    }
    func applyMarkup(_ type: PDFAnnotationSubtype) {
        guard let sel = pdfView.currentSelection, sel.string?.isEmpty == false else {
            alert("Select text first", "Drag over some text in the PDF, then use Highlight / Underline / Strikethrough.")
            return
        }
        pushUndo()
        for line in sel.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard bounds.width > 1, bounds.height > 1 else { continue }
                let a = makeAnnotation(bounds, type, page: page)
                a.color = type == .highlight ? colorWell.color.withAlphaComponent(0.45) : colorWell.color
            }
        }
        pdfView.clearSelection()
        markModified()
    }
    @objc func highlightSelection() { applyMarkup(.highlight) }
    @objc func deleteSelected() {
        guard let a = selectedAnnotation, let p = selectedPage else {
            alert("Nothing selected", "With the Select tool, click an annotation (highlight, note, text box…) first, then Delete.")
            return
        }
        pushUndo(); p.removeAnnotation(a)
        selectedAnnotation = nil; selectedPage = nil; markModified()
    }
    func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 51 || event.keyCode == 117 { // delete / forward delete
            if selectedAnnotation != nil { deleteSelected(); return true }
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "f" {
            window.makeFirstResponder(searchField); return true
        }
        return false
    }
    func pagePoint(_ event: NSEvent) -> (PDFPage, NSPoint)? {
        let vp = pdfView.convert(event.locationInWindow, from: nil)
        guard let page = pdfView.page(for: vp, nearest: true) else { return nil }
        return (page, pdfView.convert(vp, to: page))
    }
    func handleMouseDown(_ event: NSEvent, in view: EditorPDFView) -> Bool {
        guard document != nil, let (page, point) = pagePoint(event) else { return false }
        switch tool {
        case .select:
            if let a = page.annotation(at: point) {
                if a.type == "Widget" { return false } // let form fields work
                selectedAnnotation = a; selectedPage = page
                if event.clickCount == 2 { editAnnotation(a, page: page); return true }
                movingAnnotation = a
                moveOffset = NSPoint(x: point.x - a.bounds.origin.x, y: point.y - a.bounds.origin.y)
                pushUndo()
                statusLabel.stringValue = "Selected \(a.type ?? "annotation") — drag to move, Delete key removes, double-click edits text."
                return true
            }
            selectedAnnotation = nil; selectedPage = nil
            return false
        case .highlight, .underline, .strike:
            return false // let PDFView select text; applied on mouse up
        case .note:
            guard let text = promptText("Sticky note", "Note text:", multiline: true), !text.isEmpty else { return true }
            pushUndo()
            let a = makeAnnotation(NSRect(x: point.x, y: point.y, width: 24, height: 24), .text, page: page)
            a.contents = text; a.color = colorWell.color
            markModified(); return true
        case .text:
            guard let text = promptText("Text box", "Type the text to place here:", multiline: true), !text.isEmpty else { return true }
            pushUndo()
            addTextBox(text, rect: NSRect(x: point.x, y: point.y - fontSize * 2.2, width: 260, height: fontSize * 2.4),
                       page: page, color: colorWell.color, background: NSColor.white.withAlphaComponent(0.85))
            markModified(); return true
        case .signature:
            if signatureStrokes.isEmpty { signAction(); return true }
            pushUndo(); placeSignature(page: page, center: point); markModified(); return true
        case .stamp:
            pushUndo(); placeStamp(page: page, center: point); markModified(); return true
        case .image:
            guard let img = pendingImage else { insertImageAction(); return true }
            pushUndo(); placeImage(img, page: page, center: point); markModified(); return true
        case .eraser:
            if let a = page.annotation(at: point), a.type != "Widget" {
                pushUndo(); page.removeAnnotation(a); markModified()
            }
            return true
        case .draw, .line, .rect, .ellipse, .replace, .redact, .crop:
            dragPage = page; dragStart = point; dragPoints = [point]
            return true
        }
    }
    func handleMouseDragged(_ event: NSEvent, in view: EditorPDFView) -> Bool {
        if let a = movingAnnotation, let page = selectedPage, let (_, point) = pagePoint(event) {
            var b = a.bounds
            b.origin = NSPoint(x: point.x - moveOffset.x, y: point.y - moveOffset.y)
            a.bounds = b
            _ = page
            return true
        }
        guard let page = dragPage, let (_, point) = pagePoint(event) else { return false }
        dragPoints.append(point)
        if let t = tempAnnotation { page.removeAnnotation(t); tempAnnotation = nil }
        switch tool {
        case .draw, .line:
            let path = NSBezierPath()
            if tool == .line {
                path.move(to: dragStart); path.line(to: point)
            } else {
                path.move(to: dragPoints[0]); for p in dragPoints.dropFirst() { path.line(to: p) }
            }
            let a = makeAnnotation(path.bounds.insetBy(dx: -4, dy: -4), .ink, page: page)
            a.color = colorWell.color
            let border = PDFBorder(); border.lineWidth = max(1, fontSize / 7); a.border = border
            a.add(path)
            tempAnnotation = a
        case .rect, .ellipse, .replace, .redact, .crop:
            let r = rectFrom(dragStart, point)
            let a = makeAnnotation(r, tool == .ellipse ? .circle : .square, page: page)
            a.color = tool == .redact ? .black : colorWell.color
            a.interiorColor = tool == .redact ? .black : colorWell.color.withAlphaComponent(0.18)
            let border = PDFBorder(); border.lineWidth = 1.5; a.border = border
            tempAnnotation = a
        default:
            return false
        }
        return true
    }
    func handleMouseUp(_ event: NSEvent, in view: EditorPDFView) -> Bool {
        if movingAnnotation != nil {
            movingAnnotation = nil; markModified(); return true
        }
        switch tool {
        case .highlight: applyMarkup(.highlight); return true
        case .underline: applyMarkup(.underline); return true
        case .strike: applyMarkup(.strikeOut); return true
        default: break
        }
        guard let page = dragPage, let (_, point) = pagePoint(event) else { return false }
        let r = rectFrom(dragStart, point)
        defer { dragPage = nil; dragPoints = []; tempAnnotation = nil }
        switch tool {
        case .draw, .line, .rect, .ellipse:
            guard tempAnnotation != nil else { return true }
            pushUndoBeforeTemp(page: page)
            markModified(); return true
        case .replace:
            if let t = tempAnnotation { page.removeAnnotation(t); tempAnnotation = nil }
            guard r.width > 8, r.height > 6,
                  let text = promptText("Edit text", "New text (covers the old text underneath):", multiline: true),
                  !text.isEmpty else { return true }
            pushUndo()
            let cover = makeAnnotation(r, .square, page: page)
            cover.color = .white; cover.interiorColor = .white
            let b = PDFBorder(); b.lineWidth = 0; cover.border = b
            addTextBox(text, rect: r, page: page, color: .black, background: .white)
            markModified(); return true
        case .redact:
            if let t = tempAnnotation { page.removeAnnotation(t); tempAnnotation = nil }
            guard r.width > 8, r.height > 6 else { return true }
            guard confirm("Redact this area?",
                          "The black box is burned into a flattened copy of this page so the text underneath cannot be copied out. This page becomes an image (slightly larger file). Undo is available.",
                          ok: "Redact") else { return true }
            pushUndo()
            rasterizePage(page, redactions: [r])
            markModified(); return true
        case .crop:
            if let t = tempAnnotation { page.removeAnnotation(t); tempAnnotation = nil }
            guard r.width > 20, r.height > 20 else { return true }
            pushUndo()
            page.setBounds(r, for: .cropBox)
            markModified(); updateStatus(); return true
        default:
            return false
        }
    }
    // The temp annotation is already on the page; snapshot undo by removing it,
    // capturing state, then putting it back.
    func pushUndoBeforeTemp(page: PDFPage) {
        guard let t = tempAnnotation else { pushUndo(); return }
        page.removeAnnotation(t)
        pushUndo()
        page.addAnnotation(t)
    }
    func rectFrom(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        return NSRect(x: min(a.x, b.x), y: min(a.y, b.y),
                      width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
    func addTextBox(_ text: String, rect: NSRect, page: PDFPage, color: NSColor, background: NSColor) {
        let a = makeAnnotation(rect, .freeText, page: page)
        a.contents = text
        a.font = NSFont.systemFont(ofSize: fontSize)
        a.fontColor = color
        a.color = background
        a.interiorColor = background
        a.alignment = .left
        let b = PDFBorder(); b.lineWidth = 0; a.border = b
    }
    func editAnnotation(_ a: PDFAnnotation, page: PDFPage) {
        guard a.type == "FreeText" || a.type == "Text" else { return }
        guard let text = promptText("Edit annotation", "Text:", initial: a.contents ?? "", multiline: true) else { return }
        pushUndo(); a.contents = text; markModified()
    }
    func placeStamp(page: PDFPage, center: NSPoint) {
        var text = stampPopup.titleOfSelectedItem ?? "APPROVED"
        if text == "Date" {
            let f = DateFormatter(); f.dateStyle = .medium
            text = f.string(from: Date())
        }
        let big = text.count <= 2
        let size: CGFloat = big ? 34 : 26
        let w = max(60, CGFloat(text.count) * size * 0.72 + 24)
        let rect = NSRect(x: center.x - w / 2, y: center.y - 22, width: w, height: 44)
        let a = makeAnnotation(rect, .freeText, page: page)
        a.contents = text
        a.font = NSFont.boldSystemFont(ofSize: size)
        let green = ["APPROVED", "PAID", "✓"].contains(text)
        a.fontColor = green ? NSColor(calibratedRed: 0.05, green: 0.55, blue: 0.15, alpha: 1)
                            : NSColor(calibratedRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)
        a.color = NSColor.white.withAlphaComponent(0.75)
        a.interiorColor = NSColor.white.withAlphaComponent(0.75)
        a.alignment = .center
        let b = PDFBorder(); b.lineWidth = 2.5; a.border = b
    }
    @objc func insertImageAction() {
        let p = NSOpenPanel(); p.allowedFileTypes = ["png", "jpg", "jpeg", "heic", "tiff", "gif"]
        p.message = "Choose an image, then click on the page to place it"
        if p.runModal() == .OK, let u = p.url, let img = NSImage(contentsOf: u) {
            pendingImage = img; setTool(.image)
            statusLabel.stringValue = "Image ready — click on the page where it should go."
        }
    }
    func placeImage(_ img: NSImage, page: PDFPage, center: NSPoint) {
        let w: CGFloat = 240
        let h = w * img.size.height / max(img.size.width, 1)
        let rect = NSRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
        replacePageWithFlattened(page) { ctx in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            img.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    func replacePageWithFlattened(_ page: PDFPage, extra: (CGContext) -> Void) {
        guard let d = document else { return }
        let idx = d.index(for: page)
        guard idx != NSNotFound else { return }
        var mediaBox = page.bounds(for: .mediaBox)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return }
        ctx.beginPDFPage(nil)
        page.draw(with: .mediaBox, to: ctx)
        extra(ctx)
        ctx.endPDFPage(); ctx.closePDF()
        if let nd = PDFDocument(data: data as Data), let np = nd.page(at: 0) {
            d.removePage(at: idx); d.insert(np, at: idx)
            pdfView.go(to: np)
        }
    }
    func rasterizePage(_ page: PDFPage, redactions: [NSRect]) {
        guard let d = document else { return }
        let idx = d.index(for: page)
        guard idx != NSNotFound else { return }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2.5
        let img = page.thumbnail(of: NSSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
        let out = NSImage(size: NSSize(width: bounds.width * scale, height: bounds.height * scale))
        out.lockFocus()
        img.draw(in: NSRect(origin: .zero, size: out.size))
        NSColor.black.setFill()
        for r in redactions {
            NSRect(x: (r.origin.x - bounds.origin.x) * scale,
                   y: (r.origin.y - bounds.origin.y) * scale,
                   width: r.width * scale, height: r.height * scale).fill()
        }
        out.unlockFocus()
        if let np = PDFPage(image: out) {
            np.setBounds(bounds, for: .mediaBox)
            np.setBounds(bounds, for: .cropBox)
            d.removePage(at: idx); d.insert(np, at: idx)
            pdfView.go(to: np)
        }
    }

    // MARK: Outline (bookmarks)
    func reloadOutline() {
        outlineEntries = []
        func walk(_ node: PDFOutline, depth: Int) {
            for i in 0..<node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                outlineEntries.append(OutlineEntry(label: child.label ?? "Untitled", depth: depth, destination: child.destination))
                walk(child, depth: depth + 1)
            }
        }
        if let root = document?.outlineRoot { walk(root, depth: 0) }
        outlineTable?.reloadData()
    }
    func numberOfRows(in tableView: NSTableView) -> Int { return outlineEntries.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let e = outlineEntries[row]
        let cell = NSTextField(labelWithString: String(repeating: "    ", count: e.depth) + e.label)
        cell.font = NSFont.systemFont(ofSize: 11)
        cell.lineBreakMode = .byTruncatingTail
        return cell
    }
    @objc func outlineClicked() {
        let row = outlineTable.clickedRow
        guard row >= 0, row < outlineEntries.count, let dest = outlineEntries[row].destination else { return }
        pdfView.go(to: dest)
        updateStatus()
    }

    // MARK: Signature
    func loadSignature() {
        guard let raw = UserDefaults.standard.array(forKey: "signatureStrokes") as? [[[Double]]] else { return }
        signatureStrokes = raw.map { s in s.map { NSPoint(x: $0[0], y: $0[1]) } }
    }
    func saveSignature() {
        let raw = signatureStrokes.map { s in s.map { [Double($0.x), Double($0.y)] } }
        UserDefaults.standard.set(raw, forKey: "signatureStrokes")
    }
    @objc func signAction() {
        let pad = SignaturePadView(frame: NSRect(x: 0, y: 0, width: 460, height: 170))
        let a = NSAlert()
        a.messageText = "Draw your signature"
        a.informativeText = "Draw with mouse/trackpad. It is saved in Atlas PDF for next time. Then click on the page to place it."
        a.accessoryView = pad
        a.addButton(withTitle: "Save & Place")
        a.addButton(withTitle: "Clear")
        a.addButton(withTitle: "Cancel")
        while true {
            let r = a.runModal()
            if r == .alertFirstButtonReturn {
                let strokes = pad.normalizedStrokes()
                if strokes.isEmpty { alert("Empty", "Draw a signature first."); continue }
                signatureStrokes = strokes; saveSignature(); setTool(.signature)
                statusLabel.stringValue = "Signature ready — click on the page where it should go."
                return
            } else if r == .alertSecondButtonReturn {
                pad.clear(); continue
            } else { return }
        }
    }
    func placeSignature(page: PDFPage, center: NSPoint) {
        let w: CGFloat = 210, h: CGFloat = 78
        let origin = NSPoint(x: center.x - w / 2, y: center.y - h / 2)
        for stroke in signatureStrokes where stroke.count > 1 {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: origin.x + stroke[0].x * w, y: origin.y + stroke[0].y * h))
            for p in stroke.dropFirst() {
                path.line(to: NSPoint(x: origin.x + p.x * w, y: origin.y + p.y * h))
            }
            let a = makeAnnotation(path.bounds.insetBy(dx: -3, dy: -3), .ink, page: page)
            a.color = NSColor(calibratedRed: 0.05, green: 0.1, blue: 0.55, alpha: 1)
            let b = PDFBorder(); b.lineWidth = 2; a.border = b
            a.add(path)
        }
    }

    // MARK: Page operations
    @objc func rotatePage() {
        guard let p = currentPage else { return }
        pushUndo(); p.rotation = (p.rotation + 90) % 360; markModified()
    }
    @objc func rotateAll() {
        guard let d = document else { return }
        pushUndo()
        for i in 0..<d.pageCount { if let p = d.page(at: i) { p.rotation = (p.rotation + 90) % 360 } }
        markModified()
    }
    @objc func deletePage() {
        guard let d = document, d.pageCount > 1 else {
            alert("Cannot delete", "A PDF needs at least one page."); return
        }
        guard confirm("Delete page \(currentPageIndex + 1)?", "Undo is available if you change your mind.", ok: "Delete") else { return }
        pushUndo(); d.removePage(at: currentPageIndex); markModified(); updateStatus()
    }
    @objc func duplicatePage() {
        guard let d = document, let p = currentPage, let copy = p.copy() as? PDFPage else { return }
        pushUndo(); d.insert(copy, at: currentPageIndex + 1); markModified(); updateStatus()
    }
    @objc func insertBlank() {
        guard let d = document else { return }
        pushUndo()
        let size = currentPage?.bounds(for: .mediaBox) ?? NSRect(x: 0, y: 0, width: 595, height: 842)
        let page = PDFPage()
        page.setBounds(size, for: .mediaBox); page.setBounds(size, for: .cropBox)
        d.insert(page, at: currentPageIndex + 1)
        pdfView.go(to: page); markModified(); updateStatus()
    }
    @objc func movePageEarlier() {
        guard let d = document, currentPageIndex > 0 else { return }
        pushUndo(); d.exchangePage(at: currentPageIndex, withPageAt: currentPageIndex - 1)
        if let p = d.page(at: currentPageIndex - 1) { pdfView.go(to: p) }
        markModified(); updateStatus()
    }
    @objc func movePageLater() {
        guard let d = document, currentPageIndex < d.pageCount - 1 else { return }
        pushUndo(); d.exchangePage(at: currentPageIndex, withPageAt: currentPageIndex + 1)
        if let p = d.page(at: currentPageIndex + 1) { pdfView.go(to: p) }
        markModified(); updateStatus()
    }
    @objc func resetCrop() {
        guard let p = currentPage else { return }
        pushUndo(); p.setBounds(p.bounds(for: .mediaBox), for: .cropBox); markModified()
    }
    @objc func clearAnnotationsPage() {
        guard let p = currentPage else { return }
        guard confirm("Remove annotations?", "All highlights, notes, text boxes and drawings on this page are removed. Form fields stay. Undo is available.", ok: "Remove") else { return }
        pushUndo()
        for a in p.annotations where a.type != "Widget" { p.removeAnnotation(a) }
        markModified()
    }
    @objc func addPageNumbers() {
        guard let d = document else { return }
        pushUndo()
        for i in 0..<d.pageCount {
            guard let p = d.page(at: i) else { continue }
            for a in p.annotations where (a.contents?.contains(" / ") == true && a.bounds.origin.y < 60) { p.removeAnnotation(a) }
            let box = p.bounds(for: .cropBox)
            let rect = NSRect(x: box.midX - 60, y: box.minY + 18, width: 120, height: 18)
            let a = makeAnnotation(rect, .freeText, page: p)
            a.contents = "\(i + 1) / \(d.pageCount)"
            a.font = NSFont.systemFont(ofSize: 11); a.fontColor = .darkGray
            a.color = .clear; a.interiorColor = .clear; a.alignment = .center
            let b = PDFBorder(); b.lineWidth = 0; a.border = b
        }
        markModified()
        alert("Page numbers added", "They show as “1 / \(d.pageCount)” etc. at the bottom. Running this again replaces them.")
    }
    @objc func addWatermark() {
        guard let d = document,
              let text = promptText("Watermark", "Watermark text for every page:", initial: "DRAFT"),
              !text.isEmpty else { return }
        pushUndo()
        for i in 0..<d.pageCount {
            guard let p = d.page(at: i) else { continue }
            let box = p.bounds(for: .cropBox)
            let rect = NSRect(x: box.minX + 20, y: box.midY - 40, width: box.width - 40, height: 80)
            let a = makeAnnotation(rect, .freeText, page: p)
            a.contents = text
            a.font = NSFont.boldSystemFont(ofSize: 54)
            a.fontColor = NSColor(calibratedWhite: 0.5, alpha: 0.28)
            a.color = .clear; a.interiorColor = .clear; a.alignment = .center
            let b = PDFBorder(); b.lineWidth = 0; a.border = b
        }
        markModified()
    }

    // MARK: Merge / split / extract / export
    func pickPDFs(_ message: String, multiple: Bool) -> [URL] {
        let p = NSOpenPanel(); p.allowedFileTypes = ["pdf"]
        p.allowsMultipleSelection = multiple; p.message = message
        return p.runModal() == .OK ? p.urls : []
    }
    func insertPages(from urls: [URL], at startIndex: Int) {
        guard let d = document else { return }
        pushUndo()
        var at = startIndex; var added = 0; var skipped: [String] = []
        for u in urls {
            guard let other = PDFDocument(url: u), !other.isLocked else {
                skipped.append(u.lastPathComponent); continue
            }
            for i in 0..<other.pageCount {
                if let p = other.page(at: i), let copy = p.copy() as? PDFPage {
                    d.insert(copy, at: at); at += 1; added += 1
                }
            }
        }
        markModified(); updateStatus()
        var msg = "Added \(added) page(s). Now \(d.pageCount) pages total."
        if !skipped.isEmpty { msg += "\nSkipped (locked or unreadable): \(skipped.joined(separator: ", "))" }
        alert("Done", msg)
    }
    @objc func mergeAction() {
        guard requireDocument() != nil else { return }
        let urls = pickPDFs("Choose PDFs to append to the end of this document", multiple: true)
        if !urls.isEmpty { insertPages(from: urls, at: document!.pageCount) }
    }
    @objc func insertPDFAction() {
        guard requireDocument() != nil else { return }
        let urls = pickPDFs("Choose a PDF to insert after page \(currentPageIndex + 1)", multiple: false)
        if !urls.isEmpty { insertPages(from: urls, at: currentPageIndex + 1) }
    }
    func parsePageRange(_ s: String, count: Int) -> [Int] {
        var result: [Int] = []
        for part in s.split(separator: ",") {
            let t = part.trimmingCharacters(in: .whitespaces)
            if t.contains("-") {
                let bits = t.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                if bits.count == 2 {
                    for n in min(bits[0], bits[1])...max(bits[0], bits[1]) where n >= 1 && n <= count {
                        if !result.contains(n - 1) { result.append(n - 1) }
                    }
                }
            } else if let n = Int(t), n >= 1, n <= count, !result.contains(n - 1) {
                result.append(n - 1)
            }
        }
        return result
    }
    @objc func extractAction() {
        guard let d = document else { return }
        guard let s = promptText("Extract pages", "Pages to extract, e.g. 1-3, 5, 8  (PDF has \(d.pageCount) pages):",
                                 initial: "\(currentPageIndex + 1)") else { return }
        let indices = parsePageRange(s, count: d.pageCount)
        guard !indices.isEmpty else { alert("No pages", "That page list did not match any pages."); return }
        let out = PDFDocument()
        for i in indices {
            if let p = d.page(at: i), let copy = p.copy() as? PDFPage { out.insert(copy, at: out.pageCount) }
        }
        let p = NSSavePanel(); p.allowedFileTypes = ["pdf"]
        p.nameFieldStringValue = "extracted-pages.pdf"
        if p.runModal() == .OK, let u = p.url {
            let ok = out.write(to: u)
            alert(ok ? "Extracted" : "Failed",
                  ok ? "\(indices.count) page(s) saved to \(u.lastPathComponent)." : "Could not write there.")
        }
    }
    @objc func splitAction() {
        guard let d = document else { return }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
        p.message = "Choose a folder — one PDF per page will be saved there"
        p.prompt = "Split Here"
        guard p.runModal() == .OK, let folder = p.url else { return }
        let base = (currentURL?.deletingPathExtension().lastPathComponent ?? "document")
        var written = 0
        for i in 0..<d.pageCount {
            guard let page = d.page(at: i), let copy = page.copy() as? PDFPage else { continue }
            let out = PDFDocument(); out.insert(copy, at: 0)
            let name = String(format: "%@-page-%03d.pdf", base, i + 1)
            if out.write(to: folder.appendingPathComponent(name)) { written += 1 }
        }
        alert("Split done", "\(written) single-page PDF(s) saved in \(folder.lastPathComponent).")
    }
    @objc func exportImages() {
        guard let d = document else { return }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
        p.message = "Choose a folder for PNG images of every page"
        p.prompt = "Export Here"
        guard p.runModal() == .OK, let folder = p.url else { return }
        let base = (currentURL?.deletingPathExtension().lastPathComponent ?? "document")
        var written = 0
        for i in 0..<d.pageCount {
            guard let page = d.page(at: i) else { continue }
            let box = page.bounds(for: .cropBox)
            let img = page.thumbnail(of: NSSize(width: box.width * 2, height: box.height * 2), for: .cropBox)
            guard let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { continue }
            let name = String(format: "%@-page-%03d.png", base, i + 1)
            if (try? png.write(to: folder.appendingPathComponent(name))) != nil { written += 1 }
        }
        alert("Export done", "\(written) PNG image(s) saved in \(folder.lastPathComponent).")
    }
    @objc func exportText() {
        guard let d = document else { return }
        var text = ""
        for i in 0..<d.pageCount {
            text += "\n\n----- Page \(i + 1) -----\n"
            text += d.page(at: i)?.string ?? ""
        }
        let p = NSSavePanel(); p.allowedFileTypes = ["txt"]
        p.nameFieldStringValue = "extracted-text.txt"
        if p.runModal() == .OK, let u = p.url {
            try? text.write(to: u, atomically: true, encoding: .utf8)
            alert("Text exported", "Saved to \(u.lastPathComponent). Scanned pages with no text layer need OCR instead (File menu).")
        }
    }
    @objc func flattenSaveAs() {
        guard let d = document else { return }
        let out = PDFDocument()
        for i in 0..<d.pageCount {
            guard let page = d.page(at: i) else { continue }
            var mediaBox = page.bounds(for: .mediaBox)
            let data = NSMutableData()
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { continue }
            ctx.beginPDFPage(nil)
            page.draw(with: .mediaBox, to: ctx)
            ctx.endPDFPage(); ctx.closePDF()
            if let nd = PDFDocument(data: data as Data), let np = nd.page(at: 0) {
                out.insert(np, at: out.pageCount)
            }
        }
        let p = NSSavePanel(); p.allowedFileTypes = ["pdf"]
        p.nameFieldStringValue = "flattened.pdf"
        if p.runModal() == .OK, let u = p.url {
            alert(out.write(to: u) ? "Flattened copy saved" : "Failed",
                  "Annotations, signatures, stamps and filled form fields are burned into the pages in \(u.lastPathComponent), so they show the same everywhere and cannot be moved or deleted.")
        }
    }
    @objc func compressSaveAs() {
        guard let d = document else { return }
        let filterURL = URL(fileURLWithPath: "/System/Library/Filters/Reduce File Size.qfilter")
        let p = NSSavePanel(); p.allowedFileTypes = ["pdf"]
        p.nameFieldStringValue = "compressed.pdf"
        guard p.runModal() == .OK, let u = p.url else { return }
        var ok = false
        if let filter = QuartzFilter(url: filterURL) {
            ok = d.write(to: u, withOptions: [PDFDocumentWriteOption(rawValue: "PDFDocumentQuartzFilterOption"): filter])
        }
        if !ok { ok = d.write(to: u) }
        if ok, let attrs = try? FileManager.default.attributesOfItem(atPath: u.path),
           let size = attrs[.size] as? NSNumber {
            alert("Compressed copy saved", "\(u.lastPathComponent) is now \(ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)). Images inside may be lower resolution.")
        } else {
            alert("Failed", "Could not write the compressed copy.")
        }
    }
    @objc func passwordSaveAs() {
        guard let d = document else { return }
        guard let pw = promptText("Password protect", "Password needed to open the saved copy:"),
              !pw.isEmpty else { return }
        guard let pw2 = promptText("Confirm password", "Type the same password again:"), pw2 == pw else {
            alert("Passwords differ", "Nothing was saved. Try again."); return
        }
        let p = NSSavePanel(); p.allowedFileTypes = ["pdf"]
        p.nameFieldStringValue = "protected.pdf"
        guard p.runModal() == .OK, let u = p.url else { return }
        let ok = d.write(to: u, withOptions: [.ownerPasswordOption: pw, .userPasswordOption: pw])
        alert(ok ? "Protected copy saved" : "Failed",
              ok ? "\(u.lastPathComponent) now asks for that password when opened. Keep the password safe — it cannot be recovered." : "Could not write there.")
    }
    @objc func metadataAction() {
        guard let d = document else { return }
        let attrs = d.documentAttributes ?? [:]
        let title = attrs[PDFDocumentAttribute.titleAttribute] as? String ?? ""
        let author = attrs[PDFDocumentAttribute.authorAttribute] as? String ?? ""
        let subject = attrs[PDFDocumentAttribute.subjectAttribute] as? String ?? ""
        guard let input = promptText("Document info",
            "One per line: Title / Author / Subject",
            initial: "\(title)\n\(author)\n\(subject)", multiline: true) else { return }
        let lines = input.components(separatedBy: "\n")
        pushUndo()
        var newAttrs = attrs
        newAttrs[PDFDocumentAttribute.titleAttribute] = lines.count > 0 ? lines[0] : ""
        newAttrs[PDFDocumentAttribute.authorAttribute] = lines.count > 1 ? lines[1] : ""
        newAttrs[PDFDocumentAttribute.subjectAttribute] = lines.count > 2 ? lines[2] : ""
        d.documentAttributes = newAttrs
        markModified()
    }

    // MARK: OCR (Vision, on-device)
    func ocr(page: PDFPage) -> String {
        let box = page.bounds(for: .cropBox)
        let img = page.thumbnail(of: NSSize(width: box.width * 2.5, height: box.height * 2.5), for: .cropBox)
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        var lines: [String] = []
        let request = VNRecognizeTextRequest { req, _ in
            let obs = req.results as? [VNRecognizedTextObservation] ?? []
            let sorted = obs.sorted { $0.boundingBox.origin.y > $1.boundingBox.origin.y }
            lines = sorted.compactMap { $0.topCandidates(1).first?.string }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return lines.joined(separator: "\n")
    }
    @objc func ocrPage() {
        guard let p = currentPage else { return }
        statusLabel.stringValue = "Running OCR on this page…"
        let text = ocr(page: p)
        if text.isEmpty {
            alert("OCR found no text", "This page may be a blank or pure-image page.")
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            _ = promptText("OCR result (already copied)", "Recognised text from page \(currentPageIndex + 1):",
                           initial: text, multiline: true)
        }
        updateStatus()
    }
    @objc func ocrAll() {
        guard let d = document else { return }
        guard confirm("OCR whole PDF?", "Runs on-device OCR on all \(d.pageCount) page(s). Big PDFs can take a while; the app stays busy until done.", ok: "Start OCR") else { return }
        var text = ""
        for i in 0..<d.pageCount {
            statusLabel.stringValue = "OCR page \(i + 1) of \(d.pageCount)…"
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
            if let p = d.page(at: i) {
                text += "\n\n----- Page \(i + 1) -----\n" + ocr(page: p)
            }
        }
        let p = NSSavePanel(); p.allowedFileTypes = ["txt"]
        p.nameFieldStringValue = "ocr-text.txt"
        if p.runModal() == .OK, let u = p.url {
            try? text.write(to: u, atomically: true, encoding: .utf8)
            alert("OCR done", "Text saved to \(u.lastPathComponent).")
        }
        updateStatus()
    }
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
