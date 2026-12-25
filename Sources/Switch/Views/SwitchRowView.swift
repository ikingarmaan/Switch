import SwiftUI

public struct SwitchRowView: View {
    @ObservedObject var item: SwitchItem
    var onToggle: (Bool) -> Void
    var onAction: (() -> Void)? = nil
    
    
    public init(
        item: SwitchItem,
        onToggle: @escaping (Bool) -> Void,
        onAction: (() -> Void)? = nil
    ) {
        self.item = item
        self.onToggle = onToggle
        self.onAction = onAction
    }
    
    public var body: some View {
        HStack(spacing: 14) {
            // Icon
            Image(systemName: item.type == .locationServices ? (item.isOn ? "location.fill" : "location.slash.fill") : item.iconName)
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(item.type == .locationServices && !item.isOn ? Color.white.opacity(0.4) : .white)
                .frame(width: 24, height: 24, alignment: .center)
            
            // Title & Subtitle
            HStack(spacing: 8) {
                Text(item.title)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .layoutPriority(1)
                
                rowDetailContent
            }
            
            Spacer()
            
            // Right Control: Toggle or Action Button
            if item.isActionOnly {
                Button(action: {
                    onAction?()
                }) {
                    Image(systemName: "arrow.forward.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.gray)
                }
                .buttonStyle(.plain)
            } else {
                Toggle("", isOn: Binding(
                    get: { item.isOn },
                    set: { newValue in
                        onToggle(newValue)
                    }
                ))
                .toggleStyle(SwitchToggleStyle(tint: .accentColor))
                .labelsHidden()
                .disabled(item.isLoading)
                .opacity(item.isLoading ? 0.6 : 1.0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3.8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(item.isHovered ? Color(red: 0.16, green: 0.22, blue: 0.32).opacity(0.7) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                item.isHovered = hovering
            }
        }
    }
    
    @ViewBuilder
    private var rowDetailContent: some View {
        if item.type == .cameraPreview {
            let cp = CameraPreviewService.shared
            HStack(spacing: 4) {
                Menu {
                    Button(action: {
                        cp.setEnabled(!cp.isRunning)
                    }) {
                        HStack {
                            Text(cp.isRunning ? "Stop Camera Preview" : "Start Camera Preview")
                            Image(systemName: cp.isRunning ? "camera.fill" : "camera")
                        }
                    }
                    
                    if cp.isRunning {
                        Divider()
                        
                        Button(action: {
                            cp.takePhoto()
                        }) {
                            HStack {
                                Text("📸 Take Photo (Save to Desktop)")
                                Image(systemName: "camera.shutter.button.fill")
                            }
                        }
                        
                        Button(action: {
                            cp.toggleRecording()
                        }) {
                            HStack {
                                Text(cp.isRecordingVideo ? "⏹️ Stop Recording Video" : "🎥 Record Video (Save to Desktop)")
                                Image(systemName: cp.isRecordingVideo ? "stop.fill" : "record.circle.fill")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            cp.toggleFullScreen()
                        }) {
                            HStack {
                                Text(cp.isFullScreen ? "Exit Full Screen" : "Enter Full Screen")
                                Image(systemName: cp.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            }
                        }
                        
                        Button(action: {
                            cp.isMirrored.toggle()
                        }) {
                            HStack {
                                Text(cp.isMirrored ? "Disable Mirroring" : "Enable Mirroring")
                                Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                            }
                        }
                    }
                    
                    Divider()
                    
                    Button(action: {
                        cp.openDesktopFolder()
                    }) {
                        HStack {
                            Text("Open Desktop Folder")
                            Image(systemName: "folder")
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(item.subtitle ?? cp.statusSubtitle)
                            .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                            .foregroundColor(item.isOn ? (cp.isRecordingVideo ? .red : Color(red: 0.16, green: 0.82, blue: 0.54)) : Color.gray.opacity(0.85))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8))
                            .foregroundColor(Color.gray.opacity(0.6))
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .contextMenu {
                Button(action: { cp.takePhoto() }) {
                    Text("Take Photo")
                    Image(systemName: "camera.fill")
                }
                Button(action: { cp.toggleRecording() }) {
                    Text(cp.isRecordingVideo ? "Stop Recording" : "Record Video")
                    Image(systemName: "record.circle.fill")
                }
                Button(action: { cp.toggleFullScreen() }) {
                    Text(cp.isFullScreen ? "Exit Full Screen" : "Full Screen")
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
            }
        } else if item.type == .timer {
            Menu {
                        ForEach(CountdownTimerService.shared.presets, id: \.seconds) { preset in
                            Button(action: {
                                CountdownTimerService.shared.setDuration(preset.seconds)
                            }) {
                                HStack {
                                    Text(preset.label)
                                    if CountdownTimerService.shared.selectedDuration == preset.seconds {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(item.subtitle ?? CountdownTimerService.shared.formattedSelectedDuration)
                                .font(.system(size: 12, weight: item.isOn ? .bold : .regular, design: item.isOn ? .monospaced : .default))
                                .foregroundColor(item.isOn ? Color(red: 0.28, green: 0.76, blue: 0.52) : Color.gray.opacity(0.85))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8))
                                .foregroundColor(Color.gray.opacity(0.6))
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else if item.type == .amphetamine {
                    Menu {
                        ForEach(AmphetamineService.shared.presets, id: \.seconds) { preset in
                            Button(action: {
                                AmphetamineService.shared.setDuration(preset.seconds)
                            }) {
                                HStack {
                                    Text(preset.label)
                                    if AmphetamineService.shared.selectedDuration == preset.seconds {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(item.subtitle ?? AmphetamineService.shared.formattedSelectedDuration)
                                .font(.system(size: 12, weight: item.isOn ? .bold : .regular, design: item.isOn ? .monospaced : .default))
                                .foregroundColor(item.isOn ? Color(red: 0.95, green: 0.65, blue: 0.25) : Color.gray.opacity(0.85))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8))
                                .foregroundColor(Color.gray.opacity(0.6))
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else if item.type == .mouseJiggler {
                    HStack(spacing: 4) {
                        Menu {
                            Section("Move Distance (Tiles)") {
                                ForEach(MouseJigglerService.shared.tilePresets, id: \.tiles) { preset in
                                    Button(action: {
                                        MouseJigglerService.shared.setMovementTiles(preset.tiles)
                                    }) {
                                        HStack {
                                            Text(preset.label)
                                            if MouseJigglerService.shared.movementTiles == preset.tiles {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("Session Duration") {
                                ForEach(MouseJigglerService.shared.presets, id: \.seconds) { preset in
                                    Button(action: {
                                        MouseJigglerService.shared.setDuration(preset.seconds)
                                    }) {
                                        HStack {
                                            Text(preset.label)
                                            if MouseJigglerService.shared.selectedDuration == preset.seconds {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                MouseJigglerService.shared.testJiggleNow()
                            }) {
                                HStack {
                                    Text("Test Move Now (\(MouseJigglerService.shared.movementTiles) tiles)")
                                    Image(systemName: "cursorarrow.motionlines")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? MouseJigglerService.shared.formattedSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .regular, design: item.isOn ? .monospaced : .default))
                                    .foregroundColor(item.isOn ? Color(red: 0.38, green: 0.75, blue: 0.98) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                } else if item.type == .autoScroll {
                    HStack(spacing: 4) {
                        Menu {
                            Section("Scroll Direction & Mode") {
                                ForEach(ScrollMode.allCases) { mode in
                                    Button(action: {
                                        AutoScrollService.shared.setMode(mode)
                                    }) {
                                        HStack {
                                            Text(mode.rawValue)
                                            if AutoScrollService.shared.mode == mode {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("Scroll Speed") {
                                ForEach(ScrollSpeed.allCases) { speed in
                                    Button(action: {
                                        AutoScrollService.shared.setSpeed(speed)
                                    }) {
                                        HStack {
                                            Text(speed.rawValue)
                                            if AutoScrollService.shared.speed == speed {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            if AutoScrollService.shared.mode == .bounceUpDown {
                                Divider()
                                Section("Bounce Turnaround Range") {
                                    ForEach(AutoScrollService.shared.bouncePresets, id: \.steps) { preset in
                                        Button(action: {
                                            AutoScrollService.shared.setBounceSteps(preset.steps)
                                        }) {
                                            HStack {
                                                Text(preset.label)
                                                if AutoScrollService.shared.bounceSteps == preset.steps {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("Session Timer") {
                                ForEach(AutoScrollService.shared.durationPresets, id: \.seconds) { preset in
                                    Button(action: {
                                        AutoScrollService.shared.setDuration(preset.seconds)
                                    }) {
                                        HStack {
                                            Text(preset.label)
                                            if AutoScrollService.shared.selectedDuration == preset.seconds {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? AutoScrollService.shared.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.35, green: 0.85, blue: 0.65) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                } else if item.type == .nightShift {
                    HStack(spacing: 5) {
                        if item.isOn {
                            // Slider to adjust Night Shift warmth / intensity
                            HStack(spacing: 3) {
                                Image(systemName: "sun.min")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.orange.opacity(0.65))
                                    .help("Cooler (Less Warm)")
                                
                                Slider(
                                    value: Binding(
                                        get: { Double(NightShiftService.shared.currentStrength) },
                                        set: { NightShiftService.shared.setStrength(Float($0)) }
                                    ),
                                    in: 0.1...1.0
                                )
                                .controlSize(.mini)
                                .frame(width: 58)
                                .accentColor(Color.orange)
                                .help("Night Shift Warmth: \(NightShiftService.shared.formattedStrength)")
                                
                                Image(systemName: "sun.max.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color.orange)
                                    .help("Warmer (More Amber)")
                            }
                            
                            Menu {
                                Section("Night Shift Warmth") {
                                    ForEach(NightShiftService.shared.presets, id: \.strength) { preset in
                                        Button(action: {
                                            NightShiftService.shared.setStrength(preset.strength)
                                        }) {
                                            HStack {
                                                Text(preset.label)
                                                if abs(NightShiftService.shared.currentStrength - preset.strength) < 0.05 {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                                
                                Divider()
                                
                                Button(action: {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }) {
                                    HStack {
                                        Text("Display Settings...")
                                        Image(systemName: "gearshape")
                                    }
                                }
                            } label: {
                                HStack(spacing: 2) {
                                    Text(NightShiftService.shared.formattedStrength)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundColor(Color.orange)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 7))
                                        .foregroundColor(Color.gray.opacity(0.6))
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        } else {
                            Menu {
                                Section("Preferred Warmth") {
                                    ForEach(NightShiftService.shared.presets, id: \.strength) { preset in
                                        Button(action: {
                                            NightShiftService.shared.setStrength(preset.strength)
                                        }) {
                                            HStack {
                                                Text(preset.label)
                                                if abs(NightShiftService.shared.currentStrength - preset.strength) < 0.05 {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                                
                                Divider()
                                
                                Button(action: {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }) {
                                    HStack {
                                        Text("Display Settings...")
                                        Image(systemName: "gearshape")
                                    }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(item.subtitle ?? NightShiftService.shared.formattedStrength)
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundColor(Color.gray.opacity(0.85))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 8))
                                        .foregroundColor(Color.gray.opacity(0.6))
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }
                    .contextMenu {
                        Section("Night Shift Intensity") {
                            ForEach(NightShiftService.shared.presets, id: \.strength) { preset in
                                Button(action: {
                                    NightShiftService.shared.setStrength(preset.strength)
                                }) {
                                    HStack {
                                        Text(preset.label)
                                        if abs(NightShiftService.shared.currentStrength - preset.strength) < 0.05 {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") {
                                NSWorkspace.shared.open(url)
                            }
                        }) {
                            HStack {
                                Text("Display Settings...")
                                Image(systemName: "gearshape")
                            }
                        }
                    }
                } else if item.type == .googlyEyes {
                    HStack(spacing: 5) {
                        if item.isOn {
                            // Slider to increase/decrease eye size
                            HStack(spacing: 3) {
                                Image(systemName: "eye")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.7))
                                    .help("Smaller eye size")
                                
                                Slider(
                                    value: Binding(
                                        get: { GooglyEyesService.shared.eyeScale },
                                        set: { GooglyEyesService.shared.setEyeScale($0) }
                                    ),
                                    in: 0.5...1.6
                                )
                                .controlSize(.mini)
                                .frame(width: 58)
                                .accentColor(Color(red: 0.28, green: 0.76, blue: 0.98))
                                .help("Eye Size: \(Int(GooglyEyesService.shared.eyeScale * 100))%")
                                
                                Image(systemName: "eye")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color.white.opacity(0.85))
                                    .help("Larger eye size")
                            }
                            
                            Menu {
                                Section("Eye Size Presets") {
                                    Button("Tiny (50%)") { GooglyEyesService.shared.setEyeScale(0.5) }
                                    Button("Small (75%)") { GooglyEyesService.shared.setEyeScale(0.75) }
                                    Button("Default (100%)") { GooglyEyesService.shared.setEyeScale(1.0) }
                                    Button("Large (130%)") { GooglyEyesService.shared.setEyeScale(1.3) }
                                    Button("Giant (160%)") { GooglyEyesService.shared.setEyeScale(1.6) }
                                }
                                
                                Divider()
                                
                                Section("Emotions") {
                                    ForEach(EyeEmotion.allCases, id: \.self) { emotion in
                                        Button(action: {
                                            GooglyEyesService.shared.setManualEmotion(emotion)
                                        }) {
                                            HStack {
                                                Text(emotion.label)
                                                if GooglyEyesService.shared.currentEmotion == emotion {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                                
                                Divider()
                                
                                Button(action: {
                                    GooglyEyesService.shared.testBlink()
                                }) {
                                    HStack {
                                        Text("Double Blink 👀")
                                        Image(systemName: "eyes")
                                    }
                                }
                            } label: {
                                HStack(spacing: 2) {
                                    Text("\(Int(GooglyEyesService.shared.eyeScale * 100))%")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundColor(Color(red: 0.28, green: 0.76, blue: 0.98))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 7))
                                        .foregroundColor(Color.gray.opacity(0.6))
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        } else {
                            Menu {
                                Section("Eye Size Presets") {
                                    Button("Tiny (50%)") { GooglyEyesService.shared.setEyeScale(0.5) }
                                    Button("Small (75%)") { GooglyEyesService.shared.setEyeScale(0.75) }
                                    Button("Default (100%)") { GooglyEyesService.shared.setEyeScale(1.0) }
                                    Button("Large (130%)") { GooglyEyesService.shared.setEyeScale(1.3) }
                                    Button("Giant (160%)") { GooglyEyesService.shared.setEyeScale(1.6) }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text("\(Int(GooglyEyesService.shared.eyeScale * 100))%")
                                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                                        .foregroundColor(Color.gray.opacity(0.75))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 7))
                                        .foregroundColor(Color.gray.opacity(0.5))
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }
                } else if item.type == .volumeBoost {
                    HStack(spacing: 5) {
                        // FineTune-style 3-chevron stacked indicator
                        BoostChevronsView(
                            level: VolumeBoostService.shared.activeLevel,
                            onTap: {
                                VolumeBoostService.shared.cycleLevel()
                            }
                        )
                        
                        Menu {
                            ForEach(VolumeBoostLevel.activePresets) { level in
                                Button(action: {
                                    VolumeBoostService.shared.setLevel(level)
                                }) {
                                    HStack {
                                        Text(level.displayTitle)
                                        if VolumeBoostService.shared.activeLevel == level && VolumeBoostService.shared.isActive {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            Divider()
                            Button(action: {
                                VolumeBoostService.shared.stop()
                            }) {
                                HStack {
                                    Text("Turn Off")
                                    if !VolumeBoostService.shared.isActive {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            Divider()
                            Button(action: {
                                VolumeBoostService.openSystemSettingsPrivacy()
                            }) {
                                HStack {
                                    Text("Screen & Audio Permission...")
                                    Image(systemName: "hand.raised.fill")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(VolumeBoostService.shared.isActive ? VolumeBoostService.shared.selectedLevel.label : "Off")
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .regular, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.95, green: 0.45, blue: 0.25) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .fixedSize()
                    }
                } else if item.type == .autoWallpaper {
                    HStack(spacing: 6) {
                        if item.isOn {
                            Button(action: {
                                WallpaperChangerService.shared.nextWallpaper(notify: true)
                            }) {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.98))
                            }
                            .buttonStyle(.plain)
                            .help("Switch to next wallpaper now (Shuffle/Sequential)")
                        }
                        
                        Menu {
                            Section("Change Interval") {
                                ForEach(WallpaperInterval.allCases, id: \.self) { inv in
                                    Button(action: {
                                        WallpaperChangerService.shared.setInterval(inv)
                                    }) {
                                        HStack {
                                            Text(inv.label)
                                            if WallpaperChangerService.shared.interval == inv {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Section("Order Mode") {
                                ForEach(WallpaperOrderMode.allCases, id: \.self) { mode in
                                    Button(action: {
                                        WallpaperChangerService.shared.setOrderMode(mode)
                                    }) {
                                        HStack {
                                            Label(mode.rawValue, systemImage: mode.icon)
                                            if WallpaperChangerService.shared.orderMode == mode {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Section("Wallpapers Source") {
                                ForEach(WallpaperSource.allCases, id: \.self) { src in
                                    Button(action: {
                                        WallpaperChangerService.shared.setSource(src)
                                    }) {
                                        HStack {
                                            Text(src.title)
                                            if WallpaperChangerService.shared.source == src {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {}) {
                                HStack {
                                    Text("🚫 Single Colors Excluded (Photos Only)")
                                    Image(systemName: "checkmark.seal.fill")
                                }
                            }
                            .disabled(true)
                            
                            Divider()
                            
                            Section("Finder Locations") {
                                Button(action: {
                                    WallpaperChangerService.shared.revealDefaultWallpapersInFinder()
                                }) {
                                    HStack {
                                        Text("Open Mac Default Wallpapers in Finder ↗")
                                        Image(systemName: "folder.fill")
                                    }
                                }
                                
                                Button(action: {
                                    WallpaperChangerService.shared.revealUserWallpapersInFinder()
                                }) {
                                    HStack {
                                        Text("Open User Wallpapers in Finder ↗")
                                        Image(systemName: "photo.stack")
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                WallpaperChangerService.shared.nextWallpaper(notify: true)
                            }) {
                                HStack {
                                    Text("Next Wallpaper Now")
                                    Image(systemName: "forward.end.fill")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? (item.isOn ? "\(WallpaperChangerService.shared.interval.shortLabel) · \(WallpaperChangerService.shared.source.shortTitle)" : "Auto Wallpaper"))
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.35, green: 0.78, blue: 0.98) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                } else if item.type == .systemMonitor {
                    HStack(spacing: 6) {
                        if item.isOn {
                            Button(action: {
                                SystemMonitorService.shared.togglePopover()
                            }) {
                                Image(systemName: "macwindow")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color(red: 0.22, green: 0.74, blue: 0.97))
                            }
                            .buttonStyle(.plain)
                            .help("Open detailed live System Monitor popover")
                        }
                        
                        Menu {
                            ForEach(MonitorDisplayMode.allCases) { mode in
                                Button(action: {
                                    SystemMonitorService.shared.displayMode = mode
                                }) {
                                    HStack {
                                        Text(mode.label)
                                        if SystemMonitorService.shared.displayMode == mode {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            Divider()
                            Button(action: {
                                SystemMonitorService.shared.togglePopover()
                            }) {
                                HStack {
                                    Text("Open Monitor Details...")
                                    Image(systemName: "gauge.with.needle")
                                }
                            }
                            Button(action: {
                                SystemMonitorService.shared.openActivityMonitor()
                            }) {
                                HStack {
                                    Text("Open Activity Monitor...")
                                    Image(systemName: "chart.bar.xaxis")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.isOn ? (item.subtitle ?? "Live") : "Off")
                                    .font(.system(size: 11.5, weight: item.isOn ? .semibold : .regular, design: item.isOn ? .monospaced : .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.22, green: 0.74, blue: 0.97) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                } else if item.type == .loomRecorder {
                    HStack(spacing: 6) {
                        if item.isOn {
                            Button(action: {
                                LoomRecorderService.shared.triggerRecordingToggle()
                            }) {
                                Image(systemName: LoomRecorderService.shared.isRecording ? "stop.circle.fill" : "record.circle")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(Color.red)
                            }
                            .buttonStyle(.plain)
                            .help(LoomRecorderService.shared.isRecording ? "Stop Recording" : "Start Recording")
                        }
                        
                        Menu {
                            if LoomRecorderService.shared.isRecording {
                                Button(action: {
                                    LoomRecorderService.shared.stopRecording(discard: false)
                                }) {
                                    HStack {
                                        Text("Stop & Review Video")
                                        Image(systemName: "stop.fill")
                                    }
                                }
                                Button(action: {
                                    if LoomRecorderService.shared.isPaused {
                                        LoomRecorderService.shared.resumeRecording()
                                    } else {
                                        LoomRecorderService.shared.pauseRecording()
                                    }
                                }) {
                                    HStack {
                                        Text(LoomRecorderService.shared.isPaused ? "Resume Recording" : "Pause Recording")
                                        Image(systemName: LoomRecorderService.shared.isPaused ? "play.fill" : "pause.fill")
                                    }
                                }
                                Button(action: {
                                    LoomRecorderService.shared.restartRecording()
                                }) {
                                    HStack {
                                        Text("Restart Take")
                                        Image(systemName: "arrow.counterclockwise")
                                    }
                                }
                                Button(action: {
                                    LoomRecorderService.shared.stopRecording(discard: true)
                                }) {
                                    HStack {
                                        Text("Cancel & Trash")
                                        Image(systemName: "trash.fill")
                                    }
                                }
                                Divider()
                            } else if LoomRecorderService.shared.isSessionActive {
                                Button(action: {
                                    LoomRecorderService.shared.startCountdownAndRecord()
                                }) {
                                    HStack {
                                        Text("Start Recording (3s)")
                                        Image(systemName: "record.circle.fill")
                                    }
                                }
                                Divider()
                            }
                            
                            Menu("Camera Bubble Size") {
                                ForEach(LoomBubbleSize.allCases) { size in
                                    Button(action: {
                                        LoomRecorderService.shared.bubbleSize = size
                                    }) {
                                        HStack {
                                            Text(size.label)
                                            if LoomRecorderService.shared.bubbleSize == size {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Menu("Camera Bubble Shape") {
                                ForEach(LoomBubbleShape.allCases) { shape in
                                    Button(action: {
                                        LoomRecorderService.shared.bubbleShape = shape
                                    }) {
                                        HStack {
                                            Text(shape.rawValue)
                                            if LoomRecorderService.shared.bubbleShape == shape {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Button(action: {
                                LoomRecorderService.shared.isMicEnabled.toggle()
                            }) {
                                HStack {
                                    Text(LoomRecorderService.shared.isMicEnabled ? "Mute Microphone" : "Enable Microphone")
                                    Image(systemName: LoomRecorderService.shared.isMicEnabled ? "mic.fill" : "mic.slash.fill")
                                }
                            }
                            
                            Button(action: {
                                LoomRecorderService.shared.isMirrored.toggle()
                            }) {
                                HStack {
                                    Text(LoomRecorderService.shared.isMirrored ? "Unmirror Camera" : "Mirror Camera")
                                    Image(systemName: "arrow.left.and.right")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                LoomRecorderService.shared.openRecordingsFolder()
                            }) {
                                HStack {
                                    Text("Open Recordings Folder...")
                                    Image(systemName: "folder")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if LoomRecorderService.shared.isRecording {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 6, height: 6)
                                    Text(LoomRecorderService.shared.formattedDuration)
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundColor(Color.red)
                                } else {
                                    Text(item.isOn ? "Ready" : "Off")
                                        .font(.system(size: 12, weight: item.isOn ? .bold : .regular, design: .rounded))
                                        .foregroundColor(item.isOn ? Color(red: 0.95, green: 0.35, blue: 0.35) : Color.gray.opacity(0.85))
                                }
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                } else if item.type == .autoVPN {
                    HStack(spacing: 6) {
                        if item.isOn {
                            Circle()
                                .fill(Color(red: 0.25, green: 0.85, blue: 0.50))
                                .frame(width: 6, height: 6)
                        }
                        
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11.5, weight: item.isOn ? .medium : .regular))
                                .foregroundColor(item.isOn ? Color(red: 0.25, green: 0.85, blue: 0.50) : Color.gray.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    .contextMenu {
                        if let serviceName = VPNService.shared.activeVPNServiceName {
                            Text("VPN Provider: \(serviceName)")
                        }
                        Button(action: {
                            VPNService.shared.fetchLiveIPAndLocation()
                        }) {
                            HStack {
                                Text("Refresh IP & Geo Location")
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        Divider()
                        Button(action: {
                            VPNService.shared.openNetworkSettings()
                        }) {
                            HStack {
                                Text("macOS VPN Settings...")
                                Image(systemName: "gearshape")
                            }
                        }
                        if VPNService.shared.isProtonVPNInstalled {
                            Button(action: {
                                VPNService.shared.openProtonVPNApp()
                            }) {
                                HStack {
                                    Text("Open ProtonVPN App...")
                                    Image(systemName: "arrow.up.forward.app")
                                }
                            }
                        }
                    }
                } else if item.type == .tidyFolders {
                    HStack(spacing: 6) {
                        if item.isLoading {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 12, height: 12)
                        } else if item.isOn {
                            Circle()
                                .fill(Color(red: 0.95, green: 0.65, blue: 0.25))
                                .frame(width: 6, height: 6)
                        }
                        
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11.5, weight: item.isOn ? .medium : .regular))
                                .foregroundColor(item.isOn ? Color(red: 0.95, green: 0.65, blue: 0.25) : Color.gray.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    .contextMenu {
                        Button(action: {
                            FolderTidyService.shared.tidyUpAll()
                        }) {
                            HStack {
                                Text("Tidy Desktop & Downloads")
                                Image(systemName: "sparkles")
                            }
                        }
                        Button(action: {
                            FolderTidyService.shared.tidyDesktopOnly()
                        }) {
                            HStack {
                                Text("Tidy Desktop Only")
                                Image(systemName: "display")
                            }
                        }
                        Button(action: {
                            FolderTidyService.shared.tidyDownloadsOnly()
                        }) {
                            HStack {
                                Text("Tidy Downloads Only")
                                Image(systemName: "arrow.down.circle")
                            }
                        }
                        
                        if FolderTidyService.shared.canUndo {
                            Divider()
                            Button(action: {
                                FolderTidyService.shared.undoLastTidy()
                            }) {
                                HStack {
                                    Text("Undo Last Tidy (Restore Files)")
                                    Image(systemName: "arrow.uturn.backward")
                                }
                            }
                        }
                        
                        Divider()
                        Button(action: {
                            FolderTidyService.shared.openFolder(type: .desktopDirectory)
                        }) {
                            HStack {
                                Text("Open Desktop Folder...")
                                Image(systemName: "folder")
                            }
                        }
                        Button(action: {
                            FolderTidyService.shared.openFolder(type: .downloadsDirectory)
                        }) {
                            HStack {
                                Text("Open Downloads Folder...")
                                Image(systemName: "folder")
                            }
                        }
                    }
                } else if item.type == .adblockDNS {
                    HStack(spacing: 6) {
                        Menu {
                            Section(header: Text("DNS Protection Profiles")) {
                                ForEach(DNSProfile.allCases) { profile in
                                    Button(action: {
                                        DNSService.shared.selectProfile(profile)
                                    }) {
                                        HStack {
                                            Text(profile.label)
                                            if DNSService.shared.selectedProfile == profile {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                DNSService.shared.flushDNSCache()
                            }) {
                                HStack {
                                    Text("Flush DNS Cache Now")
                                    Image(systemName: "arrow.clockwise")
                                }
                            }
                            
                            Button(action: {
                                DNSService.shared.openNetworkSettings()
                            }) {
                                HStack {
                                    Text("macOS DNS Settings...")
                                    Image(systemName: "gearshape")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                DNSService.shared.resetToDefault()
                            }) {
                                HStack {
                                    Text("Reset to Automatic (DHCP)")
                                    Image(systemName: "arrow.counterclockwise")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(DNSService.shared.selectedProfile.shortLabel)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.25, green: 0.85, blue: 0.50) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundColor(item.isOn ? Color(red: 0.25, green: 0.85, blue: 0.50).opacity(0.85) : Color.gray.opacity(0.75))
                                .lineLimit(1)
                        }
                    }
                    .contextMenu {
                        Section(header: Text("Select DNS Profile")) {
                            ForEach(DNSProfile.allCases) { profile in
                                Button(action: {
                                    DNSService.shared.selectProfile(profile)
                                }) {
                                    HStack {
                                        Text(profile.label)
                                        if DNSService.shared.selectedProfile == profile {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            DNSService.shared.flushDNSCache()
                        }) {
                            HStack {
                                Text("Flush DNS Cache")
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        
                        Button(action: {
                            DNSService.shared.openNetworkSettings()
                        }) {
                            HStack {
                                Text("Open macOS DNS Settings...")
                                Image(systemName: "gearshape")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            DNSService.shared.resetToDefault()
                        }) {
                            HStack {
                                Text("Reset to Automatic (DHCP)")
                                Image(systemName: "arrow.counterclockwise")
                            }
                        }
                    }
                } else if item.type == .knockScreenshot {
                    HStack(spacing: 6) {
                        Menu {
                            Section(header: Text("Knock Sensitivity")) {
                                ForEach(KnockSensitivity.allCases) { sens in
                                    Button(action: {
                                        KnockScreenshotService.shared.setSensitivity(sens)
                                    }) {
                                        HStack {
                                            Text(sens.rawValue)
                                            if KnockScreenshotService.shared.sensitivity == sens {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section(header: Text("Save Destination")) {
                                ForEach(KnockScreenshotDestination.allCases) { dest in
                                    Button(action: {
                                        KnockScreenshotService.shared.setDestination(dest)
                                    }) {
                                        HStack {
                                            Text(dest.rawValue)
                                            if KnockScreenshotService.shared.destination == dest {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section(header: Text("Feedback Effects")) {
                                Button(action: {
                                    KnockScreenshotService.shared.setFlashScreen(!KnockScreenshotService.shared.flashScreen)
                                }) {
                                    HStack {
                                        Text("Screen Flash Effect")
                                        if KnockScreenshotService.shared.flashScreen {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    KnockScreenshotService.shared.setPlaySound(!KnockScreenshotService.shared.playSound)
                                }) {
                                    HStack {
                                        Text("Camera Shutter Sound")
                                        if KnockScreenshotService.shared.playSound {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                KnockScreenshotService.shared.takeScreenshotNow()
                            }) {
                                HStack {
                                    Text("Test Screenshot Now")
                                    Image(systemName: "camera")
                                }
                            }
                            
                            Button(action: {
                                KnockScreenshotService.shared.openScreenshotsFolder()
                            }) {
                                HStack {
                                    Text("Open Desktop Folder...")
                                    Image(systemName: "folder")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                KnockScreenshotService.shared.openMicrophoneSettings()
                            }) {
                                HStack {
                                    Text("Microphone Permission...")
                                    Image(systemName: "hand.raised.fill")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(KnockScreenshotService.shared.sensitivity.shortLabel)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.25, green: 0.85, blue: 0.50) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11, weight: item.isOn ? .medium : .regular))
                                .foregroundColor(
                                    subtitle.contains("Knock 1")
                                        ? Color.yellow
                                        : (subtitle.contains("Capturing") || subtitle.contains("Captured")
                                            ? Color(red: 0.25, green: 0.85, blue: 0.50)
                                            : (item.isOn ? Color(red: 0.25, green: 0.85, blue: 0.50).opacity(0.85) : Color.gray.opacity(0.75)))
                                )
                                .lineLimit(1)
                        }
                    }
                    .contextMenu {
                        Section(header: Text("Knock Sensitivity")) {
                            ForEach(KnockSensitivity.allCases) { sens in
                                Button(action: {
                                    KnockScreenshotService.shared.setSensitivity(sens)
                                }) {
                                    HStack {
                                        Text(sens.rawValue)
                                        if KnockScreenshotService.shared.sensitivity == sens {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        Section(header: Text("Save Destination")) {
                            ForEach(KnockScreenshotDestination.allCases) { dest in
                                Button(action: {
                                    KnockScreenshotService.shared.setDestination(dest)
                                }) {
                                    HStack {
                                        Text(dest.rawValue)
                                        if KnockScreenshotService.shared.destination == dest {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            KnockScreenshotService.shared.takeScreenshotNow()
                        }) {
                            HStack {
                                Text("Test Screenshot Now")
                                Image(systemName: "camera")
                            }
                        }
                        
                        Button(action: {
                            KnockScreenshotService.shared.openScreenshotsFolder()
                        }) {
                            HStack {
                                Text("Open Desktop Folder...")
                                Image(systemName: "folder")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            KnockScreenshotService.shared.openMicrophoneSettings()
                        }) {
                            HStack {
                                Text("Microphone Permission...")
                                Image(systemName: "hand.raised.fill")
                            }
                        }
                    }
                } else if item.type == .clipboardManager {
                    HStack(spacing: 6) {
                        if item.isOn {
                            Button(action: {
                                ClipboardService.shared.toggleWindow()
                            }) {
                                Image(systemName: "macwindow")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color(red: 0.38, green: 0.75, blue: 0.98))
                            }
                            .buttonStyle(.plain)
                            .help("Open Clipboard History window (or press F9 twice)")
                        }
                        
                        Menu {
                            Button(action: {
                                ClipboardService.shared.toggleWindow()
                            }) {
                                HStack {
                                    Text("Open Clipboard History (F9 x2)")
                                    Image(systemName: "macwindow")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ClipboardService.shared.setAutoPaste(!ClipboardService.shared.autoPaste)
                            }) {
                                HStack {
                                    Text("Auto-Paste on Selection")
                                    if ClipboardService.shared.autoPaste {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ClipboardService.shared.setAutoPasteOnCommentClick(!ClipboardService.shared.autoPasteOnCommentClick)
                            }) {
                                HStack {
                                    Text("Auto-Paste on Comment Box Click")
                                    if ClipboardService.shared.autoPasteOnCommentClick {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            if ClipboardService.shared.autoPasteOnCommentClick {
                                Button(action: {
                                    ClipboardService.shared.setAutoPasteCommentOncePerCopy(true)
                                }) {
                                    HStack {
                                        Text("  • Once per Copied Item")
                                        if ClipboardService.shared.autoPasteCommentOncePerCopy {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    ClipboardService.shared.setAutoPasteCommentOncePerCopy(false)
                                }) {
                                    HStack {
                                        Text("  • Every Comment Box Click")
                                        if !ClipboardService.shared.autoPasteCommentOncePerCopy {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    ClipboardService.shared.setAutoPasteSound(!ClipboardService.shared.autoPasteSound)
                                }) {
                                    HStack {
                                        Text("  • Chime Sound on Paste")
                                        if ClipboardService.shared.autoPasteSound {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ClipboardService.shared.clearAllHistory()
                            }) {
                                HStack {
                                    Text("Clear History (\(ClipboardService.shared.items.count))")
                                    Image(systemName: "trash")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ClipboardService.shared.resetWindowPosition()
                            }) {
                                HStack {
                                    Text("Reset Window Near Searchbar")
                                    Image(systemName: "arrow.counterclockwise")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                let current = ClipboardService.shared.isStandardFunctionKeysEnabled
                                ClipboardService.shared.setStandardFunctionKeys(!current)
                            }) {
                                HStack {
                                    Text("Use F1-F12 as Standard Keys")
                                    if ClipboardService.shared.isStandardFunctionKeysEnabled {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ClipboardService.shared.openAccessibilitySettings()
                            }) {
                                HStack {
                                    Text("Accessibility Settings...")
                                    Image(systemName: "hand.raised.fill")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text("F9 ×2")
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.38, green: 0.75, blue: 0.98) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11, weight: item.isOn ? .medium : .regular))
                                .foregroundColor(item.isOn ? Color(red: 0.38, green: 0.75, blue: 0.98).opacity(0.85) : Color.gray.opacity(0.75))
                                .lineLimit(1)
                        }
                    }
                    .contextMenu {
                        Button(action: {
                            ClipboardService.shared.toggleWindow()
                        }) {
                            HStack {
                                Text("Open Clipboard History (F9 x2)")
                                Image(systemName: "macwindow")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ClipboardService.shared.setAutoPaste(!ClipboardService.shared.autoPaste)
                        }) {
                            HStack {
                                Text("Auto-Paste on Selection")
                                if ClipboardService.shared.autoPaste {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ClipboardService.shared.setAutoPasteOnCommentClick(!ClipboardService.shared.autoPasteOnCommentClick)
                        }) {
                            HStack {
                                Text("Auto-Paste on Comment Box Click")
                                if ClipboardService.shared.autoPasteOnCommentClick {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        
                        if ClipboardService.shared.autoPasteOnCommentClick {
                            Button(action: {
                                ClipboardService.shared.setAutoPasteCommentOncePerCopy(true)
                            }) {
                                HStack {
                                    Text("  • Once per Copied Item")
                                    if ClipboardService.shared.autoPasteCommentOncePerCopy {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            Button(action: {
                                ClipboardService.shared.setAutoPasteCommentOncePerCopy(false)
                            }) {
                                HStack {
                                    Text("  • Every Comment Box Click")
                                    if !ClipboardService.shared.autoPasteCommentOncePerCopy {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            Button(action: {
                                ClipboardService.shared.setAutoPasteSound(!ClipboardService.shared.autoPasteSound)
                            }) {
                                HStack {
                                    Text("  • Chime Sound on Paste")
                                    if ClipboardService.shared.autoPasteSound {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ClipboardService.shared.clearAllHistory()
                        }) {
                            HStack {
                                Text("Clear History (\(ClipboardService.shared.items.count) items)")
                                Image(systemName: "trash")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ClipboardService.shared.resetWindowPosition()
                        }) {
                            HStack {
                                Text("Reset Window Near Searchbar")
                                Image(systemName: "arrow.counterclockwise")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            let current = ClipboardService.shared.isStandardFunctionKeysEnabled
                            ClipboardService.shared.setStandardFunctionKeys(!current)
                        }) {
                            HStack {
                                Text("Use F1-F12 as Standard Keys")
                                if ClipboardService.shared.isStandardFunctionKeysEnabled {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ClipboardService.shared.openAccessibilitySettings()
                        }) {
                            HStack {
                                Text("Accessibility Settings...")
                                Image(systemName: "hand.raised.fill")
                            }
                        }
                    }
                } else if item.type == .stickyNotes {
                    HStack(spacing: 6) {
                        Button(action: {
                            StickyNotesService.shared.createNote()
                        }) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.10))
                        }
                        .buttonStyle(.plain)
                        .help("Add New Sticky Note")
                        
                        Menu {
                            Button(action: {
                                StickyNotesService.shared.createNote()
                            }) {
                                HStack {
                                    Text("New Sticky Note")
                                    Image(systemName: "square.and.pencil")
                                }
                            }
                            
                            Button(action: {
                                StickyNotesService.shared.createNote(
                                    isChecklist: true,
                                    checklistItems: [StickyChecklistItem(title: "", isCompleted: false)]
                                )
                            }) {
                                HStack {
                                    Text("New To-Do Checklist")
                                    Image(systemName: "checklist")
                                }
                            }
                            
                            Divider()
                            
                            let closedNotes = StickyNotesService.shared.closedNotes
                            if !closedNotes.isEmpty {
                                Section("Saved Notes (\(closedNotes.count) closed)") {
                                    Button(action: {
                                        StickyNotesService.shared.reopenAllNotes()
                                    }) {
                                        HStack {
                                            Text("Reopen All (\(closedNotes.count))")
                                            Image(systemName: "arrow.counterclockwise")
                                        }
                                    }
                                    
                                    ForEach(closedNotes.prefix(8)) { note in
                                        Button(action: {
                                            StickyNotesService.shared.reopenNote(id: note.id)
                                        }) {
                                            HStack {
                                                Text(stickyNoteSnippet(note: note))
                                                Image(systemName: "note.text")
                                            }
                                        }
                                    }
                                }
                                
                                Divider()
                            }
                            
                            Section("Placement") {
                                Button(action: {
                                    StickyNotesService.shared.setPinAllToDesktop(true)
                                }) {
                                    HStack {
                                        Text("Pin All to Desktop (Home Page)")
                                        if StickyNotesService.shared.activeNotes.allSatisfy({ $0.isPinnedToDesktop }) && !StickyNotesService.shared.activeNotes.isEmpty {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    StickyNotesService.shared.setPinAllToDesktop(false)
                                }) {
                                    HStack {
                                        Text("Float All on Top")
                                        if StickyNotesService.shared.activeNotes.allSatisfy({ !$0.isPinnedToDesktop }) && !StickyNotesService.shared.activeNotes.isEmpty {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("Default Color") {
                                ForEach(StickyNoteColor.allCases) { color in
                                    Button(action: {
                                        StickyNotesService.shared.setDefaultColor(color)
                                    }) {
                                        HStack {
                                            Text(color.title)
                                            if StickyNotesService.shared.defaultColor == color {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                StickyNotesService.shared.bringAllToFront()
                            }) {
                                HStack {
                                    Text("Bring All Notes to Front")
                                    Image(systemName: "arrow.up.forward.app")
                                }
                            }
                            
                            Button(action: {
                                StickyNotesService.shared.closeAllNotes()
                            }) {
                                HStack {
                                    Text("Hide All Notes from Screen")
                                    Image(systemName: "eye.slash")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                StickyNotesService.shared.openBackupsFolderInFinder()
                            }) {
                                HStack {
                                    Text("Open Notes Backup Folder...")
                                    Image(systemName: "folder")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? StickyNotesService.shared.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 1.0, green: 0.82, blue: 0.10) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            StickyNotesService.shared.createNote()
                        }) {
                            HStack {
                                Text("New Sticky Note")
                                Image(systemName: "square.and.pencil")
                            }
                        }
                        
                        Button(action: {
                            StickyNotesService.shared.createNote(
                                isChecklist: true,
                                checklistItems: [StickyChecklistItem(title: "", isCompleted: false)]
                            )
                        }) {
                            HStack {
                                Text("New To-Do Checklist")
                                Image(systemName: "checklist")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            StickyNotesService.shared.reopenAllNotes()
                        }) {
                            HStack {
                                Text("Reopen All Saved Notes")
                                Image(systemName: "arrow.counterclockwise")
                            }
                        }
                        
                        Button(action: {
                            StickyNotesService.shared.closeAllNotes()
                        }) {
                            HStack {
                                Text("Hide All Notes from Screen")
                                Image(systemName: "eye.slash")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            StickyNotesService.shared.setPinAllToDesktop(true)
                        }) {
                            HStack {
                                Text("Pin All to Desktop (Home Page)")
                                Image(systemName: "house.fill")
                            }
                        }
                        
                        Button(action: {
                            StickyNotesService.shared.setPinAllToDesktop(false)
                        }) {
                            HStack {
                                Text("Float All on Top")
                                Image(systemName: "pin.fill")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            StickyNotesService.shared.openBackupsFolderInFinder()
                        }) {
                            HStack {
                                Text("Open Notes Backup Folder in Finder")
                                Image(systemName: "folder")
                            }
                        }
                    }
                } else if item.type == .locationServices {
                    HStack(spacing: 6) {
                        Menu {
                            Button(action: {
                                LocationService.shared.toggle()
                            }) {
                                HStack {
                                    Text(item.isOn ? "Turn Off Location Services..." : "Turn On Location Services...")
                                    Image(systemName: item.isOn ? "location.slash" : "location")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                LocationService.shared.openLocationSettings()
                            }) {
                                HStack {
                                    Text("Open Location Privacy Settings...")
                                    Image(systemName: "gearshape")
                                }
                            }
                            
                            Divider()
                            
                            Section("Privacy Protection") {
                                Button(action: {}) {
                                    Text(item.isOn ? "● Location is accessible by permitted apps" : "🛡️ Protected: All apps blocked from location")
                                }
                                .disabled(true)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? (item.isOn ? "Enabled" : "Off · Private"))
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.28, green: 0.75, blue: 0.98) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            LocationService.shared.toggle()
                        }) {
                            HStack {
                                Text(item.isOn ? "Turn Off Location Services..." : "Turn On Location Services...")
                                Image(systemName: item.isOn ? "location.slash" : "location")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            LocationService.shared.openLocationSettings()
                        }) {
                            HStack {
                                Text("Open Location Privacy Settings...")
                                Image(systemName: "gearshape")
                            }
                        }
                    }
                } else if item.type == .autohideMenuBar {
                    Menu {
                        Section("Menu Bar Behavior") {
                            ForEach(MenuBarAutoHideMode.allCases) { mode in
                                Button(action: {
                                    SystemControlService.shared.setMenuBarAutoHideMode(mode)
                                }) {
                                    HStack {
                                        Text(mode.title)
                                        if SystemControlService.shared.currentMenuBarAutoHideMode == mode {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }) {
                            HStack {
                                Text("Desktop & Dock Settings...")
                                Image(systemName: "gearshape")
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(item.subtitle ?? SystemControlService.shared.currentMenuBarAutoHideMode.shortLabel)
                                .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                .foregroundColor(item.isOn ? Color(red: 0.38, green: 0.75, blue: 0.98) : Color.gray.opacity(0.85))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8))
                                .foregroundColor(Color.gray.opacity(0.6))
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .contextMenu {
                        Section("Menu Bar Behavior") {
                            ForEach(MenuBarAutoHideMode.allCases) { mode in
                                Button(action: {
                                    SystemControlService.shared.setMenuBarAutoHideMode(mode)
                                }) {
                                    HStack {
                                        Text(mode.title)
                                        if SystemControlService.shared.currentMenuBarAutoHideMode == mode {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else if item.type == .ramGpuReset {
                    let ramService = RAMGPUResetService.shared
                    let diag = ramService.currentDiagnostics
                    
                    HStack(spacing: 5) {
                        Button(action: {
                            ramService.triggerInstantReset()
                        }) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(
                                    ramService.isResetting
                                        ? Color(red: 1.0, green: 0.85, blue: 0.20)
                                        : (item.isOn ? Color(red: 0.38, green: 0.75, blue: 0.98) : Color.white.opacity(0.45))
                                )
                                .rotationEffect(.degrees(ramService.isResetting ? 360 : 0))
                                .animation(
                                    ramService.isResetting
                                        ? Animation.linear(duration: 0.8).repeatForever(autoreverses: false)
                                        : .default,
                                    value: ramService.isResetting
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Trigger Instant RAM & GPU Reset")
                        .disabled(ramService.isResetting)
                        
                        Menu {
                            Button(action: {
                                ramService.triggerInstantReset()
                            }) {
                                HStack {
                                    Text("Reset RAM & GPU Now ⚡️")
                                    Image(systemName: "bolt.fill")
                                }
                            }
                            .disabled(ramService.isResetting)
                            
                            Divider()
                            
                            Section("Clean Intensity") {
                                Button(action: {
                                    ramService.deepCleanMode.toggle()
                                }) {
                                    HStack {
                                        Text("Deep Clean (Aggressive Mach VM Sweep)")
                                        if ramService.deepCleanMode {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                if !ramService.isKernelPurgeAuthorized {
                                    Button(action: {
                                        ramService.authorizeKernelPurge()
                                    }) {
                                        HStack {
                                            Text("Authorize Kernel Purge (Maximum Clean)...")
                                            Image(systemName: "lock.shield")
                                        }
                                    }
                                } else {
                                    Button(action: {}) {
                                        HStack {
                                            Text("Kernel Purge: Enabled ✓")
                                            Image(systemName: "checkmark.shield.fill")
                                        }
                                    }
                                    .disabled(true)
                                }
                            }
                            
                            Divider()
                            
                            Section("Anti-Lag Protection") {
                                Button(action: {
                                    ramService.setAutoGuardEnabled(!ramService.isAutoGuardEnabled)
                                }) {
                                    HStack {
                                        Text("Auto-Guard (Trigger when RAM > 85%)")
                                        if ramService.isAutoGuardEnabled {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    ramService.setRefreshDockOnReset(!ramService.refreshDockOnReset)
                                }) {
                                    HStack {
                                        Text("Refresh Dock & Compositor Layers")
                                        if ramService.refreshDockOnReset {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    ramService.setSoundFeedback(!ramService.soundFeedback)
                                }) {
                                    HStack {
                                        Text("Play Chime on Reset")
                                        if ramService.soundFeedback {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            
                            if !ramService.topProcesses.isEmpty {
                                Divider()
                                
                                Section("Top RAM Consumers") {
                                    ForEach(ramService.topProcesses) { proc in
                                        Button(action: {}) {
                                            HStack {
                                                Text(proc.name)
                                                Spacer()
                                                Text(proc.formattedMemory)
                                            }
                                        }
                                        .disabled(true)
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("Live System Memory (\(diag.usedPercentage)% Used)") {
                                Button(action: {}) {
                                    Text("Total Physical RAM: \(diag.formattedTotal)")
                                }
                                .disabled(true)
                                
                                Button(action: {}) {
                                    Text("Used: \(diag.formattedUsed) · Free: \(diag.formattedFree)")
                                }
                                .disabled(true)
                                
                                Button(action: {}) {
                                    Text("Inactive / Purgeable: \(diag.formattedInactive)")
                                }
                                .disabled(true)
                                
                                Button(action: {}) {
                                    Text("Compressed Cache: \(diag.formattedCompressed)")
                                }
                                .disabled(true)
                                
                                Button(action: {}) {
                                    Text("Wired Memory: \(diag.formattedWired)")
                                }
                                .disabled(true)
                                
                                Button(action: {}) {
                                    Text("Graphics: \(diag.gpuName)")
                                }
                                .disabled(true)
                            }
                            
                            Divider()
                            
                            Button(action: {
                                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                            }) {
                                HStack {
                                    Text("Open Activity Monitor...")
                                    Image(systemName: "chart.bar.xaxis")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? ramService.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(
                                        ramService.flashMessage != nil
                                            ? Color(red: 0.25, green: 0.85, blue: 0.50)
                                            : (ramService.isResetting
                                                ? Color(red: 1.0, green: 0.85, blue: 0.20)
                                                : (item.isOn ? Color(red: 0.38, green: 0.75, blue: 0.98) : Color.gray.opacity(0.85)))
                                    )
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            ramService.triggerInstantReset()
                        }) {
                            HStack {
                                Text("Reset RAM & GPU Now ⚡️")
                                Image(systemName: "bolt.fill")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ramService.setAutoGuardEnabled(!ramService.isAutoGuardEnabled)
                        }) {
                            HStack {
                                Text("Auto-Guard Anti-Lag")
                                if ramService.isAutoGuardEnabled {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        
                        Button(action: {
                            ramService.setRefreshDockOnReset(!ramService.refreshDockOnReset)
                        }) {
                            HStack {
                                Text("Refresh Dock Compositor")
                                if ramService.refreshDockOnReset {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                        }) {
                            HStack {
                                Text("Open Activity Monitor...")
                                Image(systemName: "chart.bar.xaxis")
                            }
                        }
                    }
                } else if item.type == .cleanMacCache {
                    let cleaner = CleanCacheService.shared
                    
                    HStack(spacing: 5) {
                        Button(action: {
                            cleaner.cleanNow()
                        }) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(
                                    cleaner.isCleaning
                                        ? Color(red: 0.35, green: 0.78, blue: 0.98)
                                        : (item.isOn ? Color(red: 0.38, green: 0.85, blue: 0.55) : Color.white.opacity(0.45))
                                )
                                .rotationEffect(.degrees(cleaner.isCleaning ? 360 : 0))
                                .animation(
                                    cleaner.isCleaning
                                        ? Animation.linear(duration: 0.8).repeatForever(autoreverses: false)
                                        : .default,
                                    value: cleaner.isCleaning
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Clean Mac Cache Now")
                        .disabled(cleaner.isCleaning)
                        
                        Button(action: {
                            MacCleanerWindowManager.shared.showWindow()
                        }) {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? cleaner.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(
                                        cleaner.flashMessage != nil
                                            ? Color(red: 0.25, green: 0.85, blue: 0.50)
                                            : (cleaner.isCleaning
                                                ? Color(red: 0.35, green: 0.78, blue: 0.98)
                                                : (item.isOn ? Color(red: 0.38, green: 0.85, blue: 0.55) : Color.gray.opacity(0.85)))
                                    )
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 9))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Open Mac Cleaner & App Uninstaller Window")
                    }
                    .contextMenu {
                        Button(action: {
                            MacCleanerWindowManager.shared.showWindow()
                        }) {
                            HStack {
                                Text("Open Mac Cleaner & App Uninstaller...")
                                Image(systemName: "arrow.up.forward.app")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            cleaner.cleanNow()
                        }) {
                            HStack {
                                Text("Clean All Junk Now ⚡️")
                                Image(systemName: "sparkles")
                            }
                        }
                        
                        Button(action: {
                            cleaner.setAutoGuardEnabled(!cleaner.isAutoGuardEnabled)
                        }) {
                            HStack {
                                Text("Auto-Clean Guard (When > 5 GB)")
                                if cleaner.isAutoGuardEnabled {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } else if item.type == .wisprFlow {
                    let wf = WisprFlowService.shared
                    HStack(spacing: 6) {
                        if item.isOn {
                            Button(action: {
                                wf.toggleDictation()
                            }) {
                                Image(systemName: wf.isListening ? "stop.circle.fill" : "mic.circle.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(wf.isListening ? Color.red : Color(red: 0.65, green: 0.45, blue: 0.98))
                            }
                            .buttonStyle(.plain)
                            .help(wf.isListening ? "Stop & Transcribe" : "Start Voice Dictation")
                        }
                        
                        Menu {
                            Section("Language") {
                                ForEach(WisprLanguage.allCases) { lang in
                                    Button(action: {
                                        wf.language = lang
                                    }) {
                                        HStack {
                                            Text(lang.title)
                                            if wf.language == lang {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("AI Engine") {
                                ForEach(WisprEngine.allCases) { eng in
                                    Button(action: {
                                        wf.engine = eng
                                    }) {
                                        HStack {
                                            Text(eng.title)
                                            if wf.engine == eng {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("Options") {
                                Button(action: {
                                    wf.autoPaste.toggle()
                                }) {
                                    HStack {
                                        Text("Auto-Paste into Active App (⌘V)")
                                        if wf.autoPaste {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    wf.autoPressReturn.toggle()
                                }) {
                                    HStack {
                                        Text("Auto-Press Return (Enter) after Paste")
                                        if wf.autoPressReturn {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    wf.removeFillerWords.toggle()
                                }) {
                                    HStack {
                                        Text("Remove Filler Words (um, uh, matlab)")
                                        if wf.removeFillerWords {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                wf.toggleHistoryWindow()
                            }) {
                                HStack {
                                    Text("Dictation History & API Keys ↗")
                                    Image(systemName: "clock.arrow.circlepath")
                                }
                            }
                            
                            Button(action: {
                                wf.toggleDictation()
                            }) {
                                HStack {
                                    Text(wf.isListening ? "Stop Dictation" : "Start Dictating (F8)")
                                    Image(systemName: "waveform.and.mic")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? wf.language.shortLabel)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(
                                        wf.isListening
                                            ? Color.red
                                            : (wf.isProcessing
                                                ? Color(red: 0.85, green: 0.75, blue: 1.0)
                                                : (item.isOn ? Color(red: 0.65, green: 0.45, blue: 0.98) : Color.gray.opacity(0.85)))
                                    )
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            wf.toggleDictation()
                        }) {
                            HStack {
                                Text(wf.isListening ? "Stop Dictating" : "Start Dictating (F8)")
                                Image(systemName: "waveform.and.mic")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            wf.toggleHistoryWindow()
                        }) {
                            HStack {
                                Text("Open Dictation History & Settings...")
                                Image(systemName: "clock.arrow.circlepath")
                            }
                        }
                    }
                } else if item.type == .dockDoor {
                    let dd = DockDoorService.shared
                    HStack(spacing: 4) {
                        Menu {
                            Section("Window Switcher Shortcut") {
                                ForEach(DockDoorSwitcherShortcut.allCases) { shortcut in
                                    Button(action: {
                                        dd.setSwitcherShortcut(shortcut)
                                    }) {
                                        HStack {
                                            Text(shortcut.label)
                                            if dd.switcherShortcut == shortcut {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Section("Hover Trigger Delay") {
                                ForEach(DockDoorHoverDelay.allCases) { delay in
                                    Button(action: {
                                        dd.setHoverDelay(delay)
                                    }) {
                                        HStack {
                                            Text(delay.label)
                                            if dd.hoverDelay == delay {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Section("Preview Card Size") {
                                ForEach(DockDoorCardSize.allCases) { size in
                                    Button(action: {
                                        dd.setCardSize(size)
                                    }) {
                                        HStack {
                                            Text(size.label)
                                            if dd.cardSize == size {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Section("Preview Elements") {
                                Button(action: {
                                    dd.setShowMinimized(!dd.showMinimized)
                                }) {
                                    HStack {
                                        Text("Include Minimized Windows")
                                        if dd.showMinimized {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    dd.setShowActionButtons(!dd.showActionButtons)
                                }) {
                                    HStack {
                                        Text("Window Action Buttons (🔴🟡🟢)")
                                        if dd.showActionButtons {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    dd.setSoundFeedback(!dd.soundFeedback)
                                }) {
                                    HStack {
                                        Text("Sound Feedback (Chimes)")
                                        if dd.soundFeedback {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                dd.triggerSwitcherHUD(modifier: .command)
                            }) {
                                HStack {
                                    Text("Test ⌘⇥ Window Switcher HUD Now")
                                    Image(systemName: "macwindow.on.rectangle")
                                }
                            }
                            
                            Button(action: {
                                dd.checkAccessibilityPermission(prompt: true)
                            }) {
                                HStack {
                                    Text("Check Accessibility Permission")
                                    Image(systemName: "hand.raised.fill")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? (item.isOn ? "⌘⇥ · \(dd.cardSize.label.components(separatedBy: " ").first ?? "Medium")" : "⌘⇥ Switcher"))
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.35, green: 0.75, blue: 0.98) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            dd.triggerSwitcherHUD(modifier: .command)
                        }) {
                            HStack {
                                Text("Open ⌘⇥ Window Switcher HUD")
                                Image(systemName: "macwindow.on.rectangle")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            dd.setEnabled(!dd.isEnabled)
                        }) {
                            HStack {
                                Text(dd.isEnabled ? "Disable DockDoor" : "Enable DockDoor")
                                Image(systemName: "power")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            dd.checkAccessibilityPermission(prompt: true)
                        }) {
                            HStack {
                                Text("Check Accessibility Permission...")
                                Image(systemName: "lock.shield")
                            }
                        }
                    }
                } else if item.type == .floatingFinder {
                    let ff = FloatingFinderService.shared
                    HStack(spacing: 4) {
                        Menu {
                            Button(action: {
                                ff.toggle()
                            }) {
                                HStack {
                                    Text(ff.isEnabled ? "Hide Floating Finder Window" : "Show Floating Finder (Always on Top)")
                                    Image(systemName: ff.isEnabled ? "eye.slash" : "square.2.layers.3d.top.filled")
                                }
                            }
                            
                            if ff.isEnabled {
                                if ff.isMiniaturized {
                                    Button(action: {
                                        ff.restore()
                                    }) {
                                        HStack {
                                            Text("Restore Floating Finder Window")
                                            Image(systemName: "arrow.up.forward.app")
                                        }
                                    }
                                } else {
                                    Button(action: {
                                        ff.minimize()
                                    }) {
                                        HStack {
                                            Text("Minimize Window to Dock")
                                            Image(systemName: "minus")
                                        }
                                    }
                                }
                                
                                Button(action: {
                                    ff.toggleCompactBar()
                                }) {
                                    HStack {
                                        Text(ff.isCompactBar ? "Expand File Browser View" : "Collapse to Mini Bar")
                                        Image(systemName: ff.isCompactBar ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                                    }
                                }
                            }
                            
                            Button(action: {
                                FloatingFinderViewModel.shared.syncWithNativeFinder()
                            }) {
                                HStack {
                                    Text("Sync with Native Finder Folder")
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                            }
                            
                            Divider()
                            
                            Section("Floating Level (Afloat Mode)") {
                                ForEach(FloatingFinderLevel.allCases) { lvl in
                                    Button(action: {
                                        ff.setLevel(lvl)
                                    }) {
                                        HStack {
                                            Text(lvl.label)
                                            if ff.currentLevel == lvl {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Section("Window Transparency (Afloat Style)") {
                                Button(action: { ff.setOpacity(1.0) }) {
                                    HStack {
                                        Text("100% Solid")
                                        if ff.opacity == 1.0 { Image(systemName: "checkmark") }
                                    }
                                }
                                Button(action: { ff.setOpacity(0.9) }) {
                                    HStack {
                                        Text("90% Subtle Glass")
                                        if ff.opacity == 0.9 { Image(systemName: "checkmark") }
                                    }
                                }
                                Button(action: { ff.setOpacity(0.8) }) {
                                    HStack {
                                        Text("80% Translucent Glass")
                                        if ff.opacity == 0.8 { Image(systemName: "checkmark") }
                                    }
                                }
                                Button(action: { ff.setOpacity(0.7) }) {
                                    HStack {
                                        Text("70% Ghost View")
                                        if ff.opacity == 0.7 { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ff.openNewFinderWindow()
                            }) {
                                HStack {
                                    Text("Open New Native Finder Window")
                                    Image(systemName: "folder.badge.plus")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? ff.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.16, green: 0.82, blue: 0.54) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            ff.openNewFinderWindow()
                        }) {
                            HStack {
                                Text("Open New Finder Window")
                                Image(systemName: "folder.badge.plus")
                            }
                        }
                    }
                } else if item.type == .ultraPowerSave {
                    let ps = UltraPowerSaveService.shared
                    HStack(spacing: 6) {
                        Menu {
                            Button(action: {
                                ps.toggle()
                            }) {
                                HStack {
                                    Text(ps.isUltraPowerSaveActive ? "Turn Off Ultra Power Saver" : "Turn On Ultra Power Saver")
                                    Image(systemName: ps.isUltraPowerSaveActive ? "bolt.batteryblock" : "bolt.batteryblock.fill")
                                }
                            }
                            
                            Divider()
                            
                            Section("💡 Target Eco Brightness") {
                                ForEach([20, 30, 40, 50], id: \.self) { pct in
                                    Button(action: {
                                        ps.targetBrightnessPercent = pct
                                    }) {
                                        HStack {
                                            Text("\(pct)% Brightness\(pct == 30 ? " (Recommended)" : "")")
                                            if ps.targetBrightnessPercent == pct {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Section("💤 Display Sleep Timeout") {
                                ForEach([1, 2, 5], id: \.self) { mins in
                                    Button(action: {
                                        ps.displaySleepMinutes = mins
                                    }) {
                                        HStack {
                                            Text("\(mins) Minute\(mins > 1 ? "s" : "")\(mins == 2 ? " (Recommended)" : "")")
                                            if ps.displaySleepMinutes == mins {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ps.autoDarkModeEnabled.toggle()
                            }) {
                                HStack {
                                    Text("Auto Dark Mode on Eco")
                                    if ps.autoDarkModeEnabled {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                ps.openBatterySettings()
                            }) {
                                HStack {
                                    Text("Open Battery Settings...")
                                    Image(systemName: "gearshape")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? ps.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.35, green: 0.85, blue: 0.50) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            ps.toggle()
                        }) {
                            HStack {
                                Text(ps.isUltraPowerSaveActive ? "Turn Off Ultra Power Saver" : "Turn On Ultra Power Saver")
                                Image(systemName: ps.isUltraPowerSaveActive ? "bolt.batteryblock" : "bolt.batteryblock.fill")
                            }
                        }
                        
                        Divider()
                        
                        Button(action: {
                            ps.openBatterySettings()
                        }) {
                            HStack {
                                Text("Open Battery Settings...")
                                Image(systemName: "gearshape")
                            }
                        }
                    }
                } else if item.type == .textGrabber {
                    let tg = TextGrabberService.shared
                    HStack(spacing: 6) {
                        Button(action: {
                            tg.snipAreaAndCopyText()
                        }) {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(red: 0.25, green: 0.75, blue: 1.0))
                        }
                        .buttonStyle(.plain)
                        .help("Snip Screen & Copy Text (⌘⌥C)")
                        
                        Menu {
                            Button(action: {
                                tg.snipAreaAndCopyText()
                            }) {
                                HStack {
                                    Text("Snip Area & Copy Text (⌘⌥C)")
                                    Image(systemName: "text.viewfinder")
                                }
                            }
                            
                            Button(action: {
                                tg.snipFullScreenAndCopyText()
                            }) {
                                HStack {
                                    Text("Copy Text from Full Screen")
                                    Image(systemName: "display")
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                tg.singleLineMode.toggle()
                            }) {
                                HStack {
                                    Text("Merge Lines (Single Line Mode)")
                                    if tg.singleLineMode {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            
                            if !tg.recentSnippets.isEmpty {
                                Divider()
                                
                                Section("📋 Recent Copied Text") {
                                    ForEach(Array(tg.recentSnippets.prefix(5).enumerated()), id: \.offset) { _, snippet in
                                        Button(action: {
                                            tg.copySnippet(snippet)
                                        }) {
                                            HStack {
                                                Text(snippet.replacingOccurrences(of: "\n", with: " "))
                                                    .lineLimit(1)
                                                Image(systemName: "doc.on.clipboard")
                                            }
                                        }
                                    }
                                }
                                
                                Divider()
                                
                                Button(action: {
                                    tg.clearHistory()
                                }) {
                                    HStack {
                                        Text("Clear History")
                                        Image(systemName: "trash")
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? tg.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(item.isOn ? Color(red: 0.25, green: 0.75, blue: 1.0) : Color.gray.opacity(0.85))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            tg.snipAreaAndCopyText()
                        }) {
                            HStack {
                                Text("Snip Area & Copy Text (⌘⌥C)")
                                Image(systemName: "text.viewfinder")
                            }
                        }
                        
                        Button(action: {
                            tg.snipFullScreenAndCopyText()
                        }) {
                            HStack {
                                Text("Copy Text from Full Screen")
                                Image(systemName: "display")
                            }
                        }
                    }
                } else if item.type == .capRecorder {
                    let cap = CapRecorderService.shared
                    HStack(spacing: 6) {
                        if cap.isRecording {
                            Button(action: {
                                cap.stopRecording(discard: false)
                            }) {
                                Image(systemName: "stop.circle.fill")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.plain)
                            .help("Stop Recording & Open Cap Studio")
                        } else if !cap.recentProjects.isEmpty {
                            Button(action: {
                                cap.openStudioEditor(for: nil)
                            }) {
                                Image(systemName: "sparkles.tv")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.cyan)
                            }
                            .buttonStyle(.plain)
                            .help("Open Last Recording in Cap Studio Editor")
                        }
                        
                        Menu {
                            if cap.isRecording {
                                Button(action: {
                                    cap.stopRecording(discard: false)
                                }) {
                                    HStack {
                                        Text("■ Stop & Open in Cap Studio")
                                        Image(systemName: "stop.fill")
                                    }
                                }
                                
                                Button(action: {
                                    cap.addManualZoomCue()
                                }) {
                                    HStack {
                                        Text("🔍 Add Manual Zoom Cue (⌘⌥Z)")
                                        Image(systemName: "plus.magnifyingglass")
                                    }
                                }
                                
                                Button(action: {
                                    if cap.isPaused {
                                        cap.resumeRecording()
                                    } else {
                                        cap.pauseRecording()
                                    }
                                }) {
                                    HStack {
                                        Text(cap.isPaused ? "Resume Recording" : "Pause Recording")
                                        Image(systemName: cap.isPaused ? "play.fill" : "pause.fill")
                                    }
                                }
                                
                                Button(action: {
                                    cap.stopRecording(discard: true)
                                }) {
                                    HStack {
                                        Text("Discard Take")
                                        Image(systemName: "trash.fill")
                                    }
                                }
                                
                                Divider()
                            } else {
                                Button(action: {
                                    cap.startRecordingSequence()
                                }) {
                                    HStack {
                                        Text("● Start Screen Recording (\(cap.captureMode.title))")
                                        Image(systemName: "record.circle.fill")
                                    }
                                }
                                
                                Button(action: {
                                    cap.setEnabled(!cap.isToolbarVisible)
                                }) {
                                    HStack {
                                        Text(cap.isToolbarVisible ? "Hide Floating Cap Toolbar" : "Show Floating Cap Toolbar")
                                        Image(systemName: "dock.rectangle")
                                    }
                                }
                                
                                if !cap.recentProjects.isEmpty {
                                    Button(action: {
                                        cap.openStudioEditor(for: nil)
                                    }) {
                                        HStack {
                                            Text("✨ Open Last Recording in Cap Studio...")
                                            Image(systemName: "sparkles.tv")
                                        }
                                    }
                                }
                                
                                Divider()
                                
                                Section("Capture Mode") {
                                    ForEach(CapCaptureMode.allCases) { mode in
                                        Button(action: {
                                            cap.captureMode = mode
                                            if mode == .area {
                                                cap.beginAreaSelectionAndStart(autoStartRecording: false)
                                            } else if mode == .window {
                                                cap.refreshAvailableSources()
                                            }
                                        }) {
                                            HStack {
                                                Text(mode.title)
                                                if cap.captureMode == mode {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                                
                                Section("Studio Features") {
                                    Button(action: { cap.autoZoomEnabled.toggle() }) {
                                        HStack {
                                            Text("Auto-Zoom to Cursor")
                                            if cap.autoZoomEnabled { Image(systemName: "checkmark") }
                                        }
                                    }
                                    Button(action: { cap.hideOSCursorForCapStyle.toggle() }) {
                                        HStack {
                                            Text("Cap Smooth Vector Cursor & Ripples")
                                            if cap.hideOSCursorForCapStyle { Image(systemName: "checkmark") }
                                        }
                                    }
                                    Button(action: { cap.captureSystemAudio.toggle() }) {
                                        HStack {
                                            Text("Capture System Audio")
                                            if cap.captureSystemAudio { Image(systemName: "checkmark") }
                                        }
                                    }
                                    Button(action: { cap.captureMicrophone.toggle() }) {
                                        HStack {
                                            Text("Capture Microphone")
                                            if cap.captureMicrophone { Image(systemName: "checkmark") }
                                        }
                                    }
                                    Button(action: { cap.captureWebcamPIP.toggle() }) {
                                        HStack {
                                            Text("Webcam PIP Bubble")
                                            if cap.captureWebcamPIP { Image(systemName: "checkmark") }
                                        }
                                    }
                                }
                                
                                Section("Frame Rate & Countdown") {
                                    Button(action: { cap.frameRate = (cap.frameRate == 60 ? 30 : 60) }) {
                                        Text("FPS: \(cap.frameRate) FPS (Tap to toggle)")
                                    }
                                    Button(action: { cap.countdownSeconds = (cap.countdownSeconds == 3 ? 0 : 3) }) {
                                        Text("Countdown: \(cap.countdownSeconds == 0 ? "Instant (0s)" : "\(cap.countdownSeconds)s")")
                                    }
                                }
                            }
                            
                            Divider()
                            
                            Button(action: {
                                cap.openRecordingsFolder()
                            }) {
                                HStack {
                                    Text("Open ~/Movies/Cap Studio Folder")
                                    Image(systemName: "folder")
                                }
                            }
                            
                            if !cap.hasScreenPermission {
                                Button(action: {
                                    cap.refreshPermissions(promptIfMissing: true)
                                }) {
                                    HStack {
                                        Text("Grant Screen Recording Permission...")
                                        Image(systemName: "lock.shield")
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(item.subtitle ?? cap.statusSubtitle)
                                    .font(.system(size: 12, weight: item.isOn ? .bold : .medium, design: .rounded))
                                    .foregroundColor(cap.isRecording ? .red : (item.isOn ? Color.cyan : Color.gray.opacity(0.85)))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                                    .foregroundColor(Color.gray.opacity(0.6))
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .contextMenu {
                        Button(action: {
                            if cap.isRecording {
                                cap.stopRecording(discard: false)
                            } else {
                                cap.startRecordingSequence()
                            }
                        }) {
                            Text(cap.isRecording ? "Stop & Edit in Studio" : "Start Recording")
                            Image(systemName: cap.isRecording ? "stop.fill" : "record.circle.fill")
                        }
                        if !cap.recentProjects.isEmpty {
                            Button(action: { cap.openStudioEditor(for: nil) }) {
                                Text("Open Cap Studio Editor")
                                Image(systemName: "sparkles.tv")
                            }
                        }
                    }
                } else if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Color.gray.opacity(0.85))
                }
    }
    
    private func stickyNoteSnippet(note: StickyNote) -> String {
        if note.isChecklistMode {
            let firstIncomplete = note.checklistItems.first(where: { !$0.isCompleted })?.title
            let firstAny = note.checklistItems.first?.title
            let title = (firstIncomplete?.isEmpty == false ? firstIncomplete : firstAny) ?? "Checklist"
            return "☑️ " + (title.count > 20 ? String(title.prefix(20)) + "…" : title)
        } else {
            let text = note.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                let df = DateFormatter()
                df.timeStyle = .short
                return "Note from \(df.string(from: note.createdAt))"
            }
            let firstLine = text.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? text
            return firstLine.count > 20 ? String(firstLine.prefix(20)) + "…" : firstLine
        }
    }
}

public struct BoostChevronsView: View {
    let level: VolumeBoostLevel
    let onTap: () -> Void
    
    public init(level: VolumeBoostLevel, onTap: @escaping () -> Void) {
        self.level = level
        self.onTap = onTap
    }
    
    public var body: some View {
        Button(action: onTap) {
            VStack(spacing: -3) {
                ForEach((0..<3).reversed(), id: \.self) { index in
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(
                            index < level.litChevronsCount
                                ? Color(red: 0.95, green: 0.45, blue: 0.25)
                                : Color.white.opacity(0.2)
                        )
                }
            }
            .frame(width: 14, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Volume Boost: \(level.label). Click to cycle level.")
    }
}

