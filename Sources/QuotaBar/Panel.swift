import SwiftUI
import QuotaCore

private let mint = Color(nsColor: .systemTeal)
private let blue = Color(nsColor: .systemIndigo)

private func tone(_ value: Double?, _ normal: Color) -> Color {
    guard let value else { return .secondary }
    return value <= 10 ? .red : value <= 25 ? .orange : normal
}

struct Panel: View {
    @ObservedObject var model: Model
    @State private var expanded: Set<String> = []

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
                if model.summary.session != nil || model.summary.weekly != nil {
                HStack(spacing: 14) {
                    GaugeSummary(label: "Sisa 5 jam", value: model.summary.session, tint: mint)
                    Divider().frame(height: 34)
                    GaugeSummary(label: "Sisa 7 hari", value: model.summary.weekly, tint: blue)
                }
                .padding(.vertical, 12).padding(.horizontal, 16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.06), lineWidth: 1))
                .padding(.horizontal, 14)
                .help("Rata-rata sisa untuk akun yang melaporkan batas waktu tersebut.")
                }
                if model.rows.contains(where: { $0.issue == .needsServer }) {
                    Button("Hubungkan API 9Router untuk kuota provider lain") { edit() }
                        .buttonStyle(.link).font(.callout).padding(.top, 10)
                }
                HStack {
                    Text("AKUN AKTIF").fontWeight(.semibold).tracking(0.7)
                    Text("\(model.rows.count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.primary.opacity(0.08), in: Capsule())
                    Spacer()
                    if model.summary.errors > 0 {
                        Text("\(model.summary.errors) gagal").foregroundStyle(.orange)
                    }
                    Text("\(model.rows.filter { $0.usage != nil }.count)/\(model.rows.count) kuota terbaca")
                }.font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.horizontal, 19).padding(.top, 15).padding(.bottom, 4)
                if let resetStatus {
                    Label(resetStatus.text, systemImage: resetStatus.symbol)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(resetStatus.color)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(resetStatus.color.opacity(0.09), in: Capsule())
                        .padding(.horizontal, 19).padding(.bottom, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help("QuotaBar memeriksa reset credit tanpa menggunakannya.")
                }
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                            AccountRow(row: row, index: index, masked: model.masked, now: model.now,
                                       recent: row.account.lastUsed != nil && row.account.lastUsed == latest,
                                       expanded: expanded.contains(row.id)) {
                                if !expanded.insert(row.id).inserted { expanded.remove(row.id) }
                                model.resizePanel?()
                            }
                                .frame(height: rowHeight(row))
                                .padding(.horizontal, 1)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.055), lineWidth: 1))
                        }
                    }.padding(.horizontal, 14).padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(model.rows.map(rowHeight).reduce(0, +) + CGFloat(max(0, model.rows.count - 1)) * 7 + 8, availableHeight))
                .opacity(model.error == nil ? 1 : 0.55)
            }
            Divider()
            footer
        }.frame(width: 428)
    }

    private func edit() {
        model.connectionError = nil
        model.page = .connection
    }

    private func rowHeight(_ row: Reading) -> CGFloat {
        let count = row.usage?.other.count ?? 0
        let timed = row.usage?.session != nil || row.usage?.weekly != nil
        let extra = expanded.contains(row.id) ? max(0, count - (timed ? 0 : 1)) : 0
        return 56 + CGFloat(extra) * 19
    }

    private var availableHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(112, min(392, screen - 315))
    }
    private var latest: String? { model.rows.compactMap { $0.account.lastUsed }.max() }

    private var resetStatus: (text: String, symbol: String, color: Color)? {
        let openAI = model.rows.filter { $0.account.providerName == "OpenAI" && $0.usage != nil }
        guard !openAI.isEmpty else { return nil }
        let values = openAI.compactMap { $0.usage?.resetCredits }
        guard values.count == openAI.count else {
            return ("Reset belum terbaca", "questionmark.circle", .secondary)
        }
        let total = values.reduce(0, +)
        if total > 0 {
            return ("\(total) reset tersedia", "arrow.counterclockwise.circle.fill", .green)
        }
        return ("Reset belum tersedia", "checkmark.circle", .secondary)
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 17, weight: .medium))
            Text("QuotaBar").font(.system(size: 16, weight: .bold))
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
        }.padding(.horizontal, 18).padding(.vertical, 12)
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
            Text("·  Tiap \(model.interval) menit")
            Spacer()
            Button { model.refresh() } label: {
                Label("Perbarui", systemImage: "arrow.clockwise")
            }.keyboardShortcut("r").disabled(model.loading || model.connecting).controlSize(.small)
        }.font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 18).padding(.vertical, 10)
    }
}

