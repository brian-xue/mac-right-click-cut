import AppKit
import FinderSync
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 460, height: 290),
        styleMask: [.titled, .closable], backing: .buffered, defer: false
    )
    private let status = NSTextField(labelWithString: "")
    private let result = NSTextField(wrappingLabelWithString: "")
    private let mover = SampleMover()
    private let log = Logger(subsystem: "local.rightclickcut.preview", category: "review")
    private var review: UUID?
    private var ready = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Right Click Cut"
        window.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: "Try a file move in Finder")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        let instructions = NSTextField(wrappingLabelWithString:
            "Choose Cut on Move Me.txt. Open Destination, right-click empty space and choose Paste (Move). Confirm here to move the sample. All other files stay in preview mode.")
        let settings = NSButton(title: "Finder Extensions…", target: self, action: #selector(showSettings))
        let preview = NSButton(title: "Preview Only", target: self, action: #selector(openPreview))
        let demo = NSButton(title: "Open Move Test", target: self, action: #selector(openDemo))
        demo.keyEquivalent = "\r"
        demo.isEnabled = mover != nil
        result.stringValue = "The test leaves your clipboard unchanged."
        result.textColor = .secondaryLabelColor
        let buttons = NSStackView(views: [settings, preview, demo])
        let content = NSStackView(views: [heading, status, instructions, result, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = window.contentView!
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            content.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            instructions.widthAnchor.constraint(equalTo: content.widthAnchor),
            result.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        ready = true
        presentReview()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        let enabled = FIFinderSyncController.isExtensionEnabled
        status.stringValue = enabled ? "Finder extension enabled" : "Enable Right Click Cut Preview in Finder Extensions."
        status.textColor = enabled ? .systemGreen : .secondaryLabelColor
    }

    @objc private func showSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    @objc private func openDemo() {
        guard let mover else { return }
        if !NSWorkspace.shared.open(mover.demo.root) {
            result.stringValue = "Test folder unavailable. Try rebuilding the app."
        }
    }

    @objc private func openPreview() {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Menu Test")
        NSWorkspace.shared.open(folder)
    }

    // Launch Services can deliver a URL before applicationDidFinishLaunching.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count == 1, let receipt = mover?.demo.receipt(for: urls[0]),
              review == nil else { return }
        review = receipt
        log.notice("Received a sample review request")
        if ready { presentReview() }
    }

    private func presentReview() {
        guard let mover, let receipt = review else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Move the test file?"
        alert.informativeText = """
        This will move the sample on disk.

        From  \(mover.demo.source.path)

        To  \(mover.demo.destination.path)

        Existing items will be kept.
        """
        alert.addButton(withTitle: "Move Sample").keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [self] response in
            review = nil
            guard response == .alertFirstButtonReturn else {
                result.stringValue = "Canceled. Choose Paste (Move) again to retry."
                log.notice("Sample move canceled")
                return
            }
            do {
                try mover.move()
                result.stringValue = "Moved Move Me.txt into Destination."
                log.notice("Sample move succeeded")
                DistributedNotificationCenter.default().postNotificationName(
                    MoveDemo.completed, object: receipt.uuidString, userInfo: nil, deliverImmediately: true)
            } catch {
                result.stringValue = error.localizedDescription
                log.error("Sample move failed")
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
