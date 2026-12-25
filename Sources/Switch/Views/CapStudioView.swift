import SwiftUI
import AVFoundation
import AppKit
import Combine

// MARK: - Recording Floating Toolbar View

public struct CapRecordingHUDView: View {
    @ObservedObject public var service: CapRecorderService
    
    public init(service: CapRecorderService) {
        self.service = service
    }
    
    public var body: some View {
        HStack(spacing: 10) {
            if service.isRecording {
                recordingControlsRow
            } else {
                idleSetupRow
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.94))
                .overlay(
                    Capsule()
                        .stroke(service.isRecording ? Color.red.opacity(0.55) : Color.white.opacity(0.2), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 5)
        )
    }
    
    private var idleSetupRow: some View {
        HStack(spacing: 8) {
            // Capture Mode Selector
            HStack(spacing: 4) {
                ForEach(CapCaptureMode.allCases) { mode in
                    Button(action: {
                        service.captureMode = mode
                        if mode == .window {
                            service.refreshAvailableSources()
                        } else if mode == .area {
                            service.beginAreaSelectionAndStart(autoStartRecording: false)
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 10.5))
                            Text(mode == .display ? "Screen" : (mode == .window ? "Window" : "Area"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(service.captureMode == mode ? Color.accentColor : Color.white.opacity(0.08))
                        )
                        .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            
            if service.captureMode == .window && !service.availableWindows.isEmpty {
                Menu {
                    ForEach(service.availableWindows.prefix(15)) { win in
                        Button(action: {
                            service.selectedWindow = win
                        }) {
                            HStack {
                                Text(win.displayTitle)
                                    .lineLimit(1)
                                if service.selectedWindow?.id == win.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.8))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Pick Specific Window")
            }
            
            Divider()
                .frame(height: 18)
                .background(Color.white.opacity(0.18))
            
            // Feature Toggles: System Audio, Mic, Webcam PIP, Auto-Zoom
            hudToggleIcon(
                active: service.captureSystemAudio,
                onIcon: "speaker.wave.2.fill",
                offIcon: "speaker.slash.fill",
                tint: .cyan,
                help: "System Audio"
            ) {
                service.captureSystemAudio.toggle()
            }
            
            hudToggleIcon(
                active: service.captureMicrophone,
                onIcon: "mic.fill",
                offIcon: "mic.slash.fill",
                tint: .green,
                help: "Microphone"
            ) {
                service.captureMicrophone.toggle()
            }
            
            hudToggleIcon(
                active: service.captureWebcamPIP,
                onIcon: "video.fill",
                offIcon: "video.slash.fill",
                tint: .purple,
                help: "Webcam PIP Bubble"
            ) {
                service.captureWebcamPIP.toggle()
            }
            
            hudToggleIcon(
                active: service.autoZoomEnabled,
                onIcon: "dot.circle.and.cursorarrow",
                offIcon: "cursorarrow",
                tint: Color(red: 1.0, green: 0.65, blue: 0.15),
                help: "Cap Auto-Zoom to Cursor"
            ) {
                service.autoZoomEnabled.toggle()
            }
            
            Divider()
                .frame(height: 18)
                .background(Color.white.opacity(0.18))
            
            // Start Recording Button
            Button(action: {
                service.startRecordingSequence()
            }) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                    Text("Record")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.red))
            }
            .buttonStyle(.plain)
            
            if !service.recentProjects.isEmpty {
                Button(action: {
                    service.openStudioEditor(for: nil)
                }) {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 12))
                        .foregroundColor(.cyan)
                        .padding(6)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help("Open Last Recording in Cap Studio")
            }
            
            Button(action: {
                service.hideToolbar()
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.65))
                    .padding(6)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Close Studio Bar")
        }
    }
    
    private var recordingControlsRow: some View {
        HStack(spacing: 10) {
            // Live Red Recording Pill
            HStack(spacing: 6) {
                Circle()
                    .fill(service.isPaused ? Color.orange : Color.red)
                    .frame(width: 9, height: 9)
                Text(service.isPaused ? "PAUSED" : "REC")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundColor(service.isPaused ? .orange : .red)
                Text(service.formattedDuration)
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
            }
            
            Text("\(service.clicksCapturedCount) clicks")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundColor(.cyan)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.cyan.opacity(0.15)))
            
            // Manual Zoom Cue Button (Hotkey: Cmd+Opt+Z)
            Button(action: {
                service.addManualZoomCue()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11, weight: .bold))
                    Text("Zoom")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.indigo.opacity(0.85)))
            }
            .buttonStyle(.plain)
            .help("Add Manual Zoom Cue Here (⌘⌥Z)")
            
            // Pause / Resume
            Button(action: {
                if service.isPaused {
                    service.resumeRecording()
                } else {
                    service.pauseRecording()
                }
            }) {
                Image(systemName: service.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.white)
                    .padding(6)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .help(service.isPaused ? "Resume Recording" : "Pause Recording")
            
            // Stop & Open Studio
            Button(action: {
                service.stopRecording(discard: false)
            }) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                    Text("Finish")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.red))
            }
            .buttonStyle(.plain)
            
            // Discard
            Button(action: {
                service.stopRecording(discard: true)
            }) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(6)
                    .background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .help("Discard Recording")
        }
    }
    
    private func hudToggleIcon(
        active: Bool,
        onIcon: String,
        offIcon: String,
        tint: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: active ? onIcon : offIcon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(active ? tint : .white.opacity(0.45))
                .padding(6)
                .background(Circle().fill(active ? tint.opacity(0.18) : Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Countdown Overlay View

public struct CapCountdownHUDView: View {
    @ObservedObject public var service: CapRecorderService
    
    public init(service: CapRecorderService) {
        self.service = service
    }
    
    public var body: some View {
        Button(action: {
            service.skipCountdown()
        }) {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.82))
                    .overlay(Circle().stroke(Color.cyan.opacity(0.7), lineWidth: 3))
                    .shadow(color: .cyan.opacity(0.4), radius: 14)
                VStack(spacing: 2) {
                    Text("\(max(1, service.countdownValue))")
                        .font(.system(size: 54, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("Click to skip")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.65))
                }
            }
            .frame(width: 126, height: 126)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Floating Live Webcam Preview Bubble

private struct CapCameraLayerView: NSViewRepresentable {
    let session: AVCaptureSession?
    
    func makeNSView(context: Context) -> CapCameraLayerNSView {
        let v = CapCameraLayerNSView()
        v.setSession(session)
        return v
    }
    func updateNSView(_ nsView: CapCameraLayerNSView, context: Context) {
        nsView.setSession(session)
    }
}

private final class CapCameraLayerNSView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
    }
    required init?(coder: NSCoder) { fatalError() }
    
    func setSession(_ session: AVCaptureSession?) {
        guard let session = session else { return }
        if previewLayer == nil {
            let l = AVCaptureVideoPreviewLayer(session: session)
            l.videoGravity = .resizeAspectFill
            layer?.addSublayer(l)
            previewLayer = l
        } else {
            previewLayer?.session = session
        }
        if let conn = previewLayer?.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer?.frame = bounds
        CATransaction.commit()
    }
    
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer?.frame = bounds
        CATransaction.commit()
    }
}

