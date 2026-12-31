import SwiftUI
import MetalKit
import PixoraCore
import PixoraEmulation

#if os(macOS)
import AppKit

public struct MetalViewportView: NSViewRepresentable {
    public let frameExchange: FrameExchange
    public let videoFilter: VideoFilter
    public let aspectMode: AspectMode
    public let isPaused: Bool

    public init(
        frameExchange: FrameExchange,
        videoFilter: VideoFilter,
        aspectMode: AspectMode,
        isPaused: Bool = false
    ) {
        self.frameExchange = frameExchange
        self.videoFilter = videoFilter
        self.aspectMode = aspectMode
        self.isPaused = isPaused
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1.0)
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = isPaused
        view.framebufferOnly = true

        if let device = view.device,
           let renderer = MetalGameRenderer(device: device, frameExchange: frameExchange) {
            renderer.videoFilter = videoFilter
            renderer.aspectMode = aspectMode
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    public func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.renderer?.videoFilter = videoFilter
        context.coordinator.renderer?.aspectMode = aspectMode
        view.isPaused = isPaused
    }

    public final class Coordinator {
        var renderer: MetalGameRenderer?
    }
}

#else
import UIKit

public struct MetalViewportView: UIViewRepresentable {
    public let frameExchange: FrameExchange
    public let videoFilter: VideoFilter
    public let aspectMode: AspectMode
    public let isPaused: Bool

    public init(
        frameExchange: FrameExchange,
        videoFilter: VideoFilter,
        aspectMode: AspectMode,
        isPaused: Bool = false
    ) {
        self.frameExchange = frameExchange
        self.videoFilter = videoFilter
        self.aspectMode = aspectMode
        self.isPaused = isPaused
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1.0)
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = isPaused
        view.framebufferOnly = true
        view.isOpaque = true

        if let device = view.device,
           let renderer = MetalGameRenderer(device: device, frameExchange: frameExchange) {
            renderer.videoFilter = videoFilter
            renderer.aspectMode = aspectMode
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    public func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.renderer?.videoFilter = videoFilter
        context.coordinator.renderer?.aspectMode = aspectMode
        view.isPaused = isPaused
    }

    public final class Coordinator {
        var renderer: MetalGameRenderer?
    }
}
#endif
