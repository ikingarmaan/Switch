import Foundation
import Cocoa
import CoreGraphics
import SwiftUI

// MARK: - Unified Loom + Cap Workflow & Source Enums

public enum LoomRecordingWorkflow: String, CaseIterable, Identifiable, Codable, Sendable {
    case studio = "studio"
    case quick = "quick"
    
    public var id: String { rawValue }
    
    public var shortLabel: String {
        switch self {
        case .studio: return "Studio"
        case .quick: return "Quick"
        }
    }
    
    public var title: String {
        switch self {
        case .studio: return "Studio Mode (Auto-Zoom & Editor)"
        case .quick: return "Quick Mode (Instant Loom + Bubble)"
        }
    }
    
    public var iconName: String {
        switch self {
        case .studio: return "dot.circle.and.cursorarrow"
        case .quick: return "bolt.fill"
        }
    }
}

public enum LoomBubbleSize: CGFloat, CaseIterable, Identifiable, Codable, Sendable {
    case small = 140
    case medium = 200
    case large = 280
    
    public var id: CGFloat { rawValue }
    
    public var label: String {
        switch self {
        case .small: return "Small (140px)"
        case .medium: return "Medium (200px)"
        case .large: return "Large (280px)"
        }
    }
}

public enum LoomBubbleShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case circle = "Circle"
    case roundedRect = "Rounded Square"
    
    public var id: String { rawValue }
    
    public var cornerRadiusPercentage: CGFloat {
        switch self {
        case .circle: return 0.5
        case .roundedRect: return 0.22
        }
    }
}

public enum LoomCameraFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case natural = "Natural"
    case studioWarm = "Studio Warm"
    case vibrant = "Vibrant"
    case noir = "B&W Film"
    case coolCyber = "Cyber Blue"
    
    public var id: String { rawValue }
}

public enum LoomRingColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case coral = "Loom Coral"
    case purple = "Electric Purple"
    case cyan = "Neon Cyan"
    case gold = "Sunset Gold"
    case green = "Emerald Green"
    case white = "Frosted White"
    
    public var id: String { rawValue }
    
    public var color: Color {
        switch self {
        case .coral: return Color(red: 1.0, green: 0.28, blue: 0.34)
        case .purple: return Color(red: 0.65, green: 0.35, blue: 0.98)
        case .cyan: return Color(red: 0.0, green: 0.85, blue: 0.98)
        case .gold: return Color(red: 1.0, green: 0.72, blue: 0.15)
        case .green: return Color(red: 0.25, green: 0.90, blue: 0.50)
        case .white: return Color.white
        }
    }
    
    public var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .coral: return (1.0, 0.28, 0.34)
        case .purple: return (0.65, 0.35, 0.98)
        case .cyan: return (0.0, 0.85, 0.98)
        case .gold: return (1.0, 0.72, 0.15)
        case .green: return (0.25, 0.90, 0.50)
        case .white: return (1.0, 1.0, 1.0)
        }
    }
}

public struct LoomReactionItem: Identifiable, Sendable {
    public let id: UUID
    public let emoji: String
    public let xOffset: CGFloat
    public let delay: Double
    
    public init(id: UUID = UUID(), emoji: String, xOffset: CGFloat, delay: Double = 0) {
        self.id = id
        self.emoji = emoji
        self.xOffset = xOffset
        self.delay = delay
    }
}

public enum CapCaptureMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case display = "display"
    case window = "window"
    case area = "area"
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .display: return "Full Display"
        case .window: return "Specific Window"
        case .area: return "Custom Area"
        }
    }
    
    public var iconName: String {
        switch self {
        case .display: return "display"
        case .window: return "macwindow"
        case .area: return "crop"
        }
    }
}

public enum CapAspectRatio: String, CaseIterable, Identifiable, Codable, Sendable {
    case native = "Original"
    case ratio16x9 = "16:9 Wide"
    case ratio9x16 = "9:16 Reels"
    case ratio1x1 = "1:1 Square"
    case ratio4x3 = "4:3 Deck"
    
