import Foundation
import SwiftUI
import Combine

@MainActor
public final class SwitchListViewModel: ObservableObject {
    public static let shared = SwitchListViewModel()
    
    @Published public var switches: [SwitchItem] = []
    @Published public var isRefreshing: Bool = false
    
    private var timer: AnyCancellable?
    private let controlService = SystemControlService.shared
    
    @Published public var searchText: String = ""
    
    public var visibleSwitches: [SwitchItem] {
        let enabled = switches.filter { AppSettings.shared.isSwitchEnabled($0.type) }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return enabled }
        
        return enabled.filter { item in
            if item.title.localizedCaseInsensitiveContains(query) { return true }
            if let sub = item.subtitle, sub.localizedCaseInsensitiveContains(query) { return true }
            if item.type.rawValue.localizedCaseInsensitiveContains(query) { return true }
            
            // Search aliases/keywords for faster discovery
            let keywords = searchKeywords(for: item.type)
            return keywords.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }
    
    private func searchKeywords(for type: SwitchType) -> [String] {
        switch type {
        case .hideDesktop: return ["desktop", "icons", "clean", "hide"]
        case .keepAwake: return ["caffeine", "sleep", "awake", "screen", "stay"]
        case .screenSaver: return ["screensaver", "saver", "idle", "display"]
        case .nightShift: return ["blue", "warm", "orange", "night", "dark", "display", "eyes"]
        case .autohideDock: return ["dock", "bar", "hide dock", "auto hide"]
        case .autohideMenuBar: return ["menubar", "menu bar", "top bar", "hide menubar"]
        case .hiddenFiles: return ["dotfiles", "hidden", "finder", "show files", "secret"]
        case .lockKeyboard: return ["keyboard", "keys", "cleaning", "cat", "lock keys"]
        case .cameraPreview: return ["webcam", "camera", "video", "mirror", "selfie"]
        case .timer: return ["countdown", "alarm", "stopwatch", "clock", "remind"]
        case .amphetamine: return ["lid", "clamshell", "keep awake", "macbook closed", "sleep"]
        case .mouseJiggler: return ["mouse", "jiggle", "mover", "cursor", "afk", "slack", "teams"]
        case .autoScroll: return ["scroll", "reading", "handsfree", "autoscroll", "page"]
        case .googlyEyes: return ["eyes", "cursor follow", "fun", "pupils", "look"]
        case .volumeBoost: return ["sound", "audio", "speaker", "loud", "amplifier", "boost", "200%"]
        case .systemMonitor: return ["activity monitor", "cpu", "ram", "memory", "battery", "disk", "stats", "hardware"]
        case .loomRecorder: return ["screen recording", "record", "loom", "video", "capture", "mic"]
        case .forceQuitApps: return ["kill", "quit", "close all", "task manager", "exit apps"]
        case .autoVPN: return ["vpn", "tunnel", "privacy", "secure", "proxy", "network"]
        case .tidyFolders: return ["cleanup", "organize", "downloads", "desktop", "sort"]
        case .adblockDNS: return ["dns", "adblock", "privacy", "block ads", "cloudflare", "quad9"]
        case .knockScreenshot: return ["screenshot", "snip", "capture", "screen", "knock"]
        case .clipboardManager: return ["clipboard", "history", "copy", "paste", "snippets"]
        case .stickyNotes: return ["notes", "sticky", "memo", "todo", "post it"]
        case .locationServices: return ["gps", "location", "privacy", "where", "tracking"]
        case .ramGpuReset: return ["ram clean", "purge", "memory leak", "free ram", "flush"]
        case .cleanMacCache: return ["cache", "clean disk", "free space", "junk", "logs", "storage"]
        case .autoWallpaper: return ["wallpaper", "background", "desktop image", "unsplash", "theme"]
        case .wisprFlow: return ["voice", "dictation", "transcribe", "speech", "whisper", "ai typing"]
        case .dockDoor: return ["window preview", "dock peek", "thumbnails", "alt tab"]
        case .mouseBoostPro: return ["mouse acceleration", "gaming", "smooth cursor", "dpi", "speed"]
        case .ultraPowerSave: return ["battery saver", "eco", "low power", "throttle", "save battery"]
        case .textGrabber: return ["ocr", "copy text", "extract text", "image text", "video text"]
        case .customWidgets: return ["widget", "desktop", "clock", "crypto", "pomodoro", "notes", "todo", "weather", "ai", "prompt", "studio"]
        case .floatingFinder: return ["finder", "float", "always on top", "afloat", "floaty", "pin", "window", "overlay"]
        case .capRecorder: return ["cap", "screen record", "recorder", "auto zoom", "cursor zoom", "studio", "screen studio", "gif", "tutorial", "video"]
        default: return []
        }
    }
    
