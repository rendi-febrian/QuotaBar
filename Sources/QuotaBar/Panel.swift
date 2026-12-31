import SwiftUI
import QuotaCore

private let mint = Color(red: 0.06, green: 0.75, blue: 0.70)
private let blue = Color(red: 0.48, green: 0.49, blue: 0.99)

private func tone(_ value: Double?, _ normal: Color) -> Color {
    guard let value else { return .secondary }
    return value <= 10 ? .red : value <= 25 ? .orange : normal
}

struct Panel: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var scheme
    @State private var expandedID: String?

    var body: some View {
        switch model.page {
        case .dashboard: dashboard
        case .settings: SettingsView(model: model)
        case .connection, .connectionFromSettings: ConnectionView(model: model)
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            header
            if let message = model.directMessage {
                HStack {
                    if model.connecting { ProgressView().controlSize(.small) }
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if model.canCancel { Button("Batal") { model.cancelLogin() } }
                    else { Button("Tutup") { model.directMessage = nil; model.resizePanel?() } }
                }.controlSize(.small).padding(.horizontal).padding(.bottom, 8)
            }
            if let error = model.error { warning(error) }
            if let message = model.loginMessage { warning(message) }
            if model.rows.isEmpty {
                VStack(spacing: 10) {
                    if model.loading {
                        ProgressView().controlSize(.small)
                        Text("Memeriksa kuota…")
                    } else {
                        Image(systemName: "person.2").font(.title).foregroundStyle(.secondary)
                        Text(model.direct ? "Hubungkan akun untuk melihat kuota." : "Belum ada akun aktif yang terbaca.")
                            .foregroundStyle(.secondary)
                        Button("Hubungkan akun…") { edit() }.buttonStyle(.borderedProminent)
                    }
                }.frame(height: 126)
            } else {
                Overview(rows: model.rows, summary: model.summary)
                    .opacity(model.error == nil ? 1 : 0.5)
                if model.rows.contains(where: { $0.issue == .needsServer }) {
                    Button("Hubungkan API 9Router untuk kuota provider lain") { edit() }
                        .buttonStyle(.link).font(.callout).padding(.top, 10)
                }
                HStack(spacing: 14) {
                    Text("Akun · \(model.rows.count)").frame(width: 144, alignment: .leading)
                    if model.summary.session != nil || model.summary.weekly != nil {
                        column("5 jam", tint: mint)
                        column("7 hari", tint: blue)
                    } else {
                        Text("Kuota tersisa").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(width: 9, height: 1)
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 19).padding(.top, 14).padding(.bottom, 6)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                                AccountRow(row: row, index: index, masked: model.masked, now: model.now,
                                           identityMetadata: UUID(uuidString: row.id).flatMap { model.identities[$0] },
                                           recent: row.account.lastUsed != nil && row.account.lastUsed == latest,
                                           expanded: expandedID == row.id) {
                                    expandedID = expandedID == row.id ? nil : row.id
                                    model.resizePanel?()
                                }
                                .id(row.id)
                                .overlay(alignment: .bottom) {
                                    if index + 1 < model.rows.count { Divider().opacity(0.55).padding(.horizontal, 10) }
                                }
                            }
                        }.padding(.horizontal, 9)
                    }
                    .onChange(of: expandedID) { _, id in
                        if let id { withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(id) } }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(listHeight, availableHeight))
                    .opacity(model.error == nil ? 1 : 0.55)
                }
            }
            Divider()
            footer
        }
        .frame(width: 428)
        .background(scheme == .dark ? Color(red: 0.095, green: 0.105, blue: 0.14)
                                    : Color(red: 0.975, green: 0.98, blue: 0.995))
    }

    private func column(_ title: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 6, height: 6)
            Text(title)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func edit() {
        model.connectionError = nil
        model.page = .connection
    }

    private var listHeight: CGFloat {
        model.rows.reduce(0) { height, row in
            let timed = row.usage?.session != nil || row.usage?.weekly != nil
            let count = row.usage?.other.count ?? 0
            let extra = expandedID == row.id ? max(0, count - (timed ? 0 : 1)) : 0
            return height + 56 + CGFloat(extra) * 19
        }
    }

    private var availableHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(106, min(455, screen - 266))
    }
    private var latest: String? { model.rows.compactMap { $0.account.lastUsed }.max() }

    private var header: some View {
        HStack(spacing: 9) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 31, height: 31)
            Text("QuotaBar").font(.system(size: 17, weight: .bold, design: .rounded)).fixedSize()
            Button { edit() } label: {
                if model.direct {
                    Label("Langsung", systemImage: "person.2")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                } else if let url = model.server?.base, Server.isRemoteHTTP(url) {
                    Label("HTTP · " + (url.host ?? ""), systemImage: "lock.open")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                        .lineLimit(1).truncationMode(.middle)
                } else {
                    Label(model.server?.base.host ?? "9Router lokal", systemImage: model.server == nil ? "desktopcomputer" : "network")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }.buttonStyle(.plain)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.primary.opacity(0.055), in: Capsule())
                .help("Koneksi akun")
            Spacer()
            Button { model.masked.toggle() } label: {
                Image(systemName: model.masked ? "eye.slash" : "eye").frame(width: 24, height: 24)
            }.buttonStyle(.plain).help(model.masked ? "Tampilkan email" : "Samarkan email")
            Button { model.page = .settings } label: {
                Image(systemName: "gearshape").frame(width: 24, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut(",").help("Pengaturan")
                .accessibilityLabel("Pengaturan").accessibilityIdentifier("openSettings")
        }.padding(.leading, 12).padding(.trailing, 17).padding(.vertical, 10)
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.orange).padding(.bottom, 8)
    }

    private var footer: some View {
        HStack(spacing: 5) {
            if model.loading {
                ProgressView().controlSize(.small)
                Text("Memperbarui…")
            } else if let updated = model.updated {
                Text("Diperbarui \(updated.formatted(date: model.now.timeIntervalSince(updated) > 86400 ? .abbreviated : .omitted, time: .shortened))")
            } else { Text("Belum diperbarui") }
            Text("· Tiap \(model.interval) menit")
            Spacer()
            if !model.rows.isEmpty {
                let count = model.rows.filter { $0.usage != nil }.count
                Image(systemName: count == model.rows.count ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(count == model.rows.count ? mint : .orange)
                Text("\(count)/\(model.rows.count) terbaca").monospacedDigit()
            }
            Spacer()
            Button { model.refresh() } label: {
                Label("Perbarui", systemImage: "arrow.clockwise")
            }.keyboardShortcut("r").disabled(model.loading || model.connecting).controlSize(.small)
        }.font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 18).padding(.vertical, 10)
    }
}