    public var id: String { rawValue }
    
    public func targetRenderSize(sourceWidth: CGFloat, sourceHeight: CGFloat) -> CGSize {
        let maxLongEdge: CGFloat = 1920.0
        let rawSize: CGSize
        switch self {
        case .native:
            let scale = min(1.0, maxLongEdge / max(sourceWidth, sourceHeight, 1))
            rawSize = CGSize(width: max(640, sourceWidth * scale), height: max(480, sourceHeight * scale))
        case .ratio16x9:
            rawSize = CGSize(width: 1920, height: 1080)
        case .ratio9x16:
            rawSize = CGSize(width: 1080, height: 1920)
        case .ratio1x1:
            rawSize = CGSize(width: 1080, height: 1080)
        case .ratio4x3:
            rawSize = CGSize(width: 1440, height: 1080)
        }
        // H.264/HEVC requires even dimensions
        let evenW = max(2, Int(rawSize.width) & ~1)
        let evenH = max(2, Int(rawSize.height) & ~1)
        return CGSize(width: CGFloat(evenW), height: CGFloat(evenH))
    }
}

public enum CapStudioBackdrop: String, CaseIterable, Identifiable, Codable, Sendable {
    case sonomaDusk = "Sonoma Dusk"
    case hyperViolet = "Hyper Violet"
    case oceanicTeal = "Oceanic Teal"
    case midnightMesh = "Midnight Mesh"
    case emeraldAurora = "Emerald Aurora"
    case solarAmber = "Solar Amber"
    case cleanSlate = "Clean Slate"
    case pitchBlack = "Pitch Black"
    case customColor = "Custom Color"
    
    public var id: String { rawValue }
    
    public var gradientColors: (topLeft: (CGFloat, CGFloat, CGFloat), bottomRight: (CGFloat, CGFloat, CGFloat)) {
        switch self {
        case .sonomaDusk:
            return ((0.96, 0.44, 0.36), (0.34, 0.16, 0.56))
        case .hyperViolet:
            return ((0.44, 0.22, 0.96), (0.14, 0.62, 0.96))
        case .oceanicTeal:
            return ((0.06, 0.55, 0.72), (0.04, 0.16, 0.36))
        case .midnightMesh:
            return ((0.12, 0.14, 0.24), (0.05, 0.06, 0.10))
        case .emeraldAurora:
            return ((0.08, 0.72, 0.52), (0.06, 0.24, 0.46))
        case .solarAmber:
            return ((0.98, 0.66, 0.18), (0.78, 0.20, 0.36))
        case .cleanSlate:
            return ((0.88, 0.90, 0.94), (0.72, 0.77, 0.85))
        case .pitchBlack:
            return ((0.03, 0.03, 0.04), (0.02, 0.02, 0.02))
        case .customColor:
            return ((0.22, 0.44, 0.92), (0.14, 0.16, 0.32))
        }
    }
    
    public var previewGradient: LinearGradient {
        let g = gradientColors
        return LinearGradient(
            colors: [
                Color(red: Double(g.topLeft.0), green: Double(g.topLeft.1), blue: Double(g.topLeft.2)),
                Color(red: Double(g.bottomRight.0), green: Double(g.bottomRight.1), blue: Double(g.bottomRight.2))
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public enum CapSpringSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case cinematic = "Slow Cinematic"
    case balanced = "Balanced Cap"
    case snappy = "Snappy"
    
    public var id: String { rawValue }
    
    public var physicsParams: (stiffness: Double, damping: Double, cursorSmoothRate: Double) {
        switch self {
        case .cinematic: return (45.0, 13.5, 10.0)
        case .balanced: return (85.0, 18.5, 16.0)
        case .snappy: return (145.0, 24.0, 24.0)
        }
    }
}

public enum CapWebcamCorner: String, CaseIterable, Identifiable, Codable, Sendable {
    case bottomLeft = "Bottom Left"
    case bottomRight = "Bottom Right"
    case topLeft = "Top Left"
    case topRight = "Top Right"
    
    public var id: String { rawValue }
}

public enum CapWebcamShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case circle = "Circle"
    case roundedSquare = "Rounded"
    
    public var id: String { rawValue }
}

public enum CapWebcamSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    
    public var id: String { rawValue }
    
    public var ratioOfCanvasHeight: CGFloat {
        switch self {
        case .small: return 0.16
        case .medium: return 0.22
        case .large: return 0.29
        }
    }
}

public enum CapCursorRippleColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case cyan = "Cyan"
    case coral = "Coral"
    case gold = "Amber"
    case green = "Emerald"
    
