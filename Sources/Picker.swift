import AppKit
import ScreenCaptureKit

final class PickerView: NSView {
    let windows: [AppWindow]
    let layout: PickerLayout
    private let icons: [NSImage]
    var selected: Int? { didSet { if selected != oldValue { needsDisplay = true } } }
    var thumbs: [CGWindowID: NSImage] = [:] { didSet { needsDisplay = true } }
    var hover: Int? { didSet { if hover != oldValue { needsDisplay = true } } }
    private var closeHover = false { didSet { if closeHover != oldValue { needsDisplay = true } } }
    var onPick: (AppWindow) -> Void = { _ in }
    var onClose: (AppWindow) -> Void = { _ in }

    init(windows: [AppWindow], layout: PickerLayout, icon: NSImage) {
        self.windows = windows; self.layout = layout
        icons = windows.map { $0.app?.icon ?? icon }
        super.init(frame: CGRect(origin: .zero, size: layout.size))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func closeRect(_ i: Int) -> CGRect {
        let c = layout.frame(i)
        return CGRect(x: c.maxX - 27, y: c.minY + 5, width: 22, height: 22)
    }
    private func update(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        hover = layout.index(at: p)
        closeHover = hover.map { closeRect($0).contains(p) } ?? false
    }
    override func mouseMoved(with e: NSEvent) { update(e) }
    override func mouseEntered(with e: NSEvent) { update(e) }
    override func mouseExited(with e: NSEvent) { hover = nil; closeHover = false }
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        guard let i = layout.index(at: p) else { return }
        closeRect(i).contains(p) ? onClose(windows[i]) : onPick(windows[i])
    }