private struct Overview: View {
    let rows: [Reading]
    let summary: Summary

    var body: some View {
        let credits = ResetSummary(rows)
        let hasTime = summary.session != nil || summary.weekly != nil
        if hasTime || credits.accounts > 0 {
            VStack(spacing: 0) {
                if hasTime {
                    HStack(spacing: 0) {
                        gauge("Sisa 5 jam", summary.session, .init(red: 0.23, green: 0.91, blue: 0.82), "clock")
                        Rectangle().fill(.white.opacity(0.17)).frame(width: 1, height: 34)
                        gauge("Sisa 7 hari", summary.weekly, .init(red: 0.68, green: 0.65, blue: 1), "calendar")
                    }.padding(.vertical, 15)
                    .help("Rata-rata sisa kuota per periode dari akun yang melaporkannya.")
                }
                if credits.accounts > 0 {
                    if hasTime { Rectangle().fill(.white.opacity(0.13)).frame(height: 1) }
                    HStack(spacing: 6) {
                        Image(systemName: "gift.fill").foregroundStyle(Color(red: 1, green: 0.79, blue: 0.4))
                        Text("Kredit reset").fontWeight(.semibold)
                        Text("· \(credits.checked)/\(credits.accounts) akun dicek").foregroundStyle(.white.opacity(0.72))
                        Spacer(minLength: 2)
                        Text(credits.status).fontWeight(.semibold)
                            .foregroundStyle(credits.available > 0 ? Color.mint : .white)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.white.opacity(0.11), in: Capsule())
                    }
                    .font(.system(size: 11.5)).lineLimit(1).minimumScaleFactor(0.88)
                    .padding(.horizontal, 15).padding(.vertical, 8)
                    .background(.black.opacity(0.11))
                    .help("Bonus reset OpenAI. Klik baris akun untuk melihat jumlahnya. QuotaBar hanya membaca saldo.")
                }
            }
            .foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(red: 0.055, green: 0.25, blue: 0.30),
                Color(red: 0.095, green: 0.15, blue: 0.27), Color(red: 0.19, green: 0.18, blue: 0.39)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.1)))
            .padding(.horizontal, 12)
        }
    }

    private func gauge(_ title: String, _ value: Double?, _ color: Color, _ icon: String) -> some View {
        let tint = tone(value, color)
        return HStack(spacing: 14) {
            ZStack {
                Circle().stroke(.white.opacity(0.14), lineWidth: 5)
                if let value {
                    Circle().trim(from: 0, to: value / 100)
                        .stroke(tint.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(color)
            }.frame(width: 41, height: 41)
            VStack(alignment: .leading, spacing: 0) {
                Text(percent(value)).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            }
        }.frame(maxWidth: .infinity)
    }
}


private struct AccountRow: View {
    let row: Reading
    let index: Int
    let masked: Bool
    let now: Date
    let identityMetadata: ProfileIdentity?
    let recent: Bool
    let expanded: Bool
    let toggle: () -> Void
    private var timed: Bool { row.usage?.session != nil || row.usage?.weekly != nil }
    private var others: [OtherQuota] { row.usage?.other ?? [] }
    private var email: String? {
        if let masked = identityMetadata?.maskedEmail { return masked }
        guard row.account.name.contains("@") else { return nil }
        let parts = row.account.name.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        let prefix = parts[0].prefix(min(4, max(0, parts[0].count - 1)))
        return "\(prefix)••••@\(parts[1])"
    }
    private var identity: String {
        let account = "Akun \(index + 1)"
        if masked { return account }
        if let email { return "\(email) / \(identityMetadata?.displayName ?? account)" }
        if let displayName = identityMetadata?.displayName { return "\(displayName) / \(account)" }
        if row.account.name.contains("@") { return "\(row.account.name) / \(account)" }
        return row.account.name.replacingOccurrences(of: "codex", with: "OpenAI", options: .caseInsensitive) + " / \(account)"
    }
    private var plan: String {
        let value = (row.usage?.plan ?? row.account.plan)
            .replacingOccurrences(of: "codex", with: "OpenAI", options: .caseInsensitive)
        return value.lowercased() == value ? value.capitalized : value
    }
    private var providerSymbol: String {
        switch row.account.providerName {
        case "OpenAI": "circle.hexagongrid.fill"
        case "Anthropic": "sun.max.fill"
        case "Google Gemini": "sparkle"
        case "GitHub Copilot": "chevron.left.forwardslash.chevron.right"
        default: "circle.grid.2x2.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(identity)
                    .font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle).help(identity)
                if recent {
                    Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(.orange)
                        .help("Terakhir dipakai 9Router")
                }
                Spacer(minLength: 0)
                if others.count > (timed ? 0 : 1) {
                    Button(action: toggle) {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption)
                    }.buttonStyle(.plain).help("Semua batas kuota")
                }
            }
            if let issue = row.issue {
                Label(issue.message, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
            } else {
                VStack(spacing: 7) {
                    if let session = row.usage?.session {
                        compactMetric("5 jam", session, mint, annotation: .provider)
                    }
                    if let weekly = row.usage?.weekly {
                        compactMetric("7 hari", weekly, blue, annotation: row.usage?.session == nil ? .provider : .reset(row.usage?.resetCredits))
                    }
                    if !timed { otherMetrics }
                }
                .frame(maxWidth: .infinity)
            }
        }.padding(.horizontal, 13).padding(.vertical, 10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.07), lineWidth: 1))
    }

    @ViewBuilder private var otherMetrics: some View {
        ForEach(Array(others.prefix(expanded ? others.count : 1).enumerated()), id: \.offset) { _, item in
            if let window = item.window { Metric(label: item.label, window: window, now: now, tint: mint, wide: true) }
            else { HStack { Text(item.label).lineLimit(1); Spacer(); Text(item.detail).fontWeight(.medium) }.font(.caption).foregroundStyle(.secondary) }
        }
    }

    private enum Annotation { case provider, reset(Int?) }

    @ViewBuilder private func annotation(_ value: Annotation) -> some View {
        switch value {
        case .provider:
            HStack(spacing: 4) {
                Image(systemName: providerSymbol).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.account.providerName)
                    if !plan.isEmpty { Text(plan).foregroundStyle(.secondary) }
                }
            }.font(.system(size: 10, weight: .semibold)).lineLimit(1)
        case .reset(let count):
            if row.account.providerName == "OpenAI", let count {
                Text("\(count) reset credit")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(count > 0 ? .green : .secondary)
                    .lineLimit(1).fixedSize()
                    .help("Reset credit tersedia: \(count). Tidak digunakan otomatis.")
            } else { EmptyView() }
        }
    }

    private func compactMetric(_ label: String, _ window: QuotaWindow, _ tint: Color, annotation: Annotation? = nil) -> some View {
        HStack(spacing: 7) {
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary).frame(width: 38, alignment: .leading)
            GeometryReader { proxy in
                Capsule().fill(tint.opacity(0.14)).overlay(alignment: .leading) {
                    Capsule().fill(tone(window.remaining, tint)).frame(width: proxy.size.width * window.remaining / 100)
                }
            }.frame(height: 5)
            Text(percent(window.remaining)).font(.system(size: 10.5, weight: .semibold).monospacedDigit()).frame(width: 34, alignment: .trailing)
            Text(countdown(window.reset)).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(.secondary).frame(width: 45, alignment: .trailing)
            if let annotation { annotationView(annotation) }
        }.lineLimit(1).help(window.reset.map { "Reset " + $0.formatted(date: .complete, time: .shortened) } ?? "Waktu reset belum tersedia")
    }

    private func annotationView(_ value: Annotation) -> some View {
        annotation(value).frame(width: 112, alignment: .trailing)
    }

    private func countdown(_ reset: Date?) -> String {
        guard let reset else { return "–" }
        let minutes = Int(ceil(reset.timeIntervalSince(now) / 60))
        if minutes <= 0 { return "reset" }
        if minutes >= 1440 { return "\(minutes / 1440)h \((minutes % 1440) / 60)j" }
        if minutes >= 60 { return "\(minutes / 60)j \(minutes % 60)m" }
        return "\(minutes)m"
    }
}

