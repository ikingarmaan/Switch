import Cocoa
import AVFoundation
import SwiftUI

public extension Notification.Name {
    static let cameraPreviewDidChange = Notification.Name("SwitchCameraPreviewDidChange")
}

// MARK: - Dedicated Key-Responsive Panel Subclass

public final class CameraPreviewPanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    
    public override func keyDown(with event: NSEvent) {
        // Esc key exits Full Screen mode
        if event.keyCode == 53 {
            if CameraPreviewService.shared.isFullScreen {
                DispatchQueue.main.async {
                    CameraPreviewService.shared.toggleFullScreen()
                }
                return
            }
        }
        // Space key takes photo when not recording video
        if event.keyCode == 49 && !CameraPreviewService.shared.isRecordingVideo {
            DispatchQueue.main.async {
                CameraPreviewService.shared.takePhoto()
            }
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Camera Preview Service Singleton

public final class CameraPreviewService: NSObject, ObservableObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    public static let shared = CameraPreviewService()
    
    // Published State
    @Published public private(set) var isRunning: Bool = false
    @Published public var isMirrored: Bool = true
    @Published public var hasPermission: Bool = true
    @Published public private(set) var isRecordingVideo: Bool = false
    @Published public private(set) var recordingDuration: TimeInterval = 0
    @Published public private(set) var isFullScreen: Bool = false
    @Published public private(set) var isFlashing: Bool = false
    @Published public private(set) var toastMessage: String? = nil
    @Published public private(set) var lastSavedURL: URL? = nil
    
    // AVFoundation Session & Outputs
    private var captureSession: AVCaptureSession?
    private var photoOutput: AVCapturePhotoOutput?
    private var movieFileOutput: AVCaptureMovieFileOutput?
    private var previewPanel: CameraPreviewPanel?
    private let sessionQueue = DispatchQueue(label: "com.armank.switch.cameraQueue")
    
    // Recording & Toast Timers
    private var recordingTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?
    private var normalFrame: NSRect?
    
    public var statusSubtitle: String {
        if !isRunning {
            return "Off"
        }
        if isRecordingVideo {
            return "REC \(formattedRecordingDuration)"
        }
        if isFullScreen {
            return "Full Screen"
        }
        return "Active"
    }
    
    public var formattedRecordingDuration: String {
        let mins = Int(recordingDuration) / 60
        let secs = Int(recordingDuration) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
    
    override private init() {
        super.init()
    }
    
    // MARK: - Lifecycle Controls
    
    public func setEnabled(_ enable: Bool) {
        if enable {
            start()
        } else {
            stop()
        }
    }
    
    public func start() {
        guard !isRunning else { return }
        
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            self.hasPermission = true
            setupAndStartCapture()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.hasPermission = true
                        self?.setupAndStartCapture()
                    } else {
                        self?.hasPermission = false
                        self?.showPanel()
                        NotificationCenter.default.post(name: .cameraPreviewDidChange, object: false)
                    }
                }
            }
        case .denied, .restricted:
            self.hasPermission = false
            showPanel()
            NotificationCenter.default.post(name: .cameraPreviewDidChange, object: false)
        @unknown default:
            break
        }
    }
    
    public func stop() {
        if isRecordingVideo {
            stopRecording()
        }
        if isFullScreen {
            setFullScreen(false)
        }
        
        guard isRunning else { return }
        isRunning = false
        
        sessionQueue.async { [weak self] in
            if let session = self?.captureSession, session.isRunning {
                session.stopRunning()
            }
        }
        
        hidePanel()
        NotificationCenter.default.post(name: .cameraPreviewDidChange, object: false)
    }
    
    // MARK: - AVFoundation Capture Setup
    
    private func setupAndStartCapture() {
        if captureSession == nil {
            let session = AVCaptureSession()
            session.sessionPreset = .high
            
            // Video Input
            guard let videoDevice = AVCaptureDevice.default(for: .video) else {
                print("No video capture device available")
                return
            }
            
            do {
                let videoInput = try AVCaptureDeviceInput(device: videoDevice)
                if session.canAddInput(videoInput) {
                    session.addInput(videoInput)
                }
                
                // Audio Input for Video Recording
                if let audioDevice = AVCaptureDevice.default(for: .audio),
                   let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
                   session.canAddInput(audioInput) {
                    session.addInput(audioInput)
                }
                
                // Photo Output
                let pOut = AVCapturePhotoOutput()
                if session.canAddOutput(pOut) {
                    session.addOutput(pOut)
                    self.photoOutput = pOut
                }
                
                // Movie File Output
                let mOut = AVCaptureMovieFileOutput()
                if session.canAddOutput(mOut) {
                    session.addOutput(mOut)
                    self.movieFileOutput = mOut
                }
                
                self.captureSession = session
            } catch {
                print("Error setting up camera input: \(error)")
                return
            }
        }
        
        sessionQueue.async { [weak self] in
            guard let session = self?.captureSession else { return }
            if !session.isRunning {
                session.startRunning()
            }
            DispatchQueue.main.async {
                self?.isRunning = true
                self?.showPanel()
                NotificationCenter.default.post(name: .cameraPreviewDidChange, object: true)
            }
        }
    }
    
    // MARK: - Photo Capture ("Click Pics")
    
    public func takePhoto() {
        guard isRunning, let photoOut = photoOutput else { return }
        
        if let connection = photoOut.connection(with: .video) {
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = isMirrored
            }
        }
        
        // Visual shutter flash and audio feedback
        DispatchQueue.main.async {
            self.isFlashing = true
            NSSound(named: "Tink")?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self.isFlashing = false
            }
        }
        
        let settings = AVCapturePhotoSettings()
        photoOut.capturePhoto(with: settings, delegate: self)
    }
    
    public func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else {
            print("Failed to capture photo: \(String(describing: error))")
            return
        }
        
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let filename = "Photo \(formatter.string(from: Date())).jpg"
        let fileURL = desktop.appendingPathComponent(filename)
        
        do {
            try data.write(to: fileURL)
            DispatchQueue.main.async {
                self.lastSavedURL = fileURL
                self.showToast("📸 Photo saved to Desktop")
                NSSound(named: "Glass")?.play()
            }
        } catch {
            print("Failed to save photo to Desktop: \(error)")
        }
    }
    
    // MARK: - Video Recording ("Click Videos")
    
    public func startRecording() {
        guard isRunning, !isRecordingVideo else { return }
        guard let movieOut = movieFileOutput else { return }
        
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let filename = "Video \(formatter.string(from: Date())).mp4"
        let fileURL = desktop.appendingPathComponent(filename)
        
        if let connection = movieOut.connection(with: .video) {
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = isMirrored
            }
        }
        
        NSSound(named: "Tink")?.play()
        movieOut.startRecording(to: fileURL, recordingDelegate: self)
    }
    
    public func stopRecording() {
        guard isRecordingVideo else { return }
        movieFileOutput?.stopRecording()
    }
    
    public func toggleRecording() {
        if isRecordingVideo {
            stopRecording()
        } else {
            startRecording()
        }
    }
    
    public func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async {
            self.isRecordingVideo = true
            self.recordingDuration = 0
            self.startRecordingTimer()
        }
    }
    
    public func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async {
            self.isRecordingVideo = false
            self.stopRecordingTimer()
            if error == nil || ((error as? NSError)?.code ?? -1) == 0 {
                self.lastSavedURL = outputFileURL
                self.showToast("🎥 Video saved to Desktop")
                NSSound(named: "Glass")?.play()
            }
        }
    }
    
    private func startRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, self.isRecordingVideo else { return }
            self.recordingDuration += 0.5
        }
    }
    
    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }
    
    // MARK: - Full Screen Mode
    
    public func toggleFullScreen() {
        setFullScreen(!isFullScreen)
    }
    
    public func setFullScreen(_ fullScreen: Bool) {
        guard let panel = previewPanel, let screen = panel.screen ?? NSScreen.main else { return }
        guard isFullScreen != fullScreen else { return }
        
        isFullScreen = fullScreen
        
        if fullScreen {
            normalFrame = panel.frame
            panel.level = .floating
            panel.setFrame(screen.frame, display: true, animate: true)
        } else {
            let restore = normalFrame ?? defaultFrame(for: screen)
            panel.level = .floating
            panel.setFrame(restore, display: true, animate: true)
        }
    }
    
    private func defaultFrame(for screen: NSScreen) -> NSRect {
        let screenFrame = screen.frame
        let visibleFrame = screen.visibleFrame
        let width: CGFloat = 360
        let height: CGFloat = 290
        let x = screenFrame.midX - (width / 2)
        let y = visibleFrame.maxY - height - 2
        return NSRect(x: x, y: y, width: width, height: height)
    }
    
    // MARK: - Toasts & Desktop Helpers
    
    public func showToast(_ message: String) {
        toastWorkItem?.cancel()
        toastMessage = message
        let item = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.3)) {
                self?.toastMessage = nil
            }
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }
    
    public func openDesktopFolder() {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
        if let lastURL = lastSavedURL, FileManager.default.fileExists(atPath: lastURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([lastURL])
        } else {
            NSWorkspace.shared.open(desktop)
        }
    }
    
    // MARK: - Window Presentation
    
    private func setupPanelIfNeeded() {
        if previewPanel != nil { return }
        
        guard let screen = NSScreen.main else { return }
        let frame = defaultFrame(for: screen)
        
        let panel = CameraPreviewPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 280, height: 220)
        panel.maxSize = NSSize(width: 10000, height: 10000)
        
        let hostingView = NSHostingView(rootView: CameraPreviewHUDView(service: self))
        panel.contentView = hostingView
        self.previewPanel = panel
    }
    
    private func showPanel() {
        setupPanelIfNeeded()
        
        if let panel = previewPanel, let screen = NSScreen.main {
            if !panel.isVisible {
                let frame = defaultFrame(for: screen)
                panel.setFrame(frame, display: false)
            }
        }
        
        previewPanel?.orderFrontRegardless()
    }
    
    private func hidePanel() {
        previewPanel?.orderOut(nil)
    }
    
    func getCaptureSession() -> AVCaptureSession? {
        return captureSession
    }
}

