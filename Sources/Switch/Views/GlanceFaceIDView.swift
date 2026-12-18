import SwiftUI
import AVFoundation
import Cocoa

// MARK: - View State (No @State macros to avoid SwiftUIMacros issues)

final class GlanceSetupViewState: ObservableObject {
    @Published var currentStep: Int = 0
    @Published var passwordInput: String = ""
    @Published var showPassword: Bool = false
    @Published var passwordFeedback: String? = nil
    @Published var isPasswordError: Bool = false
    @Published var isVerifyingPassword: Bool = false
    @Published var confirmReset: Bool = false
    
    init(service: GlanceFaceIDService) {
        if service.isEnrolled && service.hasPasswordSaved {
            self.currentStep = 2
        } else if service.isEnrolled {
            self.currentStep = 1
        } else {
            self.currentStep = 0
        }
    }
}

// MARK: - Dynamic Island / Notch Pill Overlay View

public struct GlanceNotchHUDView: View {
    @ObservedObject public var service: GlanceFaceIDService
    
    public init(service: GlanceFaceIDService) {
        self.service = service
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                iconView
                    .frame(width: 26, height: 26)
                
                VStack(alignment: .leading, spacing: 1) {
                    Text(primaryTitle)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    if let sub = secondaryTitle {
                        Text(sub)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.72))
                    }
                }
                
                Spacer(minLength: 4)
                
                rightAccessory
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minWidth: 210, maxWidth: 280, minHeight: 42)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.92))
                    .overlay(
                        Capsule()
                            .strokeBorder(borderColor, lineWidth: 1.2)
                    )
                    .shadow(color: accentColor.opacity(0.35), radius: 12, y: 4)
            )
            
            Spacer()
        }
        .frame(width: 290, height: 54)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: service.hudState)
    }
    
    @ViewBuilder
    private var iconView: some View {
        switch service.hudState {
        case .hidden:
            EmptyView()
        case .scanning:
            ZStack {
                Circle()
                    .fill(Color.cyan.opacity(0.18))
                Image(systemName: "faceid")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.cyan)
            }
        case .liveness:
            ZStack {
                Circle()
                    .fill(Color.indigo.opacity(0.22))
                Image(systemName: "eye.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(red: 0.62, green: 0.58, blue: 1.0))
            }
        case .matched:
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.24))
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.green)
            }
        case .failed:
            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.22))
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.red)
            }
        }
    }
    
    @ViewBuilder
    private var rightAccessory: some View {
        switch service.hudState {
        case .scanning:
            ProgressView()
                .scaleEffect(0.55)
                .frame(width: 16, height: 16)
        case .liveness:
            Circle()
                .fill(Color.indigo)
                .frame(width: 8, height: 8)
        case .matched(let conf):
            Text("\(conf)%")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundColor(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.green.opacity(0.18)))
        case .failed:
            Image(systemName: "lock.fill")
                .font(.system(size: 11))
                .foregroundColor(.red.opacity(0.85))
        case .hidden:
            EmptyView()
        }
    }
    
    private var primaryTitle: String {
        switch service.hudState {
        case .hidden: return ""
        case .scanning(let status, _): return status
        case .liveness: return "Liveness Check"
        case .matched: return "Face ID • Unlocked"
        case .failed(let reason): return reason
        }
    }
    
    private var secondaryTitle: String? {
        switch service.hudState {
        case .liveness(let hint): return hint
        case .scanning: return "Look at camera"
        default: return nil
        }
    }
    
    private var accentColor: Color {
        switch service.hudState {
        case .hidden: return .clear
        case .scanning: return .cyan
        case .liveness: return .indigo
        case .matched: return .green
        case .failed: return .red
        }
    }
    
    private var borderColor: Color {
        accentColor.opacity(0.55)
    }
}

// MARK: - Mirrored Camera Scanner NSView

private struct GlanceScannerCameraView: NSViewRepresentable {
    let session: AVCaptureSession?
    
    func makeNSView(context: Context) -> GlanceScannerCameraNSView {
        let view = GlanceScannerCameraNSView()
        view.setSession(session)
        return view
    }
    
    func updateNSView(_ nsView: GlanceScannerCameraNSView, context: Context) {
        nsView.setSession(session)
    }
}

private final class GlanceScannerCameraNSView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func setSession(_ session: AVCaptureSession?) {
        guard let session = session else {
            previewLayer?.session = nil
            return
        }
        if previewLayer == nil {
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            self.layer?.addSublayer(layer)
            self.previewLayer = layer
        } else {
            previewLayer?.session = session
        }
        
        if let conn = previewLayer?.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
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

// MARK: - Easy 3-Step Setup & Management Window

public struct GlanceFaceIDSetupView: View {
    @ObservedObject public var service: GlanceFaceIDService
    @StateObject private var state: GlanceSetupViewState
    public var onClose: () -> Void
    
