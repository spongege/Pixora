import Foundation
import Metal
import MetalKit
import simd
import PixoraCore
import PixoraEmulation

/// High-performance Metal renderer uploading BGRA8888 emulator framebuffers via unified memory textures.
public final class MetalGameRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let frameExchange: FrameExchange

    private var gameTexture: MTLTexture?
    private var texWidth: Int = 0
    private var texHeight: Int = 0
    private var contentAspectRatio: Double = 4.0 / 3.0
    private var lastFrameSequence: UInt64 = 0

    public var slice: DSScreenSlice = .full {
        didSet {
            if oldValue != slice {
                lastFrameSequence = 0
                sourceHeight = 0
                gameTexture = nil
            }
        }
    }
    private var sourceHeight = 0
    private var sourceRows = 0..<0
    public var videoFilter: VideoFilter = .sharpPixel
    public var aspectMode: AspectMode = .nativeAspect
    public private(set) var lastNDCScale: SIMD2<Float> = SIMD2<Float>(1, 1)

    public init?(device: MTLDevice, frameExchange: FrameExchange) {
        self.device = device
        self.frameExchange = frameExchange

        guard let queue = device.makeCommandQueue() else { return nil }
        self.commandQueue = queue

        do {
            let library = try device.makeLibrary(source: PixoraMetalShaders.source, options: nil)
            guard let vertexFn = library.makeFunction(name: "pixora_vertex"),
                  let fragmentFn = library.makeFunction(name: "pixora_fragment") else {
                return nil
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFn
            desc.fragmentFunction = fragmentFn
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            return nil
        }

        super.init()
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Viewport NDC scale is recomputed dynamically in draw(in:)
    }

    public func draw(in view: MTKView) {
        autoreleasepool {
            // Pull latest framebuffer from emulation thread only when sequence changed
            lastFrameSequence = frameExchange.consumeIfUpdated(lastSequence: lastFrameSequence) { ptr, w, h, aspect in
                guard let rows = self.slice.rows(width: w, height: h) else {
                    self.sourceHeight = 0
                    self.gameTexture = nil
                    return
                }
                self.sourceHeight = h
                self.sourceRows = rows
                self.contentAspectRatio = self.slice == .full && aspect > 0.1 ? aspect : Double(w) / Double(rows.count)
                self.ensureTexture(width: w, height: rows.count)
                guard let tex = self.gameTexture else { return }
                let region = MTLRegionMake2D(0, 0, w, rows.count)
                tex.replace(region: region, mipmapLevel: 0, withBytes: ptr.advanced(by: rows.lowerBound * w), bytesPerRow: w * MemoryLayout<UInt32>.size)
            }

            guard let drawable = view.currentDrawable,
                  let passDesc = view.currentRenderPassDescriptor,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else {
                return
            }

            if let tex = gameTexture, texWidth > 0, texHeight > 0 {
                let drawSize = view.drawableSize
                let ndc = computeNDCScale(drawableSize: drawSize)
                lastNDCScale = ndc
                var uniforms = PixoraShaderUniforms(
                    sourceSize: SIMD2<Float>(Float(texWidth), Float(texHeight)),
                    outputSize: SIMD2<Float>(Float(max(1, drawSize.width)), Float(max(1, drawSize.height))),
                    ndcScale: ndc,
                    filterMode: videoFilter.shaderIndex
                )

                encoder.setRenderPipelineState(pipelineState)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<PixoraShaderUniforms>.stride, index: 0)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PixoraShaderUniforms>.stride, index: 0)
                encoder.setFragmentTexture(tex, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }

            encoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }

    private func ensureTexture(width: Int, height: Int) {
        if gameTexture != nil && texWidth == width && texHeight == height {
            return
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        #if os(macOS)
        desc.storageMode = device.hasUnifiedMemory ? .shared : .managed
        #else
        desc.storageMode = .shared
        #endif
        gameTexture = device.makeTexture(descriptor: desc)
        texWidth = width
        texHeight = height
    }

    /// Converts a top-left normalized view point (0...1, 0...1) into Libretro pointer space (-32767...32767),
    /// accounting for letterboxing/pillarboxing in nativeAspect and integerScale modes.
    public func normalizedPointerState(unitX: Double, unitY: Double, isPressed: Bool) -> TouchPointerState {
        guard isPressed else { return .released }
        let sx = max(0.01, Double(lastNDCScale.x))
        let sy = max(0.01, Double(lastNDCScale.y))
        let gx = ((unitX * 2.0) - 1.0) / sx
        let gy = ((unitY * 2.0) - 1.0) / sy
        guard abs(gx) <= 1.02 && abs(gy) <= 1.02 else { return .released }
        let cx = max(-1.0, min(1.0, gx))
        let cy = max(-1.0, min(1.0, gy))
        if slice != .full {
            guard slice == .bottom, sourceHeight > 0 else { return .released }
            return TouchPointerState(x: Int16(cx * 32767), y: slice.pointerY(unit: (cy + 1) / 2, rows: sourceRows, height: sourceHeight),
                                     isPressed: true)
        }
        return TouchPointerState(x: Int16(cx * 32767.0), y: Int16(cy * 32767.0), isPressed: true)
    }

    private func computeNDCScale(drawableSize: CGSize) -> SIMD2<Float> {
        let dw = max(1.0, Double(drawableSize.width))
        let dh = max(1.0, Double(drawableSize.height))
        let viewAspect = dw / dh

        switch aspectMode {
        case .fillScreen:
            return SIMD2<Float>(1.0, 1.0)

        case .nativeAspect:
            let target = contentAspectRatio
            if viewAspect > target {
                return SIMD2<Float>(Float(target / viewAspect), 1.0)
            } else {
                return SIMD2<Float>(1.0, Float(viewAspect / target))
            }

        case .integerScale:
            let w = Double(max(1, texWidth))
            let h = Double(max(1, texHeight))
            let intFactor = floor(min(dw / w, dh / h))
            if intFactor >= 1.0 {
                return SIMD2<Float>(Float((w * intFactor) / dw), Float((h * intFactor) / dh))
            }
            // Fallback to native aspect if drawable is smaller than native resolution
            let target = contentAspectRatio
            if viewAspect > target {
                return SIMD2<Float>(Float(target / viewAspect), 1.0)
            } else {
                return SIMD2<Float>(1.0, Float(viewAspect / target))
            }
        }
    }
}