private struct Metric: View {
    let label: String
    let window: QuotaWindow?
    let now: Date
    let tint: Color

    var wide = false
    private var countdown: String {
        guard let reset = window?.reset else { return "–" }
        let minutes = Int(ceil(reset.timeIntervalSince(now) / 60))
        if minutes <= 0 { return "reset" }
        if minutes >= 1440 { return "\(minutes / 1440)h \((minutes % 1440) / 60)j" }
        if minutes >= 60 { return "\(minutes / 60)j \(minutes % 60)m" }
        return "\(minutes)m"
    }
    var body: some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(.secondary).frame(width: wide ? 148 : 30, alignment: .leading).help(label)
            GeometryReader { proxy in
                Capsule().fill(tint.opacity(0.15))
                    .overlay(alignment: .leading) {
                        Capsule().fill(tone(window?.remaining, tint))
                            .frame(width: proxy.size.width * (window?.remaining ?? 0) / 100)
                    }
            }.frame(height: 5)
            Text(percent(window?.remaining)).fontWeight(.semibold).frame(width: 32, alignment: .trailing)
            HStack(spacing: 3) {
                Image(systemName: "clock").font(.system(size: 9))
                Text(countdown)
            }.foregroundStyle(.secondary).frame(width: 61, alignment: .trailing)
        }.font(.system(size: 11).monospacedDigit()).lineLimit(1)
            .help(window?.reset.map { "Reset " + $0.formatted(date: .complete, time: .shortened) } ?? "Waktu reset belum tersedia")
    }
}