    public var id: String { rawValue }
    
    public var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .cyan: return (0.18, 0.85, 1.0)
        case .coral: return (1.0, 0.34, 0.42)
        case .gold: return (1.0, 0.78, 0.22)
        case .green: return (0.24, 0.92, 0.56)
        }
    }
    
    public var swiftUIColor: Color {
        let c = rgb
        return Color(red: Double(c.0), green: Double(c.1), blue: Double(c.2))
    }
}

// MARK: - Telemetry & Zoom Timeline Models

public struct CapCursorSample: Codable, Sendable {
    public let time: TimeInterval
    /// Normalized [0, 1] in CoreImage coordinates (0 = left/bottom, 1 = right/top)
    public let normX: Double
    public let normY: Double
    public let isLeftDown: Bool
    public let isRightDown: Bool
    
    public init(time: TimeInterval, normX: Double, normY: Double, isLeftDown: Bool, isRightDown: Bool) {
        self.time = time
        self.normX = normX
        self.normY = normY
        self.isLeftDown = isLeftDown
        self.isRightDown = isRightDown
    }
}

public struct CapClickEvent: Codable, Identifiable, Sendable {
    public let id: UUID
    public let time: TimeInterval
    /// Normalized [0, 1] in CoreImage coordinates (0 = left/bottom, 1 = right/top)
    public let normX: Double
    public let normY: Double
    public let isRightClick: Bool
    
    public init(id: UUID = UUID(), time: TimeInterval, normX: Double, normY: Double, isRightClick: Bool = false) {
        self.id = id
        self.time = time
        self.normX = normX
        self.normY = normY
        self.isRightClick = isRightClick
    }
}

public struct CapZoomSegment: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var targetX: Double
    public var targetY: Double
    public var zoomLevel: Double
    public var followCursor: Bool
    public var isManualCue: Bool
    
    public init(
        id: UUID = UUID(),
        startTime: TimeInterval,
        endTime: TimeInterval,
        targetX: Double,
        targetY: Double,
        zoomLevel: Double = 2.0,
        followCursor: Bool = true,
        isManualCue: Bool = false
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.targetX = targetX
        self.targetY = targetY
        self.zoomLevel = zoomLevel
        self.followCursor = followCursor
        self.isManualCue = isManualCue
    }
}

// MARK: - Studio Editor Configuration

public struct CapStudioConfig: Codable, Equatable, Sendable {
    public var aspectRatio: CapAspectRatio = .ratio16x9
    public var backdrop: CapStudioBackdrop = .sonomaDusk
    public var customBgRed: Double = 0.22
    public var customBgGreen: Double = 0.44
    public var customBgBlue: Double = 0.92
    
    public var paddingPercent: Double = 0.085
    public var cornerRadius: Double = 18.0
    public var shadowIntensity: Double = 0.72
    public var bezelHighlight: Bool = true
    
    // Auto-Zoom & Cursor
    public var autoZoomEnabled: Bool = true
    public var defaultZoomDepth: Double = 2.1
    public var springSpeed: CapSpringSpeed = .balanced
    public var cursorSmoothingEnabled: Bool = true
    public var useCustomVectorCursor: Bool = true
    public var cursorScale: Double = 1.45
    public var showClickRipples: Bool = true
    public var rippleColor: CapCursorRippleColor = .cyan
    public var cursorHaloGlow: Bool = true
    
