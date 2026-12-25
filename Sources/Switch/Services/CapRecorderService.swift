import Foundation
import Cocoa
import AVFoundation
import ScreenCaptureKit
import CoreMedia
import CoreImage
import SwiftUI

public extension Notification.Name {
    static let capRecorderStateDidChange = Notification.Name("SwitchCapRecorderStateDidChange")
    static let capRecorderTick = Notification.Name("SwitchCapRecorderTick")
}

// MARK: - Non-Capturing Floating Panel

public final class CapNonCapturingPanel: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

// MARK: - Webcam Delegate

private final class CapWebcamMovieDelegate: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    var onFinished: ((URL?) -> Void)?
    
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let code = (error as NSError?)?.code ?? 0
        if error == nil || code == 0 {
            onFinished?(outputFileURL)
        } else {
            onFinished?(nil)
        }
    }
}

// MARK: - Cap Recorder Service Singleton

public final class CapRecorderService: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public static let shared = CapRecorderService()
    
    // MARK: - Published UI & Session State
    @Published public private(set) var isToolbarVisible: Bool = false
    @Published public private(set) var isCountingDown: Bool = false
    @Published public private(set) var countdownValue: Int = 0
    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isPaused: Bool = false
    @Published public private(set) var recordingDuration: TimeInterval = 0
    @Published public private(set) var formattedDuration: String = "00:00"
    @Published public private(set) var clicksCapturedCount: Int = 0
    @Published public private(set) var manualCuesCount: Int = 0
    @Published public private(set) var statusBanner: String? = nil
    @Published public private(set) var hasScreenPermission: Bool = false
    
    // Capture Configuration
    @Published public var captureMode: CapCaptureMode = .display {
        didSet { UserDefaults.standard.set(captureMode.rawValue, forKey: keyCaptureMode) }
    }
    @Published public var captureSystemAudio: Bool = true {
        didSet { UserDefaults.standard.set(captureSystemAudio, forKey: keySystemAudio) }
    }
    @Published public var captureMicrophone: Bool = true {
        didSet { UserDefaults.standard.set(captureMicrophone, forKey: keyMicrophone) }
    }
    @Published public var captureWebcamPIP: Bool = false {
        didSet {
            UserDefaults.standard.set(captureWebcamPIP, forKey: keyWebcamPIP)
            updateLiveWebcamState()
        }
    }
    @Published public var hideOSCursorForCapStyle: Bool = true {
        didSet { UserDefaults.standard.set(hideOSCursorForCapStyle, forKey: keyHideOSCursor) }
    }
    @Published public var autoZoomEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoZoomEnabled, forKey: keyAutoZoom) }
    }
    @Published public var frameRate: Int = 60 {
        didSet { UserDefaults.standard.set(frameRate, forKey: keyFPS) }
    }
    @Published public var countdownSeconds: Int = 3 {
        didSet { UserDefaults.standard.set(countdownSeconds, forKey: keyCountdown) }
    }
    
    // Sources & Projects
    @Published public var availableDisplays: [(id: CGDirectDisplayID, name: String, frame: CGRect)] = []
    @Published public var selectedDisplayID: CGDirectDisplayID = CGMainDisplayID()
    @Published public var availableWindows: [CapWindowChoice] = []
    @Published public var selectedWindow: CapWindowChoice? = nil
    @Published public var selectedAreaRectQuartz: CGRect? = nil
    
    @Published public private(set) var recentProjects: [CapRecordingProject] = []
    @Published public var activeEditorProject: CapRecordingProject? = nil
    
    // MARK: - Internal Capture Properties
    private var scStream: SCStream?
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var systemAudioInput: AVAssetWriterInput?
    
    private let writerQueue = DispatchQueue(label: "com.armank.switch.capWriterQueue")
    private let cameraQueue = DispatchQueue(label: "com.armank.switch.capCameraQueue")
    private let telemetryLock = NSLock()
    
    // Session Timing & Telemetry
    private var isWriterSessionStarted: Bool = false
    private var firstSampleWallClock: TimeInterval = 0
    private var pausedTotalDuration: TimeInterval = 0
    private var pauseStartWallClock: TimeInterval = 0
    private var baseMediaPTS: CMTime? = nil
    private var lastVideoPTS: CMTime = .zero
    
    private var activeProjectFolder: URL?
    private var activeScreenURL: URL?
    private var activeMicURL: URL?
    private var activeWebcamURL: URL?
    private var activeCaptureRectQuartz: CGRect = .zero
    private var activeCapturePixelSize: CGSize = CGSize(width: 1920, height: 1080)
    private var activeWindowIDToTrack: CGWindowID? = nil
    private var recordedOSCursor: Bool = false
    
    private var cursorSamples: [CapCursorSample] = []
    private var clickEvents: [CapClickEvent] = []
    private var manualZoomSegments: [CapZoomSegment] = []
    private var prevLeftDown: Bool = false
    private var prevRightDown: Bool = false
    
    // Mic & Webcam Capture
    private var micRecorder: AVAudioRecorder?
    private var webcamSession: AVCaptureSession?
    private var webcamOutput: AVCaptureMovieFileOutput?
    private var webcamDelegate: CapWebcamMovieDelegate?
    private var webcamDidFinishRecording: Bool = false
    
    // Timers & Monitors
    private var uiTimer: Timer?
    private var telemetryTimer: Timer?
    private var countdownTimer: Timer?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?
    
    // Floating Panels
    private var toolbarPanel: CapNonCapturingPanel?
    private var countdownPanel: CapNonCapturingPanel?
    private var webcamPanel: CapNonCapturingPanel?
    private var areaSelectorWindow: NSWindow?
    private var studioWindow: NSWindow?
    
    // Keys
    private let keyCaptureMode = "switch.cap.captureMode"
    private let keySystemAudio = "switch.cap.systemAudio"
    private let keyMicrophone = "switch.cap.microphone"
    private let keyWebcamPIP = "switch.cap.webcamPIP"
    private let keyHideOSCursor = "switch.cap.hideOSCursor"
    private let keyAutoZoom = "switch.cap.autoZoom"
    private let keyFPS = "switch.cap.fps"
    private let keyCountdown = "switch.cap.countdown"
    
    public var statusSubtitle: String {
        if isRecording {
            return isPaused ? "Paused · \(formattedDuration)" : "REC \(formattedDuration)"
        }
        if isCountingDown {
            return "Starting \(countdownValue)..."
        }
        if isToolbarVisible {
            return "Studio Bar Open"
        }
        if let last = recentProjects.first {
            let secs = Int(last.metadata.duration)
            return "Ready · Last \(secs)s"
        }
        return "Auto-Zoom Studio"
    }
    
    private override init() {
        super.init()
        loadPreferences()
        refreshPermissions()
        reloadRecentProjects()
    }
    
    // MARK: - Preferences & Storage
    
    private func loadPreferences() {
        if let modeRaw = UserDefaults.standard.string(forKey: keyCaptureMode),
           let mode = CapCaptureMode(rawValue: modeRaw) {
            self.captureMode = mode
        }
        if UserDefaults.standard.object(forKey: keySystemAudio) != nil {
            self.captureSystemAudio = UserDefaults.standard.bool(forKey: keySystemAudio)
        }
        if UserDefaults.standard.object(forKey: keyMicrophone) != nil {
            self.captureMicrophone = UserDefaults.standard.bool(forKey: keyMicrophone)
        }
        if UserDefaults.standard.object(forKey: keyWebcamPIP) != nil {
            self.captureWebcamPIP = UserDefaults.standard.bool(forKey: keyWebcamPIP)
        }
        if UserDefaults.standard.object(forKey: keyHideOSCursor) != nil {
            self.hideOSCursorForCapStyle = UserDefaults.standard.bool(forKey: keyHideOSCursor)
        }
        if UserDefaults.standard.object(forKey: keyAutoZoom) != nil {
            self.autoZoomEnabled = UserDefaults.standard.bool(forKey: keyAutoZoom)
        }
        let savedFPS = UserDefaults.standard.integer(forKey: keyFPS)
        if savedFPS == 30 || savedFPS == 60 {
            self.frameRate = savedFPS
        }
        if UserDefaults.standard.object(forKey: keyCountdown) != nil {
            self.countdownSeconds = UserDefaults.standard.integer(forKey: keyCountdown)
        }
    }
    
    public func projectsRootDirectory() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Movies")
        let dir = movies.appendingPathComponent("Cap Studio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    
    public func reloadRecentProjects() {
        let root = projectsRootDirectory()
        guard let subdirs = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.creationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            DispatchQueue.main.async { self.recentProjects = [] }
            return
        }
        
        var loaded: [CapRecordingProject] = []
        for dir in subdirs {
            if let proj = CapRecordingProject.load(from: dir) {
                loaded.append(proj)
            }
        }
        loaded.sort { $0.metadata.createdAt > $1.metadata.createdAt }
        DispatchQueue.main.async {
            self.recentProjects = loaded
            NotificationCenter.default.post(name: .capRecorderStateDidChange, object: self.isToolbarVisible || self.isRecording)
        }
    }
    
    public func openRecordingsFolder() {
        let url = projectsRootDirectory()
        NSWorkspace.shared.open(url)
    }
    
    @discardableResult
    public func refreshPermissions(promptIfMissing: Bool = false) -> Bool {
        var granted = CGPreflightScreenCaptureAccess()
        if !granted && promptIfMissing {
            granted = CGRequestScreenCaptureAccess()
            if !granted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
        DispatchQueue.main.async {
            self.hasScreenPermission = granted
        }
        return granted
    }
    
    // MARK: - Toolbar Toggle & Control
    
    public func setEnabled(_ enable: Bool) {
        if enable {
            showToolbar()
        } else {
            if isRecording {
                stopRecording(discard: false)
            }
            hideToolbar()
        }
    }
    
    public func toggle() {
        setEnabled(!(isToolbarVisible || isRecording))
    }
    
    public func showToolbar() {
        DispatchQueue.main.async {
            self.refreshPermissions()
            self.refreshAvailableSources()
            self.isToolbarVisible = true
            self.presentToolbarPanel()
            self.updateLiveWebcamState()
            NotificationCenter.default.post(name: .capRecorderStateDidChange, object: true)
        }
    }
    
    public func hideToolbar() {
        DispatchQueue.main.async {
            guard !self.isRecording && !self.isCountingDown else { return }
            self.isToolbarVisible = false
            self.toolbarPanel?.orderOut(nil)
            self.stopWebcamPreview()
            NotificationCenter.default.post(name: .capRecorderStateDidChange, object: false)
        }
    }
    
    // MARK: - Discover Displays & Windows
    
    public func refreshAvailableSources() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let ownPID = ProcessInfo.processInfo.processIdentifier
                
                let displays: [(id: CGDirectDisplayID, name: String, frame: CGRect)] = content.displays.enumerated().map { idx, d in
                    (d.displayID, idx == 0 ? "Built-in / Main Display" : "Display \(idx + 1)", d.frame)
                }
                
                let wins: [CapWindowChoice] = content.windows.compactMap { w in
                    guard let owner = w.owningApplication,
                          owner.processID != ownPID,
                          w.frame.width >= 180,
                          w.frame.height >= 120,
                          w.windowLayer == 0 else {
                        return nil
                    }
                    let appName = owner.applicationName
                    if appName == "Dock" || appName == "Window Server" || appName == "Control Center" {
                        return nil
                    }
                    return CapWindowChoice(
                        id: w.windowID,
                        title: w.title ?? "",
                        appName: appName,
                        frame: w.frame
                    )
                }
                
                DispatchQueue.main.async {
                    self.availableDisplays = displays
                    if !displays.contains(where: { $0.id == self.selectedDisplayID }), let first = displays.first {
                        self.selectedDisplayID = first.id
                    }
                    self.availableWindows = wins
                    if let current = self.selectedWindow, !wins.contains(where: { $0.id == current.id }) {
                        self.selectedWindow = wins.first
                    } else if self.selectedWindow == nil {
                        self.selectedWindow = wins.first
                    }
                }
            } catch {
                // Screen Recording permission might still be ungranted
            }
        }
    }
    
    // MARK: - Area Selection Overlay
    
    public func beginAreaSelectionAndStart(autoStartRecording: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.areaSelectorWindow?.close()
            guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
            
            let win = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.level = .screenSaver
            win.ignoresMouseEvents = false
            win.hasShadow = false
            win.sharingType = .none
            
            let overlay = CapAreaSelectionView(
                screenFrame: screen.frame,
                onConfirm: { [weak self] cocoaRect in
                    guard let self = self else { return }
                    self.areaSelectorWindow?.close()
                    self.areaSelectorWindow = nil
                    
                    // Convert Cocoa bottom-left to Quartz top-left coordinates
                    let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
                    let quartzRect = CGRect(
                        x: cocoaRect.minX,
                        y: primaryH - cocoaRect.maxY,
                        width: cocoaRect.width,
                        height: cocoaRect.height
                    )
                    self.selectedAreaRectQuartz = quartzRect
                    self.captureMode = .area
                    
                    if autoStartRecording {
                        self.startRecordingSequence()
                    }
                },
                onCancel: { [weak self] in
                    self?.areaSelectorWindow?.close()
                    self?.areaSelectorWindow = nil
                }
            )
            win.contentView = NSHostingView(rootView: overlay)
            self.areaSelectorWindow = win
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    
    // MARK: - Start / Countdown / Stop Recording Flow
    
    public func startRecordingSequence() {
        guard !isRecording && !isCountingDown else { return }
        
        guard refreshPermissions(promptIfMissing: true) else {
            showTransientBanner("Grant Screen Recording permission in System Settings, then try again.")
            return
        }
        
        if captureMode == .area && selectedAreaRectQuartz == nil {
            beginAreaSelectionAndStart(autoStartRecording: true)
            return
        }
        
        if !isToolbarVisible {
            showToolbar()
        }
        
        if countdownSeconds <= 0 {
            beginActualRecording()
            return
        }
        
        isCountingDown = true
        countdownValue = countdownSeconds
        presentCountdownPanel()
        NSSound(named: "Tink")?.play()
        
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            self.countdownValue -= 1
            if self.countdownValue > 0 {
                NSSound(named: "Tink")?.play()
            } else {
                timer.invalidate()
                self.countdownTimer = nil
                self.isCountingDown = false
                self.countdownPanel?.orderOut(nil)
                self.beginActualRecording()
            }
        }
    }
    
    public func skipCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        isCountingDown = false
        countdownPanel?.orderOut(nil)
        beginActualRecording()
    }
    
    private func beginActualRecording() {
        guard !isRecording else { return }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let folderName = "Cap_\(formatter.string(from: Date()))"
        let projectDir = projectsRootDirectory().appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        
        let screenURL = projectDir.appendingPathComponent("screen.mov")
        let micURL = projectDir.appendingPathComponent("mic.m4a")
        let webcamURL = projectDir.appendingPathComponent("webcam.mov")
        
        self.activeProjectFolder = projectDir
        self.activeScreenURL = screenURL
        self.activeMicURL = captureMicrophone ? micURL : nil
        self.activeWebcamURL = captureWebcamPIP ? webcamURL : nil
        self.recordedOSCursor = !hideOSCursorForCapStyle
        
        telemetryLock.lock()
        cursorSamples = []
        clickEvents = []
        manualZoomSegments = []
        prevLeftDown = false
        prevRightDown = false
        telemetryLock.unlock()
        
        clicksCapturedCount = 0
        manualCuesCount = 0
        recordingDuration = 0
        formattedDuration = "00:00"
        isPaused = false
        pausedTotalDuration = 0
        pauseStartWallClock = 0
        firstSampleWallClock = ProcessInfo.processInfo.systemUptime
        isWriterSessionStarted = false
        baseMediaPTS = nil
        lastVideoPTS = .zero
        
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let ownPID = ProcessInfo.processInfo.processIdentifier
                let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
                
                let filter: SCContentFilter
                let targetDisplay: SCDisplay
                if let matchedDisplay = content.displays.first(where: { $0.displayID == self.selectedDisplayID }) ?? content.displays.first {
                    targetDisplay = matchedDisplay
                } else {
                    throw NSError(domain: "CapRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "No display available"])
                }
                
                var captureRectQuartz = targetDisplay.frame
                var sourceRectInDisplay: CGRect? = nil
                var trackWindowID: CGWindowID? = nil
                let scaleFactor = CGFloat(NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == targetDisplay.displayID })?.backingScaleFactor ?? 2.0)
                
                switch self.captureMode {
                case .display:
                    filter = SCContentFilter(display: targetDisplay, excludingWindows: ownWindows)
                    
                case .window:
                    if let targetWinID = self.selectedWindow?.id,
                       let scWin = content.windows.first(where: { $0.windowID == targetWinID }) {
                        filter = SCContentFilter(desktopIndependentWindow: scWin)
                        captureRectQuartz = scWin.frame
                        trackWindowID = scWin.windowID
                    } else {
                        filter = SCContentFilter(display: targetDisplay, excludingWindows: ownWindows)
                    }
                    
                case .area:
                    filter = SCContentFilter(display: targetDisplay, excludingWindows: ownWindows)
                    if let areaQuartz = self.selectedAreaRectQuartz {
                        // Compute local display coordinates
                        let localRect = CGRect(
                            x: max(0, areaQuartz.minX - targetDisplay.frame.minX),
                            y: max(0, areaQuartz.minY - targetDisplay.frame.minY),
                            width: min(targetDisplay.frame.width, areaQuartz.width),
                            height: min(targetDisplay.frame.height, areaQuartz.height)
                        )
                        if localRect.width >= 80 && localRect.height >= 80 {
                            sourceRectInDisplay = localRect
                            captureRectQuartz = areaQuartz
                        }
                    }
                }
                
                // Calculate even pixel dimensions (capped smoothly up to 2560px long edge for 60fps smoothness)
                let rawPxW = captureRectQuartz.width * scaleFactor
                let rawPxH = captureRectQuartz.height * scaleFactor
                let capScale = min(1.0, 2560.0 / max(1, max(rawPxW, rawPxH)))
                let pixelW = max(128, (Int(rawPxW * capScale)) & ~1)
                let pixelH = max(128, (Int(rawPxH * capScale)) & ~1)
                
                let streamConfig = SCStreamConfiguration()
                streamConfig.width = pixelW
                streamConfig.height = pixelH
                streamConfig.pixelFormat = kCVPixelFormatType_32BGRA
                streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(self.frameRate))
                streamConfig.showsCursor = self.recordedOSCursor
                streamConfig.capturesAudio = self.captureSystemAudio
                streamConfig.sampleRate = 48000
                streamConfig.channelCount = 2
                streamConfig.queueDepth = 6
                if let srcRect = sourceRectInDisplay {
                    streamConfig.sourceRect = srcRect
                }
                
                self.activeCaptureRectQuartz = captureRectQuartz
                self.activeCapturePixelSize = CGSize(width: pixelW, height: pixelH)
                self.activeWindowIDToTrack = trackWindowID
                
                try self.setupAssetWriter(
                    outputURL: screenURL,
                    width: pixelW,
                    height: pixelH,
                    withSystemAudio: self.captureSystemAudio
                )
                
                let stream = SCStream(filter: filter, configuration: streamConfig, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.writerQueue)
                if self.captureSystemAudio {
                    try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.writerQueue)
                }
                try await stream.startCapture()
                self.scStream = stream
                
                DispatchQueue.main.async {
                    self.firstSampleWallClock = ProcessInfo.processInfo.systemUptime
                    self.isRecording = true
                    self.startActiveMicIfNeeded(url: micURL)
                    self.startActiveWebcamIfNeeded(url: webcamURL)
                    self.startTimersAndMonitors()
                    NSSound(named: "Blow")?.play()
                    NotificationCenter.default.post(name: .capRecorderStateDidChange, object: true)
                }
            } catch {
                DispatchQueue.main.async {
                    self.showTransientBanner("Recording failed: \(error.localizedDescription)")
                    self.cleanupFailedRecording()
                }
            }
        }
    }
    
    private func setupAssetWriter(outputURL: URL, width: Int, height: Int, withSystemAudio: Bool) throws {
        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 16_000_000,
                AVVideoMaxKeyFrameIntervalKey: frameRate,
                AVVideoExpectedSourceFrameRateKey: frameRate
            ]
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        
        let adaptorAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: vInput,
            sourcePixelBufferAttributes: adaptorAttrs
        )
        
        if writer.canAdd(vInput) {
            writer.add(vInput)
        }
        
        var aInput: AVAssetWriterInput? = nil
        if withSystemAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let sysInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            sysInput.expectsMediaDataInRealTime = true
            if writer.canAdd(sysInput) {
                writer.add(sysInput)
                aInput = sysInput
            }
        }
        
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "CapRecorder", code: -2, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start"])
        }
        
        self.assetWriter = writer
        self.videoInput = vInput
        self.pixelBufferAdaptor = adaptor
        self.systemAudioInput = aInput
    }
    
    // MARK: - Active Elapsed Time & Pause / Resume
    
    private func currentActiveElapsed() -> TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime
        let ongoingPause = isPaused ? (now - pauseStartWallClock) : 0
        return max(0, now - firstSampleWallClock - pausedTotalDuration - ongoingPause)
    }
    
    public func pauseRecording() {
        guard isRecording && !isPaused else { return }
        isPaused = true
        pauseStartWallClock = ProcessInfo.processInfo.systemUptime
        micRecorder?.pause()
        webcamOutput?.pauseRecording()
        NSSound(named: "Tink")?.play()
        NotificationCenter.default.post(name: .capRecorderStateDidChange, object: true)
    }
    
    public func resumeRecording() {
        guard isRecording && isPaused else { return }
        let now = ProcessInfo.processInfo.systemUptime
        pausedTotalDuration += max(0, now - pauseStartWallClock)
        pauseStartWallClock = 0
        isPaused = false
        micRecorder?.record()
        webcamOutput?.resumeRecording()
        NSSound(named: "Pop")?.play()
        NotificationCenter.default.post(name: .capRecorderStateDidChange, object: true)
    }
    
    public func addManualZoomCue() {
        guard isRecording && !isPaused else { return }
        let t = currentActiveElapsed()
        let pt = sampleCurrentNormalizedCursor()
        let cue = CapZoomSegment(
            startTime: max(0, t - 0.1),
            endTime: t + 2.4,
            targetX: pt.x,
            targetY: pt.y,
            zoomLevel: 2.2,
            followCursor: true,
            isManualCue: true
        )
        telemetryLock.lock()
        manualZoomSegments.append(cue)
        telemetryLock.unlock()
        manualCuesCount += 1
        NSSound(named: "Tink")?.play()
    }
    
    // MARK: - Stop & Finalize Project
    
    public func stopRecording(discard: Bool = false) {
        guard isRecording else { return }
        
        let finalDuration = max(0.2, currentActiveElapsed())
        isRecording = false
        isPaused = false
        stopTimersAndMonitors()
        
        micRecorder?.stop()
        micRecorder = nil
        
        let camFinishGroup = DispatchGroup()
        if let out = webcamOutput, out.isRecording {
            camFinishGroup.enter()
            webcamDelegate?.onFinished = { _ in
                camFinishGroup.leave()
            }
            out.stopRecording()
        }
        
        let capturedStream = scStream
        scStream = nil
        
        let folderURL = activeProjectFolder
        let screenURL = activeScreenURL
        let micURL = activeMicURL
        let webcamURL = activeWebcamURL
        let osCursorWasCaptured = recordedOSCursor
        let pxSize = activeCapturePixelSize
        let doAutoZoom = autoZoomEnabled
        
        telemetryLock.lock()
        let capturedSamples = cursorSamples
        let capturedClicks = clickEvents
        let capturedManualCues = manualZoomSegments
        telemetryLock.unlock()
        
        NSSound(named: "Hero")?.play()
        
        Task {
            if let s = capturedStream {
                try? await s.stopCapture()
            }
            
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                writerQueue.async {
                    let vIn = self.videoInput
                    let aIn = self.systemAudioInput
                    let writerToFinish = self.assetWriter
                    self.videoInput = nil
                    self.pixelBufferAdaptor = nil
                    self.systemAudioInput = nil
                    self.assetWriter = nil
                    
                    vIn?.markAsFinished()
                    aIn?.markAsFinished()
                    if let w = writerToFinish, self.isWriterSessionStarted && w.status == .writing {
                        w.finishWriting {
                            cont.resume()
                        }
                    } else {
                        writerToFinish?.cancelWriting()
                        cont.resume()
                    }
                }
            }
            
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                camFinishGroup.notify(queue: .main) {
                    cont.resume()
                }
            }
            
            if discard {
                if let folder = folderURL {
                    try? FileManager.default.removeItem(at: folder)
                }
                DispatchQueue.main.async {
                    self.stopWebcamPreviewIfToolbarHidden()
                    NotificationCenter.default.post(name: .capRecorderStateDidChange, object: self.isToolbarVisible)
                }
                return
            }
            
            guard let folder = folderURL,
                  let sURL = screenURL,
                  FileManager.default.fileExists(atPath: sURL.path) else {
                return
            }
            
            // Merge auto-clicked zoom segments with manual zoom cues
            var autoSegs = doAutoZoom
                ? CapStudioCameraBakery.generateZoomSegments(from: capturedClicks, duration: finalDuration, zoomDepth: 2.1)
                : []
            for cue in capturedManualCues {
                autoSegs.append(CapZoomSegment(
                    id: cue.id,
                    startTime: cue.startTime,
                    endTime: min(finalDuration, cue.endTime),
                    targetX: cue.targetX,
                    targetY: cue.targetY,
                    zoomLevel: cue.zoomLevel,
                    followCursor: cue.followCursor,
                    isManualCue: true
                ))
            }
            autoSegs.sort { $0.startTime < $1.startTime }
            
            var studioCfg = CapStudioConfig()
            studioCfg.autoZoomEnabled = doAutoZoom || !capturedManualCues.isEmpty
            studioCfg.trimStart = 0
            studioCfg.trimEnd = finalDuration
            studioCfg.showWebcamPIP = (webcamURL != nil && FileManager.default.fileExists(atPath: webcamURL!.path))
            
            let metadata = CapRecordingMetadata(
                screenWidth: Double(pxSize.width),
                screenHeight: Double(pxSize.height),
                duration: finalDuration,
                capturedOSCursor: osCursorWasCaptured,
                cursorSamples: capturedSamples,
                clickEvents: capturedClicks,
                zoomSegments: autoSegs,
                studioConfig: studioCfg
            )
            
            let validMic = (micURL != nil && FileManager.default.fileExists(atPath: micURL!.path)) ? micURL : nil
            let validCam = (webcamURL != nil && FileManager.default.fileExists(atPath: webcamURL!.path)) ? webcamURL : nil
            let metadataURL = folder.appendingPathComponent("telemetry.json")
            
            let project = CapRecordingProject(
                folderURL: folder,
                screenVideoURL: sURL,
                micAudioURL: validMic,
                webcamVideoURL: validCam,
                metadataURL: metadataURL,
                metadata: metadata
            )
            project.saveMetadata()
            
            DispatchQueue.main.async {
                self.reloadRecentProjects()
                self.stopWebcamPreviewIfToolbarHidden()
                self.openStudioEditor(for: project)
                NotificationCenter.default.post(name: .capRecorderStateDidChange, object: self.isToolbarVisible)
            }
        }
    }
    
    private func cleanupFailedRecording() {
        isRecording = false
        isPaused = false
        stopTimersAndMonitors()
        micRecorder?.stop()
        micRecorder = nil
        if let folder = activeProjectFolder {
            try? FileManager.default.removeItem(at: folder)
        }
        NotificationCenter.default.post(name: .capRecorderStateDidChange, object: isToolbarVisible)
    }
    
    // MARK: - SCStreamOutput Delegate
    
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard isRecording && !isPaused else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        
        switch type {
        case .screen:
            // Validate frame status is complete
            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
               let statusRaw = attachments.first?[.status] as? Int,
               statusRaw != SCFrameStatus.complete.rawValue {
                return
            }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            guard let writer = assetWriter, let vIn = videoInput, let adaptor = pixelBufferAdaptor else { return }
            
            let activeSecs = currentActiveElapsed()
            let pts = CMTime(seconds: max(0.0, activeSecs), preferredTimescale: 600)
            
            if !isWriterSessionStarted {
                writer.startSession(atSourceTime: .zero)
                baseMediaPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                isWriterSessionStarted = true
                lastVideoPTS = .zero
                if vIn.isReadyForMoreMediaData {
                    adaptor.append(pixelBuffer, withPresentationTime: .zero)
                }
            } else {
                // Strictly monotonic PTS
                let safePTS = CMTimeCompare(pts, lastVideoPTS) > 0 ? pts : CMTimeAdd(lastVideoPTS, CMTime(value: 1, timescale: 600))
                if vIn.isReadyForMoreMediaData {
                    adaptor.append(pixelBuffer, withPresentationTime: safePTS)
                    lastVideoPTS = safePTS
                }
            }
            
        case .audio:
            guard isWriterSessionStarted, let aIn = systemAudioInput, aIn.isReadyForMoreMediaData else { return }
            let pts = CMTime(seconds: max(0.0, currentActiveElapsed()), preferredTimescale: 48000)
            if let retimed = retimeAudioSampleBuffer(sampleBuffer, newStartPTS: pts) {
                aIn.append(retimed)
            }
            
        default:
            break
        }
    }
    
    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            if self.isRecording {
                self.stopRecording(discard: false)
            }
        }
    }
    
    private func retimeAudioSampleBuffer(_ sb: CMSampleBuffer, newStartPTS: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return nil }
        var info = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: count, arrayToFill: &info, entriesNeededOut: nil)
        let delta = CMTimeSubtract(newStartPTS, info[0].presentationTimeStamp)
        for i in 0..<count {
            info[i].decodeTimeStamp = .invalid
            info[i].presentationTimeStamp = CMTimeAdd(info[i].presentationTimeStamp, delta)
        }
        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sb,
            sampleTimingEntryCount: count,
            sampleTimingArray: &info,
            sampleBufferOut: &copy
        )
        return status == noErr ? copy : nil
    }
    
    // MARK: - Mic & Webcam Recording Helpers
    
    private func startActiveMicIfNeeded(url: URL) {
        guard captureMicrophone else { return }
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        guard micStatus == .authorized || micStatus == .notDetermined else { return }
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async {
                        guard let self = self, self.isRecording && !self.isPaused else { return }
                        self.startActiveMicIfNeeded(url: url)
                    }
                }
            }
            return
        }
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 128_000
        ]
        if let rec = try? AVAudioRecorder(url: url, settings: settings) {
            rec.prepareToRecord()
            rec.record()
            self.micRecorder = rec
        }
    }
    
    private func updateLiveWebcamState() {
        if captureWebcamPIP && (isToolbarVisible || isRecording) {
            startWebcamPreview()
        } else {
            stopWebcamPreview()
        }
    }
    
    public func getWebcamSession() -> AVCaptureSession? {
        return webcamSession
    }
    
    private func startWebcamPreview() {
        let camStatus = AVCaptureDevice.authorizationStatus(for: .video)
        if camStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async { self?.startWebcamPreview() }
                }
            }
            return
        }
        guard camStatus == .authorized else { return }
        
        if webcamSession == nil {
            let session = AVCaptureSession()
            session.sessionPreset = .medium
            if let dev = AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: dev),
               session.canAddInput(input) {
                session.addInput(input)
                
                let mOut = AVCaptureMovieFileOutput()
                if session.canAddOutput(mOut) {
                    session.addOutput(mOut)
                    self.webcamOutput = mOut
                }
                self.webcamSession = session
                let del = CapWebcamMovieDelegate()
                self.webcamDelegate = del
            }
        }
        
        cameraQueue.async { [weak self] in
            if let s = self?.webcamSession, !s.isRunning {
                s.startRunning()
            }
        }
        presentWebcamBubblePanel()
    }
    
    private func startActiveWebcamIfNeeded(url: URL) {
        guard captureWebcamPIP else { return }
        if webcamSession == nil {
            startWebcamPreview()
        }
        cameraQueue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self, let out = self.webcamOutput, let del = self.webcamDelegate else { return }
            if !out.isRecording {
                try? FileManager.default.removeItem(at: url)
                out.startRecording(to: url, recordingDelegate: del)
            }
        }
    }
    
    private func stopWebcamPreviewIfToolbarHidden() {
        if !isToolbarVisible {
            stopWebcamPreview()
        }
    }
    
    private func stopWebcamPreview() {
        DispatchQueue.main.async {
            self.webcamPanel?.orderOut(nil)
        }
        cameraQueue.async { [weak self] in
            if let s = self?.webcamSession, s.isRunning {
                s.stopRunning()
            }
        }
    }
    
    // MARK: - 60Hz Cursor & Click Telemetry Sampling
    
    private func sampleCurrentNormalizedCursor() -> (x: Double, y: Double) {
        var rect = activeCaptureRectQuartz
        if let winID = activeWindowIDToTrack,
           let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], winID) as? [[String: Any]],
           let bounds = list.first?[kCGWindowBounds as String] as? [String: Any],
           let wx = bounds["X"] as? CGFloat,
           let wy = bounds["Y"] as? CGFloat,
           let ww = bounds["Width"] as? CGFloat,
           let wh = bounds["Height"] as? CGFloat,
           ww > 50, wh > 50 {
            rect = CGRect(x: wx, y: wy, width: ww, height: wh)
            activeCaptureRectQuartz = rect
        }
        
        guard let loc = CGEvent(source: nil)?.location, rect.width > 1, rect.height > 1 else {
            return (0.5, 0.5)
        }
        let nx = max(0.0, min(1.0, (loc.x - rect.minX) / rect.width))
        // Convert Quartz top-left Y to CoreImage bottom-left normalized Y
        let nyTop = (loc.y - rect.minY) / rect.height
        let nyCI = max(0.0, min(1.0, 1.0 - nyTop))
        return (nx, nyCI)
    }
    
    private func startTimersAndMonitors() {
        stopTimersAndMonitors()
        
        // 1. UI Elapsed Clock (2 Hz)
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, self.isRecording else { return }
            let elapsed = self.currentActiveElapsed()
            self.recordingDuration = elapsed
            let mins = Int(elapsed) / 60
            let secs = Int(elapsed) % 60
            self.formattedDuration = String(format: "%02d:%02d", mins, secs)
            NotificationCenter.default.post(name: .capRecorderTick, object: self.formattedDuration)
        }
        
        // 2. High-Frequency 60Hz Cursor & Click Sampler
        let tTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isRecording && !self.isPaused else { return }
            let t = self.currentActiveElapsed()
            let pos = self.sampleCurrentNormalizedCursor()
            let lDown = CGEventSource.buttonState(.combinedSessionState, button: .left)
            let rDown = CGEventSource.buttonState(.combinedSessionState, button: .right)
            
            self.telemetryLock.lock()
            self.cursorSamples.append(CapCursorSample(time: t, normX: pos.x, normY: pos.y, isLeftDown: lDown, isRightDown: rDown))
            let newLeftClick = lDown && !self.prevLeftDown
            let newRightClick = rDown && !self.prevRightDown
            self.prevLeftDown = lDown
            self.prevRightDown = rDown
            
            if newLeftClick || newRightClick {
                // Ignore clicks directly over our Cap floating toolbar pill
                var onToolbar = false
                if let tbFrame = self.toolbarPanel?.frame {
                    let mouseCocoa = NSEvent.mouseLocation
                    if tbFrame.insetBy(dx: -8, dy: -8).contains(mouseCocoa) {
                        onToolbar = true
                    }
                }
                if !onToolbar {
                    self.clickEvents.append(CapClickEvent(time: t, normX: pos.x, normY: pos.y, isRightClick: newRightClick))
                    let count = self.clickEvents.count
                    self.telemetryLock.unlock()
                    DispatchQueue.main.async { self.clicksCapturedCount = count }
                    return
                }
            }
            self.telemetryLock.unlock()
        }
        RunLoop.main.add(tTimer, forMode: .common)
        self.telemetryTimer = tTimer
        
        // 3. Hotkey monitor for Manual Zoom Cue (Command + Option + Z)
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains([.command, .option]) && event.keyCode == 6 {
                DispatchQueue.main.async { self?.addManualZoomCue() }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains([.command, .option]) && event.keyCode == 6 {
                DispatchQueue.main.async { self?.addManualZoomCue() }
                return nil
            }
            return event
        }
    }
    
    private func stopTimersAndMonitors() {
        uiTimer?.invalidate()
        uiTimer = nil
        telemetryTimer?.invalidate()
        telemetryTimer = nil
        if let gm = globalKeyMonitor { NSEvent.removeMonitor(gm); globalKeyMonitor = nil }
        if let lm = localKeyMonitor { NSEvent.removeMonitor(lm); localKeyMonitor = nil }
        if let cm = globalClickMonitor { NSEvent.removeMonitor(cm); globalClickMonitor = nil }
    }
    
    // MARK: - Floating Panels & Windows
    
    private func presentToolbarPanel() {
        if toolbarPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let w: CGFloat = 540
            let h: CGFloat = 58
            let x = screen.visibleFrame.midX - w / 2
            let y = screen.visibleFrame.minY + 26
            
            let panel = CapNonCapturingPanel(
                contentRect: NSRect(x: x, y: y, width: w, height: h),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.sharingType = .none
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: CapRecordingHUDView(service: self))
            toolbarPanel = panel
        }
        toolbarPanel?.orderFrontRegardless()
    }
    
    private func presentCountdownPanel() {
        if countdownPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let size: CGFloat = 140
            let rect = NSRect(x: screen.frame.midX - size / 2, y: screen.frame.midY - size / 2, width: size, height: size)
            let panel = CapNonCapturingPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.sharingType = .none
            panel.ignoresMouseEvents = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: CapCountdownHUDView(service: self))
            countdownPanel = panel
        }
        countdownPanel?.orderFrontRegardless()
    }
    
    private func presentWebcamBubblePanel() {
        if webcamPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let size: CGFloat = 172
            let rect = NSRect(x: screen.visibleFrame.minX + 28, y: screen.visibleFrame.minY + 28, width: size, height: size)
            let panel = CapNonCapturingPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.sharingType = .none
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: CapWebcamBubbleHUDView(service: self))
            webcamPanel = panel
        }
        webcamPanel?.orderFrontRegardless()
    }
    
    public func openStudioEditor(for project: CapRecordingProject? = nil) {
        let target = project ?? recentProjects.first
        guard let proj = target else {
            showToolbar()
            return
        }
        self.activeEditorProject = proj
        
        if let existing = studioWindow {
            existing.contentView = NSHostingView(rootView: CapStudioEditorView(service: self, project: proj))
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let screen = NSScreen.main ?? NSScreen()
        let w = min(1220, screen.visibleFrame.width - 60)
        let h = min(800, screen.visibleFrame.height - 60)
        let win = NSWindow(
            contentRect: NSRect(x: screen.visibleFrame.midX - w / 2, y: screen.visibleFrame.midY - h / 2, width: w, height: h),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Cap Studio • Auto-Zoom Editor"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.minSize = NSSize(width: 960, height: 640)
        win.isReleasedWhenClosed = false
        win.backgroundColor = NSColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        win.contentView = NSHostingView(rootView: CapStudioEditorView(service: self, project: proj))
        
        studioWindow = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    public func deleteProject(_ project: CapRecordingProject) {
        try? FileManager.default.removeItem(at: project.folderURL)
        reloadRecentProjects()
    }
    
    private func showTransientBanner(_ text: String) {
        statusBanner = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            if self?.statusBanner == text {
                self?.statusBanner = nil
            }
        }
    }
}
