import AppKit
import SwiftUI
import MosaicCore

/// Customize Shortcuts: every action with its shortcut, which you click to record anew or clear
/// to turn off, and Reset to Defaults.
@MainActor
final class ShortcutsWindow {
    static let shared = ShortcutsWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 480),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Customize Shortcuts"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ShortcutsView(shortcuts: .shared))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct ShortcutsView: View {
    @ObservedObject var shortcuts: Shortcuts
    @State private var recording: WindowAction?
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(WindowAction.allCases, id: \.self) { action in
                    row(action)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))

            Divider()
            HStack {
                Text(message ?? "Click a shortcut, then press the new keys. Esc cancels.")
                    .font(.callout)
                    .foregroundStyle(message == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(2)
                Spacer()
                Button("Reset to Defaults") { stopRecording(); shortcuts.resetAll(); message = nil }
                    .disabled(!shortcuts.isCustomized)
            }
            .padding(12)
        }
        .frame(width: 460, height: 480)
        .onDisappear(perform: stopRecording)
    }

    private func row(_ action: WindowAction) -> some View {
        HStack(spacing: 10) {
            if let image = Bundle.main.image(forResource: action.imageName) {
                Image(nsImage: image).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 12).foregroundStyle(.secondary)
            }
            Text(action.displayName)
            Spacer()
            if shortcuts.unavailable.contains(action) && recording != action {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help("Another app already uses this shortcut, so it won't reach Mosaic.")
            }
            Button { recording == action ? stopRecording() : startRecording(action) } label: {
                Text(label(for: action))
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .foregroundStyle(recording == action ? Color.accentColor : shortcuts.combo(for: action) == nil ? .secondary : .primary)
                    .frame(minWidth: 110)
            }
            .buttonStyle(.bordered)
            Button { stopRecording(); shortcuts.set(nil, for: action); message = nil } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.tertiary)
            .help("Turn off this shortcut")
            .opacity(shortcuts.combo(for: action) == nil ? 0 : 1)
            .disabled(shortcuts.combo(for: action) == nil)
        }
        .padding(.vertical, 2)
    }

    private func label(for action: WindowAction) -> String {
        if recording == action { return "Type shortcut…" }
        return shortcuts.combo(for: action)?.displayString ?? "None"
    }

    private func startRecording(_ action: WindowAction) {
        stopRecording()
        recording = action
        message = nil
        shortcuts.recording = true  // the app lets go of its hotkeys, so they reach this window
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event, for: action)
            return nil
        }
    }

    private func handle(_ event: NSEvent, for action: WindowAction) {
        if event.keyCode == 53 && event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty {
            return stopRecording()  // plain Esc cancels
        }
        guard let combo = KeyCombo(event: event) else {
            message = "Include ⌃, ⌥ or ⌘ in the shortcut."
            return NSSound.beep()
        }
        if let other = shortcuts.owner(of: combo, other: action) {
            message = "\(combo.displayString) is already \(other.displayName)'s shortcut."
            return NSSound.beep()
        }
        shortcuts.set(combo, for: action)
        message = nil
        stopRecording()
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        shortcuts.recording = false
    }
}

extension ShortcutsWindow {
    /// Draws the window's contents to `url`, for reviewing it without opening it (see main.swift).
    static func renderPreview(to url: URL) {
        let view = NSHostingView(rootView: ShortcutsView(shortcuts: .shared))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