public struct CapWebcamBubbleHUDView: View {
    @ObservedObject public var service: CapRecorderService
    
    public init(service: CapRecorderService) {
        self.service = service
    }
    
    public var body: some View {
        ZStack {
            if let session = service.getWebcamSession() {
                CapCameraLayerView(session: session)
                    .frame(width: 158, height: 158)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.82), lineWidth: 3))
                    .shadow(color: .black.opacity(0.45), radius: 10)
            } else {
                Circle()
                    .fill(Color.black.opacity(0.7))
                    .frame(width: 158, height: 158)
                    .overlay(ProgressView())
            }
        }
        .frame(width: 172, height: 172)
    }
}

// MARK: - Area Selection Overlay

final class CapAreaSelectionState: ObservableObject {
    @Published var startPoint: CGPoint? = nil
    @Published var currentPoint: CGPoint? = nil
    @Published var selectionRect: CGRect = CGRect(x: 200, y: 180, width: 820, height: 520)
}

public struct CapAreaSelectionView: View {
    let screenFrame: CGRect
    let onConfirm: (CGRect) -> Void
    let onCancel: () -> Void
    
    @StateObject private var dragState = CapAreaSelectionState()
    
    public init(screenFrame: CGRect, onConfirm: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        self.screenFrame = screenFrame
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }
    
    public var body: some View {
        ZStack(alignment: .topLeading) {
            // Dim backdrop with cutout visual
            Color.black.opacity(0.42)
                .edgesIgnoringSafeArea(.all)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .local)
                        .onChanged { val in
                            let p0 = val.startLocation
                            let p1 = val.location
                            let minX = min(p0.x, p1.x)
                            let minY = min(p0.y, p1.y)
                            let w = max(60, abs(p1.x - p0.x))
                            let h = max(60, abs(p1.y - p0.y))
                            dragState.selectionRect = CGRect(x: minX, y: minY, width: w, height: h)
                        }
                )
            
            // Selected Marquee Frame (SwiftUI top-left view coords)
            let r = dragState.selectionRect
            ZStack {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                Rectangle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .foregroundColor(.cyan)
                
                VStack(spacing: 8) {
                    Text("\(Int(r.width)) × \(Int(r.height)) px")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                    
                    HStack(spacing: 10) {
                        Button(action: {
                            // Convert SwiftUI top-left view coords into global Cocoa bottom-left rect
                            let cocoaY = screenFrame.height - (r.minY + r.height)
                            let cocoaRect = CGRect(
                                x: screenFrame.minX + r.minX,
                                y: screenFrame.minY + cocoaY,
                                width: r.width,
                                height: r.height
                            )
                            onConfirm(cocoaRect)
                        }) {
                            Text("Confirm Area")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.cyan))
                        }
                        .buttonStyle(.plain)
                        
                        Button(action: onCancel) {
                            Text("Cancel")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.black.opacity(0.75)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: r.width, height: r.height)
            .position(x: r.midX, y: r.midY)
            
            // Top Hint Pill
            HStack {
                Spacer()
                Text("Drag anywhere to select capture region • Click Confirm Area when ready")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .padding(.top, 30)
                Spacer()
            }
        }
    }
}

// MARK: - Live AVPlayer Studio Canvas View