// MARK: - Native Window Drag Handle

private struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView {
        return WindowDragNSView()
    }
    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

private final class WindowDragNSView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

// MARK: - Camera Feed View Representable

private struct CameraVideoView: NSViewRepresentable {
    let session: AVCaptureSession?
    let isMirrored: Bool
    
    func makeNSView(context: Context) -> CameraVideoNSView {
        let view = CameraVideoNSView()
        view.setSession(session, isMirrored: isMirrored)
        return view
    }
    
    func updateNSView(_ nsView: CameraVideoNSView, context: Context) {
        nsView.setSession(session, isMirrored: isMirrored)
    }
}

private final class CameraVideoNSView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 14
        layer?.backgroundColor = NSColor.black.cgColor
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func setSession(_ session: AVCaptureSession?, isMirrored: Bool) {
        guard let session = session else { return }
        
        if previewLayer == nil {
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            self.layer?.addSublayer(layer)
            self.previewLayer = layer
        } else {
            previewLayer?.session = session
        }
        
        if let connection = previewLayer?.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isMirrored
        }
        
        layoutLayer()
    }
    
    override func layout() {
        super.layout()
        layoutLayer()
    }
    
    private func layoutLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer?.frame = bounds
        CATransaction.commit()
    }
}

// MARK: - SwiftUI HUD View

