import SwiftUI
import UIKit
import UniformTypeIdentifiers


/// User-facing package names never show internal extensions (.5013 / .3106 / .3105).
func athDisplayPackageName(_ name: String) -> String {
    var n = name
    for ext in [".5013", ".3106", ".3105", ".5013cfg", ".5013save", ".5013fullbackup"] {
        if n.lowercased().hasSuffix(ext) {
            n = String(n.dropLast(ext.count))
            break
        }
    }
    return n.isEmpty ? name : n
}


struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            FeatureView()
                .tabItem { Label("Feature", systemImage: "sparkles") }
                .tag(0)
            AccountView()
                .tabItem { Label("Account", systemImage: "person.crop.circle.fill") }
                .tag(1)
        }
        .tint(ATHTheme.green)
        .preferredColorScheme(.dark)
    }
}

private struct FeatureView: View {
    @EnvironmentObject private var maintenanceSync: MaintenanceSyncService

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 12) {
                        Image("ATHExternalLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 15).stroke(ATHTheme.green.opacity(0.65), lineWidth: 1))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ATH ELITE")
                                .font(.system(size: 23, weight: .black, design: .rounded))
                                
                                .foregroundStyle(ATHTheme.lightGreen)
                            Text("ELITE EDITION")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                
                                .foregroundStyle(ATHTheme.muted)
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(maintenanceSync.isConfigured
                                      ? (maintenanceSync.isSyncing ? ATHTheme.lightGreen : ATHTheme.green)
                                      : .orange)
                                .frame(width: 7, height: 7)
                            Text(maintenanceSync.isConfigured
                                  ? (maintenanceSync.isSyncing ? "SYNC" : "ONLINE")
                                  : "LOCAL")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(ATHTheme.lightGreen)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(ATHTheme.card, in: Capsule())
                    }
                    MaintenanceStatusView()
                    HStack(spacing: 10) {
                        metricCard(value: "\(maintenanceSync.visibleGameCount)", label: "GAME PROFILES")
                        metricCard(value: "SAFE", label: "RESTORE")
                    }
                    if maintenanceSync.isGameSectionVisible("free_fire") || maintenanceSync.isGameSectionVisible("free_fire_max") {
                        HStack {
                            Text("SELECT GAME")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(ATHTheme.muted)
                            Rectangle().fill(ATHTheme.green.opacity(0.25)).frame(height: 1)
                        }
                        if maintenanceSync.isGameSectionVisible("free_fire") {
                            gameCard(
                                title: remoteGameTitle(key: "free_fire", fallback: "Free Fire"),
                                subtitle: "Global Edition",
                                detail: "Manage your ATH ELITE configuration files",
                                icon: "scope",
                                accent: ATHTheme.green,
                                game: .freeFire
                            )
                        }
                        if maintenanceSync.isGameSectionVisible("free_fire_max") {
                            gameCard(
                                title: remoteGameTitle(key: "free_fire_max", fallback: "Free Fire Max"),
                                subtitle: "Max Edition",
                                detail: "Manage your ATH ELITE configuration files",
                                icon: "flame.fill",
                                accent: ATHTheme.lightGreen,
                                game: .freeFireMax
                            )
                        }
                    } else if maintenanceSync.isConfigured, maintenanceSync.lastSync != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("NO GAMES AVAILABLE")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(ATHTheme.muted)
                            Text("All game sections are hidden by remote control.")
                                .font(.caption)
                                .foregroundStyle(ATHTheme.muted.opacity(0.85))
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(ATHTheme.green.opacity(0.2), lineWidth: 1))
                    }
                }
                .padding(18)
            }
            .background(ATHTheme.midnight.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func remoteGameTitle(key: String, fallback: String) -> String {
        if let name = maintenanceSync.allButtons.first(where: { $0.keyName == key })?.displayName {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return fallback
    }

    private func metricCard(value: String, label: String) -> some View {
        VStack(spacing: 5) {
            Text(value).font(.system(size: 17, weight: .black, design: .rounded)).foregroundStyle(ATHTheme.lightGreen)
            Text(label).font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(ATHTheme.muted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 13)
        .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(ATHTheme.green.opacity(0.2), lineWidth: 1))
    }

    private func gameCard(title: String, subtitle: String, detail: String, icon: String, accent: Color, game: ATHGameProfile) -> some View {
        NavigationLink(destination: GameConfigurationView(game: game)) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 12) {
                    Image(systemName: icon).font(.system(size: 23, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(LinearGradient(colors: [accent, accent.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(subtitle.uppercased()).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(accent)
                        Text(title).font(.system(size: 22, weight: .black, design: .rounded)).foregroundStyle(.white)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(accent)
                }
                Text(detail).font(.system(size: 12)).foregroundStyle(ATHTheme.muted)
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(ATHTheme.green).frame(width: 7, height: 7)
                        Text("CONFIGURATION READY").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(ATHTheme.lightGreen)
                    }
                    Spacer()
                    Text("OPEN PROFILE  →").font(.system(size: 10, weight: .black, design: .monospaced)).foregroundStyle(accent)
                }
            }
            .padding(17)
            .background(LinearGradient(colors: [ATHTheme.card, ATHTheme.midnight], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(accent.opacity(0.48), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private enum ATHGameProfile: String, Identifiable {
    case freeFire = "Free Fire"
    case freeFireMax = "Free Fire Max"
    var id: String { rawValue }
    var folderName: String { self == .freeFire ? "FreeFire" : "FreeFireMax" }
    var icon: String { self == .freeFire ? "scope" : "flame.fill" }
    /// Bundle IDs accepted by the real container apply path for this deck.
    var expectedBundleIDs: Set<String> {
        switch self {
        case .freeFire: return ["com.dts.freefireth"]
        case .freeFireMax: return ["com.dts.freefiremax"]
        }
    }
}

private struct GameConfigurationView: View {
    let game: ATHGameProfile
    @EnvironmentObject private var maintenanceSync: MaintenanceSyncService
    @State private var statusMessage: String?
    @State private var isWorking = false

    var body: some View {
        ZStack {
            ATHTheme.midnight.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: game.icon)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ATHTheme.lightGreen)
                            .frame(width: 46, height: 46)
                            .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.rawValue)
                                .font(.system(size: 22, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                            Text("ATH ELITE · LIVE FROM WEBSITE")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(ATHTheme.muted)
                        }
                        Spacer()
                        Button { refreshAll() } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(ATHTheme.lightGreen)
                                .padding(12)
                                .background(ATHTheme.card, in: Circle())
                        }
                        .disabled(isWorking || maintenanceSync.isSyncing)
                    }

                    HStack(spacing: 10) {
                        statusMetric(title: "LIVE", value: "\(remoteFeatures.count)")
                        statusMetric(title: "ACTIVE", value: "\(activeRemoteCount)")
                        statusMetric(
                            title: "SYNC",
                            value: maintenanceSync.isSyncing ? "…" : (maintenanceSync.lastSync == nil ? "—" : "OK")
                        )
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("WEBSITE FEATURES")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(ATHTheme.muted)
                            Rectangle().fill(ATHTheme.green.opacity(0.22)).frame(height: 1)
                        }

                        if remoteFeatures.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "icloud.slash")
                                    .font(.system(size: 30)).foregroundStyle(ATHTheme.muted)
                                Text("No live features")
                                    .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                                Text("Add or show a feature on the ATH ELITE website. This screen only lists what the website publishes.")
                                    .font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(ATHTheme.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(25)
                            .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 17).stroke(ATHTheme.green.opacity(0.12), lineWidth: 1))
                        } else {
                            VStack(spacing: 0) {
                                ForEach(remoteFeatures) { feature in
                                    remoteFeatureRow(feature)
                                    if feature.id != remoteFeatures.last?.id {
                                        Rectangle().fill(ATHTheme.green.opacity(0.08)).frame(height: 1).padding(.leading, 58)
                                    }
                                }
                            }
                            .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 17).stroke(ATHTheme.green.opacity(0.18), lineWidth: 1))
                        }

                        HStack(spacing: 7) {
                            Circle().fill(statusMessage == nil ? ATHTheme.green : ATHTheme.lightGreen).frame(width: 6, height: 6)
                            Text(statusMessage ?? (maintenanceSync.isConfigured ? "Listening to website" : "Website not configured"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ATHTheme.lightGreen)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 13)
                        .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 17).stroke(ATHTheme.green.opacity(0.12), lineWidth: 1))
                    }

                    Text("ON applies the website package into the game. OFF restores the previous state. Features only appear when published on the website.")
                        .font(.system(size: 10)).foregroundStyle(ATHTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(17)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(game.rawValue)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Refresh") { refreshAll() }.foregroundStyle(ATHTheme.lightGreen)
            }
        }
        .task { await maintenanceSync.syncNow() }
    }

    private var remoteFeatures: [RemoteGameFeature] {
        let key = game == .freeFireMax ? "free_fire_max" : "free_fire"
        return maintenanceSync.features(for: key)
    }

    private var activeRemoteCount: Int {
        remoteFeatures.filter { maintenanceSync.isFeatureActive($0.id) }.count
    }

    private func statusMetric(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 15, weight: .black, design: .rounded)).foregroundStyle(ATHTheme.lightGreen)
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(ATHTheme.muted)
        }
        .frame(maxWidth: .infinity).padding(12)
        .background(ATHTheme.card, in: RoundedRectangle(cornerRadius: 13))
    }

    private func remoteFeatureRow(_ feature: RemoteGameFeature) -> some View {
        let isOn = maintenanceSync.isFeatureActive(feature.id)
        return HStack(spacing: 12) {
            Image(systemName: isOn ? "checkmark.shield.fill" : "bolt.horizontal.circle.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(isOn ? ATHTheme.green : ATHTheme.lightGreen)
                .frame(width: 34, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.displayName.uppercased())
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(ATHTheme.lightGreen).lineLimit(1)
                Text(game.rawValue.uppercased())
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ATHTheme.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(isOn ? "ON" : "OFF")
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .foregroundStyle(ATHTheme.lightGreen)
            Toggle("Toggle \(feature.displayName)", isOn: Binding(
                get: { maintenanceSync.isFeatureActive(feature.id) },
                set: { enabled in Task { await setRemoteFeature(feature, enabled: enabled) } }
            ))
            .labelsHidden().tint(ATHTheme.green).disabled(isWorking)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func setRemoteFeature(_ feature: RemoteGameFeature, enabled: Bool) async {
        guard !isWorking else { return }
        await MainActor.run { isWorking = true; statusMessage = enabled ? "Applying \(feature.displayName)…" : "Restoring \(feature.displayName)…" }
        do {
            if enabled {
                let projectId = try await maintenanceSync.applyRemoteFeature(feature)
                await MainActor.run {
                    statusMessage = "Applied \(feature.displayName) · \(projectId.prefix(8))"
                    isWorking = false
                }
            } else {
                try await maintenanceSync.restoreRemoteFeature(feature)
                await MainActor.run {
                    statusMessage = "Restored \(feature.displayName)"
                    isWorking = false
                }
            }
        } catch {
            await MainActor.run {
                if enabled { maintenanceSync.setFeatureActive(feature.id, false) }
                statusMessage = error.localizedDescription
                isWorking = false
            }
        }
    }

    private func refreshAll() {
        Task {
            await maintenanceSync.syncNow()
            statusMessage = maintenanceSync.lastError.map { "Website sync: \($0)" } ?? "Synced from website."
        }
    }
}


struct AccountView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var licenseManager: LicenseManager
    @ObservedObject private var airLift = AirLiftService.shared

    var body: some View {
        NavigationView {
            List {
                Section {
                    Label("ATH ELITE", systemImage: "person.crop.circle.fill").font(.headline)
                    accountRow("Status", value: licenseManager.licenseStatus)
                    if let expiry = licenseManager.expirationDate {
                        accountRow("Valid until", value: expiry.formatted(date: .abbreviated, time: .shortened))
                        accountRow("Time remaining", value: remainingValidity(until: expiry, now: Date()))
                    }
                } header: { Text("Account") }
                Section {
                    if let key = licenseManager.activeLicenseKey {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("License key").font(.subheadline).foregroundStyle(.secondary)
                            Text(key).font(.system(.body, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }.padding(.vertical, 2)
                    }
                    accountRow("Injection", value: licenseManager.injectionAllowed ? "Allowed" : "Disabled")
                } header: { Text("License") }
                Section {
                    HStack {
                        Text("Support status")
                        Spacer()
                        Text(appState.isSupported ? "Verified" : "Unsupported").foregroundStyle(appState.isSupported ? ATHTheme.green : .red)
                    }
                    accountRow("Device", value: AppInfo.displayMachineName)
                    accountRow("iOS", value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))")
                    accountRow("Backend", value: SandboxAccess.backend.displayName)
                    if let reason = appState.unsupportedMessage {
                        Text(reason).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } header: { Text("Verified Device") }
                Section {
                    NavigationLink {
                        AirLiftView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: airLift.hasPairing ? "link.circle.fill" : "link.circle")
                                .font(.title3)
                                .foregroundStyle(airLift.isConnected ? ATHTheme.green : (airLift.hasPairing ? .orange : .secondary))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AirLift Connect")
                                    .font(.body.weight(.medium))
                                Text(airLiftStatusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                } header: { Text("AirLift") } footer: {
                    Text("Pairing file import, tunnel check, and connection probe for limited AirLift backend.")
                        .font(.footnote)
                }
                Section {
                    Button(role: .destructive) { licenseManager.deactivate() } label: {
                        Text("Remove activation").foregroundStyle(ATHTheme.green)
                    }
                }
            }
            .navigationTitle("Account").tint(ATHTheme.green)
            .background(ATHTheme.midnight.ignoresSafeArea()).foregroundStyle(ATHTheme.lightGreen)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var airLiftStatusText: String {
        if airLift.isConnected {
            return "Connected"
        } else if airLift.hasPairing {
            return "Pairing ready · Tap to connect"
        } else if AirLiftService.canConnectOnCurrentOS {
            return "No pairing · Tap to set up"
        } else {
            return "Not available on this iOS"
        }
    }

    private func accountRow(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing).foregroundColor(.secondary)
        }
    }

    private func remainingValidity(until expiry: Date, now: Date) -> String {
        let seconds = expiry.timeIntervalSince(now)
        guard seconds > 0 else { return "Expired" }
        let totalMinutes = Int(seconds / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return "\(days) day\(days == 1 ? "" : "s") \(hours) hour\(hours == 1 ? "" : "s") remaining" }
        if hours > 0 { return "\(hours) hour\(hours == 1 ? "" : "s") \(minutes) minute\(minutes == 1 ? "" : "s") remaining" }
        return "\(max(minutes, 1)) minute\(minutes == 1 ? "" : "s") remaining"
    }
}