private struct GaugeSummary: View {
    let label: String
    let value: Double?
    let tint: Color
    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().stroke(tint.opacity(0.16), lineWidth: 5)
                Circle().trim(from: 0, to: (value ?? 0) / 100)
                    .stroke(tone(value, tint), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(percent(value)).font(.system(size: 21, weight: .bold, design: .rounded))
                Text(label + " · rata-rata").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity)
    }
}

private struct AccountRow: View {
    let row: Reading
    let index: Int
    let masked: Bool
    let now: Date
    let recent: Bool
    let expanded: Bool
    let toggle: () -> Void
    private var timed: Bool { row.usage?.session != nil || row.usage?.weekly != nil }
    private var others: [OtherQuota] { row.usage?.other ?? [] }
    private var displayName: String {
        if masked { return "Akun \(index + 1)" }
        if row.account.name.contains("@") { return row.account.name }
        return row.account.name.replacingOccurrences(of: "codex", with: "OpenAI", options: .caseInsensitive)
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
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: providerSymbol).font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.accentColor).frame(width: 15)
                    .accessibilityHidden(true)
                Text(displayName)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle).help(displayName)
                if recent {
                    Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(.orange)
                        .help("Terakhir dipakai 9Router")
                }
                Spacer(minLength: 0)
                if row.usage?.blocked == true || (row.account.limitedUntil ?? .distantPast) > now ||
                    (timed && !row.ready(at: now)) {
                    Text("Dibatasi").font(.caption).foregroundStyle(.orange).fixedSize()
                }
                Text(row.account.providerName)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.accentColor)
                    .lineLimit(1).frame(maxWidth: 126, alignment: .trailing).fixedSize(horizontal: true, vertical: false).layoutPriority(1)
                    .help(row.account.providerName)
                if !plan.isEmpty {
                    Text(plan).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .lineLimit(1).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.primary.opacity(0.06), in: Capsule()).frame(maxWidth: 92).fixedSize(horizontal: true, vertical: false).layoutPriority(1).help(plan)
                }
                if let count = row.usage?.resetCredits, count > 0 {
                    Label("Reset \(count)", systemImage: "arrow.counterclockwise.circle.fill")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.green)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.green.opacity(0.12), in: Capsule())
                        .fixedSize()
                        .help("Reset credit tersedia: \(count). Tidak digunakan otomatis.")
                        .accessibilityLabel("Reset credit tersedia: \(count)")
                }
                if others.count > (timed ? 0 : 1) {
                    Button(action: toggle) {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption)
                    }.buttonStyle(.plain).help("Semua batas kuota")
                }
            }
            if let issue = row.issue {
                Label(issue.message, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
            } else {
                if timed {
                    HStack(spacing: 16) {
                        if let session = row.usage?.session {
                            Metric(label: "5 jam", window: session, now: now, tint: mint)
                        }
                        if let weekly = row.usage?.weekly {
                            Metric(label: "7 hari", window: weekly, now: now, tint: blue)
                        }
                    }
                }
                ForEach(0..<(expanded ? others.count : min(others.count, timed ? 0 : 1)), id: \.self) { i in
                    let item = others[i]
                    if let window = item.window {
                        Metric(label: item.label, window: window, now: now, tint: mint, wide: true)
                    } else {
                        HStack {
                            Text(item.label).lineLimit(1)
                            Spacer()
                            Text(item.detail).fontWeight(.medium)
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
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
