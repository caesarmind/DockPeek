import AppKit

/// Watches left clicks only (never the keyboard) and takes over plain clicks on
/// Dock icons whose app has two or more windows. Everything else passes through.
final class ClickTap {
    private struct Pending { let hit: DockHit; let windows: [AppWindow]; let point: CGPoint; let toggleOff: Bool }
    private static let tag: Int64 = 0x444F434B
    private var clicks: CFMachPort?, drags: CFMachPort?
    private var pending: Pending?
    private var hold: Timer?
    private let picker: Picker
    var enabled = true

    init(picker: Picker) { self.picker = picker }
    var running: Bool { clicks != nil }

    func start() -> Bool {
        guard clicks == nil else { return true }
        clicks = make([.leftMouseDown, .leftMouseUp, .rightMouseDown])
        drags = make([.leftMouseDragged])
        guard clicks != nil, drags != nil else { stop(); return false }
        CGEvent.tapEnable(tap: drags!, enable: false) // only on while a Dock click is undecided
        return true
    }

    func stop() {
        [clicks, drags].compactMap { $0 }.forEach { CFMachPortInvalidate($0) }
        clicks = nil; drags = nil; clear()
    }

    private func make(_ types: [CGEventType]) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, ctx in
            let me = Unmanaged<ClickTap>.fromOpaque(ctx!).takeUnretainedValue()
            return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        return t
    }

    /// Returns true to swallow the event.
    private func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Turning the drag watcher off ourselves also lands here, so only react if the
            // click watcher really was disabled. Anything else would loop and cancel the click.
            if let clicks, !CGEvent.tapIsEnabled(tap: clicks) {
                clear()
                CGEvent.tapEnable(tap: clicks, enable: true)
            }
            return false
        }
        if e.getIntegerValueField(.eventSourceUserData) == Self.tag { return false }
        let p = e.location
        switch type {
        case .leftMouseDown, .rightMouseDown:
            clear()
            if let f = picker.frame, f.contains(p) { return false }
            let open = picker.appURL
            picker.dismiss()
            guard type == .leftMouseDown, enabled,
                  e.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
                  let hit = Dock.hit(p) else { return false }
            let windows = Dock.apps(at: hit.appURL).flatMap(AppWindow.list)
            guard windows.count > 1 else { return false }
            pending = Pending(hit: hit, windows: windows, point: p, toggleOff: open == hit.appURL)
            if let drags { CGEvent.tapEnable(tap: drags, enable: true) }
            let t = Timer(timeInterval: 0.4, repeats: false) { [weak self] _ in self?.handBack() }
            RunLoop.main.add(t, forMode: .common); hold = t
            return true
        case .leftMouseDragged:
            guard let q = pending else { return false }
            if hypot(p.x - q.point.x, p.y - q.point.y) > 5 { handBack() }
            return true
        case .leftMouseUp:
            guard let q = pending else { return false }
            clear()
            if !q.toggleOff { DispatchQueue.main.async { self.picker.show(q.windows, hit: q.hit) } }
            return true
        default: return false
        }
    }

    /// Press-and-hold or drag: return the press to the Dock so its menu and icon reordering still work.
    private func handBack() {
        guard let q = pending else { return }
        clear()
        guard let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: q.point, mouseButton: .left) else { return }
        e.setIntegerValueField(.eventSourceUserData, value: Self.tag)
        e.post(tap: .cgSessionEventTap)
    }

    private func clear() {
        pending = nil; hold?.invalidate(); hold = nil
        if let drags, CGEvent.tapIsEnabled(tap: drags) { CGEvent.tapEnable(tap: drags, enable: false) }
    }
}
