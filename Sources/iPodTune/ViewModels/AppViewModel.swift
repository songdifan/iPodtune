import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import iPodTuneCore

struct ConversionSummary: Identifiable {
    let id = UUID()
    let convertedCount: Int
    let copiedCount: Int
    let failedCount: Int
    let importedToMusicCount: Int
    let musicImportError: String?
}

enum MainWorkspaceMode: String, CaseIterable, Identifiable {
    case connectedDevice = "已连接 iPod 设备"
    case localConverter = "本地格式转换"

    var id: String { rawValue }
}

enum PlaybackSourceKind {
    case localQueue
    case deviceLibrary
}

@MainActor
@Observable
final class AppViewModel {
    // 主视图模式
    var workspaceMode: MainWorkspaceMode = .localConverter

    // 设备与配置
    var selectedDevice: IPodDevice = IPodCatalog.defaultDevice
    var config: ConversionConfig {
        didSet {
            config.savePreferences()
            audioPlayer.cacheRootDirectory = config.cacheDirectory
            if config.suppressFinderAutoPopup != oldValue.suppressFinderAutoPopup {
                syncService.diskArbitration.applyFinderAutoPopupSuppression(enabled: config.suppressFinderAutoPopup)
                statusNotice = config.suppressFinderAutoPopup
                    ? "已开启：插入 iPod 时将阻止系统自动弹出访达管理页"
                    : "已恢复系统默认访达弹窗行为"
            }
        }
    }
    var deviceSearchText: String = ""

    // 已连接的真实 iPod 设备状态
    var connectedIPods: [ConnectedIPodState] = []
    var activeConnectedIPodID: String?
    var isScanningDevices: Bool = false
    var isRemountingDevice: Bool = false
    var isRepairingDeviceTags: Bool = false
    var deviceTrackSearchText: String = ""

    // 导入到 iPod 弹窗与进度
    var pendingDeviceImportTracks: [AudioTrack] = []
    var isShowingDeviceImportSheet: Bool = false
    var isImportingToDevice: Bool = false
    var deviceImportStatusText: String = ""
    var deviceImportProgress: Double = 0
    var lastDeviceImportSummary: IPodImportSummary?
    var deviceErrorMessage: String?

    // 缓存统计
    var cacheSizeBytes: Int64 = 0
    var cacheVolumeAvailableBytes: Int64?

    // 本地转换队列与状态
    var tracks: [AudioTrack] = []
    var isConverting: Bool = false
    var isShowingFormatMatrix: Bool = false
    var statusNotice: String?
    var lastSummary: ConversionSummary?

    // 播放器来源追踪
    var playbackSource: PlaybackSourceKind = .localQueue

    // 设备内嵌封面兜底缓存状态
    private var missingEmbeddedArtworkKeys = Set<String>()
    private var activeArtworkExtractions: Int = 0
    private var embeddedArtworkCache: [String: URL] = [:]

    // 工具环境与服务
    let toolLocator: ToolLocator
    let audioPlayer: AudioPlayerService
    private let probeService: MediaProbeService
    private let converterService: AudioConverterService
    private let syncService: IPodSyncService
    private var conversionTask: Task<Void, Never>?
    private var deviceImportTask: Task<Void, Never>?
    private var mountObservers: [NSObjectProtocol] = []
    private var terminationObserver: NSObjectProtocol?
    private var diskArbRefreshDebounceTask: Task<Void, Never>?
    private var usbPollTimer: Timer?

    init(toolLocator: ToolLocator = ToolLocator()) {
        self.toolLocator = toolLocator
        var saved = ConversionConfig.loadSaved()
        saved.sanitize(for: IPodCatalog.defaultDevice, adaptArtworkMode: true)
        self.config = saved
        self.audioPlayer = AudioPlayerService(locator: toolLocator, cacheRootDirectory: saved.cacheDirectory)
        self.probeService = MediaProbeService(locator: toolLocator)
        self.converterService = AudioConverterService(locator: toolLocator)
        self.syncService = IPodSyncService(locator: toolLocator)

        self.audioPlayer.onTrackFinished = { [weak self] in
            self?.playNextTrack()
        }

        refreshCacheStats()
        syncService.diskArbitration.applyFinderAutoPopupSuppression(enabled: saved.suppressFinderAutoPopup)
        startDeviceMonitoring()
        Task {
            await refreshConnectedDevices(autoSelectIfFound: true)
        }
    }

