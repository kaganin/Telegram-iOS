import MetalKit
import UIKit

public enum VoiceEmberStyle: Int32, CaseIterable, Equatable {
    case playfulTelegram = 5
    case bottomUpBlaze = 2
    case centerSeam = 0
    case cornerIgnition = 1
    case edgeCollapse = 3
    case flashDetonation = 4

    public var title: String {
        switch self {
        case .playfulTelegram: return "Telegram Fire"
        case .centerSeam: return "Center Seam"
        case .cornerIgnition: return "Corner Burn"
        case .bottomUpBlaze: return "Bottom Blaze"
        case .edgeCollapse: return "Edge Collapse"
        case .flashDetonation: return "Flash Burst"
        }
    }

    public var subtitle: String {
        switch self {
        case .playfulTelegram: return "Playful cel-shaded dancing flames & bouncy droplets (default)"
        case .centerSeam: return "Horizontal center split outward"
        case .cornerIgnition: return "Match-lit bottom-right corner crawl across bubble"
        case .bottomUpBlaze: return "Rising realistic flame tongues from bottom edge"
        case .edgeCollapse: return "Perimeter smoldering ash ring collapsing inward"
        case .flashDetonation: return "Fast radial cinder burst from the play button"
        }
    }
}

public enum VoiceEmberColorMode: Int32, CaseIterable, Equatable {
    case adaptive = 0
    case blueFlame = 1
    case whiteGold = 2
    case classic = 3

    public var title: String {
        switch self {
        case .adaptive: return "Adaptive"
        case .blueFlame: return "Blue Flame"
        case .whiteGold: return "White Gold"
        case .classic: return "Classic"
        }
    }

    public var subtitle: String {
        switch self {
        case .adaptive: return "Matches each bubble's accent color (Telegram Blue / Emerald)"
        case .blueFlame: return "Hot Telegram cobalt-to-cyan flame with ice-white core"
        case .whiteGold: return "Subtle champagne filament with light graphite ash"
        case .classic: return "Traditional orange-red paper burn ember"
        }
    }
}

public enum VoiceEmberOrigin: Int32, CaseIterable, Equatable {
    case circleFireCenter = 6
    case bottomUp = 0
    case bottomLeft = 3
    case bottomRight = 1
    case topLeft = 2
    case topRight = 4

    public var title: String {
        switch self {
        case .circleFireCenter: return "Fire Center"
        case .bottomUp: return "Bottom Up"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        }
    }
}

public struct VoiceEmberParameters: Equatable {
    public var style: VoiceEmberStyle
    public var colorMode: VoiceEmberColorMode
    public var burnOrigin: VoiceEmberOrigin
    public var ignitionDelay: Float
    public var burnDuration: Float
    public var sparkLife: Float
    public var smokeLife: Float
    public var seamWeight: Float
    public var noiseScale: Float
    public var organicAmount: Float
    public var bandWidth: Float
    public var coreWidth: Float
    public var charStrength: Float
    public var glowIntensity: Float
    public var particleCount: Int
    public var riseSpeed: Float
    public var spread: Float
    public var swayAmplitude: Float
    public var sparkSize: Float
    public var smokeSize: Float
    public var smokeOpacity: Float

    public init(
        style: VoiceEmberStyle = .playfulTelegram,
        colorMode: VoiceEmberColorMode = .classic,
        burnOrigin: VoiceEmberOrigin = .bottomUp,
        ignitionDelay: Float = 0.000,
        burnDuration: Float = 0.560,
        sparkLife: Float = 0.450,
        smokeLife: Float = 0.500,
        seamWeight: Float = 0.860,
        noiseScale: Float = 0.080,
        organicAmount: Float = 0.035,
        bandWidth: Float = 0.0240,
        coreWidth: Float = 0.0100,
        charStrength: Float = 0.000,
        glowIntensity: Float = 1.000,
        particleCount: Int = 92,
        riseSpeed: Float = 66.0,
        spread: Float = 24.0,
        swayAmplitude: Float = 10.5,
        sparkSize: Float = 1.95,
        smokeSize: Float = 4.0,
        smokeOpacity: Float = 0.000
    ) {
        self.style = style
        self.colorMode = colorMode
        self.burnOrigin = burnOrigin
        self.ignitionDelay = ignitionDelay
        self.burnDuration = burnDuration
        self.sparkLife = sparkLife
        self.smokeLife = smokeLife
        self.seamWeight = seamWeight
        self.noiseScale = noiseScale
        self.organicAmount = organicAmount
        self.bandWidth = bandWidth
        self.coreWidth = coreWidth
        self.charStrength = charStrength
        self.glowIntensity = glowIntensity
        self.particleCount = particleCount
        self.riseSpeed = riseSpeed
        self.spread = spread
        self.swayAmplitude = swayAmplitude
        self.sparkSize = sparkSize
        self.smokeSize = smokeSize
        self.smokeOpacity = smokeOpacity
    }

