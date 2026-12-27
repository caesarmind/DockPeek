import AppKit
import ApplicationServices

// Private but long-stable call: maps an accessibility window to its window-server ID (needed for previews).
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

func axValue<T>(_ e: AXUIElement, _ name: String, as: T.Type = T.self) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
    return v as? T
}

func axFrame(_ e: AXUIElement) -> CGRect? {
    var p: CFTypeRef?, s: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p) == .success,
          AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &s) == .success,
          let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var r = CGRect.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &r.origin)
    AXValueGetValue(s as! AXValue, .cgSize, &r.size)
    return r
}

struct AppWindow {
    let element: AXUIElement?
    let app: NSRunningApplication?
    let id: CGWindowID
    let title: String
    let minimized: Bool
    let isCurrent: Bool

    static func list(for app: NSRunningApplication) -> [AppWindow] { list(for: app, atLeast: 2) }

    static func list(for app: NSRunningApplication, atLeast least: Int) -> [AppWindow] {
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.2) // never let a hung app stall clicks
        let windows: [AXUIElement] = axValue(ax, kAXWindowsAttribute) ?? []
        guard windows.count >= least else { return [] }
        return windows.compactMap { w in
            AXUIElementSetMessagingTimeout(w, 0.2)
            let minimized: Bool = axValue(w, kAXMinimizedAttribute) ?? false
            let subrole: String? = axValue(w, kAXSubroleAttribute)
            guard minimized || subrole == kAXStandardWindowSubrole else { return nil }
            var id: CGWindowID = 0
            _ = _AXUIElementGetWindow(w, &id)
            let title: String = axValue(w, kAXTitleAttribute) ?? ""
            let main: Bool = axValue(w, kAXMainAttribute) ?? false
            return AppWindow(element: w, app: app, id: id, title: title.isEmpty ? (app.localizedName ?? "Window") : title,
                             minimized: minimized, isCurrent: main && app.isActive && !minimized)
        }.sorted { $0.id < $1.id } // stable order, like the Windows taskbar
    }

    func focus() {
        guard let element, let app else { return }
        if app.isHidden { app.unhide() }
        if minimized { AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        AXUIElementSetAttributeValue(ax, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app.activate()
    }

    func close() {
        guard let element else { return }
        var b: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &b) == .success, let b else { return }
        AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
    }
}

struct DockHit { let appURL: URL; let icon: CGRect }

enum Dock {
    /// The running-app Dock icon under a point (top-left-origin coordinates), if any.
    static func hit(_ p: CGPoint) -> DockHit? {
        guard nearEdge(p), let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let ax = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.2)
        var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(ax, Float(p.x), Float(p.y), &e) == .success, let e,
              axValue(e, kAXSubroleAttribute, as: String.self) == "AXApplicationDockItem",
              let url: URL = axValue(e, kAXURLAttribute), let icon = axFrame(e), !menuOpen(dock.processIdentifier) else { return nil }
        return DockHit(appURL: url, icon: icon)
    }

    static func apps(at url: URL) -> [NSRunningApplication] {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path
        }
    }

    /// Cheap filter so ordinary clicks never cost an accessibility call.
    private static func nearEdge(_ p: CGPoint) -> Bool {
        guard let s = NSScreen.containing(p) else { return false }
        let f = s.topLeftFrame
        return f.maxY - p.y < 160 || p.x - f.minX < 160 || f.maxX - p.x < 160
    }

    /// While a Dock menu is showing, clicks belong to the Dock.
    private static func menuOpen(_ pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 101 }
    }
}

extension NSScreen {
    static var primaryHeight: CGFloat { screens.first?.frame.height ?? 0 }
    var topLeftFrame: CGRect { CGRect(x: frame.minX, y: Self.primaryHeight - frame.maxY, width: frame.width, height: frame.height) }
    static func containing(_ p: CGPoint) -> NSScreen? { screens.first { $0.topLeftFrame.insetBy(dx: -1, dy: -1).contains(p) } }
}