    // Webcam PIP
    public var showWebcamPIP: Bool = true
    public var webcamCorner: CapWebcamCorner = .bottomLeft
    public var webcamShape: CapWebcamShape = .circle
    public var webcamSize: CapWebcamSize = .medium
    public var mirrorWebcam: Bool = true
    public var webcamFilter: LoomCameraFilter = .natural
    public var webcamRingColor: LoomRingColor = .coral
    
    // Audio Mix
    public var systemAudioVolume: Double = 1.0
    public var micAudioVolume: Double = 1.0
    
    // Trim
    public var trimStart: TimeInterval = 0.0
    public var trimEnd: TimeInterval = 0.0
    
    public init() {}
    
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CapStudioConfig()
        aspectRatio = try c.decodeIfPresent(CapAspectRatio.self, forKey: .aspectRatio) ?? d.aspectRatio
        backdrop = try c.decodeIfPresent(CapStudioBackdrop.self, forKey: .backdrop) ?? d.backdrop
        customBgRed = try c.decodeIfPresent(Double.self, forKey: .customBgRed) ?? d.customBgRed
        customBgGreen = try c.decodeIfPresent(Double.self, forKey: .customBgGreen) ?? d.customBgGreen
        customBgBlue = try c.decodeIfPresent(Double.self, forKey: .customBgBlue) ?? d.customBgBlue
        paddingPercent = try c.decodeIfPresent(Double.self, forKey: .paddingPercent) ?? d.paddingPercent
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? d.cornerRadius
        shadowIntensity = try c.decodeIfPresent(Double.self, forKey: .shadowIntensity) ?? d.shadowIntensity
        bezelHighlight = try c.decodeIfPresent(Bool.self, forKey: .bezelHighlight) ?? d.bezelHighlight
        autoZoomEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoZoomEnabled) ?? d.autoZoomEnabled
        defaultZoomDepth = try c.decodeIfPresent(Double.self, forKey: .defaultZoomDepth) ?? d.defaultZoomDepth
        springSpeed = try c.decodeIfPresent(CapSpringSpeed.self, forKey: .springSpeed) ?? d.springSpeed
        cursorSmoothingEnabled = try c.decodeIfPresent(Bool.self, forKey: .cursorSmoothingEnabled) ?? d.cursorSmoothingEnabled
        useCustomVectorCursor = try c.decodeIfPresent(Bool.self, forKey: .useCustomVectorCursor) ?? d.useCustomVectorCursor
        cursorScale = try c.decodeIfPresent(Double.self, forKey: .cursorScale) ?? d.cursorScale
        showClickRipples = try c.decodeIfPresent(Bool.self, forKey: .showClickRipples) ?? d.showClickRipples
        rippleColor = try c.decodeIfPresent(CapCursorRippleColor.self, forKey: .rippleColor) ?? d.rippleColor
        cursorHaloGlow = try c.decodeIfPresent(Bool.self, forKey: .cursorHaloGlow) ?? d.cursorHaloGlow
        showWebcamPIP = try c.decodeIfPresent(Bool.self, forKey: .showWebcamPIP) ?? d.showWebcamPIP
        webcamCorner = try c.decodeIfPresent(CapWebcamCorner.self, forKey: .webcamCorner) ?? d.webcamCorner
        webcamShape = try c.decodeIfPresent(CapWebcamShape.self, forKey: .webcamShape) ?? d.webcamShape
        webcamSize = try c.decodeIfPresent(CapWebcamSize.self, forKey: .webcamSize) ?? d.webcamSize
        mirrorWebcam = try c.decodeIfPresent(Bool.self, forKey: .mirrorWebcam) ?? d.mirrorWebcam
        webcamFilter = try c.decodeIfPresent(LoomCameraFilter.self, forKey: .webcamFilter) ?? d.webcamFilter
        webcamRingColor = try c.decodeIfPresent(LoomRingColor.self, forKey: .webcamRingColor) ?? d.webcamRingColor
        systemAudioVolume = try c.decodeIfPresent(Double.self, forKey: .systemAudioVolume) ?? d.systemAudioVolume
        micAudioVolume = try c.decodeIfPresent(Double.self, forKey: .micAudioVolume) ?? d.micAudioVolume
        trimStart = try c.decodeIfPresent(TimeInterval.self, forKey: .trimStart) ?? d.trimStart
        trimEnd = try c.decodeIfPresent(TimeInterval.self, forKey: .trimEnd) ?? d.trimEnd
    }
}

