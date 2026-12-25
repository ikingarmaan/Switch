import SwiftUI
import AppKit

final class LoomControlBarState: ObservableObject {
    @Published var isHovered: Bool = false
}

public struct LoomControlBarView: View {
    @ObservedObject var service: LoomRecorderService
    @StateObject private var state = LoomControlBarState()
    
    public init(service: LoomRecorderService = .shared) {
        self.service = service
    }
    
    public var body: some View {
        HStack(spacing: 8) {
            // Drag Handle
            HStack(spacing: 2) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(spacing: 2.5) {
                        Circle().fill(Color.white.opacity(0.32)).frame(width: 3, height: 3)
                        Circle().fill(Color.white.opacity(0.32)).frame(width: 3, height: 3)
                        Circle().fill(Color.white.opacity(0.32)).frame(width: 3, height: 3)
                    }
                }
            }
            .padding(.leading, 4)
            
            if service.isRecording {
                recordingControlsRow
            } else {
                idleSetupRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            ZStack {
                Capsule(style: .continuous)
                    .fill(Color(red: 0.10, green: 0.11, blue: 0.15).opacity(0.94))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(service.isRecording ? Color.red.opacity(0.55) : Color.white.opacity(0.18), lineWidth: 1.2)
                    )
                    .shadow(color: Color.black.opacity(0.45), radius: 14, x: 0, y: 5)
                
                WindowDraggableView()
                    .clipShape(Capsule(style: .continuous))
            }
        )
        .frame(height: 56)
    }
    
    // MARK: - Idle Setup Row (Unified Loom + Cap Studio Controls)
    
    private var idleSetupRow: some View {
        HStack(spacing: 8) {
            // Workflow Switcher: Studio (Auto-Zoom) vs Quick (Instant Bubble)
            HStack(spacing: 2) {
                ForEach(LoomRecordingWorkflow.allCases) { wf in
                    let active = service.workflow == wf
                    Button(action: {
                        service.workflow = wf
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: wf.iconName)
                                .font(.system(size: 10, weight: .bold))
                            Text(wf.shortLabel)
                                .font(.system(size: 10.5, weight: .bold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(active ? (wf == .studio ? Color.cyan.opacity(0.85) : Color.purple.opacity(0.85)) : Color.clear)
                        )
                        .foregroundColor(active ? .white : .white.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                    .help(wf.title)
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            
            // Capture Source Pills: Screen / Window / Area
            HStack(spacing: 3) {
                ForEach(CapCaptureMode.allCases) { mode in
                    Button(action: {
                        service.captureMode = mode
                        if mode == .window {
                            service.refreshAvailableSources()
                        } else if mode == .area {
                            service.beginAreaSelectionAndStart(autoStartRecording: false)
                        }
                    }) {
                        HStack(spacing: 3.5) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 10))
                            Text(mode == .display ? "Screen" : (mode == .window ? "Window" : "Area"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .padding(.horizontal, 7)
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
                        .foregroundColor(.white.opacity(0.85))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Pick Window to Record")
            }
            
            Divider().frame(height: 18).background(Color.white.opacity(0.18))
            
            // Feature Toggles: System Audio, Mic, Camera Bubble, Auto-Zoom
            hudIconToggle(
                active: service.captureSystemAudio,
                onIcon: "speaker.wave.2.fill",
                offIcon: "speaker.slash.fill",
                tint: .cyan,
                help: "Capture System Audio"
            ) {
                service.captureSystemAudio.toggle()
            }
            
            hudIconToggle(
                active: service.isMicEnabled,
                onIcon: "mic.fill",
                offIcon: "mic.slash.fill",
                tint: Color(red: 0.38, green: 0.85, blue: 0.45),
                help: service.isMicEnabled ? "Microphone On" : "Microphone Muted"
            ) {
                service.isMicEnabled.toggle()
            }
            
            hudIconToggle(
                active: service.isCameraVisible,
                onIcon: "video.fill",
                offIcon: "video.slash.fill",
                tint: Color(red: 0.38, green: 0.75, blue: 0.98),
                help: service.isCameraVisible ? "Hide Camera Bubble" : "Show Camera Bubble"
            ) {
                service.isCameraVisible.toggle()
            }
            
            if service.workflow == .studio {
                hudIconToggle(
                    active: service.autoZoomEnabled,
                    onIcon: "dot.circle.and.cursorarrow",
                    offIcon: "cursorarrow",
                    tint: Color(red: 1.0, green: 0.65, blue: 0.15),
                    help: "Auto-Zoom to Cursor"
                ) {
                    service.autoZoomEnabled.toggle()
                }
            }
            
            if service.isCameraVisible || service.isAvatarPrivacyMode {
                hudIconToggle(
                    active: service.isPresenterMode,
                    onIcon: "arrow.down.right.and.arrow.up.left",
                    offIcon: "arrow.up.left.and.arrow.down.right",
                    tint: Color(red: 1.0, green: 0.72, blue: 0.20),
                    help: service.isPresenterMode ? "Exit Presenter Mode" : "Presenter Mode (360px Bubble)"
                ) {
                    withAnimation(.spring()) {
                        service.togglePresenterMode()
                    }
                }
            }
            
            Divider().frame(height: 18).background(Color.white.opacity(0.18))
            
            // Start Recording CTA
            Button(action: {
                service.startRecordingSequence()
            }) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                    Text("Record")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.red))
            }
            .buttonStyle(.plain)
            .help("Start Recording (\(service.workflow.shortLabel) Mode)")
            
            // Open Last Take in Studio Editor
            if !service.recentProjects.isEmpty {
                Button(action: {
                    service.openStudioEditor(for: nil)
                }) {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.cyan)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.1))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Open Last Recording in Studio Editor")
            }
            
            // Open Recordings Folder
            Button(action: {
                service.openRecordingsFolder()
            }) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Open Recordings Folder in Finder")
            
            // Close Floating Session
            Button(action: {
                service.stopSession()
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.65))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close Loom Screen Studio Bar")
        }
    }
    
    // MARK: - Active Recording Controls Row
    
    private var recordingControlsRow: some View {
        HStack(spacing: 8) {
            // Stop & Finish Pill + Timer
            Button(action: {
                service.stopRecording(discard: false)
            }) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white)
                        .frame(width: 9, height: 9)
                    Text(service.isPaused ? "PAUSED" : "REC")
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                    Text(service.formattedDuration)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(service.isPaused ? Color.orange : Color.red))
            }
            .buttonStyle(.plain)
            .help(service.workflow == .studio ? "Finish & Open in Studio Editor" : "Finish & Review Recording")
            
            // Click Counter + Manual Zoom Cue (Cmd+Opt+Z)
            if service.workflow == .studio {
                Text("\(service.clicksCapturedCount) clicks")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.cyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.cyan.opacity(0.15)))
                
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
                    .background(Capsule().fill(Color.indigo.opacity(0.88)))
                }
                .buttonStyle(.plain)
                .help("Add Manual Zoom Cue Here (⌘⌥Z)")
            }
            
            // Pause / Resume
            Button(action: {
                if service.isPaused {
                    service.resumeRecording()
                } else {
                    service.pauseRecording()
                }
            }) {
                Image(systemName: service.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(service.isPaused ? .orange : .white)
                    .frame(width: 28, height: 28)
                    .background(service.isPaused ? Color.orange.opacity(0.24) : Color.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(service.isPaused ? "Resume Recording" : "Pause Recording")
            
            // Restart Take
            Button(action: {
                service.restartRecording()
            }) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.88))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Restart Take (Discard & Count Down Again)")
            
            // Emoji Reaction Burst Menu
            Menu {
                ForEach(["🎉 Party", "👍 Thumbs Up", "❤️ Heart", "🔥 Fire", "💡 Idea", "🚀 Rocket"], id: \.self) { item in
                    let emoji = String(item.prefix(2)).trimmingCharacters(in: .whitespaces)
                    Button(action: {
                        service.triggerReaction(emoji)
                    }) {
                        Text(item)
                    }
                }
            } label: {
                Text("🎉")
                    .font(.system(size: 12.5))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Send Live Reaction Burst on Camera Bubble")
            
            // Camera Bubble & Presenter Quick Toggle during recording
            hudIconToggle(
                active: service.isCameraVisible,
                onIcon: "video.fill",
                offIcon: "video.slash.fill",
                tint: Color(red: 0.38, green: 0.75, blue: 0.98),
                help: service.isCameraVisible ? "Hide Camera Bubble" : "Show Camera Bubble"
            ) {
                service.isCameraVisible.toggle()
            }
            
            if service.isCameraVisible || service.isAvatarPrivacyMode {
                hudIconToggle(
                    active: service.isPresenterMode,
                    onIcon: "arrow.down.right.and.arrow.up.left",
                    offIcon: "arrow.up.left.and.arrow.down.right",
                    tint: Color(red: 1.0, green: 0.72, blue: 0.20),
                    help: service.isPresenterMode ? "Exit Presenter Mode" : "Presenter Mode (360px)"
                ) {
                    withAnimation(.spring()) {
                        service.togglePresenterMode()
                    }
                }
            }
            
            // Discard Take
            Button(action: {
                service.stopRecording(discard: true)
            }) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.red.opacity(0.88))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Cancel & Discard Take")
        }
    }
    
    private func hudIconToggle(
        active: Bool,
        onIcon: String,
        offIcon: String,
        tint: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: active ? onIcon : offIcon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(active ? tint : .white.opacity(0.45))
                .frame(width: 28, height: 28)
                .background(active ? tint.opacity(0.18) : Color.white.opacity(0.08))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
