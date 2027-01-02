import SwiftUI
import UniformTypeIdentifiers
import PixoraCore
import PixoraInput

#if os(macOS)
import AppKit
#endif

/// Interactive Controller Assignment (P1-P4), Hardware Button Remapping, macOS Keyboard Remapping, & Skin Manager.
struct ControlsRemapView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var controllerManager: GameControllerManager

    @State private var skinSystem: ConsoleSystem = .nes
    @State private var inputSystem: ConsoleSystem = .snes
    @State private var inputController: String?
    @State private var capturingKeyboardButton: RetroButton?
    @State private var showSkinImporter: Bool = false

    private var selectedProfile: ControllerButtonMapping {
        controllerManager.profile(system: inputSystem, controller: inputController)
    }

    private func updateProfile(_ edit: (inout ControllerButtonMapping) -> Void) {
        var value = selectedProfile
        edit(&value)
        controllerManager.saveProfile(value, system: inputSystem, controller: inputController)
    }

    var body: some View {
        Form {
            Section("Connected Hardware Controllers (Players 1–4)") {
                if controllerManager.connectedControllers.isEmpty {
                    Label("Connect any PlayStation, Xbox, Nintendo Switch, Backbone, or MFi controller via Bluetooth or USB.", systemImage: "gamecontroller")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controllerManager.connectedControllers) { ctrl in
                        HStack {
                            Image(systemName: "gamecontroller.fill")
                                .foregroundStyle(PixoraTheme.accentMint)
                            VStack(alignment: .leading) {
                                Text(ctrl.name).font(.subheadline.weight(.semibold))
                                Text(ctrl.category).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("Player", selection: Binding(
                                get: { ctrl.playerIndex },
                                set: { controllerManager.assignController(id: ctrl.id, toPlayer: $0) }
                            )) {
                                Text("Player 1").tag(0)
                                Text("Player 2").tag(1)
                                Text("Player 3").tag(2)
                                Text("Player 4").tag(3)
                            }
                            .labelsHidden()
                        }
                    }
                }
            }

            Section("Hardware Controller Button Mapping") {
                Picker("Console", selection: $inputSystem) {
                    ForEach(ConsoleSystem.allCases) { Text($0.shortName).tag($0) }
                }
                Picker("Controller", selection: $inputController) {
                    Text("All Controllers").tag(String?.none)
                    ForEach(controllerManager.connectedControllers) { ctrl in
                        Text("\(ctrl.name) · P\(ctrl.playerIndex + 1)").tag(Optional(ctrl.id))
                    }
                }
                Toggle("Swap Nintendo Face Buttons", isOn: Binding(
                    get: { selectedProfile.swapABXY }, set: { value in updateProfile { $0.swapABXY = value } }
                ))
                ForEach(HardwareButtonSlot.allCases) { slot in
                    Picker(slot.displayName, selection: Binding(
                        get: { selectedProfile.binding(for: slot) },
                        set: { binding in updateProfile { $0.bind(binding, to: slot) } }
                    )) {
                        ForEach(RetroButton.allCases, id: \.rawValue) { button in
                            Text(button.displayLabel).tag(PadBinding.button(button))
                        }
                        ForEach(PadShortcut.allCases, id: \.rawValue) { shortcut in
                            Text(shortcut.title).tag(PadBinding.shortcut(shortcut))
                        }
                    }
                }
                Button("Reset This Profile") {
                    controllerManager.saveProfile(nil, system: inputSystem, controller: inputController)
                }
            }

            #if os(macOS)
            Section("macOS Keyboard Remapping (Click a Button, Then Press Any Key)") {
                if let target = capturingKeyboardButton {
                    HStack {
                        Image(systemName: "keyboard")
                            .foregroundStyle(PixoraTheme.accentAmber)
                        Text("Press any key for \(target.displayLabel)...")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PixoraTheme.accentAmber)
                        Spacer()
                        Button("Cancel") { capturingKeyboardButton = nil }
                    }
                    .background(
                        SingleKeyListenerView { keyCode in
                            var updated = coordinator.keyboardMapping
                            updated.setKeyCode(keyCode, for: target)
                            coordinator.saveKeyboardMapping(updated)
                            capturingKeyboardButton = nil
                        }
                    )
                }

                ForEach(RetroButton.allCases, id: \.rawValue) { btn in
                    Button {
                        capturingKeyboardButton = btn
                    } label: {
                        HStack {
                            Text(btn.displayLabel).foregroundStyle(.primary)
                            Spacer()
                            Text(capturingKeyboardButton == btn
                                 ? "Press Key..."
                                 : KeyboardMapping.label(forKeyCode: coordinator.keyboardMapping.keyCode(for: btn)))
                                .font(.system(.caption, design: .monospaced).weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    (capturingKeyboardButton == btn ? PixoraTheme.accentAmber : PixoraTheme.surfaceCard),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .foregroundStyle(capturingKeyboardButton == btn ? Color.black : Color.white)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Button("Reset Keyboard Defaults") {
                    coordinator.resetKeyboardMapping()
                }
            }
            #endif

            Section("Handheld Skins") {
                Picker("Built-in Skin Style", selection: $settings.controllerSkinTheme) {
                    ForEach(ControllerSkinTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }

                if settings.controllerSkinTheme == .nightAtlas || settings.controllerSkinTheme == .relayWorks {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(ConsoleSystem.allCases) { system in
                                VStack(alignment: .leading, spacing: 4) {
                                    AtlasArtwork(system: system, theme: settings.controllerSkinTheme)
                                        .frame(width: 144, height: 76)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    Text(AtlasSkin.style(for: system, theme: settings.controllerSkinTheme)?.name ?? system.shortName).font(.caption.bold())
                                    Text(system.shortName).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if !coordinator.customSkins.isEmpty {
                    Picker("Custom Imported Skin", selection: $settings.activeCustomSkinID) {
                        Text("None (Use Built-in Theme)").tag(String?.none)
                        ForEach(coordinator.customSkins) { skin in
                            Text(skin.name).tag(Optional(skin.id))
                        }
                    }
                }

                Button {
                    showSkinImporter = true
                } label: {
                    Label("Import Custom Skin (.pxskin / .json)...", systemImage: "paintbrush.pointed")
                }
            }
            Section("Per-Console Skins") {
                Picker("Console", selection: $skinSystem) {
                    ForEach(ConsoleSystem.allCases) { system in
                        Text(system.displayName).tag(system)
                    }
                }
                SkinProfilePickers(system: skinSystem)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Controllers & Skins")
        .fileImporter(
            isPresented: $showSkinImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                coordinator.importCustomSkin(from: url)
            }
        }
    }
}

struct SkinProfilePickers: View {
    let system: ConsoleSystem
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        #if os(iOS)
        picker("Portrait", display: .portrait)
        picker("Landscape", display: .landscape)
        #else
        picker("Window Bezel", display: .desktop)
        #endif
    }

    private func picker(_ label: String, display: SkinDisplay) -> some View {
        let compatible = coordinator.customSkins.filter { $0.systemRawValue == nil || $0.systemRawValue == system.rawValue }
        let selection = Binding<SkinChoice?>(
            get: {
                let choice = settings.skinChoice(for: system, display: display)
                if case .custom(let id) = choice, !compatible.contains(where: { $0.id == id }) { return nil }
                return choice
            },
            set: { settings.setSkinChoice($0, for: system, display: display) }
        )
        return Picker(label, selection: selection) {
            Text("Use Global Skin").tag(SkinChoice?.none)
            ForEach(ControllerSkinTheme.allCases) { theme in
                Text(theme.displayName).tag(Optional(SkinChoice.builtIn(theme)))
            }
            ForEach(compatible) { skin in
                Text(skin.name).tag(Optional(SkinChoice.custom(skin.id)))
            }
        }
        .pickerStyle(.menu)
    }
}

#if os(macOS)
private struct SingleKeyListenerView: NSViewRepresentable {
    let onKeyCode: (UInt16) -> Void

    func makeNSView(context: Context) -> SingleKeyNSView {
        let v = SingleKeyNSView()
        v.onKeyCode = onKeyCode
        DispatchQueue.main.async { v.window?.makeFirstResponder(v) }
        return v
    }

    func updateNSView(_ nsView: SingleKeyNSView, context: Context) {
        nsView.onKeyCode = onKeyCode
        DispatchQueue.main.async { nsView.window?.makeFirstResponder(nsView) }
    }
}

private final class SingleKeyNSView: NSView {
    var onKeyCode: ((UInt16) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        onKeyCode?(event.keyCode)
    }
}
#endif
