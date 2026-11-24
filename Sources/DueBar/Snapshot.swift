import AppKit
import DueKit
import SwiftUI

/// `DUEBAR_SNAPSHOT_DIR=/path` renders the dropdown, editor and settings to
/// PNGs and quits: a way to look at the UI without driving the menu bar.
@MainActor
enum Snapshot {
    static func run(into dir: URL, context: AppContext) {
        // DUEBAR_SNAPSHOT_LANG=en|id renders in that language (the debug binary's own defaults only).
        if let lang = ProcessInfo.processInfo.environment["DUEBAR_SNAPSHOT_LANG"] { UserDefaults.standard.set(lang, forKey: SettingsKey.language) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Fixed sample rates: snapshots never touch the network.
        context.rates.setForPreview(ExchangeRates(rates: ["IDR": 16150, "EUR": Decimal(string: "0.92")!, "SGD": Decimal(string: "1.3")!]))
        // DUEBAR_SNAPSHOT_LOCK=1 renders everything locked (a throwaway password; nothing is saved).
        let lockMode = ProcessInfo.processInfo.environment["DUEBAR_SNAPSHOT_LOCK"]
        if lockMode == "1" { AppLock.shared.setForPreview(password: "x") }
        if lockMode == "touch" { AppLock.shared.setForPreviewTouchOnly() }
        // "both": a password and Touch ID, locked; "open": the same but unlocked (for the Settings pane).
        if lockMode == "both" || lockMode == "open" { AppLock.shared.setForPreview(password: "x", touchID: true, locked: lockMode == "both") }
        // DUEBAR_SNAPSHOT_ACCOUNT=1 shows a made-up signed-in account.
        if ProcessInfo.processInfo.environment["DUEBAR_SNAPSHOT_ACCOUNT"] == "1" {
            context.sync.setForPreview(session: AuthSession(token: "preview", email: "dina.rahma@example.com", name: "Dina Rahma"))
        }
        let themes = (ProcessInfo.processInfo.environment["DUEBAR_SNAPSHOT_THEMES"] ?? "dark,light").split(separator: ",").map(String.init)
        for theme in themes {
            UserDefaults.standard.set(theme, forKey: SettingsKey.theme)
            let scheme: ColorScheme = theme == "light" ? .light : .dark
            write(Dropdown(close: {}).environmentObject(context.store).environmentObject(context.sync).environmentObject(context.rates),
                  scheme: scheme, to: dir.appendingPathComponent("dropdown-\(theme).png"))
            write(Dropdown(close: {}, initialPage: .all).environmentObject(context.store).environmentObject(context.sync).environmentObject(context.rates),
                  scheme: scheme, to: dir.appendingPathComponent("all-\(theme).png"))
            write(Dropdown(close: {}, initialPage: .history).environmentObject(context.store).environmentObject(context.sync).environmentObject(context.rates),
                  scheme: scheme, to: dir.appendingPathComponent("history-\(theme).png"))
            let sample = context.store.ledger.allPayments.first { $0.name == "iCloud 2TB" }
            write(PaymentForm(original: sample, onDone: {}).environmentObject(context.store).environmentObject(context.sync).environmentObject(context.rates).themedWindow(), scheme: scheme, to: dir.appendingPathComponent("form-\(theme).png"))
            write(MasterPasswordSheet(mode: .set, done: {}).environmentObject(context.sync), scheme: scheme, to: dir.appendingPathComponent("password-sheet-\(theme).png"))
            for (name, tab) in [("general", SettingsTab.general), ("reminders", .reminders), ("data", .data), ("account", .account)] {
                write(SettingsView(initialTab: tab).environmentObject(context.store).environmentObject(context.sync).environmentObject(context.rates).themedWindow(), scheme: scheme,
                      to: dir.appendingPathComponent("settings-\(name)-\(theme).png"))
            }
        }
        let strip = HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 14) {
                    ForEach([0, 2, 7, 12], id: \.self) { n in
                        if let image = StatusBarController.icon(badge: n) {
                            Image(nsImage: image).resizable().interpolation(.high).frame(width: image.size.width * 3, height: image.size.height * 3)
                        }
                    }
                }
                .padding(18).background(dark ? Color(hex: 0x2B2B2E) : Color(hex: 0xE9E3F2))
            }
        }
        write(strip, scheme: .dark, to: dir.appendingPathComponent("menubar-icons.png"))

        for (name, scheme): (String, ColorScheme) in [("light", .light), ("dark", .dark)] {
            let popovers = HStack(alignment: .top, spacing: 16) {
                DatePicker("", selection: .constant(Date()), displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().frame(width: 250)
                DatePicker("", selection: .constant(Date()), displayedComponents: .hourAndMinute).datePickerStyle(.graphical).labelsHidden()
            }
            .padding(14)
            .tint(Brand.orange)
            .background(scheme == .dark ? Color(hex: 0x2A2A2D) : .white)
            write(popovers, scheme: scheme, to: dir.appendingPathComponent("pickers-\(name).png"))
        }

        // The real Settings window (its frame, not just the view), on the Reminders tab.
        Windows.showSettings(tab: ProcessInfo.processInfo.environment["DUEBAR_SNAPSHOT_TAB"] == "general" ? .general : .reminders)
        // AppKit resizes a shown window on the next run loop turns, so wait before measuring.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let window = NSApp.windows.first(where: { $0.title == tr("DueBar Settings", "Pengaturan DueBar") }), let view = window.contentView {
            view.layoutSubtreeIfNeeded()
            print("settings window frame \(window.frame.size) content \(view.frame.size)")
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("settings-window.png"))
            }
        }
        // The real editor window.
        Windows.showEditor(payment: context.store.ledger.allPayments.first { $0.name == "iCloud 2TB" } ?? context.store.ledger.allPayments.first)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let window = NSApp.windows.first(where: { $0.title == tr("Edit Payment", "Ubah Pembayaran") }), let view = window.contentView {
            view.layoutSubtreeIfNeeded()
            print("editor window frame \(window.frame.size) content \(view.frame.size)")
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("editor-window.png"))
            }
        }
        NSApp.terminate(nil)
    }

    private static func write<V: View>(_ view: V, scheme: ColorScheme, to url: URL) {
        let hosting = NSHostingView(rootView: view.environment(\.colorScheme, scheme).fixedSize())
        // Measured content (FittingScrollView) arrives on a later layout pass; give it one.
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        let size = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        // DUEBAR_SNAPSHOT_SCALE=2 renders at retina resolution (for screenshots on web pages).
        let scale = Int(ProcessInfo.processInfo.environment["DUEBAR_SNAPSHOT_SCALE"] ?? "") ?? 1
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(hosting.bounds.width) * scale, pixelsHigh: Int(hosting.bounds.height) * scale,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = hosting.bounds.size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