private struct CapStudioPlayerNSView: NSViewRepresentable {
    let player: AVPlayer
    
    func makeNSView(context: Context) -> CapPlayerContainerNSView {
        let v = CapPlayerContainerNSView()
        v.setPlayer(player)
        return v
    }
    
    func updateNSView(_ nsView: CapPlayerContainerNSView, context: Context) {
        nsView.setPlayer(player)
    }
}

private final class CapPlayerContainerNSView: NSView {
    private var playerLayer: AVPlayerLayer?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.cornerRadius = 12
    }
    required init?(coder: NSCoder) { fatalError() }
    
    func setPlayer(_ player: AVPlayer) {
        if playerLayer == nil {
            let pl = AVPlayerLayer(player: player)
            pl.videoGravity = .resizeAspect
            layer?.addSublayer(pl)
            playerLayer = pl
        } else if playerLayer?.player !== player {
            playerLayer?.player = player
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer?.frame = bounds
        CATransaction.commit()
    }
    
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer?.frame = bounds
        CATransaction.commit()
    }
}

// MARK: - Cap Studio Editor ViewModel

final class CapStudioEditorViewModel: ObservableObject, @unchecked Sendable {
    @Published var project: CapRecordingProject
    @Published var selectedTab: Int = 0
    @Published var selectedZoomSegmentID: UUID? = nil
    
    @Published var isPlaying: Bool = false
    @Published var currentTime: TimeInterval = 0
    @Published var totalCompositionDuration: TimeInterval = 1.0
    @Published var playbackSpeed: Float = 1.0
    
    @Published var isExporting: Bool = false
    @Published var exportProgress: Double = 0
    @Published var exportMessage: String? = nil
    @Published var lastExportedURL: URL? = nil
    
    let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: Any?
    private var rebuildWorkItem: DispatchWorkItem?
    private var buildGeneration: Int = 0
    
    init(project: CapRecordingProject) {
        self.project = project
        self.totalCompositionDuration = max(0.2, project.metadata.duration)
        self.selectedZoomSegmentID = project.metadata.zoomSegments.first?.id
        
        setupPlayerObservers()
        rebuildComposition(seekTo: 0, autoPlay: true)
    }
    
    deinit {
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        player.pause()
    }
    