    // MARK: - 已连接设备属性

    var activeConnectedIPod: ConnectedIPodState? {
        if let id = activeConnectedIPodID,
           let match = connectedIPods.first(where: { $0.id == id }) {
            return match
        }
        return connectedIPods.first
    }

    var filteredDeviceTracks: [IPodLibraryTrack] {
        guard let dev = activeConnectedIPod else { return [] }
        let q = deviceTrackSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return dev.tracks }
        return dev.tracks.filter {
            $0.displayTitle.lowercased().contains(q)
                || $0.artist.lowercased().contains(q)
                || $0.album.lowercased().contains(q)
        }
    }

    // MARK: - 统计计算属性

    var filteredFamilies: [(family: IPodFamily, devices: [IPodDevice])] {
        let query = deviceSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return IPodFamily.allCases.compactMap { family in
            let list = IPodCatalog.devices(in: family).filter { device in
                guard !query.isEmpty else { return true }
                return device.name.lowercased().contains(query)
                    || device.subtitle.lowercased().contains(query)
                    || device.releaseYears.lowercased().contains(query)
                    || device.family.rawValue.lowercased().contains(query)
            }
            return list.isEmpty ? nil : (family, list)
        }
    }

    var overallProgress: Double {
        guard !tracks.isEmpty else { return 0 }
        let sum = tracks.reduce(0.0) { acc, track in
            switch track.state {
            case .completed, .failed: return acc + 1.0
            case .converting(let p): return acc + p
            default: return acc
            }
        }
        return sum / Double(tracks.count)
    }

    var compatibleCount: Int {
        tracks.filter { $0.compatibility(for: selectedDevice).isDirectlyCompatible }.count
    }

    var completedCount: Int {
        tracks.filter {
            if case .completed = $0.state { return true }
            return false
        }.count
    }

    var canStartConversion: Bool {
        !isConverting && !tracks.isEmpty && toolLocator.isReady
    }

    // MARK: - 实时监听已接入 iPod（挂载通知 + USB 轻量轮询）

    private func startDeviceMonitoring() {
        // 启动 DiskArbitration 免磁盘模式静默挂载与防 AMPDevicesAgent 卸载拦截
        syncService.diskArbitration.start()
        syncService.diskArbitration.setOnMountStateChanged { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.diskArbRefreshDebounceTask?.cancel()
                self.diskArbRefreshDebounceTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard let self, !Task.isCancelled, !self.isImportingToDevice else { return }
                    await self.refreshConnectedDevices(autoSelectIfFound: true)
                }
            }
        }

        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.syncService.diskArbitration.cleanupSilentMountsOnTermination()
        }

        let nc = NSWorkspace.shared.notificationCenter
        let mountObs = nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshConnectedDevices(autoSelectIfFound: true)
            }
        }
        let unmountObs = nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshConnectedDevices(autoSelectIfFound: false)
            }
        }
        mountObservers = [mountObs, unmountObs]

        // 每 5 秒轻量检查 USB 接入状态变化（导入或扫描时不重复触发）
        let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isScanningDevices, !self.isImportingToDevice else { return }
                let usb = await self.syncService.probeUSBIPods()
                let mounted = IPodSyncService.findMountedIPodVolumes()
                let currentUSBCount = self.connectedIPods.filter { $0.usbProductId != nil }.count
                let currentMountedCount = self.connectedIPods.filter { $0.isMounted }.count
                if usb.count != currentUSBCount || mounted.count != currentMountedCount {
                    await self.refreshConnectedDevices(autoSelectIfFound: self.connectedIPods.isEmpty)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        usbPollTimer = timer
    }

    func refreshConnectedDevices(autoSelectIfFound: Bool = false) async {
        guard !isScanningDevices else { return }
        isScanningDevices = true
        defer { isScanningDevices = false }

        let found = await syncService.scanConnectedIPods(cacheDirectory: config.cacheDirectory)
        connectedIPods = found
        refreshCacheStats()

        if let first = found.first {
            if activeConnectedIPodID == nil || !found.contains(where: { $0.id == activeConnectedIPodID }) {
                activeConnectedIPodID = first.id
            }
            if autoSelectIfFound {
                selectConnectedIPod(first)
            }
        } else {
            activeConnectedIPodID = nil
            if workspaceMode == .connectedDevice {
                workspaceMode = .localConverter
            }
        }
    }

    func selectConnectedIPod(_ ipod: ConnectedIPodState) {
        activeConnectedIPodID = ipod.id
        workspaceMode = .connectedDevice
        selectDevice(ipod.recognizedDevice, switchToLocalConverter: false)
    }

    func remountActiveDevice() {
        guard let dev = activeConnectedIPod, !isRemountingDevice else { return }
        isRemountingDevice = true
        deviceErrorMessage = nil
        Task {
            await syncService.reconnectIPod(dev)
            await refreshConnectedDevices(autoSelectIfFound: true)
            self.isRemountingDevice = false
            if self.activeConnectedIPod?.isMounted != true {
                self.deviceErrorMessage = "未能完成免磁盘模式自动唤醒，请尝试重新插拔 USB 数据线后再试。"
            }
        }
    }

    func openFinderForDiskUseSetup() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
    }

    func ejectActiveDevice() {
        guard let dev = activeConnectedIPod, dev.isMounted else { return }
        if playbackSource == .deviceLibrary {
            audioPlayer.stop()
        }
        deviceErrorMessage = nil
        Task {
            do {
                try await syncService.disconnectIPod(dev)
                self.statusNotice = "已安全断开 \(dev.recognizedDevice.name)，现在可直接拔下 USB 数据线"
                try? await Task.sleep(nanoseconds: 600_000_000)
                await self.refreshConnectedDevices(autoSelectIfFound: false)
            } catch {
                self.deviceErrorMessage = "安全断开设备失败：\(error.localizedDescription)"
            }
        }
    }

    func repairConnectedDeviceTags() {
        guard let connected = activeConnectedIPod, connected.isMounted, !isRepairingDeviceTags else { return }
        isRepairingDeviceTags = true
        deviceErrorMessage = nil
        let sync = self.syncService
        let cacheDir = self.config.cacheDirectory

        Task {
            do {
                let count = try await sync.repairMissingMetadataOnIPod(connected: connected, cacheDirectory: cacheDir)
                self.isRepairingDeviceTags = false
                self.statusNotice = "已成功将 \(count) 首歌曲的歌手与专辑信息写回 iPod 机身数据库！"
                await self.refreshConnectedDevices(autoSelectIfFound: false)
            } catch {
                self.isRepairingDeviceTags = false
                self.deviceErrorMessage = "写回修复 iPod 标签失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - 缓存目录管理

    func refreshCacheStats() {
        let dir = config.cacheDirectory
        cacheSizeBytes = ConversionConfig.directorySizeBytes(at: dir)
        cacheVolumeAvailableBytes = ConversionConfig.availableVolumeSpaceBytes(for: dir)
    }

    func pickCacheDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择歌曲转换缓存目录（建议选择剩余空间充足的磁盘）"
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = config.cacheDirectory
        if panel.runModal() == .OK, let url = panel.url {
            config.cacheDirectory = url
            refreshCacheStats()
            statusNotice = "已将转换缓存位置更改为：\(url.path)"
        }
    }

    func openCacheDirectoryInFinder() {
        try? FileManager.default.createDirectory(at: config.cacheDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(config.cacheDirectory)
    }

    func clearCacheDirectory() {
        if audioPlayer.isPlaying {
            audioPlayer.stop()
        }
        do {
            try ConversionConfig.clearCacheDirectory(at: config.cacheDirectory)
            refreshCacheStats()
            statusNotice = "已清理临时转换与试听缓存"
        } catch {
            statusNotice = "清理缓存失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 设备切换与预设

    func selectDevice(_ device: IPodDevice, switchToLocalConverter: Bool = false) {
        selectedDevice = device
        if switchToLocalConverter {
            workspaceMode = .localConverter
        }
        let notices = config.sanitize(for: device, adaptArtworkMode: true)
        if !notices.isEmpty {
            statusNotice = notices.joined(separator: "；")
        } else if !device.supportsArtwork {
            statusNotice = "\(device.name) 为\(device.screen.rawValue)机型，已自动切换为「剥离封面」以节省机身空间"
        } else {
            statusNotice = nil
        }
    }

    func applyPreset(_ preset: ConversionPreset) {
        guard selectedDevice.supports(format: preset.targetFormat) else {
            statusNotice = "\(selectedDevice.name) 官方不支持 \(preset.targetFormat.rawValue)"
            return
        }
        config.apply(preset: preset, for: selectedDevice)
        statusNotice = "已应用预设：\(preset.rawValue)"
    }

    // MARK: - 导入歌曲到已连接的 iPod（支持拖拽 / 文件选择 / 自动转码 + 同时保存到 Mac）

    func pickFilesToImportToDevice() {
        let panel = NSOpenPanel()
        panel.title = "选择要导入 iPod 的歌曲或文件夹"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK {
            stageURLsForDeviceImport(panel.urls)
        }
    }

    func pickFolderToImportToDevice() {
        let panel = NSOpenPanel()
        panel.title = "选择要导入 iPod 的音乐文件夹"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK {
            stageURLsForDeviceImport(panel.urls)
        }
    }

    func stageURLsForDeviceImport(_ urls: [URL]) {
        guard let dev = activeConnectedIPod, dev.isMounted else {
            deviceErrorMessage = "请先挂载 iPod 磁盘后再导入歌曲。"
            return
        }

        let collected = MediaProbeService.collectAudioFiles(from: urls)
        guard !collected.isEmpty else {
            deviceErrorMessage = "未发现受支持的音频文件。"
            return
        }

        deviceErrorMessage = nil
        lastDeviceImportSummary = nil
        selectedDevice = dev.recognizedDevice
        config.sanitize(for: dev.recognizedDevice, adaptArtworkMode: false)

        let staged: [AudioTrack] = collected.map { (fileURL, subpath) in
            AudioTrack(sourceURL: fileURL, relativeSubpath: subpath, metadata: nil, state: .probing)
        }
        pendingDeviceImportTracks = staged
        isShowingDeviceImportSheet = true

        let probeService = self.probeService
        Task {
            await withTaskGroup(of: (UUID, AudioMetadata?, Data?).self) { group in
                for track in staged {
                    group.addTask {
                        let meta = try? await probeService.probe(url: track.sourceURL)
                        var art: Data? = nil
                        if meta?.hasArtwork == true {
                            art = await probeService.extractArtworkThumbnail(url: track.sourceURL, maxDimension: 120)
                        }
                        return (track.id, meta, art)
                    }
                }
                for await (id, meta, art) in group {
                    if let idx = self.pendingDeviceImportTracks.firstIndex(where: { $0.id == id }) {
                        self.pendingDeviceImportTracks[idx].metadata = meta
                        self.pendingDeviceImportTracks[idx].artworkData = art
                        self.pendingDeviceImportTracks[idx].state = .idle
                    }
                }
            }
        }
    }

    func startImportToConnectedDevice() {
        guard let connected = activeConnectedIPod, connected.isMounted, !isImportingToDevice else { return }
        guard !pendingDeviceImportTracks.isEmpty else { return }

        isImportingToDevice = true
        deviceImportProgress = 0.02
        deviceImportStatusText = "准备导入 \(pendingDeviceImportTracks.count) 首歌曲…"
        deviceErrorMessage = nil
        lastDeviceImportSummary = nil

        let sources = pendingDeviceImportTracks
        let currentConfig = config
        let sync = self.syncService
        let converter = self.converterService
        let probe = self.probeService

        deviceImportTask = Task {
            do {
                let summary = try await sync.importTracksToIPod(
                    sources: sources,
                    connected: connected,
                    config: currentConfig,
                    converter: converter,
                    probe: probe
                ) { text, progress in
                    Task { @MainActor in
                        self.deviceImportStatusText = text
                        self.deviceImportProgress = progress
                    }
                }

                self.isImportingToDevice = false
                self.deviceImportTask = nil
                self.lastDeviceImportSummary = summary
                self.pendingDeviceImportTracks = []
                self.isShowingDeviceImportSheet = false
                self.refreshCacheStats()
                await self.refreshConnectedDevices(autoSelectIfFound: false)
            } catch {
                self.isImportingToDevice = false
                self.deviceImportTask = nil
                self.deviceErrorMessage = error.localizedDescription
            }
        }
    }

    func cancelDeviceImport() {
        deviceImportTask?.cancel()
        isImportingToDevice = false
        deviceImportStatusText = "已取消导入"
    }

    // MARK: - 本地转换队列导入文件与拖拽

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.title = "选择要转换的音频文件"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func pickFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择音乐文件夹"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func pickOutputDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择 Mac 本地保存/导出目录"
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = config.outputDirectory
        if panel.runModal() == .OK, let url = panel.url {
            config.outputDirectory = url
        }
    }

    func addURLs(_ urls: [URL]) {
        let collected = MediaProbeService.collectAudioFiles(from: urls)
        guard !collected.isEmpty else {
            statusNotice = "未发现受支持的音频文件（支持 FLAC、WAV、ALAC、AAC、MP3、APE、DSD、OGG、Opus 等）"
            return
        }

        let existingPaths = Set(tracks.map { $0.sourceURL.standardizedFileURL })
        var newlyAdded: [AudioTrack] = []
        for (fileURL, subpath) in collected {
            if !existingPaths.contains(fileURL) {
                let track = AudioTrack(sourceURL: fileURL, relativeSubpath: subpath, metadata: nil, state: .probing)
                tracks.append(track)
                newlyAdded.append(track)
            }
        }

        guard !newlyAdded.isEmpty else { return }
        statusNotice = nil

        let probeService = self.probeService
        Task {
            await withTaskGroup(of: (UUID, AudioMetadata?, Data?).self) { group in
                for track in newlyAdded {
                    group.addTask {
                        let meta = try? await probeService.probe(url: track.sourceURL)
                        var artwork: Data? = nil
                        if meta?.hasArtwork == true {
                            artwork = await probeService.extractArtworkThumbnail(url: track.sourceURL, maxDimension: 160)
                        }
                        return (track.id, meta, artwork)
                    }
                }
                for await (id, meta, artwork) in group {
                    if let idx = self.tracks.firstIndex(where: { $0.id == id }) {
                        self.tracks[idx].metadata = meta
                        self.tracks[idx].artworkData = artwork
                        self.tracks[idx].state = .idle
                    }
                }
            }
        }
    }

    func removeTrack(_ track: AudioTrack) {
        guard !isConverting else { return }
        if audioPlayer.currentTrackID == track.id {
            audioPlayer.stop()
        }
        tracks.removeAll { $0.id == track.id }
    }

    func clearQueue() {
        guard !isConverting else { return }
        if playbackSource == .localQueue {
            audioPlayer.stop()
        }
        tracks.removeAll()
        lastSummary = nil
    }

    // MARK: - 音频试听播放控制（统一支持本地队列与 iPod 设备内歌曲）

    var canSkipPlayback: Bool {
        switch playbackSource {
        case .localQueue: return tracks.count > 1
        case .deviceLibrary: return filteredDeviceTracks.count > 1
        }
    }

    func togglePlayback(for track: AudioTrack) {
        playbackSource = .localQueue
        audioPlayer.togglePlay(track: track)
    }

    func togglePlayback(for deviceTrack: IPodLibraryTrack) {
        guard let item = PlayableAudioItem.from(deviceTrack: deviceTrack) else {
            deviceErrorMessage = "无法定位设备中的音频文件：\(deviceTrack.displayTitle)"
            return
        }
        playbackSource = .deviceLibrary
        audioPlayer.togglePlay(item: item)
    }

    func playPreviousTrack() {
        switch playbackSource {
        case .localQueue:
            guard !tracks.isEmpty else { return }
            guard let currentID = audioPlayer.currentTrackID,
                  let idx = tracks.firstIndex(where: { $0.id == currentID }) else {
                audioPlayer.play(track: tracks[0])
                return
            }
            let prevIdx = idx > 0 ? idx - 1 : tracks.count - 1
            audioPlayer.play(track: tracks[prevIdx])

        case .deviceLibrary:
            let list = filteredDeviceTracks
            guard !list.isEmpty else { return }
            guard let currentID = audioPlayer.currentTrackID,
                  let idx = list.firstIndex(where: { $0.id == currentID }) else {
                if let item = PlayableAudioItem.from(deviceTrack: list[0]) {
                    audioPlayer.play(item: item)
                }
                return
            }
            let prevIdx = idx > 0 ? idx - 1 : list.count - 1
            if let item = PlayableAudioItem.from(deviceTrack: list[prevIdx]) {
                audioPlayer.play(item: item)
            }
        }
    }

    func playNextTrack() {
        switch playbackSource {
        case .localQueue:
            guard !tracks.isEmpty else { return }
            guard let currentID = audioPlayer.currentTrackID,
                  let idx = tracks.firstIndex(where: { $0.id == currentID }) else {
                audioPlayer.play(track: tracks[0])
                return
            }
            let nextIdx = (idx + 1) < tracks.count ? idx + 1 : 0
            audioPlayer.play(track: tracks[nextIdx])

        case .deviceLibrary:
            let list = filteredDeviceTracks
            guard !list.isEmpty else { return }
            guard let currentID = audioPlayer.currentTrackID,
                  let idx = list.firstIndex(where: { $0.id == currentID }) else {
                if let item = PlayableAudioItem.from(deviceTrack: list[0]) {
                    audioPlayer.play(item: item)
                }
                return
            }
            let nextIdx = (idx + 1) < list.count ? idx + 1 : 0
            if let item = PlayableAudioItem.from(deviceTrack: list[nextIdx]) {
                audioPlayer.play(item: item)
            }
        }
    }

    // MARK: - 本地批量并发转换

    func startConversion() {
        guard canStartConversion else { return }
        isConverting = true
        lastSummary = nil
        statusNotice = nil

        for i in tracks.indices {
            tracks[i].state = .queued
        }

        let targetDevice = selectedDevice
        let currentConfig = config
        let snapshotTracks = tracks
        let converter = self.converterService

        conversionTask = Task {
            let maxConcurrent = max(1, currentConfig.maxConcurrentJobs)
            var nextIndex = 0
            var convertedCount = 0
            var copiedCount = 0
            var failedCount = 0
            var completedOutputURLs: [URL] = []

            await withTaskGroup(of: (UUID, Result<ConversionResult, Error>).self) { group in
                @MainActor
                func enqueueNext() {
                    guard nextIndex < snapshotTracks.count, !Task.isCancelled else { return }
                    let track = snapshotTracks[nextIndex]
                    nextIndex += 1
                    if let idx = self.tracks.firstIndex(where: { $0.id == track.id }) {
                        self.tracks[idx].state = .converting(progress: 0.01)
                    }
                    group.addTask {
                        do {
                            let res = try await converter.convert(
                                track: track,
                                device: targetDevice,
                                config: currentConfig
                            ) { progress in
                                Task { @MainActor in
                                    if let idx = self.tracks.firstIndex(where: { $0.id == track.id }) {
                                        if case .converting = self.tracks[idx].state {
                                            self.tracks[idx].state = .converting(progress: progress)
                                        }
                                    }
                                }
                            }
                            return (track.id, .success(res))
                        } catch {
                            return (track.id, .failure(error))
                        }
                    }
                }

                for _ in 0..<min(maxConcurrent, snapshotTracks.count) {
                    enqueueNext()
                }

                for await (id, outcome) in group {
                    if let idx = self.tracks.firstIndex(where: { $0.id == id }) {
                        switch outcome {
                        case .success(let res):
                            self.tracks[idx].state = .completed(outputURL: res.outputURL, copiedDirectly: res.copiedDirectly)
                            completedOutputURLs.append(res.outputURL)
                            if res.copiedDirectly {
                                copiedCount += 1
                            } else {
                                convertedCount += 1
                            }
                        case .failure(let error):
                            self.tracks[idx].state = .failed(message: error.localizedDescription)
                            failedCount += 1
                        }
                    }
                    enqueueNext()
                }
            }

            var importedCount = 0
            var musicError: String?
            if currentConfig.importToAppleMusic && !completedOutputURLs.isEmpty && !Task.isCancelled {
                let res = await AppleMusicImporter.importFiles(completedOutputURLs)
                importedCount = res.imported
                musicError = res.errorMessage
            }

            self.isConverting = false
            self.conversionTask = nil
            self.lastSummary = ConversionSummary(
                convertedCount: convertedCount,
                copiedCount: copiedCount,
                failedCount: failedCount,
                importedToMusicCount: importedCount,
                musicImportError: musicError
            )
        }
    }

    func cancelConversion() {
        conversionTask?.cancel()
        isConverting = false
        statusNotice = "已取消正在进行的转换任务"
    }

    func openOutputDirectoryInFinder() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: config.outputDirectory.path) {
            try? fm.createDirectory(at: config.outputDirectory, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(config.outputDirectory)
    }

    func revealTrackInFinder(_ track: AudioTrack) {
        if case .completed(let url, _) = track.state {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([track.sourceURL])
        }
    }

    func revealDeviceTrackInFinder(_ track: IPodLibraryTrack) {
        if let url = track.audioURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    /// 当设备内歌曲在 ArtworkDB 中无封面时，按需异步从音频文件内嵌标签提取并缓存封面缩略图
    func loadEmbeddedArtworkIfNeeded(for track: IPodLibraryTrack) async -> URL? {
        if let existing = track.artworkURL, FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }
        guard let audioURL = track.audioURL else { return nil }

        let key = track.dbid.isEmpty ? "\(track.trackID)" : track.dbid
        if let cached = embeddedArtworkCache[key], FileManager.default.fileExists(atPath: cached.path) {
            return cached
        }
        if missingEmbeddedArtworkKeys.contains(key) {
            return nil
        }

        let artDir = config.cacheDirectory.appendingPathComponent("DeviceArtwork", isDirectory: true)
        let targetURL = artDir.appendingPathComponent("embedded_\(key).jpg")
        if FileManager.default.fileExists(atPath: targetURL.path) {
            embeddedArtworkCache[key] = targetURL
            return targetURL
        }

        // 限制并发提取数，防止列表快速滚动时同时启动过多 ffmpeg
        while activeArtworkExtractions >= 3 {
            try? await Task.sleep(nanoseconds: 80_000_000)
            if Task.isCancelled { return nil }
        }
        activeArtworkExtractions += 1
        defer { activeArtworkExtractions = max(0, activeArtworkExtractions - 1) }

        let probe = self.probeService
        let data = await probe.extractArtworkThumbnail(url: audioURL, maxDimension: 160)
        guard let data, !data.isEmpty else {
            missingEmbeddedArtworkKeys.insert(key)
            return nil
        }

        do {
            try FileManager.default.createDirectory(at: artDir, withIntermediateDirectories: true)
            try data.write(to: targetURL, options: .atomic)
            embeddedArtworkCache[key] = targetURL
            return targetURL
        } catch {
            return nil
        }
    }
}