    public static func preset(for style: VoiceEmberStyle) -> VoiceEmberParameters {
        switch style {
        case .playfulTelegram:
            return VoiceEmberParameters()
        case .centerSeam:
            return VoiceEmberParameters(
                style: .centerSeam,
                ignitionDelay: 0.10,
                burnDuration: 0.95,
                sparkLife: 0.72,
                smokeLife: 1.05,
                seamWeight: 0.80,
                noiseScale: 0.13,
                organicAmount: 0.14,
                bandWidth: 0.018,
                coreWidth: 0.006,
                charStrength: 0.45,
                glowIntensity: 1.10,
                particleCount: 1200,
                riseSpeed: 48.0,
                spread: 24.0,
                swayAmplitude: 5.0,
                sparkSize: 1.25,
                smokeSize: 11.5,
                smokeOpacity: 0.18
            )
        case .cornerIgnition:
            return VoiceEmberParameters(
                style: .cornerIgnition,
                ignitionDelay: 0.08,
                burnDuration: 1.25,
                sparkLife: 0.85,
                smokeLife: 1.20,
                seamWeight: 0.82,
                noiseScale: 0.12,
                organicAmount: 0.12,
                bandWidth: 0.018,
                coreWidth: 0.006,
                charStrength: 0.52,
                glowIntensity: 1.12,
                particleCount: 1400,
                riseSpeed: 54.0,
                spread: 20.0,
                swayAmplitude: 6.0,
                sparkSize: 1.30,
                smokeSize: 13.0,
                smokeOpacity: 0.20
            )
        case .bottomUpBlaze:
            return VoiceEmberParameters(
                style: .bottomUpBlaze,
                ignitionDelay: 0.000,
                burnDuration: 1.050,
                sparkLife: 0.739,
                smokeLife: 0.837,
                seamWeight: 0.773,
                noiseScale: 0.120,
                organicAmount: 0.198,
                bandWidth: 0.0220,
                coreWidth: 0.0080,
                charStrength: 0.422,
                glowIntensity: 0.978,
                particleCount: 1667,
                riseSpeed: 49.1,
                spread: 28.0,
                swayAmplitude: 10.6,
                sparkSize: 1.20,
                smokeSize: 4.0,
                smokeOpacity: 0.098
            )
        case .edgeCollapse:
            return VoiceEmberParameters(
                style: .edgeCollapse,
                ignitionDelay: 0.08,
                burnDuration: 1.15,
                sparkLife: 0.80,
                smokeLife: 1.25,
                seamWeight: 0.82,
                noiseScale: 0.14,
                organicAmount: 0.12,
                bandWidth: 0.018,
                coreWidth: 0.006,
                charStrength: 0.55,
                glowIntensity: 1.15,
                particleCount: 1500,
                riseSpeed: 34.0,
                spread: 18.0,
                swayAmplitude: 4.0,
                sparkSize: 1.15,
                smokeSize: 13.5,
                smokeOpacity: 0.22
            )
        case .flashDetonation:
            return VoiceEmberParameters(
                style: .flashDetonation,
                ignitionDelay: 0.04,
                burnDuration: 0.65,
                sparkLife: 0.68,
                smokeLife: 0.90,
                seamWeight: 0.84,
                noiseScale: 0.16,
                organicAmount: 0.10,
                bandWidth: 0.024,
                coreWidth: 0.009,
                charStrength: 0.32,
                glowIntensity: 1.30,
                particleCount: 2100,
                riseSpeed: 62.0,
                spread: 54.0,
                swayAmplitude: 5.0,
                sparkSize: 1.55,
                smokeSize: 10.0,
                smokeOpacity: 0.15
            )
        }
    }

    public var totalDuration: Double {
        let burnFinish = Double(self.ignitionDelay) + Double(self.burnDuration) * 0.96
        let particleTail = self.style == .playfulTelegram ? Double(self.sparkLife) : Double(max(self.sparkLife, self.smokeLife))
        return min(6.0, max(0.75, burnFinish + particleTail + 0.09))
    }
}

/// Shared precompiled Metal resources so `VoiceEmberEffectView` never stalls the main thread
/// compiling shaders when a view-once voice message finishes playing.
private final class VoiceEmberMetalContext {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let surfacePipeline: MTLRenderPipelineState
    let sparkPipeline: MTLRenderPipelineState

    private static let lock = NSLock()
    private static var cached: VoiceEmberMetalContext?
    private static var didAttemptBuild = false

