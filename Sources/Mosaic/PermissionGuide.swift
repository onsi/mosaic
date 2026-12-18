import AppKit
import Combine
import SwiftUI

/// The window that walks you through granting Mosaic's permission, with a screenshot for each step.
///
/// Screenshots are PNGs in the app's Resources named `guide-<era>-<step>.png`, with more for the
/// same step as `guide-<era>-<step>b.png`, `…c.png` and so on; `<era>` is `override` (macOS 27.3+)
/// or `accessibility` (earlier). A missing screenshot shows as a placeholder naming its file.
@MainActor
final class PermissionGuide {
    static let shared = PermissionGuide()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Enable Permissions"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: GuideView(era: Permission.usesOverride ? .override : .accessibility))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

enum GuideEra: String { case override, accessibility }

struct GuideStep {
    let text: LocalizedStringKey
    var showsButton = false
    var hasShot = true
}

extension GuideEra {
    var steps: [GuideStep] {
        switch self {
        case .override:
            [GuideStep(text: "Click **Open System Settings**. It opens **Privacy & Security › System & App Protection Override**.", showsButton: true),
             GuideStep(text: "Click **+** under the list, then choose **Mosaic** under **Recently Requested**."),
             GuideStep(text: "macOS asks whether Mosaic may control only apps you choose. Click **Override System Protections**."),
             GuideStep(text: "macOS *dramatically* warns you about what this allows. Click each **OK**, then **Allow System & App Protection Override**. Mosaic only ever measures window sizes and moves them."),
             GuideStep(text: "Use Touch ID or enter your password."),
             GuideStep(text: "Mosaic now appears in the list, and this window turns green: Mosaic is ready."),
             GuideStep(text: "**Optional:** macOS shows a Live Activity in the menu bar each time Mosaic moves a window. To turn it off, click **ⓘ** next to Mosaic, switch off **Live Activity**, and click **Done**.")]
        case .accessibility:
            [GuideStep(text: "Click **Open System Settings**. If macOS asks too, click **Open System Settings** there.", showsButton: true),
             GuideStep(text: "In **Privacy & Security › Accessibility**, find **Mosaic** and turn its switch on. If it isn't listed, click **+** and choose Mosaic from Applications."),
             GuideStep(text: "Use Touch ID or enter your password."),
             GuideStep(text: "Mosaic's switch is on. That's it: this window turns green when Mosaic is ready.")]
        }
    }

    /// Step `n`'s screenshots: `guide-<era>-<n>`, then `…<n>b`, `…<n>c`, while they exist.
    func shots(step n: Int) -> (names: [String], images: [NSImage]) {
        var names = ["guide-\(rawValue)-\(n)"], images: [NSImage] = []
        if let first = Bundle.main.image(forResource: names[0]) { images.append(first) }
        for suffix in "bcdefgh" {
            let name = "guide-\(rawValue)-\(n)\(suffix)"
            guard let image = Bundle.main.image(forResource: name) else { break }
            names.append(name); images.append(image)
        }
        return (names, images)
    }
}

struct GuideView: View {
    let era: GuideEra
    @State var granted = Permission.granted
    /// Drawn by `renderPreviews`, which can't draw an AppKit button: draws a look-alike instead.
    var preview = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView { content }
            .frame(minWidth: 480, minHeight: 400)
            .onReceive(timer) { _ in granted = Permission.granted }
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            ForEach(Array(era.steps.enumerated()), id: \.offset) { index, step in
                stepView(index + 1, step)
            }
        }
        .padding(24)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 6) {
                if granted {
                    Label("Mosaic is ready", systemImage: "checkmark.circle.fill")
                        .font(.title2.bold()).foregroundStyle(.green)
                    Text("Mosaic is all set to move your windows!")
                } else {
                    Text("Let Mosaic move your windows").font(.title2.bold())
                    Text("Mosaic needs permission to move other apps' windows. It never looks at your data; it just happily shuffles windows around. Giving Mosaic permission takes about a minute, but the process can sound really scary. It's OK. We'll walk you through it.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(granted ? Color.green.opacity(0.12) : Color.secondary.opacity(0.08)))
    }

    private func stepView(_ n: Int, _ step: GuideStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(n)").font(.headline).frame(width: 24, height: 24)
                    .background(Circle().fill(Color.accentColor.opacity(0.18)))
                Text(step.text).fixedSize(horizontal: false, vertical: true)
            }
            if step.showsButton {
                Group {
                    if preview {
                        Text("Open System Settings").foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Capsule().fill(Color.accentColor))
                    } else {
                        Button("Open System Settings") { Permission.openSettings() }
                            .controlSize(.large).keyboardShortcut(.defaultAction)
                    }
                }
                .padding(.leading, 34)
            }
            if step.hasShot {
                let shots = era.shots(step: n)
                if shots.images.isEmpty {
                    placeholder(shots.names[0])
                } else {
                    ForEach(Array(shots.images.enumerated()), id: \.offset) { _, image in
                        // Never larger than the shot itself, and a tall one (the warning sheet) narrower.
                        let cap: CGFloat = image.size.height > image.size.width ? 380 : 470
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                            .frame(maxWidth: min(image.size.width, cap))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
                    }
                    .padding(.leading, 34)
                }
            }
        }
    }

    private func placeholder(_ name: String) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .foregroundStyle(.tertiary)
            .frame(height: 140)
            .overlay(Text("Screenshot: \(name).png").font(.callout.monospaced()).foregroundStyle(.secondary))
            .padding(.leading, 34)
    }
}

extension PermissionGuide {
    /// `Mosaic --render-guide DIR`: draws both versions of the guide, as they look before the
    /// permission is granted, light and dark, to DIR/guide-<era>-<light|dark>.png, for
    /// reviewing the copy and the screenshots without a Mac of each version.
    static func renderPreviews(to dir: URL) {
        for era in [GuideEra.override, .accessibility] {
            for appearance in ["light", "dark"] {
                let view = GuideView(era: era, granted: false, preview: true).content
                    .frame(width: 560).background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, appearance == "dark" ? .dark : .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.cgImage else { continue }
                let rep = NSBitmapImageRep(cgImage: image)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: dir.appendingPathComponent("guide-\(era.rawValue)-\(appearance).png"))
            }
        }
    }
}
