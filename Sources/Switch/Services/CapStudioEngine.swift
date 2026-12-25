import Foundation
import AVFoundation
import CoreImage
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AppKit

// MARK: - Pre-Baked 60Hz Camera Pose

public struct CapCameraPose: Sendable {
    public let time: TimeInterval
    public let zoom: Double
    public let camX: Double
    public let camY: Double
    public let cursorX: Double
    public let cursorY: Double
}

// MARK: - Auto-Zoom Keyframe Generator & Spring Camera Bakery

public enum CapStudioCameraBakery {
    /// Generates non-overlapping auto-zoom segments from recorded click events.
    public static func generateZoomSegments(
        from clicks: [CapClickEvent],
        duration: TimeInterval,
        zoomDepth: Double = 2.1
    ) -> [CapZoomSegment] {
        guard !clicks.isEmpty, duration > 0.3 else { return [] }
        
        let sorted = clicks.sorted { $0.time < $1.time }
        var segments: [CapZoomSegment] = []
        
        var clusterStart = max(0, sorted[0].time - 0.18)
        var clusterEnd = min(duration, sorted[0].time + 2.2)
        var focusX = sorted[0].normX
        var focusY = sorted[0].normY
        var clusterClicksCount = 1
        
        for click in sorted.dropFirst() {
            let dt = click.time - clusterEnd
            let dist = hypot(click.normX - focusX, click.normY - focusY)
            
            // Merge nearby clicks into a coherent zoomed sequence
            if click.time <= clusterEnd + 0.6 && dist <= 0.35 && dt < 2.5 {
                clusterEnd = min(duration, click.time + 2.2)
                let w = Double(clusterClicksCount)
                focusX = (focusX * w + click.normX) / (w + 1.0)
                focusY = (focusY * w + click.normY) / (w + 1.0)
                clusterClicksCount += 1
            } else {
                segments.append(CapZoomSegment(
                    startTime: clusterStart,
                    endTime: max(clusterStart + 1.2, clusterEnd),
                    targetX: focusX,
                    targetY: focusY,
                    zoomLevel: zoomDepth,
                    followCursor: true,
                    isManualCue: false
                ))
                
                clusterStart = max(clusterEnd + 0.15, click.time - 0.18)
                clusterEnd = min(duration, max(clusterStart + 1.5, click.time + 2.2))
                focusX = click.normX
                focusY = click.normY
                clusterClicksCount = 1
            }
        }
        
        if clusterEnd > clusterStart + 0.3 {
            segments.append(CapZoomSegment(
                startTime: clusterStart,
                endTime: min(duration, clusterEnd),
                targetX: focusX,
                targetY: focusY,
                zoomLevel: zoomDepth,
                followCursor: true,
                isManualCue: false
            ))
        }
        
        return segments
    }
    
    /// Interpolates raw cursor sample at timestamp t
    private static func rawCursor(at time: TimeInterval, samples: [CapCursorSample]) -> (x: Double, y: Double) {
        guard !samples.isEmpty else { return (0.5, 0.5) }
        if time <= samples[0].time { return (samples[0].normX, samples[0].normY) }
        if time >= samples[samples.count - 1].time {
            let last = samples[samples.count - 1]
            return (last.normX, last.normY)
        }
        
        // Binary search
        var low = 0
        var high = samples.count - 1
        while low + 1 < high {
            let mid = (low + high) / 2
            if samples[mid].time <= time {
                low = mid
            } else {
                high = mid
            }
        }
        
        let a = samples[low]
        let b = samples[high]
        let dt = b.time - a.time
        let t = dt > 1e-5 ? max(0, min(1, (time - a.time) / dt)) : 0
        return (a.normX + (b.normX - a.normX) * t, a.normY + (b.normY - a.normY) * t)
    }
    
