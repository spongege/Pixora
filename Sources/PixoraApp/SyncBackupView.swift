import SwiftUI
import UniformTypeIdentifiers
import PixoraCore

/// Cross-device iCloud Drive / Shared Folder Sync & Local Saves Backup Manager.
/// Works 100% on both macOS and free-Apple-ID sideloaded iPhone builds (no paid CloudKit entitlement required).
struct SyncBackupView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings

    @State private var showFolderPicker: Bool = false

    var body: some View {
        Form {
            Section("Cross-Device Sync (iCloud Drive / Shared Folder)") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sync Saves, Save States, Cheats & Covers Between Mac & iPhone")
                        .font(.subheadline.weight(.semibold))
                    Text("Pick the same iCloud Drive folder (e.g. iCloud Drive → PixoraSync) on both your Mac and iPhone. Works with free sideloaded builds.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)

                if let folderName = settings.syncFolderDisplayName {
                    LabeledContent("Sync Folder", value: folderName)
                } else {
                    LabeledContent("Sync Folder", value: "Not Configured")
                }

                Button {
                    showFolderPicker = true
                } label: {
                    Label(settings.syncFolderBookmark == nil ? "Choose iCloud Drive / Sync Folder..." : "Change Sync Folder...",
                          systemImage: "icloud.and.arrow.up")
                }

                if settings.syncFolderBookmark != nil {
                    Toggle("Auto-Sync on App Launch", isOn: $settings.autoSyncOnLaunch)
                    Toggle("Also Sync ROM Files (Uses More Storage)", isOn: $settings.syncIncludeROMs)

                    Button {
                        Task { await coordinator.runSyncNow() }
                    } label: {
                        HStack {
                            Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                            if coordinator.isSyncing {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(coordinator.isSyncing)

                    Button("Disconnect Sync Folder", role: .destructive) {
                        coordinator.clearSyncFolder()
                    }
                }

                if let report = coordinator.lastSyncReport {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(report.summaryText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(report.errors.isEmpty ? PixoraTheme.accentMint : .orange)
                        Text("Last synced \(report.completedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Local Snapshot Backup") {
                Text("Create a timestamped copy of all Battery Saves (.sav), Instant Save States (.pxstate), Cheats, and Library index under Pixora/Backups/.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await coordinator.createLocalBackup() }
                } label: {
                    Label("Create Local Saves Backup Now", systemImage: "externaldrive.badge.plus")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sync & Backup")
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                coordinator.configureSyncFolder(url)
            }
        }
    }
}
