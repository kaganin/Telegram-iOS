import Foundation
import UIKit
import ComponentFlow
import Display
import ShimmerEffect
import UniversalMediaPlayer
import SwiftSignalKit

public final class AudioWaveformComponent: Component {
    public enum Style {
        case bottom
        case middle
    }
    
    public let backgroundColor: UIColor
    public let foregroundColor: UIColor
    public let shimmerColor: UIColor?
    public let style: Style
    public let samples: Data
    public let peak: Int32
    public let status: Signal<MediaPlayerStatus, NoError>
    public let isViewOnceMessage: Bool
    public let seek: ((Double) -> Void)?
    public let updateIsSeeking: ((Bool) -> Void)?
    
    public init(
        backgroundColor: UIColor,
        foregroundColor: UIColor,
        shimmerColor: UIColor?,
        style: Style,
        samples: Data,
        peak: Int32,
        status: Signal<MediaPlayerStatus, NoError>,
        isViewOnceMessage: Bool,
        seek: ((Double) -> Void)?,
        updateIsSeeking: ((Bool) -> Void)?
    ) {
        self.backgroundColor = backgroundColor
        self.foregroundColor = foregroundColor
        self.shimmerColor = shimmerColor
        self.style = style
        self.samples = samples
        self.peak = peak
        self.status = status
        self.isViewOnceMessage = isViewOnceMessage
        self.seek = seek
        self.updateIsSeeking = updateIsSeeking
    }
    
    public static func ==(lhs: AudioWaveformComponent, rhs: AudioWaveformComponent) -> Bool {
        if lhs.backgroundColor !== rhs.backgroundColor {
            return false
        }
        if lhs.foregroundColor != rhs.foregroundColor {
            return false
        }
        if lhs.shimmerColor != rhs.shimmerColor {
            return false
        }
        if lhs.style != rhs.style {
            return false
        }
        if lhs.samples != rhs.samples {
            return false
        }
        if lhs.peak != rhs.peak {
            return false
        }
        if lhs.isViewOnceMessage != rhs.isViewOnceMessage {
            return false
        }
        return true
    }
    
    public final class View: UIView, UIGestureRecognizerDelegate {
        private struct ShimmerParams: Equatable {
            var backgroundColor: UIColor
            var foregroundColor: UIColor
        }
        
        public final class CloneLayer: SimpleLayer {
        }
        
        private final class LayerImpl: SimpleLayer {
            private var shimmerNode: ShimmerEffectNode?
            private var shimmerMask: SimpleLayer?
            
            var shimmerParams: ShimmerParams? {
                didSet {
                    if (self.shimmerParams != nil) != (oldValue != nil) {
                        if self.shimmerParams != nil {
                            if self.shimmerNode == nil {
                                let shimmerNode = ShimmerEffectNode()
                                shimmerNode.isUserInteractionEnabled = false
                                self.shimmerNode = shimmerNode
                                self.addSublayer(shimmerNode.layer)
                                
                                let shimmerMask = SimpleLayer()
                                shimmerNode.layer.mask = shimmerMask
                                shimmerMask.contents = self.contents
                                shimmerMask.frame = self.bounds
                                self.shimmerMask = shimmerMask
                            }
                            
                            self.updateShimmer()
                        } else {
                            if let shimmerNode = self.shimmerNode {
                                self.shimmerNode = nil
                                shimmerNode.layer.removeFromSuperlayer()
                                
                                self.shimmerMask = nil
                            }
                        }
                    }
                }
            }
            
            private func updateShimmer() {
                guard let shimmerNode = self.shimmerNode, !self.bounds.width.isZero, let shimmerParams = self.shimmerParams else {
                    return
                }
                
                shimmerNode.frame = self.bounds
                shimmerNode.updateAbsoluteRect(self.bounds, within: CGSize(width: self.bounds.size.width + 60.0, height: self.bounds.size.height + 4.0))

                var shapes: [ShimmerEffectNode.Shape] = []
                shapes.append(.rect(rect: CGRect(origin: CGPoint(), size: self.bounds.size)))
                shimmerNode.update(
                    backgroundColor: .clear,
                    foregroundColor: shimmerParams.backgroundColor,
                    shimmeringColor: shimmerParams.foregroundColor,
                    shapes: shapes,
                    horizontal: true,
                    effectSize: 60.0,
                    globalTimeOffset: false,
                    duration: 0.7,
                    size: self.bounds.size
                )
            }
            
