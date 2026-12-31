import AppKit
import FinderSync

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 420, height: 220),
        styleMask: [.titled, .closable], backing: .buffered, defer: false
    )
    private let status = NSTextField(labelWithString: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Right Click Cut"
        window.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: "Finder menu preview")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        let instructions = NSTextField(wrappingLabelWithString:
            "Right-click a sample file and choose Cut. Open Destination, then right-click empty space and choose Paste (Move). This preview leaves files and the clipboard unchanged.")
        let settings = NSButton(title: "Finder Extensions…", target: self, action: #selector(showSettings))
        let demo = NSButton(title: "Open Test Folder", target: self, action: #selector(openDemo))
        demo.keyEquivalent = "\r"
        let buttons = NSStackView(views: [settings, demo])
        let content = NSStackView(views: [heading, status, instructions, buttons])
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
            instructions.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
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
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Menu Test")
        NSWorkspace.shared.open(folder)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
