import AppKit
import SwiftUI

/// A small floating bubble near the caret that shows corrections and
/// suggestions. It never takes keyboard focus from the app you type in.
final class BubbleController {
    private let panel: NSPanel
    private var hideWork: DispatchWorkItem?

    /// Called when the user clicks a suggestion (index into options).
    var onChoose: (Int) -> Void = { _ in }

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 60),
                        styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    /// True if a click at this point (CoreGraphics coordinates, origin
    /// top-left) lands on the bubble.
    func contains(cgPoint p: CGPoint) -> Bool {
        guard panel.isVisible else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return panel.frame.contains(NSPoint(x: p.x, y: primaryHeight - p.y))
    }

    func show(_ content: BubbleContent) {
        let host = NSHostingView(rootView: BubbleView(content: content) { [weak self] i in self?.onChoose(i) })
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let anchor = TextAccess.caretRect()
        var origin: NSPoint
        if let anchor {
            origin = NSPoint(x: anchor.minX, y: anchor.minY - size.height - 6)
        } else {
            let mouse = NSEvent.mouseLocation
            origin = NSPoint(x: mouse.x + 12, y: mouse.y - size.height - 12)
        }
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor?.origin ?? NSEvent.mouseLocation) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            if origin.y < f.minY, let anchor { origin.y = anchor.maxY + 6 }
            origin.x = min(max(origin.x, f.minX + 4), f.maxX - size.width - 4)
            origin.y = min(max(origin.y, f.minY + 4), f.maxY - size.height - 4)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        let delay: Double = content.style == .misspelled ? 6 : (content.options.count > 1 ? 4 : 2)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        panel.orderOut(nil)
    }
}

private struct BubbleView: View {
    let content: BubbleContent
    var choose: (Int) -> Void

    var body: some View {
        let c = content
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon(c.style)).foregroundColor(color(c.style))
                Text(c.title).font(.system(size: 13, weight: .medium))
            }
            if !c.options.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(c.options.prefix(5).enumerated()), id: \.offset) { i, option in
                        Button(action: { choose(i) }) {
                            HStack(spacing: 3) {
                                Text("\(i + 1)").font(.system(size: 9, weight: .bold)).foregroundColor(.secondary)
                                Text(option).font(.system(size: 12))
                            }
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4)
                                .fill(i == c.current ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("⌃⌥1–5 επιλογή · ⌃⌥Space εναλλαγή · ⌃⌥D προσθήκη στο λεξικό")
                    .font(.system(size: 9)).foregroundColor(.secondary)
            }
        }
        .padding(8)
        .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 8)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12)))
        .fixedSize()
    }

    private func icon(_ s: BubbleContent.Style) -> String {
        switch s {
        case .corrected: return "checkmark.circle.fill"
        case .misspelled: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func color(_ s: BubbleContent.Style) -> Color {
        switch s {
        case .corrected: return .green
        case .misspelled: return .orange
        case .info: return .blue
        }
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.state = .active
        v.blendingMode = .behindWindow
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