public struct CapRecordingMetadata: Codable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var screenWidth: Double
    public var screenHeight: Double
    public var duration: TimeInterval
    public var capturedOSCursor: Bool
    public var cursorSamples: [CapCursorSample]
    public var clickEvents: [CapClickEvent]
    public var zoomSegments: [CapZoomSegment]
    public var studioConfig: CapStudioConfig
    
    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        screenWidth: Double,
        screenHeight: Double,
        duration: TimeInterval,
        capturedOSCursor: Bool,
        cursorSamples: [CapCursorSample],
        clickEvents: [CapClickEvent],
        zoomSegments: [CapZoomSegment],
        studioConfig: CapStudioConfig
    ) {
        self.id = id
        self.createdAt = createdAt
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.duration = duration
        self.capturedOSCursor = capturedOSCursor
        self.cursorSamples = cursorSamples
        self.clickEvents = clickEvents
        self.zoomSegments = zoomSegments
        self.studioConfig = studioConfig
    }
}

public struct CapRecordingProject: Identifiable, Sendable {
    public let id: UUID
    public let folderURL: URL
    public let screenVideoURL: URL
    public let micAudioURL: URL?
    public let webcamVideoURL: URL?
    public let metadataURL: URL
    public var metadata: CapRecordingMetadata
    
    public init(
        folderURL: URL,
        screenVideoURL: URL,
        micAudioURL: URL?,
        webcamVideoURL: URL?,
        metadataURL: URL,
        metadata: CapRecordingMetadata
    ) {
        self.id = metadata.id
        self.folderURL = folderURL
        self.screenVideoURL = screenVideoURL
        self.micAudioURL = micAudioURL
        self.webcamVideoURL = webcamVideoURL
        self.metadataURL = metadataURL
        self.metadata = metadata
    }
    
    public func saveMetadata() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(metadata) {
            try? data.write(to: metadataURL, options: [.atomic])
        }
    }
    
    public static func load(from folderURL: URL) -> CapRecordingProject? {
        let metadataURL = folderURL.appendingPathComponent("telemetry.json")
        let screenURL = folderURL.appendingPathComponent("screen.mov")
        guard FileManager.default.fileExists(atPath: metadataURL.path),
              FileManager.default.fileExists(atPath: screenURL.path),
              let data = try? Data(contentsOf: metadataURL),
              let meta = try? JSONDecoder().decode(CapRecordingMetadata.self, from: data) else {
            return nil
        }
        let micURL = folderURL.appendingPathComponent("mic.m4a")
        let webcamURL = folderURL.appendingPathComponent("webcam.mov")
        return CapRecordingProject(
            folderURL: folderURL,
            screenVideoURL: screenURL,
            micAudioURL: FileManager.default.fileExists(atPath: micURL.path) ? micURL : nil,
            webcamVideoURL: FileManager.default.fileExists(atPath: webcamURL.path) ? webcamURL : nil,
            metadataURL: metadataURL,
            metadata: meta
        )
    }
}

public struct CapWindowChoice: Identifiable, Hashable, Sendable {
    public let id: UInt32
    public let title: String
    public let appName: String
    public let frame: CGRect
    
    public var displayTitle: String {
        if title.isEmpty { return appName }
        return "\(appName) — \(title)"
    }
}
