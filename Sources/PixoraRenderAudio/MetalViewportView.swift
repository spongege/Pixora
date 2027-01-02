import SwiftUI
import MetalKit
import PixoraCore
import PixoraEmulation

#if os(macOS)
import AppKit

/// Interactive MTKView subclass forwarding mouse click/drag events for Nintendo DS touch screens.
final class InteractiveMacMTKView: MTKView {
    var pointerHandler: ((TouchPointerState) -> Void)?
    weak var gameRenderer: MetalGameRenderer?

    private func emitPointer(event: NSEvent, pressed: Bool) {
        guard let handler = pointerHandler, let renderer = gameRenderer, bounds.width > 0, bounds.height > 0 else { return }
        if !pressed {
            handler(.released)
            return
        }
        let loc = convert(event.locationInWindow, from: nil)
        let ux = Double(loc.x / bounds.width)
        let uy = Double(1.0 - (loc.y / bounds.height)) // Flip AppKit bottom-left origin to top-left
        handler(renderer.normalizedPointerState(unitX: ux, unitY: uy, isPressed: true))
    }

    override func mouseDown(with event: NSEvent) {
        emitPointer(event: event, pressed: true)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        emitPointer(event: event, pressed: true)
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        emitPointer(event: event, pressed: false)
        super.mouseUp(with: event)
    }
}

public struct MetalViewportView: NSViewRepresentable {
    public let frameExchange: FrameExchange
    public let videoFilter: VideoFilter
    public let aspectMode: AspectMode
    public let isPaused: Bool
    public let onPointerChanged: ((TouchPointerState) -> Void)?

    public init(
        frameExchange: FrameExchange,
        videoFilter: VideoFilter,
        aspectMode: AspectMode,
        isPaused: Bool = false,
        onPointerChanged: ((TouchPointerState) -> Void)? = nil
    ) {
        self.frameExchange = frameExchange
        self.videoFilter = videoFilter
        self.aspectMode = aspectMode
        self.isPaused = isPaused
        self.onPointerChanged = onPointerChanged
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> MTKView {
        let view = InteractiveMacMTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1.0)
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = isPaused
        view.framebufferOnly = true
        view.pointerHandler = onPointerChanged

        if let device = view.device,
           let renderer = MetalGameRenderer(device: device, frameExchange: frameExchange) {
            renderer.videoFilter = videoFilter
            renderer.aspectMode = aspectMode
            context.coordinator.renderer = renderer
            view.gameRenderer = renderer
            view.delegate = renderer
        }
        return view
    }

    public func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.renderer?.videoFilter = videoFilter
        context.coordinator.renderer?.aspectMode = aspectMode
        view.isPaused = isPaused
        if let interactive = view as? InteractiveMacMTKView {
            interactive.pointerHandler = onPointerChanged
        }
    }

    public final class Coordinator {
        var renderer: MetalGameRenderer?
    }
}

#else
import UIKit

/// Interactive MTKView subclass forwarding direct finger touch/drag events for Nintendo DS touch screens.
final class InteractiveIOSMTKView: MTKView {
    var pointerHandler: ((TouchPointerState) -> Void)?
    weak var gameRenderer: MetalGameRenderer?

    private func emitTouch(_ touch: UITouch?, pressed: Bool) {
        guard let handler = pointerHandler, let renderer = gameRenderer, bounds.width > 0, bounds.height > 0 else { return }
        guard pressed, let touch else {
            handler(.released)
            return
        }
        let loc = touch.location(in: self)
        let ux = Double(loc.x / bounds.width)
        let uy = Double(loc.y / bounds.height)
        handler(renderer.normalizedPointerState(unitX: ux, unitY: uy, isPressed: true))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(touches.first, pressed: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(touches.first, pressed: true)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(nil, pressed: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(nil, pressed: false)
    }
}

public struct MetalViewportView: UIViewRepresentable {
    public let frameExchange: FrameExchange
    public let videoFilter: VideoFilter
    public let aspectMode: AspectMode
    public let slice: DSScreenSlice
    public let isPaused: Bool
    public let onPointerChanged: ((TouchPointerState) -> Void)?

    public init(
        frameExchange: FrameExchange,
        videoFilter: VideoFilter,
        aspectMode: AspectMode,
        isPaused: Bool = false,
        slice: DSScreenSlice = .full,
        onPointerChanged: ((TouchPointerState) -> Void)? = nil
    ) {
        self.frameExchange = frameExchange
        self.videoFilter = videoFilter
        self.aspectMode = aspectMode
        self.slice = slice
        self.isPaused = isPaused
        self.onPointerChanged = onPointerChanged
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIView(context: Context) -> MTKView {
        let view = InteractiveIOSMTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1.0)
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = isPaused
        view.framebufferOnly = true
        view.isOpaque = true
        view.isUserInteractionEnabled = (onPointerChanged != nil)
        view.pointerHandler = onPointerChanged

        if let device = view.device,
           let renderer = MetalGameRenderer(device: device, frameExchange: frameExchange) {
            renderer.slice = slice
            renderer.videoFilter = videoFilter
            renderer.aspectMode = aspectMode
            context.coordinator.renderer = renderer
            view.gameRenderer = renderer
            view.delegate = renderer
        }
        return view
    }

    public func updateUIView(_ view: MTKView, context: Context) {
        let sliceChanged = context.coordinator.renderer?.slice != slice
        context.coordinator.renderer?.slice = slice
        context.coordinator.renderer?.videoFilter = videoFilter
        context.coordinator.renderer?.aspectMode = aspectMode
        view.isPaused = isPaused
        if isPaused && sliceChanged { view.draw() }
        view.isUserInteractionEnabled = (onPointerChanged != nil)
        if let interactive = view as? InteractiveIOSMTKView {
            interactive.pointerHandler = onPointerChanged
        }
    }

    public final class Coordinator {
        var renderer: MetalGameRenderer?
    }
}
#endif
