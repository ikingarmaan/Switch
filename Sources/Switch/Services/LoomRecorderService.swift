import Foundation
import Cocoa
import AVFoundation
import ScreenCaptureKit
import CoreMedia
import CoreImage
import SwiftUI
import Combine

public extension Notification.Name {
    static let loomRecorderDidChange = Notification.Name("SwitchLoomRecorderDidChange")
    static let loomRecorderTick = Notification.Name("SwitchLoomRecorderTick")
}

// MARK: - Custom Floating Panel

public final class LoomFloatingPanel: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

// MARK: - Movie Output Delegate (Webcam PIP Recording)

final class LoomMovieDelegate: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    var onFinish: ((URL?, Error?) -> Void)?
    
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let code = (error as NSError?)?.code ?? 0
        if error == nil || code == 0 {
            onFinish?(outputFileURL, nil)
        } else {
            onFinish?(nil, error)
        }
    }
}

// MARK: - Unified Loom Screen Studio Service

public final class LoomRecorderService: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    public static let shared = LoomRecorderService()
    
    // MARK: - Published Session & Capture State
    @Published public private(set) var isSessionActive: Bool = false
    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isPaused: Bool = false
    @Published public private(set) var isCountingDown: Bool = false
    @Published public private(set) var countdownValue: Int = 0
    @Published public private(set) var recordingDuration: TimeInterval = 0
    @Published public private(set) var formattedDuration: String = "00:00"
    
    // Telemetry & Permissions
    @Published public private(set) var clicksCapturedCount: Int = 0
    @Published public private(set) var manualCuesCount: Int = 0
    @Published public private(set) var statusBanner: String? = nil
    @Published public private(set) var hasScreenPermission: Bool = false
    
    // MARK: - Unified Studio & Loom Workflow Settings
    @Published public var workflow: LoomRecordingWorkflow = .studio {
        didSet {
            UserDefaults.standard.set(workflow.rawValue, forKey: keyWorkflow)
            syncCameraPanelSharingPolicy()
            DispatchQueue.main.async {
                self.updateControlBarFrame()
                NotificationCenter.default.post(name: .loomRecorderDidChange, object: self.isSessionActive || self.isRecording)
            }
        }
    }
    
    @Published public var captureMode: CapCaptureMode = .display {
        didSet {
            UserDefaults.standard.set(captureMode.rawValue, forKey: keyCaptureMode)
            DispatchQueue.main.async { self.updateControlBarFrame() }
        }
    }
    
    @Published public var captureSystemAudio: Bool = true {
        didSet { UserDefaults.standard.set(captureSystemAudio, forKey: keySystemAudio) }
    }
    
    @Published public var isMicEnabled: Bool = true {
        didSet { UserDefaults.standard.set(isMicEnabled, forKey: keyMicEnabled) }
    }
    
    @Published public var autoZoomEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoZoomEnabled, forKey: keyAutoZoom) }
    }
    
    @Published public var hideOSCursorForCapStyle: Bool = true {
        didSet { UserDefaults.standard.set(hideOSCursorForCapStyle, forKey: keyHideOSCursor) }
    }
    
    @Published public var frameRate: Int = 60 {
        didSet { UserDefaults.standard.set(frameRate, forKey: keyFPS) }
    }
    
    @Published public var countdownSeconds: Int = 3 {
        didSet { UserDefaults.standard.set(countdownSeconds, forKey: keyCountdown) }
    }
    
    // MARK: - Loom Camera Bubble & Presentation Settings
    @Published public var bubbleSize: LoomBubbleSize = .medium {
        didSet {
            UserDefaults.standard.set(bubbleSize.rawValue, forKey: keyBubbleSize)
            updateCameraPanelFrame()
        }
    }
    
    @Published public var bubbleShape: LoomBubbleShape = .circle {
        didSet { UserDefaults.standard.set(bubbleShape.rawValue, forKey: keyBubbleShape) }
    }
    
    @Published public var isCameraVisible: Bool = true {
        didSet {
            UserDefaults.standard.set(isCameraVisible, forKey: keyCameraVisible)
            updateLiveCameraVisibility()
        }
    }
    
    @Published public var isAvatarPrivacyMode: Bool = false {
        didSet { updateLiveCameraVisibility() }
    }
    
    @Published public var isMirrored: Bool = true {
        didSet { UserDefaults.standard.set(isMirrored, forKey: keyMirrored) }
    }
    
    @Published public var cameraFilter: LoomCameraFilter = .natural {
        didSet { UserDefaults.standard.set(cameraFilter.rawValue, forKey: keyCameraFilter) }
    }
    
    @Published public var ringColor: LoomRingColor = .coral {
        didSet { UserDefaults.standard.set(ringColor.rawValue, forKey: keyRingColor) }
    }
    
    @Published public var isPresenterMode: Bool = false {
        didSet { updateCameraPanelFrame() }
    }
    
    @Published public var reactions: [LoomReactionItem] = []
    
    // MARK: - Sources, Review & Studio Projects
    @Published public var availableDisplays: [(id: CGDirectDisplayID, name: String, frame: CGRect)] = []
    @Published public var selectedDisplayID: CGDirectDisplayID = CGMainDisplayID()
    @Published public var availableWindows: [CapWindowChoice] = []
    @Published public var selectedWindow: CapWindowChoice? = nil
    @Published public var selectedAreaRectQuartz: CGRect? = nil
    
    @Published public var lastRecordingURL: URL? = nil
    @Published public var lastFinishedProject: CapRecordingProject? = nil
    @Published public var showReviewModal: Bool = false
    @Published public private(set) var recentProjects: [CapRecordingProject] = []
    @Published public var activeEditorProject: CapRecordingProject? = nil
    
    // MARK: - Internal Capture State
    private var scStream: SCStream?
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var systemAudioInput: AVAssetWriterInput?
    private var bakedMicAudioInput: AVAssetWriterInput?
    
    // Mic capture (separate file for Studio, or baked PCM->AAC stream for Quick)
    private var micRecorder: AVAudioRecorder?
    private var micSession: AVCaptureSession?
    private var micAudioDataOutput: AVCaptureAudioDataOutput?
    
    // Unified single Camera Capture Session (feeds Live Bubble Preview + Studio webcam.mov)
    private var cameraSession: AVCaptureSession?
    private var cameraMovieOutput: AVCaptureMovieFileOutput?
    private var cameraMovieDelegate: LoomMovieDelegate?
    
    // Sync Queues & Locks
    private let writerQueue = DispatchQueue(label: "com.armank.switch.loomWriterQueue")
    private let cameraQueue = DispatchQueue(label: "com.armank.switch.loomCameraQueue")
    private let telemetryLock = NSLock()
    
    // Timing & Telemetry
    private var isWriterSessionStarted: Bool = false
    private var firstSampleWallClock: TimeInterval = 0
    private var pausedTotalDuration: TimeInterval = 0
    private var pauseStartWallClock: TimeInterval = 0
    private var lastVideoPTS: CMTime = .zero
    private var lastSysAudioEndPTS: CMTime = .zero
    private var lastBakedMicEndPTS: CMTime = .zero
    
    private var activeProjectFolder: URL?
    private var activeScreenURL: URL?
    private var activeMicURL: URL?
    private var activeWebcamURL: URL?
    private var activeWorkflowAtStart: LoomRecordingWorkflow = .studio
    private var activeCaptureRectQuartz: CGRect = .zero
    private var activeCapturePixelSize: CGSize = CGSize(width: 1920, height: 1080)
    private var activeWindowIDToTrack: CGWindowID? = nil
    private var recordedOSCursor: Bool = false
    
    private var cursorSamples: [CapCursorSample] = []
    private var clickEvents: [CapClickEvent] = []
    private var manualZoomSegments: [CapZoomSegment] = []
    private var prevLeftDown: Bool = false
    private var prevRightDown: Bool = false
    
    // Floating Panels & Windows
    private var cameraPanel: LoomFloatingPanel?
    private var controlBarPanel: LoomFloatingPanel?
    private var countdownPanel: LoomFloatingPanel?
    private var reviewPanel: NSPanel?
    private var areaSelectorWindow: NSWindow?
    private var studioWindow: NSWindow?
    
    // Timers & Global Hotkey Monitors
    private var uiTimer: Timer?
    private var telemetryTimer: Timer?
    private var countdownTimer: Timer?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    
    // UserDefaults Keys
    private let keyWorkflow = "switch.loom.workflow"
    private let keyCaptureMode = "switch.loom.captureMode"
    private let keySystemAudio = "switch.loom.systemAudio"
    private let keyMicEnabled = "switch.loomMicEnabled"
    private let keyAutoZoom = "switch.loom.autoZoom"
    private let keyHideOSCursor = "switch.loom.hideOSCursor"
    private let keyFPS = "switch.loom.fps"
    private let keyCountdown = "switch.loom.countdown"
    private let keyBubbleSize = "switch.loomBubbleSize"
    private let keyBubbleShape = "switch.loomBubbleShape"
    private let keyCameraVisible = "switch.loom.cameraVisible"
    private let keyMirrored = "switch.loom.mirrored"
    private let keyCameraFilter = "switch.loom.cameraFilter"
    private let keyRingColor = "switch.loom.ringColor"
    
    public var statusSubtitle: String {
        if isRecording {
            return isPaused ? "Paused · \(formattedDuration)" : formattedDuration
        }
        if isCountingDown {
            return "Starting \(countdownValue)..."
        }
        if isSessionActive {
            return workflow == .studio ? "Studio Bar" : "Quick Bar"
        }
        if let last = recentProjects.first {
            return "Studio · \(Int(last.metadata.duration))s"
        }
        return workflow == .studio ? "Auto-Zoom Studio" : "Quick Mode"
    }
    
    override private init() {
        super.init()
        loadPreferences()
        refreshPermissions()
        reloadRecentProjects()
    }
    
    private func loadPreferences() {
        if let wfRaw = UserDefaults.standard.string(forKey: keyWorkflow),
           let wf = LoomRecordingWorkflow(rawValue: wfRaw) {
            self.workflow = wf
        }
        if let modeRaw = UserDefaults.standard.string(forKey: keyCaptureMode),
           let mode = CapCaptureMode(rawValue: modeRaw) {
            self.captureMode = mode
        }
        if UserDefaults.standard.object(forKey: keySystemAudio) != nil {
            self.captureSystemAudio = UserDefaults.standard.bool(forKey: keySystemAudio)
        }
        if UserDefaults.standard.object(forKey: keyMicEnabled) != nil {
            self.isMicEnabled = UserDefaults.standard.bool(forKey: keyMicEnabled)
        }
        if UserDefaults.standard.object(forKey: keyAutoZoom) != nil {
            self.autoZoomEnabled = UserDefaults.standard.bool(forKey: keyAutoZoom)
        }
        if UserDefaults.standard.object(forKey: keyHideOSCursor) != nil {
            self.hideOSCursorForCapStyle = UserDefaults.standard.bool(forKey: keyHideOSCursor)
        }
        let savedFPS = UserDefaults.standard.integer(forKey: keyFPS)
        if savedFPS == 30 || savedFPS == 60 {
            self.frameRate = savedFPS
        }
        if UserDefaults.standard.object(forKey: keyCountdown) != nil {
            self.countdownSeconds = UserDefaults.standard.integer(forKey: keyCountdown)
        }
        if let savedSize = UserDefaults.standard.object(forKey: keyBubbleSize) as? CGFloat,
           let size = LoomBubbleSize(rawValue: savedSize) {
            self.bubbleSize = size
        }
        if let savedShape = UserDefaults.standard.string(forKey: keyBubbleShape),
           let shape = LoomBubbleShape(rawValue: savedShape) {
            self.bubbleShape = shape
        }
        if UserDefaults.standard.object(forKey: keyCameraVisible) != nil {
            self.isCameraVisible = UserDefaults.standard.bool(forKey: keyCameraVisible)
        }
        if UserDefaults.standard.object(forKey: keyMirrored) != nil {
            self.isMirrored = UserDefaults.standard.bool(forKey: keyMirrored)
        }
        if let filterRaw = UserDefaults.standard.string(forKey: keyCameraFilter),
           let filter = LoomCameraFilter(rawValue: filterRaw) {
            self.cameraFilter = filter
        }
        if let ringRaw = UserDefaults.standard.string(forKey: keyRingColor),
           let ring = LoomRingColor(rawValue: ringRaw) {
            self.ringColor = ring
        }
    }
    
    // MARK: - Folders & Project History
    
    public func recordingsFolderURL() -> URL {
        let moviesDir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Movies")
        let dir = moviesDir.appendingPathComponent("Switch Studio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    
    private func legacyCapFolderURL() -> URL {
        let moviesDir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Movies")
        return moviesDir.appendingPathComponent("Cap Studio", isDirectory: true)
    }
    
    public func openRecordingsFolder() {
        let url = recordingsFolderURL()
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
    
    public func reloadRecentProjects() {
        var loaded: [CapRecordingProject] = []
        let roots = [recordingsFolderURL(), legacyCapFolderURL()]
        for root in roots {
            guard let subdirs = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.creationDateKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for dir in subdirs {
                if let proj = CapRecordingProject.load(from: dir) {
                    loaded.append(proj)
                }
            }
        }
        loaded.sort { $0.metadata.createdAt > $1.metadata.createdAt }
        DispatchQueue.main.async {
            self.recentProjects = loaded
            if self.lastRecordingURL == nil, let latest = loaded.first {
                self.lastRecordingURL = latest.screenVideoURL
                self.lastFinishedProject = latest
            }
            NotificationCenter.default.post(name: .loomRecorderDidChange, object: self.isSessionActive || self.isRecording)
        }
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
    
    // MARK: - Loom Reactions & Presenter Controls
    
    public func triggerReaction(_ emoji: String) {
        if !isSessionActive {
            startSession()
        }
        if !isCameraVisible && !isAvatarPrivacyMode {
            isCameraVisible = true
        }
        for i in 0..<4 {
            let offset = CGFloat.random(in: -45...45)
            let delay = Double(i) * 0.12
            let item = LoomReactionItem(emoji: emoji, xOffset: offset, delay: delay)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.reactions.append(item)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + 2.0) { [weak self] in
                self?.reactions.removeAll(where: { $0.id == item.id })
            }
        }
        NSSound(named: "Pop")?.play()
    }
    
    public func togglePresenterMode() {
        isPresenterMode.toggle()
    }
    
    // MARK: - Switch Activation & Floating Toolbar Lifecycle
    
    public func setEnabled(_ enable: Bool) {
        if enable {
            startSession()
        } else {
            stopSession()
        }
    }
    
    public func startSession() {
        guard !isSessionActive else {
            controlBarPanel?.orderFrontRegardless()
            return
        }
        DispatchQueue.main.async {
            self.refreshPermissions()
            self.refreshAvailableSources()
            self.isSessionActive = true
            self.showFloatingUI()
            self.updateLiveCameraVisibility()
            NotificationCenter.default.post(name: .loomRecorderDidChange, object: true)
        }
    }
    
    public func stopSession() {
        if isRecording {
            stopRecording(discard: false)
        }
        if isCountingDown {
            countdownTimer?.invalidate()
            countdownTimer = nil
            isCountingDown = false
            hideCountdownOverlay()
        }
        isSessionActive = false
        stopCameraSession()
        hideFloatingUI()
        NotificationCenter.default.post(name: .loomRecorderDidChange, object: false)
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
                // Screen Recording permission might not yet be granted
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
    
    // MARK: - Recording Control Flow
    
    public func triggerRecordingToggle() {
        if isRecording {
            stopRecording(discard: false)
        } else if !isCountingDown {
            startRecordingSequence()
        }
    }
    
    public func startCountdownAndRecord() {
        startRecordingSequence()
    }
    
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
        
        if !isSessionActive {
            startSession()
        }
        
        hideReviewModal()
        
        if countdownSeconds <= 0 {
            beginActualRecording()
            return
        }
        
        isCountingDown = true
        countdownValue = countdownSeconds
        showCountdownOverlay()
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
                self.hideCountdownOverlay()
                self.beginActualRecording()
            }
        }
    }
    
    public func skipCountdownAndStart() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        isCountingDown = false
        hideCountdownOverlay()
        beginActualRecording()
    }
    
    private func beginActualRecording() {
        guard !isRecording else { return }
        
        let currentWorkflow = workflow
        self.activeWorkflowAtStart = currentWorkflow
        syncCameraPanelSharingPolicy()
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let prefix = currentWorkflow == .studio ? "Studio_" : "Quick_"
        let projectDir = recordingsFolderURL().appendingPathComponent(prefix + formatter.string(from: Date()), isDirectory: true)
        try? FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        
        let screenURL = projectDir.appendingPathComponent("screen.mov")
        let micURL = projectDir.appendingPathComponent("mic.m4a")
        let webcamURL = projectDir.appendingPathComponent("webcam.mov")
        
        let shouldSeparateWebcam = (currentWorkflow == .studio) && isCameraVisible && !isAvatarPrivacyMode
        let shouldSeparateMic = (currentWorkflow == .studio) && isMicEnabled
        let shouldBakeMicIntoScreen = (currentWorkflow == .quick) && isMicEnabled
        
        // Quick mode preserves OS cursor directly; Studio mode hides OS cursor when custom vector cursor is selected
        let includeOSCursor = (currentWorkflow == .quick) ? true : !hideOSCursorForCapStyle
        
        self.activeProjectFolder = projectDir
        self.activeScreenURL = screenURL
        self.activeMicURL = shouldSeparateMic ? micURL : nil
        self.activeWebcamURL = shouldSeparateWebcam ? webcamURL : nil
        self.recordedOSCursor = includeOSCursor
        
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
        lastVideoPTS = .zero
        lastSysAudioEndPTS = .zero
        lastBakedMicEndPTS = .zero
        
        let cameraWinNum: CGWindowID? = (cameraPanel != nil && cameraPanel!.windowNumber > 0)
            ? CGWindowID(cameraPanel!.windowNumber)
            : nil
        let allowCameraBubbleInCapture = (currentWorkflow == .quick) && (isCameraVisible || isAvatarPrivacyMode)
        
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let ownPID = ProcessInfo.processInfo.processIdentifier
                
                // In Studio workflow, exclude ALL own windows; in Quick workflow, allow cameraPanel so the live Loom Bubble is captured!
                let excludedWindows = content.windows.filter { win in
                    guard win.owningApplication?.processID == ownPID else { return false }
                    if allowCameraBubbleInCapture, let camID = cameraWinNum, win.windowID == camID {
                        return false
                    }
                    return true
                }
                
                let filter: SCContentFilter
                let targetDisplay: SCDisplay
                if let matchedDisplay = content.displays.first(where: { $0.displayID == self.selectedDisplayID }) ?? content.displays.first {
                    targetDisplay = matchedDisplay
                } else {
                    throw NSError(domain: "LoomStudio", code: -1, userInfo: [NSLocalizedDescriptionKey: "No display available"])
                }
                
                var captureRectQuartz = targetDisplay.frame
                var sourceRectInDisplay: CGRect? = nil
                var trackWindowID: CGWindowID? = nil
                let scaleFactor = CGFloat(NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == targetDisplay.displayID })?.backingScaleFactor ?? 2.0)
                
                switch self.captureMode {
                case .display:
                    filter = SCContentFilter(display: targetDisplay, excludingWindows: excludedWindows)
                    
                case .window:
                    if let targetWinID = self.selectedWindow?.id,
                       let scWin = content.windows.first(where: { $0.windowID == targetWinID }) {
                        filter = SCContentFilter(desktopIndependentWindow: scWin)
                        captureRectQuartz = scWin.frame
                        trackWindowID = scWin.windowID
                    } else {
                        filter = SCContentFilter(display: targetDisplay, excludingWindows: excludedWindows)
                    }
                    
                case .area:
                    filter = SCContentFilter(display: targetDisplay, excludingWindows: excludedWindows)
                    if let areaQuartz = self.selectedAreaRectQuartz {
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
                streamConfig.showsCursor = includeOSCursor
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
                    withSystemAudio: self.captureSystemAudio,
                    withBakedMicAudio: shouldBakeMicIntoScreen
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
                    if shouldSeparateMic {
                        self.startSeparateMicRecorder(url: micURL)
                    } else if shouldBakeMicIntoScreen {
                        self.startBakedMicCaptureSession()
                    }
                    if shouldSeparateWebcam {
                        self.startActiveWebcamFileRecording(url: webcamURL)
                    }
                    self.startTimersAndMonitors()
                    self.updateControlBarFrame()
                    NSSound(named: "Blow")?.play()
                    NotificationCenter.default.post(name: .loomRecorderDidChange, object: true)
                }
            } catch {
                DispatchQueue.main.async {
                    self.showTransientBanner("Recording failed: \(error.localizedDescription)")
                    self.cleanupFailedRecording()
                }
            }
        }
    }
    
    private func setupAssetWriter(
        outputURL: URL,
        width: Int,
        height: Int,
        withSystemAudio: Bool,
        withBakedMicAudio: Bool
    ) throws {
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
        
        var sysInputOut: AVAssetWriterInput? = nil
        if withSystemAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let sIn = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            sIn.expectsMediaDataInRealTime = true
            sIn.marksOutputTrackAsEnabled = true
            if writer.canAdd(sIn) {
                writer.add(sIn)
                sysInputOut = sIn
            }
        }
        
        var bakedMicOut: AVAssetWriterInput? = nil
        if withBakedMicAudio {
            let micSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000
            ]
            let mIn = AVAssetWriterInput(mediaType: .audio, outputSettings: micSettings)
            mIn.expectsMediaDataInRealTime = true
            mIn.marksOutputTrackAsEnabled = true
            if writer.canAdd(mIn) {
                writer.add(mIn)
                bakedMicOut = mIn
            }
        }
        
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "LoomStudio", code: -2, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start"])
        }
        
        self.assetWriter = writer
        self.videoInput = vInput
        self.pixelBufferAdaptor = adaptor
        self.systemAudioInput = sysInputOut
        self.bakedMicAudioInput = bakedMicOut
    }
    
    // MARK: - Active Elapsed Time, Pause, Resume, Restart & Manual Zoom Cue
    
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
        if let out = cameraMovieOutput, out.isRecording {
            out.pauseRecording()
        }
        NSSound(named: "Tink")?.play()
        NotificationCenter.default.post(name: .loomRecorderDidChange, object: true)
    }
    
    public func resumeRecording() {
        guard isRecording && isPaused else { return }
        let now = ProcessInfo.processInfo.systemUptime
        pausedTotalDuration += max(0, now - pauseStartWallClock)
        pauseStartWallClock = 0
        isPaused = false
        micRecorder?.record()
        if let out = cameraMovieOutput, out.isRecording {
            out.resumeRecording()
        }
        NSSound(named: "Pop")?.play()
        NotificationCenter.default.post(name: .loomRecorderDidChange, object: true)
    }
    
    public func restartRecording() {
        stopRecording(discard: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            self?.startRecordingSequence()
        }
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
        
        if let ms = micSession {
            if ms.isRunning { ms.stopRunning() }
            micSession = nil
            micAudioDataOutput = nil
        }
        
        let camFinishGroup = DispatchGroup()
        if let out = cameraMovieOutput, out.isRecording {
            camFinishGroup.enter()
            cameraMovieDelegate?.onFinish = { _, _ in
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
        let wf = activeWorkflowAtStart
        
        // Snapshot current Loom Bubble styling so Studio Editor inherits it seamlessly
        let bubbleShapeSnapshot: CapWebcamShape = (bubbleShape == .circle) ? .circle : .roundedSquare
        let bubbleSizeSnapshot: CapWebcamSize = (bubbleSize == .small) ? .small : (bubbleSize == .large ? .large : .medium)
        let mirrorSnapshot = isMirrored
        let filterSnapshot = cameraFilter
        let ringSnapshot = ringColor
        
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
                    let sysIn = self.systemAudioInput
                    let micIn = self.bakedMicAudioInput
                    let writerToFinish = self.assetWriter
                    self.videoInput = nil
                    self.pixelBufferAdaptor = nil
                    self.systemAudioInput = nil
                    self.bakedMicAudioInput = nil
                    self.assetWriter = nil
                    
                    vIn?.markAsFinished()
                    sysIn?.markAsFinished()
                    micIn?.markAsFinished()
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
                    self.updateControlBarFrame()
                    self.updateLiveCameraVisibility()
                    NotificationCenter.default.post(name: .loomRecorderDidChange, object: self.isSessionActive)
                }
                return
            }
            
            guard let folder = folderURL,
                  let sURL = screenURL,
                  FileManager.default.fileExists(atPath: sURL.path) else {
                return
            }
            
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
            studioCfg.autoZoomEnabled = (wf == .studio) && (doAutoZoom || !capturedManualCues.isEmpty)
            studioCfg.trimStart = 0
            studioCfg.trimEnd = finalDuration
            let hasValidCam = (webcamURL != nil && FileManager.default.fileExists(atPath: webcamURL!.path))
            studioCfg.showWebcamPIP = hasValidCam
            studioCfg.webcamShape = bubbleShapeSnapshot
            studioCfg.webcamSize = bubbleSizeSnapshot
            studioCfg.mirrorWebcam = mirrorSnapshot
            studioCfg.webcamFilter = filterSnapshot
            studioCfg.webcamRingColor = ringSnapshot
            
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
            let validCam = hasValidCam ? webcamURL : nil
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
                self.lastRecordingURL = sURL
                self.lastFinishedProject = project
                self.reloadRecentProjects()
                self.updateControlBarFrame()
                self.updateLiveCameraVisibility()
                
                if wf == .studio {
                    self.openStudioEditor(for: project)
                } else {
                    self.showReviewModal = true
                    self.presentReviewModal()
                }
                NotificationCenter.default.post(name: .loomRecorderDidChange, object: self.isSessionActive)
            }
        }
    }
    
    private func cleanupFailedRecording() {
        isRecording = false
        isPaused = false
        stopTimersAndMonitors()
        micRecorder?.stop()
        micRecorder = nil
        if let ms = micSession {
            if ms.isRunning { ms.stopRunning() }
            micSession = nil
            micAudioDataOutput = nil
        }
        if let folder = activeProjectFolder {
            try? FileManager.default.removeItem(at: folder)
        }
        updateControlBarFrame()
        NotificationCenter.default.post(name: .loomRecorderDidChange, object: isSessionActive)
    }
    
    // MARK: - SCStreamOutput & AVCaptureAudioDataOutput Delegates (runs on writerQueue)
    
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard isRecording && !isPaused else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        
        switch type {
        case .screen:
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
                isWriterSessionStarted = true
                lastVideoPTS = .zero
                if vIn.isReadyForMoreMediaData {
                    adaptor.append(pixelBuffer, withPresentationTime: .zero)
                }
            } else {
                let safePTS = CMTimeCompare(pts, lastVideoPTS) > 0 ? pts : CMTimeAdd(lastVideoPTS, CMTime(value: 1, timescale: 600))
                if vIn.isReadyForMoreMediaData {
                    adaptor.append(pixelBuffer, withPresentationTime: safePTS)
                    lastVideoPTS = safePTS
                }
            }
            
        case .audio:
            guard isWriterSessionStarted, let aIn = systemAudioInput, aIn.isReadyForMoreMediaData else { return }
            let desiredPTS = CMTime(seconds: max(0.0, currentActiveElapsed()), preferredTimescale: 48000)
            let startPTS: CMTime
            if lastSysAudioEndPTS == .zero || abs(desiredPTS.seconds - lastSysAudioEndPTS.seconds) > 0.05 {
                startPTS = CMTimeCompare(desiredPTS, lastSysAudioEndPTS) > 0 ? desiredPTS : lastSysAudioEndPTS
            } else {
                startPTS = lastSysAudioEndPTS
            }
            if let retimed = retimeAudioSampleBuffer(sampleBuffer, newStartPTS: startPTS) {
                aIn.append(retimed)
                let dur = CMSampleBufferGetDuration(retimed)
                let step = dur.isValid && dur.seconds > 0 ? dur : CMTime(value: 960, timescale: 48000)
                lastSysAudioEndPTS = CMTimeAdd(startPTS, step)
            }
            
        default:
            break
        }
    }
    
    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Baked microphone samples for Quick Loom takes
        guard isRecording && !isPaused && isWriterSessionStarted else { return }
        guard let mIn = bakedMicAudioInput, mIn.isReadyForMoreMediaData else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        
        let desiredPTS = CMTime(seconds: max(0.0, currentActiveElapsed()), preferredTimescale: 48000)
        let startPTS: CMTime
        if lastBakedMicEndPTS == .zero || abs(desiredPTS.seconds - lastBakedMicEndPTS.seconds) > 0.05 {
            startPTS = CMTimeCompare(desiredPTS, lastBakedMicEndPTS) > 0 ? desiredPTS : lastBakedMicEndPTS
        } else {
            startPTS = lastBakedMicEndPTS
        }
        if let retimed = retimeAudioSampleBuffer(sampleBuffer, newStartPTS: startPTS) {
            mIn.append(retimed)
            let dur = CMSampleBufferGetDuration(retimed)
            let step = dur.isValid && dur.seconds > 0 ? dur : CMTime(value: 1024, timescale: 48000)
            lastBakedMicEndPTS = CMTimeAdd(startPTS, step)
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
    
    // MARK: - Mic & Unified Camera Hardware Helpers
    
    private func startSeparateMicRecorder(url: URL) {
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        guard micStatus == .authorized || micStatus == .notDetermined else { return }
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async {
                        guard let self = self, self.isRecording && !self.isPaused else { return }
                        self.startSeparateMicRecorder(url: url)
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
    
    private func startBakedMicCaptureSession() {
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        guard micStatus == .authorized || micStatus == .notDetermined else { return }
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async {
                        guard let self = self, self.isRecording && !self.isPaused else { return }
                        self.startBakedMicCaptureSession()
                    }
                }
            }
            return
        }
        guard let micDev = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: micDev) else { return }
        let session = AVCaptureSession()
        if session.canAddInput(input) {
            session.addInput(input)
        }
        let out = AVCaptureAudioDataOutput()
        out.setSampleBufferDelegate(self, queue: writerQueue)
        if session.canAddOutput(out) {
            session.addOutput(out)
        }
        self.micSession = session
        self.micAudioDataOutput = out
        cameraQueue.async {
            session.startRunning()
        }
    }
    
    private func setupCameraSessionIfNeeded() {
        if cameraSession != nil { return }
        
        let camStatus = AVCaptureDevice.authorizationStatus(for: .video)
        if camStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async { self?.updateLiveCameraVisibility() }
                }
            }
            return
        }
        guard camStatus == .authorized else { return }
        guard let videoDevice = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: videoDevice) else {
            return
        }
        
        let session = AVCaptureSession()
        session.sessionPreset = .medium
        if session.canAddInput(input) {
            session.addInput(input)
        }
        let movieOut = AVCaptureMovieFileOutput()
        if session.canAddOutput(movieOut) {
            session.addOutput(movieOut)
            self.cameraMovieOutput = movieOut
        }
        let del = LoomMovieDelegate()
        self.cameraMovieDelegate = del
        self.cameraSession = session
        
        cameraQueue.async {
            session.startRunning()
        }
    }
    
    private func stopCameraSession() {
        DispatchQueue.main.async {
            self.cameraPanel?.orderOut(nil)
        }
        cameraQueue.async { [weak self] in
            if let s = self?.cameraSession, s.isRunning {
                s.stopRunning()
            }
            self?.cameraSession = nil
            self?.cameraMovieOutput = nil
        }
    }
    
    private func updateLiveCameraVisibility() {
        let shouldShowPanel = isSessionActive && (isCameraVisible || isAvatarPrivacyMode)
        if shouldShowPanel {
            if isCameraVisible && !isAvatarPrivacyMode {
                setupCameraSessionIfNeeded()
                cameraQueue.async { [weak self] in
                    if let s = self?.cameraSession, !s.isRunning {
                        s.startRunning()
                    }
                }
            }
            setupCameraPanelIfNeeded()
            syncCameraPanelSharingPolicy()
            cameraPanel?.orderFrontRegardless()
        } else {
            cameraPanel?.orderOut(nil)
            if !isRecording {
                cameraQueue.async { [weak self] in
                    if let s = self?.cameraSession, s.isRunning {
                        s.stopRunning()
                    }
                }
            }
        }
    }
    
    private func syncCameraPanelSharingPolicy() {
        DispatchQueue.main.async {
            self.cameraPanel?.sharingType = (self.workflow == .studio) ? .none : .readOnly
        }
    }
    
    private func startActiveWebcamFileRecording(url: URL) {
        setupCameraSessionIfNeeded()
        cameraQueue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self = self, let out = self.cameraMovieOutput, let del = self.cameraMovieDelegate else { return }
            if !out.isRecording {
                try? FileManager.default.removeItem(at: url)
                out.startRecording(to: url, recordingDelegate: del)
            }
        }
    }
    
    public func getCameraSession() -> AVCaptureSession? {
        return cameraSession
    }
    
    // MARK: - 60Hz Cursor & Click Telemetry + Hotkey Monitors
    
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
        let nyTop = (loc.y - rect.minY) / rect.height
        let nyCI = max(0.0, min(1.0, 1.0 - nyTop))
        return (nx, nyCI)
    }
    
    private func startTimersAndMonitors() {
        stopTimersAndMonitors()
        
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, self.isRecording else { return }
            let elapsed = self.currentActiveElapsed()
            self.recordingDuration = elapsed
            let mins = Int(elapsed) / 60
            let secs = Int(elapsed) % 60
            self.formattedDuration = String(format: "%02d:%02d", mins, secs)
            NotificationCenter.default.post(name: .loomRecorderTick, object: self.formattedDuration)
        }
        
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
                var onOwnHUD = false
                let mouseCocoa = NSEvent.mouseLocation
                if let barFrame = self.controlBarPanel?.frame, barFrame.insetBy(dx: -8, dy: -8).contains(mouseCocoa) {
                    onOwnHUD = true
                }
                if !onOwnHUD {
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
        
        // Command + Option + Z manual zoom cue hotkey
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
    }
    
    // MARK: - Post-Recording Sharing & Studio Editor
    
    public func copyLastRecordingToClipboard() {
        guard let url = lastRecordingURL else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        NSSound(named: "Pop")?.play()
    }
    
    public func revealLastRecordingInFinder() {
        guard let url = lastRecordingURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    
    public func openLastRecordingInQuickTime() {
        guard let url = lastRecordingURL else { return }
        NSWorkspace.shared.open(url)
    }
    
    public func deleteLastRecording() {
        if let proj = lastFinishedProject {
            deleteProject(proj)
        } else if let url = lastRecordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        lastRecordingURL = nil
        lastFinishedProject = nil
        showReviewModal = false
        hideReviewModal()
    }
    
    public func deleteProject(_ project: CapRecordingProject) {
        try? FileManager.default.removeItem(at: project.folderURL)
        reloadRecentProjects()
    }
    
    public func openLastTakeInStudio() {
        hideReviewModal()
        openStudioEditor(for: lastFinishedProject ?? recentProjects.first)
    }
    
    public func openStudioEditor(for project: CapRecordingProject? = nil) {
        let target = project ?? recentProjects.first
        guard let proj = target else {
            startSession()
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
        win.title = "Loom Screen Studio • Auto-Zoom Editor"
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
    
    // MARK: - Floating Panels Management
    
    private func showFloatingUI() {
        setupCameraPanelIfNeeded()
        setupControlBarPanelIfNeeded()
        
        if isCameraVisible || isAvatarPrivacyMode {
            cameraPanel?.orderFrontRegardless()
        }
        controlBarPanel?.orderFrontRegardless()
    }
    
    private func hideFloatingUI() {
        cameraPanel?.orderOut(nil)
        controlBarPanel?.orderOut(nil)
        countdownPanel?.orderOut(nil)
        reviewPanel?.orderOut(nil)
    }
    
    private func setupCameraPanelIfNeeded() {
        if cameraPanel != nil { return }
        let screen = NSScreen.main ?? NSScreen()
        let size = bubbleSize.rawValue
        let x = screen.visibleFrame.minX + 32
        let y = screen.visibleFrame.minY + 32
        
        let panel = LoomFloatingPanel(
            contentRect: NSRect(x: x, y: y, width: size, height: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.sharingType = (workflow == .studio) ? .none : .readOnly
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: LoomCameraBubbleView(service: self))
        self.cameraPanel = panel
    }
    
    public func updateCameraPanelFrame() {
        guard let panel = cameraPanel else { return }
        let newSize: CGFloat = isPresenterMode ? 360 : bubbleSize.rawValue
        let currentFrame = panel.frame
        let newFrame = NSRect(x: currentFrame.origin.x, y: currentFrame.origin.y, width: newSize, height: newSize)
        panel.setFrame(newFrame, display: true, animate: true)
    }
    
    private func setupControlBarPanelIfNeeded() {
        if controlBarPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let w: CGFloat = 650
            let h: CGFloat = 58
            let x = screen.visibleFrame.midX - w / 2
            let y = screen.visibleFrame.minY + 24
            
            let panel = LoomFloatingPanel(
                contentRect: NSRect(x: x, y: y, width: w, height: h),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = true
            panel.isMovable = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.sharingType = .none
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: LoomControlBarView(service: self))
            self.controlBarPanel = panel
        }
        updateControlBarFrame()
    }
    
    public func updateControlBarFrame() {
        guard let panel = controlBarPanel,
              let hosting = panel.contentView else { return }
        hosting.layoutSubtreeIfNeeded()
        let fit = hosting.fittingSize
        let targetW = max(360, fit.width)
        let targetH: CGFloat = 58
        let cur = panel.frame
        let newOriginX = cur.midX - targetW / 2
        let clampedX: CGFloat
        if let screen = panel.screen ?? NSScreen.main {
            clampedX = max(screen.visibleFrame.minX + 12, min(screen.visibleFrame.maxX - targetW - 12, newOriginX))
        } else {
            clampedX = newOriginX
        }
        panel.setFrame(NSRect(x: clampedX, y: cur.origin.y, width: targetW, height: targetH), display: true, animate: true)
    }
    
    private func showCountdownOverlay() {
        if countdownPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let size: CGFloat = 152
            let x = screen.frame.midX - (size / 2)
            let y = screen.frame.midY - (size / 2)
            
            let panel = LoomFloatingPanel(
                contentRect: NSRect(x: x, y: y, width: size, height: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.hasShadow = false
            panel.sharingType = .none
            panel.ignoresMouseEvents = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: LoomCountdownView(service: self))
            self.countdownPanel = panel
        }
        countdownPanel?.orderFrontRegardless()
    }
    
    private func hideCountdownOverlay() {
        countdownPanel?.orderOut(nil)
    }
    
    public func presentReviewModal() {
        if reviewPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let width: CGFloat = 560
            let height: CGFloat = 420
            let x = screen.frame.midX - (width / 2)
            let y = screen.frame.midY - (height / 2)
            
            let panel = NSPanel(
                contentRect: NSRect(x: x, y: y, width: width, height: height),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.title = "Recording Ready"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = true
            panel.sharingType = .none
            panel.isMovableByWindowBackground = true
            panel.collectionBehavior = [.canJoinAllSpaces]
            panel.contentView = NSHostingView(rootView: LoomReviewModalView(service: self))
            self.reviewPanel = panel
        } else {
            reviewPanel?.contentView = NSHostingView(rootView: LoomReviewModalView(service: self))
        }
        
        reviewPanel?.center()
        reviewPanel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    public func hideReviewModal() {
        reviewPanel?.orderOut(nil)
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