    public init(service: GlanceFaceIDService, onClose: @escaping () -> Void) {
        self.service = service
        self._state = StateObject(wrappedValue: GlanceSetupViewState(service: service))
        self.onClose = onClose
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.16, green: 0.56, blue: 1.0), Color(red: 0.42, green: 0.30, blue: 0.96)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                    Image(systemName: "faceid")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("Face ID Unlock (Glance)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("Unlock your Mac automatically with your webcam")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.68))
                }
                
                Spacer()
                
                statusPill
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)
            
            // Stepper Tabs
            HStack(spacing: 8) {
                stepTab(index: 0, number: "1", title: "Scan Face", completed: service.isEnrolled)
                stepTab(index: 1, number: "2", title: "Mac Password", completed: service.hasPasswordSaved)
                stepTab(index: 2, number: "3", title: "Enable & Test", completed: service.isFullyConfigured && service.isAccessibilityGranted)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
            
            Divider()
                .background(Color.white.opacity(0.12))
            
            // Main Step Content
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 16) {
                    if state.currentStep == 0 {
                        faceScanStepView
                    } else if state.currentStep == 1 {
                        passwordStepView
                    } else {
                        permissionsAndTestStepView
                    }
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            Divider()
                .background(Color.white.opacity(0.12))
            
            // Bottom Action Bar
            bottomFooterBar
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(width: 520, height: 610)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.92)
            }
        )
        .onReceive(service.$enrollmentProgress) { progress in
            if progress >= service.targetEnrollmentSamples && state.currentStep == 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
                    if state.currentStep == 0 && service.isEnrolled {
                        state.currentStep = service.hasPasswordSaved ? 2 : 1
                    }
                }
            }
        }
    }
    
    private var statusPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(service.isEnabled ? Color.green : (service.isFullyConfigured ? Color.orange : Color.gray))
                .frame(width: 7, height: 7)
            Text(service.isEnabled ? "Active" : (service.isFullyConfigured ? "Paused" : "Setup Needed"))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.88))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.10)))
    }
    
    private func stepTab(index: Int, number: String, title: String, completed: Bool) -> some View {
        let isSelected = state.currentStep == index
        return Button(action: {
            if state.currentStep == 0 && index != 0 {
                service.cancelEnrollment()
            }
            if state.currentStep == 2 && index != 2 {
                service.stopLiveTest()
            }
            state.currentStep = index
        }) {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(completed ? Color.green : (isSelected ? Color.accentColor : Color.white.opacity(0.15)))
                        .frame(width: 18, height: 18)
                    if completed {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white)
                    } else {
                        Text(number)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? .white : .white.opacity(0.68))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.white.opacity(0.13) : Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isSelected ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Step 1: Face Scan View
    
    private var faceScanStepView: some View {
        VStack(spacing: 16) {
            // Circular Apple Face ID Reticle
            ZStack {
                // Radial Progress Segments (24 ticks)
                let filledTicks = Int((Double(service.enrollmentProgress) / Double(service.targetEnrollmentSamples)) * 24.0)
                ForEach(0..<24, id: \.self) { i in
                    let isFilled = service.isEnrolling ? (i < filledTicks) : (service.isEnrolled)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isFilled ? Color.green : (service.liveFaceDetected && service.isEnrolling ? Color.cyan.opacity(0.45) : Color.white.opacity(0.18)))
                        .frame(width: 3.5, height: isFilled ? 14 : 10)
                        .offset(y: -106)
                        .rotationEffect(.degrees(Double(i) * 15.0))
                }
                
                // Inner Camera Circle
                ZStack {
                    if service.isEnrolling, let session = service.getCaptureSession() {
                        GlanceScannerCameraView(session: session)
                    } else if service.isEnrolled {
                        ZStack {
                            Color.green.opacity(0.12)
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 52))
                                    .foregroundColor(.green)
                                Text("\(service.enrolledTemplatesCount) Face Templates")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                            }
                        }
                    } else {
                        ZStack {
                            Color.black.opacity(0.55)
                            VStack(spacing: 8) {
                                Image(systemName: "faceid")
                                    .font(.system(size: 48, weight: .light))
                                    .foregroundColor(.cyan)
                                Text("Ready to Scan")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.75))
                            }
                        }
                    }
                }
                .frame(width: 184, height: 184)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(
                            service.isEnrolling ? (service.liveFaceDetected ? Color.green : Color.orange) : Color.white.opacity(0.2),
                            lineWidth: 2
                        )
                )
            }
            .frame(height: 228)
            
            // Guidance Banner
            VStack(spacing: 4) {
                Text(service.isEnrolling ? service.enrollmentGuidance : (service.isEnrolled ? "Your Face ID is enrolled locally and encrypted." : "Click below to automatically scan your face in ~3 seconds."))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                
                Text("Raw images are never saved — only mathematical facial vectors are kept locally.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            
            if !service.hasCameraPermission {
                Button(action: {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    HStack {
                        Image(systemName: "camera.badge.ellipsis")
                        Text("Allow Camera Access in System Settings")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.orange))
                }
                .buttonStyle(.plain)
            }
            
            // Scan Controls
            HStack(spacing: 10) {
                if service.isEnrolling {
                    Button(action: {
                        service.cancelEnrollment()
                    }) {
                        Text("Cancel Scan")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(action: {
                        service.startEnrollment(appendAlternateLook: false)
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "faceid")
                            Text(service.isEnrolled ? "Re-Scan Primary Face" : "Start Face ID Scan")
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                    
                    if service.isEnrolled {
                        Button(action: {
                            service.startEnrollment(appendAlternateLook: true)
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "eyeglasses")
                                Text("Add Alternate Look")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Add an extra scan wearing glasses or under night lighting")
                    }
                }
            }
        }
    }
    
    // MARK: - Step 2: Password Setup View
    
    private var passwordStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Link Your Mac Login Password")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                
                Text("macOS requires third-party Face ID apps to enter your Mac login password on wake. Switch verifies your password natively and encrypts it with AES-256-GCM inside your macOS Keychain.")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.70))
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            if service.hasPasswordSaved {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Password Verified & Encrypted in Keychain")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(.white)
                        Text("Account: \(NSUserName()) • AES-GCM Protected")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.65))
                    }
                    Spacer()
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.green.opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.green.opacity(0.45), lineWidth: 1))
                )
            }
            
            // Account + Password Box
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "person.crop.circle.fill")
                        .foregroundColor(.accentColor)
                    Text("macOS Account:")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.75))
                    Text(NSUserName())
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                    Spacer()
                }
                
                HStack(spacing: 8) {
                    if state.showPassword {
                        TextField("Enter Mac login password", text: $state.passwordInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .onSubmit {
                                submitPassword(skipCheck: false)
                            }
                    } else {
                        SecureField("Enter Mac login password", text: $state.passwordInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .onSubmit {
                                submitPassword(skipCheck: false)
                            }
                    }
                    
                    Button(action: {
                        state.showPassword.toggle()
                    }) {
                        Image(systemName: state.showPassword ? "eye.slash.fill" : "eye.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.black.opacity(0.35))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.18), lineWidth: 1))
                )
                
                if let msg = state.passwordFeedback {
                    HStack(spacing: 6) {
                        Image(systemName: state.isPasswordError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        Text(msg)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(state.isPasswordError ? .red : .green)
                }
                
                HStack(spacing: 10) {
                    Button(action: {
                        submitPassword(skipCheck: false)
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.shield.fill")
                            Text(service.hasPasswordSaved ? "Update & Verify Password" : "Verify & Save Password")
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                    .disabled(state.passwordInput.isEmpty)
                    .opacity(state.passwordInput.isEmpty ? 0.55 : 1.0)
                    
                    if state.isPasswordError && !state.passwordInput.isEmpty {
                        Button(action: {
                            submitPassword(skipCheck: true)
                        }) {
                            Text("Save Anyway")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.75))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.06))
            )
        }
    }
    
    private func submitPassword(skipCheck: Bool) {
        let pw = state.passwordInput
        let res = service.verifyAndSavePassword(pw, skipOSVerification: skipCheck)
        state.passwordFeedback = res.message
        state.isPasswordError = !res.success
        if res.success {
            state.passwordInput = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                state.currentStep = 2
            }
        }
    }
    
    // MARK: - Step 3: Permissions, Settings & Live Test View
    
    private var permissionsAndTestStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Readiness Checklist
            VStack(alignment: .leading, spacing: 8) {
                Text("SETUP CHECKLIST")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                
                checklistRow(
                    icon: "camera.fill",
                    title: "Camera Permission",
                    isOK: service.hasCameraPermission,
                    okText: "Granted",
                    fixText: "Grant Camera",
                    action: {
                        service.requestCameraAccess { ok in
                            if !ok, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                )
                
                checklistRow(
                    icon: "faceid",
                    title: "Face Profile Enrolled",
                    isOK: service.isEnrolled,
                    okText: "\(service.enrolledTemplatesCount) Templates Saved",
                    fixText: "Scan Face",
                    action: { state.currentStep = 0 }
                )
                
                checklistRow(
                    icon: "key.fill",
                    title: "Mac Login Password",
                    isOK: service.hasPasswordSaved,
                    okText: "Encrypted in Keychain",
                    fixText: "Enter Password",
                    action: { state.currentStep = 1 }
                )
                
                checklistRow(
                    icon: "hand.raised.fill",
                    title: "Accessibility (For Lock Screen Typing)",
                    isOK: service.isAccessibilityGranted,
                    okText: "Granted",
                    fixText: "Grant Access",
                    action: { service.requestAccessibilityPermission() }
                )
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            
            // Live Test Card
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Live Recognition & Liveness Test")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                        Text("Preview the Dynamic Island pill and verify your face match accuracy right now.")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.65))
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        if service.isLiveTesting {
                            service.stopLiveTest()
                        } else {
                            service.startLiveTest()
                        }
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: service.isLiveTesting ? "stop.fill" : "bolt.fill")
                            Text(service.isLiveTesting ? "Stop Test" : "Test Face ID")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(service.isLiveTesting ? Color.red : Color.green.opacity(0.85)))
                    }
                    .buttonStyle(.plain)
                    .disabled(!service.isEnrolled)
                    .opacity(service.isEnrolled ? 1.0 : 0.45)
                }
                
                if !service.lastTestStatus.isEmpty {
                    Text(service.lastTestStatus)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(service.lastTestLivenessPassed ? .green : .cyan)
                }
                
                if let b = service.lastTestBreakdown {
                    HStack(spacing: 10) {
                        metricBadge(label: "Overall", value: "\(b.confidencePercent)%", highlight: b.isMatch)
                        metricBadge(label: "Neural", value: "\(Int(b.featureScore * 100))%", highlight: false)
                        metricBadge(label: "Geometry", value: "\(Int(b.geometryScore * 100))%", highlight: false)
                        metricBadge(label: "Shading", value: "\(Int(b.shadingScore * 100))%", highlight: false)
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            
            // Settings Tuning
            VStack(alignment: .leading, spacing: 10) {
                Text("UNLOCK PREFERENCES")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                
                HStack {
                    Text("Match Sensitivity")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { service.sensitivity },
                        set: { service.setSensitivity($0) }
                    )) {
                        ForEach(GlanceSensitivity.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
                
                HStack {
                    Text("Anti-Spoof Liveness")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { service.livenessMode },
                        set: { service.setLivenessMode($0) }
                    )) {
                        ForEach(GlanceLivenessMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
                
                HStack {
                    Text("Unlock Trigger")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { service.triggerMode },
                        set: { service.setTriggerMode($0) }
                    )) {
                        ForEach(GlanceTriggerMode.allCases) { t in
                            Text(t.title).tag(t)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
                
                Toggle("Show Dynamic Island Notch Pill", isOn: Binding(
                    get: { service.showNotchHUD },
                    set: { service.setShowNotchHUD($0) }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
                
                Toggle("Require Touch ID When Toggling Switch ON", isOn: Binding(
                    get: { service.requireTouchIDToEnable },
                    set: { service.setRequireTouchIDToEnable($0) }
                ))
                .font(.system(size: 12))
                .foregroundColor(.white)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
        }
    }
    
    private func checklistRow(
        icon: String,
        title: String,
        isOK: Bool,
        okText: String,
        fixText: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundColor(isOK ? .green : .orange)
                .frame(width: 20)
            
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white)
            
            Spacer()
            
            if isOK {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text(okText)
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(.green)
            } else {
                Button(action: action) {
                    Text(fixText)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.orange))
                }
                .buttonStyle(.plain)
            }
        }
    }
    
    private func metricBadge(label: String, value: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.white.opacity(0.6))
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(highlight ? .green : .white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
    }
    
    // MARK: - Bottom Footer
    
    private var bottomFooterBar: some View {
        HStack {
            if state.confirmReset {
                Button("Confirm Erase All?") {
                    service.resetAllData()
                    state.confirmReset = false
                    state.currentStep = 0
                }
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.red)
                .buttonStyle(.plain)
                
                Button("Cancel") {
                    state.confirmReset = false
                }
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.65))
                .buttonStyle(.plain)
                .padding(.leading, 6)
            } else if service.isEnrolled || service.hasPasswordSaved {
                Button(action: {
                    state.confirmReset = true
                }) {
                    Text("Reset Face Data")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.red.opacity(0.85))
                }
                .buttonStyle(.plain)
            }
            
            Spacer()
            
            if state.currentStep < 2 {
                Button(action: {
                    state.currentStep += 1
                }) {
                    HStack(spacing: 4) {
                        Text("Next Step")
                        Image(systemName: "arrow.right")
                    }
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.accentColor))
                }
                .buttonStyle(.plain)
            } else {
                Button(action: {
                    if service.isFullyConfigured && !service.isEnabled {
                        service.setEnabled(true)
                    }
                    onClose()
                }) {
                    Text(service.isFullyConfigured ? (service.isEnabled ? "Done" : "Enable Face ID & Finish") : "Close")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(service.isFullyConfigured ? Color.green.opacity(0.85) : Color.white.opacity(0.16))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