    /// Bakes a deterministic 60Hz camera pose lookup table using critically-damped 2nd-order spring physics.
    public static func bakePoses(
        duration: TimeInterval,
        segments: [CapZoomSegment],
        samples: [CapCursorSample],
        config: CapStudioConfig
    ) -> [CapCameraPose] {
        let safeDuration = max(0.2, duration)
        let fps = 60.0
        let dt = 1.0 / fps
        let frameCount = max(2, Int(ceil(safeDuration * fps)) + 1)
        
        let physics = config.springSpeed.physicsParams
        let stiffness = physics.stiffness
        let damping = physics.damping
        let smoothRate = physics.cursorSmoothRate
        
        let initialCursor = rawCursor(at: 0, samples: samples)
        var curX = initialCursor.x
        var curY = initialCursor.y
        
        var zoom = 1.0
        var zoomVel = 0.0
        var camX = 0.5
        var camXVel = 0.0
        var camY = 0.5
        var camYVel = 0.0
        
        var poses: [CapCameraPose] = []
        poses.reserveCapacity(frameCount)
        
        let sortedSegs = segments.sorted { $0.startTime < $1.startTime }
        
        for i in 0..<frameCount {
            let t = Double(i) * dt
            let raw = rawCursor(at: t, samples: samples)
            
            if config.cursorSmoothingEnabled {
                let alpha = 1.0 - exp(-dt * smoothRate)
                curX += (raw.x - curX) * alpha
                curY += (raw.y - curY) * alpha
            } else {
                curX = raw.x
                curY = raw.y
            }
            
            let targetZoom: Double
            let targetX: Double
            let targetY: Double
            
            if config.autoZoomEnabled,
               let activeSeg = sortedSegs.last(where: { t >= $0.startTime && t <= $0.endTime }) {
                targetZoom = max(1.0, min(4.0, activeSeg.zoomLevel))
                if activeSeg.followCursor {
                    // Blend slightly toward segment focus + live smoothed cursor for dead-zone stability
                    targetX = activeSeg.isManualCue ? curX : (0.18 * activeSeg.targetX + 0.82 * curX)
                    targetY = activeSeg.isManualCue ? curY : (0.18 * activeSeg.targetY + 0.82 * curY)
                } else {
                    targetX = activeSeg.targetX
                    targetY = activeSeg.targetY
                }
            } else {
                targetZoom = 1.0
                targetX = 0.5
                targetY = 0.5
            }
            
            // Critically damped 2nd-order spring update
            let zoomAcc = (targetZoom - zoom) * stiffness - zoomVel * damping
            zoomVel += zoomAcc * dt
            zoom = max(1.0, zoom + zoomVel * dt)
            
            let camStiff = targetZoom > 1.05 ? stiffness * 0.82 : stiffness
            let xAcc = (targetX - camX) * camStiff - camXVel * damping
            camXVel += xAcc * dt
            camX += camXVel * dt
            
            let yAcc = (targetY - camY) * camStiff - camYVel * damping
            camYVel += yAcc * dt
            camY += camYVel * dt
            
            // Strict boundary clamping so viewport crop never leaks outside frame
            let halfW = 0.5 / zoom
            let halfH = 0.5 / zoom
            let clampedX = max(halfW, min(1.0 - halfW, camX))
            let clampedY = max(halfH, min(1.0 - halfH, camY))
            
            poses.append(CapCameraPose(
                time: t,
                zoom: zoom,
                camX: clampedX,
                camY: clampedY,
                cursorX: curX,
                cursorY: curY
            ))
        }
        
        return poses
    }
    
    public static func pose(at time: TimeInterval, poses: [CapCameraPose]) -> CapCameraPose {
        guard !poses.isEmpty else {
            return CapCameraPose(time: 0, zoom: 1, camX: 0.5, camY: 0.5, cursorX: 0.5, cursorY: 0.5)
        }
        let idxFloat = max(0, time * 60.0)
        let idx = Int(idxFloat)
        if idx >= poses.count - 1 {
            return poses[poses.count - 1]
        }
        let frac = idxFloat - Double(idx)
        let a = poses[idx]
        let b = poses[idx + 1]
        return CapCameraPose(
            time: time,
            zoom: a.zoom + (b.zoom - a.zoom) * frac,
            camX: a.camX + (b.camX - a.camX) * frac,
            camY: a.camY + (b.camY - a.camY) * frac,
            cursorX: a.cursorX + (b.cursorX - a.cursorX) * frac,
            cursorY: a.cursorY + (b.cursorY - a.cursorY) * frac
        )
    }
}

// MARK: - Pre-Rendered Crisp Cursor Vector Sprite Cache

private final class CapCursorSpriteCache: @unchecked Sendable {
    static let shared = CapCursorSpriteCache()
    
    // Hotspot inside 64x64 sprite in CoreImage bottom-left coords: tip sits at (14, 52)
    let hotspotX: CGFloat = 14.0
    let hotspotY: CGFloat = 52.0
    let spriteSize: CGFloat = 64.0
    let cursorCIImage: CIImage
    
    private init() {
        let size = NSSize(width: 64, height: 64)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 64,
            pixelsHigh: 64,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            let cg = ctx.cgContext
            cg.clear(CGRect(origin: .zero, size: size))
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)
            