            override func display() {
                if self.bounds.size.width.isZero {
                    return
                }
                
                UIGraphicsBeginImageContextWithOptions(self.bounds.size, false, 0.0)
                if let view = self.delegate as? View {
                    view.draw(CGRect(origin: CGPoint(), size: self.bounds.size))
                }
                let image = UIGraphicsGetImageFromCurrentImageContext()
                UIGraphicsEndImageContext()
                
                if let image = image {
                    let previousContents = self.contents
                    
                    self.contents = image.cgImage
                    
                    if let shimmerMask = self.shimmerMask {
                        shimmerMask.contents = image.cgImage
                        shimmerMask.frame = self.bounds
                        
                        self.updateShimmer()
                    }
                    
                    if let previousContents = previousContents, CFGetTypeID(previousContents as CFTypeRef) == CGImage.typeID, (previousContents as! CGImage).width != Int(image.size.width * image.scale), let contents = self.contents {
                        self.animate(from: previousContents as AnyObject, to: contents as AnyObject, keyPath: "contents", timingFunction: CAMediaTimingFunctionName.linear.rawValue, duration: 0.15)
                    }
                }
            }
            
            weak var cloneLayer: CloneLayer? {
                didSet {
                    if let cloneLayer = self.cloneLayer {
                        cloneLayer.contents = self.contents
                    }
                }
            }
            
            override public var contents: Any? {
                didSet {
                    if let cloneLayer = self.cloneLayer {
                        cloneLayer.contents = self.contents
                    }
                }
            }
        }
        
        override public static var layerClass: AnyClass {
            return LayerImpl.self
        }
        
        private var panRecognizer: UIPanGestureRecognizer?
        
        private var endScrubbing: ((Bool) -> Void)?
        private var updateScrubbing: ((CGFloat, Double) -> Void)?
        private var updateMultiplier: ((Double) -> Void)?
        
        private var verticalPanEnabled = false
        
        private var scrubbingMultiplier: Double = 1.0
        private var scrubbingStartLocation: CGPoint?
        
        private var component: AudioWaveformComponent?
        private var validSize: CGSize?
        
        private var playbackStatus: MediaPlayerStatus?
        private var scrubbingBeginTimestamp: Double?
        private var scrubbingTimestampValue: Double?
        private var isAwaitingScrubbingApplication: Bool = false
        private var statusDisposable: Disposable?
        private var playbackStatusAnimator: ConstantDisplayLinkAnimator?
        
        private var sparksView: SparksView?
        private static let viewOnceLTRMode: Int = {
            if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ember-wave-ltr=") }),
               let val = Int(arg.replacingOccurrences(of: "--ember-wave-ltr=", with: "")) {
                return val
            }
            return 0
        }()

        private var progress: CGFloat = 0.0
        private var remainingTime: Double = .greatestFiniteMagnitude
        private var elapsedPlaybackTime: Double = 0.0
        private var lastHeight: CGFloat = 0.0
        
        private var revealProgress: CGFloat = 1.0
        private var animator: DisplayLinkAnimator?
        
        public var enableScrubbing: Bool = false {
            didSet {
                if self.enableScrubbing != oldValue {
                    self.disablesInteractiveTransitionGestureRecognizer = self.enableScrubbing
                    self.panRecognizer?.isEnabled = self.enableScrubbing
                }
            }
        }
        
        override init(frame: CGRect) {
            super.init(frame: frame)
            
            self.backgroundColor = nil
            self.isOpaque = false
            
            (self.layer as! LayerImpl).didEnterHierarchy = { [weak self] in
                self?.updatePlaybackAnimation()
            }
            (self.layer as! LayerImpl).didExitHierarchy = { [weak self] in
                self?.updatePlaybackAnimation()
            }
            
            let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(self.panGesture(_:)))
            panRecognizer.delegate = self
            self.addGestureRecognizer(panRecognizer)
            self.panRecognizer = panRecognizer
        }
        
