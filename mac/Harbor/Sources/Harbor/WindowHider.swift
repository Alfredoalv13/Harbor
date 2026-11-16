import SwiftUI
import AppKit

/// The main window hides instead of closing, so the web view (which feeds scans, metrics and alerts) keeps running
/// and the menu bar item can bring it back instantly.
@MainActor
final class WindowHider: NSObject {
    static let shared = WindowHider()
    static weak var main: NSWindow?

    @objc func hide(_ sender: Any?) { Self.hideMain() }
    static func hideMain() { main?.orderOut(nil) }
    @discardableResult static func showMain() -> Bool {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        guard let w = main else { return false }
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        return true
    }
    static func adopt(_ w: NSWindow) {
        main = w
        w.isMovableByWindowBackground = true   // the sidebar and any native background drag the window
        if let b = w.standardWindowButton(.closeButton) { b.target = shared; b.action = #selector(WindowHider.hide(_:)) }
    }
}

/// Reports the hosting NSWindow once it exists.
struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { WindowHider.adopt(w) } }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        if let w = nsView.window, WindowHider.main !== w { WindowHider.adopt(w) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { NSWindow.allowsAutomaticWindowTabbing = false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { Task { @MainActor in WindowHider.showMain() } }
        return true
    }
}

/// A transparent strip that drags the window, so the 3D scene (which runs under the title bar) never leaves the window stuck.
/// Double-click zooms the window like a standard title bar.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