    static func getOrBuild() -> VoiceEmberMetalContext? {
        self.lock.lock()
        if let existing = self.cached {
            self.lock.unlock()
            return existing
        }
        if self.didAttemptBuild {
            self.lock.unlock()
            return nil
        }
        self.lock.unlock()

        let built = VoiceEmberMetalContext()

        self.lock.lock()
        if let existing = self.cached {
            self.lock.unlock()
            return existing
        }
        self.cached = built
        self.didAttemptBuild = true
        self.lock.unlock()
        return built
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = metalLibrary(device: device) else {
            return nil
        }
        func pipeline(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let surface = pipeline("voiceEmberVertex", "voiceEmberFragment"),
              let sparks = pipeline("voiceEmberSparkVertex", "voiceEmberSparkFragment") else {
            return nil
        }
        self.device = device
        self.queue = queue
        self.surfacePipeline = surface
        self.sparkPipeline = sparks
    }
}

/// A transient, noninteractive snapshot effect. It never owns media or deletion state.
public final class VoiceEmberEffectView: MTKView, MTKViewDelegate {
    #if DEBUG
    public static var debugParameters: VoiceEmberParameters?
    #endif

    private static var sharedHaptic: UIImpactFeedbackGenerator?

    /// Precompiles Metal pipelines off the main thread and warms haptics while audio plays.
    public static func prewarm() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = VoiceEmberMetalContext.getOrBuild()
        }
        if Thread.isMainThread {
            let generator = self.sharedHaptic ?? UIImpactFeedbackGenerator(style: .soft)
            self.sharedHaptic = generator
            generator.prepare()
        } else {
            DispatchQueue.main.async {
                let generator = self.sharedHaptic ?? UIImpactFeedbackGenerator(style: .soft)
                self.sharedHaptic = generator
                generator.prepare()
            }
        }
    }

    private static func makeSnapshotTexture(device: MTLDevice, cgImage: CGImage) -> MTLTexture? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            return nil
        }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: bytes,
            bytesPerRow: bytesPerRow
        )
        return texture
    }

    private struct Frame {
        var viewport: SIMD2<Float>
        var origin: SIMD2<Float>
        var size: SIMD2<Float>
        var elapsed: Float
        var dark: Float
        var style: Int32
        var colorMode: Int32
        var ignitionDelay: Float
        var burnDuration: Float
        var sparkLife: Float
        var smokeLife: Float
        var seamWeight: Float
        var noiseScale: Float
        var organicAmount: Float
        var bandWidth: Float
        var coreWidth: Float
        var charStrength: Float
        var glowIntensity: Float
        var riseSpeed: Float
        var spread: Float
        var swayAmplitude: Float
        var sparkSize: Float
        var smokeSize: Float
        var smokeOpacity: Float
        var accentR: Float
        var accentG: Float
        var accentB: Float
        var burnOrigin: Int32
    }

    private let queue: MTLCommandQueue
    private let surfacePipeline: MTLRenderPipelineState
    private let sparkPipeline: MTLRenderPipelineState
    private var snapshot: MTLTexture?
    private let itemFrame: CGRect
    private let darkOverride: Bool?
    private let accentRGB: (Float, Float, Float)
    private let parameters: VoiceEmberParameters
    private var startedAt: CFTimeInterval?
    private var cleanup: DispatchWorkItem?
    private var initialSnapshotView: UIImageView?
    private var hasPresentedFirstFrame = false
    private let ignitionHaptic: UIImpactFeedbackGenerator

    private static func resolveAccentRGB(_ color: UIColor?) -> (Float, Float, Float) {
        let fallback: (Float, Float, Float) = (0.04, 0.48, 1.0)
        guard let color else { return fallback }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return (Float(max(0, min(1, r))), Float(max(0, min(1, g))), Float(max(0, min(1, b))))
        }
        return fallback
    }

    public init?(
        frame: CGRect,
        itemFrame: CGRect,
        image: UIImage,
        isDark: Bool? = nil,
        accentColor: UIColor? = nil,
        parameters: VoiceEmberParameters? = nil
    ) {
        guard !UIAccessibility.isReduceMotionEnabled,
              frame.width > 0, frame.height > 0,
              itemFrame.width > 0, itemFrame.height > 0,
              let cgImage = image.cgImage,
              let metal = VoiceEmberMetalContext.getOrBuild(),
              let texture = Self.makeSnapshotTexture(device: metal.device, cgImage: cgImage) else {
            return nil
        }
        #if DEBUG
        let resolvedParameters = parameters ?? Self.debugParameters ?? VoiceEmberParameters()
        #else
        let resolvedParameters = parameters ?? VoiceEmberParameters()
        #endif
        self.queue = metal.queue
        self.surfacePipeline = metal.surfacePipeline
        self.sparkPipeline = metal.sparkPipeline
        self.snapshot = texture
        self.itemFrame = itemFrame
        self.darkOverride = isDark
        self.accentRGB = Self.resolveAccentRGB(accentColor)
        self.parameters = resolvedParameters
        let haptic = Self.sharedHaptic ?? UIImpactFeedbackGenerator(style: .soft)
        Self.sharedHaptic = haptic
        self.ignitionHaptic = haptic
        super.init(frame: frame, device: metal.device)
        self.isOpaque = false
        self.backgroundColor = .clear
        self.clearColor = MTLClearColorMake(0, 0, 0, 0)
        self.colorPixelFormat = .bgra8Unorm
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.preferredFramesPerSecond = max(60, UIScreen.main.maximumFramesPerSecond)
        self.isPaused = true
        self.delegate = self
        // Safety fallback only if synchronous Frame 0 draw has no drawable yet.
        let initialSnapshotView = UIImageView(image: image)
        initialSnapshotView.frame = itemFrame
        self.addSubview(initialSnapshotView)
        self.initialSnapshotView = initialSnapshotView
    }

    required public init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window = self.window else {
            self.finish()
            return
        }
        guard self.startedAt == nil else { return }
        let fps = max(60, window.screen.maximumFramesPerSecond)
        self.preferredFramesPerSecond = fps
        // Seed 1 frame into the ease-out curve so Frame 0 immediately blooms with zero dead beat.
        self.startedAt = CACurrentMediaTime() - (1.0 / Double(fps))
        self.ignitionHaptic.impactOccurred(intensity: 0.75)
        self.isPaused = false
        // Synchronously encode Frame 0 on this CoreAnimation commit so ignition starts immediately.
        self.draw()
        // Bound the snapshot lifetime even if Metal stops producing drawables.
        let cleanup = DispatchWorkItem { [weak self] in self?.finish() }
        self.cleanup = cleanup
        DispatchQueue.main.asyncAfter(deadline: .now() + self.parameters.totalDuration + 0.12, execute: cleanup)
    }

    private func finish() {
        self.isPaused = true
        self.delegate = nil
        self.snapshot = nil
        self.initialSnapshotView?.removeFromSuperview()
        self.initialSnapshotView = nil
        self.cleanup?.cancel()
        self.cleanup = nil
        if self.superview != nil { self.removeFromSuperview() }
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        guard let startedAt = self.startedAt else { return }
        let elapsed = CACurrentMediaTime() - startedAt
        if elapsed >= self.parameters.totalDuration {
            self.finish()
            return
        }
        guard self.bounds.width > 0, self.bounds.height > 0,
              let snapshot = self.snapshot,
              let drawable = self.currentDrawable,
              let pass = self.currentRenderPassDescriptor,
              let command = self.queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        let p = self.parameters
        var frame = Frame(
            viewport: SIMD2(Float(self.bounds.width), Float(self.bounds.height)),
            origin: SIMD2(Float(self.itemFrame.minX), Float(self.itemFrame.minY)),
            size: SIMD2(Float(self.itemFrame.width), Float(self.itemFrame.height)),
            elapsed: Float(elapsed),
            dark: (self.darkOverride ?? (self.traitCollection.userInterfaceStyle == .dark)) ? 1 : 0,
            style: p.style.rawValue,
            colorMode: p.colorMode.rawValue,
            ignitionDelay: p.ignitionDelay,
            burnDuration: p.burnDuration,
            sparkLife: p.sparkLife,
            smokeLife: p.smokeLife,
            seamWeight: p.seamWeight,
            noiseScale: p.noiseScale,
            organicAmount: p.organicAmount,
            bandWidth: p.bandWidth,
            coreWidth: p.coreWidth,
            charStrength: p.charStrength,
            glowIntensity: p.glowIntensity,
            riseSpeed: p.riseSpeed,
            spread: p.spread,
            swayAmplitude: p.swayAmplitude,
            sparkSize: p.sparkSize,
            smokeSize: p.smokeSize,
            smokeOpacity: p.smokeOpacity,
            accentR: self.accentRGB.0,
            accentG: self.accentRGB.1,
            accentB: self.accentRGB.2,
            burnOrigin: p.burnOrigin.rawValue
        )
        let particleCount = max(1, min(3000, p.particleCount))
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        encoder.setVertexTexture(snapshot, index: 0)
        encoder.setFragmentTexture(snapshot, index: 0)
        encoder.setRenderPipelineState(self.surfacePipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.setRenderPipelineState(self.sparkPipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: particleCount)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
        if !self.hasPresentedFirstFrame {
            self.hasPresentedFirstFrame = true
            self.initialSnapshotView?.removeFromSuperview()
            self.initialSnapshotView = nil
        }
    }
}
