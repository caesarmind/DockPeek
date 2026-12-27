# DockPeek

A small Mac menu bar app that makes switching windows on macOS easier, with habits borrowed from Windows:

- **Dock click shows all windows.** Click an app that has two or more windows and pick the one you want. Apps with one window open as usual.
- **Swipe between ordinary windows** (experimental). Swipe left or right with three or four fingers, then lift to open the highlighted window. If you have a second desktop or a full-screen app, DockPeek leaves the swipe to macOS.
- **Full screen with four fingers.** Swipe up with four fingers to make the window in front full screen, and down to leave. Three fingers up still opens Mission Control.
- **Maximize instantly** (off until you turn it on). Makes the same four-finger swipe fill the screen right away, like Windows, instead of using macOS full screen and its animation. The menu bar and Dock stay visible.

Each can be switched off from the menu bar icon.

## Install

You need an Apple silicon Mac (M1 or later) with macOS 14 or later. It has only been tried on macOS 27.

1. **[Download DockPeek.zip](https://github.com/caesarmind/DockPeek/releases/latest/download/DockPeek.zip)** and open it to unzip.
2. Drag **DockPeek** into your **Applications** folder and open it.
3. macOS will block it the first time, because the app isn't notarized by Apple (that needs a paid developer account). If you're happy to trust it, go to System Settings → Privacy & Security, scroll down, and click **Open Anyway**.
4. Turn on **DockPeek** in System Settings → Privacy & Security → **Accessibility**.

If you'd rather not trust a download, [build it yourself](#build-it-yourself).

### Where the download comes from

GitHub builds it from the code in this repository, using [this public script](.github/workflows/release.yml), and records which code it was built from. With the [GitHub command-line tool](https://cli.github.com), you can check that your download matches:

```bash
gh attestation verify DockPeek.zip --repo caesarmind/DockPeek
```

## Third-party software: none

DockPeek contains no third-party code, packages, SDKs, analytics or trackers. It is plain Swift, compiled with Apple's own tools, and links only to libraries that come with macOS:

| Apple framework | Used for |
|---|---|
| AppKit, Foundation, CoreFoundation | The menu, window list and settings |
| ApplicationServices (Accessibility) | Finding, opening and closing windows |
| CoreGraphics | Noticing Dock clicks and trackpad gestures |
| ScreenCaptureKit | Optional window previews |
| ServiceManagement | Optional Launch at Login |
| os | Diagnostic log on your Mac |

You can check this yourself after building. Every line should start with `/System/Library/` or `/usr/lib/`:

```bash
otool -L DockPeek.app/Contents/MacOS/DockPeek
```

### Private Apple functions

These three functions are part of macOS, but Apple doesn't document them. A macOS update could break them, and they rule out the Mac App Store.

| Function | Why it's needed |
|---|---|
| `_AXUIElementGetWindow` | Matches a window to its preview |
| `CGSMainConnectionID`, `CGSCopyManagedDisplaySpaces` | Counts your desktops, so the swipe knows when to step aside |

## Permissions

| Permission | Required? | Why |
|---|---|---|
| Accessibility | Yes | To notice Dock clicks and gestures, and to open, close and list windows |
| Screen Recording | No | Only for window previews. Without it you see icons and titles |

These are powerful permissions, so here is what DockPeek does with them:

- **Internet:** it has no networking code and sends nothing anywhere.
- **Keyboard:** it doesn't listen for key presses.
- **Clicks:** it sees left and right mouse clicks. It only takes over plain left clicks on Dock icons of apps with two or more windows.
- **Gestures:** it reads finger positions to recognise a swipe. The only Mac gesture it holds back is four fingers up or down, and you can turn that off.
- **Previews:** they're kept in memory only and disappear when you quit.
- **Saved to disk:** only its on/off settings. Its log entries record counts, such as the number of windows, and never window titles.

The code is short enough to read in one sitting. Start with [ClickTap.swift](Sources/ClickTap.swift) for clicks and [Swipe.swift](Sources/Swipe.swift) for gestures.

## Build it yourself

You need Apple's Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

```bash
open DockPeek.app
```

Then turn on DockPeek in System Settings → Privacy & Security → Accessibility.

After each rebuild or update, macOS needs you to allow it again. If the switch is on but nothing happens, clear the old entry and reopen the app:

```bash
tccutil reset Accessibility local.dockpeek.app
```

To run the built-in checks:

```bash
DockPeek.app/Contents/MacOS/DockPeek --check
```

## Known limits

- The full-screen swipe only works for normal macOS full screen, the kind the green button gives. Some games use their own.
- While it's on, four fingers up no longer opens Mission Control. Use three.
- Windows on other desktops or in full screen may be missing from the list.
- The swipe skips minimized and hidden windows.

## Remove it

Quit DockPeek from its menu, turn off Launch at Login if you used it, and delete the app. The Dock goes back to normal as soon as it quits.

## How it was made

The code was written with Claude, Anthropic's AI model, and hasn't had an independent security review.
