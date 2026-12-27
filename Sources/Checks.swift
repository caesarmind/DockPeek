import AppKit

func runChecks() {
    var n = 0
    func check(_ ok: Bool, _ what: String) { n += 1; if !ok { print("FAIL: \(what)"); exit(1) } }
    let screen = CGRect(x: 0, y: 0, width: 1280, height: 832)
    for count in 2...30 {
        let room = CGSize(width: 1264, height: 700), l = PickerLayout(count: count, available: room)
        check(l.size.width <= room.width && l.size.height <= room.height, "\(count) windows fit")
        for i in 0..<count {
            let f = l.frame(i)
            check(CGRect(origin: .zero, size: l.size).contains(f), "card \(i) inside panel")
            check(l.index(at: CGPoint(x: f.midX, y: f.midY)) == i, "click on card \(i) picks it")
        }
        for x in stride(from: CGFloat(20), to: 1260, by: 60) {
            let icon = CGRect(x: x, y: 770, width: 50, height: 50)
            check(PickerLayout.side(icon: icon, screen: screen) == .bottom || x < 60 || x > 1180, "bottom Dock at \(x)")
            let r = CGRect(origin: PickerLayout.origin(size: l.size, icon: icon, side: .bottom, screen: screen), size: l.size)
            check(screen.contains(r) && r.maxY <= icon.minY, "panel on screen and above icon")
        }
    }
    check(PickerLayout(count: 2, available: CGSize(width: 1264, height: 700)).columns == 2, "two side by side")
    check(PickerLayout.side(icon: CGRect(x: 5, y: 400, width: 50, height: 50), screen: screen) == .left, "left Dock")
    check(PickerLayout.side(icon: CGRect(x: 1225, y: 400, width: 50, height: 50), screen: screen) == .right, "right Dock")
    // Swipes: fingers move together by `dx`, `dy` in small increments, then lift.
    var downs = 0, ups = 0
    func swipe(_ dx: CGFloat, _ dy: CGFloat = 0, fingers: Int = 3) -> (steps: Int, finished: Bool) {
        downs = 0; ups = 0
        var t = SwipeTracker(), total = 0, done = false
        for k in 0...40 {
            let f = CGFloat(k) / 40
            let p = Dictionary(uniqueKeysWithValues: (0..<fingers).map { ($0, CGPoint(x: 0.4 + CGFloat($0) * 0.1 + dx * f, y: 0.5 + dy * f)) })
            switch t.update(p) {
            case .step(let s): total += s
            case .down: downs += 1
            case .up: ups += 1
            default: break
            }
        }
        for left in [2, 1, 0] where t.update(Dictionary(uniqueKeysWithValues: (0..<left).map { ($0, CGPoint(x: 0.5, y: 0.5)) })) == .finish { done = true }
        return (total, done)
    }
    for f in [3, 4] {
        check(swipe(-0.2, fingers: f) == (1, true), "\(f)-finger flick left goes to next")
        check(swipe(0.2, fingers: f) == (-1, true), "\(f)-finger flick right goes to previous")
    }
    check(swipe(-0.55) == (3, true), "long swipe moves several windows")
    check(swipe(-0.03) == (0, false), "small wobble ignored")
    check(swipe(0.02, 0.4) == (0, false), "swipe up left to Mission Control")
    check(downs == 0 && ups == 0, "three fingers up left to Mission Control")
    check(swipe(0.02, -0.4, fingers: 4) == (0, false) && downs == 1 && ups == 0, "four fingers down fires exactly once")
    check(swipe(0.02, 0.4, fingers: 4) == (0, false) && ups == 1 && downs == 0, "four fingers up fires exactly once")
    check(swipe(0, -0.4) == (0, false) && downs == 0, "three fingers down does nothing")
    check(swipe(0, -0.12, fingers: 4) == (0, false) && downs == 0, "short pull ignored")
    check(swipe(0, -0.4, fingers: 2) == (0, false) && downs == 0, "two-finger scroll down ignored")
    check(swipe(0, -0.4, fingers: 5) == (0, false) && downs == 0, "five fingers down ignored")
    check(swipe(-0.3, -0.1).steps > 0 && downs == 0, "sideways swipe never leaves full screen")
    func held(_ v: Bool, _ f: Int, _ ok: Bool = true) -> [Bool] {
        var g = SwipeGate() // the finger count drops as the hand lifts, which must not change the decision
        return [g.hold(phase: 1, vertical: v, fingers: f, allowed: ok), g.hold(phase: 2, vertical: v, fingers: f, allowed: ok),
                g.hold(phase: 4, vertical: v, fingers: 0, allowed: ok), g.hold(phase: 2, vertical: v, fingers: f, allowed: ok)]
    }
    check(held(true, 4) == [true, true, true, false], "four fingers up/down held back until it ends")
    check(held(true, 3) == [false, false, false, false], "three-finger Mission Control passes")
    check(held(false, 4) == [false, false, false, false], "four-finger desktop swipe passes")
    check(held(true, 4, false) == [false, false, false, false], "passes when off or in Mission Control")
    let two = [(full: CGRect(x: 0, y: 0, width: 1470, height: 956), usable: CGRect(x: 0, y: 33, width: 1470, height: 850)),
               (full: CGRect(x: 1470, y: -200, width: 1920, height: 1080), usable: CGRect(x: 1470, y: -175, width: 1920, height: 1055))]
    check(Maximize.area(for: CGRect(x: 100, y: 100, width: 600, height: 400), screens: two) == two[0].usable, "maximizes on its own screen")
    check(Maximize.area(for: CGRect(x: 1300, y: 100, width: 900, height: 400), screens: two) == two[1].usable, "straddling window uses the screen with most of it")
    check(Maximize.near(two[0].usable, two[0].usable.insetBy(dx: 5, dy: 10)) && !Maximize.near(two[0].usable, two[0].usable.insetBy(dx: 60, dy: 0)), "recognises a maximized window")
    let mc = MissionControlWatcher()
    check(!mc.isBusy, "Mission Control closed at start")
    mc.changed(open: true); check(mc.isBusy, "swipe down ignored in Mission Control")
    mc.changed(open: false); check(mc.isBusy, "and while it is closing")
    check(swipe(-0.4, fingers: 2) == (0, false), "two-finger scroll ignored")
    check(swipe(-0.4, fingers: 5) == (0, false), "five fingers ignored")
    print("\(n) checks passed; spaces on this Mac: \(Spaces.maxPerDisplay)")
}

/// Draws the picker with made-up windows, for checking its look without any permissions.
func renderSample(to path: String) {
    func win(_ id: CGWindowID, _ t: String, min: Bool = false, cur: Bool = false) -> AppWindow {
        AppWindow(element: nil, app: nil, id: id, title: t, minimized: min, isCurrent: cur)
    }
    let ws = [win(1, "Search results"), win(2, "New Incognito Tab", cur: true), win(3, "A long window title that needs truncating", min: true)]
    let v = PickerView(windows: ws, layout: PickerLayout(count: 3, available: CGSize(width: 1264, height: 700)), icon: NSWorkspace.shared.icon(forFile: "/System/Applications/Notes.app"))
    v.appearance = NSAppearance(named: .darkAqua)
    v.wantsLayer = true; v.layer?.backgroundColor = NSColor(white: 0.17, alpha: 1).cgColor
    v.thumbs = [1: NSImage(size: CGSize(width: 1000, height: 700), flipped: false) { r in
        NSColor.white.setFill(); r.fill(); NSColor.systemBlue.setFill(); CGRect(x: 0, y: 600, width: 1000, height: 100).fill(); return true }]
    if CommandLine.arguments.contains("--strip") { v.selected = 0 } else { v.hover = 0 }
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
