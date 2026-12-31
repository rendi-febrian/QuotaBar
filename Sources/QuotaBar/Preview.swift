#if DEBUG
import SwiftUI
import QuotaCore

@MainActor
enum Preview {
    static func render() {
        let profiles = [Profile(.openai), Profile(.openai)]
        let model = Model(previewProfiles: profiles)
        model.direct = false
        model.server = try? Server("https://router.example.org")
        model.updated = Date()
        let providers = ["codex", "claude", "github", "gemini", "claude", "codex", "codex"]
        let plans = ["plus", "pro", "Pro", "Ultra", "max", "team", "team"]
        let values = [91,75,43,7,0,59,99]
        model.rows = values.enumerated().map { i, value in
            let account = Account(id: String(i), name: ["rendi.demo@gmail.com", "nadia.demo@work.example.org", "Tim Produk", "Studio", "Riset", "Proyek A", "Proyek B"][i], plan: plans[i], provider: providers[i], lastUsed: String(i))
            if i == 2 || i == 3 {
                let raw = i == 2
                    ? #"{"quotas":{"chat":{"remainingPercentage":78},"completions":{"unlimited":true}}}"#
                    : #"{"quotas":{"Daily requests":{"used":105,"total":300}}}"#
                let usage = try! Usage.router(Data(raw.utf8), provider: providers[i])
                return Reading(account: account, result: .success(usage))
            }
            let usage = Usage(session: QuotaWindow(remaining: Double(value), reset: Date().addingTimeInterval(Double(2000 * i + 1590))),
                              weekly: QuotaWindow(remaining: Double(99 - i * 10), reset: Date().addingTimeInterval(Double(92000 * i + 7500))),
                              resetCredits: providers[i] == "codex" ? (i == 0 ? 1 : 0) : nil)
            return Reading(account: account, result: .success(usage))
        }
        for (index, scheme) in [ColorScheme.light, .dark, .dark, .dark, .dark, .light, .light, .dark].enumerated() {
            model.page = (4...5).contains(index) ? .settings : index >= 2 ? .connection : .dashboard
            if index == 2 { model.server = try? Server("http://192.168.1.10:20128") }
            if index == 3 {
                model.direct = true
                model.identities = [
                    profiles[0].id: ProfileIdentity(name: "Dimas Pratama", email: "dimas.anonymized@example.org"),
                    profiles[1].id: ProfileIdentity(name: "Nadia Putri", email: "nadia.anonymized@work.example.org")
                ]
                model.rows = profiles.enumerated().map { i, profile in
                    let account = Account(id: profile.key, name: profile.label, plan: i == 0 ? "plus" : "team", provider: "openai")
                    return Reading(account: account, result: .success(Usage(session: QuotaWindow(remaining: i == 0 ? 91 : 0, reset: nil), weekly: nil)))
                }
            }
            if index == 7 {
                model.rows[1] = Reading(account: model.rows[1].account, result: .failure(.reconnect))
            }
            let panel = Panel(model: model).background(scheme == .light ? Color.white : Color(white: 0.15))
                .environment(\.colorScheme, scheme)
            let view = NSHostingView(rootView: panel)
            let win = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                               styleMask: [.borderless], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
            win.contentView = view
            view.layoutSubtreeIfNeeded()
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                let filename = ["light", "dark", "connection", "direct", "settings-dark", "settings-light", "direct-light", "reconnect"][index]
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/\(filename).png"))
            }
        }
    }
}
#endif
