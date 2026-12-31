import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import PixoraCore

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Full cover-artwork studio: Online Title Search, Clipboard Paste, Photo Library Picker, and Files import.
struct ArtworkPickerSheet: View {
    let game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: AppCoordinator

    @State private var searchQuery: String
    @State private var candidates: [ArtworkSearchCandidate] = []
    @State private var isSearching: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showFileImporter: Bool = false
    @State private var feedbackMessage: String?

    init(game: GameEntry) {
        self.game = game
        _searchQuery = State(initialValue: game.title)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PixoraTheme.canvasBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let msg = feedbackMessage {
                            HStack {
                                Image(systemName: "info.circle.fill").foregroundStyle(PixoraTheme.accentAmber)
                                Text(msg).font(.caption)
                                Spacer()
                            }
                            .padding(10)
                            .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                        }

                        // Quick Source Buttons: Clipboard, Photos Library, Files
                        VStack(alignment: .leading, spacing: 10) {
                            Text("IMPORT FROM DEVICE")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 10) {
                                Button {
                                    pasteFromClipboard()
                                } label: {
                                    Label("Paste", systemImage: "doc.on.clipboard")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                                .buttonStyle(.bordered)

                                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                    Label("Photos", systemImage: "photo.on.rectangle")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                                .buttonStyle(.bordered)

                                Button {
                                    showFileImporter = true
                                } label: {
                                    Label("Files", systemImage: "folder")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                                .buttonStyle(.bordered)
                            }
                        }

                        // Online Box Art Title Search
                        if game.system.artworkCollectionName != nil {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("SEARCH ONLINE BOX ART (\(game.system.shortName))")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 8) {
                                    TextField("Enter exact game title...", text: $searchQuery)
                                        .textFieldStyle(.roundedBorder)
                                        .onSubmit { Task { await runSearch() } }

                                    Button {
                                        Task { await runSearch() }
                                    } label: {
                                        if isSearching {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Text("Search").font(.caption.weight(.bold))
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(PixoraTheme.accentAmber)
                                    .foregroundStyle(.black)
                                    .disabled(isSearching || searchQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                                }

                                if !candidates.isEmpty {
                                    LazyVGrid(
                                        columns: [GridItem(.adaptive(minimum: 120, maximum: 165), spacing: 12)],
                                        spacing: 12
                                    ) {
                                        ForEach(candidates) { cand in
                                            Button {
                                                Task {
                                                    await coordinator.setArtworkData(for: game, data: cand.imageData)
                                                    dismiss()
                                                }
                                            } label: {
                                                VStack(spacing: 6) {
                                                    PlatformDataImage(data: cand.imageData)
                                                        .scaledToFit()
                                                        .frame(height: 120)
                                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                                    Text(cand.title)
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(2)
                                                }
                                                .padding(8)
                                                .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Cover Artwork")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await coordinator.setArtworkData(for: game, data: data)
                        dismiss()
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.image],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task {
                        await coordinator.setArtwork(for: game, imageURL: url)
                        dismiss()
                    }
                }
            }
            .task {
                if game.system.artworkCollectionName != nil {
                    await runSearch()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 460)
        #endif
    }

    private func runSearch() async {
        isSearching = true
        feedbackMessage = nil
        candidates = await coordinator.artworkService.searchArtwork(query: searchQuery, system: game.system)
        isSearching = false
        if candidates.isEmpty {
            feedbackMessage = "No exact match found. Try the official US/World title or paste an image from your clipboard."
        }
    }

    private func pasteFromClipboard() {
        #if os(iOS)
        if let img = UIPasteboard.general.image, let data = img.pngData() {
            Task {
                await coordinator.setArtworkData(for: game, data: data)
                dismiss()
            }
        } else {
            feedbackMessage = "No image found in clipboard. Copy an image first, then tap Paste."
        }
        #else
        if let img = NSImage(pasteboard: .general), let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            Task {
                await coordinator.setArtworkData(for: game, data: png)
                dismiss()
            }
        } else {
            feedbackMessage = "No image found on clipboard. Copy an image first, then click Paste."
        }
        #endif
    }
}
