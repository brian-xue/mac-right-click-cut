import AppKit
import FinderSync
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 550, height: 335),
        styleMask: [.titled, .closable], backing: .buffered, defer: false
    )
    private let status = NSTextField(labelWithString: "")
    private let result = NSTextField(wrappingLabelWithString: "")
    private let folders = NSPopUpButton(frame: .zero, pullsDown: false)
    private let remove = NSButton(title: "Remove", target: nil, action: nil)
    private let log = Logger(subsystem: "local.rightclickcut.preview", category: "moves")
    private let preferencesKey = "allowedFolders"
    private var session = MoveSession(allowed: [])
    private weak var reviewSheet: NSWindow?
    private var ready = false
    private var launchURLs = [URL]()
    private var demo: URL? {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "DemoFolder") as? String else { return nil }
        return Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let data = UserDefaults.standard.data(forKey: preferencesKey),
           let allowed = try? JSONDecoder().decode([AllowedFolder].self, from: data) {
            session = MoveSession(allowed: allowed)
        }
        window.title = "Right Click Cut"
        window.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: "Allowed folders")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        let instructions = NSTextField(wrappingLabelWithString:
            "Allow the folders that contain your items and the destination. Subfolders are included. In Finder, choose Cut, then Paste (Move). You’ll review every move here.")
        let settings = NSButton(title: "Finder Extensions…", target: self, action: #selector(showSettings))
        let test = NSButton(title: "Open Move Test", target: self, action: #selector(openDemo))
        let add = NSButton(title: "Add Folders…", target: self, action: #selector(addFolders))
        remove.target = self
        remove.action = #selector(removeFolder)
        folders.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        folders.cell?.lineBreakMode = .byTruncatingMiddle
        let controls = NSStackView(views: [folders, remove])
        result.textColor = .secondaryLabelColor
        let buttons = NSStackView(views: [add, test, settings])
        let content = NSStackView(views: [heading, instructions, controls, buttons, status, result])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = window.contentView!
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            content.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            controls.widthAnchor.constraint(equalTo: content.widthAnchor),
            instructions.widthAnchor.constraint(equalTo: content.widthAnchor),
            result.widthAnchor.constraint(equalTo: content.widthAnchor),
            result.heightAnchor.constraint(greaterThanOrEqualToConstant: 38)
        ])
        refreshFolders()
        refreshExtensionStatus()
        window.center()
        ready = true
        if launchURLs.isEmpty { showWindow() }
        for url in launchURLs { receive(url) }
        launchURLs.removeAll()
    }

    private func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshExtensionStatus()
    }

    private func refreshExtensionStatus() {
        let enabled = FIFinderSyncController.isExtensionEnabled
        status.stringValue = enabled ? "Finder extension enabled" : "Enable Right Click Cut in Finder Extensions."
        status.textColor = enabled ? .systemGreen : .secondaryLabelColor
    }

    @objc private func showSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    @objc private func openDemo() {
        guard let demo, NSWorkspace.shared.open(demo) else {
            result.stringValue = "Test folder unavailable. Try rebuilding the app."
            return
        }
    }

    private func refreshFolders() {
        folders.removeAllItems()
        folders.addItems(withTitles: session.mover.allowed.map(\.path))
        remove.isEnabled = folders.numberOfItems > 0
        folders.isEnabled = remove.isEnabled
        if folders.numberOfItems == 0 {
            folders.addItem(withTitle: "No folders allowed")
            result.stringValue = "Use Add Folders to allow a local folder inside your home folder."
        } else {
            folders.selectItem(at: folders.numberOfItems - 1)
            result.stringValue = "Choose Cut in Finder. Existing items will never be overwritten."
        }
    }

    private func save(_ allowed: [AllowedFolder]) throws {
        let data = try JSONEncoder().encode(allowed)
        UserDefaults.standard.set(data, forKey: preferencesKey)
        if let id = session.selection { finish(id) }
        session = MoveSession(allowed: allowed)
        refreshFolders()
        if !allowed.isEmpty {
            result.stringValue = "Folder access updated. Choose Cut in Finder to start a new move."
        }
    }

    @objc private func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Allow"
        panel.message = "Allow moves inside these local folders and their subfolders."
        if session.mover.allowed.isEmpty { panel.directoryURL = demo }
        panel.beginSheetModal(for: window) { [self] response in
            guard response == .OK else { return }
            do {
                var allowed = session.mover.allowed
                let home = FileManager.default.homeDirectoryForCurrentUser.path + "/"
                for url in panel.urls {
                    guard url.isFileURL, url.path.utf8.starts(with: home.utf8) else {
                        result.stringValue = "Choose a local folder inside your home folder."
                        return
                    }
                    let folder = try AllowedFolder(url.path)
                    allowed.removeAll { $0.path == folder.path }
                    allowed.append(folder)
                }
                try save(allowed)
            } catch { result.stringValue = error.localizedDescription }
        }
    }

    @objc private func removeFolder() {
        var allowed = session.mover.allowed
        guard allowed.indices.contains(folders.indexOfSelectedItem) else { return }
        allowed.remove(at: folders.indexOfSelectedItem)
        do { try save(allowed) } catch { result.stringValue = error.localizedDescription }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count == 1 else { return }
        if ready { receive(urls[0]) } else { launchURLs.append(urls[0]) }
    }

    private func receive(_ url: URL) {
        guard let message = MoveRequest.consume(url) else {
            log.error("Missing or invalid request")
            result.stringValue = "Couldn’t read the request. Choose Cut again in Finder."
            showWindow()
            return
        }
        do {
            switch message.action {
            case .cut(let paths):
                if let reviewSheet { window.endSheet(reviewSheet, returnCode: .abort) }
                if let old = session.selection { finish(old) }
                do {
                    try session.cut(paths, id: message.id)
                } catch {
                    finish(message.id)
                    throw error
                }
                result.stringValue = "Cut recorded. Choose Paste (Move) at the destination."
                log.notice("Recorded \(paths.count) item(s)")
            case .paste(let id, let destination):
                guard id == session.selection else {
                    finish(id)
                    throw MoveError.invalidSelection
                }
                showWindow()
                guard window.attachedSheet == nil else { return }
                let review = try session.review(selection: id, destination: destination)
                present(review, id: id)
            }
        } catch {
            log.error("Rejected move request")
            result.stringValue = error.localizedDescription
            showWindow()
        }
    }

    private func present(_ review: MoveReview, id: UUID) {
        let alert = NSAlert()
        let count = review.items.count
        alert.messageText = "Move \(count) \(count == 1 ? "item" : "items")?"
        alert.informativeText = "Check the destination and all source paths. Existing items will be kept. Finder Undo is unavailable."
        alert.accessoryView = details("Destination\n\(review.destination)\n\nFrom\n" + review.items.map(\.path).joined(separator: "\n"))
        alert.addButton(withTitle: "Move").keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        reviewSheet = alert.window
        alert.beginSheetModal(for: window) { [self] response in
            reviewSheet = nil
            guard session.selection == id else { return }
            guard response == .alertFirstButtonReturn else {
                result.stringValue = "Canceled. Choose Paste (Move) again to retry."
                return
            }
            do {
                let failures = try session.confirm(review, selection: id)
                let moved = count - failures.count
                result.stringValue = "Moved \(moved) of \(count) \(count == 1 ? "item" : "items")."
                log.notice("Moved \(moved) of \(count) item(s)")
                if failures.isEmpty {
                    finish(id)
                } else {
                    let report = NSAlert()
                    report.messageText = result.stringValue
                    report.informativeText = "These items stayed in place. Paste again to retry them, or choose Cut for a new selection."
                    report.accessoryView = details(failures.map { "\($0.item.path)\n\($0.reason)" }.joined(separator: "\n\n"))
                    report.beginSheetModal(for: window)
                }
            } catch { result.stringValue = error.localizedDescription }
        }
    }

    private func details(_ text: String) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 455, height: 208)
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textContainerInset = NSSize(width: 6, height: 6)
        view.string = text
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.scrollToBeginningOfDocument(nil)
        return scroll
    }

    private func finish(_ id: UUID) {
        DistributedNotificationCenter.default().postNotificationName(
            MoveRequest.completed, object: id.uuidString, userInfo: nil, deliverImmediately: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let id = session.selection { finish(id) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