    override func draw(_ dirty: NSRect) {
        for (i, w) in windows.enumerated() {
            let c = layout.frame(i), hot = hover == i, icon = icons[i]
            if selected == i {
                NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
                NSBezierPath(roundedRect: c, xRadius: 8, yRadius: 8).fill()
                NSColor.controlAccentColor.setStroke()
                let edge = NSBezierPath(roundedRect: c.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
                edge.lineWidth = 2; edge.stroke()
            } else if hot || w.isCurrent {
                NSColor.labelColor.withAlphaComponent(hot ? 0.16 : 0.07).setFill()
                NSBezierPath(roundedRect: c, xRadius: 8, yRadius: 8).fill()
            }
            icon.draw(in: CGRect(x: c.minX + 8, y: c.minY + 8, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
            (w.title as NSString).draw(in: CGRect(x: c.minX + 30, y: c.minY + 8, width: c.width - (hot ? 60 : 38), height: 17), withAttributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: w.isCurrent ? .semibold : .regular),
                .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
            if hot { drawClose(closeRect(i)) }
            drawPreview(w, icon: icon, in: CGRect(x: c.minX + 8, y: c.minY + PickerLayout.header, width: c.width - 16, height: c.height - PickerLayout.header - 10))
            if w.isCurrent {
                NSColor.controlAccentColor.setFill()
                NSBezierPath(roundedRect: CGRect(x: c.midX - 14, y: c.maxY - 5, width: 28, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }

    private func drawClose(_ r: CGRect) {
        if closeHover {
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        }
        let x = r.insetBy(dx: 7, dy: 7), p = NSBezierPath()
        p.move(to: CGPoint(x: x.minX, y: x.minY)); p.line(to: CGPoint(x: x.maxX, y: x.maxY))
        p.move(to: CGPoint(x: x.maxX, y: x.minY)); p.line(to: CGPoint(x: x.minX, y: x.maxY))
        p.lineWidth = 1.4
        (closeHover ? NSColor.white : NSColor.labelColor).setStroke(); p.stroke()
    }

    private func drawPreview(_ w: AppWindow, icon: NSImage, in r: CGRect) {
        if let t = thumbs[w.id], t.size.width > 0, t.size.height > 0 {
            let k = min(r.width / t.size.width, r.height / t.size.height)
            let s = CGSize(width: t.size.width * k, height: t.size.height * k)
            let f = CGRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: f, xRadius: 5, yRadius: 5).addClip()
            t.draw(in: f, from: .zero, operation: .sourceOver, fraction: w.minimized ? 0.6 : 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor.labelColor.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            let s = min(48, r.height * 0.5)
            icon.draw(in: CGRect(x: r.midX - s / 2, y: r.midY - s / 2 - (w.minimized ? 8 : 0), width: s, height: s), from: .zero, operation: .sourceOver, fraction: w.minimized ? 0.5 : 1, respectFlipped: true, hints: nil)
            if w.minimized {
                let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor]
                let t = "Minimized" as NSString, ts = t.size(withAttributes: a)
                t.draw(at: CGPoint(x: r.midX - ts.width / 2, y: r.midY + s / 2 - 4), withAttributes: a)
            }
        }
    }
}

final class Picker {
    private var panel: NSPanel?
    private(set) var appURL: URL?
    private weak var view: PickerView?
    private static var cache: [CGWindowID: NSImage] = [:] // last preview, reused for minimized windows

    /// Panel frame in top-left-origin coordinates.
    var frame: CGRect? {
        panel.map { CGRect(x: $0.frame.minX, y: NSScreen.primaryHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
    }

    func show(_ windows: [AppWindow], hit: DockHit) {
        dismiss()
        guard let screen = NSScreen.containing(CGPoint(x: hit.icon.midX, y: hit.icon.midY)) else { return }
        let sf = screen.topLeftFrame, side = PickerLayout.side(icon: hit.icon, screen: sf)
        let room = side == .bottom ? CGSize(width: sf.width - 16, height: hit.icon.minY - sf.minY - 60)
                                   : CGSize(width: sf.width - hit.icon.width - 40, height: sf.height - 60)
        let layout = PickerLayout(count: windows.count, available: room)
        let o = PickerLayout.origin(size: layout.size, icon: hit.icon, side: side, screen: sf)
        let icon = NSWorkspace.shared.icon(forFile: hit.appURL.path)
        let (p, v) = present(windows, layout: layout, origin: o, icon: icon, scale: screen.backingScaleFactor)
        appURL = hit.appURL
        v.onPick = { [weak self] w in self?.dismiss(); w.focus() }
        v.onClose = { [weak self] w in
            w.close()
            // The app may ask to save, so re-read its windows rather than assuming it closed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let self, self.panel === p else { return }
                let left = Dock.apps(at: hit.appURL).flatMap(AppWindow.list)
                left.isEmpty ? self.dismiss() : self.show(left, hit: hit)
            }
        }
    }

    /// Swipe mode: a centred, display-only strip whose highlight follows the fingers.
    var selected: Int? {
        get { view?.selected }
        set { view?.selected = newValue }
    }

    func showStrip(_ windows: [AppWindow]) {
        dismiss()
        let m = NSEvent.mouseLocation
        guard let screen = NSScreen.containing(CGPoint(x: m.x, y: NSScreen.primaryHeight - m.y)) ?? NSScreen.main else { return }
        let sf = screen.topLeftFrame
        let layout = PickerLayout(count: windows.count, available: CGSize(width: sf.width - 80, height: sf.height - 160))
        let o = CGPoint(x: sf.midX - layout.size.width / 2, y: sf.midY - layout.size.height / 2)
        let (p, _) = present(windows, layout: layout, origin: o, icon: NSImage(), scale: screen.backingScaleFactor)
        p.ignoresMouseEvents = true
    }

    private func present(_ windows: [AppWindow], layout: PickerLayout, origin o: CGPoint, icon: NSImage, scale: CGFloat) -> (NSPanel, PickerView) {
        let rect = CGRect(x: o.x, y: NSScreen.primaryHeight - o.y - layout.size.height, width: layout.size.width, height: layout.size.height)

        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let bg = NSVisualEffectView(frame: CGRect(origin: .zero, size: rect.size))
        bg.material = .popover; bg.state = .active; bg.blendingMode = .behindWindow
        bg.wantsLayer = true; bg.layer?.cornerRadius = 14; bg.layer?.masksToBounds = true
        let v = PickerView(windows: windows, layout: layout, icon: icon)
        v.thumbs = Self.cache.filter { id, _ in windows.contains { $0.id == id } }
        bg.addSubview(v)
        p.contentView = bg
        p.orderFrontRegardless()
        panel = p; view = v
        capture(windows, into: v, scale: scale)
        return (p, v)
    }

    func dismiss() { panel?.orderOut(nil); panel = nil; appURL = nil }

    private func capture(_ windows: [AppWindow], into view: PickerView, scale: CGFloat) {
        guard CGPreflightScreenCaptureAccess() else { return }
        let ids = Set(windows.filter { !$0.minimized && $0.id != 0 }.map(\.id))
        let maxW = view.layout.card.width * scale
        Task { @MainActor [weak view] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return }
            for w in content.windows where ids.contains(w.windowID) && w.frame.width > 0 {
                let c = SCStreamConfiguration()
                let k = min(scale, maxW / w.frame.width)
                c.width = max(1, Int(w.frame.width * k)); c.height = max(1, Int(w.frame.height * k))
                c.showsCursor = false; c.ignoreShadowsSingleWindow = true
                guard let img = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c) else { continue }
                let n = NSImage(cgImage: img, size: w.frame.size)
                if Self.cache.count > 60 { Self.cache.removeAll() }
                Self.cache[w.windowID] = n
                view?.thumbs[w.windowID] = n
            }
        }
    }
}
