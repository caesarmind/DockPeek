import AppKit

/// Makes the window in front bigger (full screen, or maximized if `instant`) or puts it back.
enum FullScreen {
    private static let attribute = "AXFullScreen"

    static func set(_ on: Bool, instant: Bool) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        var candidates: [AXUIElement] = []
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(ax, name as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() {
                candidates.append(v as! AXUIElement)
            }
        }
        if on, instant, let w = candidates.first {
            guard axValue(w, attribute, as: Bool.self) != true else { return }
            let ok = Maximize.fill(w, app: ax)
            log.notice("maximize: ok=\(ok, privacy: .public)")
            return
        }
        // Some apps (such as video players) don't report a focused window while full screen.
        // Only look wider when leaving, so going in never picks a window you aren't using.
        if !on { candidates += axValue(ax, kAXWindowsAttribute, as: [AXUIElement].self) ?? [] }
        let what = on ? "enter" : "leave"
        guard let w = candidates.first(where: { axValue($0, attribute, as: Bool.self) == !on }) else {
            // Not in full screen, so put back a maximized window if there is one.
            if !on, let f = candidates.first, Maximize.restore(f, app: ax) { log.notice("maximize: restored"); return }
            log.notice("full screen: nothing to \(what, privacy: .public)")
            return
        }
        let r = AXUIElementSetAttributeValue(w, attribute as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
        log.notice("full screen: \(what, privacy: .public), result=\(r.rawValue, privacy: .public)")
    }
}

/// Knows when Mission Control is showing, because swiping down there should only close it.
final class MissionControlWatcher {
    private var observer: AXObserver?, dock: pid_t = 0
    private var openedAt: Date?, closedAt: Date?

    /// Also true just after closing, since the same swipe is still in progress.
    var isBusy: Bool {
        if let openedAt, Date().timeIntervalSince(openedAt) < 60 { return true }
        return closedAt.map { Date().timeIntervalSince($0) < 1 } ?? false
    }

    /// Safe to call repeatedly; reattaches if the Dock restarted.
    func start() {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier, pid != dock else { return }
        stop()
        var o: AXObserver?
        guard AXObserverCreate(pid, { _, _, name, ctx in
            Unmanaged<MissionControlWatcher>.fromOpaque(ctx!).takeUnretainedValue().changed(open: name as String != "AXExposeExit")
        }, &o) == .success, let o else { return }
        let ax = AXUIElementCreateApplication(pid)
        for n in ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeShowDesktop", "AXExposeExit"] {
            let r = AXObserverAddNotification(o, ax, n as CFString, Unmanaged.passUnretained(self).toOpaque())
            if r != .success { log.error("Mission Control watcher: \(n, privacy: .public) failed, \(r.rawValue, privacy: .public)") }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        observer = o; dock = pid
    }

    func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil; dock = 0; openedAt = nil; closedAt = nil
    }

    func changed(open: Bool) { openedAt = open ? Date() : nil; closedAt = open ? nil : Date() }
}