    private func setupPlayerObservers() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600),
            queue: .main
        ) { [weak self] cmTime in
            guard let self = self else { return }
            let t = cmTime.seconds
            if t.isFinite {
                self.currentTime = t
            }
        }
        
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let self = self,
                  let item = notif.object as? AVPlayerItem,
                  item === self.player.currentItem else { return }
            self.player.seek(to: .zero)
            if self.isPlaying {
                self.player.playImmediately(atRate: self.playbackSpeed)
            }
        }
    }
    
    func loadProject(_ newProject: CapRecordingProject) {
        player.pause()
        isPlaying = false
        self.project = newProject
        self.selectedZoomSegmentID = newProject.metadata.zoomSegments.first?.id
        rebuildComposition(seekTo: 0, autoPlay: true)
    }
    
    func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.playImmediately(atRate: playbackSpeed)
            isPlaying = true
        }
    }
    
    func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = speed
        if isPlaying {
            player.rate = speed
        }
    }
    
    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(totalCompositionDuration, seconds))
        currentTime = clamped
        player.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }
    
    func scheduleRebuild(save: Bool = true) {
        if save {
            project.saveMetadata()
        }
        rebuildWorkItem?.cancel()
        let savedTime = currentTime
        let wasPlaying = isPlaying
        let item = DispatchWorkItem { [weak self] in
            self?.rebuildComposition(seekTo: savedTime, autoPlay: wasPlaying)
        }
        rebuildWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }
    
    func rebuildComposition(seekTo: TimeInterval, autoPlay: Bool) {
        buildGeneration += 1
        let gen = buildGeneration
        let proj = project
        
        Task {
            do {
                let built = try await CapStudioCompositionBuilder.build(project: proj)
                DispatchQueue.main.async {
                    guard self.buildGeneration == gen else { return }
                    self.totalCompositionDuration = max(0.2, built.duration)
                    
                    let item = AVPlayerItem(asset: built.composition)
                    item.videoComposition = built.videoComposition
                    item.audioMix = built.audioMix
                    
                    self.player.replaceCurrentItem(with: item)
                    let clampedTime = max(0, min(built.duration, seekTo))
                    self.currentTime = clampedTime
                    self.player.seek(
                        to: CMTime(seconds: clampedTime, preferredTimescale: 600),
                        toleranceBefore: .zero,
                        toleranceAfter: .zero
                    )
                    if autoPlay {
                        self.player.playImmediately(atRate: self.playbackSpeed)
                        self.isPlaying = true
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.exportMessage = "Preview error: \(error.localizedDescription)"
                }
            }
        }
    }
    
    // MARK: - Zoom Segment Edits
    
    func reGenerateZoomSegmentsFromClicks() {
        let segs = CapStudioCameraBakery.generateZoomSegments(
            from: project.metadata.clickEvents,
            duration: project.metadata.duration,
            zoomDepth: project.metadata.studioConfig.defaultZoomDepth
        )
        project.metadata.zoomSegments = segs
        project.metadata.studioConfig.autoZoomEnabled = true
        selectedZoomSegmentID = segs.first?.id
        scheduleRebuild()
    }
    
    func addZoomSegmentAtPlayhead() {
        let absTime = currentTime + project.metadata.studioConfig.trimStart
        let duration = project.metadata.duration
        let start = max(0, absTime - 0.15)
        let end = min(duration, start + 2.4)
        
        // Sample cursor at playhead
        let pose = CapStudioCameraBakery.pose(
            at: absTime,
            poses: CapStudioCameraBakery.bakePoses(
                duration: duration,
                segments: [],
                samples: project.metadata.cursorSamples,
                config: project.metadata.studioConfig
            )
        )
        
        let seg = CapZoomSegment(
            startTime: start,
            endTime: end,
            targetX: pose.cursorX,
            targetY: pose.cursorY,
            zoomLevel: project.metadata.studioConfig.defaultZoomDepth,
            followCursor: true,
            isManualCue: true
        )
        project.metadata.zoomSegments.append(seg)
        project.metadata.zoomSegments.sort { $0.startTime < $1.startTime }
        project.metadata.studioConfig.autoZoomEnabled = true
        selectedZoomSegmentID = seg.id
        scheduleRebuild()
    }
    
    func deleteZoomSegment(id: UUID) {
        project.metadata.zoomSegments.removeAll { $0.id == id }
        if selectedZoomSegmentID == id {
            selectedZoomSegmentID = project.metadata.zoomSegments.first?.id
        }
        scheduleRebuild()
    }
    
    // MARK: - Export Actions
    
    func exportMP4ToDesktop() {
        guard !isExporting else { return }
        isExporting = true
        exportProgress = 0
        exportMessage = "Rendering Cap Studio MP4..."
        
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let outURL = desktop.appendingPathComponent("Cap Studio \(df.string(from: Date())).mp4")
        
        CapStudioCompositionBuilder.exportMP4(
            project: project,
            destinationURL: outURL,
            progressHandler: { progress in
                DispatchQueue.main.async { self.exportProgress = progress }
            },
            completion: { result in
                DispatchQueue.main.async {
                    self.isExporting = false
                    switch result {
                    case .success(let url):
                        self.lastExportedURL = url
                        self.exportMessage = "Saved MP4 to Desktop!"
                        NSSound(named: "Glass")?.play()
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    case .failure(let err):
                        self.exportMessage = "Export failed: \(err.localizedDescription)"
                    }
                }
            }
        )
    }
    
    func exportGIFToDesktop() {
        guard !isExporting else { return }
        isExporting = true
        exportProgress = 0
        exportMessage = "Rendering Animated GIF..."
        
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let outURL = desktop.appendingPathComponent("Cap Studio \(df.string(from: Date())).gif")
        
        CapStudioCompositionBuilder.exportGIF(
            project: project,
            destinationURL: outURL,
            progressHandler: { progress in
                DispatchQueue.main.async { self.exportProgress = progress }
            },
            completion: { result in
                DispatchQueue.main.async {
                    self.isExporting = false
                    switch result {
                    case .success(let url):
                        self.lastExportedURL = url
                        self.exportMessage = "Saved GIF to Desktop!"
                        NSSound(named: "Glass")?.play()
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    case .failure(let err):
                        self.exportMessage = "GIF failed: \(err.localizedDescription)"
                    }
                }
            }
        )
    }
    
    func copyLastExportOrRawToClipboard() {
        let targetURL = lastExportedURL ?? project.screenVideoURL
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([targetURL as NSURL])
        exportMessage = "Copied video file to Clipboard!"
        NSSound(named: "Pop")?.play()
    }
}

// MARK: - Full Cap Studio Editor View

public struct CapStudioEditorView: View {
    @ObservedObject public var service: CapRecorderService
    @StateObject private var vm: CapStudioEditorViewModel
    
