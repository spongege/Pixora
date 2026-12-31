import SwiftUI
import PixoraCore

struct ImportResultView: View {
    let message: String
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var showDetails = false

    var body: some View {
        HStack {
            if let summary = coordinator.lastImport, !summary.failed.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(PixoraTheme.accentAmber)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(PixoraTheme.accentMint)
            }
            Text(message).font(.subheadline)
            Spacer()
            if let summary = coordinator.lastImport {
                if let game = summary.singlePlayableGame {
                    Button("Play") { Task { await coordinator.launchGame(game) } }
                        .accessibilityLabel("Play \(game.title)")
                }
                Button("Details") { showDetails = true }
            }
            Button { coordinator.importBannerMessage = nil } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(PixoraTheme.surfaceElevated)
        .sheet(isPresented: $showDetails) {
            NavigationStack {
                List {
                    if let summary = coordinator.lastImport {
                        if !summary.failed.isEmpty {
                            Section("Needs Attention") {
                                ForEach(summary.failed.indices, id: \.self) { index in
                                    let item = summary.failed[index]
                                    VStack(alignment: .leading) {
                                        Text(item.fileName)
                                        Text(item.reason).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if !summary.imported.isEmpty {
                            Section("Added") { ForEach(summary.imported) { Text($0.title) } }
                        }
                        if !summary.duplicates.isEmpty {
                            Section("Already in Library") {
                                ForEach(summary.duplicates.indices, id: \.self) { Text(summary.duplicates[$0].title) }
                            }
                        }
                    }
                }
                .navigationTitle("Import Results")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showDetails = false } } }
            }
            #if os(macOS)
            .frame(minWidth: 420, minHeight: 300)
            #endif
        }
    }
}
