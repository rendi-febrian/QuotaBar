import ServiceManagement
import AppKit
import SwiftUI
import QuotaCore

@main
struct QuotaBar {
    @MainActor static func main() async {
        if CommandLine.arguments.contains("--check") {
            do {
                let rows = try await Client.fetch()
                for (index, row) in rows.enumerated() {
                    print(index + 1, row.account.providerName, row.account.plan, percent(row.usage?.session?.remaining),
                          percent(row.usage?.weekly?.remaining), "reset", row.usage?.resetCredits.map(String.init) ?? "-", row.issue?.message ?? "OK")
                }
                let summary = Summary(rows)
                print("Ready \(summary.ready)/\(rows.count), 5h \(percent(summary.session)), 7d \(percent(summary.weekly))")
                exit(rows.isEmpty || summary.errors > 0 ? 1 : 0)
            } catch { print("Cannot read local 9Router database"); exit(2) }
        }
        let app = NSApplication.shared
        #if DEBUG
        if CommandLine.arguments.contains("--check-profiles") {
            let profiles = Model().profiles
            let rows = await Direct.fetch(profiles)
            for row in rows {
                print(row.account.providerName, row.issue?.message ?? "OK",
                      "5h:", row.usage?.session != nil, "7d:", row.usage?.weekly != nil,
                      "Weekly reset:", row.usage?.weekly?.reset != nil)
            }
            print("Readings:", rows.filter { $0.usage != nil }.count, "/", profiles.count)
            exit(!rows.isEmpty && rows.allSatisfy { $0.usage != nil } ? 0 : 1)
        }
        if CommandLine.arguments.contains("--check-identities") {
            let model = Model()
            await model.loadIdentities()
            let metadata = model.identities.values
            print("Profiles:", model.profiles.count, "Names:", metadata.filter { $0.displayName != nil }.count,
                  "Masked addresses:", metadata.filter { $0.maskedEmail?.contains("••••@") == true }.count)
            return
        }
        if CommandLine.arguments.contains("--check-direct") {
            let profiles = Provider.allCases.map { Profile($0) }
            let results = await Direct.fetch(profiles)
            for row in results { print(row.account.providerName, row.issue?.message ?? "OK") }
            for profile in profiles { try? await Direct.remove(profile) }
            exit(results.allSatisfy { $0.issue == .reconnect } ? 0 : 1)
        }
        if CommandLine.arguments.contains("--preview") {
            Preview.render()
            return
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = Model()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var timer: Timer?
    private var outsideClickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle)
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "Keluar dari QuotaBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        menu.addItem(applicationItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        menu.addItem(editItem)
        NSApp.mainMenu = menu
        popover.delegate = self
        // Resizing a transient popover during navigation can make AppKit dismiss it.
        // Outside clicks and application deactivation are handled below.
        popover.behavior = .applicationDefined
        popover.animates = false
        let hosting = NSHostingController(rootView: Panel(model: model))
        hosting.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        popover.contentViewController = hosting
        model.resizePanel = { [weak self] in
            Task { @MainActor in
                await Task.yield()
                self?.resizePanel()
            }
        }
        model.updateBar = { [weak self] in self?.updateBar() }
        updateBar()
        model.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.model.tick(open: self.popover.isShown)
            }
        }
        timer?.tolerance = 3
        #if DEBUG
        if CommandLine.arguments.contains("--smoke") {
            Task {
                if CommandLine.arguments.contains("--early") { item.button?.performClick(nil) }
                for _ in 0..<120 where model.loading { try? await Task.sleep(for: .milliseconds(250)) }
                guard let button = item.button, button.image != nil, !model.rows.isEmpty else { exit(1) }
                print("Status:", button.title, "Width:", button.bounds.width, "Rows:", model.rows.count)
                if !popover.isShown { button.performClick(nil) }
                try? await Task.sleep(for: .milliseconds(600))
                let size = popover.contentSize
                print("Panel:", popover.isShown, size, popover.contentViewController?.view.bounds.size as Any)
                let passed = popover.isShown && size.width >= 420 && size.height > 200
                // Exercise actual hit testing in the status panel on the first click.
                @MainActor func click(_ x: CGFloat, _ top: CGFloat) async {
                    guard let view = popover.contentViewController?.view, let window = view.window else { return }
                    let location = view.convert(NSPoint(x: x, y: view.isFlipped ? top : view.bounds.height - top), to: nil)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                        NSApp.postEvent(event, atStart: false)
                    }
                    try? await Task.sleep(for: .milliseconds(300))
                }
                await click(size.width - 30, 24)
                let settings = popover.contentSize
                print("First click:", model.page, settings)
                guard model.page == .settings, popover.isShown else { exit(2) }
                await click(170, 79)
                guard model.page == .connectionFromSettings, popover.isShown else { exit(3) }
                await click(31, 31)
                guard model.page == .settings, popover.isShown else { exit(4) }
                await click(29, 29)
                guard model.page == .dashboard else { exit(5) }
                try? await Task.sleep(for: .milliseconds(450))
                print("Restored:", popover.contentSize)
                let valid = settings.height > 210 && settings.height < size.height && popover.contentSize == size
                let monitored = outsideClickMonitor != nil
                applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
                try? await Task.sleep(for: .milliseconds(450))
                let dismissed = !popover.isShown && outsideClickMonitor == nil
                print("Monitored:", monitored, "Dismissed:", dismissed, "shown:", popover.isShown, "monitor:", outsideClickMonitor != nil)
                exit(passed && valid && monitored && dismissed ? 0 : 1)
            }
        }
        #endif
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
    }

    func popoverDidShow(_ notification: Notification) {
        guard outsideClickMonitor == nil else { return }
        // The monitor only sees clicks delivered to other apps.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            self?.dismissPanel()
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        dismissPanel()
    }

    private func dismissPanel() {
        if popover.isShown { popover.close() }
    }

    func popoverDidClose(_ notification: Notification) {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        model.page = .dashboard
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { toggle() }
        return true
    }

    @objc private func wake() { model.tick(open: popover.isShown) }

    private func resizePanel() {
        guard let view = popover.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        popover.contentSize = view.fittingSize
    }

    private func updateBar() {
        if popover.isShown { resizePanel() }
        guard let button = item.button else { return }
        let summary = model.summary
        let weekly = model.metric == "weekly"
        let iconOnly = model.metric == "icon"
        let failed = model.error != nil || (!model.direct && model.updated != nil && model.rows.isEmpty)
        let value = weekly ? summary.weekly : summary.session
        let symbol = failed || summary.errors > 0 ? "exclamationmark.circle" : "gauge.with.dots.needle.67percent"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "QuotaBar")
        let count = model.rows.filter { $0.usage != nil }.count
        let status = value.map { percent($0) } ?? "\(count)/\(model.rows.count)"
        button.title = iconOnly || failed || model.rows.isEmpty ? "" : " " + status
        button.toolTip = model.error ?? "QuotaBar · Sisa rata-rata\n5 jam  \(percent(summary.session))    7 hari  \(percent(summary.weekly))\n\(count) dari \(model.rows.count) kuota terbaca"
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        model.tick(open: true)
        model.login = SMAppService.mainApp.status == .enabled
        resizePanel()
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