            // Draw high-DPI macOS vector pointer (CoreImage bottom-left coords: tip at (14, 52))
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 14, y: 52))       // Tip
            path.addLine(to: CGPoint(x: 14, y: 20))    // Left stem down
            path.addLine(to: CGPoint(x: 22.5, y: 27.5))// Inner left notch
            path.addLine(to: CGPoint(x: 29, y: 14))    // Tail bottom left
            path.addLine(to: CGPoint(x: 34.5, y: 16.8))// Tail bottom right
            path.addLine(to: CGPoint(x: 28, y: 30.2))  // Inner right notch
            path.addLine(to: CGPoint(x: 38.5, y: 31))  // Right wing
            path.closeSubpath()
            
            // Shadow
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: -2.0), blur: 3.5, color: NSColor.black.withAlphaComponent(0.55).cgColor)
            cg.setFillColor(NSColor.white.cgColor)
            cg.addPath(path)
            cg.fillPath()
            cg.restoreGState()
            
            // Crisp white outline
            cg.setLineWidth(3.2)
            cg.setLineJoin(.round)
            cg.setStrokeColor(NSColor.white.cgColor)
            cg.addPath(path)
            cg.strokePath()
            
            // Jet black inner fill
            cg.setFillColor(NSColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1.0).cgColor)
            cg.addPath(path)
            cg.fillPath()
        }
        NSGraphicsContext.restoreGraphicsState()
        
        if let cgImg = rep.cgImage {
            self.cursorCIImage = CIImage(cgImage: cgImg)
        } else {
            self.cursorCIImage = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        }
    }
}

// MARK: - Composition Instruction Snapshot

public final class CapStudioCompositionInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    public var timeRange: CMTimeRange
    public var enablePostProcessing: Bool = true
    public var containsTweening: Bool = true
    public var requiredSourceTrackIDs: [NSValue]?
    public var passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    
    public let screenTrackID: CMPersistentTrackID
    public let webcamTrackID: CMPersistentTrackID
    public let renderSize: CGSize
    public let trimStart: TimeInterval
    public let config: CapStudioConfig
    public let poses: [CapCameraPose]
    public let clicks: [CapClickEvent]
    public let showCustomCursor: Bool
    
    public init(
        timeRange: CMTimeRange,
        screenTrackID: CMPersistentTrackID,
        webcamTrackID: CMPersistentTrackID,
        renderSize: CGSize,
        trimStart: TimeInterval,
        config: CapStudioConfig,
        poses: [CapCameraPose],
        clicks: [CapClickEvent],
        showCustomCursor: Bool
    ) {
        self.timeRange = timeRange
        self.screenTrackID = screenTrackID
        self.webcamTrackID = webcamTrackID
        self.renderSize = renderSize
        self.trimStart = trimStart
        self.config = config
        self.poses = poses
        self.clicks = clicks
        self.showCustomCursor = showCustomCursor
        var trackIDs: [NSValue] = [NSNumber(value: screenTrackID)]
        if webcamTrackID != kCMPersistentTrackID_Invalid {
            trackIDs.append(NSNumber(value: webcamTrackID))
        }
        self.requiredSourceTrackIDs = trackIDs
        super.init()
    }
}

// MARK: - Metal GPU CoreImage Video Compositor

