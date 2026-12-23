import AppKit
import SwiftUI
import Carbon
import VisorKit

@main
struct VisorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

/// Zero-permission macOS global hotkey registrar (Carbon HIToolbox):
/// - Option + V     : Toggle Flight Deck visibility from any app
/// - Option + Space : Pause / resume camera tracking from any app
/// - Option + H     : Toggle floating HUD overlay from any app
final class GlobalHotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var handlerRef: EventHandlerRef?
    var onHotKey: ((UInt32) -> Void)?

    func registerDefaults() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.onHotKey?(hotKeyID.id)
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )

        register(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey), id: 1)     // ⌥V
        register(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), id: 2)      // ⌥Space
        register(keyCode: UInt32(kVK_ANSI_H), modifiers: UInt32(optionKey), id: 3)     // ⌥H
    }

    private func register(keyCode: UInt32, modifiers: UInt32, id: UInt32) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x56495352), id: id) // 'VISR'
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        hotKeyRefs.append(ref)
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        hotKeyRefs.removeAll()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: VisorController!
    private var overlayWindow: OverlayHUDWindow!
    private var flightDeckWindow: NSWindow!
    private var statusItem: NSStatusItem!
    private var screenObserver: Any?
    private let hotKeyManager = GlobalHotKeyManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        controller = VisorController()
        overlayWindow = OverlayHUDWindow(controller: controller)
        controller.onOverlayVisibilityChanged = { [weak self] visible in
            if visible {
                self?.overlayWindow.syncFrameToMainScreen()
                self?.overlayWindow.orderFrontRegardless()
            } else {
                self?.overlayWindow.orderOut(nil)
            }
        }
        controller.onActiveScreenChanged = { [weak self] screen in
            self?.overlayWindow.syncFrame(to: screen)
        }

        buildFlightDeckWindow()
        setupMenuBarItem()
        setupKeyboardShortcuts()
        setupGlobalHotKeys()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.overlayWindow.syncFrameToMainScreen()
                self?.controller.reprojectAllCardTargets()
            }
        }

        overlayWindow.orderFrontRegardless()
        flightDeckWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregisterAll()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        controller.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func buildFlightDeckWindow() {
        let deckView = FlightDeckView(controller: controller)
        let hosting = NSHostingView(rootView: deckView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 610),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Visor"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()

        controller.flightDeckWindow = window
        flightDeckWindow = window
    }

    private func setupMenuBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Visor")
            button.imagePosition = .imageLeading
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Toggle Flight Deck (⌥V)", action: #selector(toggleDeck), keyEquivalent: "d")
        menu.addItem(withTitle: "Toggle HUD Overlay (⌥H)", action: #selector(toggleHUD), keyEquivalent: "v")
        menu.addItem(withTitle: "Toggle Camera Tracking (⌥Space)", action: #selector(toggleCamera), keyEquivalent: "c")
        menu.addItem(withTitle: "Toggle Pointer Fallback", action: #selector(togglePointerFallback), keyEquivalent: "p")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Toggle Accessibility Snap (Other Apps)", action: #selector(toggleAXSnap), keyEquivalent: "")
        menu.addItem(withTitle: "Toggle Real Click on Blink (Other Apps)", action: #selector(toggleAXPress), keyEquivalent: "")
        menu.addItem(withTitle: "Toggle Sound & Haptics", action: #selector(toggleSound), keyEquivalent: "")
        menu.addItem(withTitle: "Show Raw Gaze Dot", action: #selector(toggleRawDot), keyEquivalent: "")
        menu.addItem(withTitle: "Recenter Gaze", action: #selector(recenter), keyEquivalent: "r")
        menu.addItem(withTitle: "Reset Calibration", action: #selector(resetCalibration), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Visor", action: #selector(quitApp), keyEquivalent: "q")

        for item in menu.items { item.target = self }
        statusItem.menu = menu
    }

    private func setupGlobalHotKeys() {
        hotKeyManager.onHotKey = { [weak self] id in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch id {
                case 1: self.toggleDeck()
                case 2: self.toggleCamera()
                case 3: self.toggleHUD()
                default: break
                }
            }
        }
        hotKeyManager.registerDefaults()
    }

    private func setupKeyboardShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 49: // Space -> capture calibration or simulate commit
                self.controller.simulateCommit()
                return nil
            case 53: // Esc -> cancel calibration or simulate abort
                if self.controller.calibrationStepIndex != nil {
                    self.controller.cancelQuickCalibrate()
                } else {
                    self.controller.simulateAbort()
                }
                return nil
            case 123: // Left arrow
                self.controller.cycleLockTarget(direction: -1)
                return nil
            case 124: // Right arrow
                self.controller.cycleLockTarget(direction: 1)
                return nil
            default:
                return event
            }
        }
    }

    @objc private func toggleDeck() {
        if flightDeckWindow.isVisible && NSApp.isActive {
            flightDeckWindow.orderOut(nil)
            controller.setDeckVisible(false)
        } else {
            controller.setDeckVisible(true)
            flightDeckWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            controller.reprojectAllCardTargets()
        }
    }

    @objc private func toggleHUD() { controller.hudOverlayEnabled.toggle() }
    @objc private func toggleCamera() { controller.toggleCamera() }
    @objc private func togglePointerFallback() { controller.pointerFallbackEnabled.toggle() }
    @objc private func toggleAXSnap() { controller.accessibilitySnapEnabled.toggle() }
    @objc private func toggleAXPress() {
        controller.axPressOnCommitEnabled.toggle()
        if controller.axPressOnCommitEnabled { controller.accessibilitySnapEnabled = true }
    }
    @objc private func toggleSound() { controller.soundEnabled.toggle() }
    @objc private func toggleRawDot() { controller.showRawGazeDot.toggle() }
    @objc private func recenter() { controller.recenterGaze() }
    @objc private func resetCalibration() { controller.resetCalibration() }
    @objc private func quitApp() { NSApp.terminate(nil) }
}
