import AppKit
import os

let log = Logger(subsystem: "local.dockpeek.app", category: "swipe") // never logs window titles

/// Turns raw finger positions (0...1 across the trackpad) into window steps. Pure logic.
struct SwipeTracker {
    enum Output: Equatable { case none, step(Int), finish, up, down }
    private enum State { case idle, watching, swiping, pulling, ignoring }
    static let firstStep: CGFloat = 0.05, nextStep: CGFloat = 0.22
    static let pull: CGFloat = 0.2 // deliberate, so resting fingers never trigger it

    private var state = State.idle
    private var start: [Int: CGPoint] = [:]
    private var steps = 0

    /// Fingers moving left go to the next window (+1), right to the previous (-1), like desktops.
    mutating func update(_ touches: [Int: CGPoint]) -> Output {
        if touches.count < 3 {
            let was = state
            // After a gesture, wait for the hand to lift so a stray finger can't start another.
            if touches.isEmpty || was == .watching { state = .idle } else if was != .idle { state = .ignoring }
            start = [:]
            return was == .swiping ? .finish : .none
        }
        switch state {
        case .ignoring: return .none
        case .idle:
            state = .watching; start = touches; steps = 0
            return .none
        case .watching:
            if touches.count > 4 { state = .ignoring; return .none }
            if Set(touches.keys) != Set(start.keys) { start = touches; return .none }
            let d = move(touches)
            if abs(d.y) > 0.05, abs(d.y) * 0.65 > abs(d.x) {
                state = touches.count == 4 ? .pulling : .ignoring // three fingers belong to Mission Control
                return state == .pulling ? pull(d) : .none
            }
            guard abs(d.x) >= Self.firstStep else { return .none }
            state = .swiping
            return advance(d.x)
        case .swiping: return advance(move(touches).x)
        case .pulling: return pull(move(touches))
        }
    }

    mutating func cancel() { if state != .idle { state = .ignoring } }

    /// Fires once per swipe, and only while the movement stays mostly vertical.
    private mutating func pull(_ d: CGPoint) -> Output {
        guard abs(d.y) >= Self.pull else { return .none }
        state = .ignoring
        guard abs(d.y) * 0.65 > abs(d.x) else { return .none }
        return d.y > 0 ? .up : .down
    }

    private func move(_ t: [Int: CGPoint]) -> CGPoint {
        let d = t.compactMap { k, p in start[k].map { CGPoint(x: p.x - $0.x, y: p.y - $0.y) } }
        guard !d.isEmpty else { return .zero }
        return CGPoint(x: d.map(\.x).reduce(0, +) / CGFloat(d.count), y: d.map(\.y).reduce(0, +) / CGFloat(d.count))
    }

    private mutating func advance(_ dx: CGFloat) -> Output {
        let size = abs(dx) < Self.firstStep ? 0 : 1 + Int((abs(dx) - Self.firstStep) / Self.nextStep)
        let want = dx < 0 ? size : -size
        // Easing back slightly must not undo the step already taken.
        if want == 0 || want == steps || (want.signum() == steps.signum() && abs(want) < abs(steps) && abs(dx) > Self.firstStep + CGFloat(abs(steps) - 1) * Self.nextStep - 0.05) { return .none }
        defer { steps = want }
        return .step(want - steps)
    }
}

/// Decides which of the Mac's own trackpad swipes to hold back. Pure logic.
struct SwipeGate {
    private var holding = false

    /// Decides once, when a swipe begins, then sticks with it so macOS never sees half a gesture.
    mutating func hold(phase: Int64, vertical: Bool, fingers: Int, allowed: Bool) -> Bool {
        if phase == 1 { holding = allowed && vertical && fingers == 4 }
        let now = holding
        if phase == 4 || phase == 8 { holding = false }
        return now
    }
}

// Private window-server calls (read-only): how many desktops and full-screen apps each display has.
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ c: Int32) -> Unmanaged<CFArray>?

enum Spaces {
    /// The most spaces on any one display; above 1, the Mac's own swipe has somewhere to go.
    static var maxPerDisplay: Int {
        let d = CGSCopyManagedDisplaySpaces(CGSMainConnectionID())?.takeRetainedValue() as? [[String: Any]] ?? []
        return d.map { ($0["Spaces"] as? [Any])?.count ?? 0 }.max() ?? 0
    }
}

struct WindowSet {
    let windows: [AppWindow], current: Int

    /// Visible ordinary windows in a fixed order, so left and right always mean the same thing.
    static func visible() -> WindowSet {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = list.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        let order = front.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        let pids = Set(front.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }).subtracting([getpid()])
        let apps = pids.compactMap { NSRunningApplication(processIdentifier: $0) }.filter { $0.activationPolicy == .regular }
        let shown = Set(order)
        let all = apps.flatMap { AppWindow.list(for: $0, atLeast: 1) }
            .filter { !$0.minimized && shown.contains($0.id) }.sorted { $0.id < $1.id }
        let top = order.first { id in all.contains { $0.id == id } }
        return WindowSet(windows: all, current: all.firstIndex { $0.id == top } ?? 0)
    }
}

