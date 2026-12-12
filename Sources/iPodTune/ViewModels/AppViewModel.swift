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

@MainActor
@Observable
final class AppViewModel {
    // 设备与配置
    var selectedDevice: IPodDevice = IPodCatalog.defaultDevice
    var config: ConversionConfig
    var deviceSearchText: String = ""

    // 队列与状态
    var tracks: [AudioTrack] = []
    var isConverting: Bool = false
    var isShowingFormatMatrix: Bool = false
    var statusNotice: String?
    var lastSummary: ConversionSummary?

    // 工具环境与播放器
    let toolLocator: ToolLocator
    let audioPlayer: AudioPlayerService
    private let probeService: MediaProbeService
    private let converterService: AudioConverterService
    private var conversionTask: Task<Void, Never>?

    init(toolLocator: ToolLocator = ToolLocator()) {
        self.toolLocator = toolLocator
        self.audioPlayer = AudioPlayerService(locator: toolLocator)
        self.probeService = MediaProbeService(locator: toolLocator)
        self.converterService = AudioConverterService(locator: toolLocator)
        var initialConfig = ConversionConfig()
        initialConfig.sanitize(for: IPodCatalog.defaultDevice, adaptArtworkMode: true)
        self.config = initialConfig

        self.audioPlayer.onTrackFinished = { [weak self] in
            self?.playNextTrack()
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

    // MARK: - 设备切换与预设

    func selectDevice(_ device: IPodDevice) {
        selectedDevice = device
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

    // MARK: - 导入文件与拖拽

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
        panel.title = "选择转换输出目录"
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

        // 异步并发探测音轨信息并提取专辑封面缩略图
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
        audioPlayer.stop()
        tracks.removeAll()
        lastSummary = nil
    }

    // MARK: - 音频试听播放控制

    var currentPlayingTrack: AudioTrack? {
        guard let id = audioPlayer.currentTrackID else { return nil }
        return tracks.first { $0.id == id }
    }

    func togglePlayback(for track: AudioTrack) {
        audioPlayer.togglePlay(track: track)
    }

    func playPreviousTrack() {
        guard !tracks.isEmpty else { return }
        guard let currentID = audioPlayer.currentTrackID,
              let idx = tracks.firstIndex(where: { $0.id == currentID }) else {
            audioPlayer.play(track: tracks[0])
            return
        }
        let prevIdx = idx > 0 ? idx - 1 : tracks.count - 1
        audioPlayer.play(track: tracks[prevIdx])
    }

    func playNextTrack() {
        guard !tracks.isEmpty else { return }
        guard let currentID = audioPlayer.currentTrackID,
              let idx = tracks.firstIndex(where: { $0.id == currentID }) else {
            audioPlayer.play(track: tracks[0])
            return
        }
        let nextIdx = (idx + 1) < tracks.count ? idx + 1 : 0
        audioPlayer.play(track: tracks[nextIdx])
    }

    // MARK: - 批量并发转换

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
}
