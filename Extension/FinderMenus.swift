import AppKit
import FinderSync
import OSLog

@objc(RightClickCutFinderSync)
final class FinderMenus: FIFinderSync {
    private let finder = FIFinderSyncController.default()
    private let log = Logger(subsystem: "local.rightclickcut.preview", category: "menus")
    private var selection: (id: UUID, clipboardVersion: Int)?
    private var message: String?

    override init() {
        super.init()
        refreshLocations()
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(refreshLocations), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(completed(_:)), name: MoveRequest.completed,
            object: nil, suspensionBehavior: .deliverImmediately)
        log.notice("Finder menus ready")
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func refreshLocations() {
        // NSHomeDirectory() points at the extension's sandbox container.
        guard let path = getpwuid(getuid())?.pointee.pw_dir else { return }
        let home = URL(fileURLWithFileSystemRepresentation: path, isDirectory: true, relativeTo: nil)
        let mounts = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeIsLocalKey], options: .skipHiddenVolumes) ?? []
        let local = mounts.filter {
            $0.path.hasPrefix("/Volumes/") && (try? $0.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true
        }
        finder.directoryURLs = Set([home] + local)
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        // Copy in any app supersedes Cut. Never read the clipboard contents.
        if let selection, selection.clipboardVersion != NSPasteboard.general.changeCount {
            self.selection = nil
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let paste: Selector?
        switch kind {
        case .contextualMenuForItems:
            guard let items = finder.selectedItemURLs(), !items.isEmpty else { return nil }
            if items.count <= MoveRequest.limit {
                add("Cut", symbol: "scissors", action: #selector(cut), to: menu)
            } else {
                menu.addItem(withTitle: "Cut up to \(MoveRequest.limit) items", action: nil, keyEquivalent: "").isEnabled = false
            }
            paste = items.count == 1 && items[0].hasDirectoryPath ? #selector(pasteIntoSelection) : nil
        case .contextualMenuForContainer:
            paste = finder.targetedURL() != nil ? #selector(pasteHere) : nil
        default:
            return nil
        }
        if let paste, selection != nil {
            add("Paste (Move)", symbol: "clipboard", action: paste, to: menu)
        }
        if selection != nil {
            add("Cancel Cut", symbol: "xmark.circle", action: #selector(cancelCut), to: menu)
        }
        if let hint = message {
            menu.addItem(withTitle: hint, action: nil, keyEquivalent: "").isEnabled = false
        }
        return menu.items.isEmpty ? nil : menu
    }

    private func add(_ title: String, symbol: String, action: Selector, to menu: NSMenu) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    @objc private func cut() {
        guard let items = finder.selectedItemURLs(), (1...MoveRequest.limit).contains(items.count),
              items.allSatisfy(\.isFileURL) else { return }
        let version = NSPasteboard.general.changeCount
        let request = MoveRequest(.cut(items.map(\.path), clipboardVersion: version))
        selection = (request.id, version)
        log.notice("Cut selected \(items.count) item(s)")
        send(request, for: request.id, activate: false)
    }

    @objc private func cancelCut() {
        guard let selection else { return }
        send(MoveRequest(.cancel(selection: selection.id)), for: selection.id, activate: false)
        self.selection = nil
    }

    @objc private func pasteHere() {
        if let target = finder.targetedURL() { paste(into: target) }
    }

    @objc private func pasteIntoSelection() {
        guard let items = finder.selectedItemURLs(), items.count == 1, items[0].hasDirectoryPath else { return }
        paste(into: items[0])
    }

    private func paste(into target: URL) {
        guard let selection, target.isFileURL else { return }
        guard selection.clipboardVersion == NSPasteboard.general.changeCount else { return cancelCut() }
        send(MoveRequest(.paste(selection: selection.id, destination: target.path)), for: selection.id, activate: true)
    }

    private func send(_ request: MoveRequest, for id: UUID, activate: Bool) {
        message = nil
        guard request.publish() else {
            deliveryFailed(id)
            return
        }
        let app = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activate
        config.addsToRecentItems = false
        config.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.open([request.url], withApplicationAt: app, configuration: config) {
            [weak self] _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                self?.deliveryFailed(id)
                self?.log.error("Request launch failed with code \((error as NSError).code)")
            }
        }
    }

    private func deliveryFailed(_ id: UUID) {
        guard selection?.id == id else { return }
        selection = nil
        message = "Open Right Click Cut and choose Cut again"
    }

    // A receipt can only dismiss the matching selection.
    @objc private func completed(_ notification: Notification) {
        guard let selection, selection.id.uuidString == notification.object as? String else { return }
        self.selection = nil
        message = nil
        log.notice("Selection cleared")
    }
}
