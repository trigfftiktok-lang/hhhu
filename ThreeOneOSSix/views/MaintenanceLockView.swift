import SwiftUI

/// Full-screen hard lock while remote maintenance mode is enabled.
/// Blocks all interaction with the rest of the app until the server turns it off.
struct MaintenanceLockView: View {
    @EnvironmentObject private var sync: MaintenanceSyncService

    var body: some View {
        ZStack {
            ATHTheme.midnight.opacity(0.97)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer(minLength: 40)

                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.14))
                        .frame(width: 110, height: 110)
                    Image(systemName: "wrench.and.screwdriver.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Color.orange)
                }

                VStack(spacing: 10) {
                    Text("MAINTENANCE")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .tracking(3)
                        .foregroundStyle(Color.orange.opacity(0.9))

                    Text("App temporarily unavailable")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .foregroundStyle(ATHTheme.lightGreen)
                        .multilineTextAlignment(.center)

                    Text(displayMessage)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(ATHTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .padding(.top, 4)
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(sync.isSyncing ? ATHTheme.green : Color.orange.opacity(0.7))
                            .frame(width: 8, height: 8)
                        Text(sync.isSyncing ? "Checking server…" : "Waiting for maintenance to end")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ATHTheme.muted)
                    }
                    if let err = sync.lastError, !err.isEmpty {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(Color.orange.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    if let last = sync.lastSync {
                        Text("Last sync \(relative(last))")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(ATHTheme.muted.opacity(0.7))
                    }
                }
                .padding(.top, 8)

                Spacer()

                Button {
                    Task { await sync.syncNow() }
                } label: {
                    HStack(spacing: 8) {
                        if sync.isSyncing {
                            ProgressView().controlSize(.small).tint(ATHTheme.green)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(sync.isSyncing ? "Syncing" : "Retry sync")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(ATHTheme.green)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(ATHTheme.card, in: Capsule())
                    .overlay(Capsule().stroke(ATHTheme.green.opacity(0.35), lineWidth: 1))
                }
                .disabled(sync.isSyncing)
                .padding(.bottom, 36)
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var displayMessage: String {
        let msg = sync.maintenance.message.trimmingCharacters(in: .whitespacesAndNewlines)
        return msg.isEmpty ? "Maintenance in progress. Please try again later." : msg
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
