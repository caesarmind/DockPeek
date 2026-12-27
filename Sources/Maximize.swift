import AppKit

/// Windows-style maximize: fills the screen beside the menu bar and Dock, without a separate desktop or animation.
enum Maximize {
    private struct Saved { let window: AXUIElement; let original: CGRect; let filled: CGRect }
    private static var saved: [Saved] = []

    static func fill(_ w: AXUIElement, app: AXUIElement, screens: [(full: CGRect, usable: CGRect)] = NSScreen.areas) -> Bool {
        guard let now = axFrame(w), let target = area(for: now, screens: screens) else { return false }
        if near(now, target) { return true }
        // Already as big as this app allows: keep the original size we remembered.
        if let s = saved.first(where: { CFEqual($0.window, w) }), near(now, s.filled) { return true }
        guard setFrame(w, target, app: app) else { return false }
        saved.removeAll { CFEqual($0.window, w) }
        if saved.count >= 50 { saved.removeFirst() }
        saved.append(Saved(window: w, original: now, filled: axFrame(w) ?? target))
        return true
    }

    /// Puts a maximized window back. Does nothing if it was moved or resized since.
    static func restore(_ w: AXUIElement, app: AXUIElement, screens: [(full: CGRect, usable: CGRect)] = NSScreen.areas) -> Bool {
        guard let i = saved.firstIndex(where: { CFEqual($0.window, w) }), let now = axFrame(w) else { return false }
        let s = saved.remove(at: i)
        guard near(now, s.filled) || area(for: now, screens: screens).map({ near(now, $0) }) == true else { return false }
        return setFrame(w, s.original, app: app)
    }

    /// The usable area of the screen holding most of the window.
    static func area(for w: CGRect, screens: [(full: CGRect, usable: CGRect)]) -> CGRect? {
        func overlap(_ s: CGRect) -> CGFloat { let i = s.intersection(w); return i.isNull ? 0 : i.width * i.height }
        return screens.max { overlap($0.full) < overlap($1.full) }?.usable
    }

    /// Loose, because some apps (such as terminals) only resize in whole rows.
    static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        [a.minX - b.minX, a.minY - b.minY, a.maxX - b.maxX, a.maxY - b.maxY].allSatisfy { abs($0) <= 30 }
    }

    private static func setFrame(_ w: AXUIElement, _ r: CGRect, app: AXUIElement) -> Bool {
        // Some apps animate or refuse resizing while this accessibility mode is on.
        let mode = "AXEnhancedUserInterface" as CFString
        let enhanced = axValue(app, mode as String, as: Bool.self) == true
        if enhanced { AXUIElementSetAttributeValue(app, mode, kCFBooleanFalse) }
        defer { if enhanced { AXUIElementSetAttributeValue(app, mode, kCFBooleanTrue) } }
        var p = r.origin, s = r.size
        guard let pos = AXValueCreate(.cgPoint, &p), let size = AXValueCreate(.cgSize, &s) else { return false }
        // Size is set twice: macOS may limit the first one while the window is still in its old place.
        let first = AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, size)
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pos)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, size)
        return first == .success
    }
}

extension NSScreen {
    /// Every screen's full and usable (without menu bar and Dock) area, in top-left-origin coordinates.
    static var areas: [(full: CGRect, usable: CGRect)] {
        screens.map { s in
            let v = s.visibleFrame
            return (s.topLeftFrame, CGRect(x: v.minX, y: primaryHeight - v.maxY, width: v.width, height: v.height))
        }
    }
}
