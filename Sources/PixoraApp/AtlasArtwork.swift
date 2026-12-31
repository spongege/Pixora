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

    static func image(for system: ConsoleSystem) -> AtlasImage? {
        let key = system.rawValue as NSString
        if let existing = images.object(forKey: key) { return existing }
        guard let path = AtlasSkin.imageURL(for: system)?.path,
              let image = AtlasImage(contentsOfFile: path) else { return nil }
        images.setObject(image, forKey: key)
        return image
    }
}

struct AtlasArtwork: View {
    let system: ConsoleSystem
    var alignment: Alignment = .center

    var body: some View {
        GeometryReader { geometry in
            if let plate = AtlasImages.image(for: system) {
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
