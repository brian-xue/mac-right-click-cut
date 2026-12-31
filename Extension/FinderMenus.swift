import AppKit
import FinderSync
import OSLog

@objc(RightClickCutFinderSync)
final class FinderMenus: FIFinderSync {
    private let finder = FIFinderSyncController.default()
    private let log = Logger(subsystem: "local.rightclickcut.preview", category: "menus")
    private var pending: [URL] = []
    private var lastPreview: (destination: URL, count: Int, date: Date)?

    override init() {
        super.init()
        // NSHomeDirectory() points at the extension's sandbox container.
        guard let path = getpwuid(getuid())?.pointee.pw_dir else { return }
        let home = URL(fileURLWithFileSystemRepresentation: path, isDirectory: true, relativeTo: nil)
        finder.directoryURLs = [home]
        log.notice("Finder menu preview is ready")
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
                add("Paste (Move)", symbol: "clipboard", action: #selector(paste), to: menu)
            } else if let preview = lastPreview, preview.destination.path == destination.path,
                      Date().timeIntervalSince(preview.date) < 30 {
                let count = preview.count
                let title = "Preview complete · \(count) \(count == 1 ? "item" : "items") · Nothing moved"
                menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
            }
        }
        guard !menu.items.isEmpty else { return nil }
        if !pending.isEmpty && destination != nil {
            menu.addItem(withTitle: "Preview only · No files will move", action: nil, keyEquivalent: "").isEnabled = false
        }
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
        pending = items
        log.notice("Cut preview selected \(items.count) item(s)")
    }

    @objc private func paste() {
        guard !pending.isEmpty, let destination = finder.targetedURL() else { return }
        lastPreview = (destination, pending.count, Date())
        log.notice("Paste preview received a target for \(self.pending.count) item(s). Nothing moved.")
        pending.removeAll()
    }
}