public final class CapStudioVideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private static let sharedCIContext: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [.cacheIntermediates: true])
        }
        return CIContext(options: [.useSoftwareRenderer: false])
    }()
    
    private let renderQueue = DispatchQueue(label: "com.armank.switch.capCompositor", qos: .userInteractive)
    
    public var sourcePixelBufferAttributes: [String: any Sendable]? {
        [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
    }
    
    public var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
    }
    
    public func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    
    public func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        renderQueue.async {
            autoreleasepool {
                guard let instr = request.videoCompositionInstruction as? CapStudioCompositionInstruction else {
                    request.finish(with: NSError(domain: "CapStudio", code: -1))
                    return
                }
                guard let screenPB = request.sourceFrame(byTrackID: instr.screenTrackID),
                      let outputPB = request.renderContext.newPixelBuffer() else {
                    request.finish(with: NSError(domain: "CapStudio", code: -2))
                    return
                }
                
                let webcamPB: CVPixelBuffer? = instr.webcamTrackID != kCMPersistentTrackID_Invalid
                    ? request.sourceFrame(byTrackID: instr.webcamTrackID)
                    : nil
                
                let sourceTime = request.compositionTime.seconds + instr.trimStart
                let sourceCI = CIImage(cvPixelBuffer: screenPB)
                let webcamCI = webcamPB.map { CIImage(cvPixelBuffer: $0) }
                
                let rendered = Self.composeFrame(
                    screenCI: sourceCI,
                    webcamCI: webcamCI,
                    time: sourceTime,
                    instr: instr
                )
                
                Self.sharedCIContext.render(
                    rendered,
                    to: outputPB,
                    bounds: CGRect(origin: .zero, size: instr.renderSize),
                    colorSpace: CGColorSpaceCreateDeviceRGB()
                )
                
                request.finish(withComposedVideoFrame: outputPB)
            }
        }
    }
    
    private static func composeFrame(
        screenCI: CIImage,
        webcamCI: CIImage?,
        time: TimeInterval,
        instr: CapStudioCompositionInstruction
    ) -> CIImage {
        let canvasSize = instr.renderSize
        let canvasRect = CGRect(origin: .zero, size: canvasSize)
        let cfg = instr.config
        let srcExtent = screenCI.extent
        let srcW = max(1, srcExtent.width)
        let srcH = max(1, srcExtent.height)
        
        // 1. Evaluate 60Hz camera pose (zoom, camCenter, smoothed cursor)
        let pose = CapStudioCameraBakery.pose(at: time, poses: instr.poses)
        let zoom = max(1.0, pose.zoom)
        
        let cropW = srcW / zoom
        let cropH = srcH / zoom
        let cropX = srcExtent.minX + pose.camX * srcW - cropW * 0.5
        let cropY = srcExtent.minY + pose.camY * srcH - cropH * 0.5
        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        
        // Crop & translate zoomed screen region to origin
        let croppedScreen = screenCI
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
        
        // 2. Fit inner content frame inside Studio Padding
        let padFactor = max(0.0, min(0.22, cfg.paddingPercent))
        let maxAvailW = canvasSize.width * (1.0 - padFactor * 2.0)
        let maxAvailH = canvasSize.height * (1.0 - padFactor * 2.0)
        let srcAspect = cropW / cropH
        let boxAspect = maxAvailW / max(1, maxAvailH)
        
        let innerW: CGFloat
        let innerH: CGFloat
        if srcAspect >= boxAspect {
            innerW = maxAvailW
            innerH = maxAvailW / srcAspect
        } else {
            innerH = maxAvailH
            innerW = maxAvailH * srcAspect
        }
        let innerX = (canvasSize.width - innerW) * 0.5
        let innerY = (canvasSize.height - innerH) * 0.5
        let innerRect = CGRect(x: innerX, y: innerY, width: innerW, height: innerH)
        
        // Scale zoomed screen into innerRect
        let scaleX = innerW / cropW
        let scaleY = innerH / cropH
        var screenFrameCI = croppedScreen
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY).translatedBy(x: innerX / scaleX, y: innerY / scaleY))
            .cropped(to: innerRect)
        
        // 3. Composite Click Ripples + Smooth Custom Cursor inside innerRect
        if instr.showCustomCursor {
            let cursorRelX = (pose.cursorX * srcW - (cropX - srcExtent.minX)) / cropW
            let cursorRelY = (pose.cursorY * srcH - (cropY - srcExtent.minY)) / cropH
            let canvasCursorX = innerX + cursorRelX * innerW
            let canvasCursorY = innerY + cursorRelY * innerH
            
            // Active Click Ripples
            if cfg.showClickRipples {
                let rgb = cfg.rippleColor.rgb
                for click in instr.clicks {
                    let age = time - click.time
                    if age >= 0 && age <= 0.55 {
                        let p = CGFloat(age / 0.55)
                        let rx = (click.normX * srcW - (cropX - srcExtent.minX)) / cropW
                        let ry = (click.normY * srcH - (cropY - srcExtent.minY)) / cropH
                        let cx = innerX + rx * innerW
                        let cy = innerY + ry * innerH
                        let radius = 10.0 + p * 36.0
                        let alpha = (1.0 - p) * 0.85
                        if let ripple = makeRingFilter(center: CGPoint(x: cx, y: cy), radius: radius, rgb: rgb, alpha: alpha, canvasScale: canvasSize.height / 1080.0) {
                            screenFrameCI = ripple.composited(over: screenFrameCI).cropped(to: innerRect)
                        }
                    }
                }
            }
            
            // Soft Cursor Halo Spotlight
            let uiScale = max(0.5, canvasSize.height / 1080.0)
            let cScale = max(0.5, cfg.cursorScale) * uiScale * 0.72
            if cfg.cursorHaloGlow {
                let haloR = 26.0 * cScale
                if let halo = makeGlowFilter(center: CGPoint(x: canvasCursorX, y: canvasCursorY), radius: haloR, rgb: cfg.rippleColor.rgb, alpha: 0.25) {
                    screenFrameCI = halo.composited(over: screenFrameCI).cropped(to: innerRect)
                }
            }
            
            // Vector Pointer Cursor
            let cache = CapCursorSpriteCache.shared
            let tx = canvasCursorX - cache.hotspotX * cScale
            let ty = canvasCursorY - cache.hotspotY * cScale
            let cursorTransformed = cache.cursorCIImage
                .transformed(by: CGAffineTransform(scaleX: cScale, y: cScale))
                .transformed(by: CGAffineTransform(translationX: tx, y: ty))
            screenFrameCI = cursorTransformed.composited(over: screenFrameCI).cropped(to: innerRect)
        }
        
        // 4. Studio Canvas Backdrop Gradient
        var composite = makeBackdropCI(config: cfg, rect: canvasRect)
        
        // 5. Rounded Mask + Soft Studio Drop Shadow
        let cornerR = min(min(innerW, innerH) * 0.4, CGFloat(cfg.cornerRadius) * (canvasSize.height / 1080.0))
        if cornerR > 1.0, let roundedMask = makeRoundedMask(rect: innerRect, radius: cornerR) {
            if cfg.shadowIntensity > 0.02 {
                let shadowOffset = -12.0 * (canvasSize.height / 1080.0)
                let shadowRadius = 26.0 * CGFloat(cfg.shadowIntensity) * (canvasSize.height / 1080.0)
                if let darkBase = makeRoundedColorRect(rect: innerRect, radius: cornerR, color: CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(cfg.shadowIntensity * 0.62))) {
                    let blurredShadow = darkBase
                        .transformed(by: CGAffineTransform(translationX: 0, y: shadowOffset))
                        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: shadowRadius])
                        .cropped(to: canvasRect)
                    composite = blurredShadow.composited(over: composite)
                }
            }
            
            // Clip screen content to rounded rectangle
            let clearBg = CIImage(color: .clear).cropped(to: innerRect)
            if let blend = CIFilter(name: "CIBlendWithAlphaMask", parameters: [
                kCIInputImageKey: screenFrameCI,
                kCIInputBackgroundImageKey: clearBg,
                kCIInputMaskImageKey: roundedMask
            ]), let maskedScreen = blend.outputImage {
                composite = maskedScreen.composited(over: composite)
            } else {
                composite = screenFrameCI.composited(over: composite)
            }
        } else {
            composite = screenFrameCI.composited(over: composite)
        }
        
        // 6. Synchronized Picture-in-Picture Webcam Bubble
        if cfg.showWebcamPIP, let rawCam = webcamCI {
            if let pipImage = composeWebcamPIP(camCI: rawCam, canvasRect: canvasRect, innerRect: innerRect, config: cfg) {
                composite = pipImage.composited(over: composite)
            }
        }
        
        return composite.cropped(to: canvasRect)
    }
    
    private static func makeBackdropCI(config: CapStudioConfig, rect: CGRect) -> CIImage {
        let colors: (topLeft: (CGFloat, CGFloat, CGFloat), bottomRight: (CGFloat, CGFloat, CGFloat))
        if config.backdrop == .customColor {
            colors = (
                (CGFloat(config.customBgRed), CGFloat(config.customBgGreen), CGFloat(config.customBgBlue)),
                (CGFloat(config.customBgRed * 0.45), CGFloat(config.customBgGreen * 0.45), CGFloat(config.customBgBlue * 0.55))
            )
        } else {
            colors = config.backdrop.gradientColors
        }
        
        let c0 = CIColor(red: colors.topLeft.0, green: colors.topLeft.1, blue: colors.topLeft.2, alpha: 1.0)
        let c1 = CIColor(red: colors.bottomRight.0, green: colors.bottomRight.1, blue: colors.bottomRight.2, alpha: 1.0)
        
        if let grad = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: rect.height),
            "inputColor0": c0,
            "inputPoint1": CIVector(x: rect.width, y: 0),
            "inputColor1": c1
        ]), let out = grad.outputImage {
            return out.cropped(to: rect)
        }
        return CIImage(color: c0).cropped(to: rect)
    }
    
    private static func makeRoundedMask(rect: CGRect, radius: CGFloat) -> CIImage? {
        return CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
            "inputExtent": CIVector(cgRect: rect),
            "inputRadius": radius,
            "inputSmoothness": 0.25,
            "inputColor": CIColor.white
        ])?.outputImage?.cropped(to: rect)
    }
    
    private static func makeRoundedColorRect(rect: CGRect, radius: CGFloat, color: CIColor) -> CIImage? {
        return CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
            "inputExtent": CIVector(cgRect: rect),
            "inputRadius": radius,
            "inputSmoothness": 0.25,
            "inputColor": color
        ])?.outputImage?.cropped(to: rect)
    }
    
    private static func makeRingFilter(
        center: CGPoint,
        radius: CGFloat,
        rgb: (CGFloat, CGFloat, CGFloat),
        alpha: CGFloat,
        canvasScale: CGFloat
    ) -> CIImage? {
        let r = radius * max(0.5, canvasScale)
        let innerR = max(0, r - 4.0 * canvasScale)
        let c = CIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
        let clear = CIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 0.0)
        
        let bound = CGRect(x: center.x - r - 4, y: center.y - r - 4, width: (r + 4) * 2, height: (r + 4) * 2)
        // Concentric ring gradient: clear -> glow -> clear
        guard let outerDisc = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(cgPoint: center),
            "inputRadius0": innerR,
            "inputRadius1": r,
            "inputColor0": c,
            "inputColor1": clear
        ])?.outputImage?.cropped(to: bound) else { return nil }
        return outerDisc
    }
    
    private static func makeGlowFilter(
        center: CGPoint,
        radius: CGFloat,
        rgb: (CGFloat, CGFloat, CGFloat),
        alpha: CGFloat
    ) -> CIImage? {
        let c = CIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
        let clear = CIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 0.0)
        let bound = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        return CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(cgPoint: center),
            "inputRadius0": 0,
            "inputRadius1": radius,
            "inputColor0": c,
            "inputColor1": clear
        ])?.outputImage?.cropped(to: bound)
    }
    
    private static func composeWebcamPIP(
        camCI: CIImage,
        canvasRect: CGRect,
        innerRect: CGRect,
        config: CapStudioConfig
    ) -> CIImage? {
        let ext = camCI.extent
        guard ext.width > 10 && ext.height > 10 else { return nil }
        
        // Crop center square from webcam feed
        let side = min(ext.width, ext.height)
        let squareCrop = CGRect(x: ext.midX - side * 0.5, y: ext.midY - side * 0.5, width: side, height: side)
        var squareCam = camCI
            .cropped(to: squareCrop)
            .transformed(by: CGAffineTransform(translationX: -squareCrop.minX, y: -squareCrop.minY))
        
        if config.mirrorWebcam {
            squareCam = squareCam
                .transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -side, y: 0))
        }
        
        // Apply Loom Visual Camera Filter if selected
        switch config.webcamFilter {
        case .natural:
            break
        case .studioWarm:
            if let f = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: squareCam, kCIInputContrastKey: 1.06, kCIInputSaturationKey: 1.05]),
               let out = f.outputImage {
                squareCam = out.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 5750, y: 0)]).cropped(to: squareCam.extent)
            }
        case .vibrant:
            squareCam = squareCam.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputContrastKey: 1.10]).cropped(to: squareCam.extent)
        case .noir:
            squareCam = squareCam.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0, kCIInputContrastKey: 1.22]).cropped(to: squareCam.extent)
        case .coolCyber:
            if let out = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: squareCam, kCIInputSaturationKey: 1.20])?.outputImage {
                squareCam = out.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 7600, y: 0)]).cropped(to: squareCam.extent)
            }
        }
        
        let targetSide = canvasRect.height * config.webcamSize.ratioOfCanvasHeight
        let margin = max(18.0, canvasRect.height * 0.028)
        
        let originX: CGFloat
        let originY: CGFloat
        switch config.webcamCorner {
        case .bottomLeft:
            originX = max(innerRect.minX + margin, margin)
            originY = max(innerRect.minY + margin, margin)
        case .bottomRight:
            originX = min(innerRect.maxX - targetSide - margin, canvasRect.maxX - targetSide - margin)
            originY = max(innerRect.minY + margin, margin)
        case .topLeft:
            originX = max(innerRect.minX + margin, margin)
            originY = min(innerRect.maxY - targetSide - margin, canvasRect.maxY - targetSide - margin)
        case .topRight:
            originX = min(innerRect.maxX - targetSide - margin, canvasRect.maxX - targetSide - margin)
            originY = min(innerRect.maxY - targetSide - margin, canvasRect.maxY - targetSide - margin)
        }
        
        let targetRect = CGRect(x: originX, y: originY, width: targetSide, height: targetSide)
        let camScale = targetSide / side
        let scaledCam = squareCam
            .transformed(by: CGAffineTransform(scaleX: camScale, y: camScale))
            .transformed(by: CGAffineTransform(translationX: targetRect.minX, y: targetRect.minY))
            .cropped(to: targetRect)
        
        let radius: CGFloat = config.webcamShape == .circle ? targetSide * 0.5 : targetSide * 0.22
        guard let mask = makeRoundedMask(rect: targetRect, radius: radius) else { return nil }
        
        let clearBg = CIImage(color: .clear).cropped(to: targetRect)
        guard let maskedCam = CIFilter(name: "CIBlendWithAlphaMask", parameters: [
            kCIInputImageKey: scaledCam,
            kCIInputBackgroundImageKey: clearBg,
            kCIInputMaskImageKey: mask
        ])?.outputImage else { return nil }
        
        // Glowing Loom ring border around webcam bubble
        let ringRGB = config.webcamRingColor.rgb
        let borderThickness: CGFloat = max(2.5, targetSide * 0.03)
        let borderRect = targetRect.insetBy(dx: -borderThickness, dy: -borderThickness)
        if let borderRing = makeRoundedColorRect(
            rect: borderRect,
            radius: radius + borderThickness,
            color: CIColor(red: ringRGB.0, green: ringRGB.1, blue: ringRGB.2, alpha: 0.92)
        ) {
            return maskedCam.composited(over: borderRing)
        }
        return maskedCam
    }
}