        required public init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        
        deinit {
            self.statusDisposable?.dispose()
        }
        
        public var cloneLayer: CloneLayer? {
            didSet {
                (self.layer as! LayerImpl).cloneLayer = self.cloneLayer
            }
        }
        
        @objc private func panGesture(_ recognizer: UIPanGestureRecognizer) {
            var location = recognizer.location(in: self)
            location.x -= self.bounds.minX
            switch recognizer.state {
            case .began:
                self.scrubbingStartLocation = location
                self.beginScrubbing()
            case .changed:
                if let scrubbingStartLocation = self.scrubbingStartLocation {
                    let delta = location.x - scrubbingStartLocation.x
                    var multiplier: Double = 1.0
                    var skipUpdate = false
                    if self.verticalPanEnabled, location.y > scrubbingStartLocation.y {
                        let verticalDelta = abs(location.y - scrubbingStartLocation.y)
                        if verticalDelta > 150.0 {
                            multiplier = 0.01
                        } else if verticalDelta > 100.0 {
                            multiplier = 0.25
                        } else if verticalDelta > 50.0 {
                            multiplier = 0.5
                        }
                        if multiplier != self.scrubbingMultiplier {
                            skipUpdate = true
                            self.scrubbingMultiplier = multiplier
                            self.scrubbingStartLocation = CGPoint(x: location.x, y: scrubbingStartLocation.y)
                            self.updateMultiplier?(multiplier)
                        }
                    }
                    if !skipUpdate {
                        self.updateScrubbing(addedFraction: delta / self.bounds.size.width, multiplier: multiplier)
                    }
                }
            case .ended, .cancelled:
                if let scrubbingStartLocation = self.scrubbingStartLocation {
                    self.scrubbingStartLocation = nil
                    let delta = location.x - scrubbingStartLocation.x
                    self.updateScrubbing?(delta / self.bounds.size.width, self.scrubbingMultiplier)
                    self.endScrubbing(apply: recognizer.state == .ended)
                    //self.highlighted?(false)
                    self.scrubbingMultiplier = 1.0
                }
            default:
                break
            }
        }
        
        private func beginScrubbing() {
            if let statusValue = self.playbackStatus, statusValue.duration > 0.0 {
                self.scrubbingBeginTimestamp = statusValue.timestamp
                self.scrubbingTimestampValue = statusValue.timestamp
                self.component?.updateIsSeeking?(true)
                self.setNeedsDisplay()
            }
        }
        
        private func endScrubbing(apply: Bool) {
            self.scrubbingBeginTimestamp = nil
            let scrubbingTimestampValue = self.scrubbingTimestampValue
            
            self.isAwaitingScrubbingApplication = true
            DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + 0.2, execute: { [weak self] in
                guard let strongSelf = self, strongSelf.isAwaitingScrubbingApplication else {
                    return
                }
                strongSelf.isAwaitingScrubbingApplication = false
                strongSelf.scrubbingTimestampValue = nil
                strongSelf.setNeedsDisplay()
            })
            