/// Three- or four-finger swipes: left or right moves through ordinary windows,
/// and four fingers up or down puts the front app in or out of full screen.
final class SwipeController {
    private var tap: CFMachPort?, system: CFMachPort?
    private var gate = SwipeGate(), fingers = 0
    private var tracker = SwipeTracker()
    private let strip = Picker()
    private var session = 0
    private var active = false, lifted = false
    private var offset = 0
    private var set: WindowSet?
    private var timeout: Timer?
    var enabled = true { didSet { if !enabled { cancel() } } }
    var fullScreenEnabled = true
    var onVertical: (_ up: Bool) -> Void = { _ in }
    /// True while Mission Control is open: vertical swipes then belong to macOS.
    var macOwnsVertical: () -> Bool = { false }
    var onBegin: () -> Void = {}
    // Replaceable so the logic can be tested without permissions.
    var source: () -> WindowSet = WindowSet.visible
    var spaces: () -> Int = { Spaces.maxPerDisplay }
    var focus: (AppWindow) -> Void = { $0.focus() }

    var stripVisible: Bool { strip.frame != nil }
    var selected: Int? { strip.selected }

    func start() -> Bool {
        guard tap == nil else { return true }
        // Listen-only: it can never block or alter a gesture.
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: CGEventMask(NSEvent.EventTypeMask.gesture.rawValue), callback: { _, type, event, ctx in
            Unmanaged<SwipeController>.fromOpaque(ctx!).takeUnretainedValue().receive(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        tap = t
        // The Mac's own swipe events (type 30). This one can hold events back, but only
        // does so for four fingers up or down; everything else passes straight through.
        if let s = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                     eventsOfInterest: 1 << 30, callback: { _, type, event, ctx in
            Unmanaged<SwipeController>.fromOpaque(ctx!).takeUnretainedValue().holdBack(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) {
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, s, 0), .commonModes)
            system = s
        } else { log.error("could not watch the Mac's own swipes") }
        return true
    }

    private func holdBack(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            gate = SwipeGate()
            if let system, !CGEvent.tapIsEnabled(tap: system) { CGEvent.tapEnable(tap: system, enable: true) }
            return false
        }
        // Undocumented fields: 123 is the direction (2 = vertical), 132 the phase (1 began, 4 ended, 8 cancelled).
        let motion = e.getIntegerValueField(CGEventField(rawValue: 123)!), phase = e.getIntegerValueField(CGEventField(rawValue: 132)!)
        let hold = gate.hold(phase: phase, vertical: motion == 2, fingers: fingers, allowed: fullScreenEnabled && !macOwnsVertical())
        if phase == 1 { log.notice("Mac swipe: direction=\(motion, privacy: .public) fingers=\(self.fingers, privacy: .public) held=\(hold, privacy: .public)") }
        return hold
    }

    func stop() {
        [tap, system].compactMap { $0 }.forEach { CFMachPortInvalidate($0) }
        tap = nil; system = nil; gate = SwipeGate(); fingers = 0; cancel()
    }

    private func receive(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, !CGEvent.tapIsEnabled(tap: tap) { cancel(); CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard enabled || fullScreenEnabled, type.rawValue == UInt32(NSEvent.EventType.gesture.rawValue), let n = NSEvent(cgEvent: e) else { return }
        var t: [Int: CGPoint] = [:]
        for x in n.allTouches() where x.phase != .ended && x.phase != .cancelled && !x.isResting {
            t[x.identity.hash] = x.normalizedPosition
        }
        fingers = t.count
        touches(t)
    }

    func touches(_ t: [Int: CGPoint]) {
        switch tracker.update(t) {
        case .none: break
        case .step(let d): if enabled { active ? move(d) : begin(d) }
        case .up: if fullScreenEnabled { onVertical(true) }
        case .down: if fullScreenEnabled { onVertical(false) }
        case .finish: if active { lifted = true; if set != nil { commit() } }
        }
    }

    private func begin(_ d: Int) {
        let n = spaces()
        guard n == 1 else { log.notice("left to macOS, spaces=\(n, privacy: .public)"); tracker.cancel(); return }
        onBegin()
        session += 1; active = true; lifted = false; offset = d; set = nil
        strip.dismiss()
        let id = session, source = source
        let t = Timer(timeInterval: 6, repeats: false) { [weak self] _ in self?.cancel() }
        RunLoop.main.add(t, forMode: .common); timeout?.invalidate(); timeout = t
        // Asking other apps for their windows can be slow, so keep it off the main thread.
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let s = source()
            DispatchQueue.main.async {
                guard let self, self.session == id, self.active else { return }
                log.notice("swipe, windows=\(s.windows.count, privacy: .public)")
                guard s.windows.count > 1 else { self.cancel(); return }
                self.set = s
                self.strip.showStrip(s.windows)
                self.strip.selected = self.index
                if self.lifted { self.commit() }
            }
        }
    }

    private var index: Int? {
        guard let s = set, !s.windows.isEmpty else { return nil }
        let n = s.windows.count
        return ((s.current + offset) % n + n) % n
    }

    private func move(_ d: Int) { offset += d; strip.selected = index }

    private func commit() {
        guard let s = set, let i = index else { return }
        let id = session
        active = false; set = nil; timeout?.invalidate()
        focus(s.windows[i])
        // Leave the strip up briefly so a quick flick still shows where it went.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            if let self, self.session == id { self.strip.dismiss() }
        }
    }

    func cancel() { session += 1; active = false; set = nil; timeout?.invalidate(); tracker.cancel(); strip.dismiss() }
}