    public init(service: CapRecorderService, project: CapRecordingProject) {
        self.service = service
        self._vm = StateObject(wrappedValue: CapStudioEditorViewModel(project: project))
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            topHeaderBar
            
            Divider().background(Color.white.opacity(0.1))
            
            HStack(spacing: 0) {
                // Left: Canvas Preview + Timeline
                VStack(spacing: 0) {
                    canvasPreviewStage
                    
                    Divider().background(Color.white.opacity(0.1))
                    
                    timelineSection
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                Divider().background(Color.white.opacity(0.1))
                
                // Right: Studio Inspector Sidebar
                inspectorSidebar
                    .frame(width: 325)
            }
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.11))
    }
    
    // MARK: - Top Header Bar
    
    private var topHeaderBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "dot.circle.and.cursorarrow")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.cyan)
                Text("Cap Studio")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }
            
            // Recent Recordings Switcher
            if service.recentProjects.count > 1 {
                Menu {
                    ForEach(service.recentProjects.prefix(10)) { proj in
                        Button(action: {
                            vm.loadProject(proj)
                        }) {
                            HStack {
                                Text("\(proj.folderURL.lastPathComponent) (\(Int(proj.metadata.duration))s)")
                                if proj.id == vm.project.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(vm.project.folderURL.lastPathComponent)
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9))
                    }
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            
            Spacer()
            
            if vm.isExporting {
                HStack(spacing: 8) {
                    ProgressView(value: vm.exportProgress)
                        .frame(width: 110)
                    Text("\(Int(vm.exportProgress * 100))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.cyan)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            } else if let msg = vm.exportMessage {
                Text(msg)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.green.opacity(0.14)))
            }
            
            Button(action: {
                vm.copyLastExportOrRawToClipboard()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard")
                    Text("Copy")
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            
            Button(action: {
                vm.exportGIFToDesktop()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle.angled")
                    Text("GIF")
                }
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.purple.opacity(0.85)))
            }
            .buttonStyle(.plain)
            .disabled(vm.isExporting)
            
            Button(action: {
                vm.exportMP4ToDesktop()
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up.fill")
                    Text("Export MP4")
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.cyan.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .disabled(vm.isExporting)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(red: 0.10, green: 0.11, blue: 0.14))
    }
    
    // MARK: - Video Canvas Stage
    
    private var canvasPreviewStage: some View {
        VStack(spacing: 10) {
            CapStudioPlayerNSView(player: vm.player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(14)
            
            // Transport Controls Bar
            HStack(spacing: 14) {
                Button(action: { vm.seek(to: vm.currentTime - 2.0) }) {
                    Image(systemName: "gobackward.5")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
                
                Button(action: { vm.togglePlayPause() }) {
                    Image(systemName: vm.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.cyan)
                }
                .buttonStyle(.plain)
                
                Button(action: { vm.seek(to: vm.currentTime + 2.0) }) {
                    Image(systemName: "goforward.5")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
                
                Text("\(formatTime(vm.currentTime)) / \(formatTime(vm.totalCompositionDuration))")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))
                
                Spacer()
                
                // Speed Selector
                HStack(spacing: 4) {
                    ForEach([Float(0.75), Float(1.0), Float(1.5), Float(2.0)], id: \.self) { spd in
                        Button(action: { vm.setPlaybackSpeed(spd) }) {
                            Text(spd == 1.0 ? "1×" : (spd == 0.75 ? "0.75×" : (spd == 1.5 ? "1.5×" : "2×")))
                                .font(.system(size: 10.5, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(vm.playbackSpeed == spd ? Color.cyan : Color.white.opacity(0.08))
                                )
                                .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
        .background(Color(red: 0.06, green: 0.07, blue: 0.09))
    }
    
    // MARK: - Interactive Multi-Track Auto-Zoom Timeline
    
    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Timeline Header Actions
            HStack(spacing: 10) {
                Label("Auto-Zoom & Click Timeline", systemImage: "timeline.selection")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                
                Text("(\(vm.project.metadata.clickEvents.count) clicks · \(vm.project.metadata.zoomSegments.count) zoom cues)")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.55))
                
                Spacer()
                
                Button(action: { vm.addZoomSegmentAtPlayhead() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.magnifyingglass")
                        Text("Add Zoom Here")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.green.opacity(0.8)))
                }
                .buttonStyle(.plain)
                
                Button(action: { vm.reGenerateZoomSegmentsFromClicks() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                        Text("Auto-Generate")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.indigo.opacity(0.85)))
                }
                .buttonStyle(.plain)
            }
            
            // Scrubber + Zoom Tracks Canvas
            GeometryReader { geo in
                let trackW = max(100, geo.size.width)
                let dur = max(0.2, vm.totalCompositionDuration)
                let trimStart = vm.project.metadata.studioConfig.trimStart
                let playheadX = CGFloat(max(0, min(1, vm.currentTime / dur))) * trackW
                
                ZStack(alignment: .leading) {
                    // Track Backplane
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.05))
                    
                    // Click Event Markers along bottom strip
                    ForEach(vm.project.metadata.clickEvents) { click in
                        let rel = (click.time - trimStart) / dur
                        if rel >= 0 && rel <= 1 {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                                .position(x: CGFloat(rel) * trackW, y: 46)
                        }
                    }
                    
                    // Zoom Segments Track
                    ForEach(vm.project.metadata.zoomSegments) { seg in
                        let relStart = max(0, (seg.startTime - trimStart) / dur)
                        let relEnd = min(1, (seg.endTime - trimStart) / dur)
                        if relEnd > relStart {
                            let segW = max(18, CGFloat(relEnd - relStart) * trackW)
                            let segX = CGFloat(relStart) * trackW
                            let isSel = vm.selectedZoomSegmentID == seg.id
                            
                            Button(action: {
                                vm.selectedZoomSegmentID = seg.id
                                vm.seek(to: max(0, seg.startTime - trimStart + 0.25))
                            }) {
                                HStack(spacing: 3) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 8.5, weight: .bold))
                                    Text(String(format: "%.1f×", seg.zoomLevel))
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                }
                                .foregroundColor(.white)
                                .frame(width: segW, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(isSel ? Color.cyan : Color.green.opacity(0.75))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(isSel ? Color.white : Color.clear, lineWidth: 1.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .position(x: segX + segW / 2, y: 20)
                        }
                    }
                    
                    // Playhead vertical line
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: 54)
                        .position(x: playheadX, y: 28)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let frac = max(0, min(1, val.location.x / trackW))
                            vm.seek(to: Double(frac) * dur)
                        }
                )
            }
            .frame(height: 56)
            
            // Selected Zoom Segment Quick Editor Strip
            if let selID = vm.selectedZoomSegmentID,
               let idx = vm.project.metadata.zoomSegments.firstIndex(where: { $0.id == selID }) {
                let seg = vm.project.metadata.zoomSegments[idx]
                HStack(spacing: 10) {
                    Text("Selected Zoom:")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.cyan)
                    
                    Slider(
                        value: Binding(
                            get: { seg.zoomLevel },
                            set: { newVal in
                                vm.project.metadata.zoomSegments[idx].zoomLevel = newVal
                                vm.scheduleRebuild()
                            }
                        ),
                        in: 1.3...3.4,
                        step: 0.1
                    )
                    .frame(width: 110)
                    Text(String(format: "%.1f×", seg.zoomLevel))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                    
                    Toggle("Follow Cursor", isOn: Binding(
                        get: { seg.followCursor },
                        set: { newVal in
                            vm.project.metadata.zoomSegments[idx].followCursor = newVal
                            vm.scheduleRebuild()
                        }
                    ))
                    .font(.system(size: 11))
                    .foregroundColor(.white)
                    
                    Button("+0.5s Len") {
                        vm.project.metadata.zoomSegments[idx].endTime = min(
                            vm.project.metadata.duration,
                            seg.endTime + 0.5
                        )
                        vm.scheduleRebuild()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.1)))
                    .buttonStyle(.plain)
                    
                    Spacer()
                    
                    Button(action: { vm.deleteZoomSegment(id: seg.id) }) {
                        HStack(spacing: 3) {
                            Image(systemName: "trash")
                            Text("Remove")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(red: 0.09, green: 0.10, blue: 0.13))
    }
    
    // MARK: - Right Inspector Sidebar
    
    private var inspectorSidebar: some View {
        VStack(spacing: 0) {
            // Inspector Tab Selector
            HStack(spacing: 4) {
                inspectorTabBtn(idx: 0, icon: "paintpalette.fill", title: "Canvas")
                inspectorTabBtn(idx: 1, icon: "cursorarrow.motionlines", title: "Zoom")
                inspectorTabBtn(idx: 2, icon: "video.fill", title: "Camera")
                inspectorTabBtn(idx: 3, icon: "scissors", title: "Trim")
            }
            .padding(10)
            
            Divider().background(Color.white.opacity(0.1))
            
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 16) {
                    if vm.selectedTab == 0 {
                        canvasInspectorTab
                    } else if vm.selectedTab == 1 {
                        zoomCursorInspectorTab
                    } else if vm.selectedTab == 2 {
                        cameraAudioInspectorTab
                    } else {
                        trimExportInspectorTab
                    }
                }
                .padding(16)
            }
        }
        .background(Color(red: 0.10, green: 0.11, blue: 0.14))
    }
    
    private func inspectorTabBtn(idx: Int, icon: String, title: String) -> some View {
        let sel = vm.selectedTab == idx
        return Button(action: { vm.selectedTab = idx }) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(sel ? Color.cyan.opacity(0.22) : Color.clear))
            .foregroundColor(sel ? .cyan : .white.opacity(0.65))
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Inspector Tabs
    
    private var canvasInspectorTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("ASPECT RATIO")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(CapAspectRatio.allCases) { ratio in
                    let sel = vm.project.metadata.studioConfig.aspectRatio == ratio
                    Button(action: {
                        vm.project.metadata.studioConfig.aspectRatio = ratio
                        vm.scheduleRebuild()
                    }) {
                        Text(ratio.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 7).fill(sel ? Color.cyan : Color.white.opacity(0.08)))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            
            sectionTitle("STUDIO BACKDROP")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(CapStudioBackdrop.allCases) { bg in
                    let sel = vm.project.metadata.studioConfig.backdrop == bg
                    Button(action: {
                        vm.project.metadata.studioConfig.backdrop = bg
                        vm.scheduleRebuild()
                    }) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(bg.previewGradient)
                            .frame(height: 36)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(sel ? Color.white : Color.white.opacity(0.18), lineWidth: sel ? 2.5 : 1)
                            )
                            .overlay(
                                Text(bg == .customColor ? "Custom" : "")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(.white)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(bg.rawValue)
                }
            }
            
            if vm.project.metadata.studioConfig.backdrop == .customColor {
                VStack(spacing: 8) {
                    sliderRow(
                        label: "Red",
                        valueText: "\(Int(vm.project.metadata.studioConfig.customBgRed * 255))",
                        value: Binding(
                            get: { vm.project.metadata.studioConfig.customBgRed },
                            set: { vm.project.metadata.studioConfig.customBgRed = $0; vm.scheduleRebuild() }
                        ),
                        range: 0.0...1.0
                    )
                    sliderRow(
                        label: "Green",
                        valueText: "\(Int(vm.project.metadata.studioConfig.customBgGreen * 255))",
                        value: Binding(
                            get: { vm.project.metadata.studioConfig.customBgGreen },
                            set: { vm.project.metadata.studioConfig.customBgGreen = $0; vm.scheduleRebuild() }
                        ),
                        range: 0.0...1.0
                    )
                    sliderRow(
                        label: "Blue",
                        valueText: "\(Int(vm.project.metadata.studioConfig.customBgBlue * 255))",
                        value: Binding(
                            get: { vm.project.metadata.studioConfig.customBgBlue },
                            set: { vm.project.metadata.studioConfig.customBgBlue = $0; vm.scheduleRebuild() }
                        ),
                        range: 0.0...1.0
                    )
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
            }
            
            sliderRow(
                label: "Studio Padding",
                valueText: "\(Int(vm.project.metadata.studioConfig.paddingPercent * 100))%",
                value: Binding(
                    get: { vm.project.metadata.studioConfig.paddingPercent },
                    set: { vm.project.metadata.studioConfig.paddingPercent = $0; vm.scheduleRebuild() }
                ),
                range: 0.0...0.18
            )
            
            sliderRow(
                label: "Corner Radius",
                valueText: "\(Int(vm.project.metadata.studioConfig.cornerRadius))px",
                value: Binding(
                    get: { vm.project.metadata.studioConfig.cornerRadius },
                    set: { vm.project.metadata.studioConfig.cornerRadius = $0; vm.scheduleRebuild() }
                ),
                range: 0.0...40.0
            )
            
            sliderRow(
                label: "Drop Shadow",
                valueText: "\(Int(vm.project.metadata.studioConfig.shadowIntensity * 100))%",
                value: Binding(
                    get: { vm.project.metadata.studioConfig.shadowIntensity },
                    set: { vm.project.metadata.studioConfig.shadowIntensity = $0; vm.scheduleRebuild() }
                ),
                range: 0.0...1.0
            )
        }
    }
    
    private var zoomCursorInspectorTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable Auto-Zoom to Cursor", isOn: Binding(
                get: { vm.project.metadata.studioConfig.autoZoomEnabled },
                set: { vm.project.metadata.studioConfig.autoZoomEnabled = $0; vm.scheduleRebuild() }
            ))
            .font(.system(size: 12.5, weight: .bold))
            .foregroundColor(.white)
            
            sliderRow(
                label: "Default Zoom Depth",
                valueText: String(format: "%.1f×", vm.project.metadata.studioConfig.defaultZoomDepth),
                value: Binding(
                    get: { vm.project.metadata.studioConfig.defaultZoomDepth },
                    set: { vm.project.metadata.studioConfig.defaultZoomDepth = $0 }
                ),
                range: 1.4...3.2
            )
            
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("CAMERA SPRING PHYSICS")
                Picker("", selection: Binding(
                    get: { vm.project.metadata.studioConfig.springSpeed },
                    set: { vm.project.metadata.studioConfig.springSpeed = $0; vm.scheduleRebuild() }
                )) {
                    ForEach(CapSpringSpeed.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .labelsHidden()
            }
            
            Divider().background(Color.white.opacity(0.1))
            
            sectionTitle("CURSOR EFFECTS")
            Toggle("Smooth Cursor Movement", isOn: Binding(
                get: { vm.project.metadata.studioConfig.cursorSmoothingEnabled },
                set: { vm.project.metadata.studioConfig.cursorSmoothingEnabled = $0; vm.scheduleRebuild() }
            ))
            .font(.system(size: 12))
            .foregroundColor(.white)
            
            if !vm.project.metadata.capturedOSCursor {
                Toggle("Cap Vector Pointer Cursor", isOn: Binding(
                    get: { vm.project.metadata.studioConfig.useCustomVectorCursor },
                    set: { vm.project.metadata.studioConfig.useCustomVectorCursor = $0; vm.scheduleRebuild() }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
                
                sliderRow(
                    label: "Cursor Scale",
                    valueText: String(format: "%.1f×", vm.project.metadata.studioConfig.cursorScale),
                    value: Binding(
                        get: { vm.project.metadata.studioConfig.cursorScale },
                        set: { vm.project.metadata.studioConfig.cursorScale = $0; vm.scheduleRebuild() }
                    ),
                    range: 0.8...2.8
                )
                
                Toggle("Highlight Click Ripples", isOn: Binding(
                    get: { vm.project.metadata.studioConfig.showClickRipples },
                    set: { vm.project.metadata.studioConfig.showClickRipples = $0; vm.scheduleRebuild() }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
                
                Toggle("Cursor Spotlight Glow Halo", isOn: Binding(
                    get: { vm.project.metadata.studioConfig.cursorHaloGlow },
                    set: { vm.project.metadata.studioConfig.cursorHaloGlow = $0; vm.scheduleRebuild() }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
                
                HStack(spacing: 8) {
                    Text("Ripple Accent")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    ForEach(CapCursorRippleColor.allCases) { col in
                        Button(action: {
                            vm.project.metadata.studioConfig.rippleColor = col
                            vm.scheduleRebuild()
                        }) {
                            Circle()
                                .fill(col.swiftUIColor)
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .stroke(vm.project.metadata.studioConfig.rippleColor == col ? Color.white : Color.clear, lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
    
    private var cameraAudioInspectorTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("WEBCAM PICTURE-IN-PICTURE")
            if vm.project.webcamVideoURL != nil {
                Toggle("Show Webcam Bubble Overlay", isOn: Binding(
                    get: { vm.project.metadata.studioConfig.showWebcamPIP },
                    set: { vm.project.metadata.studioConfig.showWebcamPIP = $0; vm.scheduleRebuild() }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Corner Placement")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.7))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(CapWebcamCorner.allCases) { corner in
                            let sel = vm.project.metadata.studioConfig.webcamCorner == corner
                            Button(action: {
                                vm.project.metadata.studioConfig.webcamCorner = corner
                                vm.scheduleRebuild()
                            }) {
                                Text(corner.rawValue)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(sel ? Color.cyan : Color.white.opacity(0.08)))
                                    .foregroundColor(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                
                HStack {
                    Text("Shape")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    ForEach(CapWebcamShape.allCases) { shape in
                        Button(shape.rawValue) {
                            vm.project.metadata.studioConfig.webcamShape = shape
                            vm.scheduleRebuild()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(vm.project.metadata.studioConfig.webcamShape == shape ? Color.cyan : Color.white.opacity(0.08)))
                        .foregroundColor(.white)
                        .buttonStyle(.plain)
                    }
                }
                
                HStack {
                    Text("Size")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    ForEach(CapWebcamSize.allCases) { sz in
                        Button(sz.rawValue) {
                            vm.project.metadata.studioConfig.webcamSize = sz
                            vm.scheduleRebuild()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(vm.project.metadata.studioConfig.webcamSize == sz ? Color.cyan : Color.white.opacity(0.08)))
                        .foregroundColor(.white)
                        .buttonStyle(.plain)
                    }
                }
                
                Toggle("Mirror Webcam", isOn: Binding(
                    get: { vm.project.metadata.studioConfig.mirrorWebcam },
                    set: { vm.project.metadata.studioConfig.mirrorWebcam = $0; vm.scheduleRebuild() }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
            } else {
                Text("Webcam PIP wasn't enabled for this clip. Turn on the Webcam toggle on the Cap Toolbar before recording to composite it cleanly!")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.6))
            }
            
            Divider().background(Color.white.opacity(0.1))
            
            sectionTitle("AUDIO MIX")
            sliderRow(
                label: "System Audio",
                valueText: "\(Int(vm.project.metadata.studioConfig.systemAudioVolume * 100))%",
                value: Binding(
                    get: { vm.project.metadata.studioConfig.systemAudioVolume },
                    set: { vm.project.metadata.studioConfig.systemAudioVolume = $0; vm.scheduleRebuild() }
                ),
                range: 0.0...1.5
            )
            
            if vm.project.micAudioURL != nil {
                sliderRow(
                    label: "Microphone Voice",
                    valueText: "\(Int(vm.project.metadata.studioConfig.micAudioVolume * 100))%",
                    value: Binding(
                        get: { vm.project.metadata.studioConfig.micAudioVolume },
                        set: { vm.project.metadata.studioConfig.micAudioVolume = $0; vm.scheduleRebuild() }
                    ),
                    range: 0.0...1.5
                )
            }
        }
    }
    
    private var trimExportInspectorTab: some View {
        let total = max(0.3, vm.project.metadata.duration)
        return VStack(alignment: .leading, spacing: 14) {
            sectionTitle("TRIM CLIP")
            
            sliderRow(
                label: "Trim Start",
                valueText: formatTime(vm.project.metadata.studioConfig.trimStart),
                value: Binding(
                    get: { vm.project.metadata.studioConfig.trimStart },
                    set: { newStart in
                        let maxStart = max(0, (vm.project.metadata.studioConfig.trimEnd > 0 ? vm.project.metadata.studioConfig.trimEnd : total) - 0.3)
                        vm.project.metadata.studioConfig.trimStart = min(newStart, maxStart)
                        vm.scheduleRebuild()
                    }
                ),
                range: 0.0...max(0.2, total - 0.3)
            )
            
            sliderRow(
                label: "Trim End",
                valueText: formatTime(vm.project.metadata.studioConfig.trimEnd > 0 ? vm.project.metadata.studioConfig.trimEnd : total),
                value: Binding(
                    get: { vm.project.metadata.studioConfig.trimEnd > 0 ? vm.project.metadata.studioConfig.trimEnd : total },
                    set: { newEnd in
                        let minEnd = vm.project.metadata.studioConfig.trimStart + 0.3
                        vm.project.metadata.studioConfig.trimEnd = max(minEnd, min(total, newEnd))
                        vm.scheduleRebuild()
                    }
                ),
                range: 0.3...total
            )
            
            Button("Reset Trim to Full Clip") {
                vm.project.metadata.studioConfig.trimStart = 0
                vm.project.metadata.studioConfig.trimEnd = total
                vm.scheduleRebuild()
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.cyan)
            .buttonStyle(.plain)
            
            Divider().background(Color.white.opacity(0.1))
            
            sectionTitle("LIBRARY & FILES")
            Button(action: { service.openRecordingsFolder() }) {
                HStack {
                    Image(systemName: "folder.fill")
                    Text("Open ~/Movies/Cap Studio")
                }
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1)))
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
    }
    
    // MARK: - Helpers
    
    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundColor(.white.opacity(0.5))
    }
    
    private func sliderRow(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.white)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.cyan)
            }
            Slider(value: value, in: range)
                .accentColor(.cyan)
        }
    }
    
    private func formatTime(_ secs: TimeInterval) -> String {
        let s = max(0, Int(secs))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