            if let scrubbingTimestampValue = scrubbingTimestampValue, apply {
                self.component?.seek?(scrubbingTimestampValue)
                self.component?.updateIsSeeking?(false)
            }
        }
        
        private func updateScrubbing(addedFraction: CGFloat, multiplier: Double) {
            if let statusValue = self.playbackStatus, let scrubbingBeginTimestamp = self.scrubbingBeginTimestamp, Double(0.0).isLess(than: statusValue.duration) {
                self.scrubbingTimestampValue = scrubbingBeginTimestamp + (statusValue.duration * Double(addedFraction)) * multiplier
                self.setNeedsDisplay()
            }
        }
        
        public func animateIn() {
            if self.animator == nil {
                self.revealProgress = 0.0
                self.setNeedsDisplay()
                
                DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + 0.08, execute: { [weak self] in
                    guard let self else {
                        return
                    }

                    self.animator = DisplayLinkAnimator(duration: 0.8, from: 0.0, to: 1.0, update: { [weak self] progress in
                        guard let strongSelf = self else {
                            return
                        }
                        strongSelf.revealProgress = progress
                        strongSelf.setNeedsDisplay()
                    }, completion: { [weak self] in
                        guard let strongSelf = self else {
                            return
                        }
                        strongSelf.animator?.invalidate()
                        strongSelf.animator = nil
                    })
                })
            }
        }
        
        func update(component: AudioWaveformComponent, availableSize: CGSize, transition: ComponentTransition) -> CGSize {
            let size = CGSize(width: availableSize.width, height: availableSize.height)
            
            if self.validSize != size || self.component != component {
                self.setNeedsDisplay()
            }
            
            (self.layer as! LayerImpl).shimmerParams = component.shimmerColor.flatMap { shimmerColor in
                return ShimmerParams(
                    backgroundColor: component.backgroundColor,
                    foregroundColor: shimmerColor
                )
            }
            
            self.component = component
            self.validSize = size
            
            if self.statusDisposable == nil {
                self.statusDisposable = (component.status
                |> deliverOnMainQueue).start(next: { [weak self] value in
                    guard let strongSelf = self else {
                        return
                    }
                    
                    if strongSelf.isAwaitingScrubbingApplication, value.duration > 0.0, let scrubbingTimestampValue = strongSelf.scrubbingTimestampValue, abs(value.timestamp - scrubbingTimestampValue) <= value.duration * 0.01 {
                        strongSelf.isAwaitingScrubbingApplication = false
                        strongSelf.scrubbingTimestampValue = nil
                    }
                    
                    if strongSelf.playbackStatus != value {
                        strongSelf.playbackStatus = value
                        strongSelf.setNeedsDisplay()
                        strongSelf.updatePlaybackAnimation()
                    }
                })
            }
            
            if component.isViewOnceMessage {
                let sparksView: SparksView
                if let current = self.sparksView {
                    sparksView = current
                } else {
                    sparksView = SparksView()
                    sparksView.isUserInteractionEnabled = false
                    sparksView.clipsToBounds = false
                    self.addSubview(sparksView)
                    self.sparksView = sparksView
                }
                sparksView.frame = CGRect(x: -18.0, y: -32.0, width: size.width + 36.0, height: size.height + 44.0)
            } else if let sparksView = self.sparksView {
                self.sparksView = nil
                sparksView.removeFromSuperview()
            }
            
            return size
        }
        
        private func updatePlaybackAnimation() {
            var needsAnimation = false
            if let playbackStatus = self.playbackStatus {
                switch playbackStatus.status {
                case .playing:
                    needsAnimation = true
                default:
                    needsAnimation = false
                }
            }
            
            if needsAnimation != (self.playbackStatusAnimator != nil) {
                if needsAnimation {
                    self.playbackStatusAnimator = ConstantDisplayLinkAnimator(update: { [weak self] in
                        if let self, let component = self.component, let sparksView = self.sparksView {
                            let tipX = 18.0 + self.bounds.width * self.progress
                            let baseY: CGFloat
                            switch component.style {
                            case .bottom:
                                baseY = 32.0 + self.bounds.height
                            case .middle:
                                baseY = 32.0 + self.bounds.height * 0.5 + max(self.lastHeight, 4.0) * 0.5
                            }
                            let ltrMode = Self.viewOnceLTRMode
                            let isLTR = component.isViewOnceMessage && ltrMode > 0
                            let canSpawn = !(self.elapsedPlaybackTime > 0.25 && self.remainingTime < 0.18) && (!isLTR || self.elapsedPlaybackTime > 0.0001)
                            sparksView.update(position: CGPoint(x: tipX, y: baseY), sampleHeight: self.lastHeight, color: component.foregroundColor, allowSpawning: canSpawn, trailLeft: isLTR)
                            if self.elapsedPlaybackTime > 0.25 && self.remainingTime < 0.14 {
                                let tailAlpha = CGFloat(max(0.0, min(1.0, (self.remainingTime - 0.04) / 0.10)))
                                sparksView.alpha = tailAlpha
                                if tailAlpha <= 0.001 {
                                    sparksView.clearImmediately()
                                }
                            }
                        }
                        self?.setNeedsDisplay()
                    })
                    self.playbackStatusAnimator?.isPaused = false
                    
                    if let sparksView = self.sparksView {
                        sparksView.isHidden = false
                        sparksView.alpha = 1.0
                        sparksView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.2)
                    }
                } else {
                    self.playbackStatusAnimator?.invalidate()
                    self.playbackStatusAnimator = nil
                    
                    if let sparksView = self.sparksView {
                        let isLTR = Self.viewOnceLTRMode > 0
                        let finishedViewOnce = self.component?.isViewOnceMessage == true && (isLTR ? self.progress >= 0.95 : self.progress <= 0.05)
                        if finishedViewOnce {
                            sparksView.clearImmediately()
                        } else {
                            sparksView.alpha = 0.0
                            sparksView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.2)
                        }
                    }
                }
            }
        }
    
        override public func draw(_ rect: CGRect) {
            guard let component = self.component else {
                return
            }
            guard let context = UIGraphicsGetCurrentContext() else {
                return
            }
            
            let timestampAndDuration: (timestamp: Double, duration: Double)?
            var isPlaying = false
            if let statusValue = self.playbackStatus, Double(0.0).isLess(than: statusValue.duration) {
                switch statusValue.status {
                case .playing:
                    isPlaying = true
                default:
                    break
                }
                
                if let scrubbingTimestampValue = self.scrubbingTimestampValue {
                    timestampAndDuration = (max(0.0, min(scrubbingTimestampValue, statusValue.duration)), statusValue.duration)
                } else {
                    timestampAndDuration = (statusValue.timestamp, statusValue.duration)
                }
            } else {
                timestampAndDuration = nil
            }
            
            var playbackProgress: CGFloat
            if let (timestamp, duration) = timestampAndDuration {
                if let scrubbingTimestampValue = self.scrubbingTimestampValue {
                    var progress = CGFloat(scrubbingTimestampValue / duration)
                    if progress.isNaN || !progress.isFinite {
                        progress = 0.0
                    }
                    progress = max(0.0, min(1.0, progress))
                    playbackProgress = progress
                } else if let statusValue = self.playbackStatus {
                    let actualTimestamp: Double
                    if statusValue.generationTimestamp.isZero || !isPlaying || (component.isViewOnceMessage && timestamp <= 0.0001) {
                        actualTimestamp = timestamp
                    } else {
                        let currentTimestamp = CACurrentMediaTime()
                        actualTimestamp = timestamp + max(0.0, currentTimestamp - statusValue.generationTimestamp) * statusValue.baseRate
                    }
                    var progress = CGFloat(actualTimestamp / duration)
                    if progress.isNaN || !progress.isFinite {
                        progress = 0.0
                    }
                    progress = max(0.0, min(1.0, progress))
                    playbackProgress = progress
                    self.elapsedPlaybackTime = max(0.0, actualTimestamp)
                    self.remainingTime = max(0.0, duration - actualTimestamp)
                } else {
                    playbackProgress = 0.0
                    self.elapsedPlaybackTime = 0.0
                    self.remainingTime = .greatestFiniteMagnitude
                }
            } else {
                playbackProgress = 0.0
                self.elapsedPlaybackTime = 0.0
                self.remainingTime = .greatestFiniteMagnitude
            }
            let ltrMode = Self.viewOnceLTRMode
            let isViewOnceLTR = component.isViewOnceMessage && ltrMode > 0
            if component.isViewOnceMessage && !isViewOnceLTR {
                playbackProgress = 1.0 - playbackProgress
            }
            self.progress = playbackProgress
            
            let sampleWidth: CGFloat = 2.0
            let halfSampleWidth: CGFloat = 1.0
            let distance: CGFloat = 2.0
            
            let size = bounds.size
            
            component.samples.withUnsafeBytes { rawSamples -> Void in
                let samples = rawSamples.baseAddress!.assumingMemoryBound(to: UInt16.self)
                
                let peakHeight: CGFloat = 18.0
                let maxReadSamples = rawSamples.count / 2
                
                var maxSample: UInt16 = 0
                for i in 0 ..< maxReadSamples {
                    let sample = samples[i]
                    if maxSample < sample {
                        maxSample = sample
                    }
                }
                
                let numSamples = Int(floor(size.width / (sampleWidth + distance)))
                
                let adjustedSamplesMemory = malloc(numSamples * 2)!
                let adjustedSamples = adjustedSamplesMemory.assumingMemoryBound(to: UInt16.self)
                defer {
                    free(adjustedSamplesMemory)
                }
                memset(adjustedSamplesMemory, 0, numSamples * 2)
                
                for i in 0 ..< maxReadSamples {
                    let index = i * numSamples / maxReadSamples
                    let sample = samples[i]
                    if adjustedSamples[index] < sample {
                        adjustedSamples[index] = sample
                    }
                }

                let invScale = 1.0 / max(1.0, CGFloat(maxSample))
                
                let commonRevealFraction = listViewAnimationCurveSystem(self.revealProgress)
                
                var lastHeight: CGFloat = 0.0
                for i in 0 ..< numSamples {
                    let offset = CGFloat(i) * (sampleWidth + distance)
                    let peakSample = adjustedSamples[i]
                    
                    var sampleHeight = CGFloat(peakSample) * peakHeight * invScale
                    if abs(sampleHeight) > peakHeight {
                        sampleHeight = peakHeight
                    }
                    
                    let startFraction = CGFloat(i) / CGFloat(numSamples)
                    let nextStartFraction = CGFloat(i + 1) / CGFloat(numSamples)
                    
                    if startFraction < commonRevealFraction {
                        let currentVerticalProgress: CGFloat = max(0.0, min(1.0, max(0.0, commonRevealFraction - startFraction) / (1.0 - startFraction)))
                        sampleHeight *= currentVerticalProgress
                    } else {
                        sampleHeight *= 0.0
                    }
                    
                    let colorMixFraction: CGFloat
                    if isViewOnceLTR {
                        if nextStartFraction > playbackProgress {
                            colorMixFraction = max(0.0, min(1.0, (nextStartFraction - playbackProgress) / (nextStartFraction - startFraction)))
                            if startFraction <= playbackProgress || lastHeight == 0.0 {
                                lastHeight = sampleHeight
                            }
                        } else {
                            colorMixFraction = 0.0
                        }
                    } else if startFraction < playbackProgress {
                        colorMixFraction = max(0.0, min(1.0, (playbackProgress - startFraction) / (nextStartFraction - startFraction)))
                        lastHeight = sampleHeight
                    } else {
                        colorMixFraction = 0.0
                    }
                    
                    let diff: CGFloat
                    diff = sampleWidth * 1.5
                    
                    let gravityMultiplierY: CGFloat
                    switch component.style {
                    case .bottom:
                        gravityMultiplierY = 1.0
                    case .middle:
                        gravityMultiplierY = 0.5
                    }
                    
                    var activeForegroundColor = component.foregroundColor
                    if component.isViewOnceMessage && isPlaying && playbackProgress > 0.005 && playbackProgress < 0.995 && colorMixFraction > 0.0 {
                        let barStep = 1.0 / CGFloat(max(numSamples, 1))
                        let distFromFront = isViewOnceLTR ? (nextStartFraction - playbackProgress) : (playbackProgress - startFraction)
                        if distFromFront >= 0.0 && distFromFront < barStep * 2.6 {
                            let heat = max(0.0, min(1.0, 1.0 - distFromFront / (barStep * 2.6)))
                            let playfulOrange = UIColor(red: 1.0, green: 0.44, blue: 0.06, alpha: 1.0)
                            let sunnyYellow = UIColor(red: 1.0, green: 0.86, blue: 0.20, alpha: 1.0)
                            if heat > 0.55 {
                                let coreT = (heat - 0.55) / 0.45
                                activeForegroundColor = playfulOrange.mixedWith(sunnyYellow, alpha: coreT)
                            } else {
                                let rimT = heat / 0.55
                                activeForegroundColor = component.foregroundColor.mixedWith(playfulOrange, alpha: rimT)
                            }
                        }
                    }
                    
                    if component.backgroundColor.alpha > 0.0 {
                        var backgroundColor = component.backgroundColor
                        if component.isViewOnceMessage {
                            if isViewOnceLTR && ltrMode == 2 {
                                // Subtle charred/consumed silhouette behind the flame front
                                backgroundColor = component.foregroundColor.withMultipliedAlpha(0.18)
                            } else {
                                backgroundColor = activeForegroundColor.withMultipliedAlpha(0.0)
                            }
                        }
                        context.setFillColor(backgroundColor.mixedWith(activeForegroundColor, alpha: colorMixFraction).cgColor)
                    } else {
                        context.setFillColor(activeForegroundColor.cgColor)
                    }
                    context.setBlendMode(.copy)
                    
                    let adjustedSampleHeight = sampleHeight - diff
                    if adjustedSampleHeight.isLessThanOrEqualTo(sampleWidth) {
                        context.fillEllipse(in: CGRect(x: offset, y: (size.height - sampleWidth) * gravityMultiplierY, width: sampleWidth, height: sampleWidth))
                    } else {
                        let adjustedRect = CGRect(
                            x: offset,
                            y: (size.height - adjustedSampleHeight) * gravityMultiplierY,
                            width: sampleWidth,
                            height: adjustedSampleHeight - halfSampleWidth
                        )
                        context.fillEllipse(in: CGRect(x: adjustedRect.minX, y: adjustedRect.minY - halfSampleWidth, width: sampleWidth, height: sampleWidth))
                        context.fillEllipse(in: CGRect(x: adjustedRect.minX, y: adjustedRect.maxY - halfSampleWidth, width: sampleWidth, height: sampleWidth))
                        context.fill(adjustedRect)
                    }
                }
                
                self.lastHeight = lastHeight
            }
        }
    }
    
    public func makeView() -> View {
        return View(frame: CGRect())
    }
    
    public func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, transition: transition)
    }
}