// MARK: - Composition Builder & Exporters

public enum CapStudioCompositionBuilder {
    public struct BuiltComposition: @unchecked Sendable {
        public let composition: AVMutableComposition
        public let videoComposition: AVMutableVideoComposition
        public let audioMix: AVMutableAudioMix
        public let renderSize: CGSize
        public let duration: TimeInterval
    }
    
    public static func build(project: CapRecordingProject) async throws -> BuiltComposition {
        let meta = project.metadata
        let cfg = meta.studioConfig
        
        let screenAsset = AVURLAsset(url: project.screenVideoURL)
        let assetDuration = try await screenAsset.load(.duration)
        let totalSecs = max(0.2, assetDuration.seconds)
        
        let trimStart = max(0.0, min(totalSecs - 0.1, cfg.trimStart))
        let effectiveEnd = cfg.trimEnd > trimStart + 0.1 ? min(totalSecs, cfg.trimEnd) : totalSecs
        let trimRange = CMTimeRange(
            start: CMTime(seconds: trimStart, preferredTimescale: 600),
            duration: CMTime(seconds: max(0.1, effectiveEnd - trimStart), preferredTimescale: 600)
        )
        
        let comp = AVMutableComposition()
        
        // 1. Screen Video Track
        let videoTracks = try await screenAsset.loadTracks(withMediaType: .video)
        guard let srcVideoTrack = videoTracks.first,
              let compScreenTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: 1) else {
            throw NSError(domain: "CapStudio", code: -10, userInfo: [NSLocalizedDescriptionKey: "Screen video track not found"])
        }
        try compScreenTrack.insertTimeRange(trimRange, of: srcVideoTrack, at: .zero)
        
