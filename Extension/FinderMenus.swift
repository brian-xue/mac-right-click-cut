import AppKit
import FinderSync
import OSLog

@objc(RightClickCutFinderSync)
final class FinderMenus: FIFinderSync {
    private let finder = FIFinderSyncController.default()
    private let log = Logger(subsystem: "local.rightclickcut.preview", category: "menus")
    private let demo = MoveDemo()
    private var pending: [URL] = []
    private var receipt: UUID?
    private var deliveryFailed = false
    private var lastPreview: (destination: URL, count: Int, date: Date)?

    override init() {
        super.init()
        // NSHomeDirectory() points at the extension's sandbox container.
        guard let path = getpwuid(getuid())?.pointee.pw_dir else { return }
        let home = URL(fileURLWithFileSystemRepresentation: path, isDirectory: true, relativeTo: nil)
        finder.directoryURLs = [home]
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(sampleMoved(_:)), name: MoveDemo.completed,
            object: nil, suspensionBehavior: .deliverImmediately)
        log.notice("Finder menus ready for the move test")
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let destination: URL?
        switch kind {
        case .contextualMenuForItems:
            guard let items = finder.selectedItemURLs(), !items.isEmpty else { return nil }
            add("Cut", symbol: "scissors", action: #selector(cut), to: menu)
            destination = items.count == 1 && items[0].hasDirectoryPath ? items[0] : nil
        case .contextualMenuForContainer:
            destination = finder.targetedURL()
        default:
            return nil
        }

        if let destination {
            if !pending.isEmpty {
                let real = demo?.matches(pending, target: destination) == true
                add("Paste (Move)", symbol: "clipboard", action: real ? #selector(requestMove) : #selector(pastePreview), to: menu)
                var hint = real ? "Test file · Confirm in Right Click Cut" : "Preview only · No files will move"
                if real && deliveryFailed { hint = "Couldn't open Right Click Cut · Try again" }
                menu.addItem(withTitle: hint, action: nil, keyEquivalent: "").isEnabled = false
            } else if let preview = lastPreview, preview.destination.path == destination.path,
                      Date().timeIntervalSince(preview.date) < 30 {
                let count = preview.count
                let title = "Preview complete · \(count) \(count == 1 ? "item" : "items") · Nothing moved"
                menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
            }
        }
        guard !menu.items.isEmpty else { return nil }
        return menu
    }

    private func add(_ title: String, symbol: String, action: Selector, to menu: NSMenu) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    @objc private func cut() {
        guard let items = finder.selectedItemURLs(), !items.isEmpty else { return }
        lastPreview = nil
        receipt = nil
        deliveryFailed = false
        pending = items
        log.notice("Cut selected \(items.count) item(s)")
    }

    @objc private func pastePreview() {
        guard !pending.isEmpty, let destination = finder.targetedURL() else { return }
        lastPreview = (destination, pending.count, Date())
        log.notice("Paste preview received a target for \(self.pending.count) item(s). Nothing moved.")
        receipt = nil
        pending.removeAll()
    }

    @objc private func requestMove() {
        guard let demo, let destination = finder.targetedURL(),
              demo.matches(pending, target: destination) else { return }
        let id = UUID()
        receipt = id
        deliveryFailed = false
        let config = NSWorkspace.OpenConfiguration()
        config.addsToRecentItems = false
        config.allowsRunningApplicationSubstitution = false
        log.notice("Requesting sample move confirmation")
        NSWorkspace.shared.open([demo.reviewURL(id)], withApplicationAt: demo.app, configuration: config) {
            [weak self] _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                guard let self, self.receipt == id else { return }
                self.deliveryFailed = true
                self.log.error("Review launch failed with code \((error as NSError).code)")
            }
        }
    }

    // The receipt only dismisses this selection. Notifications cannot move files.
    @objc private func sampleMoved(_ notification: Notification) {
        guard let receipt, let value = notification.object as? String,
              receipt.uuidString == value else { return }
        pending.removeAll()
        self.receipt = nil
        log.notice("Sample move acknowledged")
    }
}
