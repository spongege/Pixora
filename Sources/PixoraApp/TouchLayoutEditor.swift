#if os(iOS)
import SwiftUI
import PixoraCore

struct TouchLayoutEditor: View {
    let game: GameEntry
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var landscape = false
    @State private var perGame = false
    @State private var selected: String?
    private var scope: String? { perGame ? game.sha256 : nil }
    private var layout: [String: TouchPlacement] {
        settings.touchLayouts.resolved(system: game.system, game: scope, landscape: landscape)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Apply to", selection: $perGame) {
                        Text(game.system.shortName).tag(false)
                        Text("This Game").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Picker("Orientation", selection: $landscape) {
                        Text("Portrait").tag(false)
                        Text("Landscape").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Text("Drag a control to move it. Select it to adjust its size.").font(.callout)
                    let size = landscape ? CGSize(width: 800, height: 370) : CGSize(width: 390, height: 330)
                    GeometryReader { geo in
                        let scale = min(geo.size.width / size.width, geo.size.height / size.height)
                        let skin = settings.resolvedSkin(for: game.system, display: landscape ? .landscape : .portrait,
                                                         installed: coordinator.customSkins)
                        VirtualHandheldPad(system: game.system, skinTheme: skin.theme, customSkin: skin.custom,
                                           customBackgroundImageURL: skin.custom.flatMap { coordinator.skinManager.backgroundImageURL(for: $0) },
                                           isLandscapeOverlay: landscape, opacity: 1, scale: settings.virtualPadScale,
                                           hapticsEnabled: false, sustainedButtons: [], turboButtons: [],
                                           onStateChanged: { _ in }, onAnalogChanged: { _ in },
                                           placements: layout, editing: true, selected: selected,
                                           select: { selected = $0 }, move: update)
                            .frame(width: size.width, height: size.height)
                            .scaleEffect(scale, anchor: .topLeading)
                    }
                    .aspectRatio(size.width / size.height, contentMode: .fit)
                    .background(Color.black)
                    if let selected {
                        let value = layout[selected] ?? TouchPlacement()
                        Text("Control size · \(Int(value.scale * 100))%").font(.caption)
                        Slider(value: Binding(get: { value.scale }, set: { scale in
                            var resized = value
                            resized.scale = scale
                            update(selected, resized)
                        }), in: 0.65...1.6)
                    }
                    Button("Reset This Layout") {
                        settings.touchLayouts.reset(system: game.system, game: scope, landscape: landscape)
                        selected = nil
                    }
                }
                .padding()
            }
            .navigationTitle("Touch Layout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func update(_ control: String, _ placement: TouchPlacement) {
        settings.touchLayouts.set(placement, control: control, system: game.system, game: scope, landscape: landscape)
    }
}
#endif