    private var cancellables = Set<AnyCancellable>()
    private var isRefreshingTaskRunning = false
    
    public init() {
        setupSwitches()
        refreshAll(silently: true)
        
        NotificationCenter.default.publisher(for: .settingsDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .keyboardLockDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let isLocked = notif.object as? Bool,
                      let index = self.switches.firstIndex(where: { $0.type == .lockKeyboard })
                else { return }
                self.switches[index].isOn = isLocked
                self.switches[index].isLoading = false
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .cameraPreviewDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let isRunning = notif.object as? Bool,
                      let index = self.switches.firstIndex(where: { $0.type == .cameraPreview })
                else { return }
                self.switches[index].isOn = isRunning
                self.switches[index].isLoading = false
                self.switches[index].subtitle = CameraPreviewService.shared.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .timerStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .timer })
                else { return }
                let s = CountdownTimerService.shared
                self.switches[index].isOn = s.isRunning
                self.switches[index].isLoading = false
                self.switches[index].subtitle = s.isRunning ? s.formattedRemainingTime : s.formattedSelectedDuration
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .timerTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let timeStr = notif.object as? String,
                      let index = self.switches.firstIndex(where: { $0.type == .timer })
                else { return }
                if !timeStr.isEmpty {
                    self.switches[index].subtitle = timeStr
                } else {
                    self.switches[index].subtitle = CountdownTimerService.shared.formattedSelectedDuration
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .amphetamineStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .amphetamine })
                else { return }
                let a = AmphetamineService.shared
                self.switches[index].isOn = a.isActive
                self.switches[index].isLoading = false
                self.switches[index].subtitle = a.isActive ? a.formattedRemainingTime : a.formattedSelectedDuration
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .amphetamineTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let timeStr = notif.object as? String,
                      let index = self.switches.firstIndex(where: { $0.type == .amphetamine })
                else { return }
                if !timeStr.isEmpty {
                    self.switches[index].subtitle = timeStr
                } else {
                    self.switches[index].subtitle = AmphetamineService.shared.formattedSelectedDuration
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .mouseJigglerStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .mouseJiggler })
                else { return }
                let m = MouseJigglerService.shared
                self.switches[index].isOn = m.isActive
                self.switches[index].isLoading = false
                self.switches[index].subtitle = m.formattedSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .mouseJigglerTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .mouseJiggler })
                else { return }
                if let timeStr = notif.object as? String, !timeStr.isEmpty {
                    self.switches[index].subtitle = timeStr
                } else {
                    self.switches[index].subtitle = MouseJigglerService.shared.formattedSubtitle
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .googlyEyesStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let isEnabled = notif.object as? Bool,
                      let index = self.switches.firstIndex(where: { $0.type == .googlyEyes })
                else { return }
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = isEnabled ? GooglyEyesService.shared.currentEmotion.label : nil
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .googlyEyesEmotionDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let emotionLabel = notif.object as? String,
                      let index = self.switches.firstIndex(where: { $0.type == .googlyEyes })
                else { return }
                if self.switches[index].isOn {
                    self.switches[index].subtitle = emotionLabel
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .volumeBoostStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .volumeBoost })
                else { return }
                let v = VolumeBoostService.shared
                self.switches[index].isOn = v.isActive
                self.switches[index].isLoading = false
                self.switches[index].subtitle = v.isActive ? v.selectedLevel.label : nil
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .systemMonitorDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let isEnabled = notif.object as? Bool,
                      let index = self.switches.firstIndex(where: { $0.type == .systemMonitor })
                else { return }
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                let s = SystemMonitorService.shared
                self.switches[index].subtitle = isEnabled ? "⚡\(Int(s.cpuPercent))% 🧠\(Int(s.ramPercent))%" : nil
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .systemMonitorTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .systemMonitor })
                else { return }
                if self.switches[index].isOn {
                    let s = SystemMonitorService.shared
                    self.switches[index].subtitle = "⚡\(Int(s.cpuPercent))% 🧠\(Int(s.ramPercent))%"
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .loomRecorderDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let isActive = notif.object as? Bool,
                      let index = self.switches.firstIndex(where: { $0.type == .loomRecorder })
                else { return }
                let loom = LoomRecorderService.shared
                self.switches[index].isOn = isActive
                self.switches[index].isLoading = false
                if loom.isRecording {
                    self.switches[index].subtitle = loom.formattedDuration
                } else if loom.isSessionActive {
                    self.switches[index].subtitle = "Ready"
                } else {
                    self.switches[index].subtitle = nil
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .loomRecorderTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let timeStr = notif.object as? String,
                      let index = self.switches.firstIndex(where: { $0.type == .loomRecorder })
                else { return }
                if self.switches[index].isOn {
                    self.switches[index].subtitle = timeStr
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: Notification.Name("SwitchForceQuitDidComplete"))
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .forceQuitApps })
                else { return }
                let count = notif.object as? Int ?? 0
                self.switches[index].isOn = false
                self.switches[index].isLoading = false
                self.switches[index].subtitle = count > 0 ? "Closed \(count) apps" : "All apps closed"
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .vpnStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .autoVPN })
                else { return }
                let v = VPNService.shared
                self.switches[index].isOn = v.isConnected
                self.switches[index].isLoading = v.isConnecting
                self.switches[index].subtitle = v.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .folderTidyDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .tidyFolders })
                else { return }
                let tidy = FolderTidyService.shared
                self.switches[index].isOn = tidy.isOrganizing
                self.switches[index].isLoading = tidy.isOrganizing
                self.switches[index].subtitle = tidy.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .dnsStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .adblockDNS })
                else { return }
                let dns = DNSService.shared
                self.switches[index].isOn = dns.isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = dns.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .knockScreenshotDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .knockScreenshot })
                else { return }
                let knock = KnockScreenshotService.shared
                let isListening = notif.object as? Bool ?? knock.isListening
                self.switches[index].isOn = isListening
                self.switches[index].isLoading = false
                self.switches[index].subtitle = isListening ? knock.statusSubtitle : "2 Knocks"
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .knockScreenshotStatusTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .knockScreenshot })
                else { return }
                if let text = notif.object as? String {
                    self.switches[index].subtitle = text
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .clipboardStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .clipboardManager })
                else { return }
                let clip = ClipboardService.shared
                let isEnabled = notif.object as? Bool ?? clip.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = isEnabled ? clip.statusSubtitle : "Off"
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .clipboardItemsDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .clipboardManager })
                else { return }
                let clip = ClipboardService.shared
                if self.switches[index].isOn {
                    self.switches[index].subtitle = clip.statusSubtitle
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .autoScrollStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .autoScroll })
                else { return }
                let scroll = AutoScrollService.shared
                let isRunning = notif.object as? Bool ?? scroll.isActive
                self.switches[index].isOn = isRunning
                self.switches[index].isLoading = false
                self.switches[index].subtitle = CameraPreviewService.shared.statusSubtitle
                self.switches[index].subtitle = scroll.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .autoScrollTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .autoScroll })
                else { return }
                if let text = notif.object as? String {
                    self.switches[index].subtitle = text
                } else {
                    self.switches[index].subtitle = AutoScrollService.shared.statusSubtitle
                }
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .stickyNotesStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .stickyNotes })
                else { return }
                let s = StickyNotesService.shared
                self.switches[index].isOn = s.isVisible
                self.switches[index].isLoading = false
                self.switches[index].subtitle = s.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .stickyNotesCountDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .stickyNotes })
                else { return }
                let s = StickyNotesService.shared
                self.switches[index].subtitle = s.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .menuBarAutoHideModeDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .autohideMenuBar })
                else { return }
                let status = SystemControlService.shared.getStatus(for: .autohideMenuBar)
                self.switches[index].isOn = status.isOn
                self.switches[index].isLoading = false
                self.switches[index].subtitle = status.subtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .locationServicesStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .locationServices })
                else { return }
                let loc = LocationService.shared
                let isEnabled = notif.object as? Bool ?? loc.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = loc.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .nightShiftDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .nightShift })
                else { return }
                let ns = NightShiftService.shared
                self.switches[index].isOn = ns.isEnabled()
                self.switches[index].isLoading = false
                self.switches[index].subtitle = ns.subtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .ramGpuResetStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .ramGpuReset })
                else { return }
                let ram = RAMGPUResetService.shared
                self.switches[index].isOn = ram.isAutoGuardEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = ram.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .ramGpuResetDidComplete)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .ramGpuReset })
                else { return }
                let ram = RAMGPUResetService.shared
                self.switches[index].subtitle = ram.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .wallpaperChangerStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .autoWallpaper })
                else { return }
                let wp = WallpaperChangerService.shared
                let isEnabled = notif.object as? Bool ?? wp.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = wp.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .wallpaperDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .autoWallpaper })
                else { return }
                let wp = WallpaperChangerService.shared
                self.switches[index].subtitle = wp.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .cleanCacheStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .cleanMacCache })
                else { return }
                let cleaner = CleanCacheService.shared
                self.switches[index].isOn = cleaner.isAutoGuardEnabled
                self.switches[index].isLoading = cleaner.isCleaning
                self.switches[index].subtitle = cleaner.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .cleanCacheDidComplete)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .cleanMacCache })
                else { return }
                let cleaner = CleanCacheService.shared
                self.switches[index].subtitle = cleaner.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .wisprFlowStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .wisprFlow })
                else { return }
                let wf = WisprFlowService.shared
                let isEnabled = notif.object as? Bool ?? wf.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = wf.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .wisprFlowListeningDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .wisprFlow })
                else { return }
                let wf = WisprFlowService.shared
                self.switches[index].subtitle = wf.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .wisprFlowDidTranscribe)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .wisprFlow })
                else { return }
                let wf = WisprFlowService.shared
                self.switches[index].subtitle = wf.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .dockDoorStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .dockDoor })
                else { return }
                let dd = DockDoorService.shared
                let isEnabled = notif.object as? Bool ?? dd.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = dd.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .mouseBoostProStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .mouseBoostPro })
                else { return }
                let mb = MouseBoostProService.shared
                let isEnabled = notif.object as? Bool ?? mb.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = mb.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .ultraPowerSaveStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .ultraPowerSave })
                else { return }
                let ps = UltraPowerSaveService.shared
                let isEnabled = notif.object as? Bool ?? ps.isUltraPowerSaveActive
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = ps.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .textGrabberStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .textGrabber })
                else { return }
                let tg = TextGrabberService.shared
                let isEnabled = notif.object as? Bool ?? tg.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = tg.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .widgetStudioStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .customWidgets })
                else { return }
                let ws = WidgetStudioService.shared
                self.switches[index].isOn = ws.isAnyWidgetActive
                self.switches[index].isLoading = false
                self.switches[index].subtitle = ws.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .floatingFinderStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .floatingFinder })
                else { return }
                let ff = FloatingFinderService.shared
                let isEnabled = notif.object as? Bool ?? ff.isEnabled
                self.switches[index].isOn = isEnabled
                self.switches[index].isLoading = false
                self.switches[index].subtitle = ff.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .capRecorderStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .capRecorder })
                else { return }
                let cap = CapRecorderService.shared
                let isActive = notif.object as? Bool ?? (cap.isToolbarVisible || cap.isRecording)
                self.switches[index].isOn = isActive
                self.switches[index].isLoading = false
                self.switches[index].subtitle = cap.statusSubtitle
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .capRecorderTick)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self,
                      let index = self.switches.firstIndex(where: { $0.type == .capRecorder })
                else { return }
                self.switches[index].subtitle = CapRecorderService.shared.statusSubtitle
            }
            .store(in: &cancellables)
            
        // Lifecycle optimizations: only run periodic refresh when Switch UI is visible
        NotificationCenter.default.publisher(for: .switchPopoverDidOpen)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAll(silently: true)
                self?.startPeriodicRefresh()
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: .switchPopoverDidClose)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.stopPeriodicRefresh()
            }
            .store(in: &cancellables)
    }
    
    private func setupSwitches() {
        // Ordered as shown in user's image + lockKeyboard + cameraPreview + timer + amphetamine + mouseJiggler + autoScroll + googlyEyes + volumeBoost + systemMonitor + loomRecorder + forceQuitApps + autoVPN + tidyFolders + adblockDNS + knockScreenshot + clipboardManager + stickyNotes + locationServices + ramGpuReset + cleanMacCache + autoWallpaper + wisprFlow + dockDoor + mouseBoostPro + ultraPowerSave + textGrabber
        let initialTypes: [SwitchType] = [
            .hideDesktop,
            .keepAwake,
            .screenSaver,
            .nightShift,
            .autohideDock,
            .autohideMenuBar,
            .hiddenFiles,
            .lockKeyboard,
            .cameraPreview,
            .timer,
            .amphetamine,
            .mouseJiggler,
            .autoScroll,
            .googlyEyes,
            .volumeBoost,
            .systemMonitor,
            .loomRecorder,
            .capRecorder,
            .forceQuitApps,
            .autoVPN,
            .tidyFolders,
            .adblockDNS,
            .knockScreenshot,
            .clipboardManager,
            .stickyNotes,
            .locationServices,
            .ramGpuReset,
            .cleanMacCache,
            .autoWallpaper,
            .wisprFlow,
            .dockDoor,
            .floatingFinder,
            .ultraPowerSave,
            .textGrabber
        ]
        
        self.switches = initialTypes.map { type in
            SwitchItem(type: type)
        }
    }
    
    public func startPeriodicRefresh() {
        timer?.cancel()
        timer = Timer.publish(every: 4.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.refreshAll(silently: true)
            }
    }
    
    public func stopPeriodicRefresh() {
        timer?.cancel()
        timer = nil
    }
    
    public func refreshAll(silently: Bool = false) {
        guard !isRefreshingTaskRunning else { return }
        isRefreshingTaskRunning = true
        if !silently {
            isRefreshing = true
        }
        
        Task { [weak self] in
            defer {
                self?.isRefreshingTaskRunning = false
                self?.isRefreshing = false
            }
            guard let self = self else { return }
            
            let currentItems = self.switches
            let updatedStates: [(type: SwitchType, isOn: Bool, subtitle: String?)] = await Task.detached(priority: .userInitiated) {
                var results: [(type: SwitchType, isOn: Bool, subtitle: String?)] = []
                let service = SystemControlService.shared
                for item in currentItems {
                    let status = service.getStatus(for: item.type)
                    results.append((type: item.type, isOn: status.isOn, subtitle: status.subtitle))
                }
                return results
            }.value
            
            for state in updatedStates {
                if let index = self.switches.firstIndex(where: { $0.type == state.type }) {
                    if !self.switches[index].isLoading {
                        self.switches[index].isOn = state.isOn
                        if let sub = state.subtitle {
                            self.switches[index].subtitle = sub
                        }
                    }
                }
            }
            self.isRefreshing = false
        }
    }
    
    public func toggleSwitch(item: SwitchItem, newValue: Bool) {
        guard let index = switches.firstIndex(where: { $0.type == item.type }) else { return }
        
        if AppSettings.shared.playSound {
            NSSound(named: "Tink")?.play()
        }
        
        switches[index].isOn = newValue
        switches[index].isLoading = true
        
        let switchType = item.type
        
        Task { [weak self] in
            let status = await Task.detached(priority: .userInitiated) { () -> (isOn: Bool, subtitle: String?) in
                let service = SystemControlService.shared
                service.setStatus(for: switchType, isOn: newValue)
                try? await Task.sleep(nanoseconds: 300_000_000)
                return service.getStatus(for: switchType)
            }.value
            
            guard let self = self,
                  let currentIndex = self.switches.firstIndex(where: { $0.type == switchType })
            else { return }
            
            self.switches[currentIndex].isLoading = false
            self.switches[currentIndex].isOn = status.isOn
            if let sub = status.subtitle {
                self.switches[currentIndex].subtitle = sub
            }
        }
    }
    
    public func triggerAction(type: SwitchType) {
        Task {
            await Task.detached(priority: .userInitiated) {
                SystemControlService.shared.triggerAction(for: type)
            }.value
        }
    }
    
    public func quitApp() {
        PersistenceService.shared.disablePersistence()
        NSApplication.shared.terminate(nil)
    }
}
