import SwiftUI
import PixoraCore

/// Wireless LAN browser upload & direct URL ROM downloader — zero cables required.
struct WiFiImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var wifiServer: WiFiImportServer

    @State private var urlDraft: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Wi-Fi Browser Transfer") {
                    if wifiServer.isRunning, let url = wifiServer.serverURLString {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Circle()
                                    .fill(PixoraTheme.accentMint)
                                    .frame(width: 9, height: 9)
                                Text("Server Running on Local Wi-Fi")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(url)
                                .font(.system(.title3, design: .monospaced).weight(.bold))
                                .foregroundStyle(PixoraTheme.accentAmber)
                                .textSelection(.enabled)
                            Text("Open this address in any computer or phone browser on the same Wi-Fi network, then drag & drop ROMs or ZIP archives.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)

                        Button(role: .destructive) {
                            wifiServer.stop()
                        } label: {
                            Label("Stop Wi-Fi Server", systemImage: "stop.circle.fill")
                        }
                    } else {
                        Text("Start a temporary local web server to send ROMs and ZIP archives wirelessly from any computer browser.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            wifiServer.start()
                        } label: {
                            Label("Start Wi-Fi Transfer Server", systemImage: "wifi")
                        }
                    }

                    if let err = wifiServer.lastError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if !wifiServer.recentUploads.isEmpty {
                    Section("Recent Wi-Fi Uploads") {
                        ForEach(wifiServer.recentUploads, id: \.self) { line in
                            Text(line)
                                .font(.caption)
                        }
                    }
                }

                Section("Download from Direct URL") {
                    TextField("https://example.com/homebrew.zip", text: $urlDraft)
                        .font(.system(.callout, design: .monospaced))
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif

                    Button {
                        let target = urlDraft
                        Task {
                            await coordinator.importFromRemoteURLString(target)
                            urlDraft = ""
                        }
                    } label: {
                        HStack {
                            Label("Download & Import ROM / ZIP", systemImage: "arrow.down.circle.fill")
                            if coordinator.isImporting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || coordinator.isImporting)
                }

                Section("Auto-Import Inbox Folder") {
                    #if os(iOS)
                    Text("You can also drop ROMs directly into Files App → On My iPhone → Pixora → Inbox. Pixora automatically imports them whenever you open the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    #else
                    Text("Drop ROMs into ~/Library/Application Support/Pixora/Inbox or drag them straight onto the Library window.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    #endif
                }
            }
            .navigationTitle("Wireless & URL Import")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        wifiServer.stop()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                wifiServer.stop()
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 460)
        #endif
    }
}