private struct ContentParticle {
    var position: CGPoint
    var vx: CGFloat
    var vy: CGFloat
    var baseRadius: CGFloat
    var swayAmplitude: CGFloat
    var swayPhase: CGFloat
    var colorIndex: Int
    var progress: CGFloat
    var lifetime: Double
    var beginTime: Double
}

private class SparksView: UIView {
    private static let dropletColors: [UIColor] = [
        UIColor(red: 1.00, green: 0.87, blue: 0.22, alpha: 1.0), // sunny yellow
        UIColor(red: 1.00, green: 0.54, blue: 0.06, alpha: 1.0), // punchy tangerine
        UIColor(red: 1.00, green: 0.30, blue: 0.08, alpha: 1.0)  // vivid coral-orange
    ]
    private var particles: [ContentParticle] = []
    private var lastUpdateTime: CFTimeInterval = 0.0
    private var frameCounter: Int = 0
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        
        self.backgroundColor = nil
        self.isOpaque = false
        self.isUserInteractionEnabled = false
        self.clipsToBounds = false
        self.layer.name = "AudioWaveformSparksLayer"
    }

    func clearImmediately() {
        self.particles.removeAll()
        self.layer.removeAllAnimations()
        self.alpha = 0.0
        self.isHidden = true
        self.setNeedsDisplay()
    }
    
    required public init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private var presentationSampleHeight: CGFloat = 0.0
    private var sampleHeight: CGFloat = 0.0
    
    private static func randomUnit() -> CGFloat {
        return CGFloat(arc4random_uniform(10_000)) / 10_000.0
    }
    
    func update(position: CGPoint, sampleHeight: CGFloat, color: UIColor, allowSpawning: Bool = true, trailLeft: Bool = false) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            if !self.particles.isEmpty {
                self.particles.removeAll()
                self.setNeedsDisplay()
            }
            return
        }
        
        self.sampleHeight = sampleHeight
        self.presentationSampleHeight = self.presentationSampleHeight * 0.78 + max(sampleHeight, 4.0) * 0.22
        
        let timestamp = CACurrentMediaTime()
        let rawDt = self.lastUpdateTime > 0 ? (timestamp - self.lastUpdateTime) : (1.0 / 60.0)
        self.lastUpdateTime = timestamp
        let dt = CGFloat(min(max(rawDt, 1.0 / 120.0), 1.0 / 24.0))
        self.frameCounter &+= 1
        
        var removeIndices: [Int] = []
        for i in 0 ..< self.particles.count {
            let age = timestamp - self.particles[i].beginTime
            if age >= self.particles[i].lifetime {
                removeIndices.append(i)
            } else {
                let t = CGFloat(age / self.particles[i].lifetime)
                self.particles[i].progress = t
                self.particles[i].vx *= (1.0 - 2.0 * dt)
                self.particles[i].vy -= 18.0 * dt
                let sway = sin(CGFloat(age) * 10.0 + self.particles[i].swayPhase) * self.particles[i].swayAmplitude
                self.particles[i].position.x += (self.particles[i].vx + sway) * dt
                self.particles[i].position.y += self.particles[i].vy * dt
            }
        }
        
        for i in removeIndices.reversed() {
            self.particles.remove(at: i)
        }
        
        // Spawn lively playful flame droplets at 75% density (3 of every 4 frames, max 36)
        if allowSpawning && self.frameCounter % 4 != 0 {
            let barHeight = max(self.presentationSampleHeight, 5.0)
            let spawnCount = barHeight > 11.0 ? 2 : 1
            let trailSign: CGFloat = trailLeft ? -1.0 : 1.0
            for _ in 0 ..< spawnCount {
                let spawnPos = CGPoint(
                    x: position.x + trailSign * (-1.0 + (Self.randomUnit() - 0.35) * 7.5),
                    y: position.y - barHeight * (0.15 + Self.randomUnit() * 0.85)
                )
                let particle = ContentParticle(
                    position: spawnPos,
                    vx: trailSign * (5.0 + Self.randomUnit() * 26.0),
                    vy: -(26.0 + Self.randomUnit() * 34.0),
                    baseRadius: 0.65 + Self.randomUnit() * 0.55,
                    swayAmplitude: 8.0 + Self.randomUnit() * 10.0,
                    swayPhase: Self.randomUnit() * CGFloat.pi * 2.0,
                    colorIndex: Int(arc4random_uniform(UInt32(Self.dropletColors.count))),
                    progress: 0.0,
                    lifetime: Double(0.34 + Self.randomUnit() * 0.22),
                    beginTime: timestamp
                )
                self.particles.append(particle)
            }
        }
        
        if self.particles.count > 36 {
            self.particles.removeFirst(self.particles.count - 36)
        }
        
        self.setNeedsDisplay()
    }
    
    override public func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else {
            return
        }
        
        // Playful airy flame droplets popping cleanly off the glowing waveform tip
        for particle in self.particles {
            let t = particle.progress
            let scale: CGFloat
            if t < 0.16 {
                let k = t / 0.16
                scale = 0.35 + 0.80 * (1.0 - (1.0 - k) * (1.0 - k))
            } else {
                let k = (t - 0.16) / 0.84
                scale = max(0.0, 1.15 * (1.0 - k * k))
            }
            let r = particle.baseRadius * scale
            if r < 0.30 { continue }
            let baseColor = Self.dropletColors[particle.colorIndex % Self.dropletColors.count]
            context.setFillColor(baseColor.cgColor)
            let dropRect = CGRect(
                x: particle.position.x - r,
                y: particle.position.y - r * 1.12,
                width: r * 2.0,
                height: r * 2.24
            )
            context.fillEllipse(in: dropRect)
        }
    }
}
