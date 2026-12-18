import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--render-guide"), i + 1 < args.count {
        PermissionGuide.renderPreviews(to: URL(fileURLWithPath: args[i + 1]))
        ShortcutsWindow.renderPreview(to: URL(fileURLWithPath: args[i + 1]).appendingPathComponent("shortcuts.png"))
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