private struct CameraPreviewHUDView: View {
    @ObservedObject var service: CameraPreviewService
    
    var body: some View {
        ZStack {
            if service.isFullScreen {
                fullScreenLayout
            } else {
                windowedLayout
            }
        }
    }
    
    // MARK: - Windowed Layout
    
    private var windowedLayout: some View {
        VStack(spacing: 0) {
            // Top Notch Anchor Pill (visual connector to physical camera)
            HStack {
                Spacer()
                Capsule()
                .fill(Color.white.opacity(0.35))
                .frame(width: 40, height: 4)
                Spacer()
            }
            .padding(.top, 6)
            .padding(.bottom, 2)
            .background(WindowDragHandle())
            
            // Header Bar (Draggable handle + controls)
            HStack(spacing: 8) {
                // Live indicator dot & Title
                HStack(spacing: 6) {
                    Circle()
                        .fill(service.isRecordingVideo ? Color.red : (service.isRunning ? Color.green : Color.orange))
                        .frame(width: 8, height: 8)
                        .shadow(color: (service.isRecordingVideo ? Color.red : Color.green).opacity(0.8), radius: 3)
                    
                    if service.isRecordingVideo {
                        Text("REC \(service.formattedRecordingDuration)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.red)
                    } else {
                        Text("Camera Preview")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
                
                Spacer()
                
                // Full Screen Button
                Button(action: {
                    service.toggleFullScreen()
                }) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help("Enter Full Screen Mode (Esc to Exit)")
                
                // Flip / Mirror Button
                Button(action: {
                    service.isMirrored.toggle()
                }) {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                        .font(.system(size: 10))
                        .foregroundColor(service.isMirrored ? .accentColor : .white.opacity(0.7))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help(service.isMirrored ? "Mirror: ON" : "Mirror: OFF")
                
                // Close Button
                Button(action: {
                    service.stop()
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.white.opacity(0.8))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help("Close Preview")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(WindowDragHandle())
            
            // Video & Interactive Controls Container
            ZStack(alignment: .bottom) {
                // Video Feed
                videoContentLayer
                
                // Flash Overlay on Shutter
                Color.white
                    .opacity(service.isFlashing ? 0.85 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .allowsHitTesting(false)
                
                // Toast notification pill
                if let toast = service.toastMessage {
                    VStack {
                        Button(action: {
                            service.openDesktopFolder()
                        }) {
                            HStack(spacing: 6) {
                                Text(toast)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                Image(systemName: "arrow.forward.circle.fill")
                                    .font(.system(size: 11))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.black.opacity(0.82)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 8)
                        
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                
                // Bottom Shutter Controls Floating Bar
                if service.hasPermission && service.isRunning {
                    HStack(spacing: 16) {
                        // Take Photo Button ("Click Pic")
                        Button(action: {
                            service.takePhoto()
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "camera.shutter.button.fill")
                                    .font(.system(size: 13))
                                Text("Photo")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.22))
                                    .overlay(Capsule().stroke(Color.white.opacity(0.4), lineWidth: 1))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Click Picture (Saves to Desktop)")
                        
                        // Record Video Button ("Click Video")
                        Button(action: {
                            service.toggleRecording()
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: service.isRecordingVideo ? "stop.fill" : "record.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(service.isRecordingVideo ? .white : .red)
                                Text(service.isRecordingVideo ? "Stop" : "Video")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(service.isRecordingVideo ? Color.red.opacity(0.85) : Color.white.opacity(0.22))
                                    .overlay(Capsule().stroke(service.isRecordingVideo ? Color.red : Color.white.opacity(0.4), lineWidth: 1))
                            )
                        }
                        .buttonStyle(.plain)
                        .help(service.isRecordingVideo ? "Stop Recording (Saves to Desktop)" : "Record Video (Saves to Desktop)")
                        
                        // Desktop Folder Button
                        Button(action: {
                            service.openDesktopFolder()
                        }) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.8))
                                .padding(6)
                                .background(Circle().fill(Color.white.opacity(0.18)))
                        }
                        .buttonStyle(.plain)
                        .help("Open Desktop Folder")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.65))
                            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    )
                    .padding(.bottom, 8)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.1, green: 0.1, blue: 0.12).opacity(0.88)
                WindowDragHandle()
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.18), lineWidth: 1.2)
        )
    }
    
    // MARK: - Full Screen Layout
    
    private var fullScreenLayout: some View {
        ZStack {
            // Full screen video background
            Color.black.edgesIgnoringSafeArea(.all)
            
            if service.hasPermission {
                if let session = service.getCaptureSession() {
                    CameraVideoView(session: session, isMirrored: service.isMirrored)
                        .edgesIgnoringSafeArea(.all)
                }
            }
            
            // Flash on Shutter
            Color.white
                .opacity(service.isFlashing ? 0.85 : 0)
                .edgesIgnoringSafeArea(.all)
                .allowsHitTesting(false)
            
            // Top Toast Banner
            if let toast = service.toastMessage {
                VStack {
                    Button(action: {
                        service.openDesktopFolder()
                    }) {
                        HStack(spacing: 8) {
                            Text(toast)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Image(systemName: "arrow.forward.circle.fill")
                                .font(.system(size: 13))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.8)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 40)
                    
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            
            // Full Screen Floating Control Bar (Cinema Dock at Bottom)
            VStack {
                Spacer()
                
                HStack(spacing: 20) {
                    // Shutter Photo Button
                    Button(action: {
                        service.takePhoto()
                    }) {
                        VStack(spacing: 3) {
                            ZStack {
                                Circle()
                                    .stroke(Color.white, lineWidth: 2.5)
                                    .frame(width: 46, height: 46)
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 36, height: 36)
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 15))
                                    .foregroundColor(.black)
                            }
                            Text("Photo")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Take Photo (Space)")
                    
                    // Video Recording Button
                    Button(action: {
                        service.toggleRecording()
                    }) {
                        VStack(spacing: 3) {
                            ZStack {
                                Circle()
                                    .stroke(service.isRecordingVideo ? Color.red : Color.white, lineWidth: 2.5)
                                    .frame(width: 46, height: 46)
                                if service.isRecordingVideo {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.red)
                                        .frame(width: 22, height: 22)
                                } else {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 36, height: 36)
                                }
                            }
                            Text(service.isRecordingVideo ? service.formattedRecordingDuration : "Video")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(service.isRecordingVideo ? .red : .white)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(service.isRecordingVideo ? "Stop Recording Video" : "Record Video")
                    
                    // Mirror Toggle
                    Button(action: {
                        service.isMirrored.toggle()
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                                .font(.system(size: 16))
                                .foregroundColor(service.isMirrored ? .accentColor : .white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.15)))
                            Text("Mirror")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                    .buttonStyle(.plain)
                    
                    // Desktop Folder
                    Button(action: {
                        service.openDesktopFolder()
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.15)))
                            Text("Desktop")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Open Desktop Folder in Finder")
                    
                    // Exit Fullscreen Button
                    Button(action: {
                        service.toggleFullScreen()
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 16))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.15)))
                            Text("Exit (Esc)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Exit Full Screen (Esc)")
                    
                    // Close Camera
                    Button(action: {
                        service.stop()
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white.opacity(0.8))
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.15)))
                            Text("Close")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Close Camera Preview")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.75))
                        .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                        .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                )
                .padding(.bottom, 36)
            }
        }
    }
    
    // MARK: - Video Content Layer
    
    private var videoContentLayer: some View {
        ZStack {
            if service.hasPermission {
                if let session = service.getCaptureSession() {
                    CameraVideoView(session: session, isMirrored: service.isMirrored)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        )
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("Connecting camera...")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
            } else {
                // Permission Required View
                VStack(spacing: 10) {
                    Image(systemName: "camera.badge.ellipsis")
                        .font(.system(size: 28))
                        .foregroundColor(.orange)
                    
                    Text("Camera Permission Required")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    
                    Text("Allow Switch to access your camera in System Settings.")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    
                    Button(action: {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                            NSWorkspace.shared.open(url)
                        }
                    }) {
                        Text("Open Settings")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}
