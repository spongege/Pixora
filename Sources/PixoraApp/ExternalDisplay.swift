#if os(iOS)
import UIKit
import SwiftUI
import PixoraEmulation
import PixoraRenderAudio

@MainActor
final class ExternalDisplayHub: ObservableObject {
    static let shared = ExternalDisplayHub()
    @Published private(set) var session: EmulationSession?
    private var displays = Set<String>()

    func attach(_ session: EmulationSession) {
        if self.session !== session { self.session = session }
        session.externalDisplayChanged(!displays.isEmpty)
    }

    func connected(_ id: String) {
        displays.insert(id)
        session?.externalDisplayChanged(true)
    }

    func disconnected(_ id: String) {
        displays.remove(id)
        session?.externalDisplayChanged(!displays.isEmpty)
    }
}

@objc(PixoraExternalSceneDelegate)
@MainActor
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let screen = scene as? UIWindowScene else { return }
        let output = UIWindow(windowScene: screen)
        output.rootViewController = UIHostingController(rootView: ExternalScreen(hub: .shared))
        window = output
        output.isHidden = false
        ExternalDisplayHub.shared.connected(session.persistentIdentifier)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        ExternalDisplayHub.shared.disconnected(scene.session.persistentIdentifier)
        window = nil
    }
}

private struct ExternalScreen: View {
    @ObservedObject var hub: ExternalDisplayHub
    var body: some View {
        ZStack {
            Color.black
            if let session = hub.session { DSOutput(session: session) }
        }.ignoresSafeArea()
    }
}

private struct DSOutput: View {
    @ObservedObject var session: EmulationSession
    var body: some View {
        if session.splitsDSDisplay {
            MetalViewportView(frameExchange: session.frameExchange, videoFilter: session.effectiveVideoFilter,
                              aspectMode: .nativeAspect, isPaused: session.state == .paused, slice: .top)
        } else {
            Text("Start a Nintendo DS game on iPhone").foregroundStyle(.white)
        }
    }
}
#endif