        var audioParams: [AVMutableAudioMixInputParameters] = []
        
        // 2. Audio Tracks inside screen.mov (track 0 = System Audio; track 1 if present = baked Mic in Quick takes)
        let screenAudioTracks = try await screenAsset.loadTracks(withMediaType: .audio)
        if let srcSysAudio = screenAudioTracks.first,
           let compSysAudio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: 2) {
            try? compSysAudio.insertTimeRange(trimRange, of: srcSysAudio, at: .zero)
            let p = AVMutableAudioMixInputParameters(track: compSysAudio)
            p.setVolume(Float(max(0.0, min(1.5, cfg.systemAudioVolume))), at: .zero)
            audioParams.append(p)
        }
        
        // 3. Microphone Track (either separate mic.m4a in Studio takes, or track 2 inside screen.mov in Quick takes)
        if let micURL = project.micAudioURL {
            let micAsset = AVURLAsset(url: micURL)
            if let micDur = try? await micAsset.load(.duration),
               let srcMicTrack = try? await micAsset.loadTracks(withMediaType: .audio).first,
               let compMicTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: 3) {
                let micClampEnd = min(effectiveEnd, micDur.seconds)
                if micClampEnd > trimStart + 0.05 {
                    let micRange = CMTimeRange(
                        start: CMTime(seconds: trimStart, preferredTimescale: 600),
                        duration: CMTime(seconds: micClampEnd - trimStart, preferredTimescale: 600)
                    )
                    try? compMicTrack.insertTimeRange(micRange, of: srcMicTrack, at: .zero)
                    let p = AVMutableAudioMixInputParameters(track: compMicTrack)
                    p.setVolume(Float(max(0.0, min(1.5, cfg.micAudioVolume))), at: .zero)
                    audioParams.append(p)
                }
            }
        } else if screenAudioTracks.count > 1,
                  let compMicTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: 3) {
            let srcBakedMic = screenAudioTracks[1]
            try? compMicTrack.insertTimeRange(trimRange, of: srcBakedMic, at: .zero)
            let p = AVMutableAudioMixInputParameters(track: compMicTrack)
            p.setVolume(Float(max(0.0, min(1.5, cfg.micAudioVolume))), at: .zero)
            audioParams.append(p)
        }
        
        // 4. Separate Webcam PIP Track (if recorded)
        var webcamTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
        if cfg.showWebcamPIP, let camURL = project.webcamVideoURL {
            let camAsset = AVURLAsset(url: camURL)
            if let camDur = try? await camAsset.load(.duration),
               let srcCamTrack = try? await camAsset.loadTracks(withMediaType: .video).first,
               let compCamTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: 4) {
                let camClampEnd = min(effectiveEnd, camDur.seconds)
                if camClampEnd > trimStart + 0.05 {
                    let camRange = CMTimeRange(
                        start: CMTime(seconds: trimStart, preferredTimescale: 600),
                        duration: CMTime(seconds: camClampEnd - trimStart, preferredTimescale: 600)
                    )
                    try? compCamTrack.insertTimeRange(camRange, of: srcCamTrack, at: .zero)
                    webcamTrackID = compCamTrack.trackID
                }
            }
        }
        
        // 5. Render Size & Camera Pose Baking
        let natSize = try await srcVideoTrack.load(.naturalSize)
        let srcW = max(2, natSize.width)
        let srcH = max(2, natSize.height)
        let renderSize = cfg.aspectRatio.targetRenderSize(sourceWidth: srcW, sourceHeight: srcH)
        
        let poses = CapStudioCameraBakery.bakePoses(
            duration: totalSecs,
            segments: meta.zoomSegments,
            samples: meta.cursorSamples,
            config: cfg
        )
        
        let compDuration = CMTime(seconds: max(0.1, effectiveEnd - trimStart), preferredTimescale: 600)
        let instruction = CapStudioCompositionInstruction(
            timeRange: CMTimeRange(start: .zero, duration: compDuration),
            screenTrackID: compScreenTrack.trackID,
            webcamTrackID: webcamTrackID,
            renderSize: renderSize,
            trimStart: trimStart,
            config: cfg,
            poses: poses,
            clicks: meta.clickEvents,
            showCustomCursor: !meta.capturedOSCursor && cfg.useCustomVectorCursor
        )
        
        let videoComp = AVMutableVideoComposition()
        videoComp.customVideoCompositorClass = CapStudioVideoCompositor.self
        videoComp.renderSize = renderSize
        videoComp.frameDuration = CMTime(value: 1, timescale: 60)
        videoComp.instructions = [instruction]
        
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = audioParams
        
        return BuiltComposition(
            composition: comp,
            videoComposition: videoComp,
            audioMix: audioMix,
            renderSize: renderSize,
            duration: compDuration.seconds
        )
    }
    
    // MARK: - MP4 Export
    
    public static func exportMP4(
        project: CapRecordingProject,
        destinationURL: URL,
        progressHandler: @escaping @Sendable (Double) -> Void,
        completion: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        Task {
            do {
                let built = try await build(project: project)
                try? FileManager.default.removeItem(at: destinationURL)
                
                guard let exporter = AVAssetExportSession(asset: built.composition, presetName: AVAssetExportPresetHighestQuality) else {
                    throw NSError(domain: "CapStudio", code: -11, userInfo: [NSLocalizedDescriptionKey: "Cannot create MP4 export session"])
                }
                
                exporter.outputURL = destinationURL
                exporter.outputFileType = .mp4
                exporter.shouldOptimizeForNetworkUse = true
                exporter.videoComposition = built.videoComposition
                exporter.audioMix = built.audioMix
                
                // Progress poller
                let progressTask = Task {
                    while exporter.status == .waiting || exporter.status == .exporting {
                        progressHandler(Double(exporter.progress))
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                }
                
                await exporter.export()
                progressTask.cancel()
                
                if exporter.status == .completed {
                    progressHandler(1.0)
                    completion(.success(destinationURL))
                } else {
                    throw exporter.error ?? NSError(domain: "CapStudio", code: -12, userInfo: [NSLocalizedDescriptionKey: "Export failed"])
                }
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    // MARK: - Animated GIF Export
    
    public static func exportGIF(
        project: CapRecordingProject,
        destinationURL: URL,
        fps: Double = 15.0,
        maxWidth: CGFloat = 960,
        progressHandler: @escaping @Sendable (Double) -> Void,
        completion: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        Task {
            do {
                let built = try await build(project: project)
                try? FileManager.default.removeItem(at: destinationURL)
                
                let generator = AVAssetImageGenerator(asset: built.composition)
                generator.videoComposition = built.videoComposition
                generator.appliesPreferredTrackTransform = true
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                
                let scale = min(1.0, maxWidth / max(1, built.renderSize.width))
                generator.maximumSize = CGSize(
                    width: built.renderSize.width * scale,
                    height: built.renderSize.height * scale
                )
                
                let totalFrames = max(2, min(450, Int(ceil(built.duration * fps))))
                let frameDelay = 1.0 / fps
                
                guard let dest = CGImageDestinationCreateWithURL(
                    destinationURL as CFURL,
                    UTType.gif.identifier as CFString,
                    totalFrames,
                    nil
                ) else {
                    throw NSError(domain: "CapStudio", code: -13, userInfo: [NSLocalizedDescriptionKey: "Cannot create GIF writer"])
                }
                
                let gifProps: [CFString: Any] = [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
                ]
                CGImageDestinationSetProperties(dest, gifProps as CFDictionary)
                
                let frameProps: [CFString: Any] = [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frameDelay]
                ]
                
                for idx in 0..<totalFrames {
                    let t = CMTime(seconds: Double(idx) * frameDelay, preferredTimescale: 600)
                    let cgImg: CGImage
                    if #available(macOS 13.0, *) {
                        let (img, _) = try await generator.image(at: t)
                        cgImg = img
                    } else {
                        cgImg = try generator.copyCGImage(at: t, actualTime: nil)
                    }
                    CGImageDestinationAddImage(dest, cgImg, frameProps as CFDictionary)
                    progressHandler(Double(idx + 1) / Double(totalFrames))
                }
                
                guard CGImageDestinationFinalize(dest) else {
                    throw NSError(domain: "CapStudio", code: -14, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize GIF"])
                }
                
                completion(.success(destinationURL))
            } catch {
                completion(.failure(error))
            }
        }
    }
}
