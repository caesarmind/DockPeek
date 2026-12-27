import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let picker = Picker()
    lazy var tap = ClickTap(picker: picker)
    let swipe = SwipeController()
    let missionControl = MissionControlWatcher()
    var item: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "DockPeek")
        item.menu = NSMenu(); item.menu?.delegate = self
        tap.enabled = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true
        swipe.enabled = UserDefaults.standard.object(forKey: "swipe") as? Bool ?? true
        swipe.fullScreenEnabled = UserDefaults.standard.object(forKey: "fullScreenSwipe") as? Bool ?? true
        swipe.macOwnsVertical = { [weak self] in self?.missionControl.isBusy ?? false }
        swipe.onVertical = { [weak self] up in
            guard let self, !self.missionControl.isBusy else { return }
            // Off the gesture callback, so a slow app can't hold up input.
            DispatchQueue.main.async { FullScreen.set(up, instant: UserDefaults.standard.bool(forKey: "instantMaximize")) }
        }
        swipe.onBegin = { [weak self] in self?.picker.dismiss() }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        sync()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sync() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.picker.dismiss(); self?.swipe.cancel() }
    }

    /// Starts once Accessibility is granted and stops cleanly if it is revoked.
    func sync() {
        let ok = AXIsProcessTrusted()
        if ok && !tap.running { NSLog("DockPeek: click watching started = %d", tap.start() ? 1 : 0) }
        if ok && !swipe.start() { log.error("could not listen for gestures") }
        if ok { missionControl.start() }
        if !ok && tap.running { tap.stop(); swipe.stop(); missionControl.stop(); picker.dismiss() }
        item.button?.appearsDisabled = !tap.running || !(tap.enabled || swipe.enabled || swipe.fullScreenEnabled)
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector?, on: Bool = false) {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; m.addItem(i)
        }
        if !AXIsProcessTrusted() { add("Allow Accessibility (required)…", #selector(openAX)) }
        if !CGPreflightScreenCaptureAccess() { add("Turn On Window Previews…", #selector(openCapture)) }
        if m.numberOfItems > 0 { m.addItem(.separator()) }
        add("Show Windows on Dock Click", #selector(toggle), on: tap.enabled)
        add("Swipe Between Windows", #selector(toggleSwipe), on: swipe.enabled)
        add("Four Fingers Up/Down for Full Screen", #selector(toggleFullScreen), on: swipe.fullScreenEnabled)
        let instant = NSMenuItem(title: "Maximize Instantly Instead", action: swipe.fullScreenEnabled ? #selector(toggleInstant) : nil, keyEquivalent: "")
        instant.target = self; instant.indentationLevel = 1
        instant.state = UserDefaults.standard.bool(forKey: "instantMaximize") ? .on : .off
        instant.toolTip = "Fills the screen without the full-screen animation. The menu bar and Dock stay visible."
        m.addItem(instant)
        add("Launch at Login", #selector(login), on: SMAppService.mainApp.status == .enabled)
        m.addItem(.separator())
        add("Quit DockPeek", #selector(quit))
    }

    @objc func openAX() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
    @objc func openCapture() {
        if !CGRequestScreenCaptureAccess() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
    }
    @objc func toggle() { tap.enabled.toggle(); UserDefaults.standard.set(tap.enabled, forKey: "enabled"); picker.dismiss(); sync() }
    @objc func toggleSwipe() { swipe.enabled.toggle(); UserDefaults.standard.set(swipe.enabled, forKey: "swipe"); sync() }
    @objc func toggleFullScreen() { swipe.fullScreenEnabled.toggle(); UserDefaults.standard.set(swipe.fullScreenEnabled, forKey: "fullScreenSwipe"); sync() }
    @objc func toggleInstant() { UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "instantMaximize"), forKey: "instantMaximize") }
    @objc func login() {
        do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
        catch { NSApp.activate(); NSAlert(error: error).runModal() }
    }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let args = CommandLine.arguments
if args.count > 1, args[1] == "--check" { runChecks(); exit(0) }
if args.count > 2, args[1] == "--render" { renderSample(to: args[2]); exit(0) }
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
