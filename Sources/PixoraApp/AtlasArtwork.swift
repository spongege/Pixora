import SwiftUI
import PixoraCore

#if os(macOS)
import AppKit
typealias AtlasImage = NSImage
#else
import UIKit
typealias AtlasImage = UIImage
#endif

enum AtlasImages {
    private static let images = NSCache<NSString, AtlasImage>()

    static func image(for system: ConsoleSystem, theme: ControllerSkinTheme = .nightAtlas) -> AtlasImage? {
        let key = "\(theme.rawValue)/\(system.rawValue)" as NSString
        if let existing = images.object(forKey: key) { return existing }
        guard let path = AtlasSkin.imageURL(for: system, theme: theme)?.path,
              let image = AtlasImage(contentsOfFile: path) else { return nil }
        images.setObject(image, forKey: key)
        return image
    }
}

struct AtlasArtwork: View {
    let system: ConsoleSystem
    var theme: ControllerSkinTheme = .nightAtlas
    var alignment: Alignment = .center

    var body: some View {
        GeometryReader { geometry in
            if let plate = AtlasImages.image(for: system, theme: theme) {
                #if os(macOS)
                let image = Image(nsImage: plate)
                #else
                let image = Image(uiImage: plate)
                #endif
                image.resizable().interpolation(.none).scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: alignment)
                    .clipped()
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

#if os(macOS)
struct DesktopBezel: View {
    let system: ConsoleSystem
    let theme: ControllerSkinTheme
    let custom: CustomSkinDescriptor?
    let imageURL: URL?
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let custom {
                let hex = custom.deckHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                let rgb = UInt32(hex, radix: 16) ?? 0x161A22
                Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
                      blue: Double(rgb & 255) / 255)
                if let image { Image(nsImage: image).resizable() }
            } else {
                switch theme {
                case .nightAtlas, .relayWorks: AtlasArtwork(system: system, theme: theme)
                case .classicHardware: PixoraTheme.accent(for: system).opacity(0.45)
                case .midnightStealth: PixoraTheme.surfaceCard
                case .translucentRetro:
                    LinearGradient(colors: [PixoraTheme.accent(for: system), PixoraTheme.bezelDark],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                case .minimalistGlass: Color.clear
                }
            }
        }
        .task(id: imageURL) { image = imageURL.flatMap { NSImage(contentsOf: $0) } }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
#endif
